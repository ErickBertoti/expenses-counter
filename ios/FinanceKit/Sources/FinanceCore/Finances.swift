import Foundation

/// Tudo o que o app baixa. Os totais das telas e dos widgets saem daqui.
public struct Finances: Codable, Sendable, Equatable {
    public var cards: [Card]
    public var purchases: [Purchase]
    public var monthlyExpenses: [MonthlyExpense]
    public var entries: [Entry]
    public var receivables: [Receivable]
    public var limits: [SpendingLimit]
    public var salary: Salary?
    public var photos: [Photo]

    public init(
        cards: [Card] = [], purchases: [Purchase] = [], monthlyExpenses: [MonthlyExpense] = [],
        entries: [Entry] = [], receivables: [Receivable] = [], limits: [SpendingLimit] = [],
        salary: Salary? = nil, photos: [Photo] = []
    ) {
        self.cards = cards
        self.purchases = purchases
        self.monthlyExpenses = monthlyExpenses
        self.entries = entries
        self.receivables = receivables
        self.limits = limits
        self.salary = salary
        self.photos = photos
    }

    /// Os dados guardados por uma versão anterior do app ainda não têm fotos.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        cards = try values.decode([Card].self, forKey: .cards)
        purchases = try values.decode([Purchase].self, forKey: .purchases)
        monthlyExpenses = try values.decode([MonthlyExpense].self, forKey: .monthlyExpenses)
        entries = try values.decode([Entry].self, forKey: .entries)
        receivables = try values.decode([Receivable].self, forKey: .receivables)
        limits = try values.decode([SpendingLimit].self, forKey: .limits)
        salary = try values.decodeIfPresent(Salary.self, forKey: .salary)
        photos = try values.decodeIfPresent([Photo].self, forKey: .photos) ?? []
    }

    public func month(_ month: Month, current: Month) -> MonthReport {
        MonthReport(self, month: month, current: current)
    }

    /// Quantos lançamentos usam cada cartão. Um cartão em uso não pode ser excluído.
    public var cardUsage: [String: Int] {
        (purchases.map(\.cardID) + monthlyExpenses.map(\.cardID) + entries.compactMap(\.cardID))
            .reduce(into: [:]) { $0[$1, default: 0] += 1 }
    }

    public var receivablesSummary: ReceivablesSummary {
        ReceivablesSummary(receivables: receivables, entries: entries, purchases: purchases)
    }

    /// Um limite vale do mês em que foi definido até outro mês definir o seu.
    public func limit(for month: Month) -> SpendingLimit? {
        limits.filter { $0.month <= month }.max { $0.month < $1.month }
    }
}

public struct MonthReport: Sendable {
    public let month: Month
    public let current: Month
    public let purchases: [PurchaseProgress]
    public let monthlyExpenses: [MonthlyExpense]
    public let breakdowns: [MonthBreakdown]
    public let breakdown: MonthBreakdown
    public let invoices: [Invoice]
    public let summary: MonthSummary
    /// O mês em que o limite em vigor foi definido.
    public let limitMonth: Month?
    let cardNames: [String: String]

    init(_ data: Finances, month: Month, current: Month) {
        let names = Dictionary(data.cards.map { ($0.id, $0.name) }, uniquingKeysWith: { $1 })
        let purchases = data.purchases.map {
            PurchaseProgress($0, cardName: names[$0.cardID] ?? "Cartão", current: current)
        }
        breakdowns = MonthBreakdown.build(
            purchases: purchases, monthlyExpenses: data.monthlyExpenses, cardNames: names, focus: month,
            current: current)
        breakdown = breakdowns.first { $0.month == month } ?? MonthBreakdown(month: month)
        invoices = Invoice.build(breakdown: breakdown, cards: data.cards, purchases: purchases)
        let limit = data.limit(for: month)
        limitMonth = limit?.month
        summary = MonthSummary(
            entries: data.entries, month: month, limit: limit?.amountCents, invoices: invoices,
            earlier: breakdowns.filter { $0.month < month }.map {
                ($0.month, Invoice.build(breakdown: $0, cards: data.cards, purchases: purchases))
            },
            shared: data.receivables.sharedByEntry, salary: data.salary)
        self.month = month
        self.current = current
        cardNames = names
        self.purchases = purchases.sortedForList()
        self.monthlyExpenses = data.monthlyExpenses.sortedForList()
    }
}
