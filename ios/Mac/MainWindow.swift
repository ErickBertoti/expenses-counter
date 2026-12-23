import FinanceCore
import SwiftUI

struct MainWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(Browser.self) private var browser
    @FocusState private var isSearching: Bool

    var body: some View {
        @Bindable var model = model
        @Bindable var browser = browser
        NavigationSplitView {
            Sidebar().navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 300)
        } detail: {
            NavigationStack(path: $browser.path) {
                page
                    .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                    .background(.page)
                    // Só na página: a barra lateral usa as cores do sistema, que mudam na seleção.
                    .foregroundStyle(.ink)
                    .navigationTitle(title)
                    .toolbar { tools }
                    .searchable(text: $browser.search, placement: .toolbar, prompt: prompt)
                    .searchFocused($isSearching)
                    .onChange(of: browser.searchRequests) { isSearching = true }
                    .navigationDestination(for: Browser.Subpage.self) { _ in
                        CardsManager()
                            .frame(maxWidth: 680)
                            .frame(maxWidth: .infinity)
                            .background(.page)
                            .foregroundStyle(.ink)
                    }
            }
        }
        // Cabem a barra lateral, a página e os detalhes de uma compra.
        .frame(minWidth: 960, minHeight: 560)
        .sheet(item: $model.sheet) { sheet in
            Group {
                switch sheet {
                case .entry(let draft, _): EntryEditor(draft: draft, fromShopping: false)
                case .purchase(let draft, _): PurchaseEditor(draft: draft, fromShopping: false)
                case .monthlyExpense(let draft): MonthlyExpenseEditor(draft: draft)
                case .debt(let draft): DebtEditor(draft: draft)
                case .card(let draft): CardEditor(draft: draft)
                case .salary(let draft): SalaryEditor(draft: draft)
                }
            }
            .tint(.brand)
            .foregroundStyle(.ink)
        }
    }

    @ViewBuilder private var page: some View {
        if let report = model.report {
            switch browser.area {
            case .expenses: ExpensesPage(report: report)
            case .cards: CardsPage(report: report)
            case .receivables:
                if let summary = model.receivables { ReceivablesPage(summary: summary) }
            }
        } else if let problem = model.loadProblem {
            ContentUnavailableView {
                Label("Não deu para carregar", systemImage: "wifi.slash")
            } description: {
                Text(problem)
            } actions: {
                Button("Tentar de novo") { Task { await model.refresh() } }
            }
        } else {
            ProgressView()
        }
    }

    private var title: String {
        switch browser.area {
        case .expenses: "Meus gastos"
        case .cards: "Cartões"
        case .receivables: "A receber"
        }
    }

    private var prompt: String {
        switch browser.area {
        case .expenses: "Buscar lançamento"
        case .cards: "Buscar por descrição"
        case .receivables: "Buscar pessoa ou motivo"
        }
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        // A receber não depende do mês.
        if browser.area != .receivables {
            ToolbarItem(placement: .principal) { MonthControl() }
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button("Novo lançamento", systemImage: "arrow.up.arrow.down", action: model.newEntry)
                Button("Compra no cartão", systemImage: "creditcard", action: model.newPurchase)
                Button("Mensalidade", systemImage: "calendar", action: model.newMonthlyExpense)
                Button("Nova cobrança", systemImage: "person.badge.plus") {
                    model.sheet = .debt(DebtDraft())
                }
            } label: {
                Label("Adicionar", systemImage: "plus")
            } primaryAction: {
                switch browser.area {
                case .expenses: model.newEntry()
                case .cards: model.newPurchase()
                case .receivables: model.sheet = .debt(DebtDraft())
                }
            }
            .help("Adicionar. Segure para escolher o tipo.")
            .disabled(model.data == nil)
        }
    }
}

/// As setas e o nome do mês, que abre o quadro com o ano.
private struct MonthControl: View {
    @Environment(AppModel.self) private var model
    @State private var choosesMonth = false

    var body: some View {
        HStack(spacing: 2) {
            Button("Mês anterior", systemImage: "chevron.left") { model.month = model.month + -1 }
                .help("Mês anterior (⌘[)")
            Button {
                choosesMonth = true
            } label: {
                Text(model.month.label)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .frame(minWidth: 140)
            }
            .help("Escolher outro mês")
            .popover(isPresented: $choosesMonth, arrowEdge: .bottom) {
                MonthGrid(selection: model.month, current: model.current) {
                    model.month = $0
                    choosesMonth = false
                }
            }
            Button("Próximo mês", systemImage: "chevron.right") { model.month = model.month + 1 }
                .help("Próximo mês (⌘])")
        }
        .labelStyle(.iconOnly)
        .disabled(model.report == nil)
    }
}

private struct Sidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(Browser.self) private var browser

    var body: some View {
        @Bindable var browser = browser
        List(selection: $browser.place) {
            Section {
                Label("Meus gastos", systemImage: "wallet.bifold").tag(Browser.Place.expenses)
                Label("Cartões", systemImage: "creditcard").tag(Browser.Place.cards)
                Label("A receber", systemImage: "person.2").tag(Browser.Place.receivables)
            }
            if let report = model.report, !report.summary.bills.isEmpty {
                Section("Faturas de \(report.month.name.lowercased())") {
                    ForEach(report.summary.bills) { bill in
                        Text(bill.invoice.card.name)
                            .badge(
                                bill.open > 0
                                    ? Text(Money.format(bill.open))
                                    : Text(bill.paid > 0 ? "Paga" : "—"))
                            .tag(Browser.Place.card(bill.id))
                    }
                }
            }
            if let people = model.receivables?.people, !people.isEmpty {
                Section("Te devem") {
                    ForEach(people, id: \.person) { group in
                        Text(group.person)
                            .badge(Text(Money.format(group.open)))
                            .tag(Browser.Place.person(group.person))
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) { AccountFooter() }
    }
}

private struct AccountFooter: View {
    @Environment(AppModel.self) private var model
    @State private var confirmsSignOut = false

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                SettingsLink { Text("Ajustes…") }
                Divider()
                Button("Sair da conta…") { confirmsSignOut = true }
            } label: {
                Image(systemName: "person.crop.circle").font(.title2)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Conta")
            VStack(alignment: .leading, spacing: 0) {
                Text(model.email).lineLimit(1).truncationMode(.middle)
                if let date = model.updatedAt {
                    Text("Atualizado às \(Clock.time(date).dropFirst(11).prefix(5))")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .confirmationDialog("Sair da conta neste Mac?", isPresented: $confirmsSignOut) {
            Button("Sair", role: .destructive) { Task { await model.signOut() } }
        } message: {
            Text("Seus dados continuam salvos na conta.")
        }
    }
}
