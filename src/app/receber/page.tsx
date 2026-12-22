import { redirect } from "next/navigation"
import { AccountTabs } from "@/components/account-tabs"
import { readEntries, readReceivables } from "@/lib/account-data"
import { reconcile } from "@/lib/ledger"
import { getCurrentDateValue } from "@/lib/purchases"
import { summarizeReceivables } from "@/lib/receivables"
import { createClient } from "@/lib/server"
import { Receivables } from "./receivables"

export default async function ReceivablesPage() {
  const client = await createClient()
  const {
    data: { user },
  } = await client.auth.getUser()
  if (!user) redirect("/auth/login")
  const [entries, receivables] = await Promise.all([
    readEntries(client, user.id),
    readReceivables(client, user.id),
  ])
  const purchaseIds = [
    ...new Set(receivables.flatMap((row) => (row.purchase_id ? [row.purchase_id] : []))),
  ]
  const purchases = purchaseIds.length
    ? await client
        .from("purchases")
        .select("id, description, purchase_date, is_disabled")
        .eq("user_id", user.id)
        .in("id", purchaseIds)
    : { data: [], error: null }
  if (purchases.error) throw new Error("Não foi possível carregar as compras divididas.")
  return (
    <main className="mx-auto w-full max-w-6xl p-4 pb-24 sm:p-6 lg:p-8">
      <AccountTabs active="/receber" />
      <Receivables
        summary={summarizeReceivables(receivables, entries, purchases.data)}
        receivables={receivables}
        balances={reconcile(entries)
          .ordered.filter((entry) => entry.kind === "balance")
          .reverse()}
        today={getCurrentDateValue()}
      />
    </main>
  )
}
