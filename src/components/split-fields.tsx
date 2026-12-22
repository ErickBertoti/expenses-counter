"use client"

import { useId } from "react"
import { Plus, Users, X } from "lucide-react"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { formatCurrencyFromCents as money } from "@/lib/purchases"
import { MAX_SPLIT_PEOPLE, resolveSplit, type SplitDraft } from "@/lib/receivables"

const modes = [
  { mode: "equal", label: "Partes iguais" },
  { mode: "amount", label: "Valor" },
  { mode: "percent", label: "%" },
] as const

/** Splits an amount with other people and shows, while typing, who owes what. */
export function SplitFields({
  draft,
  total,
  people,
  error,
  onChange,
}: {
  draft: SplitDraft
  total: number | null
  people: string[]
  error?: string
  onChange: (draft: SplitDraft) => void
}) {
  const list = useId()
  const { mode, rows } = draft
  const { amounts, owed, own } = resolveSplit(draft, total)
  const add = () =>
    onChange({ mode, rows: [...rows, { person: "", value: "" }] })
  const change = (index: number, patch: Partial<(typeof rows)[number]>) =>
    onChange({ mode, rows: rows.map((row, i) => (i === index ? { ...row, ...patch } : row)) })

  if (!rows.length)
    return (
      <Button type="button" variant="outline" className="h-11 w-full" onClick={add}>
        <Users />
        Dividir com alguém
      </Button>
    )
  return (
    <section
      aria-label="Divisão"
      className="grid gap-3 rounded-xl border p-3 text-sm"
    >
      <div>
        <strong className="font-medium">Dividido entre {rows.length + 1}</strong>
        <span className="text-muted-foreground"> · você e mais {rows.length}</span>
      </div>
      <div className="grid grid-cols-[2fr_1fr_1fr] gap-1 rounded-xl bg-muted p-1">
        {modes.map((option) => (
          <Button
            key={option.mode}
            type="button"
            aria-pressed={mode === option.mode}
            variant={mode === option.mode ? "outline" : "ghost"}
            onClick={() => onChange({ mode: option.mode, rows: rows.map((r) => ({ ...r, value: "" })) })}
          >
            {option.label}
          </Button>
        ))}
      </div>
      <datalist id={list}>
        {people.map((name) => (
          <option key={name} value={name} />
        ))}
      </datalist>
      {rows.map((row, index) => (
        <div key={index} className="flex items-center gap-2">
          <Input
            className="h-11 min-w-0 flex-1"
            aria-label={`Nome da pessoa ${index + 1}`}
            aria-invalid={error ? true : undefined}
            placeholder="Nome"
            list={list}
            maxLength={80}
            autoComplete="off"
            autoCapitalize="words"
            value={row.person}
            onChange={(event) => change(index, { person: event.target.value })}
          />
          {mode !== "equal" && (
            <Input
              className="h-11 w-20"
              aria-label={`Parte da pessoa ${index + 1}${mode === "percent" ? " em %" : " em reais"}`}
              placeholder={mode === "percent" ? "50%" : "0,00"}
              inputMode="decimal"
              autoComplete="off"
              value={row.value}
              onChange={(event) => change(index, { value: event.target.value })}
            />
          )}
          {mode !== "amount" && (
            <span className="min-w-16 text-right tabular-nums">
              {amounts[index] ? money(amounts[index]) : "—"}
            </span>
          )}
          <Button
            type="button"
            variant="ghost"
            size="icon"
            aria-label={`Tirar ${row.person || `pessoa ${index + 1}`} da divisão`}
            onClick={() => onChange({ mode, rows: rows.filter((_, i) => i !== index) })}
          >
            <X />
          </Button>
        </div>
      ))}
      <Button
        type="button"
        variant="ghost"
        className="justify-self-start"
        disabled={rows.length >= MAX_SPLIT_PEOPLE}
        onClick={add}
      >
        <Plus />
        Mais uma pessoa
      </Button>
      <p className="flex flex-wrap justify-between gap-x-4 border-t pt-3">
        <span>
          Sua parte: <strong>{own === null || own < 0 ? "—" : money(own)}</strong>
        </span>
        <span>
          A receber: <strong>{money(owed)}</strong>
        </span>
      </p>
      {error && (
        <p role="alert" className="text-destructive">
          {error}
        </p>
      )}
    </section>
  )
}
