"use client"

import { useState } from "react"
import { useAccountChange } from "@/app/gastos/use-account-change"
import { FormDialog } from "@/components/form-dialog"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { formatCentsForInput } from "@/lib/purchases"
import type { ReceivableItem } from "@/lib/receivables"

/** Something a person owes that did not come from a registered expense or purchase. */
export function DebtEditor({
  debt,
  people,
  today,
  close,
}: {
  debt: ReceivableItem | null
  people: string[]
  today: string
  close: () => void
}) {
  const { busy, error, setError, send } = useAccountChange(close)
  const [deleting, setDeleting] = useState(false)

  function save(form: HTMLFormElement) {
    if (deleting && debt)
      return void send({ kind: "deleteDebt", id: debt.id }, "Cobrança excluída.")
    const data = new FormData(form)
    void send(
      {
        kind: "debt",
        id: debt?.id,
        person: data.get("person"),
        amount_cents: data.get("amount"),
        description: data.get("description"),
        since: data.get("since"),
      },
      "Cobrança salva."
    )
  }
  return (
    <FormDialog
      title={deleting ? "Excluir cobrança" : debt ? "Editar cobrança" : "Nova cobrança"}
      busy={busy}
      close={close}
      submit={save}
    >
      {deleting ? (
        <p>Confirmar exclusão? Essa pessoa deixa de aparecer como devendo este valor.</p>
      ) : (
        <>
          <label>
            Quem te deve
            <Input
              name="person"
              required
              maxLength={80}
              list="people-who-owe"
              autoComplete="off"
              autoCapitalize="words"
              defaultValue={debt?.person ?? ""}
              placeholder="Nome"
            />
          </label>
          <datalist id="people-who-owe">
            {people.map((name) => (
              <option key={name} value={name} />
            ))}
          </datalist>
          <label>
            Valor (R$)
            <Input
              name="amount"
              required
              inputMode="decimal"
              defaultValue={debt ? formatCentsForInput(debt.amount_cents) : ""}
              placeholder="0,00"
            />
          </label>
          <label>
            Do quê
            <Input
              name="description"
              required
              maxLength={160}
              defaultValue={debt?.description ?? ""}
              placeholder="Ex. Uber da festa"
            />
          </label>
          <label>
            Desde quando
            <Input
              name="since"
              type="date"
              required
              max={today}
              defaultValue={debt?.since ?? today}
            />
          </label>
        </>
      )}
      {error && (
        <p role="alert" className="text-destructive">
          {error}
        </p>
      )}
      <div className="flex gap-3">
        {debt && (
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
