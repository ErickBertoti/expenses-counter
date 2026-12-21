import {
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
}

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

export function summarize(
  entries: Entry[],
  month: string,
  limit: number | null,
  invoices: CardInvoiceSummary[]
) {
  const { estimated, last, intervals, ordered } = reconcile(entries)
  const movements = ordered
    .filter((e) => e.kind !== "balance" && e.occurred_at.startsWith(month))
    .reverse()
  const byCategory = categories
    .map((category) => ({
      category,
      total: movements.reduce(
        (sum, e) =>
          e.kind === "expense" && e.category === category ? sum + e.amount_cents : sum,
        0
      ),
    }))
    .filter((row) => row.total)
    .sort((a, b) => b.total - a.total)
  const spent = byCategory.reduce((sum, row) => sum + row.total, 0)
  const payments = entries.filter(
    (e) => e.kind === "payment" && e.invoice_month === month + "-01"
  )
  const bills = invoices.map((invoice) => {
    const matching = payments.filter((e) => e.card_id === invoice.card_id)
    const paid = matching.reduce((sum, e) => sum + e.amount_cents, 0)
    const open = matching.some((e) => e.settles)
      ? 0
      : Math.max(0, invoice.month_total_cents - paid)
    return { ...invoice, paid, open }
  })
  const outstanding = bills.reduce((sum, b) => sum + b.open, 0)
  const gaps = intervals.filter((i) => i.difference && i.to.occurred_at.startsWith(month))
  const unknownOut = gaps.reduce((sum, g) => sum - Math.min(0, g.difference), 0)
  return {
    estimated,
    last,
    gaps,
    unknownOut,
    bills,
    outstanding,
    afterBills: estimated === null ? null : estimated - outstanding,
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
