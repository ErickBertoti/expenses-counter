import { describe, expect, it } from "vitest"

import { buildDashboardAnalytics } from "./analytics"
import {
  buildCardInvoiceSummaries,
  countCardUsage,
  formatCardSchedule,
  getCardDueDate,
  suggestFirstInstallmentMonth,
} from "./cards"
import { categories, normalizeTime, parseBalance, summarize, type Entry } from "./ledger"
import { buildMonthlyExportModel, buildMonthlyExportText } from "./monthly-export"
import { sortPurchases, type PurchaseSortKey, type SortDirection } from "./purchase-sorting"
import {
  addMonthsToMonthKey,
  buildMonthlyBreakdowns,
  buildMonthlyExpenseWithCard,
  buildMonthlySummaries,
  buildPurchaseWithProgress,
  compareMonthKeys,
  emptyMonthlyBreakdown,
  filterMonthlyExpenses,
  filterPurchases,
  formatCentsForInput,
  formatCurrencyFromCents,
  formatDateLabel,
  formatMonthLabel,
  getCurrentDateValue,
  getMonthlyExpensePeriodLabel,
  isValidDateValue,
  isValidInstallmentSchedule,
  isValidMonthKey,
  parseCurrencyInputToCents,
  shouldIncludeDisabledInAnalytics,
  sortMonthlyExpensesForDashboard,
  sortPurchasesForDashboard,
  splitInstallments,
} from "./purchases"
import {
  knownPeople,
  resolveSplit,
  sharedByEntry,
  summarizeReceivables,
  toSplitDraft,
  type Receivable,
  type SplitDraft,
} from "./receivables"
import type {
  CardRecord,
  DashboardFilters,
  MonthlyExpenseRecord,
  PurchaseRecord,
} from "./types"

/**
 * The iOS app repeats these rules in Swift (`ios/FinanceKit`). This test writes what the
 * site calculates to JSON files that the Swift tests also read, so a rule changed on only
 * one side fails a test. After changing a rule on purpose, run `npm test -- -u` and then
 * `swift test` in `ios/FinanceKit`.
 */
const FIXTURES = "../../ios/FinanceKit/Tests/FinanceCoreTests/Fixtures"

/** One case per line, so a changed rule shows up as the cases it changed. */
function matchFixture(name: string, value: Record<string, unknown>) {
  const fields = Object.entries(value).map(([key, field]) => {
    const text = Array.isArray(field)
      ? "[\n" + field.map((row) => JSON.stringify(row)).join(",\n") + "\n]"
      : JSON.stringify(field)
    return `${JSON.stringify(key)}: ${text}`
  })
  return expect("{\n" + fields.join(",\n") + "\n}\n").toMatchFileSnapshot(
    `${FIXTURES}/${name}.json`
  )
}

/** Same sequence on every run, so the files only change when a rule does. */
function createRandom(seed: number) {
  let state = seed
  const next = () => {
    state = (state + 0x6d2b79f5) | 0
    let t = Math.imul(state ^ (state >>> 15), 1 | state)
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
  const int = (min: number, max: number) => min + Math.floor(next() * (max - min + 1))
  return {
    int,
    chance: (probability: number) => next() < probability,
    pick: <T>(items: readonly T[]) => items[int(0, items.length - 1)],
  }
}

const pad = (value: number, size = 2) => String(value).padStart(size, "0")
const CURRENT = "2026-12"
const NOW = "2026-12-22T15:30:00.000"

function createScenario(seed: number) {
  const { int, chance, pick } = createRandom(seed)
  const id = (kind: string, n: number) => `${kind}-${pad(n, 3)}`
  const stamp = "2026-01-01T00:00:00+00:00"
  const user_id = "user"
  const day = (offset: number) =>
    new Date(Date.UTC(2026, 11, 22 + offset)).toISOString().slice(0, 10)

  const cards: CardRecord[] = Array.from({ length: int(1, 4) }, (_, n) => ({
    id: id("card", n),
    user_id,
    name: pick(["Azul", "Verde", "Água", "Ouro"]) + " " + n,
    is_default: n === 0,
    closing_day: chance(0.6) ? int(1, 31) : null,
    due_day: chance(0.7) ? int(1, 31) : null,
    is_archived: n > 0 && chance(0.3),
    created_at: stamp,
    updated_at: stamp,
  }))
  const purchases: PurchaseRecord[] = Array.from({ length: int(0, 9) }, (_, n) => {
    const purchase_date = day(-int(0, 500))
    return {
      id: id("purchase", n),
      user_id,
      card_id: pick(cards).id,
      description: pick(["Tênis", "tablet", "Óculos", "Ônibus", "Zíper", "Árvore"]) + " " + n,
      purchase_date,
      first_installment_month:
        addMonthsToMonthKey(purchase_date.slice(0, 7), int(0, 2)) + "-01",
      installment_count: pick([1, 1, 2, 3, 6, 10, 12, 24]),
      total_amount_cents: int(100, 900000),
      notes: chance(0.2) ? "Nota" : null,
      is_disabled: chance(0.15),
      created_at: stamp,
      updated_at: stamp,
    }
  })
  const monthlyExpenses: MonthlyExpenseRecord[] = Array.from({ length: int(0, 5) }, (_, n) => {
    const start = addMonthsToMonthKey(CURRENT, -int(-2, 14))
    return {
      id: id("monthly", n),
      user_id,
      card_id: pick(cards).id,
      description: "Mensal " + n,
      amount_cents: int(500, 30000),
      start_month: start + "-01",
      end_month: chance(0.4) ? addMonthsToMonthKey(start, int(0, 18)) + "-01" : null,
      notes: null,
      is_disabled: chance(0.15),
      created_at: stamp,
      updated_at: stamp,
    }
  })

  const entries: Entry[] = []
  const times = new Set<string>()
  const base = {
    included: false,
    category: null,
    description: null,
    card_id: null,
    invoice_month: null,
    settles: false,
    receivable_id: null,
  }
  for (let n = 0, count = int(0, 40); n < count; n++) {
    const kind = pick(["balance", "expense", "expense", "expense", "income", "payment"] as const)
    const balances = entries.filter((entry) => entry.kind === "balance")
    const included = kind !== "balance" && balances.length > 0 && chance(0.2)
    // PostgREST drops trailing zeros from the fraction, so all three shapes appear.
    const occurred_at = included
      ? pick(balances).occurred_at
      : day(-int(0, 100)) +
        `T${pad(int(0, 14))}:${pad(int(0, 59))}:${pad(int(0, 59))}` +
        pick(["", "", ".5", ".25", ".125"])
    if (kind === "balance") {
      if (times.has(normalizeTime(occurred_at))) continue
      times.add(normalizeTime(occurred_at))
    }
    entries.push({
      ...base,
      id: id("entry", n),
      kind,
      occurred_at,
      included,
      amount_cents: kind === "balance" ? int(-20000, 500000) : int(1, 60000),
      ...(kind === "expense" || kind === "income"
        ? { description: "Lançamento " + n, category: pick(categories) }
        : {}),
      ...(kind === "payment"
        ? {
            card_id: pick(cards).id,
            invoice_month: addMonthsToMonthKey(CURRENT, -int(0, 3)) + "-01",
            settles: chance(0.25),
          }
        : {}),
    })
  }

  const receivables: Receivable[] = []
  const people = ["Bia", "bia ", "Caio", "Érica", "Dora"]
  for (const entry of entries.filter((e) => e.kind === "expense" && chance(0.3)))
    receivables.push({
      id: id("debt", receivables.length),
      person: pick(people),
      amount_cents: int(1, entry.amount_cents),
      entry_id: entry.id,
      purchase_id: null,
      description: null,
      since: null,
    })
  for (const purchase of purchases.filter(() => chance(0.3)))
    receivables.push({
      id: id("debt", receivables.length),
      person: pick(people),
      amount_cents: int(1, purchase.total_amount_cents),
      entry_id: null,
      purchase_id: purchase.id,
      description: null,
      since: null,
    })
  for (let n = int(0, 3); n > 0; n--)
    receivables.push({
      id: id("debt", receivables.length),
      person: pick(people),
      amount_cents: int(100, 50000),
      entry_id: null,
      purchase_id: null,
      description: "Cobrança " + n,
      since: day(-int(0, 90)),
    })
  for (const debt of receivables.filter(() => chance(0.5)))
    entries.push({
      ...base,
      id: id("receipt", entries.length),
      kind: "income",
      occurred_at: day(-int(0, 30)) + "T13:00:00",
      amount_cents: chance(0.5) ? debt.amount_cents : int(1, debt.amount_cents),
      description: "Recebimento",
      category: "Outros",
      receivable_id: debt.id,
    })

  const limits = [-3, -1, 0, 2]
    .filter(() => chance(0.5))
    .map((offset) => ({
      month: addMonthsToMonthKey(CURRENT, offset) + "-01",
      amount_cents: int(0, 300000),
    }))
  const month = pick([CURRENT, CURRENT, "2026-11", "2026-10", "2027-01"])
  const filters = {
    query: chance(0.3) ? pick(["ÁR", "tênis", "o", "mensal", "nada"]) : "",
    status: chance(0.5) ? pick(["active", "completed", "disabled"] as const) : null,
    cardID: chance(0.3) ? pick(cards).id : null,
    includesDisabled: chance(0.3),
    onlyThisMonth: chance(0.4),
  }
  const salary = chance(0.7)
    ? { amount_cents: int(100000, 900000), day: pick([5, 20, 25, 30, 31]) }
    : null
  if (salary && chance(0.5))
    entries.push({
      ...base,
      id: id("salary", entries.length),
      kind: "income",
      occurred_at: day(-int(0, 30)) + "T09:00:00",
      amount_cents: salary.amount_cents,
      description: "Salário",
      category: "Salário",
    })
  return {
    month,
    cards,
    purchases,
    monthlyExpenses,
    entries,
    receivables,
    limits,
    salary,
    filters,
  }
}

const sorts: Record<string, [PurchaseSortKey, SortDirection] | null> = {
  standard: null,
  installment: ["installment", "descending"],
  total: ["total", "descending"],
  remaining: ["remaining", "descending"],
  duration: ["duration", "descending"],
  completion: ["completion", "ascending"],
  name: ["purchase", "ascending"],
}

/** The same steps as `gastos/page.tsx`, `receber/page.tsx` and `getDashboardData`. */
function calculate(input: ReturnType<typeof createScenario>) {
  const { month, cards, entries, receivables } = input
  const names = new Map(cards.map((card) => [card.id, card.name]))
  const purchases = input.purchases.map((purchase) =>
    buildPurchaseWithProgress(purchase, names.get(purchase.card_id) ?? "Cartão", CURRENT)
  )
  const monthlyExpenses = input.monthlyExpenses.map((expense) =>
    buildMonthlyExpenseWithCard(expense, names.get(expense.card_id) ?? "Cartão")
  )
  const breakdowns = buildMonthlyBreakdowns({
    focusMonth: month,
    referenceMonthKey: CURRENT,
    purchases,
    monthlyExpenses,
  })
  const breakdown =
    breakdowns.find((row) => row.month === month) ?? emptyMonthlyBreakdown(month)
  const invoices = buildCardInvoiceSummaries({ breakdown, cards, purchases })
  const limit = input.limits.filter((row) => row.month <= month + "-01").at(-1) ?? null
  const summary = summarize(
    entries,
    month,
    limit?.amount_cents ?? null,
    invoices,
    breakdowns
      .filter((row) => compareMonthKeys(row.month, month) < 0)
      .map((row) => ({
        month: row.month,
        invoices: buildCardInvoiceSummaries({ breakdown: row, cards, purchases }),
      })),
    sharedByEntry(receivables),
    input.salary
  )
  const owed = summarizeReceivables(receivables, entries, input.purchases)

  const filters: DashboardFilters = {
    query: input.filters.query,
    status: input.filters.status ?? "all",
    includeDisabled: input.filters.includesDisabled,
    month: input.filters.onlyThisMonth ? month : "",
    cardId: input.filters.cardID ?? "",
    view: "summary",
    editId: "",
    monthlyEditId: "",
    flash: "",
  }
  const listed = sortPurchasesForDashboard(filterPurchases(purchases, filters))
  const everyMonth = { ...filters, month: "" }
  const counted = {
    purchases: filterPurchases(purchases, everyMonth),
    monthlyExpenses: filterMonthlyExpenses(monthlyExpenses, everyMonth),
  }
  const window = {
    focusMonth: month,
    includeDisabled: shouldIncludeDisabledInAnalytics(filters),
    referenceMonthKey: CURRENT,
  }
  const filteredBreakdowns = buildMonthlyBreakdowns({ ...counted, ...window })
  const analytics = buildDashboardAnalytics({
    breakdowns: filteredBreakdowns,
    currentMonth: CURRENT,
    focusBreakdown:
      filteredBreakdowns.find((row) => row.month === month) ?? emptyMonthlyBreakdown(month),
    focusMonth: month,
    purchases: counted.purchases,
    summaries: buildMonthlySummaries(counted.purchases, counted.monthlyExpenses, window),
  })
  const item = (row: (typeof owed)["settled"][number]) => ({
    id: row.id,
    label: row.label,
    date: row.date,
    received: row.received,
    open: row.open,
    disabled: row.disabled,
    receipts: row.receipts.map((receipt) => receipt.id),
  })
  return {
    purchases: sortPurchasesForDashboard(purchases).map((row) => ({
      id: row.id,
      status: row.status,
      paidInstallments: row.paid_installments,
      remainingCents: row.remaining_amount_cents,
      completionMonth: row.completion_month,
    })),
    monthlyExpenses: sortMonthlyExpensesForDashboard(monthlyExpenses).map((row) => ({
      id: row.id,
      period: getMonthlyExpensePeriodLabel(row),
    })),
    breakdowns: breakdowns.map((row) => ({
      month: row.month,
      totalCents: row.total_amount_cents,
      installmentCents: row.installment_total_cents,
      monthlyCents: row.monthly_total_cents,
      itemCount: row.item_count,
    })),
    lineItems: breakdown.line_items.map((row) => ({
      id: row.id,
      cents: row.amount_cents,
      installment: row.installment_index ?? null,
    })),
    invoices: invoices.map((row) => ({
      cardID: row.card_id,
      dueDate: row.due_date,
      monthCents: row.month_total_cents,
      itemCount: row.item_count,
      remainingCents: row.remaining_amount_cents,
    })),
    summary: {
      estimated: summary.estimated,
      last: summary.last?.id ?? null,
      gaps: summary.gaps.map((gap) => ({
        from: gap.from.id,
        to: gap.to.id,
        difference: gap.difference,
      })),
      unknownOut: summary.unknownOut,
      bills: summary.bills.map((bill) => ({
        cardID: bill.card_id,
        paid: bill.paid,
        open: bill.open,
      })),
      outstanding: summary.outstanding,
      carried: summary.carried,
      paydays: summary.paydays,
      afterBills: summary.afterBills,
      balances: summary.balances.map((entry) => entry.id),
      movements: summary.movements.map((entry) => ({ id: entry.id, own: entry.own })),
      byCategory: summary.byCategory,
      spent: summary.spent,
      free: summary.free,
      limit: summary.limit,
    },
    receivables: {
      open: owed.open,
      people: owed.people.map((group) => ({
        person: group.person,
        open: group.open,
        items: group.items.map(item),
      })),
      settled: owed.settled.map(item),
      known: knownPeople(receivables),
    },
    filtered: {
      remainingCents: listed.reduce(
        (total, row) =>
          row.status === "disabled" && !window.includeDisabled
            ? total
            : total + row.remaining_amount_cents,
        0
      ),
      activePurchases: listed.filter((row) => row.status === "active").length,
      activeMonthlyExpenses: filterMonthlyExpenses(monthlyExpenses, filters).filter(
        (row) => !row.is_disabled
      ).length,
      sorts: Object.fromEntries(
        Object.entries(sorts).map(([name, sort]) => [
          name,
          sortPurchases(listed, month, sort?.[0] ?? null, sort?.[1] ?? "ascending").map(
            (row) => row.id
          ),
        ])
      ),
      reversedSorts: Object.fromEntries(
        Object.entries(sorts).flatMap(([name, sort]) =>
          sort
            ? [
                [
                  name,
                  sortPurchases(
                    listed,
                    month,
                    sort[0],
                    sort[1] === "ascending" ? "descending" : "ascending"
                  ).map((row) => row.id),
                ],
              ]
            : []
        )
      ),
      monthlyExpenses: sortMonthlyExpensesForDashboard(
        filterMonthlyExpenses(monthlyExpenses, filters)
      ).map((row) => row.id),
      timeline: analytics.timeline.map((point) => ({
        month: point.month,
        label: point.shortLabel,
        totalCents: point.totalAmountCents,
        installmentCents: point.installmentTotalCents,
        monthlyCents: point.monthlyTotalCents,
        itemCount: point.itemCount,
        top: point.topItemDescription,
      })),
      impacts: analytics.monthlyImpacts.map((item) => ({
        description: item.description,
        detail: item.detail,
        cents: item.amountCents,
        percentage: item.percentage,
        isOther: item.isOther,
      })),
      rankings: Object.fromEntries(
        Object.entries(analytics.rankings).map(([key, rows]) => [key, rows.map((row) => row.id)])
      ),
      peak: analytics.insights.peak?.month ?? null,
      nextDrop: analytics.insights.nextDrop && {
        from: analytics.insights.nextDrop.fromMonth,
        to: analytics.insights.nextDrop.toMonth,
        cents: analytics.insights.nextDrop.amountCents,
        leaving: analytics.insights.nextDrop.departingItems,
      },
      percentages: [
        analytics.focusComposition.installmentPercentage,
        analytics.focusComposition.monthlyPercentage,
      ],
      byCard: analytics.cardComposition.map((card) => ({
        id: card.card_id,
        cents: card.total_amount_cents,
        itemCount: card.item_count,
      })),
      rows: analytics.monthlyRows.map((row) => ({
        month: row.month,
        change: row.deltaAmountCents,
        percentage: row.deltaPercentage,
      })),
    },
    exportText: buildMonthlyExportText(
      buildMonthlyExportModel({ breakdown, monthlyExpenses, purchases })
    ),
    schedules: cards.map(formatCardSchedule),
    usage: countCardUsage(
      input.purchases,
      input.monthlyExpenses,
      entries.flatMap((entry) => (entry.card_id ? [{ card_id: entry.card_id }] : []))
    ),
  }
}

describe("fixtures shared with the iOS app", () => {
  it("matches typed and formatted amounts", async () => {
    const typed = [
      "", " ", "0", "0,00", "5", "12,3", "12,34", "12.34", "12,345", "1.234", "1,234",
      "1.234,56", "1,234.56", "1.234.567,89", "1.234,567", "1.23,45", "12.34.56", "1,2,3",
      "R$ 10", "r$10,5", "R$", "10 reais", "-5", "-50,00", "R$ -50,00", "-R$ 50,00", "- 5",
      ",50", "50,", "1..000", "0012,10", "1.234,5", "21474836,47", "21474836,48",
      "99999999999999999999", "１２", "1 000",
    ]
    const cents = [0, 1, 99, 100, 1050, 123456, 100000000, 2147483647, -1, -5000, -123456]
    await matchFixture("amounts", {
      typed: typed.map((text) => ({
        text,
        amount: parseCurrencyInputToCents(text),
        balance: parseBalance(text) || (parseBalance(text) === null ? null : 0),
      })),
      cents: cents.map((value) => ({
        value,
        input: formatCentsForInput(value),
        currency: formatCurrencyFromCents(value),
      })),
    })
  })

  it("matches dates, months and installments", async () => {
    const days = [1, 2, 10, 15, 28, 29, 30, 31]
    const dates = ["2026-01-31", "2026-02-28", "2028-02-29", "2026-04-30", "2026-12-15"]
    await matchFixture("calendar", {
      months: ["2026-01", "2026-12", "2026-13", "2026-00", "0000-01", "0001-01", "26-01", "2026-1", "x"]
        .map((text) => ({
          text,
          valid: isValidMonthKey(text),
          label: isValidMonthKey(text) ? formatMonthLabel(text) : null,
        })),
      dates: ["2026-02-28", "2026-02-29", "2028-02-29", "2026-04-31", "2026-1-01", "2026-12-22", "x"]
        .map((text) => ({
          text,
          valid: isValidDateValue(text),
          label: isValidDateValue(text) ? formatDateLabel(text) : null,
        })),
      add: [-25, -12, -1, 0, 1, 11, 12, 119].flatMap((delta) =>
        ["2026-01", "2026-12"].map((month) => ({
          month,
          delta,
          result: addMonthsToMonthKey(month, delta),
        }))
      ),
      // Both sides of midnight in São Paulo, whatever the time zone of the machine.
      today: ["2026-12-22T02:59:59Z", "2026-12-22T03:00:00Z", "2027-01-01T01:00:00Z"].map(
        (instant) => ({ instant, day: getCurrentDateValue(new Date(instant)) })
      ),
      installments: [
        [100, 3], [1, 1], [1, 3], [459990, 10], [999, 120], [2147483647, 7],
      ].map(([total, count]) => ({ total, count, parts: splitInstallments(total, count) })),
      schedules: [
        ["2026-01", 1], ["2026-01", 120], ["2026-01", 121], ["2026-01", 0], ["9999-12", 2],
      ].map(([month, count]) => ({
        month,
        count,
        valid: isValidInstallmentSchedule(month as string, count as number),
      })),
      dueDates: dates.flatMap((date) =>
        days.map((day) => ({
          month: date.slice(0, 7),
          day,
          result: getCardDueDate(date.slice(0, 7), day),
        }))
      ),
      suggestions: dates.flatMap((date) =>
        days.flatMap((closing) =>
          [null, 5, 31].map((due) => ({
            date,
            closing,
            due,
            result: suggestFirstInstallmentMonth(date, { closing_day: closing, due_day: due }),
          }))
        )
      ),
    })
  })

  it("matches how an amount is split", async () => {
    const rows = (...items: [string, string?][]): SplitDraft["rows"] =>
      items.map(([person, value = ""]) => ({ person, value }))
    const cases: [SplitDraft["mode"], SplitDraft["rows"], number | null][] = [
      ["equal", [], 1000],
      ["equal", rows(["Ana"]), 10000],
      ["equal", rows(["Ana"], ["Beto"]), 10000],
      ["equal", rows(["Ana"], ["Beto"]), 2],
      ["equal", rows(["Ana"]), null],
      ["equal", rows([" "]), 1000],
      ["equal", rows(["Ana"], [" ana "]), 1000],
      ["equal", rows(["Érica"], ["érica"]), 1000],
      ["amount", rows(["Ana", "28,45"]), 5690],
      ["amount", rows(["Ana", "28,45"], ["Beto", ""]), 5690],
      ["amount", rows(["Ana", "60"]), 5690],
      ["amount", rows(["Ana", "10"]), null],
      ["percent", rows(["Ana", "33,33%"]), 10000],
      ["percent", rows(["Ana", "12.5"], ["Beto", "50 %"]), 333],
      ["percent", rows(["Ana", "0,5"]), 100],
      ["percent", rows(["Ana", "0,49"]), 100],
      ["percent", rows(["Ana", "100"]), 5000],
      ["percent", rows(["Ana", "101"]), 5000],
      ["percent", rows(["Ana", "1,234"]), 5000],
    ]
    const saved: [number[], number][] = [
      [[], 1000],
      [[3333, 3333], 10000],
      [[3333, 3334], 10000],
      [[5000], 10000],
      [[2500], 10000],
    ]
    await matchFixture("splits", {
      resolve: cases.map(([mode, items, total]) => {
        const { amounts, owed, own, parts, error } = resolveSplit({ mode, rows: items }, total)
        return { mode, rows: items, total, amounts, owed, own, error, parts }
      }),
      drafts: saved.map(([amounts, total]) => {
        const parts = amounts.map((amount_cents, n) => ({ id: "p" + n, person: "P" + n, amount_cents }))
        return { amounts, total, draft: toSplitDraft(parts, total) }
      }),
    })
  })

  it("matches every total on the three tabs", async () => {
    const scenarios = Array.from({ length: 30 }, (_, seed) => createScenario(seed + 1))
    await matchFixture("finances", {
      current: CURRENT,
      now: NOW,
      scenarios: scenarios.map((input) => ({ input, expected: calculate(input) })),
    })
  })
})
