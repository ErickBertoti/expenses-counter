"use client"

import Link from "next/link"
import { useState } from "react"
import { HandCoins, Pencil, Plus } from "lucide-react"
import { Editor, type Draft } from "@/app/gastos/editor"
import { Button, buttonVariants } from "@/components/ui/button"
import { Card } from "@/components/ui/card"
import type { Entry } from "@/lib/ledger"
import { formatCurrencyFromCents as money, formatDateLabel } from "@/lib/purchases"
import {
  knownPeople,
  type Receivable,
  type ReceivableItem,
  type ReceivablesSummary,
} from "@/lib/receivables"
import { DebtEditor } from "./debt-editor"

const muted = "text-sm text-muted-foreground"
const row = "flex items-center justify-between gap-3"
const panel = "min-w-0 gap-3 rounded-2xl p-5"
const title = "text-base font-semibold wrap-anywhere"

function age(date: string, today: string) {
  const days = Math.round((Date.parse(today) - Date.parse(date)) / 86400000)
  if (days <= 0) return "hoje"
  return days === 1 ? "ontem" : `há ${days} dias`
}

export function Receivables({
  summary: s,
  receivables,
  balances,
  today,
}: {
  summary: ReceivablesSummary
  receivables: Receivable[]
  balances: Entry[]
  today: string
}) {
  const [draft, setDraft] = useState<Draft | null>(null)
  const [debt, setDebt] = useState<ReceivableItem | "new" | null>(null)
  const month = today.slice(0, 7)

  function editEntry(entry: Entry) {
    setDraft({ kind: entry.kind, entry, month, amount: entry.amount_cents })
  }

  function details(item: ReceivableItem) {
    return (
      <div className="min-w-0 flex-1">
        <span className="block font-medium wrap-anywhere">{item.label}</span>
        <span className="block text-xs text-muted-foreground">
          {formatDateLabel(item.date)} · {age(item.date, today)}
          {item.purchase_id && " · compra no cartão"}
          {item.disabled && " (desativada)"}
        </span>
        {item.receipts.map((receipt) => (
          <button
            key={receipt.id}
            className="block py-1 text-left text-xs text-(--success) underline underline-offset-4"
            onClick={() => editEntry(receipt)}
          >
            Recebido {money(receipt.amount_cents)} em{" "}
            {formatDateLabel(receipt.occurred_at.slice(0, 10))}
          </button>
        ))}
      </div>
    )
  }

  /** Split parts are edited where they came from; a debt on its own is edited here. */
  function editButton(item: ReceivableItem) {
    const label = `Editar ${item.label}`
    if (item.purchase_id)
      return (
        <Link
          href={"/?edit=" + item.purchase_id}
          aria-label={label}
          className={buttonVariants({ variant: "ghost", size: "icon" })}
        >
          <Pencil />
        </Link>
      )
    const { entry } = item
    return (
      <Button
        variant="ghost"
        size="icon"
        aria-label={label}
        onClick={() => (entry ? editEntry(entry) : setDebt(item))}
      >
        <Pencil />
      </Button>
    )
  }

  return (
    <div className="space-y-5">
      <header className="flex flex-wrap items-center justify-between gap-4">
        <h1 className="text-2xl font-semibold tracking-tight">A receber</h1>
        <Button size="lg" onClick={() => setDebt("new")}>
          <Plus />
          Nova cobrança
        </Button>
      </header>
      <Card className={panel + " border-primary bg-primary text-primary-foreground"}>
        <h2 className="flex items-center gap-2 font-medium">
          <HandCoins size={17} />
          Total a receber
        </h2>
        <p className="text-3xl font-semibold tracking-tight tabular-nums">
          {money(s.open)}
        </p>
        <p className="text-xs opacity-90">
          {s.people.length
            ? s.people.length === 1
              ? "De 1 pessoa"
              : `De ${s.people.length} pessoas`
            : "Ninguém te deve nada no momento."}
        </p>
      </Card>
      {!receivables.length && (
        <p className={muted}>
          Para dividir um gasto ou uma compra no cartão, use “Dividir com alguém” ao
          registrar. Para algo que não está registrado, use “Nova cobrança”.
        </p>
      )}
      <div className="grid items-start gap-4 lg:grid-cols-2">
        {s.people.map((group) => (
          <Card key={group.person} className={panel}>
            <div className={row}>
              <h2 className={title}>{group.person}</h2>
              <strong className="tabular-nums">{money(group.open)}</strong>
            </div>
            {group.items.map((item) => (
              <div key={item.id} className="space-y-2 border-t pt-3">
                <div className="flex items-start gap-2">
                  {details(item)}
                  {editButton(item)}
                </div>
                <div className={row}>
                  <span>
                    Falta {money(item.open)}
                    {item.received > 0 && (
                      <span className={muted}> de {money(item.amount_cents)}</span>
                    )}
                  </span>
                  <Button
                    variant="outline"
                    onClick={() =>
                      setDraft({
                        kind: "income",
                        month,
                        amount: item.open,
                        receipt: { id: item.id, label: `${item.person} · ${item.label}` },
                      })
                    }
                  >
                    Recebi
                  </Button>
                </div>
              </div>
            ))}
          </Card>
        ))}
      </div>
      {!!s.settled.length && (
        <Card className={panel}>
          <details>
            <summary className="cursor-pointer font-semibold">
              Já recebidos ({s.settled.length})
            </summary>
            {s.settled.map((item) => (
              <div key={item.id} className="mt-3 flex items-start gap-3 border-t pt-3">
                {details(item)}
                <span className="text-right">
                  <span className="block wrap-anywhere">{item.person}</span>
                  <strong className="tabular-nums">{money(item.amount_cents)}</strong>
                </span>
                {editButton(item)}
              </div>
            ))}
          </details>
        </Card>
      )}
      {draft && (
        <Editor
          draft={draft}
          balances={balances}
          receivables={receivables}
          close={() => setDraft(null)}
        />
      )}
      {debt && (
        <DebtEditor
          debt={debt === "new" ? null : debt}
          people={knownPeople(receivables)}
          today={today}
          close={() => setDebt(null)}
        />
      )}
    </div>
  )
}
