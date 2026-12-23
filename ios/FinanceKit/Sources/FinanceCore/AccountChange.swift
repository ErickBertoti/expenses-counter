import Foundation

/// Um problema para mostrar no formulário.
public struct FormError: Error, Hashable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

/// Uma mudança em Meus gastos ou A receber, já conferida e pronta para salvar.
public enum AccountChange: Hashable, Sendable {
    /// Quando o lançamento aconteceu e se já estava no saldo daquele horário.
    public struct Moment: Hashable, Sendable {
        public var time: String
        public var included: Bool
    }

    case balance(id: String?, time: String, cents: Int)
    case entry(
        id: String?, kind: Entry.Kind, moment: Moment, cents: Int, description: String,
        category: Category, parts: [SplitPart])
    case receipt(id: String?, receivableID: String, moment: Moment, cents: Int, description: String)
    case payment(
        id: String?, moment: Moment, cents: Int, cardID: String, month: Month, settles: Bool)
    case deleteEntry(id: String)
    case limit(month: Month, cents: Int)
    case removeLimit(month: Month)
    case salary(Salary)
    case removeSalary
    case debt(id: String?, person: String, cents: Int, description: String, since: String)
    case deleteDebt(id: String)
}

/// O formulário de saldo, lançamento, recebimento, pagamento e limite.
/// Mesmas regras de `src/app/gastos/editor.tsx` e `gastos/actions.ts`.
public struct EntryDraft: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable { case balance, expense, income, payment, limit }

    public struct Receipt: Hashable, Sendable {
        public var receivableID: String
        public var label: String
        public init(receivableID: String, label: String) {
            self.receivableID = receivableID
            self.label = label
        }
    }

    public let id = UUID()
    public var kind: Kind
    public let entry: Entry?
    public let month: Month
    public let cardID: String?
    public let receipt: Receipt?
    /// O limite em vigor veio de um mês anterior, então não há o que excluir neste.
    public let inheritsLimit: Bool

    public var amount: String
    public var description: String
    public var category: Category?
    public var split: SplitDraft
    public var photos: PhotoDraft
    public var settles: Bool
    public var included: Bool

    private let hadAmount: Bool
    private let balances: [Entry]
    private let initial: String
    private var minute: String
    private let original: Entry?

    /// - Parameter balances: saldos do mais recente para o mais antigo.
    public init(
        kind: Kind, month: Month, entry: Entry? = nil, amount: Int? = nil, description: String? = nil,
        category: Category? = nil, cardID: String? = nil, receipt: Receipt? = nil,
        inheritsLimit: Bool = false, balances: [Entry], receivables: [Receivable] = [],
        photos: [Photo] = [], now: Date = .now
    ) {
        let amount = entry?.amountCents ?? amount
        self.kind = kind
        self.entry = entry
        self.month = entry?.invoiceMonth ?? month
        self.cardID = entry?.cardID ?? cardID
        self.receipt =
            receipt
            ?? entry?.receivableID.map { .init(receivableID: $0, label: entry?.description ?? "") }
        self.inheritsLimit = inheritsLimit
        self.balances = balances
        self.photos = PhotoDraft(photos)
        self.amount = amount.map(Money.input) ?? ""
        self.description = entry?.description ?? description ?? ""
        self.category = entry?.category ?? category
        hadAmount = amount != nil
        settles = entry?.settles ?? false
        split = SplitDraft(
            parts: entry.map { entry in receivables.filter { $0.entryID == entry.id } } ?? [],
            total: amount ?? 0)
        let initial = entry?.occurredAt ?? Clock.time(now)
        self.initial = initial
        minute = String(initial.prefix(16))
        // Um saldo posterior no mesmo dia não pode mover um gasto já incluído em outro.
        original =
            entry?.included == true
            ? balances.first { Clock.normalize($0.occurredAt) == Clock.normalize(initial) } : nil
        included = original != nil
    }

    public static func edit(_ entry: Entry, in data: Finances, month: Month) -> EntryDraft {
        let kind: Kind =
            switch entry.kind {
            case .balance: .balance
            case .expense: .expense
            case .income: .income
            case .payment: .payment
            }
        return EntryDraft(
            kind: kind, month: month, entry: entry, balances: data.balances,
            receivables: data.receivables, photos: data.photos(of: entry.id))
    }

    public var isEditing: Bool { entry != nil || (kind == .limit && hadAmount) }
    public var canDelete: Bool { isEditing && !inheritsLimit }
    /// Entrada ou saída do dia a dia.
    public var isDaily: Bool { receipt == nil && (kind == .expense || kind == .income) }

    /// O saldo a que "já estava no saldo" se refere.
    public var observation: Entry? {
        guard kind != .balance && kind != .limit else { return nil }
        let sameDay = balances.filter { $0.day == minute.prefix(10) }
        return original.flatMap { sameDay.contains($0) ? $0 : nil } ?? sameDay.first
    }

    /// Data e hora escolhidas. Trocar o dia desmarca "já estava no saldo".
    public var date: Date {
        get { Clock.date(minute + ":00") ?? .now }
        set {
            let time = String(Clock.time(newValue).prefix(16))
            if time.prefix(10) != minute.prefix(10) { included = false }
            minute = time
        }
    }

    public func change(now: Date = .now) throws(FormError) -> AccountChange {
        if kind == .limit {
            guard let cents = Money.parse(amount) else { throw FormError("Informe um limite válido.") }
            return .limit(month: month, cents: cents)
        }

        let observation = included ? observation : nil
        // Sem mexer na hora, os segundos originais continuam valendo.
        let typed = minute == initial.prefix(16) ? initial : minute + ":00"
        let time = Clock.normalize(observation?.occurredAt ?? typed)
        guard time <= Clock.time(now) else { throw FormError("Use uma data até agora.") }

        if kind == .balance {
            guard let cents = Money.parseBalance(amount) else {
                throw FormError("Informe um saldo válido.")
            }
            return .balance(id: entry?.id, time: time, cents: cents)
        }

        guard let cents = Money.parse(amount), cents > 0 else {
            throw FormError("Informe um valor maior que zero.")
        }
        let moment = AccountChange.Moment(time: time, included: observation != nil)
        if let receipt {
            return .receipt(
                id: entry?.id, receivableID: receipt.receivableID, moment: moment, cents: cents,
                description: String(receipt.label.trimmed.prefix(160)))
        }
        if kind == .payment {
            guard let cardID else { throw FormError("Selecione um cartão válido.") }
            return .payment(
                id: entry?.id, moment: moment, cents: cents, cardID: cardID, month: month,
                settles: settles)
        }

        let description = try checkedDescription(description)
        guard let category else { throw FormError("Escolha a categoria.") }
        let resolved = split.resolve(total: cents)
        if kind == .expense, let error = resolved.error { throw FormError(error) }
        try photos.check()
        return .entry(
            id: entry?.id, kind: kind == .expense ? .expense : .income, moment: moment, cents: cents,
            description: description, category: category, parts: kind == .expense ? resolved.parts : [])
    }

    public var deletion: AccountChange {
        entry.map { .deleteEntry(id: $0.id) } ?? .removeLimit(month: month)
    }
}

/// O salário que entra na previsão "Após as contas".
public struct SalaryDraft: Hashable, Sendable, Identifiable {
    public let id = UUID()
    public let isEditing: Bool
    public var amount: String
    public var day: Int

    public init(_ salary: Salary? = nil) {
        isEditing = salary != nil
        amount = salary.map { Money.input($0.amountCents) } ?? ""
        day = salary?.day ?? 30
    }

    public func change() throws(FormError) -> AccountChange {
        guard let cents = Money.parse(amount), cents > 0 else {
            throw FormError("Informe um valor maior que zero.")
        }
        return .salary(Salary(amountCents: cents, day: day))
    }
}

/// Uma cobrança que não veio de um gasto registrado.
public struct DebtDraft: Hashable, Sendable, Identifiable {
    public let id = UUID()
    public let debtID: String?
    public var person: String
    public var amount: String
    public var description: String
    public var since: String

    public init(_ debt: Receivable? = nil, today: String = Clock.today()) {
        debtID = debt?.id
        person = debt?.person ?? ""
        amount = debt.map { Money.input($0.amountCents) } ?? ""
        description = debt?.description ?? ""
        since = debt?.since ?? today
    }

    public func change() throws(FormError) -> AccountChange {
        let person = person.trimmed
        guard !person.isEmpty else { throw FormError("Informe quem te deve.") }
        guard person.count <= 80 else { throw FormError("Use até 80 caracteres no nome.") }
        guard let cents = Money.parse(amount), cents > 0 else {
            throw FormError("Informe um valor maior que zero.")
        }
        let description = try checkedDescription(description)
        guard CivilDate.isValid(since) else { throw FormError("Informe uma data válida.") }
        return .debt(
            id: debtID, person: person, cents: cents, description: description, since: since)
    }
}

func checkedDescription(_ text: String) throws(FormError) -> String {
    let text = text.trimmed
    guard !text.isEmpty else { throw FormError("Informe uma descrição.") }
    guard text.count <= 160 else { throw FormError("Use até 160 caracteres na descrição.") }
    return text
}

extension Finances {
    /// Do mais recente para o mais antigo.
    public var balances: [Entry] {
        Reconciliation(entries.filter { $0.kind == .balance }).ordered.reversed()
    }
}
