import { beforeEach, expect, it, vi } from "vitest"
import { createClient } from "@/lib/server"
import { revalidatePath } from "next/cache"
import { changeAccount } from "./actions"

vi.mock("@/lib/server", () => ({ createClient: vi.fn() }))
vi.mock("next/cache", () => ({ revalidatePath: vi.fn() }))

const query = {
  insert: vi.fn().mockReturnThis(),
  update: vi.fn().mockReturnThis(),
  delete: vi.fn().mockReturnThis(),
  upsert: vi.fn().mockReturnThis(),
  eq: vi.fn().mockReturnThis(),
  in: vi.fn().mockReturnThis(),
  select: vi.fn().mockReturnThis(),
  maybeSingle: vi.fn(),
}
const id = "0714c698-ce03-4743-b138-456819b65311"
const balance = {
  kind: "balance",
  occurred_at: "2025-01-10T12:00:00",
  amount_cents: "-100,50",
}
beforeEach(() => {
  vi.clearAllMocks()
  query.maybeSingle.mockResolvedValue({ data: { user_id: "owner" } })
  vi.mocked(createClient).mockResolvedValue({
    auth: { getUser: async () => ({ data: { user: { id: "owner" } } }) },
    from: () => query,
  } as unknown as Awaited<ReturnType<typeof createClient>>)
})
it("takes ownership from the session and revalidates both pages", async () => {
  expect(await changeAccount({ ...balance, user_id: "someone" })).toBeNull()
  expect(query.insert).toHaveBeenCalledWith(
    expect.objectContaining({ user_id: "owner", amount_cents: -10050 })
  )
  expect(revalidatePath).toHaveBeenCalledWith("/", "page")
  expect(revalidatePath).toHaveBeenCalledWith("/gastos", "page")
})
it("keeps payment date independent of invoice month", async () => {
  expect(
    await changeAccount({
      ...balance,
      kind: "payment",
      amount_cents: "30",
      card_id: id,
      invoice_month: "2024-12",
      included: true,
      settles: false,
    })
  ).toBeNull()
  expect(query.insert).toHaveBeenCalledWith(
    expect.objectContaining({
      amount_cents: 3000,
      invoice_month: "2024-12-01",
      occurred_at: "2025-01-10T12:00:00.000",
      included: true,
    })
  )
})
it("scopes changes and returns errors for missing records", async () => {
  query.maybeSingle.mockResolvedValue({ data: null })
  for (const input of [
    { ...balance, id },
    { kind: "delete", id },
  ]) {
    expect(await changeAccount(input)).toBeTruthy()
    expect(query.eq).toHaveBeenCalledWith("user_id", "owner")
    expect(query.eq).toHaveBeenCalledWith("id", id)
  }
  expect(revalidatePath).not.toHaveBeenCalled()
})
it("rejects impossible dates, negative cash flows and invalid limits", async () => {
  for (const input of [
    { ...balance, occurred_at: "2026-02-30T00:00:00" },
    {
      ...balance,
      kind: "expense",
      included: false,
      category: "Casa",
      description: "Luz",
    },
    { kind: "limit", month: "2026-12", amount_cents: "-1" },
  ]) {
    expect(await changeAccount(input)).toBeTruthy()
  }
  expect(createClient).not.toHaveBeenCalled()
})
