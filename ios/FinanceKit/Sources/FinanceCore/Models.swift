import Foundation

public struct Card: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var isDefault: Bool
    public var closingDay: Int?
    public var dueDay: Int?
    public var isArchived: Bool

    enum CodingKeys: String, CodingKey {
        case id, name
        case isDefault = "is_default"
        case closingDay = "closing_day"
        case dueDay = "due_day"
        case isArchived = "is_archived"
    }
}

public struct Purchase: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var cardID: String
    public var description: String
    public var purchaseDate: String
    public var firstMonth: Month
    public var installmentCount: Int
    public var totalCents: Int
    public var notes: String?
    public var isDisabled: Bool

    enum CodingKeys: String, CodingKey {
        case id, description, notes
        case cardID = "card_id"
        case purchaseDate = "purchase_date"
        case firstMonth = "first_installment_month"
        case installmentCount = "installment_count"
        case totalCents = "total_amount_cents"
        case isDisabled = "is_disabled"
    }
}

public struct MonthlyExpense: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var cardID: String
    public var description: String
    public var amountCents: Int
    public var startMonth: Month
    public var endMonth: Month?
    public var notes: String?
    public var isDisabled: Bool

    enum CodingKeys: String, CodingKey {
        case id, description, notes
        case cardID = "card_id"
        case amountCents = "amount_cents"
        case startMonth = "start_month"
        case endMonth = "end_month"
        case isDisabled = "is_disabled"
    }
}

public enum Category: String, Codable, CaseIterable, Identifiable, Sendable {
    case food = "Alimentação"
    case groceries = "Mercado"
    case transport = "Transporte"
    case home = "Casa"
    case health = "Saúde"
    case leisure = "Lazer"
    case salary = "Salário"
    case other = "Outros"

    public var id: String { rawValue }
}

public struct Entry: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case income, expense, payment, balance }

    public var id: String
    public var kind: Kind
    /// Horário de São Paulo, sem fuso. Veja `Clock`.
    public var occurredAt: String
    public var amountCents: Int
    /// "Já estava no saldo que informei."
    public var included: Bool
    public var category: Category?
    public var description: String?
    public var cardID: String?
    public var invoiceMonth: Month?
    public var settles: Bool
    /// Preenchido quando a entrada é alguém pagando o que deve.
    public var receivableID: String?

    enum CodingKeys: String, CodingKey {
        case id, kind, included, category, description, settles
        case occurredAt = "occurred_at"
        case amountCents = "amount_cents"
        case cardID = "card_id"
        case invoiceMonth = "invoice_month"
        case receivableID = "receivable_id"
    }

    public var day: String { String(occurredAt.prefix(10)) }

    /// Quanto o lançamento muda o saldo.
    public var flow: Int {
        switch kind {
        case .balance: 0
        case .income: amountCents
        case .expense, .payment: -amountCents
        }
    }
}

/// O que cai na conta todo mês, no dia `day` ou no último dia do mês.
public struct Salary: Codable, Hashable, Sendable {
    public var amountCents: Int
    public var day: Int

    public init(amountCents: Int, day: Int) {
        self.amountCents = amountCents
        self.day = day
    }

    enum CodingKeys: String, CodingKey {
        case day
        case amountCents = "amount_cents"
    }

    /// Os pagamentos até `month` que ainda não estão no saldo estimado. Um saldo informado no
    /// dia do pagamento ou depois já tem o salário. Uma entrada "Salário" a até 5 dias dele
    /// também, porque fins de semana e feriados mudam a data.
    func pendingPaydays(since last: Entry?, through month: Month, entries: [Entry]) -> [String] {
        guard let last, let start = Month(last.day), start <= month else { return [] }
        let received = entries.filter { $0.kind == .income && $0.category == .salary }.map(\.day)
        return (0...(month - start)).map { (start + $0).date(day: day) }.filter { payday in
            payday > last.day
                && !received.contains { abs(CivilDate.days(from: $0, to: payday)) <= 5 }
        }
    }
}

public struct SpendingLimit: Codable, Hashable, Sendable {
    public var month: Month
    public var amountCents: Int

    enum CodingKeys: String, CodingKey {
        case month
        case amountCents = "amount_cents"
    }
}

/// O que uma pessoa deve: parte de um gasto, parte de uma compra ou uma cobrança avulsa.
public struct Receivable: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var person: String
    public var amountCents: Int
    public var entryID: String?
    public var purchaseID: String?
    public var description: String?
    public var since: String?

    enum CodingKeys: String, CodingKey {
        case id, person, description, since
        case amountCents = "amount_cents"
        case entryID = "entry_id"
        case purchaseID = "purchase_id"
    }
}
