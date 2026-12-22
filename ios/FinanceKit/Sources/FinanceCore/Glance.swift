import Foundation

/// O resumo que o app deixa pronto para os widgets.
public struct Glance: Codable, Hashable, Sendable {
    public struct MonthEnd: Codable, Hashable, Sendable {
        public var month: Month
        public var afterBills: Int?
        public var outstanding: Int
    }
    public struct Person: Codable, Hashable, Sendable {
        public var name: String
        public var open: Int
    }

    public var updatedAt: Date
    public var estimated: Int?
    /// O mês atual e o próximo, para o widget virar o mês sem o app abrir.
    public var months: [MonthEnd]
    public var receivable: Int
    public var people: [Person]

    public init(_ data: Finances, now: Date = .now) {
        let current = Clock.month(now)
        updatedAt = now
        let reports = [current, current + 1].map { data.month($0, current: current).summary }
        estimated = reports[0].estimated
        months = reports.map {
            // As contas em aberto do mês e as que ficaram para trás.
            MonthEnd(
                month: $0.month, afterBills: $0.afterBills,
                outstanding: $0.outstanding + $0.carried.reduce(0) { $0 + $1.open })
        }
        let owed = data.receivablesSummary
        receivable = owed.open
        people = owed.people.prefix(4).map { Person(name: $0.person, open: $0.open) }
    }

    /// Valores de exemplo para a galeria de widgets.
    public static var sample: Glance {
        let balance = Entry(
            id: "saldo", kind: .balance, occurredAt: Clock.time(.now), amountCents: 248_000,
            included: false, settles: false)
        let debts = [("Bia", 8_000), ("Caio", 4_500)].map {
            Receivable(id: $0.0, person: $0.0, amountCents: $0.1, description: "Jantar", since: Clock.today())
        }
        return Glance(Finances(entries: [balance], receivables: debts))
    }

    public func month(at date: Date) -> MonthEnd? {
        let current = Clock.month(date)
        return months.first { $0.month == current } ?? months.last
    }
}

/// As faturas em aberto que vencem no mesmo dia.
public struct DueDay: Hashable, Sendable {
    public var day: String
    public var bills: [Bill]

    /// De hoje até `days` dias à frente, em ordem.
    public static func upcoming(in data: Finances, now: Date = .now, days: Int = 31) -> [DueDay] {
        let today = Clock.today(now)
        let current = Clock.month(now)
        let bills = [current, current + 1]
            .flatMap { data.month($0, current: current).summary.bills }
            .filter { bill in
                guard bill.open > 0, let due = bill.invoice.dueDate else { return false }
                return (0...days).contains(CivilDate.days(from: today, to: due))
            }
        return Dictionary(grouping: bills) { $0.invoice.dueDate! }
            .map { DueDay(day: $0.key, bills: $0.value) }
            .sorted { $0.day < $1.day }
    }
}

/// Uma ida ao mercado ou um passeio: os itens somados até virar um gasto.
public struct ShoppingSession: Codable, Hashable, Sendable {
    public struct Item: Codable, Hashable, Identifiable, Sendable {
        public var id = UUID()
        public var cents: Int
        public var name: String
        public init(cents: Int, name: String = "") {
            self.cents = cents
            self.name = name
        }
    }

    public var startedAt: Date
    public private(set) var items: [Item] = []

    public init(startedAt: Date = .now) { self.startedAt = startedAt }

    public var total: Int { items.reduce(0) { $0 + $1.cents } }

    /// Falso quando o valor é inválido ou a soma passa do limite do banco.
    @discardableResult
    public mutating func add(_ amount: String, name: String = "") -> Bool {
        guard let cents = Money.parse(amount), cents > 0, total + cents <= Money.maxCents else {
            return false
        }
        items.append(Item(cents: cents, name: name.trimmed))
        return true
    }
    public mutating func undo() { _ = items.popLast() }
    public mutating func remove(_ id: Item.ID) { items.removeAll { $0.id == id } }

    /// Os nomes dos itens, para sugerir a descrição do gasto.
    public var summary: String {
        let names = items.map(\.name).filter { !$0.isEmpty }.joined(separator: ", ")
        return names.count <= 160 ? names : ""
    }
}
