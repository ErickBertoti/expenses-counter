"use client"

import { useState, useTransition, type KeyboardEvent, type ReactNode } from "react"
import { Loader2Icon, PlusIcon } from "lucide-react"

import { saveCard } from "@/app/card-actions"
import { Button } from "@/components/ui/button"
import {
  Field,
  FieldContent,
  FieldDescription,
  FieldLabel,
} from "@/components/ui/field"
import { Input } from "@/components/ui/input"
import {
  Select,
  SelectContent,
  SelectGroup,
  SelectItem,
  SelectSeparator,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select"
import { getSelectableCards } from "@/lib/cards"
import type { CardFormField, CardRecord } from "@/lib/types"

const NEW_CARD_VALUE = "__new_card__"

type CardSelectFieldProps = {
  cards: CardRecord[]
  description?: ReactNode
  error?: string
  id: string
  value: string
  onCardChange: (card: CardRecord) => void
}

function InlineError({ message }: { message?: string }) {
  if (!message) {
    return null
  }

  return <p className="text-sm text-destructive">{message}</p>
}

/**
 * The card picker of the expense forms. Archived cards are hidden unless the
 * record already uses one, and "+ Novo cartão" creates a card without leaving
 * the form. The creation fields have no `name`, so they are never submitted
 * with the expense form they sit in.
 */
export function CardSelectField({
  cards,
  description,
  error,
  id,
  value,
  onCardChange,
}: CardSelectFieldProps) {
  const [createdCards, setCreatedCards] = useState<CardRecord[]>([])
  const [creating, setCreating] = useState(false)
  const [newCard, setNewCard] = useState({ name: "", closingDay: "", dueDay: "" })
  const [createErrors, setCreateErrors] = useState<
    Partial<Record<CardFormField | "form", string>>
  >({})
  const [pending, startTransition] = useTransition()

  const knownIds = new Set(cards.map((card) => card.id))
  const allCards = [...cards, ...createdCards.filter((card) => !knownIds.has(card.id))]
  const selectableCards = getSelectableCards(allCards, value)

  function handleValueChange(nextValue: string | null) {
    if (nextValue === NEW_CARD_VALUE) {
      setCreating(true)
      return
    }

    const card = allCards.find((item) => item.id === nextValue)
    if (card) {
      onCardChange(card)
    }
  }

  function closeCreation() {
    setCreating(false)
    setNewCard({ name: "", closingDay: "", dueDay: "" })
    setCreateErrors({})
  }

  function createCard() {
    const formData = new FormData()
    formData.set("name", newCard.name)
    formData.set("closingDay", newCard.closingDay)
    formData.set("dueDay", newCard.dueDay)

    startTransition(async () => {
      const result = await saveCard({ status: "idle" }, formData)

      if (result.status === "success" && result.card) {
        const card = result.card
        setCreatedCards((current) => [...current, card])
        onCardChange(card)
        closeCreation()
        return
      }

      setCreateErrors({ ...result.fieldErrors, form: result.fieldErrors ? undefined : result.message })
    })
  }

  function handleCreationKeyDown(event: KeyboardEvent<HTMLInputElement>) {
    // Enter would submit the expense form this panel sits in.
    if (event.key === "Enter") {
      event.preventDefault()
      createCard()
    } else if (event.key === "Escape") {
      // Close only this panel, not the drawer around the form.
      event.preventDefault()
      event.stopPropagation()
      closeCreation()
    }
  }

  return (
    <Field data-invalid={Boolean(error) || undefined}>
      <FieldLabel htmlFor={id}>Cartão</FieldLabel>
      <FieldContent>
        <Select id={id} name="cardId" value={value} onValueChange={handleValueChange}>
          <SelectTrigger className="w-full" aria-invalid={Boolean(error) || undefined}>
            <SelectValue placeholder="Selecione um cartão">
              {allCards.find((card) => card.id === value)?.name}
            </SelectValue>
          </SelectTrigger>
          <SelectContent>
            <SelectGroup>
              {selectableCards.map((card) => (
                <SelectItem key={card.id} value={card.id}>
                  {card.is_archived ? `${card.name} (arquivado)` : card.name}
                </SelectItem>
              ))}
            </SelectGroup>
            <SelectSeparator />
            <SelectGroup>
              <SelectItem value={NEW_CARD_VALUE}>
                <PlusIcon aria-hidden="true" />
                Novo cartão
              </SelectItem>
            </SelectGroup>
          </SelectContent>
        </Select>

        {creating ? (
          <div
            role="group"
            aria-label="Novo cartão"
            className="flex flex-col gap-3 rounded-md border border-border bg-muted/40 p-3"
          >
            <div className="flex flex-col gap-1.5">
              <label htmlFor={`${id}-new-name`} className="text-sm font-medium">
                Nome do cartão
              </label>
              <Input
                id={`${id}-new-name`}
                value={newCard.name}
                onChange={(event) => setNewCard((current) => ({ ...current, name: event.target.value }))}
                onKeyDown={handleCreationKeyDown}
                placeholder="Ex.: Nubank, cartão da mãe"
                aria-invalid={Boolean(createErrors.name) || undefined}
                autoComplete="off"
                autoFocus
                maxLength={80}
              />
              <InlineError message={createErrors.name} />
            </div>
            <div className="grid grid-cols-2 gap-3">
              <div className="flex flex-col gap-1.5">
                <label htmlFor={`${id}-new-closing`} className="text-sm font-medium">
                  Fecha dia
                </label>
                <Input
                  id={`${id}-new-closing`}
                  type="number"
                  inputMode="numeric"
                  min={1}
                  max={31}
                  value={newCard.closingDay}
                  onChange={(event) =>
                    setNewCard((current) => ({ ...current, closingDay: event.target.value }))
                  }
                  onKeyDown={handleCreationKeyDown}
                  placeholder="Opcional"
                  aria-invalid={Boolean(createErrors.closingDay) || undefined}
                />
                <InlineError message={createErrors.closingDay} />
              </div>
              <div className="flex flex-col gap-1.5">
                <label htmlFor={`${id}-new-due`} className="text-sm font-medium">
                  Vence dia
                </label>
                <Input
                  id={`${id}-new-due`}
                  type="number"
                  inputMode="numeric"
                  min={1}
                  max={31}
                  value={newCard.dueDay}
                  onChange={(event) =>
                    setNewCard((current) => ({ ...current, dueDay: event.target.value }))
                  }
                  onKeyDown={handleCreationKeyDown}
                  placeholder="Opcional"
                  aria-invalid={Boolean(createErrors.dueDay) || undefined}
                />
                <InlineError message={createErrors.dueDay} />
              </div>
            </div>
            <InlineError message={createErrors.form} />
            <div className="flex justify-end gap-2">
              <Button type="button" variant="ghost" size="sm" onClick={closeCreation} disabled={pending}>
                Cancelar
              </Button>
              <Button type="button" size="sm" onClick={createCard} disabled={pending}>
                {pending ? <Loader2Icon className="animate-spin" data-icon="inline-start" /> : null}
                Criar cartão
              </Button>
            </div>
          </div>
        ) : null}

        {description ? <FieldDescription>{description}</FieldDescription> : null}
        <InlineError message={error} />
      </FieldContent>
    </Field>
  )
}
