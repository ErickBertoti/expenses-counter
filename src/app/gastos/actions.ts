"use server"

import { revalidateFinances } from "@/lib/revalidate-finances"
import { z } from "zod"
import { categories, localTime, normalizeTime, parseBalance } from "@/lib/ledger"
import {
  isValidDateValue,
  isValidMonthKey,
  parseCurrencyInputToCents,
} from "@/lib/purchases"
import { createClient } from "@/lib/server"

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
  }),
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

export async function changeAccount(input: unknown) {
  const result = schema.safeParse(input)
  if (!result.success)
    return "Confira o valor, a descrição e a data. Use uma data até agora."
  const record = result.data
  const failed = "Não foi possível salvar. Atualize a página e tente novamente."
  try {
    const client = await createClient()
    const {
      data: { user },
    } = await client.auth.getUser()
    if (!user) return "Sua sessão expirou. Entre novamente."
    const entries = client.from("account_entries")
    const limits = client.from("spending_limits")
    const user_id = user.id
    function mutation() {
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
      const { id, ...values } = record
      if (!id) return entries.insert({ ...values, user_id })
      const kinds =
        values.kind === "expense" || values.kind === "income"
          ? ["expense", "income"]
          : [values.kind]
      return entries.update(values).eq("id", id).eq("user_id", user_id).in("kind", kinds)
    }
    const { data, error } = await mutation().select("user_id").maybeSingle()
    if (error?.code === "23505") return "Já existe um saldo nesse horário."
    if (error || !data) return failed
    revalidateFinances()
    return null
  } catch {
    return failed
  }
}
