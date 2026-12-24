import Foundation

/// O formulário da simulação. São os mesmos de uma compra e de uma mensalidade, sem salvar nada.
public struct SimulationDraft: Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case purchase, monthly }

    public var kind = Kind.purchase
    public private(set) var purchase: PurchaseDraft
    public private(set) var monthly: MonthlyExpenseDraft
    /// Depois que o mês inicial é escolhido à mão, o cartão deixa de mudá-lo.
    private var startWasEdited = false

    /// Só os cartões ativos podem receber uma compra nova.
    public init(cards: [Card], current: Month, today: String = Clock.today()) {
        let cards = cards.selectable(including: nil)
        purchase = PurchaseDraft(cards: cards, month: current, today: today)
        monthly = MonthlyExpenseDraft(cards: cards, month: purchase.firstMonth)
    }

    // O que vale para os dois tipos não se perde ao trocar de um para o outro.
    public var amount: String {
        get { purchase.amount }
        set {
            purchase.amount = newValue
            monthly.amount = newValue
        }
    }
    public var description: String {
        get { purchase.description }
        set {
            purchase.description = newValue
            monthly.description = newValue
        }
    }
    public var cardID: String {
        get { purchase.cardID }
        set {
            purchase.setCard(newValue)
            monthly.cardID = newValue
            if !startWasEdited, let month = purchase.suggestedMonth { monthly.startMonth = month }
        }
    }

    public var purchaseDate: String {
        get { purchase.purchaseDate }
        set { purchase.setPurchaseDate(newValue) }
    }
    public var firstMonth: Month {
        get { purchase.firstMonth }
        set { purchase.setFirstMonth(newValue) }
    }
    public var installmentCount: Int {
        get { purchase.installmentCount }
        set { purchase.installmentCount = newValue }
    }
    public var startMonth: Month {
        get { monthly.startMonth }
        set {
            monthly.startMonth = newValue
            startWasEdited = true
        }
    }
    public var endMonth: Month? {
        get { monthly.endMonth }
        set { monthly.endMonth = newValue }
    }
    public mutating func useSuggestion() { purchase.useSuggestion() }

    /// Uma simulação que fica aberta acompanha os cartões criados, mudados ou arquivados.
    public mutating func update(_ cards: [Card]) {
        purchase.update(cards.selectable(including: nil))
        cardID = purchase.cardID
    }
}

/// Como os totais ficam com uma compra ou mensalidade que ainda não existe.
///
/// Ela entra em uma cópia dos dados, e as contas são as mesmas do resto do app. Por isso o
/// resultado é igual ao que apareceria se ela fosse criada.
public struct Simulation: Sendable {
    public struct MonthTotal: Hashable, Identifiable, Sendable {
        public let month: Month
        public let before: Int
        public let after: Int
        public var added: Int { after - before }
        public var id: Month { month }
    }
    public struct Change: Hashable, Sendable {
        public let before: Int
        public let after: Int
    }
    /// Um mês visto de perto.
    public struct Effect: Hashable, Sendable {
        public let month: Month
        public let invoice: Change
        public let total: Change
        /// Vazio enquanto não há saldo informado.
        public let afterBills: Change?
        /// A fatura já foi dada como quitada, então a compra não muda o que sobra.
        public let isSettled: Bool
    }
    /// O primeiro mês em que o dinheiro não cobre as contas.
    public struct Shortfall: Hashable, Sendable {
        public let month: Month
        public let cents: Int
        /// Já faltaria neste mês sem a compra.
        public let isOld: Bool
    }
    /// A mesma compra em outro número de parcelas.
    public struct Option: Hashable, Identifiable, Sendable {
        public let count: Int
        public let installmentCents: Int
        public let last: Month
        /// O maior total entre os meses com parcela.
        public let peakCents: Int
        public var id: Int { count }
    }

    public static let itemID = "simulacao"
    public static let usualCounts = [1, 3, 6, 10, 12]

    public let kind: SimulationDraft.Kind
    public let card: Card
    /// O valor de uma parcela ou de um mês. A última parcela pode ter centavos a mais.
    public let monthCents: Int
    /// Vazio nas mensalidades.
    public let installmentCount: Int?
    public let first: Month
    /// Vazio em uma mensalidade sem fim.
    public let last: Month?
    /// O que será pago ao todo, ou em um ano quando não há fim.
    public let totalCents: Int
    /// Do mês atual até a última parcela, e pelo menos um ano.
    public let months: [MonthTotal]
    /// Vazio nas mensalidades.
    public let options: [Option]
    public let shortfall: Shortfall?

    private let before: Finances
    private let after: Finances
    private let current: Month

    public init(_ draft: SimulationDraft, in data: Finances, current: Month) throws(FormError) {
        var after = data
        let cardID: String
        switch draft.kind {
        case .purchase:
            var form = draft.purchase
            if form.description.trimmed.isEmpty { form.description = "Simulação" }
            let change = try form.change()
            cardID = change.cardID
            after.purchases.append(
                Purchase(
                    id: Self.itemID, cardID: cardID, description: change.description,
                    purchaseDate: change.purchaseDate, firstMonth: change.firstMonth,
                    installmentCount: change.installmentCount, totalCents: change.totalCents,
                    notes: nil, isDisabled: false))
            monthCents = Installments.split(change.totalCents, into: change.installmentCount)[0]
            installmentCount = change.installmentCount
            first = change.firstMonth
            last = change.firstMonth + (change.installmentCount - 1)
            totalCents = change.totalCents
        case .monthly:
            var form = draft.monthly
            if form.description.trimmed.isEmpty { form.description = "Simulação" }
            let change = try form.change()
            cardID = change.cardID
            after.monthlyExpenses.append(
                MonthlyExpense(
                    id: Self.itemID, cardID: cardID, description: change.description,
                    amountCents: change.amountCents, startMonth: change.startMonth,
                    endMonth: change.endMonth, notes: nil, isDisabled: false))
            monthCents = change.amountCents
            installmentCount = nil
            first = change.startMonth
            last = change.endMonth
            totalCents = change.amountCents * (change.endMonth.map { $0 - change.startMonth + 1 } ?? 12)
        }
        guard let card = data.cards.first(where: { $0.id == cardID }) else {
            throw FormError("Selecione um cartão válido.")
        }
        kind = draft.kind
        self.card = card
        self.current = current
        before = data
        self.after = after

        let counts = installmentCount.map { Set(Self.usualCounts + [$0]).sorted() } ?? []
        // As mensalidades sem fim param no horizonte, então ele é o mesmo antes e depois.
        let lastMonth = max(last ?? first, current + 12, first + 11)
        let horizon = max(lastMonth, first + ((counts.last ?? 1) - 1))
        func totals(_ data: Finances) -> [Month: Int] {
            Dictionary(
                data.month(horizon, current: current).breakdowns.map { ($0.month, $0.totalCents) },
                uniquingKeysWith: { $1 })
        }
        let (old, new) = (totals(data), totals(after))
        months = (0...max(0, lastMonth - current)).map {
            MonthTotal(month: current + $0, before: old[current + $0] ?? 0, after: new[current + $0] ?? 0)
        }
        options = counts.map { [first, totalCents] count in
            let parts = Installments.split(totalCents, into: count)
            return Option(
                count: count, installmentCents: parts[0], last: first + (count - 1),
                peakCents: parts.enumerated().map { (old[first + $0] ?? 0) + $1 }.max() ?? 0)
        }
        // O que se paga à vista faz falta nos meses seguintes também.
        shortfall = Self.shortfall(
            before: data, after: after, from: max(first, current), to: lastMonth, current: current)
    }

    public func effect(in month: Month) -> Effect {
        let (old, new) = (before.month(month, current: current), after.month(month, current: current))
        func bill(_ report: MonthReport) -> Bill? { report.summary.bills.first { $0.id == card.id } }
        let changed = bill(new)
        let invoice = Change(
            before: bill(old)?.invoice.monthCents ?? 0, after: changed?.invoice.monthCents ?? 0)
        return Effect(
            month: month, invoice: invoice,
            total: Change(before: old.breakdown.totalCents, after: new.breakdown.totalCents),
            afterBills: old.summary.afterBills.flatMap { before in
                new.summary.afterBills.map { Change(before: before, after: $0) }
            },
            isSettled: invoice.before != invoice.after && changed?.open == 0)
    }

    private static func shortfall(
        before: Finances, after: Finances, from first: Month, to last: Month, current: Month
    ) -> Shortfall? {
        // Sem saldo informado não há previsão. Depois de dois anos ela já não diz muito.
        guard after.entries.contains(where: { $0.kind == .balance }), first <= last else { return nil }
        for offset in 0...min(last - first, 23) {
            let month = first + offset
            guard let left = after.month(month, current: current).summary.afterBills, left < 0 else { continue }
            let old = before.month(month, current: current).summary.afterBills ?? 0
            return Shortfall(month: month, cents: -left, isOld: old < 0)
        }
        return nil
    }
}
