import FinanceCore
import SwiftUI

// As linhas de A receber que o iPhone e o Mac mostram.

/// O que falta receber, com os recebimentos e o botão "Recebi".
struct ReceivableRow: View {
    let item: ReceivablesSummary.Item
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            EditableRow {
                model.edit(item)
            } content: {
                ItemLabel(item: item)
                Spacer()
            }
            ReceiptLinks(item: item)
            AdaptiveRow {
                Text("Falta \(Money.format(item.open))")
                if item.received > 0 {
                    Text("de \(Money.format(item.receivable.amountCents))").foregroundStyle(.mutedInk)
                }
                Spacer()
                PanelButton(title: "Recebi") { model.receive(item) }
                    .accessibilityLabel("Registrar recebimento de \(item.receivable.person)")
            }
            .font(.minor)
        }
        .padding(.vertical, 8)
    }
}

private struct ReceiptLinks: View {
    let item: ReceivablesSummary.Item
    @Environment(AppModel.self) private var model

    var body: some View {
        ForEach(item.receipts) { receipt in
            Button {
                model.edit(receipt)
            } label: {
                Text("Recebido \(Money.format(receipt.amountCents)) em \(CivilDate.label(receipt.day))")
                    .font(.small)
                    .underline()
                    .foregroundStyle(.positive)
                    .padding(.vertical, 4)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Abre para editar")
        }

    }
}

struct SettledPanel: View {
    let items: [ReceivablesSummary.Item]
    @Environment(AppModel.self) private var model
    @State private var showsSettled = false

    var body: some View {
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
                            .font(.minor)
                        }
                        ReceiptLinks(item: item)
                    }
                }
                .padding(.top, 8)
            } label: {
                Text("Já recebidos (\(items.count))").font(.headline)
            }
        }
    }
}

struct ItemLabel: View {
    let item: ReceivablesSummary.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.label).fontWeight(.medium)
            Text(detail).font(.small).foregroundStyle(.mutedInk)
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
