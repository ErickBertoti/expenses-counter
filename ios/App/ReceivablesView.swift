import FinanceCore
import SwiftUI

struct ReceivablesView: View {
    @Environment(AppModel.self) private var model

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
                    DividedList(items: group.items) { ReceivableRow(item: $0) }
                }
            }
            if !summary.settled.isEmpty { SettledPanel(items: summary.settled) }
        }
    }

    private func subtitle(_ count: Int) -> String {
        switch count {
        case 0: "Ninguém te deve nada no momento."
        case 1: "De 1 pessoa"
        default: "De \(count) pessoas"
        }
    }
}
