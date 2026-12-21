"use client"

import { useEffect, useRef, useState } from "react"
import { X } from "lucide-react"
import { toast } from "sonner"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { categories, localTime, normalizeTime, type Entry } from "@/lib/ledger"
import { formatCentsForInput, formatMonthLabel } from "@/lib/purchases"
import { changeAccount } from "./actions"

export type Draft = {
  kind: Entry["kind"] | "limit"
  entry?: Entry
  amount?: number
  card?: string
  month: string
  /** The limit in force was set in an earlier month, so there is none here to delete. */
  inherited?: boolean
}

export function Editor({
  draft,
  balances,
  names,
  close,
}: {
  draft: Draft
  balances: Entry[]
  names: Record<string, string>
  close: () => void
}) {
  const ref = useRef<HTMLDialogElement>(null)
  const { entry, month, card, amount } = draft
  const [kind, setKind] = useState(draft.kind)
  const [initial] = useState(() => entry?.occurred_at ?? localTime(new Date()))
  const [day, setDay] = useState(initial.slice(0, 10))
  const [time, setTime] = useState(initial.slice(11, 16))

  const [busy, setBusy] = useState(false)
  const [error, setError] = useState("")
  const [deleting, setDeleting] = useState(false)
  const daily = kind === "expense" || kind === "income"
  // A later observation on the same day must not move a previously included
  // expense to another interval when only its description or amount changes.
  const sameDay = balances.filter((row) => row.occurred_at.startsWith(day))
  const original = entry?.included
    ? sameDay.find((row) => normalizeTime(row.occurred_at) === normalizeTime(initial))
    : undefined
  const observation = original ?? sameDay[0]
  const [included, setIncluded] = useState(!!original)
  const isEdit = !!entry || (kind === "limit" && amount !== undefined)
  const label = daily
    ? "lançamento"
    : kind === "payment"
      ? "pagamento"
      : kind === "balance"
        ? "saldo"
        : "limite"
  useEffect(() => {
    ref.current?.showModal()
    ref.current?.querySelector("input")?.focus()
  }, [])

  async function save(form: HTMLFormElement) {
    const data = new FormData(form)
    const minute = day + "T" + time
    const at = minute === initial.slice(0, 16) ? initial : minute + ":00"
    const alreadyIncluded = included && !!observation
    const payload = deleting
      ? entry
        ? { kind: "delete", id: entry.id }
        : { kind: "removeLimit", month }
      : {
          kind,
          id: entry?.id,
          amount_cents: data.get("amount"),
          month,
          occurred_at: alreadyIncluded ? observation.occurred_at : at,
          included: alreadyIncluded,
          description: data.get("description"),
          category: data.get("category"),
          invoice_month: month,
          card_id: card,
          settles: data.has("settles"),
        }
    setBusy(true)
    try {
      const message = await changeAccount(payload)
      if (message) {
        setError(message)
        return
      }
      toast.success(deleting ? "Registro excluído." : "Registro salvo.")
      close()
    } catch {
      setError("Falha de conexão. Confira os registros antes de tentar novamente.")
    } finally {
      setBusy(false)
    }
  }
  return (
    <dialog
      ref={ref}
      aria-labelledby="editor-title"
      onCancel={(event) => {
        event.preventDefault()
        if (!busy) close()
      }}
      className="fixed inset-0 m-auto max-h-[92dvh] w-[calc(100%-2rem)] max-w-md rounded-2xl bg-card p-5 text-card-foreground shadow-xl backdrop:bg-black/50"
    >
      <form
        className="grid gap-4 text-sm [&_label]:grid [&_label]:gap-1.5 [&_input]:h-11"
        onSubmit={(event) => {
          event.preventDefault()
          void save(event.currentTarget)
        }}
      >
        <div className="flex items-center justify-between">
          <h2 id="editor-title" className="text-lg font-semibold">
            {deleting
              ? "Excluir"
              : isEdit
                ? "Editar"
                : kind === "limit"
                  ? "Definir"
                  : kind === "balance"
                    ? "Informar"
                    : "Novo"}{" "}
            {label}
          </h2>
          <Button
            type="button"
            variant="ghost"
            disabled={busy}
            onClick={close}
            aria-label="Fechar"
          >
            <X />
          </Button>
        </div>
        {kind === "payment" || kind === "limit" ? (
          <p>
            {card && names[card] + " · "}
            {formatMonthLabel(month)}
            {kind === "limit" && !deleting && " em diante, até você mudar"}
          </p>
        ) : null}
        {deleting ? (
          <p>
            Confirmar exclusão?{" "}
            {kind === "limit"
              ? "Se houver um limite de um mês anterior, ele volta a valer."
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
                defaultValue={amount === undefined ? "" : formatCentsForInput(amount)}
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
              </>
            )}
            {kind !== "limit" && (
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
      </form>
    </dialog>
  )
}
