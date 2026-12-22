import { getCardDueDate as dayInMonth } from "./cards"
import {
  addMonthsToMonthKey,
  APP_TIME_ZONE,
  getCurrentDateValue,
  parseCurrencyInputToCents,
} from "./purchases"
import type { CardInvoiceSummary } from "./types"

export const categories = [
  "Alimentação",
  "Mercado",
  "Transporte",
  "Casa",
  "Saúde",
  "Lazer",
  "Salário",
  "Outros",
] as const

export type Entry = {
  id: string
  kind: "income" | "expense" | "payment" | "balance"
  occurred_at: string
  amount_cents: number
  included: boolean
  category: (typeof categories)[number] | null
  description: string | null
  card_id: string | null
  invoice_month: string | null
  settles: boolean
  /** Set on an income that is someone paying back what they owe. */
  receivable_id: string | null
}

/** What lands in the account every month, on `day` or on the month's last day. */
export type Salary = { amount_cents: number; day: number }

export function parseBalance(raw: string) {
  const value = raw.trim().replace(/^R\$\s*/i, "")
  const negative = value.startsWith("-")
  const cents = parseCurrencyInputToCents(negative ? value.slice(1) : value)
  return negative && cents ? -cents : cents
}

const clock = new Intl.DateTimeFormat("en-GB", {
  timeZone: APP_TIME_ZONE,
  hourCycle: "h23",
  hour: "2-digit",
  minute: "2-digit",
  second: "2-digit",
  fractionalSecondDigits: 3,
})
export function localTime(date: Date) {
  return getCurrentDateValue(date) + "T" + clock.format(date)
}

// Postgres may omit trailing fractional zeros. Keep wall times comparable without
// parsing them in the browser's or the server's own time zone.
export function normalizeTime(time: string) {
  return time.slice(0, 19) + "." + (time.split(".")[1] ?? "").padEnd(3, "0")
}

export function flow(entry: Entry) {
  return entry.kind === "balance"
    ? 0
    : entry.kind === "income"
      ? entry.amount_cents
      : -entry.amount_cents
}

function rank(entry: Entry) {
  return entry.kind === "balance" ? 1 : entry.included ? 0 : 2
}

export function reconcile(entries: Entry[]) {
  const ordered = [...entries].sort(
    (a, b) =>
      normalizeTime(a.occurred_at).localeCompare(normalizeTime(b.occurred_at)) ||
      rank(a) - rank(b)
  )
  let estimated: number | null = null
  let last: Entry | null = null
  const intervals: { from: Entry; to: Entry; difference: number }[] = []
  for (const entry of ordered) {
    if (entry.kind === "balance") {
      if (last && estimated !== null)
        intervals.push({
          from: last,
          to: entry,
          difference: entry.amount_cents - estimated,
        })
      estimated = entry.amount_cents
      last = entry
    } else if (estimated !== null) {
      estimated += flow(entry)
    }
  }
  return { estimated, last, intervals, ordered }
}

/** A month's invoices with what was already paid on each and what is still open. */
function settle(entries: Entry[], month: string, invoices: CardInvoiceSummary[]) {
  const payments = entries.filter(
    (e) => e.kind === "payment" && e.invoice_month === month + "-01"
  )
  return invoices.map((invoice) => {
    const matching = payments.filter((e) => e.card_id === invoice.card_id)
    const paid = matching.reduce((sum, e) => sum + e.amount_cents, 0)
    const open = matching.some((e) => e.settles)
      ? 0
      : Math.max(0, invoice.month_total_cents - paid)
    return { ...invoice, paid, open }
  })
}

function totalOpen(bills: { open: number }[]) {
  return bills.reduce((sum, bill) => sum + bill.open, 0)
}

const DAY = 86400000

/**
 * The paydays up to `month` whose salary is not in the estimated balance yet. A balance
 * reported on the payday or later already has it, and so does one with a "Salário"
 * income recorded up to 5 days away, because weekends and holidays move the payment.
 */
function pendingPaydays(
  ordered: Entry[],
  last: Entry | null,
  month: string,
  salary: Salary | null
) {
  const paydays: string[] = []
  if (!last || !salary) return paydays
  const reported = last.occurred_at.slice(0, 10)
  const received = ordered
    .filter((e) => e.kind === "income" && e.category === "Salário")
    .map((e) => Date.parse(e.occurred_at.slice(0, 10)))
  for (let m = reported.slice(0, 7); m <= month; m = addMonthsToMonthKey(m, 1)) {
    const payday = dayInMonth(m, salary.day)
    if (
      payday &&
      payday > reported &&
      !received.some((time) => Math.abs(time - Date.parse(payday)) <= 5 * DAY)
    )
      paydays.push(payday)
  }
  return paydays
}

/**
 * `earlier` holds the invoices of the months before `month`. Bills from before the
 * first reported balance are ignored: nothing was tracked then, so having no payment
 * on record does not mean they are still open. `shared` is how much of each expense
 * other people owe: it leaves the account, but it is not my spending.
 */
export function summarize(
  entries: Entry[],
  month: string,
  limit: number | null,
  invoices: CardInvoiceSummary[],
  earlier: { month: string; invoices: CardInvoiceSummary[] }[] = [],
  shared: Map<string, number> = new Map(),
  salary: Salary | null = null
) {
  const { estimated, last, intervals, ordered } = reconcile(entries)
  const movements = ordered
    .filter((e) => e.kind !== "balance" && e.occurred_at.startsWith(month))
    .map((e) => ({ ...e, own: e.amount_cents - (shared.get(e.id) ?? 0) }))
    .reverse()
  const byCategory = categories
    .map((category) => ({
      category,
      total: movements.reduce(
        (sum, e) =>
          e.kind === "expense" && e.category === category ? sum + e.own : sum,
        0
      ),
    }))
    .filter((row) => row.total)
    .sort((a, b) => b.total - a.total)
  const spent = byCategory.reduce((sum, row) => sum + row.total, 0)
  const bills = settle(entries, month, invoices)
  const outstanding = totalOpen(bills)
  const trackedSince = ordered
    .find((e) => e.kind === "balance")
    ?.occurred_at.slice(0, 7)
  const carried = earlier
    .filter((row) => trackedSince && row.month >= trackedSince && row.month < month)
    .map((row) => ({
      month: row.month,
      open: totalOpen(settle(entries, row.month, row.invoices)),
    }))
    .filter((row) => row.open)
    .sort((a, b) => a.month.localeCompare(b.month))
  const paydays = pendingPaydays(ordered, last, month, salary)
  const gaps = intervals.filter((i) => i.difference && i.to.occurred_at.startsWith(month))
  const unknownOut = gaps.reduce((sum, g) => sum - Math.min(0, g.difference), 0)
  return {
    estimated,
    last,
    gaps,
    unknownOut,
    bills,
    outstanding,
    carried,
    salary,
    paydays,
    afterBills:
      estimated === null
        ? null
        : estimated +
          paydays.length * (salary?.amount_cents ?? 0) -
          outstanding -
          totalOpen(carried),
    balances: ordered.filter((e) => e.kind === "balance").reverse(),
    movements,
    byCategory,
    spent,
    free: limit === null ? null : limit - spent,
    month,
    limit,
  }
}
export type Summary = ReturnType<typeof summarize>
