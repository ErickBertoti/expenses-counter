import type { createClient } from "./server"
import type { Entry } from "./ledger"
import type { Receivable } from "./receivables"

type Client = Awaited<ReturnType<typeof createClient>>

// Read past PostgREST's row cap, including older observations needed for reconciliation.
async function readPages<T>(
  fetchPage: (
    start: number,
    end: number
  ) => PromiseLike<{
    data: T[] | null
    error: { message: string } | null
  }>
) {
  const rows: T[] = []
  const size = 500
  for (;;) {
    const { data, error } = await fetchPage(rows.length, rows.length + size - 1)
    if (error || !data) throw new Error(error?.message ?? "Erro ao carregar lançamentos.")
    rows.push(...data)
    if (data.length < size) return rows
  }
}

export function readEntries(client: Client, user: string) {
  return readPages((start, end) =>
    client
      .from("account_entries")
      .select("*")
      .eq("user_id", user)
      .order("occurred_at")
      .order("id")
      .range(start, end)
      .overrideTypes<Entry[], { merge: false }>()
  )
}

export function readReceivables(client: Client, user: string) {
  return readPages((start, end) =>
    client
      .from("receivables")
      .select("*")
      .eq("user_id", user)
      .order("id")
      .range(start, end)
      .overrideTypes<Receivable[], { merge: false }>()
  )
}

export function readPaymentCards(client: Client, user: string) {
  return readPages((start, end) =>
    client
      .from("account_entries")
      .select("card_id")
      .eq("user_id", user)
      .eq("kind", "payment")
      .order("id")
      .range(start, end)
      .overrideTypes<{ card_id: string }[], { merge: false }>()
  )
}
