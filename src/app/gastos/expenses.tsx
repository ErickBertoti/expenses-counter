"use client"

import Link from "next/link"
import { useState } from "react"
import {
  ArrowDownLeft,
  ArrowUpRight,
  ChevronLeft,
  ChevronRight,
  CreditCard,
  Pencil,
  Plus,
  Wallet,
} from "lucide-react"
import { Button, buttonVariants } from "@/components/ui/button"
import { Card } from "@/components/ui/card"
import { flow, type Entry, type Summary } from "@/lib/ledger"
import {
  addMonthsToMonthKey,
  formatCurrencyFromCents as money,
  formatDateLabel,
  formatMonthLabel,
} from "@/lib/purchases"
import type { Receivable } from "@/lib/receivables"
import { Editor, type Draft } from "./editor"

function stamp(entry: Entry) {
  return (
    formatDateLabel(entry.occurred_at.slice(0, 10)) +
    " às " +
    entry.occurred_at.slice(11, 16)
  )
}
function value(amount: number | null) {
  return amount === null ? "—" : money(amount)
}
const metric = "text-3xl font-semibold tracking-tight tabular-nums"
const muted = "text-sm text-muted-foreground"
const row = "flex items-center justify-between gap-3"
const panel = "min-w-0 gap-3 rounded-2xl p-5"
const title = "text-base font-semibold"

function MonthPicker({ month }: { month: string }) {
  return (
    <div className="flex items-center justify-between gap-2">
      <Link
        aria-label="Mês anterior"
        href={"/gastos?month=" + addMonthsToMonthKey(month, -1)}
        className={buttonVariants({ variant: "outline", size: "icon-lg" })}
      >
        <ChevronLeft />
      </Link>
      <span className="min-w-36 text-center text-sm font-medium">
        {formatMonthLabel(month)}
      </span>
      <Link
        aria-label="Próximo mês"
        href={"/gastos?month=" + addMonthsToMonthKey(month, 1)}
        className={buttonVariants({ variant: "outline", size: "icon-lg" })}
      >
        <ChevronRight />
      </Link>
    </div>
  )
}

function MobileActions({ add }: { add: () => void }) {
  return (
    <div className="fixed inset-x-0 bottom-0 z-10 border-t bg-card px-4 pt-3 pb-[calc(0.75rem+env(safe-area-inset-bottom))] sm:hidden">
      <Button className="h-11 w-full" onClick={add}>
        <Plus />
        Novo lançamento
      </Button>
    </div>
  )
}

export function Expenses({
  summary: s,
  limitMonth,
  receivables,
  now,
  names,
}: {
  summary: Summary
  limitMonth: string | null
  receivables: Receivable[]
  now: string
  names: Record<string, string>
}) {
  const [draft, setDraft] = useState<Draft | null>(null)
  const { month, last } = s
  const add = () => setDraft({ kind: "expense", month })
  const edit = (entry: Entry) =>
    setDraft({
      kind: entry.kind,
      entry,
      month: entry.invoice_month?.slice(0, 7) ?? month,
      amount: entry.amount_cents,
      card: entry.card_id ?? undefined,
    })
  const stale =
    last &&
    Date.parse(now.slice(0, 10)) - Date.parse(last.occurred_at.slice(0, 10)) >=
      3 * 86400000
  const bills = s.bills
  function list(payments: boolean) {
    const entries = s.movements.filter((e) => (e.kind === "payment") === payments)
    return (
      <Card className={panel}>
        <div className={row}>
          <h2 className={title}>
            {payments ? "Pagamentos de faturas" : "Lançamentos do dia a dia"}
          </h2>
          <span className={muted}>{entries.length}</span>
        </div>
        {!entries.length && (
          <p className={muted}>
            {payments
              ? "Nenhuma fatura paga neste mês."
              : "Nenhuma entrada ou saída neste mês."}
          </p>
        )}
        <div className="divide-y">
          {entries.map((e) => {
            const Icon = payments
              ? CreditCard
              : e.kind === "income"
                ? ArrowDownLeft
                : ArrowUpRight
            return (
              <button
                key={e.id}
                onClick={() => edit(e)}
                className="flex w-full items-center gap-3 rounded-lg py-3 text-left hover:bg-muted"
              >
                <span className="hidden rounded-full bg-secondary p-2 sm:block">
                  <Icon size={17} />
                </span>
                <span className="min-w-0 flex-1">
                  <strong className="block font-medium wrap-anywhere">
                    {e.description ?? names[e.card_id!]}
                  </strong>
                  <span className="text-xs text-muted-foreground">
                    {stamp(e)} ·{" "}
                    {e.receivable_id
                      ? "Recebimento"
                      : (e.category ?? formatMonthLabel(e.invoice_month!.slice(0, 7)))}
                  </span>
                  {e.own < e.amount_cents && (
                    <span className="block text-xs">Sua parte: {money(e.own)}</span>
                  )}
                </span>
                <span
                  className={
                    e.kind === "income" ? "font-medium text-(--success)" : "font-medium"
                  }
                >
                  {e.kind === "income" && "+"}
                  {money(flow(e))}
                </span>
                <Pencil size={14} className="text-muted-foreground" />
              </button>
            )
          })}
        </div>
      </Card>
    )
  }
  return (
    <div className="space-y-5">
      <header className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
        <h1 className="text-2xl font-semibold tracking-tight">Meus gastos</h1>
        <MonthPicker month={month} />
        <Button size="lg" className="hidden sm:inline-flex" onClick={add}>
          <Plus />
          Novo lançamento
        </Button>
      </header>
      <div className="grid gap-4 lg:grid-cols-3">
        <Card className={panel + " border-primary bg-primary text-primary-foreground"}>
          <div className={row}>
            <h2 className="flex items-center gap-2 font-medium">
              <Wallet size={17} />
              Saldo estimado agora
            </h2>
            <Button
              size="sm"
              variant="secondary"
              onClick={() => setDraft({ kind: "balance", month })}
            >
              {last ? "Atualizar" : "Informar saldo"}
            </Button>
          </div>
          <p className={metric}>{value(s.estimated)}</p>
          <p className="text-xs opacity-90">
            {last
              ? "Informado em " + stamp(last) + " · " + money(last.amount_cents)
              : "Informe o saldo do banco para começar."}
          </p>
          {stale && <p>Confira se o saldo ainda bate com o banco.</p>}
        </Card>
        <Card className={panel}>
          <div className={row}>
            <h2 className="font-medium">Livre para gastar</h2>
            <Button
              size="sm"
              variant="outline"
              onClick={() =>
                setDraft({
                  kind: "limit",
                  month,
                  amount: s.limit ?? undefined,
                  inherited: limitMonth !== month,
                })
              }
            >
              {s.limit === null ? "Definir limite" : "Editar limite"}
            </Button>
          </div>
          <p
            className={
              metric + (s.free !== null && s.free < 0 ? " text-destructive" : "")
            }
          >
            {value(s.free)}
          </p>
          <p className={muted}>
            {money(s.spent)} gastos{" "}
            {s.limit !== null ? "de " + money(s.limit) : "no dia a dia"}
            {limitMonth && limitMonth !== month && (
              <> · limite definido em {formatMonthLabel(limitMonth)}</>
            )}
          </p>
          {s.unknownOut > 0 && (
            <p className="text-sm text-destructive">
              {money(s.unknownOut)} em saídas não identificadas. Pode sobrar menos.
            </p>
          )}
        </Card>
        <Card className={panel}>
          <div className={row}>
            <h2 className="font-medium">Após as contas do mês</h2>
            <Button
              size="sm"
              variant="outline"
              onClick={() =>
                setDraft({
                  kind: "salary",
                  month,
                  amount: s.salary?.amount_cents,
                  payday: s.salary?.day,
                })
              }
            >
              Salário
            </Button>
          </div>
          <p className={metric}>{value(s.afterBills)}</p>
          <p className={muted}>
            {money(s.outstanding)} em aberto · {formatMonthLabel(month)}
          </p>
          {s.salary && s.paydays.length > 0 && (
            <p className="text-sm">
              {s.paydays.length === 1
                ? `Inclui ${money(s.salary.amount_cents)} do salário de ${formatDateLabel(s.paydays[0])}`
                : `Inclui ${s.paydays.length} salários de ${money(s.salary.amount_cents)}, até ${formatDateLabel(s.paydays.at(-1)!)}`}
            </p>
          )}
          {s.carried.map((row) => (
            <p key={row.month} className="text-sm">
              Mais {money(row.open)} em aberto de{" "}
              <Link
                href={"/gastos?month=" + row.month}
                className="font-medium underline underline-offset-4"
              >
                {formatMonthLabel(row.month)}
              </Link>
            </p>
          ))}
        </Card>
      </div>
      {!!s.gaps.length && (
        <Card className={panel + " border-(--active-border) bg-(--active-bg)"}>
          <h2 className={title}>Diferenças não identificadas</h2>
          {s.gaps.map((g) => (
            <div key={g.to.id} className={row}>
              <span>
                {stamp(g.from)} até {stamp(g.to)}
              </span>
              <strong>
                {g.difference > 0 ? "+" : ""}
                {money(g.difference)}
              </strong>
            </div>
          ))}
          <p className={muted}>
            Registre o que faltou na data em que aconteceu para explicar a diferença.
          </p>
        </Card>
      )}
      <div className="grid items-start gap-4 lg:grid-cols-[1.35fr_1fr]">
        <div className="grid min-w-0 gap-4">
          {list(false)}
          {list(true)}
          <Card className={panel}>
            <details>
              <summary className="cursor-pointer font-semibold">
                Histórico de saldos ({s.balances.length})
              </summary>
              {s.balances.map((b) => (
                <button
                  key={b.id}
                  className={row + " w-full border-b py-4 text-left hover:bg-muted"}
                  onClick={() => edit(b)}
                >
                  {stamp(b)}
                  <strong className="ml-auto">{money(b.amount_cents)}</strong>
                  <Pencil size={14} />
                </button>
              ))}
            </details>
          </Card>
        </div>
        <div className="grid min-w-0 gap-4">
          <Card className={panel}>
            <h2 className={title}>Contas a pagar</h2>
            {!bills.length && <p className={muted}>Sem contas previstas neste mês.</p>}
            {bills.map((b) => (
              <div key={b.card_id} className="space-y-2 border-t pt-3">
                <div className={row}>
                  <span className="font-semibold wrap-anywhere">{b.card_name}</span>
                  <strong>{money(b.month_total_cents)}</strong>
                </div>
                <p className={muted}>
                  {b.due_date && "Vence dia " + b.due_date.slice(-2) + " · "}Pago{" "}
                  {money(b.paid)}
                </p>
                <div className={row}>
                  {b.open ? (
                    <>
                      <span>Falta {money(b.open)}</span>
                      <Button
                        variant="outline"
                        onClick={() =>
                          setDraft({
                            kind: "payment",
                            month,
                            card: b.card_id,
                            amount: b.open,
                          })
                        }
                      >
                        Pagar
                      </Button>
                    </>
                  ) : (
                    <span className="font-medium text-(--success)">
                      {b.paid ? "Quitada" : "Sem cobrança"}
                    </span>
                  )}
                </div>
              </div>
            ))}
          </Card>
          <Card className={panel}>
            <div className={row}>
              <h2 className={title}>Saídas por categoria</h2>
              <strong>{money(s.spent)}</strong>
            </div>
            {!s.spent && <p className={muted}>Sem gastos do dia a dia neste mês.</p>}
            {s.byCategory.map(({ category, total }) => (
              <div key={category}>
                <div className={row}>
                  <span>{category}</span>
                  <span>{money(total)}</span>
                </div>
                <div className="mt-2 h-2 overflow-hidden rounded-full bg-muted">
                  <div
                    className="h-full rounded-full bg-chart-1"
                    style={{ width: (100 * total) / s.spent + "%" }}
                  />
                </div>
              </div>
            ))}
          </Card>
        </div>
      </div>
      <MobileActions add={add} />
      {draft && (
        <Editor
          draft={draft}
          balances={s.balances}
          receivables={receivables}
          names={names}
          close={() => setDraft(null)}
        />
      )}
    </div>
  )
}
