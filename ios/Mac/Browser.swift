import FinanceCore
import Observation

/// Onde a janela está e o que ela filtra.
@Observable
final class Browser {
    enum Place: Hashable {
        case expenses, cards, receivables, simulation
        case card(Card.ID)
        case person(String)
    }

    enum Area: Hashable { case expenses, cards, receivables, simulation }

    /// Uma página que abre por cima da área, com o botão de voltar.
    enum Subpage: Hashable { case cardsManager }

    var place: Place? = .expenses {
        didSet {
            guard place != oldValue else { return }
            path = []
            if area != Self.area(of: oldValue) { search = "" }
            switch place {
            case .card(let id): filters.cardID = id
            case .cards: filters.cardID = nil
            default: break
            }
        }
    }
    var path: [Subpage] = []
    var search = "" {
        didSet { filters.query = area == .cards ? search : "" }
    }
    /// Muda quando ⌘F pede a busca.
    private(set) var searchRequests = 0
    var filters = CardFilters()
    /// Fica até ser limpa, registrada ou o app encerrar. Nunca é salva.
    var simulation: SimulationDraft?

    var area: Area { Self.area(of: place) }
    var person: String? { if case .person(let name) = place { name } else { nil } }

    func focusSearch() { searchRequests += 1 }

    /// Muda quando a barra de menus ou um aviso pede a janela.
    private(set) var windowRequests = 0
    func showWindow() { windowRequests += 1 }

    private static func area(of place: Place?) -> Area {
        switch place {
        case .cards, .card: .cards
        case .receivables, .person: .receivables
        case .simulation: .simulation
        case .expenses, nil: .expenses
        }
    }
}
