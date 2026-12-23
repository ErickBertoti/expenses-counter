#if os(iOS)
import ActivityKit
import FinanceCore
import Foundation

/// "Fatura vence hoje": uma atividade por dia de vencimento.
nonisolated struct DueBillsAttributes: ActivityAttributes {
    struct Bill: Codable, Hashable, Identifiable {
        var id: String
        var name: String
        var open: Int
    }
    struct ContentState: Codable, Hashable {
        var bills: [Bill]
        var total: Int { bills.reduce(0) { $0 + $1.open } }
    }

    /// Dia do vencimento, AAAA-MM-DD.
    var day: String

    /// Abre o pagamento quando há uma fatura só. Com mais de uma, a lista.
    func link(_ state: ContentState) -> URL {
        guard state.bills.count == 1, let bill = state.bills.first, let month = Month(day) else {
            return AppLink.expenses.url
        }
        return AppLink.pay(cardID: bill.id, month: month).url
    }
}
#endif
