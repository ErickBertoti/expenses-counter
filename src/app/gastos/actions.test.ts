import { beforeEach, describe, expect, it, vi } from "vitest"
import { createClient } from "@/lib/server"
import { revalidatePath } from "next/cache"
import { changeAccount } from "./actions"
import { fakeClient } from "./fake-client"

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

describe("correcting the time of a balance", () => {
  const other = "1714c698-ce03-4743-b138-456819b65312"
  const at = (time: string) => `2025-01-10T${time}:00.000`
  function setup(fail?: Parameters<typeof fakeClient>[1]) {
    const base = { user_id: "owner", included: false, amount_cents: 5000 }
    const rows = [
      { ...base, id, kind: "balance", occurred_at: at("14:30"), amount_cents: 100000 },
      { ...base, id: "in", kind: "expense", occurred_at: at("14:30"), included: true },
      { ...base, id: "paid", kind: "payment", occurred_at: at("14:30"), included: true },
      { ...base, id: "after", kind: "expense", occurred_at: at("14:30") },
      { ...base, id: other, kind: "balance", occurred_at: at("08:00") },
      { ...base, id: "early", kind: "expense", occurred_at: at("08:00"), included: true },
      {
        ...base,
        id: "foreign",
        user_id: "someone",
        kind: "expense",
        occurred_at: at("14:30"),
        included: true,
      },
    ]
    vi.mocked(createClient).mockResolvedValue(
      fakeClient({ account_entries: rows }, fail)
    )
    return () => Object.fromEntries(rows.map((r) => [r.id, r.occurred_at.slice(11, 16)]))
  }
  const change = (time: string) =>
    changeAccount({ kind: "balance", id, occurred_at: at(time), amount_cents: "1000" })
  const initial = {
    [id]: "14:30",
    in: "14:30",
    paid: "14:30",
    after: "14:30",
    [other]: "08:00",
    early: "08:00",
    foreign: "14:30",
  }

  it.each(["14:00", "15:00"])("moves only its own included entries to %s", async (to) => {
    const times = setup()
    expect(await change(to)).toBeNull()
    expect(times()).toEqual({ ...initial, [id]: to, in: to, paid: to })
  })
  it("leaves every entry alone when only the amount changes", async () => {
    const times = setup()
    expect(await change("14:30")).toBeNull()
    expect(times()).toEqual(initial)
  })
  it("restores its entries, and no others, when the new time is already taken", async () => {
    const times = setup(({ values }) =>
      values?.kind === "balance" ? { code: "23505", message: "duplicate" } : null
    )
    expect(await change("08:00")).toBe("Já existe um saldo nesse horário.")
    expect(times()).toEqual(initial)
  })
  it("changes nothing when the entries cannot be moved first", async () => {
    const times = setup(({ filters }) =>
      filters.includes("included") ? { message: "offline" } : null
    )
    expect(await change("14:00")).toBeTruthy()
    expect(times()).toEqual(initial)
  })
})
