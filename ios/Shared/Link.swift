import FinanceCore
import Foundation

/// Os endereços que widgets e Dynamic Island abrem no app.
nonisolated enum AppLink: Equatable {
    case expenses
    case receivables
    case shopping
    case pay(cardID: String, month: Month)

    var url: URL {
        switch self {
        case .expenses: URL(string: "despesas://gastos")!
        case .receivables: URL(string: "despesas://receber")!
        case .shopping: URL(string: "despesas://compras")!
        case .pay(let cardID, let month): URL(string: "despesas://pagar/\(cardID)/\(month)")!
        }
    }

    init?(_ url: URL) {
        guard url.scheme == "despesas" else { return nil }
        let path = url.pathComponents.filter { $0 != "/" }
        switch url.host() {
        case "gastos": self = .expenses
        case "receber": self = .receivables
        case "compras": self = .shopping
        case "pagar":
            guard path.count == 2, let month = Month(path[1]) else { return nil }
            self = .pay(cardID: path[0], month: month)
        default: return nil
        }
    }
}
