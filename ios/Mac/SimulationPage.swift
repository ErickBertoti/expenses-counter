import FinanceCore
import SwiftUI

/// Uma compra que ainda não existe: os campos parados à esquerda e o que ela muda à direita.
struct SimulationPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Browser.self) private var browser
    @State private var isWide = false

    private var cards: [Card] { (model.data?.cards ?? []).selectable(including: nil) }
    private var blank: SimulationDraft {
        SimulationDraft(cards: model.data?.cards ?? [], current: model.current)
    }

    var body: some View {
        Group {
            if cards.isEmpty {
                ContentUnavailableView(
                    "Nenhum cartão ativo", systemImage: "creditcard",
                    description: Text("Cadastre um cartão em Cartões › Gerenciar cartões para simular uma compra."))
            } else if let shown = browser.simulation {
                // Ao terminar, a tela ainda lê o rascunho por um instante. `Binding(_:)` cairia nessa hora.
                let draft = Binding(
                    get: { browser.simulation ?? shown },
                    set: { if browser.simulation != nil { browser.simulation = $0 } })
                HStack(alignment: .top, spacing: 0) {
                    ScrollView { fields(draft) }.frame(width: 320)
                    ScrollView { result(draft) }.frame(maxWidth: .infinity)
                }
            } else {
                // Sem nenhuma tela aqui, `onAppear` não rodaria.
                Color.clear
            }
        }
        .onAppear {
            if browser.simulation == nil { browser.simulation = blank }
            browser.simulation?.update(model.data?.cards ?? [])
        }
        .onChange(of: model.data?.cards) { browser.simulation?.update(model.data?.cards ?? []) }
    }

    private func fields(_ draft: Binding<SimulationDraft>) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Form {
                SimulationFields(draft: draft, cards: cards, focusesAmount: false).listRowBackground(Color.panel)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button(draft.wrappedValue.kind == .purchase ? "Comprei, registrar…" : "Assinei, registrar…") {
                        register(draft.wrappedValue)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.wrappedValue.amount.isEmpty)
                    Button("Limpar") { browser.simulation = blank }
                }
                Text("A simulação não é salva. Registrar abre o formulário preenchido.")
                    .font(.note)
                    .foregroundStyle(.mutedInk)
            }
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 20)
    }

    @ViewBuilder private func result(_ draft: Binding<SimulationDraft>) -> some View {
        VStack(spacing: 16) {
            LoadProblemNotice()
            if draft.wrappedValue.amount.isEmpty {
                message("Digite o valor para ver como fica.")
            } else {
                switch Result(catching: { () throws(FormError) in
                    try Simulation(draft.wrappedValue, in: model.data ?? Finances(), current: model.current)
                }) {
                case .success(let simulation):
                    SimulationPanels(
                        simulation: simulation, installmentCount: draft.installmentCount, isWide: isWide)
                case .failure(let problem): message(problem.message)
                }
            }
        }
        .padding([.vertical, .trailing], 20)
        .frame(maxWidth: 1000)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: Bool.self) { $0.size.width > 780 } action: { isWide = $0 }
    }

    private func message(_ text: String) -> some View {
        ContentUnavailableView(text, systemImage: "plus.forwardslash.minus").padding(.top, 80)
    }

    private func register(_ draft: SimulationDraft) {
        model.sheet = draft.kind == .purchase ? .purchase(draft.purchase) : .monthlyExpense(draft.monthly)
    }
}
