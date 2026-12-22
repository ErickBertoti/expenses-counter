import FinanceCore
import SwiftUI

struct ReceivablesView: View {
    @Environment(AppModel.self) private var model
    @State private var showsSettled = false

    var body: some View {
        if let summary = model.receivables {
            Panel(style: .brand) {
                Label("Total a receber", systemImage: "person.2").font(.headline)
                Metric(cents: summary.open)
                Text(subtitle(summary.people.count)).font(.footnote)
            }
            if model.data?.receivables.isEmpty == true {
                Text(
                    "Para dividir um gasto ou uma compra no cartão, use “Dividir com alguém” ao "
                        + "registrar. Para algo que não está registrado, use “Nova cobrança”."
                )
                .font(.subheadline)
                .foregroundStyle(.mutedInk)
            }
            ForEach(summary.people) { group in
                Panel {
                    PanelTitle(group.person, detail: Money.format(group.open))
                    DividedList(items: group.items) { item in openItem(item) }
                }
            }
            if !summary.settled.isEmpty { settled(summary.settled) }
        }
    }

    private func subtitle(_ count: Int) -> String {
        switch count {
        case 0: "Ninguém te deve nada no momento."
        case 1: "De 1 pessoa"
        default: "De \(count) pessoas"
        }
    }

    private func openItem(_ item: ReceivablesSummary.Item) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            EditableRow {
                model.edit(item)
            } content: {
                ItemLabel(item: item)
                Spacer()
            }
            receipts(of: item)
            AdaptiveRow {
                Text("Falta \(Money.format(item.open))")
                if item.received > 0 {
                    Text("de \(Money.format(item.receivable.amountCents))").foregroundStyle(.mutedInk)
                }
                Spacer()
                PanelButton(title: "Recebi") { model.receive(item) }
                    .accessibilityLabel("Registrar recebimento de \(item.receivable.person)")
            }
            .font(.subheadline)
        }
        .padding(.vertical, 8)
    }

    private func receipts(of item: ReceivablesSummary.Item) -> some View {
        ForEach(item.receipts) { receipt in
            Button {
                model.edit(receipt)
            } label: {
                Text("Recebido \(Money.format(receipt.amountCents)) em \(CivilDate.label(receipt.day))")
                    .font(.caption)
                    .underline()
                    .foregroundStyle(.positive)
                    .padding(.vertical, 4)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Abre para editar")
        }
    }

    private func settled(_ items: [ReceivablesSummary.Item]) -> some View {
        Panel {
            DisclosureGroup(isExpanded: $showsSettled) {
                DividedList(items: items) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        EditableRow {
                            model.edit(item)
                        } content: {
                            ItemLabel(item: item)
                            Spacer()
                            VStack(alignment: .trailing) {
                                Text(item.receivable.person)
                                Text(Money.format(item.receivable.amountCents))
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                            }
                            .font(.subheadline)
                        }
                        receipts(of: item)
                    }
                }
                .padding(.top, 8)
            } label: {
                Text("Já recebidos (\(items.count))").font(.headline)
            }
        }
    }
}

private struct ItemLabel: View {
    let item: ReceivablesSummary.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.label).fontWeight(.medium)
            Text(detail).font(.caption).foregroundStyle(.mutedInk)
        }
        .multilineTextAlignment(.leading)
    }

    private var detail: String {
        let days = CivilDate.days(from: item.date, to: Clock.today())
        let age = days <= 0 ? "hoje" : days == 1 ? "ontem" : "há \(days) dias"
        return "\(CivilDate.label(item.date)) · \(age)"
            + (item.receivable.purchaseID != nil ? " · compra no cartão" : "")
            + (item.isDisabled ? " (desativada)" : "")
    }
}
