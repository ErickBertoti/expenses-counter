import { beforeEach, describe, expect, it, vi } from "vitest"

const mocks = vi.hoisted(() => ({
  createClient: vi.fn(),
  revalidatePath: vi.fn(),
}))

vi.mock("@/lib/server", () => ({
  createClient: mocks.createClient,
}))

vi.mock("next/cache", () => ({
  revalidatePath: mocks.revalidatePath,
}))

import { deleteCard, saveCard, setCardArchived, setDefaultCard } from "./card-actions"

type QueryResult = {
  data?: unknown | null
  error?: { code?: string } | null
  count?: number | null
}

type QueryBuilder = {
  select: ReturnType<typeof vi.fn>
  insert: ReturnType<typeof vi.fn>
  update: ReturnType<typeof vi.fn>
  delete: ReturnType<typeof vi.fn>
  eq: ReturnType<typeof vi.fn>
  maybeSingle: ReturnType<typeof vi.fn>
  then: Promise<QueryResult>["then"]
}

function createQueryBuilder(result: QueryResult): QueryBuilder {
  const resolved = { data: null, error: null, count: null, ...result }
  const builder = {} as QueryBuilder

  builder.select = vi.fn(() => builder)
  builder.insert = vi.fn(() => builder)
  builder.update = vi.fn(() => builder)
  builder.delete = vi.fn(() => builder)
  builder.eq = vi.fn(() => builder)
  builder.maybeSingle = vi.fn(async () => resolved)
  builder.then = (onFulfilled, onRejected) =>
    Promise.resolve(resolved).then(onFulfilled, onRejected)

  return builder
}

/** Each call to `from(table)` takes the next queued result for that table. */
function setupClient(queue: Record<string, QueryResult[]>, user: unknown = { id: "user-1" }) {
  const builders: Array<{ table: string; builder: QueryBuilder }> = []
  const from = vi.fn((table: string) => {
    const result = queue[table]?.shift()
    if (!result) {
      throw new Error(`Unexpected query on ${table}`)
    }

    const builder = createQueryBuilder(result)
    builders.push({ table, builder })
    return builder
  })

  mocks.createClient.mockResolvedValue({
    auth: { getUser: vi.fn(async () => ({ data: { user } })) },
    from,
  })

  return { builders, from }
}

function cardForm(values: Record<string, string>) {
  const formData = new FormData()
  Object.entries(values).forEach(([key, value]) => formData.set(key, value))
  return formData
}

const savedCard = {
  id: "card-2",
  user_id: "user-1",
  name: "Nubank",
  is_default: false,
  closing_day: 5,
  due_day: 12,
  is_archived: false,
}

beforeEach(() => {
  vi.clearAllMocks()
})

describe("saveCard", () => {
  it("creates a card scoped to the user and returns it", async () => {
    const { builders } = setupClient({ cards: [{ data: savedCard }] })

    const result = await saveCard(
      { status: "idle" },
      cardForm({ name: "  Nubank ", closingDay: "5", dueDay: "12" })
    )

    expect(result).toEqual({ status: "success", card: savedCard })
    expect(builders[0].builder.insert).toHaveBeenCalledWith({
      name: "Nubank",
      closing_day: 5,
      due_day: 12,
      user_id: "user-1",
      is_default: false,
    })
    expect(mocks.revalidatePath).toHaveBeenCalledWith("/", "page")
  })

  it("stores empty closing and due days as null when updating", async () => {
    const { builders } = setupClient({ cards: [{ data: savedCard }] })

    await saveCard(
      { status: "idle" },
      cardForm({ cardId: "card-2", name: "Nubank", closingDay: "", dueDay: "" })
    )

    expect(builders[0].builder.update).toHaveBeenCalledWith({
      name: "Nubank",
      closing_day: null,
      due_day: null,
    })
    expect(builders[0].builder.eq).toHaveBeenCalledWith("user_id", "user-1")
  })

  it("rejects a missing name and days outside 1 to 31", async () => {
    const { from } = setupClient({})

    const result = await saveCard(
      { status: "idle" },
      cardForm({ name: " ", closingDay: "32", dueDay: "abc" })
    )

    expect(result).toMatchObject({
      status: "error",
      fieldErrors: {
        name: "Informe o nome do cartão.",
        closingDay: "O fechamento deve ser um dia entre 1 e 31.",
        dueDay: "O vencimento deve ser um dia entre 1 e 31.",
      },
    })
    expect(from).not.toHaveBeenCalled()
  })

  it("reports a duplicate name on the name field", async () => {
    setupClient({ cards: [{ error: { code: "23505" } }] })

    const result = await saveCard({ status: "idle" }, cardForm({ name: "Nubank" }))

    expect(result).toMatchObject({
      status: "error",
      fieldErrors: { name: "Já existe um cartão com esse nome." },
    })
    expect(mocks.revalidatePath).not.toHaveBeenCalled()
  })

  it("asks to sign in again when the session expired", async () => {
    setupClient({}, null)

    const result = await saveCard({ status: "idle" }, cardForm({ name: "Nubank" }))

    expect(result).toMatchObject({ status: "error", message: "Sua sessão expirou. Entre novamente." })
  })
})

describe("setDefaultCard", () => {
  it("clears the current default before marking the new one", async () => {
    const { builders } = setupClient({
      cards: [
        { data: { id: "card-2", is_archived: false } },
        { data: null },
        { data: { id: "card-2" } },
      ],
    })

    const result = await setDefaultCard("card-2")

    expect(result).toEqual({ status: "success" })
    expect(builders[1].builder.update).toHaveBeenCalledWith({ is_default: false })
    expect(builders[1].builder.eq).toHaveBeenCalledWith("is_default", true)
    expect(builders[2].builder.update).toHaveBeenCalledWith({ is_default: true })
    expect(builders[2].builder.eq).toHaveBeenCalledWith("id", "card-2")
  })

  it("refuses an archived card", async () => {
    const { builders } = setupClient({
      cards: [{ data: { id: "card-2", is_archived: true } }],
    })

    const result = await setDefaultCard("card-2")

    expect(result).toMatchObject({ status: "error" })
    expect(builders).toHaveLength(1)
  })
})

describe("setCardArchived", () => {
  it("refuses to archive the default card", async () => {
    const { builders } = setupClient({
      cards: [{ data: { id: "card-1", is_default: true } }],
    })

    const result = await setCardArchived("card-1", true)

    expect(result).toEqual({
      status: "error",
      message: "O cartão padrão não pode ser arquivado. Escolha outro cartão padrão antes.",
    })
    expect(builders).toHaveLength(1)
  })

  it("archives another card", async () => {
    const { builders } = setupClient({
      cards: [{ data: { id: "card-2", is_default: false } }, { data: { id: "card-2" } }],
    })

    const result = await setCardArchived("card-2", true)

    expect(result).toEqual({ status: "success" })
    expect(builders[1].builder.update).toHaveBeenCalledWith({ is_archived: true })
  })
})

describe("deleteCard", () => {
  it("refuses to delete a card that still has entries", async () => {
    const { builders } = setupClient({
      cards: [{ data: { id: "card-2", is_default: false } }],
      purchases: [{ count: 2 }],
      account_entries: [{ count: 0 }],
      monthly_expenses: [{ count: 1 }],
    })

    const result = await deleteCard("card-2")

    expect(result).toEqual({
      status: "error",
      message: "Esse cartão tem 3 lançamentos. Arquive o cartão em vez de excluir.",
    })
    expect(builders.some(({ builder }) => builder.delete.mock.calls.length > 0)).toBe(false)
  })

  it("refuses to delete the default card", async () => {
    setupClient({ cards: [{ data: { id: "card-1", is_default: true } }] })

    const result = await deleteCard("card-1")

    expect(result).toMatchObject({ status: "error" })
  })

  it("protects cards used only by payments", async () => {
    setupClient({
      cards: [{ data: { id: "card-2", is_default: false } }],
      purchases: [{ count: 0 }],
      monthly_expenses: [{ count: 0 }],
      account_entries: [{ count: 1 }],
    })
    expect(await deleteCard("card-2")).toMatchObject({ status: "error", message: expect.stringContaining("1 lançamento") })
  })

  it("deletes an empty card", async () => {
    const { builders } = setupClient({
      cards: [{ data: { id: "card-2", is_default: false } }, { data: { id: "card-2" } }],
      purchases: [{ count: 0 }],
      account_entries: [{ count: 0 }],
      monthly_expenses: [{ count: 0 }],
    })

    const result = await deleteCard("card-2")

    expect(result).toEqual({ status: "success" })
    const deletion = builders.find(({ builder }) => builder.delete.mock.calls.length > 0)
    expect(deletion?.table).toBe("cards")
    expect(deletion?.builder.eq).toHaveBeenCalledWith("user_id", "user-1")
  })

  it("explains a foreign key violation as entries still on the card", async () => {
    setupClient({
      cards: [{ data: { id: "card-2", is_default: false } }, { error: { code: "23503" } }],
      purchases: [{ count: 0 }],
      account_entries: [{ count: 0 }],
      monthly_expenses: [{ count: 0 }],
    })

    const result = await deleteCard("card-2")

    expect(result).toEqual({
      status: "error",
      message: "Esse cartão tem lançamentos. Arquive o cartão em vez de excluir.",
    })
  })
})
