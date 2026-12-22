import Foundation

/// Os gráficos do resumo. Mesmas regras de `src/lib/analytics.ts`.
public struct CardAnalytics: Sendable {
    public struct Point: Hashable, Identifiable, Sendable {
        public let month: Month
        public let totalCents: Int
        public let installmentCents: Int
        public let monthlyCents: Int
        public let itemCount: Int
        public let top: LineItem?
        public var id: Month { month }
    }
    public struct Impact: Hashable, Identifiable, Sendable {
        public let id: String
        public let description: String
        public let detail: String
        public let cents: Int
        public let percentage: Int
        /// A soma dos itens que não couberam na lista.
        public let isOther: Bool
    }
    public struct Drop: Hashable, Sendable {
        public let from: Month
        public let to: Month
        public let cents: Int
        /// O que deixa de cair, até dois itens.
        public let leaving: [String]
    }
    public struct Row: Hashable, Identifiable, Sendable {
        public let point: Point
        public let change: Int
        /// Vazio quando não há mês anterior para comparar.
        public let changePercentage: Int?
        public var id: Month { point.month }
    }
    public enum Ranking: String, CaseIterable, Identifiable, Sendable {
        case installment, total, duration, remaining
        public var id: Self { self }
        public var label: String {
            switch self {
            case .installment: "Parcela"
            case .total: "Total"
            case .duration: "Duração"
            case .remaining: "Saldo"
            }
        }
        public func value(of row: PurchaseProgress) -> Int {
            switch self {
            case .installment: row.installments.max() ?? 0
            case .total: row.purchase.totalCents
            case .duration: row.purchase.installmentCount
            case .remaining: row.remainingCents
            }
        }
    }

    /// 16 meses, de três meses atrás até um ano à frente.
    public let timeline: [Point]
    public let impacts: [Impact]
    public let peak: Point?
    public let nextDrop: Drop?
    public let installmentPercentage: Int
    public let monthlyPercentage: Int
    /// Do mês mais recente para o mais antigo.
    public let rows: [Row]
    private let purchases: [PurchaseProgress]

    init(
        breakdowns: [MonthBreakdown], focus: MonthBreakdown, current: Month, purchases: [PurchaseProgress]
    ) {
        self.purchases = purchases
        let byMonth = Dictionary(breakdowns.map { ($0.month, $0) }, uniquingKeysWith: { $1 })
        func point(_ month: Month) -> Point {
            let breakdown = byMonth[month] ?? MonthBreakdown(month: month)
            return Point(
                month: month, totalCents: breakdown.totalCents,
                installmentCents: breakdown.installmentCents, monthlyCents: breakdown.monthlyCents,
                itemCount: breakdown.lineItems.count, top: breakdown.lineItems.first)
        }

        // A janela só anda quando o mês escolhido fica fora dela.
        let isNear = (current + -3...current + 12).contains(focus.month)
        let start = (isNear ? current : focus.month) + -3
        let timeline = (0..<16).map { point(start + $0) }
        self.timeline = timeline

        peak = timeline.filter { $0.totalCents > 0 }
            .stableSorted { left, right in
                if left.totalCents != right.totalCents { return order(right.totalCents, left.totalCents) }
                let distance = { (point: Point) in abs(point.month - focus.month) }
                return distance(left) == distance(right)
                    ? order(left.month, right.month) : order(distance(left), distance(right))
            }
            .first
        nextDrop = zip(timeline, timeline.dropFirst())
            .first { $0.month >= focus.month && $1.totalCents < $0.totalCents }
            .map { now, next in
                let staying = Set((byMonth[next.month]?.lineItems ?? []).map(\.sourceID))
                return Drop(
                    from: now.month, to: next.month, cents: now.totalCents - next.totalCents,
                    leaving: (byMonth[now.month]?.lineItems ?? [])
                        .filter { !staying.contains($0.sourceID) }.prefix(2).map(\.description))
            }

        let total = focus.totalCents
        installmentPercentage = percentage(focus.installmentCents, of: total)
        monthlyPercentage = total <= 0 ? 0 : 100 - installmentPercentage
        let others = focus.lineItems.dropFirst(5)
        let othersCents = others.reduce(0) { $0 + $1.cents }
        impacts =
            focus.lineItems.prefix(5).map {
                Impact(
                    id: $0.id, description: $0.description, detail: $0.detail, cents: $0.cents,
                    percentage: percentage($0.cents, of: total), isOther: false)
            }
            + (others.isEmpty
                ? []
                : [
                    Impact(
                        id: "outros", description: "Outros", detail: "\(others.count) itens restantes",
                        cents: othersCents, percentage: percentage(othersCents, of: total), isOther: true)
                ])

        rows = breakdowns.map { breakdown in
            let previous = byMonth[breakdown.month + -1]?.totalCents
            let change = breakdown.totalCents - (previous ?? 0)
            return Row(
                point: point(breakdown.month), change: change,
                changePercentage: previous.flatMap { $0 > 0 ? percentage(change, of: $0) : nil })
        }
    }

    /// As cinco maiores compras pelo critério, sem limitar ao mês escolhido.
    public func ranking(by criterion: Ranking) -> [PurchaseProgress] {
        Array(
            purchases.stableSorted { left, right in
                let result = order(criterion.value(of: right), criterion.value(of: left))
                return result == .orderedSame ? nameOrder(left, right) : result
            }
            .prefix(5))
    }
}

/// Porcentagem inteira. Metades sobem, como o `Math.round` do JavaScript.
func percentage(_ value: Int, of total: Int) -> Int {
    guard total > 0 else { return 0 }
    let exact = Double(value) / Double(total) * 100
    let floor = exact.rounded(.down)
    return Int(exact - floor >= 0.5 ? floor + 1 : floor)
}
