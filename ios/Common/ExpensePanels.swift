import FinanceCore
import SwiftUI

// Os quadros de Meus gastos que o iPhone e o Mac mostram.

struct FreePanel: View {
    let report: MonthReport
    @Environment(AppModel.self) private var model

    private var summary: MonthSummary { report.summary }

    var body: some View {
        Panel {
            AdaptiveRow {
                Text("Livre para gastar").font(.headline)
                Spacer()
                PanelButton(
                    title: summary.limit == nil ? "Definir limite" : "Editar limite",
                    action: model.editLimit)
            }
            Metric(cents: summary.free)
                .foregroundStyle((summary.free ?? 0) < 0 ? .danger : .ink)
            Text(spentText).font(.minor).foregroundStyle(.mutedInk)
            if summary.unknownOut > 0 {
                Text("\(Money.format(summary.unknownOut)) em saídas não identificadas. Pode sobrar menos.")
                    .font(.minor)
                    .foregroundStyle(.danger)
            }
        }
    }

    private var spentText: String {
        let spent = Money.format(summary.spent)
        guard let limit = summary.limit else { return "\(spent) gastos no dia a dia" }
        let text = "\(spent) gastos de \(Money.format(limit))"
        guard let month = report.limitMonth, month != report.month else { return text }
        return "\(text) · limite definido em \(month.label.lowercased())"
    }
}

struct GapsPanel: View {
    let summary: MonthSummary

    var body: some View {
        Panel(style: .notice) {
            Text("Diferenças não identificadas").font(.headline)
            ForEach(summary.gaps) { gap in
                AdaptiveRow(alignment: .firstTextBaseline) {
                    Text("\(Clock.label(gap.from.occurredAt)) até \(Clock.label(gap.to.occurredAt))")
                        .font(.minor)
                    Spacer()
                    Text((gap.difference > 0 ? "+" : "") + Money.format(gap.difference))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                }
            }
            Text("Registre o que faltou na data em que aconteceu para explicar a diferença.")
                .font(.note)
                .foregroundStyle(.mutedInk)
        }

    }
}

struct BillsPanel: View {
    let report: MonthReport
    @Environment(AppModel.self) private var model

    private var summary: MonthSummary { report.summary }

    var body: some View {
        Panel {
            PanelTitle("Contas a pagar")
            if summary.bills.isEmpty {
                Text("Sem contas previstas neste mês.").foregroundStyle(.mutedInk)
            }
            DividedList(items: summary.bills) { bill in
                AdaptiveRow {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(bill.invoice.card.name).fontWeight(.semibold)
                        Text(details(of: bill)).font(.minor).foregroundStyle(.mutedInk)
                        if bill.open > 0 {
                            Text("Falta \(Money.format(bill.open))")
                        } else {
                            Text(bill.paid > 0 ? "Quitada" : "Sem cobrança")
                                .fontWeight(.medium)
                                .foregroundStyle(.positive)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 8) {
                        Text(Money.format(bill.invoice.monthCents)).fontWeight(.semibold).monospacedDigit()
                        if bill.open > 0 {
                            PanelButton(title: "Pagar") { model.pay(bill, month: report.month) }
                                .accessibilityLabel("Registrar pagamento de \(bill.invoice.card.name)")
                        }
                    }
                }
                .padding(.vertical, 10)
            }
        }
    }

    private func details(of bill: Bill) -> String {
        let paid = "Pago \(Money.format(bill.paid))"
        return bill.invoice.dueDate.map { "Vence dia \($0.suffix(2)) · \(paid)" } ?? paid
    }
}

struct CategoriesPanel: View {
    let summary: MonthSummary

    var body: some View {
        Panel {
            PanelTitle("Saídas por categoria", detail: Money.format(summary.spent))
            if summary.byCategory.isEmpty {
                Text("Sem gastos do dia a dia neste mês.").foregroundStyle(.mutedInk)
            }
            ForEach(summary.byCategory) { row in
                BarRow(
                    title: row.category.rawValue, value: Money.format(row.total),
                    share: Double(row.total) / Double(max(1, summary.spent)))
            }
        }
    }
}

struct MovementsPanel: View {
    let title: String
    let rows: [MonthSummary.Movement]
    let empty: String
    @Environment(AppModel.self) private var model

    var body: some View {
        Panel {
            PanelTitle(title, detail: "\(rows.count)")
            if rows.isEmpty { Text(empty).foregroundStyle(.mutedInk) }
            DividedList(items: rows) { row in
                EditableRow {
                    model.edit(row.entry)
                } content: {
                    MovementLabel(movement: row, cardNames: cardNames)
                }
                .entryMenu(row.entry)
            }
        }

    }

    private var cardNames: [String: String] {
        Dictionary((model.data?.cards ?? []).map { ($0.id, $0.name) }, uniquingKeysWith: { $1 })
    }
}

/// Todos os saldos informados, recolhidos até alguém querer ver.
struct BalancesPanel: View {
    let summary: MonthSummary
    @Environment(AppModel.self) private var model
    @State private var showsBalances = false

    var body: some View {
        Panel {
            DisclosureGroup(isExpanded: $showsBalances) {
                DividedList(items: summary.balances) { entry in
                    EditableRow {
                        model.edit(entry)
                    } content: {
                        Text(Clock.label(entry.occurredAt))
                        Spacer()
                        Text(Money.format(entry.amountCents)).fontWeight(.semibold).monospacedDigit()
                    }
                    .entryMenu(entry)
                }
                .padding(.top, 8)
            } label: {
                Text("Histórico de saldos (\(summary.balances.count))").font(.headline)
            }
        }
    }
}

struct MovementLabel: View {
    let movement: MonthSummary.Movement
    let cardNames: [String: String]
    @Environment(AppModel.self) private var model

    private var entry: Entry { movement.entry }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.description ?? entry.cardID.flatMap { cardNames[$0] } ?? "Cartão")
                .fontWeight(.medium)
            PhotoLabel(
                "\(Clock.shortLabel(entry.occurredAt)) · \(kind)", hasPhoto: model.withPhotos.contains(entry.id)
            )
                .font(.small)
                .foregroundStyle(.mutedInk)
            if movement.own < entry.amountCents {
                Text("Sua parte: \(Money.format(movement.own))").font(.small)
            }
        }
        .multilineTextAlignment(.leading)
        Spacer()
        Text((entry.kind == .income ? "+" : "") + Money.format(entry.flow))
            .fontWeight(.medium)
            .monospacedDigit()
            .foregroundStyle(entry.kind == .income ? .positive : .ink)
    }

    private var kind: String {
        entry.receivableID != nil
            ? "Recebimento" : entry.category?.rawValue ?? entry.invoiceMonth?.label ?? ""
    }
}

extension View {
    /// Editar e excluir com o botão direito. No iPhone, tocar já abre as duas opções.
    fileprivate func entryMenu(_ entry: Entry) -> some View {
        #if os(iOS)
        self
        #else
        modifier(EntryMenu(entry: entry))
        #endif
    }
}
