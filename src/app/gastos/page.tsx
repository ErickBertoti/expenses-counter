import { redirect } from "next/navigation"
import { AccountTabs } from "@/components/account-tabs"
import { readEntries } from "@/lib/account-data"
import { buildCardInvoiceSummaries } from "@/lib/cards"
import { getCardData } from "@/lib/dashboard"
import { localTime, summarize } from "@/lib/ledger"
import {
  buildMonthlyBreakdowns,
  emptyMonthlyBreakdown,
  getCurrentMonthKey,
  isValidMonthKey,
} from "@/lib/purchases"
import { createClient } from "@/lib/server"
import { Expenses } from "./expenses"

export default async function ExpensesPage({
  searchParams,
}: {
  searchParams: Promise<{ month?: string }>
}) {
  const client = await createClient()
  const {
    data: { user },
  } = await client.auth.getUser()
  if (!user) redirect("/auth/login")
  const now = new Date()
  const current = getCurrentMonthKey(now)
  const { month: requested } = await searchParams
  const month =
    typeof requested === "string" && isValidMonthKey(requested) ? requested : current
  const [
    entries,
    limit,
    { cards, purchasesWithProgress: purchases, monthlyExpensesWithCard: monthlyExpenses },
  ] = await Promise.all([
    readEntries(client, user.id),
    client
      .from("spending_limits")
      .select("amount_cents")
      .eq("user_id", user.id)
      .eq("month", month + "-01")
      .maybeSingle(),
    getCardData(user.id, current),
  ])
  if (limit.error) throw new Error("Não foi possível carregar o limite.")
  const breakdown =
    buildMonthlyBreakdowns({
      focusMonth: month,
      referenceMonthKey: current,
      purchases,
      monthlyExpenses,
    }).find((row) => row.month === month) ?? emptyMonthlyBreakdown(month)
  const invoices = buildCardInvoiceSummaries({ breakdown, cards, purchases })
  const summary = summarize(entries, month, limit.data?.amount_cents ?? null, invoices)
  return (
    <main className="mx-auto w-full max-w-6xl p-4 pb-24 sm:p-6 lg:p-8">
      <AccountTabs expenses />
      <Expenses
        summary={summary}
        now={localTime(now)}
        names={Object.fromEntries(cards.map((c) => [c.id, c.name]))}
      />
    </main>
  )
}
