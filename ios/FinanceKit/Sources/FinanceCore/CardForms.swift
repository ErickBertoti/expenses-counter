import Foundation

public struct PurchaseChange: Hashable, Sendable {
    public var id: String?
    public var cardID: String
    public var description: String
    public var purchaseDate: String
    public var firstMonth: Month
    public var installmentCount: Int
    public var totalCents: Int
    public var notes: String?
    public var parts: [SplitPart]
}

public struct MonthlyExpenseChange: Hashable, Sendable {
    public var id: String?
    public var cardID: String
    public var description: String
    public var amountCents: Int
    public var startMonth: Month
    public var endMonth: Month?
    public var notes: String?
}

/// O formulário de compra parcelada. Mesmas regras de `savePurchase`.
public struct PurchaseDraft: Hashable, Sendable, Identifiable {
    public let id = UUID()
    public let purchaseID: String?
    public var description: String
    public private(set) var cardID: String
    public private(set) var purchaseDate: String
    public private(set) var firstMonth: Month
    public var installmentCount: Int
    public var amount: String
    public var notes: String
    public var split: SplitDraft
    public var photos: PhotoDraft

    private var cards: [Card]
    /// Depois que o mês é escolhido à mão, cartão e data deixam de mudá-lo.
    private var monthWasEdited: Bool

    public init(
        cards: [Card], month: Month, amount: Int? = nil, description: String = "",
        today: String = Clock.today()
    ) {
        purchaseID = nil
        self.cards = cards
        self.description = description
        cardID = (cards.first(where: \.isDefault) ?? cards.first)?.id ?? ""
        purchaseDate = today
        firstMonth = month
        installmentCount = 1
        self.amount = amount.map(Money.input) ?? ""
        notes = ""
        split = SplitDraft()
        photos = PhotoDraft()
        monthWasEdited = false
        applySuggestion()
    }

    public init(
        editing purchase: Purchase, cards: [Card], receivables: [Receivable], photos: [Photo] = []
    ) {
        purchaseID = purchase.id
        self.cards = cards
        description = purchase.description
        cardID = purchase.cardID
        purchaseDate = purchase.purchaseDate
        firstMonth = purchase.firstMonth
        installmentCount = purchase.installmentCount
        amount = Money.input(purchase.totalCents)
        notes = purchase.notes ?? ""
        split = SplitDraft(
            parts: receivables.filter { $0.purchaseID == purchase.id }, total: purchase.totalCents)
        self.photos = PhotoDraft(photos)
        monthWasEdited = false
    }

    public var card: Card? { cards.first { $0.id == cardID } }
    public var suggestedMonth: Month? { card?.suggestedFirstMonth(purchaseDate: purchaseDate) }

    public mutating func setCard(_ id: String) {
        cardID = id
        applySuggestion()
    }
    /// Escolhe um cartão criado com o formulário já aberto.
    public mutating func add(_ card: Card) {
        cards.append(card)
        setCard(card.id)
    }
    /// Os cartões podem mudar com o formulário aberto.
    mutating func update(_ cards: [Card]) {
        self.cards = cards
        if card == nil { cardID = (cards.first(where: \.isDefault) ?? cards.first)?.id ?? "" }
        applySuggestion()
    }
    public mutating func setPurchaseDate(_ date: String) {
        purchaseDate = date
        applySuggestion()
    }
    public mutating func setFirstMonth(_ month: Month) {
        firstMonth = month
        monthWasEdited = true
    }
    public mutating func useSuggestion() {
        monthWasEdited = false
        applySuggestion()
    }
    private mutating func applySuggestion() {
        if !monthWasEdited, let suggestedMonth { firstMonth = suggestedMonth }
    }

    public func change() throws(FormError) -> PurchaseChange {
        let description = try checkedDescription(description)
        guard card != nil else { throw FormError("Selecione um cartão válido.") }
        guard CivilDate.isValid(purchaseDate), let purchaseMonth = Month(purchaseDate) else {
            throw FormError("Informe uma data de compra válida.")
        }
        guard firstMonth >= purchaseMonth else {
            throw FormError("O mês da primeira parcela não pode ser anterior ao mês da compra.")
        }
        guard (1...Installments.maxCount).contains(installmentCount) else {
            throw FormError("Use de 1 a \(Installments.maxCount) parcelas.")
        }
        guard Installments.isValid(firstMonth: firstMonth, count: installmentCount) else {
            throw FormError("O plano de parcelas ultrapassa o limite de calendário suportado.")
        }
        guard let cents = Money.parse(amount), cents > 0 else {
            throw FormError("Informe um valor total válido.")
        }
        let resolved = split.resolve(total: cents)
        if let error = resolved.error { throw FormError(error) }
        try photos.check()
        return PurchaseChange(
            id: purchaseID, cardID: cardID, description: description, purchaseDate: purchaseDate,
            firstMonth: firstMonth, installmentCount: installmentCount, totalCents: cents,
            notes: try checkedNotes(notes), parts: resolved.parts)
    }
}

/// O formulário de mensalidade. Mesmas regras de `saveMonthlyExpense`.
public struct MonthlyExpenseDraft: Hashable, Sendable, Identifiable {
    public let id = UUID()
    public let expenseID: String?
    public var description: String
    public var amount: String
    public var cardID: String
    public var startMonth: Month
    public var endMonth: Month?
    public var notes: String

    public init(cards: [Card], month: Month) {
        expenseID = nil
        description = ""
        amount = ""
        cardID = (cards.first(where: \.isDefault) ?? cards.first)?.id ?? ""
        startMonth = month
        endMonth = nil
        notes = ""
    }

    public init(editing expense: MonthlyExpense) {
        expenseID = expense.id
        description = expense.description
        amount = Money.input(expense.amountCents)
        cardID = expense.cardID
        startMonth = expense.startMonth
        endMonth = expense.endMonth
        notes = expense.notes ?? ""
    }

    public func change() throws(FormError) -> MonthlyExpenseChange {
        let description = try checkedDescription(description)
        guard let cents = Money.parse(amount), cents > 0 else {
            throw FormError("Informe um valor mensal válido.")
        }
        guard !cardID.isEmpty else { throw FormError("Selecione um cartão válido.") }
        if let endMonth, endMonth < startMonth {
            throw FormError("O mês final não pode ser anterior ao mês inicial.")
        }
        return MonthlyExpenseChange(
            id: expenseID, cardID: cardID, description: description, amountCents: cents,
            startMonth: startMonth, endMonth: endMonth, notes: try checkedNotes(notes))
    }
}

private func checkedNotes(_ text: String) throws(FormError) -> String? {
    let text = text.trimmed
    guard text.count <= 500 else { throw FormError("Use até 500 caracteres nas observações.") }
    return text.isEmpty ? nil : text
}

public struct CardChange: Hashable, Sendable {
    public var id: String?
    public var name: String
    public var closingDay: Int?
    public var dueDay: Int?
}

/// O formulário de cartão. Mesmas regras de `saveCard`.
public struct CardDraft: Hashable, Sendable, Identifiable {
    public let id = UUID()
    public let cardID: String?
    public var name: String
    public var closingDay: Int?
    public var dueDay: Int?

    public init(_ card: Card? = nil) {
        cardID = card?.id
        name = card?.name ?? ""
        closingDay = card?.closingDay
        dueDay = card?.dueDay
    }

    public func change() throws(FormError) -> CardChange {
        let name = name.trimmed
        guard !name.isEmpty else { throw FormError("Informe o nome do cartão.") }
        guard name.count <= 80 else { throw FormError("Use até 80 caracteres no nome.") }
        for day in [closingDay, dueDay].compactMap({ $0 }) where !(1...31).contains(day) {
            throw FormError("Use um dia entre 1 e 31.")
        }
        return CardChange(id: cardID, name: name, closingDay: closingDay, dueDay: dueDay)
    }
}
