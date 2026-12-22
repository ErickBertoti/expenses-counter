import Foundation

/// O que vence em um cartão no mês.
public struct Invoice: Hashable, Identifiable, Sendable {
    public let card: Card
    public let dueDate: String?
    public let monthCents: Int
    public let itemCount: Int
    /// Quanto ainda falta em parcelas neste cartão, somando todos os meses.
    public let remainingCents: Int

    public var id: String { card.id }

    /// Cartões arquivados só aparecem quando ainda há algo a pagar no mês.
    public static func build(
        breakdown: MonthBreakdown, cards: [Card], purchases: [PurchaseProgress]
    ) -> [Invoice] {
        cards.compactMap { card in
            let items = breakdown.lineItems.filter { $0.cardID == card.id }
            let total = items.reduce(0) { $0 + $1.cents }
            if card.isArchived && total == 0 { return nil }
            return Invoice(
                card: card,
                dueDate: card.dueDay.map { breakdown.month.date(day: $0) },
                monthCents: total,
                itemCount: items.count,
                remainingCents: purchases.reduce(0) {
                    $1.purchase.cardID == card.id && $1.status != .disabled
                        ? $0 + $1.remainingCents : $0
                })
        }
    }
}

extension Card {
    /// O mês da 1ª parcela de uma compra, pelo dia em que a fatura fecha.
    public func suggestedFirstMonth(purchaseDate: String) -> Month? {
        guard let closingDay, CivilDate.isValid(purchaseDate), let month = Month(purchaseDate),
            let day = Int(purchaseDate.suffix(2))
        else { return nil }
        let closing = day < min(closingDay, month.dayCount) ? month : month + 1
        // Se vence antes de fechar, o vencimento é no mês seguinte.
        return closing + (dueDay.map { $0 <= closingDay } == true ? 1 : 0)
    }
}

extension Card {
    /// "Fecha dia 3 · vence dia 10"
    public var scheduleLabel: String {
        let parts = [closingDay.map { "fecha dia \($0)" }, dueDay.map { "vence dia \($0)" }]
            .compactMap { $0 }.joined(separator: " · ")
        return parts.prefix(1).uppercased() + parts.dropFirst()
    }
}

extension [Card] {
    /// Os cartões ativos, mais o que o registro já usa, se foi arquivado depois.
    public func selectable(including id: String?) -> [Card] {
        filter { !$0.isArchived || $0.id == id }
    }
}
