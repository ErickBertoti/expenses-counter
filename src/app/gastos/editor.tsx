"use client"

import { useState } from "react"
import { FormDialog } from "@/components/form-dialog"
import { SplitFields } from "@/components/split-fields"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { categories, localTime, normalizeTime, type Entry } from "@/lib/ledger"
import {
  formatCentsForInput,
  formatMonthLabel,
  parseCurrencyInputToCents,
} from "@/lib/purchases"
import {
  knownPeople,
  resolveSplit,
  toSplitDraft,
  type Receivable,
} from "@/lib/receivables"
import { useAccountChange } from "./use-account-change"

export type Draft = {
  kind: Entry["kind"] | "limit" | "salary"
  entry?: Entry
  amount?: number
  /** The day of the month the salary lands. */
  payday?: number
  card?: string
  month: string
  /** The limit in force was set in an earlier month, so there is none here to delete. */
  inherited?: boolean
  /** An income that is someone paying back a debt. */
  receipt?: { id: string; label: string }
}

export function Editor({
  draft,
  balances,
  receivables,
  names = {},
  close,
}: {
  draft: Draft
  balances: Entry[]
  receivables: Receivable[]
  names?: Record<string, string>
  close: () => void
}) {
  const { entry, month, card, amount } = draft
  const receipt =
    draft.receipt ??
    (entry?.receivable_id
      ? { id: entry.receivable_id, label: entry.description ?? "" }
      : undefined)
  const [kind, setKind] = useState(draft.kind)
  const [initial] = useState(() => entry?.occurred_at ?? localTime(new Date()))
  const [day, setDay] = useState(initial.slice(0, 10))
  const [time, setTime] = useState(initial.slice(11, 16))
  const [typedAmount, setTypedAmount] = useState(
    amount === undefined ? "" : formatCentsForInput(amount)
  )
  const [split, setSplit] = useState(() =>
    toSplitDraft(
      entry ? receivables.filter((part) => part.entry_id === entry.id) : [],
      amount ?? 0
    )
  )
  const { busy, error, setError, send } = useAccountChange(close)
  const [deleting, setDeleting] = useState(false)
  const daily = !receipt && (kind === "expense" || kind === "income")
  // A later observation on the same day must not move a previously included
  // expense to another interval when only its description or amount changes.
  const sameDay = balances.filter((row) => row.occurred_at.startsWith(day))
  const original = entry?.included
    ? sameDay.find((row) => normalizeTime(row.occurred_at) === normalizeTime(initial))
    : undefined
  const observation = original ?? sameDay[0]
  const [included, setIncluded] = useState(!!original)
  // Neither belongs to a date: they hold until changed.
  const standing = kind === "limit" || kind === "salary"
  const isEdit = !!entry || (standing && amount !== undefined)
  const label = receipt
    ? "recebimento"
    : daily
      ? "lançamento"
      : kind === "payment"
        ? "pagamento"
        : kind === "balance"
          ? "saldo"
          : kind === "salary"
            ? "salário"
            : "limite"
  const action = deleting
    ? "Excluir"
    : isEdit
      ? "Editar"
      : kind === "limit"
        ? "Definir"
        : kind === "balance" || kind === "salary"
          ? "Informar"
          : "Novo"

  function save(form: HTMLFormElement) {
    const data = new FormData(form)
    const minute = day + "T" + time
    const at = minute === initial.slice(0, 16) ? initial : minute + ":00"
    const alreadyIncluded = included && !!observation
    const payload = deleting
      ? entry
        ? { kind: "delete", id: entry.id }
        : { kind: kind === "salary" ? "removeSalary" : "removeLimit", month }
      : {
          kind: receipt ? "receipt" : kind,
          id: entry?.id,
          amount_cents: data.get("amount"),
          month,
          day: data.get("payday"),
          occurred_at: alreadyIncluded ? observation.occurred_at : at,
          included: alreadyIncluded,
          receivable_id: receipt?.id,
          description: receipt ? receipt.label : data.get("description"),
          category: data.get("category"),
          invoice_month: month,
          card_id: card,
          settles: data.has("settles"),
          split: kind === "expense" ? split : undefined,
        }
    const problem =
      !deleting && daily && kind === "expense"
        ? resolveSplit(split, parseCurrencyInputToCents(typedAmount)).error
        : null
    if (problem) setError(problem)
    else void send(payload, deleting ? "Registro excluído." : "Registro salvo.")
  }
  return (
    <FormDialog title={`${action} ${label}`} busy={busy} close={close} submit={save}>
      {kind === "payment" || kind === "limit" ? (
        <p>
          {card && names[card] + " · "}
          {formatMonthLabel(month)}
          {kind === "limit" && !deleting && " em diante, até você mudar"}
        </p>
      ) : kind === "salary" ? (
        !deleting && (
          <p>
            Soma em “Após as contas do mês” até você informar um saldo a partir desse dia ou
            lançar uma entrada com a categoria Salário.
          </p>
        )
      ) : receipt ? (
        <p>{receipt.label}</p>
      ) : null}
      {deleting ? (
        <p>
          Confirmar exclusão?{" "}
          {kind === "limit"
            ? "Se houver um limite de um mês anterior, ele volta a valer."
            : kind === "salary"
              ? "A previsão volta a contar só com o saldo."
              : split.rows.length
              ? "A divisão e o que as pessoas te devem por ela também somem."
              : "Os totais serão recalculados."}
        </p>
      ) : (
        <>
          {daily && (
            <div className="grid grid-cols-2 gap-1 rounded-xl bg-muted p-1">
              {(["expense", "income"] as const).map((k) => (
                <Button
                  key={k}
                  type="button"
                  aria-pressed={kind === k}
                  variant={kind === k ? "outline" : "ghost"}
                  onClick={() => setKind(k)}
                >
                  {k === "expense" ? "Saída" : "Entrada"}
                </Button>
              ))}
            </div>
          )}
          <label>
            Valor (R$)
            <Input
              name="amount"
              inputMode={kind === "balance" ? "text" : "decimal"}
              required
              value={typedAmount}
              onChange={(event) => setTypedAmount(event.target.value)}
              placeholder={kind === "balance" ? "Ex. -50,00" : "0,00"}
            />
          </label>
          {daily && (
            <>
              <label>
                Descrição
                <Input
                  name="description"
                  required
                  maxLength={160}
                  defaultValue={entry?.description ?? ""}
                  placeholder="Ex. Almoço"
                />
              </label>
              <label>
                Categoria
                <select
                  required
                  name="category"
                  className="h-11 rounded-lg border bg-card px-2 text-base"
                  defaultValue={entry?.category ?? ""}
                >
                  <option disabled value="">
                    Escolha a categoria
                  </option>
                  {categories.map((c) => (
                    <option key={c}>{c}</option>
                  ))}
                </select>
              </label>
              {kind === "expense" && (
                <SplitFields
                  draft={split}
                  total={parseCurrencyInputToCents(typedAmount)}
                  people={knownPeople(receivables)}
                  onChange={setSplit}
                />
              )}
            </>
          )}
          {kind === "salary" && (
            <label>
              Dia em que cai
              <Input
                name="payday"
                type="number"
                inputMode="numeric"
                required
                min={1}
                max={31}
                defaultValue={draft.payday ?? 30}
              />
            </label>
          )}
          {!standing && (
            <>
              <div className="grid grid-cols-[3fr_2fr] gap-2">
                <label className="min-w-0">
                  Data
                  <Input
                    type="date"
                    required
                    max={localTime(new Date()).slice(0, 10)}
                    value={day}
                    onChange={(e) => {
                      setDay(e.target.value)
                      setIncluded(false)
                    }}
                  />
                </label>
                <label className="min-w-0">
                  Hora (SP)
                  <Input
                    type="time"
                    required
                    disabled={included && !!observation}
                    value={
                      included && observation
                        ? observation.occurred_at.slice(11, 16)
                        : time
                    }
                    onChange={(e) => setTime(e.target.value)}
                  />
                </label>
              </div>
              {kind !== "balance" && observation && (
                <label className="grid-cols-[auto_1fr] items-center">
                  <input
                    type="checkbox"
                    checked={included}
                    onChange={(e) => setIncluded(e.target.checked)}
                  />
                  Já estava no saldo que informei às{" "}
                  {observation.occurred_at.slice(11, 16)}
                </label>
              )}
            </>
          )}
          {kind === "payment" && (
            <label className="grid-cols-[auto_1fr] items-center">
              <input type="checkbox" name="settles" defaultChecked={entry?.settles} />
              Quitar mesmo se pagar menos que o previsto
            </label>
          )}
        </>
      )}
      {error && (
        <p role="alert" className="text-destructive">
          {error}
        </p>
      )}
      <div className="flex gap-3">
        {isEdit && !draft.inherited && (
          <Button
            type="button"
            variant="outline"
            disabled={busy}
            onClick={() => {
              setError("")
              setDeleting(!deleting)
            }}
          >
            {deleting ? "Voltar" : "Excluir"}
          </Button>
        )}
        <Button
          type="submit"
          className="h-11 flex-1"
          variant={deleting ? "destructive" : "default"}
          disabled={busy}
        >
          {busy ? "Aguarde…" : deleting ? "Confirmar exclusão" : "Salvar"}
        </Button>
      </div>
    </FormDialog>
  )
}
