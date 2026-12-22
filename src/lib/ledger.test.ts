import { describe, expect, it } from "vitest"
import { localTime, parseBalance, reconcile, summarize, type Entry } from "./ledger"
import { buildCardInvoiceSummaries, countCardUsage } from "./cards"
import {
  buildMonthlyBreakdowns,
  buildPurchaseWithProgress,
  parseCurrencyInputToCents,
} from "./purchases"

function entry(kind: Entry["kind"], amount_cents: number, time: string): Entry {
  return {
    kind,
    amount_cents,
    id: kind + time,
    occurred_at: "2026-" + time + ":00",
    included: false,
    settles: false,
    card_id: null,
    invoice_month: null,
    receivable_id: null,
    description: null,
    category: kind === "expense" ? "Mercado" : null,
  }
}
const start = entry("balance", 100000, "12-07T08:00")
const market = entry("expense", 8000, "12-07T09:00")
const lunch = entry("expense", 2000, "12-07T12:00")
const end = entry("balance", 78000, "12-09T18:00")
const month = "2026-12"

describe("reconciliation", () => {
  it("explains a previous interval without changing the current balance", () => {
    const monday = [start, market, lunch]
    expect(reconcile(monday).estimated).toBe(90000)
    const wednesday = [end, ...monday]
    expect(reconcile(wednesday)).toMatchObject({
      estimated: 78000,
      intervals: [{ difference: -12000 }],
    })
    const cinema = entry("expense", 7000, "12-08T17:00")
    expect(summarize([...wednesday, cinema], month, null, [])).toMatchObject({
      estimated: 78000,
      unknownOut: 5000,
      spent: 17000,
      free: null,
    })
  })
  it("orders same-day records around each observation and treats equal times as after by default", () => {
    const prior = entry("expense", 900, "12-07T07:00")
    expect(reconcile([prior]).estimated).toBeNull()
    const next = entry("balance", 95000, "12-07T10:00")
    const same = entry("expense", 5000, "12-07T10:00")
    expect(reconcile([prior, same, next, start])).toMatchObject({
      estimated: 90000,
      intervals: [{ difference: -5000 }],
    })
    expect(reconcile([prior, { ...same, included: true }, next, start])).toMatchObject({
      estimated: 95000,
      intervals: [{ difference: 0 }],
    })
  })
  it("recalculates both neighbors after correction and merges intervals after deletion", () => {
    const final = entry("balance", 80000, "12-10T12:00")
    expect(reconcile([start, { ...end, amount_cents: 70000 }, final])).toMatchObject({
      estimated: 80000,
      intervals: [{ difference: -30000 }, { difference: 10000 }],
    })
    expect(reconcile([start, final]).intervals[0].difference).toBe(-20000)
  })
  it("accepts zero and negative balances without relaxing regular inputs", () => {
    expect(parseBalance("R$ -1.234,56")).toBe(-123456)
    expect(parseBalance("0")).toBe(0)
    expect(parseCurrencyInputToCents("-20")).toBeNull()
    expect(
      reconcile([
        { ...start, amount_cents: 0 },
        market,
        entry("income", 500, "12-08T09:00"),
      ]).estimated
    ).toBe(-7500)
  })
  it("uses São Paulo at midnight and assigns a gap to its closing month", () => {
    expect(localTime(new Date("2027-01-01T02:59:59.100Z"))).toBe(
      "2026-12-31T23:59:59.100"
    )
    expect(localTime(new Date("2027-01-01T03:00:00Z"))).toBe("2027-01-01T00:00:00.000")
    const rows = [
      entry("balance", 90000, "11-30T22:00"),
      entry("expense", 2000, "11-30T23:00"),
      end,
    ]
    expect(summarize(rows, month, 0, [])).toMatchObject({
      unknownOut: 10000,
      free: 0,
      estimated: 78000,
    })
    expect(summarize(rows, "2026-11", 1000, [])).toMatchObject({
      unknownOut: 0,
      free: -1000,
      estimated: 78000,
    })
  })
})

it("counts only my part of a shared expense as spending, but takes all of it from the account", () => {
  const paidBack = {
    ...entry("income", 5000, "12-08T10:00"),
    category: "Outros" as const,
    receivable_id: "debt",
  }
  const shared = new Map([[market.id, 5000]])
  const before = summarize([start, market, lunch], month, 20000, [], [], shared)
  expect(before).toMatchObject({ estimated: 90000, spent: 5000, free: 15000 })
  expect(before.movements.map((e) => e.own)).toEqual([2000, 3000])
  // Being paid back returns the money without counting as less spending again.
  expect(
    summarize([start, market, lunch, paidBack], month, 20000, [], [], shared)
  ).toMatchObject({ estimated: 95000, spent: 5000, free: 15000 })
})

describe("card bills", () => {
  const card = {
    id: "a",
    name: "PIX",
    user_id: "u",
    is_default: true,
    is_archived: false,
    closing_day: null,
    due_day: null,
    created_at: "",
    updated_at: "",
  }
  const purchases = [
    buildPurchaseWithProgress(
      {
        id: "p",
        user_id: "u",
        card_id: "a",
        description: "Compra",
        purchase_date: "2026-11-15",
        first_installment_month: "2026-12-01",
        installment_count: 2,
        total_amount_cents: 30000,
        notes: null,
        is_disabled: false,
        created_at: "",
        updated_at: "",
      },
      card.name,
      month
    ),
  ]
  const [breakdown] = buildMonthlyBreakdowns({
    purchases,
    monthlyExpenses: [],
    referenceMonthKey: month,
  })
  const invoices = buildCardInvoiceSummaries({ cards: [card], purchases, breakdown })
  const payment = {
    ...entry("payment", 5000, "12-10T14:00"),
    invoice_month: "2026-12-01",
    card_id: "a",
  }
  it("reserves installments without debiting the account until payment, then deducts only once", () => {
    expect(summarize([start], month, 20000, invoices)).toMatchObject({
      estimated: 100000,
      afterBills: 85000,
      free: 20000,
    })
    expect(summarize([start, payment], month, 20000, invoices)).toMatchObject({
      estimated: 95000,
      outstanding: 10000,
      afterBills: 85000,
      free: 20000,
      byCategory: [],
    })
    const rest = { ...payment, amount_cents: 10000 }
    expect(
      summarize([start, payment, rest, market], month, 20000, invoices)
    ).toMatchObject({
      estimated: 77000,
      outstanding: 0,
      afterBills: 77000,
      free: 12000,
      byCategory: [{ category: "Mercado", total: 8000 }],
    })
    expect(countCardUsage([], [], [payment])).toEqual({ a: 1 })
  })
  it("matches by invoice month and card, supports lower final or higher actual bills", () => {
    const other = { ...payment, invoice_month: "2027-01-01" }
    expect(
      summarize([start, other, { ...payment, card_id: "b" }], month, null, invoices)
        .outstanding
    ).toBe(15000)
    expect(
      summarize([start, { ...payment, settles: true }], month, null, invoices).afterBills
    ).toBe(95000)
    expect(
      summarize([start, { ...payment, amount_cents: 18000 }], month, null, invoices)
        .afterBills
    ).toBe(82000)
  })
  it("keeps subtracting bills left open in earlier months, but not from before tracking began", () => {
    const earlier = ["2026-10", "2026-11", month].map((m) => ({ month: m, invoices }))
    const view = (rows: Entry[], limit: number | null = null) =>
      summarize(rows, "2027-01", limit, invoices, earlier)
    expect(view([start])).toMatchObject({
      outstanding: 15000,
      carried: [{ month, open: 15000 }],
      afterBills: 70000,
    })
    expect(view([start, payment])).toMatchObject({
      carried: [{ month, open: 10000 }],
      afterBills: 70000,
    })
    expect(view([start, { ...payment, settles: true }])).toMatchObject({
      carried: [],
      afterBills: 80000,
    })
    expect(view([])).toMatchObject({ carried: [], afterBills: null, outstanding: 15000 })
    // Seen from December itself, only December counts.
    expect(summarize([start], month, null, invoices, earlier).afterBills).toBe(85000)
  })
  it("adds the salary until the balance has it", () => {
    const view = (rows: Entry[], seen = month, day = 30) =>
      summarize(rows, seen, null, invoices, [{ month, invoices }], undefined, {
        amount_cents: 450000,
        day,
      })
    const paid = (time: string, category: Entry["category"] = "Salário") => ({
      ...entry("income", 450000, time),
      category,
    })
    // 1000 + 4500 - 150 de fatura. A despesa do dia a dia só sai do saldo.
    expect(view([start])).toMatchObject({ paydays: ["2026-12-30"], afterBills: 535000 })
    expect(view([start, market]).afterBills).toBe(527000)
    // Each later month brings its own salary and bills.
    expect(view([start], "2027-01")).toMatchObject({
      paydays: ["2026-12-30", "2027-01-30"],
      afterBills: 970000,
    })
    // Recorded as income, even if it came early, or already in a newer balance.
    for (const time of ["12-28T09:00", "12-30T09:00"])
      expect(view([start, paid(time)])).toMatchObject({ paydays: [], afterBills: 535000 })
    expect(view([start, entry("balance", 550000, "12-30T10:00")])).toMatchObject({
      paydays: [],
      afterBills: 535000,
    })
    // Other money coming in is not this salary, nor is a 13th paid on the 18th.
    expect(view([start, paid("12-30T09:00", "Outros")]).paydays).toHaveLength(1)
    expect(view([start, paid("12-18T09:00")]).paydays).toHaveLength(1)
    // Short months pay on their last day. Without a balance there is no forecast.
    expect(view([start], "2027-02").paydays.at(-1)).toBe("2027-02-28")
    expect(view([])).toMatchObject({ paydays: [], afterBills: null })
    expect(view([start], "2026-11").paydays).toEqual([])
  })
})
