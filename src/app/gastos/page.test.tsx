import type { ReactElement } from "react"
import { beforeEach, expect, it, vi } from "vitest"
import { createClient } from "@/lib/server"
import type { Summary } from "@/lib/ledger"
import { fakeClient } from "./fake-client"
import ExpensesPage from "./page"

vi.mock("@/lib/server", () => ({ createClient: vi.fn() }))
vi.mock("@/lib/account-data", () => ({
  readEntries: async () => [],
  readReceivables: async () => [],
}))
vi.mock("@/lib/dashboard", () => ({
  getCardData: async () => ({
    cards: [],
    purchasesWithProgress: [],
    monthlyExpensesWithCard: [],
  }),
}))
vi.mock("./expenses", () => ({ Expenses: () => null }))

beforeEach(() => {
  const limit = (month: string, amount_cents: number, user_id = "owner") => ({
    user_id,
    month: month + "-01",
    amount_cents,
  })
  vi.mocked(createClient).mockResolvedValue(
    fakeClient({
      spending_limits: [
        limit("2027-03", 80000),
        limit("2026-12", 100000),
        limit("2027-01", 1, "someone"),
      ],
    })
  )
})

it.each([
  ["2026-11", null, null],
  ["2026-12", 100000, "2026-12"],
  ["2027-02", 100000, "2026-12"],
  ["2027-03", 80000, "2027-03"],
  ["2028-01", 80000, "2027-03"],
])("in %s uses the latest limit set until then", async (month, amount, since) => {
  const page = (await ExpensesPage({
    searchParams: Promise.resolve({ month }),
  })) as ReactElement<{ children: ReactElement[] }>
  const props = page.props.children[1].props as {
    summary: Summary
    limitMonth: string | null
  }
  expect(props.summary.limit).toBe(amount)
  expect(props.limitMonth).toBe(since)
})
