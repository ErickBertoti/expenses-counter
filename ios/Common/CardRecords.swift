import FinanceCore
import SwiftUI

// O que Cartões mostra no iPhone e no Mac.

struct MonthlyExpensePanel: View {
    let expense: MonthlyExpense
    /// Salva e mostra o erro, se houver.
    let change: (@escaping () async throws -> Void) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        Panel {
            AdaptiveRow(alignment: .firstTextBaseline) {
                Text(expense.description).font(.headline)
                Spacer()
                Text(Money.format(expense.amountCents)).fontWeight(.semibold).monospacedDigit()
            }
            Text(
                "\(model.data?.cards.first { $0.id == expense.cardID }?.name ?? "Cartão") · "
                    + expense.periodLabel
            )
            .font(.minor)
            .foregroundStyle(.mutedInk)
            if let notes = expense.notes { Text(notes).font(.minor) }
            RecordActions(isDisabled: expense.isDisabled) {
                model.sheet = .monthlyExpense(MonthlyExpenseDraft(editing: expense))
            } toggle: {
                change {
                    try await model.service.setMonthlyExpense(
                        expense.id, disabled: !expense.isDisabled)
                }
            }
        }
        .opacity(expense.isDisabled ? 0.7 : 1)
    }
}

struct RecordActions: View {
    let isDisabled: Bool
    let edit: () -> Void
    let toggle: () -> Void

    var body: some View {
        HStack {
            PanelButton(title: "Editar", action: edit)
            PanelButton(title: isDisabled ? "Reativar" : "Desativar", action: toggle)
        }
    }
}

/// Status, cartão, ordem e o que entra nos totais.
struct FiltersSheet: View {
    @Binding var filters: CardFilters
    @Binding var sort: PurchaseSort
    let cards: [Card]
    let month: Month
    @Environment(\.dismiss) private var dismiss

    static func label(_ status: PurchaseStatus) -> String {
        switch status {
        case .active: "Em andamento"
        case .completed: "Concluídas"
        case .disabled: "Desativadas"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Status", selection: $filters.status) {
                        Text("Ativas e concluídas").tag(PurchaseStatus?.none)
                        ForEach([PurchaseStatus.active, .completed, .disabled], id: \.self) {
                            Text(Self.label($0)).tag(Optional($0))
                        }
                    }
                    Picker("Cartão", selection: $filters.cardID) {
                        Text("Todos").tag(String?.none)
                        ForEach(cards) { card in
                            Text(card.isArchived ? "\(card.name) (arquivado)" : card.name)
                                .tag(Optional(card.id))
                        }
                    }
                    Picker("Ordenar compras", selection: $sort) {
                        ForEach(PurchaseSort.allCases) { Text($0.label) }
                    }
                }
                .listRowBackground(Color.panel)
                Section {
                    Toggle("Só o que cai em \(month.name.lowercased())", isOn: $filters.onlyThisMonth)
                    Toggle("Incluir desativadas nos totais", isOn: $filters.includesDisabled)
                } footer: {
                    Text("Incluir as desativadas mostra e soma os valores delas, sem reativar nada.")
                        .foregroundStyle(.mutedInk)
                }
                .listRowBackground(Color.panel)
                Section {
                    Button("Limpar filtros") {
                        filters = CardFilters()
                        sort = .standard
                    }
                    .foregroundStyle(.brand)
                    .disabled(!filters.isActive && sort == .standard)
                }
                .listRowBackground(Color.panel)
            }
            .tint(.brand)
            .foregroundStyle(.ink)
            .scrollContentBackground(.hidden)
            .background(.page)
            .navigationTitle("Filtros")
            .inlineTitle()
            .toolbar { Button("Pronto") { dismiss() }.fontWeight(.semibold) }
        }
        .presentationDetents([.medium, .large])
    }
}
