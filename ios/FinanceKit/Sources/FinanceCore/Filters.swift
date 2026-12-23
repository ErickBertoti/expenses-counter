import Foundation

/// Os filtros de Cartões. Mesmas regras de `filterPurchases` e `filterMonthlyExpenses`.
public struct CardFilters: Hashable, Sendable {
    public var query = ""
    /// Vazio mostra as ativas e as concluídas.
    public var status: PurchaseStatus?
    public var cardID: String?
    /// Mostra as desativadas e soma os valores delas, sem reativar nada.
    public var includesDisabled = false
    /// Só o que tem parcela ou mensalidade no mês escolhido.
    public var onlyThisMonth = false

    public init() {}

    public var isActive: Bool { self != CardFilters() }

    /// Os totais acompanham os filtros, menos o de mês, que só vale para as listas.
    var countsDisabled: Bool { includesDisabled || status == .disabled }

    func matches(_ row: PurchaseProgress, in month: Month?) -> Bool {
        let purchase = row.purchase
        if let status, row.status != status { return false }
        if row.status == .disabled && !countsDisabled { return false }
        if let month, row.installment(in: month) == nil { return false }
        return matches(purchase.description, card: purchase.cardID)
    }

    func matches(_ expense: MonthlyExpense, in month: Month?) -> Bool {
        if status == .disabled ? !expense.isDisabled : expense.isDisabled && !includesDisabled {
            return false
        }
        if let month, !expense.applies(to: month) { return false }
        return matches(expense.description, card: expense.cardID)
    }

    private func matches(_ description: String, card: String) -> Bool {
        let query = query.trimmed.lowercased(with: brazil)
        return (cardID == nil || cardID == card)
            && (query.isEmpty || description.lowercased(with: brazil).contains(query))
    }
}

public enum PurchaseSort: String, CaseIterable, Identifiable, Sendable {
    case standard, installment, total, remaining, duration, completion, name
    /// Só na tabela do Mac.
    case card

    public static let allCases: [PurchaseSort] = [
        .standard, .installment, .total, .remaining, .duration, .completion, .name,
    ]

    public var id: Self { self }
    public var label: String {
        switch self {
        case .standard: "Ordem padrão"
        case .installment: "Maior parcela"
        case .total: "Maior total"
        case .remaining: "Maior saldo"
        case .duration: "Mais longa"
        case .completion: "Termina primeiro"
        case .name: "Nome A–Z"
        case .card: "Cartão A–Z"
        }
    }

    /// Do maior para o menor nos valores, de A a Z nos nomes.
    public var naturalOrder: SortOrder {
        switch self {
        case .installment, .total, .remaining, .duration: .reverse
        case .standard, .completion, .name, .card: .forward
        }
    }
}

/// Uma ordem com direção. Mesmas regras de `sortPurchases`.
public struct PurchaseOrder: SortComparator, Hashable, Sendable {
    public var sort: PurchaseSort
    public var month: Month
    public var order: SortOrder

    public init(_ sort: PurchaseSort, month: Month, order: SortOrder? = nil) {
        self.sort = sort
        self.month = month
        self.order = order ?? sort.naturalOrder
    }

    public func compare(_ left: PurchaseProgress, _ right: PurchaseProgress) -> ComparisonResult {
        let result: ComparisonResult
        switch sort {
        case .standard: return .orderedSame
        case .installment:
            switch (left.installment(in: month), right.installment(in: month)) {
            // Quem não tem parcela no mês fica por último nas duas direções.
            case (nil, .some): return .orderedDescending
            case (.some, nil): return .orderedAscending
            case (let left, let right): result = FinanceCore.order(left ?? 0, right ?? 0)
            }
        case .total: result = FinanceCore.order(left.purchase.totalCents, right.purchase.totalCents)
        case .remaining: result = FinanceCore.order(left.remainingCents, right.remainingCents)
        case .duration:
            result = FinanceCore.order(left.purchase.installmentCount, right.purchase.installmentCount)
        case .completion: result = FinanceCore.order(left.completionMonth, right.completionMonth)
        case .name: result = left.purchase.description.brazilianOrder(right.purchase.description)
        case .card: result = left.cardName.brazilianOrder(right.cardName)
        }
        // O desempate é sempre pelo nome, sem inverter.
        if result == .orderedSame { return nameOrder(left, right) }
        return order == .forward
            ? result : result == .orderedAscending ? .orderedDescending : .orderedAscending
    }
}

extension [PurchaseProgress] {
    public func sorted(by order: PurchaseOrder) -> [PurchaseProgress] {
        order.sort == .standard ? self : stableSorted(by: order.compare)
    }
}

func nameOrder(_ left: PurchaseProgress, _ right: PurchaseProgress) -> ComparisonResult {
    let byName = left.purchase.description.brazilianOrder(right.purchase.description)
    return byName == .orderedSame ? order(left.id, right.id) : byName
}

/// O que a aba Cartões mostra com os filtros escolhidos.
public struct FilteredCards: Sendable {
    public let purchases: [PurchaseProgress]
    public let monthlyExpenses: [MonthlyExpense]
    public let breakdown: MonthBreakdown
    public let analytics: CardAnalytics

    /// O que ainda falta pagar nas compras da lista.
    public var remainingCents: Int { purchases.reduce(0) { $0 + $1.remainingCents } }
    public var activePurchaseCount: Int { purchases.count { $0.status == .active } }
    public var activeMonthlyExpenseCount: Int { monthlyExpenses.count { !$0.isDisabled } }

    public init(_ report: MonthReport, filters: CardFilters, sort: PurchaseSort = .standard) {
        self.init(report, filters: filters, order: PurchaseOrder(sort, month: report.month))
    }

    public init(_ report: MonthReport, filters: CardFilters, order: PurchaseOrder) {
        let month = report.month
        let listMonth = filters.onlyThisMonth ? month : nil
        purchases = report.purchases.filter { filters.matches($0, in: listMonth) }
            .sorted(by: order)
        monthlyExpenses = report.monthlyExpenses.filter { filters.matches($0, in: listMonth) }

        let counted = report.purchases.filter { filters.matches($0, in: nil) }
        let breakdowns = MonthBreakdown.build(
            purchases: counted,
            monthlyExpenses: report.monthlyExpenses.filter { filters.matches($0, in: nil) },
            cardNames: report.cardNames, focus: month, current: report.current,
            includesDisabled: filters.countsDisabled)
        breakdown = breakdowns.first { $0.month == month } ?? MonthBreakdown(month: month)
        analytics = CardAnalytics(
            breakdowns: breakdowns, focus: breakdown, current: report.current, purchases: counted)
    }
}
