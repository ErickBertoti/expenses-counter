import FinanceCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            Tab("Meus gastos", systemImage: "wallet.bifold", value: .expenses) {
                Screen(title: "Meus gastos") { ExpensesView(report: $0) }
            }
            Tab("Cartões", systemImage: "creditcard", value: .cards) {
                Screen(title: "Cartões") { CardsView(report: $0) }
            }
            Tab("A receber", systemImage: "person.2", value: .receivables) {
                Screen(title: "A receber") { _ in ReceivablesView() }
            }
        }
        .tabViewBottomAccessory { MainAction() }
        .sheet(item: $model.sheet) { sheet in
            Group {
                switch sheet {
                case .entry(let draft, let fromShopping):
                    EntryEditor(draft: draft, fromShopping: fromShopping)
                case .purchase(let draft, let fromShopping):
                    PurchaseEditor(draft: draft, fromShopping: fromShopping)
                case .monthlyExpense(let draft): MonthlyExpenseEditor(draft: draft)
                case .debt(let draft): DebtEditor(draft: draft)
                case .card(let draft): CardEditor(draft: draft)
                case .salary(let draft): SalaryEditor(draft: draft)
                case .shopping: ShoppingView()
                case .simulation: SimulationView(cards: model.data?.cards ?? [], current: model.current)
                }
            }
            .tint(.brand)
            .foregroundStyle(.ink)
        }
        .sensoryFeedback(.success, trigger: model.savedCount)
    }
}

/// O botão acima das abas: as compras em andamento ou o registro mais comum da aba.
private struct MainAction: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let session = model.shopping?.session {
            Button {
                model.sheet = .shopping
            } label: {
                HStack {
                    Label("Modo compras", systemImage: "cart.fill")
                    Spacer()
                    Text(Money.format(session.total)).monospacedDigit()
                    Image(systemName: "chevron.up").foregroundStyle(.mutedInk)
                }
                .padding(.horizontal)
            }
            .font(.subheadline.weight(.semibold))
        } else {
            Button(action: action) {
                Label(title, systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect)
            }
            .disabled(model.data == nil)
        }
    }

    private var title: String {
        switch model.tab {
        case .expenses: "Novo lançamento"
        case .cards: "Nova compra"
        case .receivables: "Nova cobrança"
        }
    }

    private func action() {
        switch model.tab {
        case .expenses: model.newEntry()
        case .cards: model.newPurchase()
        case .receivables: model.sheet = .debt(DebtDraft())
        }
    }
}

/// O que as três abas têm em comum: título, menus, aviso de conexão e puxar para atualizar.
private struct Screen<Content: View>: View {
    let title: String
    @ViewBuilder let content: (MonthReport) -> Content

    @Environment(AppModel.self) private var model
    @State private var confirmsSignOut = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let problem = model.loadProblem { LoadProblem(message: problem) }
                    if let report = model.report {
                        content(report)
                    } else if model.loadProblem == nil {
                        ProgressView().padding(.top, 120)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .refreshable { await model.refresh() }
            .background(.page)
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { accountMenu }
                ToolbarItem(placement: .topBarTrailing) { addMenu }
            }
            .confirmationDialog(
                "Sair da conta neste iPhone?", isPresented: $confirmsSignOut, titleVisibility: .visible
            ) {
                Button("Sair", role: .destructive) { Task { await model.signOut() } }
            } message: {
                Text(
                    model.shopping == nil
                        ? "Seus dados continuam salvos na conta."
                        : "As compras em andamento serão descartadas. O resto continua salvo na conta.")
            }
        }
    }

    private var accountMenu: some View {
        Menu("Conta", systemImage: "person.crop.circle") {
            Section(model.email) {
                Button("Sair", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                    confirmsSignOut = true
                }
            }
        }
    }

    private var addMenu: some View {
        Menu("Adicionar", systemImage: "plus") {
            Group {
                Button("Novo lançamento", systemImage: "arrow.up.arrow.down", action: model.newEntry)
                Button("Compra no cartão", systemImage: "creditcard", action: model.newPurchase)
                Button("Mensalidade", systemImage: "calendar", action: model.newMonthlyExpense)
                Button("Nova cobrança", systemImage: "person.badge.plus") {
                    model.sheet = .debt(DebtDraft())
                }
                Divider()
                Button("Modo compras", systemImage: "cart", action: model.startShopping)
                Button("Simular compra", systemImage: "plus.forwardslash.minus") { model.sheet = .simulation }
            }
            // O coral sumiria quando o menu cobre o cartão do saldo.
            .tint(.primary)
        }
        .disabled(model.data == nil)
    }
}

private struct LoadProblem: View {
    let message: String
    @Environment(AppModel.self) private var model

    var body: some View {
        Panel(style: .notice) {
            AdaptiveRow(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(message)
                    if let date = model.updatedAt {
                        Text("Atualizado em \(Clock.label(Clock.time(date))).").foregroundStyle(.mutedInk)
                    }
                }
                Spacer()
                Button("Tentar de novo") { Task { await model.refresh() } }
                    .fontWeight(.semibold)
            }
            .font(.footnote)
        }
    }
}
