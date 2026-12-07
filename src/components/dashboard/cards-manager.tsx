"use client"

import { useActionState, useState, useTransition, type ComponentProps } from "react"
import {
  ArchiveIcon,
  ArchiveRestoreIcon,
  CreditCardIcon,
  Loader2Icon,
  PencilLineIcon,
  StarIcon,
  Trash2Icon,
} from "lucide-react"
import { toast } from "sonner"

import {
  deleteCard,
  saveCard,
  setCardArchived,
  setDefaultCard,
  type CardActionResult,
} from "@/app/card-actions"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import {
  Drawer,
  DrawerBody,
  DrawerClose,
  DrawerContent,
  DrawerDescription,
  DrawerHeader,
  DrawerHeading,
  DrawerTitle,
} from "@/components/ui/drawer"
import { Input } from "@/components/ui/input"
import { formatCardSchedule } from "@/lib/cards"
import type { CardFormState, CardRecord } from "@/lib/types"
import { cn } from "@/lib/utils"

type CardsManagerProps = {
  cards: CardRecord[]
  usage: Record<string, number>
  triggerClassName?: string
  triggerSize?: ComponentProps<typeof Button>["size"]
}

function FieldMessage({ id, message }: { id?: string; message?: string }) {
  if (!message) {
    return null
  }

  return (
    <p id={id} className="text-sm text-destructive">
      {message}
    </p>
  )
}

function CardForm({
  card,
  idPrefix,
  onCancel,
  onSaved,
}: {
  card?: CardRecord
  idPrefix: string
  onCancel?: () => void
  onSaved: () => void
}) {
  const [values, setValues] = useState({
    name: card?.name ?? "",
    closingDay: card?.closing_day ? String(card.closing_day) : "",
    dueDay: card?.due_day ? String(card.due_day) : "",
  })
  const [state, formAction, pending] = useActionState(
    async (previousState: CardFormState, formData: FormData) => {
      const result = await saveCard(previousState, formData)

      if (result.status === "success") {
        toast.success(card ? "Cartão atualizado." : "Cartão criado.")
        onSaved()
      }

      return result
    },
    { status: "idle" }
  )
  const errors = state.status === "error" ? state.fieldErrors ?? {} : {}
  const formError = state.status === "error" && !state.fieldErrors ? state.message : undefined

  function fieldId(name: string) {
    return `${idPrefix}-${name}`
  }

  return (
    <form action={formAction} className="flex flex-col gap-3">
      {card ? <input type="hidden" name="cardId" value={card.id} /> : null}
      <div className="flex flex-col gap-1.5">
        <label htmlFor={fieldId("name")} className="text-sm font-medium">
          Nome
        </label>
        <Input
          id={fieldId("name")}
          name="name"
          value={values.name}
          onChange={(event) => setValues((current) => ({ ...current, name: event.target.value }))}
          placeholder="Ex.: Nubank, cartão da mãe"
          aria-invalid={Boolean(errors.name) || undefined}
          aria-describedby={errors.name ? fieldId("name-error") : undefined}
          autoComplete="off"
          maxLength={80}
          required
        />
        <FieldMessage id={fieldId("name-error")} message={errors.name} />
      </div>
      <div className="grid grid-cols-2 gap-3">
        <div className="flex flex-col gap-1.5">
          <label htmlFor={fieldId("closingDay")} className="text-sm font-medium">
            Fecha dia
          </label>
          <Input
            id={fieldId("closingDay")}
            name="closingDay"
            type="number"
            inputMode="numeric"
            min={1}
            max={31}
            value={values.closingDay}
            onChange={(event) =>
              setValues((current) => ({ ...current, closingDay: event.target.value }))
            }
            placeholder="Opcional"
            aria-invalid={Boolean(errors.closingDay) || undefined}
          />
          <FieldMessage message={errors.closingDay} />
        </div>
        <div className="flex flex-col gap-1.5">
          <label htmlFor={fieldId("dueDay")} className="text-sm font-medium">
            Vence dia
          </label>
          <Input
            id={fieldId("dueDay")}
            name="dueDay"
            type="number"
            inputMode="numeric"
            min={1}
            max={31}
            value={values.dueDay}
            onChange={(event) =>
              setValues((current) => ({ ...current, dueDay: event.target.value }))
            }
            placeholder="Opcional"
            aria-invalid={Boolean(errors.dueDay) || undefined}
          />
          <FieldMessage message={errors.dueDay} />
        </div>
      </div>
      <p className="text-xs text-muted-foreground">
        Com o dia de fechamento, o mês da 1ª parcela das compras é sugerido sozinho.
      </p>
      <FieldMessage message={formError} />
      <div className="flex justify-end gap-2">
        {onCancel ? (
          <Button type="button" variant="ghost" onClick={onCancel} disabled={pending}>
            Cancelar
          </Button>
        ) : null}
        <Button type="submit" disabled={pending}>
          {pending ? <Loader2Icon className="animate-spin" data-icon="inline-start" /> : null}
          {card ? "Salvar cartão" : "Adicionar cartão"}
        </Button>
      </div>
    </form>
  )
}

function describeUsage(count: number) {
  if (count === 0) {
    return "Nenhum lançamento"
  }

  return count === 1 ? "1 lançamento" : `${count} lançamentos`
}

function CardRow({ card, usageCount }: { card: CardRecord; usageCount: number }) {
  const [editing, setEditing] = useState(false)
  const [confirmingDelete, setConfirmingDelete] = useState(false)
  const [pending, startTransition] = useTransition()
  const schedule = formatCardSchedule(card)
  const deleteBlockedReason = card.is_default
    ? "O cartão padrão não pode ser excluído."
    : usageCount > 0
      ? "Tem lançamentos: arquive para tirar dos formulários sem perder o histórico."
      : null

  function run(action: () => Promise<CardActionResult>, successMessage: string) {
    startTransition(async () => {
      const result = await action()
      if (result.status === "success") {
        toast.success(successMessage)
        setConfirmingDelete(false)
      } else {
        toast.error(result.message)
      }
    })
  }

  if (editing) {
    return (
      <li className="rounded-md border border-border p-4">
        <CardForm
          card={card}
          idPrefix={`card-${card.id}`}
          onCancel={() => setEditing(false)}
          onSaved={() => setEditing(false)}
        />
      </li>
    )
  }

  return (
    <li
      className={cn(
        "flex flex-col gap-3 rounded-md border border-border p-4",
        card.is_archived && "bg-muted/40"
      )}
    >
      <div className="flex items-start gap-3">
        <CreditCardIcon aria-hidden="true" className="mt-0.5 size-4 shrink-0 text-muted-foreground" />
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center gap-2">
            <span className="break-words font-medium">{card.name}</span>
            {card.is_default ? <Badge variant="secondary">Padrão</Badge> : null}
            {card.is_archived ? <Badge variant="outline">Arquivado</Badge> : null}
          </div>
          <p className="mt-1 text-sm text-muted-foreground">
            {[schedule || "Sem dia de fechamento", describeUsage(usageCount)].join(" · ")}
          </p>
        </div>
        {pending ? <Loader2Icon aria-label="Salvando" className="size-4 animate-spin text-muted-foreground" /> : null}
      </div>

      {confirmingDelete ? (
        <div
          role="alert"
          className="flex flex-col gap-3 rounded-md border border-destructive/30 bg-destructive/5 p-3 text-sm"
        >
          <p>Excluir o cartão {card.name}? Essa ação não pode ser desfeita.</p>
          <div className="flex justify-end gap-2">
            <Button
              type="button"
              variant="ghost"
              size="sm"
              disabled={pending}
              onClick={() => setConfirmingDelete(false)}
            >
              Cancelar
            </Button>
            <Button
              type="button"
              variant="destructive"
              size="sm"
              disabled={pending}
              onClick={() => run(() => deleteCard(card.id), "Cartão excluído.")}
            >
              Excluir cartão
            </Button>
          </div>
        </div>
      ) : (
        <div className="flex flex-wrap gap-2">
          <Button type="button" variant="outline" size="sm" disabled={pending} onClick={() => setEditing(true)}>
            <PencilLineIcon data-icon="inline-start" />
            Editar
          </Button>
          {!card.is_default && !card.is_archived ? (
            <Button
              type="button"
              variant="outline"
              size="sm"
              disabled={pending}
              onClick={() => run(() => setDefaultCard(card.id), `${card.name} agora é o cartão padrão.`)}
            >
              <StarIcon data-icon="inline-start" />
              Tornar padrão
            </Button>
          ) : null}
          {!card.is_default ? (
            <Button
              type="button"
              variant="outline"
              size="sm"
              disabled={pending}
              onClick={() =>
                run(
                  () => setCardArchived(card.id, !card.is_archived),
                  card.is_archived ? "Cartão desarquivado." : "Cartão arquivado."
                )
              }
            >
              {card.is_archived ? (
                <ArchiveRestoreIcon data-icon="inline-start" />
              ) : (
                <ArchiveIcon data-icon="inline-start" />
              )}
              {card.is_archived ? "Desarquivar" : "Arquivar"}
            </Button>
          ) : null}
          <Button
            type="button"
            variant="ghost"
            size="sm"
            disabled={pending || Boolean(deleteBlockedReason)}
            title={deleteBlockedReason ?? undefined}
            onClick={() => setConfirmingDelete(true)}
          >
            <Trash2Icon data-icon="inline-start" />
            Excluir
          </Button>
        </div>
      )}
      {deleteBlockedReason && !card.is_default && !card.is_archived ? (
        <p className="text-xs text-muted-foreground">{deleteBlockedReason}</p>
      ) : null}
    </li>
  )
}

export function CardsManager({
  cards,
  usage,
  triggerClassName,
  triggerSize = "default",
}: CardsManagerProps) {
  const [open, setOpen] = useState(false)
  const [newCardFormKey, setNewCardFormKey] = useState(0)
  const sortedCards = cards.toSorted(
    (left, right) => Number(left.is_archived) - Number(right.is_archived)
  )

  return (
    <>
      <Button
        type="button"
        variant="outline"
        size={triggerSize}
        className={triggerClassName}
        onClick={() => setOpen(true)}
      >
        <CreditCardIcon data-icon="inline-start" />
        Cartões
      </Button>
      <Drawer open={open} onOpenChange={setOpen}>
        <DrawerContent responsive>
          <DrawerHeader>
            <DrawerHeading>
              <DrawerTitle>Cartões</DrawerTitle>
              <DrawerDescription>
                O cartão padrão já vem escolhido nas compras novas. Arquivar tira o
                cartão dos formulários sem apagar o histórico.
              </DrawerDescription>
            </DrawerHeading>
            <DrawerClose />
          </DrawerHeader>
          <DrawerBody className="flex flex-col gap-6">
            <ul className="flex flex-col gap-3">
              {sortedCards.map((card) => (
                <CardRow key={card.id} card={card} usageCount={usage[card.id] ?? 0} />
              ))}
            </ul>
            <section aria-labelledby="new-card-heading" className="flex flex-col gap-3">
              <h3 id="new-card-heading" className="font-heading text-base font-semibold">
                Novo cartão
              </h3>
              <CardForm
                key={newCardFormKey}
                idPrefix="new-card"
                onSaved={() => setNewCardFormKey((key) => key + 1)}
              />
            </section>
          </DrawerBody>
        </DrawerContent>
      </Drawer>
    </>
  )
}
