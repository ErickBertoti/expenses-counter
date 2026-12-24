import FinanceCore
import SwiftUI

/// Uma compra que ainda não existe e o que ela muda. Fechar descarta tudo.
struct SimulationView: View {
    private enum Registration: Identifiable {
        case purchase(PurchaseDraft)
        case monthly(MonthlyExpenseDraft)

        var id: UUID {
            switch self {
            case .purchase(let draft): draft.id
            case .monthly(let draft): draft.id
            }
        }
    }

    @State private var draft: SimulationDraft
    @State private var registration: Registration?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    init(cards: [Card], current: Month) {
        _draft = State(initialValue: SimulationDraft(cards: cards, current: current))
    }

    private var cards: [Card] { (model.data?.cards ?? []).selectable(including: nil) }

    var body: some View {
        NavigationStack {
            Group {
                if cards.isEmpty {
                    ContentUnavailableView(
                        "Nenhum cartão ativo", systemImage: "creditcard",
                        description: Text("Cadastre um cartão em Cartões › Gerenciar para simular uma compra."))
                } else {
                    form
                }
            }
            .background(.page)
            .navigationTitle("Simular compra")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .sheet(item: $registration) { registration in
            // Depois de salvar, a compra existe, e a simulação a contaria duas vezes.
            let close = { model.sheet = nil }
            Group {
                switch registration {
                case .purchase(let draft): PurchaseEditor(draft: draft, fromShopping: false, afterSaving: close)
                case .monthly(let draft): MonthlyExpenseEditor(draft: draft, afterSaving: close)
                }
            }
            .tint(.brand)
            .foregroundStyle(.ink)
        }
    }

    private var form: some View {
        Form {
            SimulationFields(draft: $draft, cards: cards).listRowBackground(Color.panel)
            if draft.amount.isEmpty {
                message("Digite o valor para ver como fica. Nada é salvo.")
            } else {
                result
            }
        }
        .scrollContentBackground(.hidden)
        .listSectionSpacing(16)
        // O resultado fica embaixo do teclado.
        .scrollDismissesKeyboard(.immediately)
    }

    @ViewBuilder private var result: some View {
        switch Result(catching: { () throws(FormError) in
            try Simulation(draft, in: model.data ?? Finances(), current: model.current)
        }) {
        case .success(let simulation):
            Section {
                SimulationPanels(simulation: simulation, installmentCount: $draft.installmentCount)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            Section {
                Button(
                    draft.kind == .purchase ? "Comprei, registrar" : "Assinei, registrar",
                    systemImage: "checkmark.circle", action: register)
            } footer: {
                Text("Abre o formulário preenchido. Só ele salva na sua conta.").foregroundStyle(.mutedInk)
            }
            .listRowBackground(Color.panel)
        case .failure(let problem): message(problem.message)
        }
    }

    private func message(_ text: String) -> some View {
        Section {
            Text(text)
                .foregroundStyle(.mutedInk)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .listRowBackground(Color.clear)
    }

    private func register() {
        registration = draft.kind == .purchase ? .purchase(draft.purchase) : .monthly(draft.monthly)
    }
}
