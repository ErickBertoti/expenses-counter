import type { Entry } from "./ledger"
import { formatCentsForInput, parseCurrencyInputToCents } from "./purchases"

/**
 * What one person owes: their part of an expense (`entry_id`) or of a card purchase
 * (`purchase_id`), or a debt on its own, which has its own description and date.
 */
export type Receivable = {
  id: string
  person: string
  amount_cents: number
  entry_id: string | null
  purchase_id: string | null
  description: string | null
  since: string | null
}

export type SplitPart = { id?: string; person: string; amount_cents: number }

export const splitModes = ["equal", "amount", "percent"] as const

/** The split as typed. The amounts are always worked out from it by `resolveSplit`. */
export type SplitDraft = {
  mode: (typeof splitModes)[number]
  rows: { id?: string; person: string; value: string }[]
}

export const NO_SPLIT: SplitDraft = { mode: "equal", rows: [] }
export const MAX_SPLIT_PEOPLE = 20

function personKey(person: string) {
  return person.trim().toLocaleLowerCase("pt-BR")
}

/** Everyone else pays the same rounded-down part, so the leftover cents stay with me. */
function equalPart(total: number, others: number) {
  return Math.floor(total / (others + 1))
}

function parsePercent(raw: string) {
  const value = raw.trim().replace(/\s*%$/, "").replace(",", ".")
  if (!/^\d{1,3}(\.\d{1,2})?$/.test(value)) return null
  const percent = Number(value)
  return percent > 0 && percent <= 100 ? percent : null
}

export function resolveSplit(
  { mode, rows }: SplitDraft,
  total: number | null
): {
  amounts: (number | null)[]
  owed: number
  own: number | null
  parts: SplitPart[]
  error: string | null
} {
  const amounts = rows.map(({ value }) => {
    if (mode === "amount") return parseCurrencyInputToCents(value) || null
    if (!total) return null
    if (mode === "equal") return equalPart(total, rows.length) || null
    const percent = parsePercent(value)
    return percent === null ? null : Math.round((total * percent) / 100) || null
  })
  const owed = amounts.reduce<number>((sum, amount) => sum + (amount ?? 0), 0)
  const people = rows.map((row) => personKey(row.person))
  let error: string | null = null
  if (!rows.length) error = null
  else if (people.includes("")) error = "Informe o nome de cada pessoa da divisão."
  else if (new Set(people).size < people.length)
    error = "A mesma pessoa aparece duas vezes na divisão."
  else if (!total) error = "Informe o valor total antes de dividir."
  else if (amounts.includes(null))
    error =
      mode === "equal"
        ? "O valor é pequeno demais para dividir entre tantas pessoas."
        : "Informe a parte de cada pessoa."
  else if (owed > total) error = "As partes das pessoas somam mais que o valor total."
  return {
    amounts,
    owed,
    own: total === null ? null : total - owed,
    parts: error
      ? []
      : rows.map((row, index) => ({
          id: row.id,
          person: row.person.trim(),
          amount_cents: amounts[index]!,
        })),
    error,
  }
}

/** Opens a saved split for editing, as equal parts whenever the amounts match them. */
export function toSplitDraft(
  parts: Pick<Receivable, "id" | "person" | "amount_cents">[],
  total: number
): SplitDraft {
  const equal = parts.every((p) => p.amount_cents === equalPart(total, parts.length))
  return {
    mode: equal ? "equal" : "amount",
    rows: parts.map(({ id, person, amount_cents }) => ({
      id,
      person,
      value: equal ? "" : formatCentsForInput(amount_cents),
    })),
  }
}

/** How much of each expense belongs to other people. */
export function sharedByEntry(receivables: Receivable[]) {
  const shared = new Map<string, number>()
  for (const { entry_id, amount_cents } of receivables)
    if (entry_id) shared.set(entry_id, (shared.get(entry_id) ?? 0) + amount_cents)
  return shared
}

/** Names already in use, to suggest the same spelling and keep one group per person. */
export function knownPeople(receivables: Pick<Receivable, "person">[]) {
  const names = new Map(receivables.map(({ person }) => [personKey(person), person]))
  return [...names.values()].sort((a, b) => a.localeCompare(b, "pt-BR"))
}

type Purchase = {
  id: string
  description: string
  purchase_date: string
  is_disabled: boolean
}

export function summarizeReceivables(
  receivables: Receivable[],
  entries: Entry[],
  purchases: Purchase[]
) {
  const entryById = new Map(entries.map((entry) => [entry.id, entry]))
  const purchaseById = new Map(purchases.map((purchase) => [purchase.id, purchase]))
  const items = receivables
    .map((receivable) => {
      const entry = entryById.get(receivable.entry_id ?? "") ?? null
      const purchase = purchaseById.get(receivable.purchase_id ?? "") ?? null
      const receipts = entries.filter((e) => e.receivable_id === receivable.id)
      const received = receipts.reduce((sum, e) => sum + e.amount_cents, 0)
      return {
        ...receivable,
        entry,
        disabled: purchase?.is_disabled ?? false,
        label:
          purchase?.description ?? entry?.description ?? receivable.description ?? "Compra",
        date:
          purchase?.purchase_date ??
          entry?.occurred_at.slice(0, 10) ??
          receivable.since ??
          "",
        receipts,
        received,
        open: Math.max(0, receivable.amount_cents - received),
      }
    })
    .sort((a, b) => a.date.localeCompare(b.date))

  const groups = new Map<string, { person: string; open: number; items: typeof items }>()
  for (const item of items) {
    if (!item.open) continue
    const key = personKey(item.person)
    const group = groups.get(key) ?? { person: item.person, open: 0, items: [] }
    group.open += item.open
    group.items.push(item)
    groups.set(key, group)
  }
  return {
    people: [...groups.values()].sort((a, b) => b.open - a.open),
    open: items.reduce((sum, item) => sum + item.open, 0),
    settled: items.filter((item) => !item.open).reverse(),
  }
}
export type ReceivablesSummary = ReturnType<typeof summarizeReceivables>
export type ReceivableItem = ReceivablesSummary["settled"][number]
