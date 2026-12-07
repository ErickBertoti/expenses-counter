import { describe, expect, it } from "vitest"

import {
  buildCardInvoiceSummaries,
  countCardUsage,
  formatCardSchedule,
  getCardDueDate,
  getSelectableCards,
  suggestFirstInstallmentMonth,
} from "./cards"
import {
  buildMonthlyBreakdowns,
  buildMonthlyExpenseWithCard,
  buildPurchaseWithProgress,
  emptyMonthlyBreakdown,
} from "./purchases"
import type { CardRecord, MonthlyExpenseRecord, PurchaseRecord } from "./types"

function card(overrides: Partial<CardRecord> = {}): CardRecord {
  return {
    id: "card-1",
    user_id: "user-1",
    name: "Cartão da mãe",
    is_default: true,
    closing_day: null,
    due_day: null,
    is_archived: false,
    created_at: "2026-01-01T00:00:00.000Z",
    updated_at: "2026-01-01T00:00:00.000Z",
    ...overrides,
  }
}

function purchase(overrides: Partial<PurchaseRecord> = {}): PurchaseRecord {
  return {
    id: "purchase-1",
    user_id: "user-1",
    card_id: "card-1",
    description: "Notebook",
    purchase_date: "2026-01-10",
    first_installment_month: "2026-02-01",
    installment_count: 3,
    total_amount_cents: 900,
    notes: null,
    is_disabled: false,
    created_at: "2026-01-10T00:00:00.000Z",
    updated_at: "2026-01-10T00:00:00.000Z",
    ...overrides,
  }
}

function monthlyExpense(
  overrides: Partial<MonthlyExpenseRecord> = {}
): MonthlyExpenseRecord {
  return {
    id: "monthly-1",
    user_id: "user-1",
    card_id: "card-1",
    description: "Academia",
    amount_cents: 100,
    start_month: "2026-02-01",
    end_month: "2026-02-01",
    notes: null,
    is_disabled: false,
    created_at: "2026-01-10T00:00:00.000Z",
    updated_at: "2026-01-10T00:00:00.000Z",
    ...overrides,
  }
}

describe("suggestFirstInstallmentMonth", () => {
  const closesOn5DueOn12 = { closing_day: 5, due_day: 12 }

  it("keeps a purchase made before the closing day in the same month", () => {
    expect(suggestFirstInstallmentMonth("2026-12-04", closesOn5DueOn12)).toBe("2026-12")
  })

  it("moves a purchase made on the closing day to the next invoice", () => {
    expect(suggestFirstInstallmentMonth("2026-12-05", closesOn5DueOn12)).toBe("2027-01")
  })

  it("moves a purchase made after the closing day to the next invoice", () => {
    expect(suggestFirstInstallmentMonth("2026-12-07", closesOn5DueOn12)).toBe("2027-01")
  })

  it("adds a month when the invoice is due after the month it closes", () => {
    const closesOn28DueOn5 = { closing_day: 28, due_day: 5 }

    expect(suggestFirstInstallmentMonth("2026-03-10", closesOn28DueOn5)).toBe("2026-04")
    expect(suggestFirstInstallmentMonth("2026-03-28", closesOn28DueOn5)).toBe("2026-05")
  })

  it("treats a closing day past the end of the month as the last day", () => {
    const closesOn31 = { closing_day: 31, due_day: null }

    expect(suggestFirstInstallmentMonth("2026-02-27", closesOn31)).toBe("2026-02")
    expect(suggestFirstInstallmentMonth("2026-02-28", closesOn31)).toBe("2026-03")
  })

  it("assumes the invoice is due in the month it closes when there is no due day", () => {
    expect(
      suggestFirstInstallmentMonth("2026-06-20", { closing_day: 10, due_day: null })
    ).toBe("2026-07")
  })

  it("returns null without a closing day or a valid date", () => {
    expect(
      suggestFirstInstallmentMonth("2026-06-20", { closing_day: null, due_day: 10 })
    ).toBeNull()
    expect(suggestFirstInstallmentMonth("", closesOn5DueOn12)).toBeNull()
    expect(suggestFirstInstallmentMonth("2026-06-20", null)).toBeNull()
  })
})

describe("getCardDueDate", () => {
  it("builds the due date and clamps it to the month length", () => {
    expect(getCardDueDate("2026-12", 12)).toBe("2026-12-12")
    expect(getCardDueDate("2026-02", 31)).toBe("2026-02-28")
    expect(getCardDueDate("2026-02", null)).toBeNull()
  })
})

describe("formatCardSchedule", () => {
  it("describes the closing and due days that are set", () => {
    expect(formatCardSchedule({ closing_day: 5, due_day: 12 })).toBe(
      "Fecha dia 5 · vence dia 12"
    )
    expect(formatCardSchedule({ closing_day: null, due_day: 12 })).toBe("Vence dia 12")
    expect(formatCardSchedule({ closing_day: null, due_day: null })).toBe("")
  })
})

describe("getSelectableCards", () => {
  const cards = [
    card(),
    card({ id: "card-2", name: "Antigo", is_default: false, is_archived: true }),
  ]

  it("hides archived cards unless the record already uses them", () => {
    expect(getSelectableCards(cards).map((item) => item.id)).toEqual(["card-1"])
    expect(getSelectableCards(cards, "card-2").map((item) => item.id)).toEqual([
      "card-1",
      "card-2",
    ])
  })
})

describe("countCardUsage", () => {
  it("counts purchases and monthly expenses per card", () => {
    expect(
      countCardUsage(
        [purchase(), purchase({ id: "purchase-2", card_id: "card-2" })],
        [monthlyExpense()]
      )
    ).toEqual({ "card-1": 2, "card-2": 1 })
  })
})

describe("buildCardInvoiceSummaries", () => {
  const cards = [
    card({ due_day: 12 }),
    card({ id: "card-2", name: "Meu cartão", is_default: false }),
    card({ id: "card-3", name: "Arquivado vazio", is_default: false, is_archived: true }),
    card({ id: "card-4", name: "Arquivado com fatura", is_default: false, is_archived: true }),
  ]
  const cardNames = new Map(cards.map((item) => [item.id, item.name]))

  function summarize(records: PurchaseRecord[], monthly: MonthlyExpenseRecord[] = []) {
    const purchases = records.map((item) =>
      buildPurchaseWithProgress(item, cardNames.get(item.card_id) ?? "", "2026-02")
    )
    const breakdown =
      buildMonthlyBreakdowns({
        monthlyExpenses: monthly.map((item) =>
          buildMonthlyExpenseWithCard(item, cardNames.get(item.card_id) ?? "")
        ),
        purchases,
        referenceMonthKey: "2026-02",
      }).find((item) => item.month === "2026-02") ?? emptyMonthlyBreakdown("2026-02")

    return buildCardInvoiceSummaries({ breakdown, cards, purchases })
  }

  it("summarizes each card's invoice for the month and what is left to pay", () => {
    const summaries = summarize(
      [
        purchase(),
        purchase({ id: "purchase-2", card_id: "card-2", total_amount_cents: 500, installment_count: 1 }),
        purchase({ id: "purchase-3", card_id: "card-4", total_amount_cents: 200, installment_count: 1 }),
        purchase({ id: "purchase-4", card_id: "card-2", total_amount_cents: 999, is_disabled: true }),
      ],
      [monthlyExpense()]
    )

    expect(summaries).toEqual([
      expect.objectContaining({
        card_id: "card-1",
        due_date: "2026-02-12",
        month_total_cents: 400,
        item_count: 2,
        remaining_amount_cents: 900,
      }),
      expect.objectContaining({
        card_id: "card-2",
        due_date: null,
        month_total_cents: 500,
        item_count: 1,
        remaining_amount_cents: 500,
      }),
      expect.objectContaining({
        card_id: "card-4",
        is_archived: true,
        month_total_cents: 200,
      }),
    ])
  })

  it("keeps active cards with nothing due so every card stays visible", () => {
    expect(summarize([]).map((item) => item.card_id)).toEqual(["card-1", "card-2"])
  })
})
