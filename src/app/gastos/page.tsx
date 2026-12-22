import { redirect } from "next/navigation"
import { AccountTabs } from "@/components/account-tabs"
import { readEntries, readReceivables } from "@/lib/account-data"
import { buildCardInvoiceSummaries } from "@/lib/cards"
import { getCardData } from "@/lib/dashboard"
import { localTime, summarize } from "@/lib/ledger"
import {
  buildMonthlyBreakdowns,
  compareMonthKeys,
  emptyMonthlyBreakdown,
  getCurrentMonthKey,
  isValidMonthKey,
} from "@/lib/purchases"
import { sharedByEntry } from "@/lib/receivables"
import { readSalary } from "@/lib/salary"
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
    receivables,
  ] = await Promise.all([
    readEntries(client, user.id),
    client
      .from("spending_limits")
      .select("month, amount_cents")
      .eq("user_id", user.id)
      // A limit stays in force until a later month sets another one.
      .lte("month", month + "-01")
      .order("month", { ascending: false })
      .limit(1)
      .maybeSingle(),
    getCardData(user.id, current),
    readReceivables(client, user.id),
  ])
  if (limit.error) throw new Error("Não foi possível carregar o limite.")
  const breakdowns = buildMonthlyBreakdowns({
    focusMonth: month,
    referenceMonthKey: current,
    purchases,
    monthlyExpenses,
  })
  const breakdown =
    breakdowns.find((row) => row.month === month) ?? emptyMonthlyBreakdown(month)
  const summary = summarize(
    entries,
    month,
    limit.data?.amount_cents ?? null,
    buildCardInvoiceSummaries({ breakdown, cards, purchases }),
    breakdowns
      .filter((row) => compareMonthKeys(row.month, month) < 0)
      .map((row) => ({
        month: row.month,
        invoices: buildCardInvoiceSummaries({ breakdown: row, cards, purchases }),
      })),
    sharedByEntry(receivables),
    readSalary(user.user_metadata)
  )
  return (
    <main className="mx-auto w-full max-w-6xl p-4 pb-24 sm:p-6 lg:p-8">
      <AccountTabs active="/gastos" />
      <Expenses
        summary={summary}
        limitMonth={limit.data?.month.slice(0, 7) ?? null}
        receivables={receivables}
        now={localTime(now)}
        names={Object.fromEntries(cards.map((c) => [c.id, c.name]))}
      />
    </main>
  )
}
