"use server"

import { revalidateFinances } from "@/lib/revalidate-finances"
import { z } from "zod"
import { categories, localTime, normalizeTime, parseBalance } from "@/lib/ledger"
import {
  isValidDateValue,
  isValidMonthKey,
  parseCurrencyInputToCents,
} from "@/lib/purchases"
import { NO_SPLIT, resolveSplit } from "@/lib/receivables"
import { createClient } from "@/lib/server"
import { splitDraftSchema } from "@/lib/split-schema"

const month = z
  .string()
  .refine(isValidMonthKey)
  .transform((value) => value + "-01")
const amount = z.string().transform(parseCurrencyInputToCents).pipe(z.number().positive())
const common = {
  id: z.uuid().optional(),
  occurred_at: z
    .string()
    .regex(/^\d{4}-\d\d-\d\dT([01]\d|2[0-3]):[0-5]\d:[0-5]\d(\.\d{1,3})?$/)
    .refine((value) => isValidDateValue(value.slice(0, 10)))
    .transform(normalizeTime)
    .refine((value) => value <= localTime(new Date())),
}
const schema = z.discriminatedUnion("kind", [
  z.object({ kind: z.literal("delete"), id: z.uuid() }),
  z.object({ kind: z.literal("removeLimit"), month }),
  z.object({
    kind: z.literal("limit"),
    month,
    amount_cents: z.string().transform(parseCurrencyInputToCents).pipe(z.number()),
  }),
  z.object({ kind: z.literal("removeSalary") }),
  z.object({
    kind: z.literal("salary"),
    amount_cents: amount,
    day: z.coerce.number().int().min(1).max(31),
  }),
  z.object({
    ...common,
    kind: z.literal("balance"),
    amount_cents: z.string().transform(parseBalance).pipe(z.number()),
  }),
  z.object({
    ...common,
    kind: z.enum(["expense", "income"]),
    amount_cents: amount,
    description: z.string().trim().min(1).max(160),
    category: z.enum(categories),
    included: z.boolean(),
    split: splitDraftSchema.default(NO_SPLIT),
  }),
  z.object({
    ...common,
    kind: z.literal("receipt"),
    amount_cents: amount,
    receivable_id: z.uuid(),
    description: z.string().trim().min(1).transform((value) => value.slice(0, 160)),
    included: z.boolean(),
  }),
  z.object({
    kind: z.literal("debt"),
    id: z.uuid().optional(),
    person: z.string().trim().min(1).max(80),
    amount_cents: amount,
    description: z.string().trim().min(1).max(160),
    since: z.string().refine(isValidDateValue),
  }),
  z.object({ kind: z.literal("deleteDebt"), id: z.uuid() }),
  z.object({
    ...common,
    kind: z.literal("payment"),
    amount_cents: amount,
    card_id: z.uuid(),
    invoice_month: month,
    settles: z.boolean(),
    included: z.boolean(),
  }),
])

type Client = Awaited<ReturnType<typeof createClient>>
type BalanceChange = { kind: "balance"; occurred_at: string; amount_cents: number }

/**
 * Entries marked "já estava no saldo" are stored at the exact time of their balance,
 * so they have to move with it: left after a balance that moved earlier, they would be
 * subtracted a second time. The two writes are not atomic, so they run in the order
 * that keeps those entries on or before the balance if the second one fails.
 */
async function updateBalance(
  client: Client,
  user_id: string,
  id: string,
  values: BalanceChange
) {
  const table = () => client.from("account_entries")
  const save = () =>
    table()
      .update(values)
      .eq("id", id)
      .eq("user_id", user_id)
      .eq("kind", "balance")
      .select("user_id")
      .maybeSingle()
  const current = await table()
    .select("occurred_at")
    .eq("id", id)
    .eq("user_id", user_id)
    .eq("kind", "balance")
    .maybeSingle()
  if (current.error || !current.data) return { data: null, error: current.error }

  const from = normalizeTime(current.data.occurred_at)
  const to = values.occurred_at
  if (from === to) return save()
  const moveIncluded = () =>
    table()
      .update({ occurred_at: to })
      .eq("user_id", user_id)
      .eq("included", true)
      .eq("occurred_at", from)
      .select("id")

  if (to > from) {
    const saved = await save()
    if (!saved.error && saved.data) await moveIncluded()
    return saved
  }
  const moved = await moveIncluded()
  if (moved.error) return { data: null, error: moved.error }
  const saved = await save()
  if ((saved.error || !saved.data) && moved.data.length) {
    // Undo by id: another balance may already have its own entries at this time.
    await table()
      .update({ occurred_at: from })
      .eq("user_id", user_id)
      .in(
        "id",
        moved.data.map((row) => row.id)
      )
  }
  return saved
}

export async function changeAccount(input: unknown) {
  const result = schema.safeParse(input)
  if (!result.success)
    return "Confira o valor, a descrição e a data. Use uma data até agora."
  const record = result.data
  const split =
    record.kind === "expense" ? resolveSplit(record.split, record.amount_cents) : null
  if (split?.error) return split.error
  const failed = "Não foi possível salvar. Atualize a página e tente novamente."
  try {
    const client = await createClient()
    const {
      data: { user },
    } = await client.auth.getUser()
    if (!user) return "Sua sessão expirou. Entre novamente."
    if (record.kind === "salary" || record.kind === "removeSalary") {
      const salary =
        record.kind === "salary"
          ? { amount_cents: record.amount_cents, day: record.day }
          : null
      const { error } = await client.auth.updateUser({ data: { salary } })
      if (error) return failed
      revalidateFinances()
      return null
    }
    const entries = client.from("account_entries")
    const limits = client.from("spending_limits")
    const debts = client.from("receivables")
    const user_id = user.id
    const mutation = () => {
      if (record.kind === "removeLimit")
        return limits.delete().eq("user_id", user_id).eq("month", record.month)
      if (record.kind === "limit")
        return limits.upsert({
          user_id,
          month: record.month,
          amount_cents: record.amount_cents,
        })
      if (record.kind === "delete")
        return entries.delete().eq("user_id", user_id).eq("id", record.id)
      if (record.kind === "deleteDebt")
        return debts.delete().eq("user_id", user_id).eq("id", record.id)
      if (record.kind === "debt") {
        const { person, amount_cents, description, since } = record
        const values = { person, amount_cents, description, since }
        return record.id
          ? debts.update(values).eq("id", record.id).eq("user_id", user_id)
          : debts.insert({ ...values, user_id })
      }
      if (record.kind === "receipt") {
        const { id, receivable_id, description, occurred_at, included, amount_cents } =
          record
        const values = { occurred_at, included, amount_cents }
        return id
          ? entries
              .update(values)
              .eq("id", id)
              .eq("user_id", user_id)
              .eq("receivable_id", receivable_id)
          : entries.insert({
              ...values,
              user_id,
              receivable_id,
              description,
              kind: "income",
              category: "Outros",
            })
      }
      const { id, ...values } = record
      if (!id) return entries.insert({ ...values, user_id })
      return entries
        .update(values)
        .eq("id", id)
        .eq("user_id", user_id)
        .eq("kind", values.kind)
    }
    const save = async () => {
      if (record.kind === "expense" || record.kind === "income")
        // One transaction, so an expense is never saved without its split.
        return client.rpc("save_entry", {
          p_id: record.id ?? null,
          p_kind: record.kind,
          p_occurred_at: record.occurred_at,
          p_included: record.included,
          p_amount_cents: record.amount_cents,
          p_description: record.description,
          p_category: record.category,
          p_parts: split?.parts ?? [],
        })
      if (record.kind === "balance" && record.id)
        return updateBalance(client, user_id, record.id, {
          kind: record.kind,
          occurred_at: record.occurred_at,
          amount_cents: record.amount_cents,
        })
      return mutation().select("user_id").maybeSingle()
    }
    const { data, error } = await save()
    if (error?.code === "23505") return "Já existe um saldo nesse horário."
    if (error?.code === "P0002" || (error?.code === "23503" && record.kind === "receipt"))
      return "Este registro mudou desde que você abriu a tela. Atualize a página e tente de novo."
    if (error?.code === "23503" && record.kind !== "payment")
      return "Já existe um recebimento registrado aqui. Exclua o recebimento antes."
    if (error || !data) return failed
    revalidateFinances()
    return null
  } catch {
    return failed
  }
}
