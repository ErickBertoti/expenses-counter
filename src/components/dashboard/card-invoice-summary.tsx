import Link from "next/link"
import { CreditCardIcon } from "lucide-react"

import { Badge } from "@/components/ui/badge"
import { buildReturnToPath, formatCurrencyFromCents } from "@/lib/purchases"
import type { CardInvoiceSummary as CardInvoice, DashboardFilters } from "@/lib/types"
import { cn } from "@/lib/utils"

type CardInvoiceSummaryProps = {
  filters: DashboardFilters
  invoices: CardInvoice[]
  monthLabel: string
  variant?: "desktop" | "mobile"
}

function formatDueDate(dueDate: string) {
  const [, month, day] = dueDate.split("-")
  return `${day}/${month}`
}

function describeItems(count: number) {
  return count === 1 ? "1 item" : `${count} itens`
}

/**
 * What is due on each card in the focus month. Selecting a card filters the
 * dashboard by it; selecting it again clears the filter.
 */
export function CardInvoiceSummary({
  filters,
  invoices,
  monthLabel,
  variant = "desktop",
}: CardInvoiceSummaryProps) {
  if (invoices.length < 2) {
    return null
  }

  const isMobile = variant === "mobile"

  return (
    <section
      aria-labelledby={`card-invoices-${variant}`}
      className={cn("rounded-lg border border-border bg-card", isMobile ? "p-4" : "p-5")}
    >
      <div className="flex flex-wrap items-end justify-between gap-2">
        <div>
          <div className="text-xs uppercase tracking-[0.12em] text-muted-foreground">
            Fatura por cartão
          </div>
          <h2
            id={`card-invoices-${variant}`}
            className={cn("mt-1 font-heading font-semibold", isMobile ? "text-lg" : "text-xl")}
          >
            Quanto pagar em {monthLabel}
          </h2>
        </div>
        {filters.cardId ? (
          <Link
            href={buildReturnToPath({ ...filters, cardId: "" })}
            scroll={false}
            className="text-sm text-muted-foreground underline-offset-4 hover:text-foreground hover:underline"
          >
            Ver todos os cartões
          </Link>
        ) : null}
      </div>

      <ul
        className={cn(
          "mt-4 grid gap-3",
          isMobile ? "grid-cols-1" : "sm:grid-cols-2 xl:grid-cols-4"
        )}
      >
        {invoices.map((invoice) => {
          const active = filters.cardId === invoice.card_id
          const href = buildReturnToPath({
            ...filters,
            cardId: active ? "" : invoice.card_id,
          })
          const details = [
            describeItems(invoice.item_count),
            invoice.due_date ? `vence ${formatDueDate(invoice.due_date)}` : null,
          ].filter(Boolean)

          return (
            <li key={invoice.card_id}>
              <Link
                href={href}
                scroll={false}
                aria-current={active ? "true" : undefined}
                aria-label={`${active ? "Remover filtro do" : "Filtrar pelo"} cartão ${invoice.card_name}: ${formatCurrencyFromCents(invoice.month_total_cents)} em ${monthLabel}`}
                className={cn(
                  "flex h-full flex-col gap-2 rounded-md border p-4 transition-colors",
                  "focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2",
                  active
                    ? "border-primary bg-primary/5"
                    : "border-border hover:bg-muted/60"
                )}
              >
                <div className="flex min-w-0 items-center gap-2">
                  <CreditCardIcon aria-hidden="true" className="size-4 shrink-0 text-muted-foreground" />
                  <span className="min-w-0 truncate text-sm font-medium">{invoice.card_name}</span>
                  {invoice.is_default ? (
                    <Badge variant="secondary" className="ml-auto shrink-0">
                      Padrão
                    </Badge>
                  ) : invoice.is_archived ? (
                    <Badge variant="outline" className="ml-auto shrink-0">
                      Arquivado
                    </Badge>
                  ) : null}
                </div>
                <div className="text-2xl font-semibold tracking-tight tabular-nums">
                  {formatCurrencyFromCents(invoice.month_total_cents)}
                </div>
                <div className="text-xs text-muted-foreground">{details.join(" · ")}</div>
                <div className="mt-auto border-t border-border pt-2 text-xs text-muted-foreground">
                  Falta{" "}
                  <span className="font-medium text-foreground tabular-nums">
                    {formatCurrencyFromCents(invoice.remaining_amount_cents)}
                  </span>{" "}
                  em parcelas neste cartão
                </div>
              </Link>
            </li>
          )
        })}
      </ul>
    </section>
  )
}
