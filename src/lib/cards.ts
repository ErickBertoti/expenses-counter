import {
  addMonthsToMonthKey,
  isValidDateValue,
  isValidMonthKey,
  monthKeyFromDate,
} from "@/lib/purchases"
import type {
  CardInvoiceSummary,
  CardRecord,
  MonthlyBreakdown,
  MonthlyExpenseRecord,
  PurchaseRecord,
  PurchaseWithProgress,
} from "@/lib/types"

type CardSchedule = Pick<CardRecord, "closing_day" | "due_day">

function daysInMonth(monthKey: string) {
  const [year, month] = monthKey.split("-").map(Number)
  return new Date(Date.UTC(year, month, 0)).getUTCDate()
}

function isValidDay(value: number | null | undefined): value is number {
  return typeof value === "number" && Number.isInteger(value) && value >= 1 && value <= 31
}

/**
 * Suggests the month of the first installment for a purchase made on a card.
 *
 * A purchase made before the closing day goes into the invoice that closes this
 * month; on or after the closing day it goes into the next one. The returned
 * month is when that invoice is due: if the due day is not after the closing
 * day, the invoice is due in the month after it closes.
 */
export function suggestFirstInstallmentMonth(
  purchaseDate: string,
  card: CardSchedule | null | undefined
) {
  if (!card || !isValidDay(card.closing_day) || !isValidDateValue(purchaseDate)) {
    return null
  }

  const purchaseMonth = monthKeyFromDate(purchaseDate)
  const purchaseDay = Number(purchaseDate.slice(8, 10))
  const effectiveClosingDay = Math.min(card.closing_day, daysInMonth(purchaseMonth))
  const closingMonth =
    purchaseDay < effectiveClosingDay
      ? purchaseMonth
      : addMonthsToMonthKey(purchaseMonth, 1)
  const dueMonthOffset =
    isValidDay(card.due_day) && card.due_day <= card.closing_day ? 1 : 0

  return addMonthsToMonthKey(closingMonth, dueMonthOffset)
}

/** The due date of a card's invoice in the given month, clamped to the month's length. */
export function getCardDueDate(monthKey: string, dueDay: number | null) {
  if (!isValidDay(dueDay) || !isValidMonthKey(monthKey)) {
    return null
  }

  const day = Math.min(dueDay, daysInMonth(monthKey))
  return `${monthKey}-${String(day).padStart(2, "0")}`
}

export function formatCardSchedule(card: CardSchedule) {
  const parts: string[] = []

  if (isValidDay(card.closing_day)) {
    parts.push(`fecha dia ${card.closing_day}`)
  }

  if (isValidDay(card.due_day)) {
    parts.push(`vence dia ${card.due_day}`)
  }

  const label = parts.join(" · ")
  return label ? label.charAt(0).toUpperCase() + label.slice(1) : ""
}

/**
 * Cards that can be picked in a form: every active card, plus the card the
 * record already uses when that card has been archived since.
 */
export function getSelectableCards(cards: CardRecord[], currentCardId?: string) {
  return cards.filter((card) => !card.is_archived || card.id === currentCardId)
}

/** How many purchases, monthly expenses and payments use each card. */
export function countCardUsage(
  purchases: Pick<PurchaseRecord, "card_id">[],
  monthlyExpenses: Pick<MonthlyExpenseRecord, "card_id">[],
  payments: { card_id: string }[] = []
) {
  const usage: Record<string, number> = {}

  for (const record of [...purchases, ...monthlyExpenses, ...payments]) {
    usage[record.card_id] = (usage[record.card_id] ?? 0) + 1
  }

  return usage
}

/**
 * One invoice summary per card for the breakdown's month: what is due on the
 * card that month and how much is still left to pay on it overall. Archived
 * cards only appear when they still have something due that month.
 */
export function buildCardInvoiceSummaries({
  breakdown,
  cards,
  purchases,
}: {
  breakdown: MonthlyBreakdown
  cards: CardRecord[]
  purchases: PurchaseWithProgress[]
}): CardInvoiceSummary[] {
  const monthTotals = new Map(breakdown.by_card.map((entry) => [entry.card_id, entry]))
  const remainingByCard = new Map<string, number>()

  for (const purchase of purchases) {
    if (purchase.status === "disabled") {
      continue
    }

    remainingByCard.set(
      purchase.card_id,
      (remainingByCard.get(purchase.card_id) ?? 0) + purchase.remaining_amount_cents
    )
  }

  return cards.flatMap((card) => {
    const monthEntry = monthTotals.get(card.id)
    const monthTotalCents = monthEntry?.total_amount_cents ?? 0

    if (card.is_archived && monthTotalCents === 0) {
      return []
    }

    return [
      {
        card_id: card.id,
        card_name: card.name,
        is_default: card.is_default,
        is_archived: card.is_archived,
        closing_day: card.closing_day,
        due_day: card.due_day,
        due_date: getCardDueDate(breakdown.month, card.due_day),
        month_total_cents: monthTotalCents,
        item_count: monthEntry?.item_count ?? 0,
        remaining_amount_cents: remainingByCard.get(card.id) ?? 0,
      },
    ]
  })
}
