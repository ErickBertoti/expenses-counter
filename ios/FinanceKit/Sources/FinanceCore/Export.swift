import Foundation

/// O resumo de um mês para compartilhar. Ignora filtros e desativados, como no site.
public struct MonthExport: Hashable, Sendable {
    public struct Item: Hashable, Identifiable, Sendable {
        public let line: LineItem
        /// O total da compra. Vazio nas mensalidades.
        public let purchaseCents: Int?
        /// O período da mensalidade. Vazio nas compras.
        public let period: String?
        public let notes: String?
        public var id: String { line.id }
    }

    public let month: Month
    public let totalCents: Int
    public let installmentCents: Int
    public let monthlyCents: Int
    public let byCard: [CardTotal]
    public let purchases: [Item]
    public let monthlyExpenses: [Item]

    public init(_ report: MonthReport) {
        let breakdown = report.breakdown
        let purchaseByID = Dictionary(
            report.purchases.map { ($0.id, $0.purchase) }, uniquingKeysWith: { $1 })
        let expenseByID = Dictionary(
            report.monthlyExpenses.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        month = report.month
        totalCents = breakdown.totalCents
        installmentCents = breakdown.installmentCents
        monthlyCents = breakdown.monthlyCents
        byCard = breakdown.byCard
        purchases = breakdown.lineItems.filter { !$0.isMonthly }.compactMap { line in
            purchaseByID[line.sourceID].map {
                Item(line: line, purchaseCents: $0.totalCents, period: nil, notes: $0.notes)
            }
        }
        monthlyExpenses = breakdown.lineItems.filter(\.isMonthly).compactMap { line in
            expenseByID[line.sourceID].map {
                Item(line: line, purchaseCents: nil, period: $0.periodLabel, notes: $0.notes)
            }
        }
    }

    public var itemCount: Int { purchases.count + monthlyExpenses.count }
    public var fileName: String { "resumo-\(month).png" }

    public var text: String {
        func count(_ value: Int, _ one: String, _ many: String) -> String {
            "\(value) \(value == 1 ? one : many)"
        }
        func list(_ lines: [String], empty: String) -> [String] {
            lines.isEmpty ? ["- \(empty)"] : lines
        }
        func withNotes(_ line: String, _ item: Item) -> [String] {
            [line] + (item.notes.flatMap { $0.isEmpty ? nil : ["  Obs.: \($0)"] } ?? [])
        }
        var lines = [
            "Resumo de \(month.label)", "",
            "Total a pagar no mês: \(Money.format(totalCents))",
            "Parcelas: \(Money.format(installmentCents)) (\(count(purchases.count, "parcela", "parcelas")))",
            "Mensalidades: \(Money.format(monthlyCents)) "
                + "(\(count(monthlyExpenses.count, "mensalidade", "mensalidades")))",
            "Itens no mês: \(itemCount)", "", "Por cartão:",
        ]
        lines += list(
            byCard.map {
                "- \($0.name): \(Money.format($0.cents)) (\(count($0.itemCount, "item", "itens")))"
            }, empty: "Nenhum valor neste mês.")
        lines += ["", "Compras parceladas:"]
        lines += list(
            purchases.flatMap { item in
                withNotes(
                    "- \(item.line.description) | \(item.line.cardName) | \(item.line.detail): "
                        + "\(Money.format(item.line.cents)) no mês | Total da compra: "
                        + Money.format(item.purchaseCents ?? 0), item)
            }, empty: "Nenhuma compra parcelada neste mês.")
        lines += ["", "Mensalidades:"]
        lines += list(
            monthlyExpenses.flatMap { item in
                withNotes(
                    "- \(item.line.description) | \(item.line.cardName) | "
                        + "\(Money.format(item.line.cents)) | \(item.period ?? "")", item)
            }, empty: "Nenhuma mensalidade neste mês.")
        lines += ["", "Itens desativados não entram neste resumo."]
        return lines.joined(separator: "\n")
    }
}
