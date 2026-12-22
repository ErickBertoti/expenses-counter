import Foundation

func personKey(_ person: String) -> String { person.trimmed.lowercased(with: brazil) }

public struct SplitPart: Codable, Hashable, Sendable {
    public var id: String?
    public var person: String
    public var amountCents: Int

    enum CodingKeys: String, CodingKey {
        case id, person
        case amountCents = "amount_cents"
    }
}

/// A divisão como foi digitada. Os valores sempre saem de `resolve`.
public struct SplitDraft: Hashable, Sendable {
    public enum Mode: String, CaseIterable, Codable, Sendable { case equal, amount, percent }

    public struct Row: Hashable, Identifiable, Sendable {
        public let id = UUID()
        /// A parte já salva, quando existe.
        public var partID: String?
        public var person: String
        public var value: String

        public init(partID: String? = nil, person: String = "", value: String = "") {
            self.partID = partID
            self.person = person
            self.value = value
        }
    }

    public struct Resolved: Sendable {
        public let amounts: [Int?]
        public let owed: Int
        public let own: Int?
        public let parts: [SplitPart]
        public let error: String?
    }

    public static let maxPeople = 20
    public var mode: Mode
    public var rows: [Row]

    public init(mode: Mode = .equal, rows: [Row] = []) {
        self.mode = mode
        self.rows = rows
    }

    /// Abre uma divisão salva, como partes iguais sempre que os valores baterem.
    public init(parts: [Receivable], total: Int) {
        let equal = parts.allSatisfy { $0.amountCents == Self.equalPart(total, others: parts.count) }
        mode = equal ? .equal : .amount
        rows = parts.map {
            Row(partID: $0.id, person: $0.person, value: equal ? "" : Money.input($0.amountCents))
        }
    }

    public func resolve(total: Int?) -> Resolved {
        let amounts = rows.map { row in amount(of: row, total: total) }
        let owed = amounts.reduce(0) { $0 + ($1 ?? 0) }
        let error = problem(amounts: amounts, owed: owed, total: total)
        return Resolved(
            amounts: amounts,
            owed: owed,
            own: total.map { $0 - owed },
            parts: error != nil
                ? []
                : zip(rows, amounts).map {
                    SplitPart(id: $0.partID, person: $0.person.trimmed, amountCents: $1 ?? 0)
                },
            error: error)
    }

    private func amount(of row: Row, total: Int?) -> Int? {
        let cents: Int?
        switch mode {
        case .amount:
            cents = Money.parse(row.value)
        case .equal:
            cents = total.map { Self.equalPart($0, others: rows.count) }
        case .percent:
            guard let total, let percent = Self.percent(row.value) else { return nil }
            cents = Int((Double(total) * percent / 100).rounded(.toNearestOrAwayFromZero))
        }
        return cents == 0 ? nil : cents
    }

    private func problem(amounts: [Int?], owed: Int, total: Int?) -> String? {
        let people = rows.map { personKey($0.person) }
        if rows.isEmpty { return nil }
        if people.contains("") { return "Informe o nome de cada pessoa da divisão." }
        if Set(people).count < people.count { return "A mesma pessoa aparece duas vezes na divisão." }
        guard let total, total != 0 else { return "Informe o valor total antes de dividir." }
        if amounts.contains(nil) {
            return mode == .equal
                ? "O valor é pequeno demais para dividir entre tantas pessoas."
                : "Informe a parte de cada pessoa."
        }
        return owed > total ? "As partes das pessoas somam mais que o valor total." : nil
    }

    /// Todos pagam a mesma parte arredondada para baixo. Os centavos que sobram ficam comigo.
    private static func equalPart(_ total: Int, others: Int) -> Int { total / (others + 1) }

    private static func percent(_ raw: String) -> Double? {
        var text = raw.trimmed
        if text.hasSuffix("%") { text = String(text.dropLast()).trimmed }
        let parts = text.replacing(",", with: ".", maxReplacements: 1)
            .split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard (1...2).contains(parts.count), parts.allSatisfy(\.isDigits), parts[0].count <= 3,
            parts.count == 1 || parts[1].count <= 2,
            let value = Double(parts.joined(separator: ".")), value > 0, value <= 100
        else { return nil }
        return value
    }
}

public struct ReceivablesSummary: Sendable {
    public struct Item: Hashable, Identifiable, Sendable {
        public let receivable: Receivable
        public let entry: Entry?
        public let label: String
        public let date: String
        public let isDisabled: Bool
        public let receipts: [Entry]
        public let received: Int
        public let open: Int
        public var id: String { receivable.id }
    }
    public struct Person: Hashable, Identifiable, Sendable {
        public let person: String
        public let open: Int
        public let items: [Item]
        public var id: String { personKey(person) }
    }

    public let people: [Person]
    public let open: Int
    public let settled: [Item]

    public init(receivables: [Receivable], entries: [Entry], purchases: [Purchase]) {
        let entryByID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let purchaseByID = Dictionary(purchases.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let receipts = Dictionary(grouping: entries.filter { $0.receivableID != nil }) { $0.receivableID! }
        let items = receivables
            .map { receivable in
                let entry = receivable.entryID.flatMap { entryByID[$0] }
                let purchase = receivable.purchaseID.flatMap { purchaseByID[$0] }
                let received = receipts[receivable.id] ?? []
                let total = received.reduce(0) { $0 + $1.amountCents }
                return Item(
                    receivable: receivable,
                    entry: entry,
                    label: purchase?.description ?? entry?.description ?? receivable.description
                        ?? "Compra",
                    date: purchase?.purchaseDate ?? entry?.day ?? receivable.since ?? "",
                    isDisabled: purchase?.isDisabled ?? false,
                    receipts: received,
                    received: total,
                    open: max(0, receivable.amountCents - total))
            }
            .stableSorted { order($0.date, $1.date) }

        var keys: [String] = []
        var groups: [String: [Item]] = [:]
        for item in items where item.open > 0 {
            let key = personKey(item.receivable.person)
            if groups[key] == nil { keys.append(key) }
            groups[key, default: []].append(item)
        }
        people = keys
            .map { key in
                let items = groups[key]!
                return Person(
                    person: items[0].receivable.person, open: items.reduce(0) { $0 + $1.open },
                    items: items)
            }
            .stableSorted { order($1.open, $0.open) }
        open = items.reduce(0) { $0 + $1.open }
        settled = items.filter { $0.open == 0 }.reversed()
    }
}

extension [Receivable] {
    /// Quanto de cada gasto é de outras pessoas.
    public var sharedByEntry: [String: Int] {
        reduce(into: [:]) { shared, row in
            if let entryID = row.entryID { shared[entryID, default: 0] += row.amountCents }
        }
    }

    /// Nomes já usados, para sugerir a mesma grafia e manter um grupo por pessoa.
    public var knownPeople: [String] {
        Dictionary(map { (personKey($0.person), $0.person) }, uniquingKeysWith: { $1 })
            .values.sorted { $0.brazilianOrder($1) == .orderedAscending }
    }
}
