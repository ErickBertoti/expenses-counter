import { describe, expect, it } from "vitest"
import type { Entry } from "./ledger"
import {
  knownPeople,
  resolveSplit,
  sharedByEntry,
  summarizeReceivables,
  toSplitDraft,
  type Receivable,
  type SplitDraft,
} from "./receivables"

function draft(mode: SplitDraft["mode"], ...rows: [string, string?][]): SplitDraft {
  return { mode, rows: rows.map(([person, value = ""]) => ({ person, value })) }
}
function debt(id: string, person: string, amount_cents: number, source: Partial<Receivable>) {
  return {
    id,
    person,
    amount_cents,
    entry_id: null,
    purchase_id: null,
    description: null,
    since: null,
    ...source,
  }
}

describe("splitting an amount", () => {
  it("shares equally including me and keeps the leftover cents on my side", () => {
    expect(resolveSplit(draft("equal", ["Ana"], ["Beto"]), 10000)).toMatchObject({
      own: 3334,
      owed: 6666,
      error: null,
      parts: [
        { person: "Ana", amount_cents: 3333 },
        { person: "Beto", amount_cents: 3333 },
      ],
    })
  })
  it("accepts specific amounts and percentages, up to the whole amount", () => {
    expect(resolveSplit(draft("amount", ["Ana", "28,45"]), 5690).own).toBe(2845)
    expect(resolveSplit(draft("percent", ["Ana", "33,33%"]), 10000).owed).toBe(3333)
    expect(resolveSplit(draft("percent", ["Ana", "100"]), 5000)).toMatchObject({
      own: 0,
      error: null,
    })
  })
  it.each([
    ["no name", draft("equal", [" "]), 1000, "nome"],
    ["the same person twice", draft("equal", ["Ana"], ["ana "]), 1000, "duas vezes"],
    ["no total", draft("equal", ["Ana"]), null, "valor total"],
    ["parts above the total", draft("amount", ["Ana", "6"], ["Beto", "5"]), 1000, "somam mais"],
    ["a part left blank", draft("amount", ["Ana", "6"], ["Beto"]), 1000, "parte de cada"],
    ["a zero part", draft("amount", ["Ana", "0"]), 1000, "parte de cada"],
    ["more than 100%", draft("percent", ["Ana", "101"]), 1000, "parte de cada"],
    ["less than a cent each", draft("equal", ["Ana"], ["Beto"]), 2, "pequeno demais"],
  ])("refuses %s without returning any part", (_, split, total, message) => {
    const { error, parts } = resolveSplit(split, total)
    expect(error).toContain(message)
    expect(parts).toEqual([])
  })
  it("saves nothing different when a saved split is opened and closed", () => {
    for (const amounts of [[3333, 3333], [5000, 1], []]) {
      const saved = amounts.map((amount_cents, i) => ({
        id: String(i),
        person: "P" + i,
        amount_cents,
      }))
      expect(resolveSplit(toSplitDraft(saved, 10000), 10000).parts).toEqual(saved)
    }
  })
})

describe("what people owe me", () => {
  const expense: Entry = {
    id: "pizza",
    kind: "expense",
    occurred_at: "2026-12-12T20:00:00",
    amount_cents: 9000,
    included: false,
    category: "Lazer",
    description: "Pizza",
    card_id: null,
    invoice_month: null,
    settles: false,
    receivable_id: null,
  }
  const paid = (receivable_id: string, amount_cents: number): Entry => ({
    ...expense,
    id: receivable_id + amount_cents,
    kind: "income",
    amount_cents,
    receivable_id,
  })
  const purchase = {
    id: "game",
    description: "Jogo",
    purchase_date: "2026-12-09",
    is_disabled: false,
  }
  const rows = [
    debt("1", "Ana", 3000, { entry_id: "pizza" }),
    debt("2", "Beto", 3000, { entry_id: "pizza" }),
    debt("3", "ana", 2845, { purchase_id: "game" }),
    debt("4", "Caio", 1000, { description: "Uber", since: "2026-11-01" }),
  ]

  it("groups by person, oldest first, and takes name and date from the source", () => {
    const { open, people, settled } = summarizeReceivables(rows, [expense], [purchase])
    expect(open).toBe(9845)
    expect(settled).toEqual([])
    expect(
      people.map((p) => [p.open, p.items.map((i) => `${i.label} ${i.date}`)])
    ).toEqual([
      [5845, ["Jogo 2026-12-09", "Pizza 2026-12-12"]],
      [3000, ["Pizza 2026-12-12"]],
      [1000, ["Uber 2026-11-01"]],
    ])
  })
  it("subtracts partial payments and moves a debt out once it is fully paid", () => {
    const entries = [expense, paid("1", 1000), paid("2", 2000), paid("2", 1500)]
    const { open, people, settled } = summarizeReceivables(rows, entries, [purchase])
    expect(open).toBe(5845)
    expect(people.map((p) => p.person)).toEqual(["ana", "Caio"])
    expect(people[0].items[1]).toMatchObject({ received: 1000, open: 2000 })
    expect(settled).toMatchObject([{ person: "Beto", received: 3500, open: 0 }])
  })
  it("adds up what others owe per expense and suggests each name once", () => {
    expect([...sharedByEntry(rows)]).toEqual([["pizza", 6000]])
    expect(knownPeople(rows)).toEqual(["ana", "Beto", "Caio"])
  })
})
