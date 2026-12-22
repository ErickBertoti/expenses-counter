import FinanceCore
import FinanceData
import Foundation
import Observation
import WidgetKit

/// O estado do app: a sessão, os dados baixados e o que está aberto.
@Observable
final class AppModel {
    enum Tab: Hashable { case expenses, cards, receivables }

    enum Sheet: Identifiable {
        case entry(EntryDraft, fromShopping: Bool = false)
        case purchase(PurchaseDraft, fromShopping: Bool = false)
        case monthlyExpense(MonthlyExpenseDraft)
        case debt(DebtDraft)
        case card(CardDraft)
        case salary(SalaryDraft)
        case shopping

        var id: AnyHashable {
            switch self {
            case .entry(let draft, _): draft.id
            case .purchase(let draft, _): draft.id
            case .monthlyExpense(let draft): draft.id
            case .debt(let draft): draft.id
            case .card(let draft): draft.id
            case .salary(let draft): draft.id
            case .shopping: "compras"
            }
        }
    }

    private(set) var isSignedIn: Bool
    private(set) var data: Finances?
    private(set) var report: MonthReport?
    private(set) var receivables: ReceivablesSummary?
    private(set) var updatedAt: Date?
    /// Por que os dados na tela podem estar desatualizados.
    private(set) var loadProblem: String?
    private(set) var shopping: ShoppingRecord?
    private(set) var savedCount = 0

    var tab = Tab.expenses
    var sheet: Sheet?
    var month: Month {
        didSet { if month != oldValue { rebuild() } }
    }
    private(set) var current: Month
    private var latestLoad = 0
    private var pendingLink: AppLink?

    let service: FinanceService
    let site: URL?

    init() {
        func setting(_ key: String) -> String {
            Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
        }
        guard let url = URL(string: setting("SupabaseURL")), !setting("SupabaseKey").isEmpty else {
            fatalError("Preencha ios/Config/Local.xcconfig")
        }
        service = FinanceService(url: url, key: setting("SupabaseKey"))
        site = URL(string: "https://" + setting("SiteHost"))
        current = Clock.month()
        month = Clock.month()
        isSignedIn = service.isSignedIn
        shopping = AppGroup.shopping
        if isSignedIn, let saved = LocalCopy.read() {
            data = saved.data
            updatedAt = saved.date
            rebuild()
        }
    }

    var email: String { service.email ?? "" }
    var balances: [Entry] { report?.summary.balances ?? [] }

    // MARK: Sessão

    func signIn(email: String, password: String) async throws {
        try await service.signIn(email: email, password: password)
        isSignedIn = true
        await refresh()
    }

    func signOut() async {
        await service.signOut()
        await forget()
    }

    /// Apaga deste iPhone tudo o que veio da conta.
    private func forget() async {
        latestLoad += 1
        LocalCopy.delete()
        AppGroup.glance = nil
        AppGroup.shopping = nil
        shopping = nil
        sheet = nil
        data = nil
        report = nil
        receivables = nil
        updatedAt = nil
        loadProblem = nil
        isSignedIn = false
        WidgetCenter.shared.reloadAllTimelines()
        await ShoppingActivity.sync()
        await DueBills.endAll()
    }

    // MARK: Dados

    func refresh(inBackground: Bool = false) async {
        guard isSignedIn else { return }
        latestLoad += 1
        let load = latestLoad
        do {
            let fresh = try await service.load()
            // Uma leitura mais nova já começou; esta pode ter dados antigos.
            guard load == latestLoad else { return }
            data = fresh
            updatedAt = .now
            loadProblem = nil
            rebuild()
            LocalCopy.write(fresh, at: .now)
            AppGroup.glance = Glance(fresh)
            WidgetCenter.shared.reloadAllTimelines()
            await DueBills.sync(fresh, canStart: !inBackground)
        } catch {
            guard load == latestLoad, !(error is CancellationError) else { return }
            if !service.isSignedIn {
                await forget()
            } else {
                loadProblem =
                    (error is URLError ? "Sem conexão." : "Não foi possível buscar seus dados.")
                    + (data == nil ? "" : " Estes são os últimos dados baixados.")
            }
        }
    }

    /// Ao voltar para o app: troca o mês se ele virou e busca o que mudou no site.
    func becomeActive() async {
        // Sem conta, nada de valores na Dynamic Island.
        guard isSignedIn else { return await DueBills.endAll() }
        let now = Clock.month()
        if now != current {
            let wasOnCurrent = month == current
            current = now
            if wasOnCurrent { month = now }
            rebuild()
        }
        reloadShopping()
        await ShoppingActivity.startIfNeeded()
        await refresh()
    }

    private func rebuild() {
        guard let data else { return }
        report = data.month(month, current: current)
        receivables = data.receivablesSummary
        openPendingLink()
    }

    /// Salva e busca os totais de novo. Devolve a mensagem de erro, ou nada se deu certo.
    func save(_ write: () async throws -> Void) async -> String? {
        do {
            try await write()
        } catch let error as FormError {
            return error.message
        } catch let error as ServiceError {
            if !service.isSignedIn { await forget() }
            return error.message
        } catch {
            return "Falha de conexão. Confira os registros antes de tentar novamente."
        }
        savedCount += 1
        await refresh()
        return nil
    }

    // MARK: Formulários

    func newEntry() {
        sheet = .entry(EntryDraft(kind: .expense, month: month, balances: balances))
    }
    func reportBalance() {
        sheet = .entry(EntryDraft(kind: .balance, month: month, balances: balances))
    }
    func editLimit() {
        guard let report else { return }
        sheet = .entry(
            EntryDraft(
                kind: .limit, month: month, amount: report.summary.limit,
                inheritsLimit: report.limitMonth != month, balances: []))
    }
    func pay(_ bill: Bill, month: Month) {
        sheet = .entry(
            EntryDraft(
                kind: .payment, month: month, amount: bill.open, cardID: bill.id, balances: balances))
    }
    func receive(_ item: ReceivablesSummary.Item) {
        sheet = .entry(
            EntryDraft(
                kind: .income, month: current, amount: item.open,
                receipt: .init(
                    receivableID: item.id, label: "\(item.receivable.person) · \(item.label)"),
                balances: balances))
    }
    func edit(_ entry: Entry) {
        guard let data else { return }
        sheet = .entry(.edit(entry, in: data, month: month))
    }
    func edit(_ purchase: Purchase) {
        guard let data else { return }
        sheet = .purchase(
            PurchaseDraft(editing: purchase, cards: data.cards, receivables: data.receivables))
    }
    /// Uma divisão é editada onde nasceu; uma cobrança avulsa, nela mesma.
    func edit(_ item: ReceivablesSummary.Item) {
        if let id = item.receivable.purchaseID {
            if let purchase = data?.purchases.first(where: { $0.id == id }) { edit(purchase) }
        } else if let entry = item.entry {
            edit(entry)
        } else {
            sheet = .debt(DebtDraft(item.receivable))
        }
    }
    func newPurchase() {
        guard let data else { return }
        sheet = .purchase(PurchaseDraft(cards: data.cards, month: month))
    }
    func newMonthlyExpense() {
        guard let data else { return }
        sheet = .monthlyExpense(MonthlyExpenseDraft(cards: data.cards, month: month))
    }

    // MARK: Links dos widgets

    func open(_ link: AppLink) {
        pendingLink = link
        openPendingLink()
    }

    /// Espera os dados, porque o app pode estar abrindo agora.
    private func openPendingLink() {
        guard isSignedIn, let data, let link = pendingLink else { return }
        pendingLink = nil
        switch link {
        case .expenses:
            tab = .expenses
        case .receivables:
            tab = .receivables
        case .shopping:
            startShopping()
        case .pay(let cardID, let month):
            tab = .expenses
            let summary = data.month(month, current: current).summary
            if let bill = summary.bills.first(where: { $0.id == cardID }), bill.open > 0 {
                pay(bill, month: month)
            }
        }
    }

    // MARK: Modo compras

    func startShopping() {
        if shopping == nil {
            let free = data?.month(current, current: current).summary.free
            shopping = ShoppingRecord(session: ShoppingSession(), free: free)
            AppGroup.shopping = shopping
            Task { await ShoppingActivity.startIfNeeded() }
        }
        sheet = .shopping
    }

    func changeShopping(_ change: (inout ShoppingSession) -> Void) {
        guard var record = shopping else { return }
        change(&record.session)
        shopping = record
        AppGroup.shopping = record
        Task { await ShoppingActivity.sync() }
    }

    /// A Dynamic Island também muda as compras.
    func reloadShopping() { shopping = AppGroup.shopping }

    func finishShopping() async {
        AppGroup.shopping = nil
        shopping = nil
        await ShoppingActivity.sync()
    }

    /// Abre o formulário preenchido. As compras só terminam quando ele é salvo.
    func registerShopping(onCard: Bool) {
        guard let session = shopping?.session, let data else { return }
        if onCard {
            sheet = .purchase(
                PurchaseDraft(
                    cards: data.cards, month: current, amount: session.total,
                    description: session.summary),
                fromShopping: true)
        } else {
            sheet = .entry(
                EntryDraft(
                    kind: .expense, month: current, amount: session.total,
                    description: session.summary, category: .groceries, balances: balances),
                fromShopping: true)
        }
    }
}

/// Os últimos dados baixados, para abrir rápido e consultar sem internet.
private struct LocalCopy: Codable {
    var data: Finances
    var date: Date

    private static let url = URL.applicationSupportDirectory.appending(path: "dados.json")

    static func read() -> LocalCopy? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(LocalCopy.self, from: $0) }
    }
    static func write(_ data: Finances, at date: Date) {
        guard let file = try? JSONEncoder().encode(LocalCopy(data: data, date: date)) else { return }
        try? FileManager.default.createDirectory(
            at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? file.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func delete() { try? FileManager.default.removeItem(at: url) }
}
