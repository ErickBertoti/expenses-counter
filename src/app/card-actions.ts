"use server"

import { revalidateFinances } from "@/lib/revalidate-finances"
import { z } from "zod"

import { createClient } from "@/lib/server"
import type { CardFormField, CardFormState, CardRecord } from "@/lib/types"

export type CardActionResult =
  | { status: "success" }
  | { status: "error"; message: string }

const SESSION_EXPIRED_MESSAGE = "Sua sessão expirou. Entre novamente."
const UNIQUE_VIOLATION = "23505"
const FOREIGN_KEY_VIOLATION = "23503"

function optionalDaySchema(label: string) {
  return z
    .string()
    .trim()
    .optional()
    .transform((value, context) => {
      if (!value) {
        return null
      }

      const day = Number(value)
      if (!Number.isInteger(day) || day < 1 || day > 31) {
        context.addIssue({
          code: "custom",
          message: `${label} deve ser um dia entre 1 e 31.`,
        })
        return z.NEVER
      }

      return day
    })
}

const cardFormSchema = z.object({
  cardId: z.string().trim().optional(),
  name: z
    .string()
    .trim()
    .min(1, "Informe o nome do cartão.")
    .max(80, "Use até 80 caracteres."),
  closingDay: optionalDaySchema("O fechamento"),
  dueDay: optionalDaySchema("O vencimento"),
})

function mapZodIssuesToCardFieldErrors(error: z.ZodError) {
  const fieldErrors: Partial<Record<CardFormField, string>> = {}

  for (const issue of error.issues) {
    const field = issue.path[0]
    if (typeof field === "string" && !(field in fieldErrors)) {
      fieldErrors[field as CardFormField] = issue.message
    }
  }

  return fieldErrors
}

async function getAuthenticatedClient() {
  const supabase = await createClient()
  const {
    data: { user },
  } = await supabase.auth.getUser()

  return { supabase, user }
}

function error(message: string): CardActionResult {
  return { status: "error", message }
}

export async function saveCard(
  previousState: CardFormState,
  formData: FormData
): Promise<CardFormState> {
  void previousState
  const { supabase, user } = await getAuthenticatedClient()

  if (!user) {
    return { status: "error", message: SESSION_EXPIRED_MESSAGE }
  }

  const parsed = cardFormSchema.safeParse({
    cardId: formData.get("cardId")?.toString(),
    name: formData.get("name")?.toString(),
    closingDay: formData.get("closingDay")?.toString(),
    dueDay: formData.get("dueDay")?.toString(),
  })

  if (!parsed.success) {
    return {
      status: "error",
      message: "Revise os campos destacados antes de salvar.",
      fieldErrors: mapZodIssuesToCardFieldErrors(parsed.error),
    }
  }

  const { cardId, name, closingDay, dueDay } = parsed.data
  const payload = {
    name,
    closing_day: closingDay,
    due_day: dueDay,
  }

  const { data: card, error: saveError } = cardId
    ? await supabase
        .from("cards")
        .update(payload)
        .eq("id", cardId)
        .eq("user_id", user.id)
        .select("*")
        .maybeSingle()
    : await supabase
        .from("cards")
        .insert({ ...payload, user_id: user.id, is_default: false })
        .select("*")
        .maybeSingle()

  if (saveError?.code === UNIQUE_VIOLATION) {
    return {
      status: "error",
      message: "Já existe um cartão com esse nome.",
      fieldErrors: { name: "Já existe um cartão com esse nome." },
    }
  }

  if (saveError || !card) {
    return {
      status: "error",
      message: cardId
        ? "Não foi possível atualizar o cartão agora."
        : "Não foi possível criar o cartão agora.",
    }
  }

  revalidateFinances()
  return { status: "success", card: card as CardRecord }
}

export async function setDefaultCard(cardId: string): Promise<CardActionResult> {
  const { supabase, user } = await getAuthenticatedClient()

  if (!user) {
    return error(SESSION_EXPIRED_MESSAGE)
  }

  const { data: card, error: cardError } = await supabase
    .from("cards")
    .select("id, is_archived")
    .eq("id", cardId)
    .eq("user_id", user.id)
    .maybeSingle()

  if (cardError || !card) {
    return error("Cartão não encontrado.")
  }

  if (card.is_archived) {
    return error("Desarquive o cartão antes de torná-lo padrão.")
  }

  // Only one default card per user is allowed, so clear the current one first.
  const { error: clearError } = await supabase
    .from("cards")
    .update({ is_default: false })
    .eq("user_id", user.id)
    .eq("is_default", true)

  if (clearError) {
    return error("Não foi possível trocar o cartão padrão agora.")
  }

  const { data: updatedCard, error: updateError } = await supabase
    .from("cards")
    .update({ is_default: true })
    .eq("id", cardId)
    .eq("user_id", user.id)
    .select("id")
    .maybeSingle()

  if (updateError || !updatedCard) {
    return error("Não foi possível trocar o cartão padrão agora.")
  }

  revalidateFinances()
  return { status: "success" }
}

export async function setCardArchived(
  cardId: string,
  archived: boolean
): Promise<CardActionResult> {
  const { supabase, user } = await getAuthenticatedClient()

  if (!user) {
    return error(SESSION_EXPIRED_MESSAGE)
  }

  const { data: card, error: cardError } = await supabase
    .from("cards")
    .select("id, is_default")
    .eq("id", cardId)
    .eq("user_id", user.id)
    .maybeSingle()

  if (cardError || !card) {
    return error("Cartão não encontrado.")
  }

  if (archived && card.is_default) {
    return error("O cartão padrão não pode ser arquivado. Escolha outro cartão padrão antes.")
  }

  const { data: updatedCard, error: updateError } = await supabase
    .from("cards")
    .update({ is_archived: archived })
    .eq("id", cardId)
    .eq("user_id", user.id)
    .select("id")
    .maybeSingle()

  if (updateError || !updatedCard) {
    return error(
      archived
        ? "Não foi possível arquivar o cartão agora."
        : "Não foi possível desarquivar o cartão agora."
    )
  }

  revalidateFinances()
  return { status: "success" }
}

function describeEntryCount(count: number) {
  return count === 1 ? "1 lançamento" : `${count} lançamentos`
}

export async function deleteCard(cardId: string): Promise<CardActionResult> {
  const { supabase, user } = await getAuthenticatedClient()

  if (!user) {
    return error(SESSION_EXPIRED_MESSAGE)
  }

  const { data: card, error: cardError } = await supabase
    .from("cards")
    .select("id, is_default")
    .eq("id", cardId)
    .eq("user_id", user.id)
    .maybeSingle()

  if (cardError || !card) {
    return error("Cartão não encontrado.")
  }

  if (card.is_default) {
    return error("O cartão padrão não pode ser excluído. Escolha outro cartão padrão antes.")
  }

  const [purchaseCount, monthlyExpenseCount, paymentCount] = await Promise.all([
    supabase
      .from("purchases")
      .select("id", { count: "exact", head: true })
      .eq("card_id", cardId)
      .eq("user_id", user.id),
    supabase
      .from("monthly_expenses")
      .select("id", { count: "exact", head: true })
      .eq("card_id", cardId)
      .eq("user_id", user.id),
    supabase
      .from("account_entries")
      .select("id", { count: "exact", head: true })
      .eq("card_id", cardId)
      .eq("user_id", user.id),
  ])

  if (paymentCount.error || purchaseCount.error || monthlyExpenseCount.error) {
    return error("Não foi possível excluir o cartão agora.")
  }

  const entryCount = (purchaseCount.count ?? 0) + (monthlyExpenseCount.count ?? 0) + (paymentCount.count ?? 0)
  if (entryCount > 0) {
    return error(
      `Esse cartão tem ${describeEntryCount(entryCount)}. Arquive o cartão em vez de excluir.`
    )
  }

  const { data: deletedCard, error: deleteError } = await supabase
    .from("cards")
    .delete()
    .eq("id", cardId)
    .eq("user_id", user.id)
    .select("id")
    .maybeSingle()

  if (deleteError?.code === FOREIGN_KEY_VIOLATION) {
    return error("Esse cartão tem lançamentos. Arquive o cartão em vez de excluir.")
  }

  if (deleteError || !deletedCard) {
    return error("Não foi possível excluir o cartão agora.")
  }

  revalidateFinances()
  return { status: "success" }
}
