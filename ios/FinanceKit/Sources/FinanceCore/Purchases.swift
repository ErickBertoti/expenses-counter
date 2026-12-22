import Foundation

public enum PurchaseStatus: String, Sendable { case active, completed, disabled }

/// Uma compra com o andamento das parcelas no mês de referência.
public struct PurchaseProgress: Hashable, Identifiable, Sendable {
    public let purchase: Purchase
    public let cardName: String
    public let installments: [Int]
    public let paidInstallments: Int
    public let remainingCents: Int
    public let completionMonth: Month
    public let status: PurchaseStatus

    public var id: String { purchase.id }

    public init(_ purchase: Purchase, cardName: String, current: Month) {
        self.purchase = purchase
        self.cardName = cardName
        installments = Installments.split(purchase.totalCents, into: purchase.installmentCount)
        paidInstallments = min(max(current - purchase.firstMonth, 0), purchase.installmentCount)
        remainingCents = purchase.totalCents - installments.prefix(paidInstallments).reduce(0, +)
        completionMonth = purchase.firstMonth + (purchase.installmentCount - 1)
        status =
            purchase.isDisabled
            ? .disabled : paidInstallments == purchase.installmentCount ? .completed : .active
    }

    public func installment(in month: Month) -> Int? {
        let offset = month - purchase.firstMonth
        return installments.indices.contains(offset) ? installments[offset] : nil
    }
}

public enum Installments {
    public static let maxCount = 120

    /// Partes iguais arredondadas para baixo. A última fica com a sobra.
    public static func split(_ total: Int, into count: Int) -> [Int] {
        guard count > 0 else { return [] }
        let base = total / count
        return Array(repeating: base, count: count - 1) + [total - base * (count - 1)]
    }

    public static func isValid(firstMonth: Month, count: Int) -> Bool {
        (1...maxCount).contains(count) && (firstMonth + (count - 1)).year <= 9999
    }
}

extension MonthlyExpense {
    public func applies(to month: Month) -> Bool {
        month >= startMonth && (endMonth.map { month <= $0 } ?? true)
    }

    public var periodLabel: String {
        endMonth.map { "\(startMonth.label) até \($0.label)" } ?? "Desde \(startMonth.label)"
    }
}

public struct LineItem: Hashable, Identifiable, Sendable {
    public let id: String
    public let sourceID: String
    public let description: String
    public let cardID: String
    public let cardName: String
    public let cents: Int
    /// Vazio nas mensalidades.
    public let installment: Int?
    public let installmentCount: Int?

    public var isMonthly: Bool { installment == nil }
    /// "Parcela 2/6" ou "Mensalidade".
    public var detail: String {
        if let installment, let installmentCount { "Parcela \(installment)/\(installmentCount)" } else { "Mensalidade" }
    }
}

public struct CardTotal: Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public internal(set) var cents: Int
    public internal(set) var itemCount: Int
}

extension CardTotal {
    fileprivate static func sum(_ items: [LineItem]) -> [CardTotal] {
        var totals: [CardTotal] = []
        for item in items {
            if let index = totals.firstIndex(where: { $0.id == item.cardID }) {
                totals[index].cents += item.cents
                totals[index].itemCount += 1
            } else {
                totals.append(
                    CardTotal(id: item.cardID, name: item.cardName, cents: item.cents, itemCount: 1))
            }
        }
        return totals.stableSorted { order($1.cents, $0.cents) }
    }
}

/// Tudo o que cai em um mês: parcelas e mensalidades.
public struct MonthBreakdown: Sendable {
    public let month: Month
    /// Do maior valor para o menor.
    public internal(set) var lineItems: [LineItem] = []
    /// Do cartão com o maior total para o menor.
    public internal(set) var byCard: [CardTotal] = []

    public var totalCents: Int { lineItems.reduce(0) { $0 + $1.cents } }
    public var installmentCents: Int {
        lineItems.reduce(0) { $1.installment == nil ? $0 : $0 + $1.cents }
    }
    public var monthlyCents: Int { totalCents - installmentCents }

    /// Do mês mais recente para o mais antigo. Desativados ficam de fora, a menos que peçam.
    public static func build(
        purchases: [PurchaseProgress], monthlyExpenses: [MonthlyExpense], cardNames: [String: String],
        focus: Month, current: Month, includesDisabled: Bool = false
    ) -> [MonthBreakdown] {
        let purchases = purchases.filter { includesDisabled || $0.status != .disabled }
        let monthlyExpenses = monthlyExpenses.filter { includesDisabled || !$0.isDisabled }
        var months: [Month: MonthBreakdown] = [:]
        func add(_ item: LineItem, to month: Month) {
            months[month, default: MonthBreakdown(month: month)].lineItems.append(item)
        }

        for progress in purchases {
            let purchase = progress.purchase
            for (index, cents) in progress.installments.enumerated() {
                let month = purchase.firstMonth + index
                add(
                    LineItem(
                        id: "\(purchase.id):\(month)", sourceID: purchase.id,
                        description: purchase.description, cardID: purchase.cardID,
                        cardName: progress.cardName, cents: cents, installment: index + 1,
                        installmentCount: purchase.installmentCount),
                    to: month)
            }
        }

        // Mensalidades sem fim aparecem por mais um ano, ou até a última parcela.
        let horizon = purchases.map(\.completionMonth).reduce(max(current + 12, focus), max)
        for expense in monthlyExpenses {
            var month = expense.startMonth
            while month <= expense.endMonth ?? horizon {
                add(
                    LineItem(
                        id: "\(expense.id):\(month)", sourceID: expense.id,
                        description: expense.description, cardID: expense.cardID,
                        cardName: cardNames[expense.cardID] ?? "Cartão", cents: expense.amountCents,
                        installment: nil, installmentCount: nil),
                    to: month)
                month = month + 1
            }
        }

        return months.values
            .map { breakdown in
                var breakdown = breakdown
                breakdown.byCard = CardTotal.sum(breakdown.lineItems)
                breakdown.lineItems = breakdown.lineItems.stableSorted { left, right in
                    if left.cents != right.cents { return order(right.cents, left.cents) }
                    let byName = left.description.brazilianOrder(right.description)
                    return byName == .orderedSame ? order(left.id, right.id) : byName
                }
                return breakdown
            }
            .sorted { $0.month > $1.month }
    }
}

extension [PurchaseProgress] {
    /// Em andamento, concluídas e desativadas; dentro de cada grupo, a que termina antes.
    public func sortedForList() -> [PurchaseProgress] {
        let rank: [PurchaseStatus: Int] = [.active: 0, .completed: 1, .disabled: 2]
        return stableSorted { left, right in
            if left.status != right.status { return order(rank[left.status]!, rank[right.status]!) }
            if left.completionMonth != right.completionMonth {
                return order(left.completionMonth, right.completionMonth)
            }
            return order(right.purchase.purchaseDate, left.purchase.purchaseDate)
        }
    }
}

extension [MonthlyExpense] {
    public func sortedForList() -> [MonthlyExpense] {
        stableSorted { left, right in
            if left.isDisabled != right.isDisabled {
                return left.isDisabled ? .orderedDescending : .orderedAscending
            }
            if left.startMonth != right.startMonth { return order(left.startMonth, right.startMonth) }
            return order(right.amountCents, left.amountCents)
        }
    }
}
