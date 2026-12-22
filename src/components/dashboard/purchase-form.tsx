"use client"

import { useActionState, useRef, useState } from "react"
import { PencilLineIcon, PlusIcon } from "lucide-react"

import { savePurchase } from "@/app/actions"
import { SplitFields } from "@/components/split-fields"
import { CardSelectField } from "@/components/dashboard/card-select-field"
import {
  ExpenseFormLayout,
  useExpenseForm,
  type ExpenseFormStatus,
} from "@/components/dashboard/expense-form-layout"
import {
  Field,
  FieldContent,
  FieldDescription,
  FieldGroup,
  FieldLabel,
} from "@/components/ui/field"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Textarea } from "@/components/ui/textarea"
import { suggestFirstInstallmentMonth } from "@/lib/cards"
import { formatMonthLabel, parseCurrencyInputToCents } from "@/lib/purchases"
import type { SplitDraft } from "@/lib/receivables"
import type {
  CardRecord,
  PurchaseFormState,
  PurchaseFormValues,
} from "@/lib/types"
import { cn } from "@/lib/utils"

const initialState: PurchaseFormState = {
  status: "idle",
}

type PurchaseFormProps = {
  cards: CardRecord[]
  idPrefix?: string
  initialValues: PurchaseFormValues
  isEditing: boolean
  people: string[]
  returnTo: string
  onCancel: () => void
  onStatusChange: (status: ExpenseFormStatus) => void
}

/**
 * A new purchase starts with the first installment month suggested by its
 * card's closing day. This happens before the form snapshots its initial
 * values, so an untouched form is never marked as a dirty draft.
 */
function withSuggestedFirstInstallmentMonth(
  initialValues: PurchaseFormValues,
  cards: CardRecord[],
  isEditing: boolean
) {
  if (isEditing) {
    return initialValues
  }

  const card = cards.find((item) => item.id === initialValues.cardId)
  const suggestion = suggestFirstInstallmentMonth(initialValues.purchaseDate, card)
  return suggestion ? { ...initialValues, firstInstallmentMonth: suggestion } : initialValues
}

function FieldError({ message }: { message?: string }) {
  if (!message) {
    return null
  }

  return <p className="text-sm text-destructive">{message}</p>
}

export function PurchaseForm({
  cards,
  idPrefix = "purchase-form",
  initialValues,
  isEditing,
  people,
  returnTo,
  onCancel,
  onStatusChange,
}: PurchaseFormProps) {
  const [state, formAction, pending] = useActionState(savePurchase, initialState)
  const [formInitialValues] = useState(() =>
    withSuggestedFirstInstallmentMonth(initialValues, cards, isEditing)
  )
  const form = useExpenseForm(formInitialValues, pending, state, onStatusChange)
  const { values, onFieldChange, setFieldValue } = form
  const [pickedCard, setPickedCard] = useState<CardRecord | null>(null)
  // Once the month is edited by hand, card and date changes stop overriding it.
  const monthEditedRef = useRef(false)
  const selectedCard =
    pickedCard?.id === values.cardId
      ? pickedCard
      : cards.find((card) => card.id === values.cardId)
  const suggestedMonth = suggestFirstInstallmentMonth(values.purchaseDate, selectedCard)

  function applySuggestion(card: CardRecord | undefined, purchaseDate: string) {
    if (monthEditedRef.current) {
      return
    }

    const suggestion = suggestFirstInstallmentMonth(purchaseDate, card)
    if (suggestion) {
      setFieldValue("firstInstallmentMonth", suggestion)
    }
  }

  function handleCardChange(card: CardRecord) {
    setPickedCard(card)
    setFieldValue("cardId", card.id)
    applySuggestion(card, values.purchaseDate)
  }
  const title = isEditing ? "Editar compra" : "Nova compra parcelada"
  const description = "Cadastre compras antigas ou atuais. O andamento das parcelas é calculado pelo mês inicial."

  function fieldId(name: string) {
    return `${idPrefix}-${name}`
  }

  const alertMessage = state.message ? (
    <div
      role="alert"
      className={cn(
        "rounded-md border px-4 py-3 text-sm",
        state.status === "error"
          ? "border-destructive/20 bg-destructive/10 text-destructive"
          : "border-[var(--success-border)] bg-[var(--success-bg)] text-[var(--success)]"
      )}
    >
      {state.message}
    </div>
  ) : null

  const fields = (
    <FieldGroup className="gap-4 lg:gap-5">
      <Field data-invalid={Boolean(state.fieldErrors?.description) || undefined}>
        <FieldLabel htmlFor={fieldId("description")}>Descrição</FieldLabel>
        <FieldContent>
          <Input
            id={fieldId("description")}
            name="description"
            value={values.description}
            onChange={onFieldChange}
            placeholder="Ex.: Notebook, curso, viagem"
            aria-invalid={Boolean(state.fieldErrors?.description) || undefined}
            autoCapitalize="sentences"
            autoComplete="off"
            enterKeyHint="next"
            required
          />
          <FieldDescription>
            Use um nome curto para reconhecer a compra na lista.
          </FieldDescription>
          <FieldError message={state.fieldErrors?.description} />
        </FieldContent>
      </Field>

      <CardSelectField
        cards={cards}
        error={state.fieldErrors?.cardId}
        id={fieldId("cardId")}
        value={values.cardId}
        onCardChange={handleCardChange}
      />

      <Field data-invalid={Boolean(state.fieldErrors?.purchaseDate) || undefined}>
        <FieldLabel htmlFor={fieldId("purchaseDate")}>Data da compra</FieldLabel>
        <FieldContent>
          <Input
            id={fieldId("purchaseDate")}
            name="purchaseDate"
            type="date"
            value={values.purchaseDate}
            onChange={(event) => {
              onFieldChange(event)
              applySuggestion(selectedCard, event.target.value)
            }}
            aria-invalid={Boolean(state.fieldErrors?.purchaseDate) || undefined}
            enterKeyHint="next"
            required
          />
          <FieldError message={state.fieldErrors?.purchaseDate} />
        </FieldContent>
      </Field>

      <Field
        data-invalid={Boolean(state.fieldErrors?.firstInstallmentMonth) || undefined}
      >
        <FieldLabel htmlFor={fieldId("firstInstallmentMonth")}>
          Mês da 1ª parcela
        </FieldLabel>
        <FieldContent>
          <Input
            id={fieldId("firstInstallmentMonth")}
            name="firstInstallmentMonth"
            type="month"
            value={values.firstInstallmentMonth}
            onChange={(event) => {
              monthEditedRef.current = true
              onFieldChange(event)
            }}
            aria-invalid={
              Boolean(state.fieldErrors?.firstInstallmentMonth) || undefined
            }
            enterKeyHint="next"
            required
          />
          <FieldDescription>
            {suggestedMonth && selectedCard?.closing_day ? (
              values.firstInstallmentMonth === suggestedMonth ? (
                <>Sugerido pelo fechamento do cartão, no dia {selectedCard.closing_day}.</>
              ) : (
                <>
                  Pelo fechamento do cartão, no dia {selectedCard.closing_day}, a 1ª
                  parcela cairia em {formatMonthLabel(suggestedMonth).toLowerCase()}.{" "}
                  <Button
                    type="button"
                    variant="link"
                    size="xs"
                    className="h-auto px-0 align-baseline"
                    onClick={() => {
                      monthEditedRef.current = false
                      setFieldValue("firstInstallmentMonth", suggestedMonth)
                    }}
                  >
                    Usar sugestão
                  </Button>
                </>
              )
            ) : (
              "Esse campo decide em que mês a compra começa a pesar no total mensal."
            )}
          </FieldDescription>
          <FieldError message={state.fieldErrors?.firstInstallmentMonth} />
        </FieldContent>
      </Field>

      <Field data-invalid={Boolean(state.fieldErrors?.installmentCount) || undefined}>
        <FieldLabel htmlFor={fieldId("installmentCount")}>Número de parcelas</FieldLabel>
        <FieldContent>
          <Input
            id={fieldId("installmentCount")}
            name="installmentCount"
            type="number"
            min={1}
            max={120}
            value={values.installmentCount}
            onChange={onFieldChange}
            aria-invalid={Boolean(state.fieldErrors?.installmentCount) || undefined}
            enterKeyHint="next"
            inputMode="numeric"
            required
          />
          <FieldError message={state.fieldErrors?.installmentCount} />
        </FieldContent>
      </Field>

      <Field data-invalid={Boolean(state.fieldErrors?.totalAmount) || undefined}>
        <FieldLabel htmlFor={fieldId("totalAmount")}>Valor total</FieldLabel>
        <FieldContent>
          <Input
            id={fieldId("totalAmount")}
            name="totalAmount"
            value={values.totalAmount}
            onChange={onFieldChange}
            inputMode="decimal"
            placeholder="Ex.: 249,90"
            aria-invalid={Boolean(state.fieldErrors?.totalAmount) || undefined}
            autoComplete="off"
            enterKeyHint="next"
            spellCheck={false}
            required
          />
          <FieldDescription>
            Informe o total já com juros, se houver. Aceita vírgula ou ponto.
          </FieldDescription>
          <FieldError message={state.fieldErrors?.totalAmount} />
        </FieldContent>
      </Field>

      <SplitFields
        draft={JSON.parse(values.split) as SplitDraft}
        total={parseCurrencyInputToCents(values.totalAmount)}
        people={people}
        error={state.fieldErrors?.split}
        onChange={(draft) => setFieldValue("split", JSON.stringify(draft))}
      />

      <Field data-invalid={Boolean(state.fieldErrors?.notes) || undefined}>
        <FieldLabel htmlFor={fieldId("notes")}>Observações</FieldLabel>
        <FieldContent>
          <Textarea
            id={fieldId("notes")}
            name="notes"
            value={values.notes}
            onChange={onFieldChange}
            placeholder="Opcional. Ex.: promoção, item compartilhado, lembrete."
            aria-invalid={Boolean(state.fieldErrors?.notes) || undefined}
            enterKeyHint="done"
            rows={3}
          />
          <FieldError message={state.fieldErrors?.notes} />
        </FieldContent>
      </Field>
    </FieldGroup>
  )

  return (
    <ExpenseFormLayout
      form={form}
      action={formAction}
      title={title}
      description={description}
      icon={isEditing ? <PencilLineIcon aria-hidden="true" /> : <PlusIcon aria-hidden="true" />}
      submitLabel={isEditing ? "Salvar alterações" : "Registrar compra"}
      pending={pending}
      onCancel={onCancel}
      onStatusChange={onStatusChange}
      alert={alertMessage}
      hiddenFields={
        <>
          <input type="hidden" name="purchaseId" value={initialValues.purchaseId ?? ""} />
          <input type="hidden" name="redirectTo" value={returnTo} />
          <input type="hidden" name="split" value={values.split} />
        </>
      }
    >
      {fields}
    </ExpenseFormLayout>
  )
}
