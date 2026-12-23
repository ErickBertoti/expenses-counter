import Foundation
import Testing

@testable import FinanceCore

private let now = Clock.date("2026-12-22T15:30:20.250")!
private let december = Month("2026-12")!

private func entry(
    _ kind: Entry.Kind, _ time: String, _ cents: Int = 1000, id: String = "e", included: Bool = false,
    cardID: String? = nil, month: Month? = nil
) -> Entry {
    Entry(
        id: id, kind: kind, occurredAt: time, amountCents: cents, included: included,
        category: kind == .expense ? .food : nil, description: kind == .expense ? "Almoço" : nil,
        cardID: cardID, invoiceMonth: month, settles: false, receivableID: nil)
}

struct EntryDraftTests {
    @Test func newExpenseKeepsTheExactTimeUntilItIsChanged() throws {
        var draft = EntryDraft(kind: .expense, month: december, balances: [], now: now)
        draft.amount = "12,50"
        draft.description = " Almoço "
        draft.category = .food
        #expect(
            try draft.change(now: now)
                == .entry(
                    id: nil, kind: .expense, moment: .init(time: "2026-12-22T15:30:20.250", included: false),
                    cents: 1250, description: "Almoço", category: .food, parts: []))
        draft.date = Clock.date("2026-12-22T09:05:00.000")!
        guard case .entry(_, _, let moment, _, _, _, _) = try draft.change(now: now) else {
            Issue.record("esperava um lançamento")
            return
        }
        #expect(moment.time == "2026-12-22T09:05:00.000")
    }

    @Test func includedEntryUsesTheTimeOfItsBalance() throws {
        let morning = entry(.balance, "2026-12-22T08:00:00.123", id: "b1")
        let noon = entry(.balance, "2026-12-22T12:00:00", id: "b2")
        var draft = EntryDraft(kind: .income, month: december, balances: [noon, morning], now: now)
        draft.amount = "1"
        draft.description = "Pix"
        draft.category = .other
        #expect(draft.observation?.id == "b2")
        draft.included = true
        guard case .entry(_, _, let moment, _, _, _, _) = try draft.change(now: now) else { return }
        #expect(moment == .init(time: "2026-12-22T12:00:00.000", included: true))

        // Editar não troca o saldo a que o lançamento já pertencia.
        let saved = entry(.expense, "2026-12-22T08:00:00.123", included: true)
        var edited = EntryDraft.edit(
            saved, in: Finances(entries: [morning, noon, saved]), month: december)
        #expect(edited.included)
        #expect(edited.observation?.id == "b1")
        edited.date = Clock.date("2026-12-21T08:00:00.000")!
        #expect(!edited.included)
        #expect(edited.observation == nil)
    }

    @Test func refusesWhatTheSiteRefuses() {
        func problem(_ change: (inout EntryDraft) -> Void, kind: EntryDraft.Kind = .expense) -> String? {
            var draft = EntryDraft(kind: kind, month: december, balances: [], now: now)
            draft.amount = "10"
            draft.description = "Almoço"
            draft.category = .food
            change(&draft)
            do {
                _ = try draft.change(now: now)
                return nil
            } catch { return error.message }
        }
        #expect(problem { _ in } == nil)
        #expect(problem { $0.amount = "0" } == "Informe um valor maior que zero.")
        #expect(problem { $0.amount = "abc" } != nil)
        #expect(problem { $0.description = "  " } == "Informe uma descrição.")
        #expect(problem { $0.description = String(repeating: "a", count: 161) } != nil)
        #expect(problem { $0.category = nil } == "Escolha a categoria.")
        #expect(problem { $0.date = now.addingTimeInterval(120) } == "Use uma data até agora.")
        #expect(problem { $0.split.rows = [.init(person: "")] } != nil)
        #expect(problem({ $0.amount = "-50,00" }, kind: .balance) == nil)
        #expect(problem({ $0.amount = "0" }, kind: .limit) == nil)
        #expect(problem({ $0.amount = "-1" }, kind: .limit) != nil)
        #expect(problem({ _ in }, kind: .payment) == "Selecione um cartão válido.")
    }

    @Test func splitIsDroppedWhenItBecomesAnIncome() throws {
        var draft = EntryDraft(kind: .expense, month: december, balances: [], now: now)
        draft.amount = "10"
        draft.description = "Almoço"
        draft.category = .food
        draft.split.rows = [.init(person: "Bia")]
        guard case .entry(_, _, _, _, _, _, let parts) = try draft.change(now: now) else { return }
        #expect(parts == [SplitPart(person: "Bia", amountCents: 500)])
        draft.kind = .income
        guard case .entry(_, _, _, _, _, _, let none) = try draft.change(now: now) else { return }
        #expect(none.isEmpty)
    }

    @Test func paymentKeepsItsInvoiceMonth() throws {
        let november = Month("2026-11")!
        let saved = entry(.payment, "2026-12-02T10:00:00", cardID: "c", month: november)
        let draft = EntryDraft.edit(saved, in: Finances(entries: [saved]), month: december)
        #expect(
            try draft.change(now: now)
                == .payment(
                    id: "e", moment: .init(time: "2026-12-02T10:00:00.000", included: false), cents: 1000,
                    cardID: "c", month: november, settles: false))
        #expect(draft.deletion == .deleteEntry(id: "e"))
        #expect(EntryDraft(kind: .limit, month: december, balances: []).deletion == .removeLimit(month: december))
    }
}

struct CardFormTests {
    private let card = Card(
        id: "c", name: "Azul", isDefault: true, closingDay: 3, dueDay: 10, isArchived: false)

    @Test func suggestsTheFirstMonthUntilItIsChosenByHand() {
        var draft = PurchaseDraft(cards: [card], month: december, today: "2026-12-02")
        #expect(draft.firstMonth == december)
        draft.setPurchaseDate("2026-12-03")
        #expect(draft.firstMonth == december + 1)
        draft.setFirstMonth(december + 3)
        draft.setPurchaseDate("2026-12-02")
        #expect(draft.firstMonth == december + 3)
        draft.useSuggestion()
        #expect(draft.firstMonth == december)
    }

    @Test func choosesACardCreatedWithTheFormOpen() throws {
        var draft = PurchaseDraft(cards: [card], month: december, today: "2026-12-02")
        draft.description = "TV"
        draft.amount = "100"
        draft.add(Card(id: "n", name: "Novo", isDefault: false, closingDay: 2, dueDay: 1, isArchived: false))
        // Fecha no dia 2, então a compra cai na fatura seguinte, que vence um mês depois.
        #expect(draft.firstMonth == december + 2)
        let change = try draft.change()
        #expect(change.cardID == "n" && change.totalCents == 10000)
    }

    @Test func refusesInvalidPurchases() throws {
        var draft = PurchaseDraft(cards: [card], month: december, today: "2026-12-02")
        draft.description = "TV"
        draft.amount = "100"
        #expect(try draft.change().notes == nil)
        draft.installmentCount = 121
        #expect(throws: FormError.self) { try draft.change() }
        draft.installmentCount = 2
        draft.setFirstMonth(december + -1)
        #expect(throws: FormError.self) { try draft.change() }
    }

    @Test func refusesMonthlyExpenseThatEndsBeforeItStarts() {
        var draft = MonthlyExpenseDraft(cards: [card], month: december)
        draft.description = "Academia"
        draft.amount = "99,90"
        draft.endMonth = december
        #expect(throws: Never.self) { try draft.change() }
        draft.endMonth = december + -1
        #expect(throws: FormError.self) { try draft.change() }
    }
}

struct GlanceTests {
    private var data: Finances {
        Finances(
            cards: [
                Card(id: "a", name: "A", isDefault: true, closingDay: nil, dueDay: 22, isArchived: false),
                Card(id: "b", name: "B", isDefault: false, closingDay: nil, dueDay: 31, isArchived: false),
                Card(id: "c", name: "C", isDefault: false, closingDay: nil, dueDay: nil, isArchived: false),
            ],
            monthlyExpenses: ["a", "b", "c"].map {
                MonthlyExpense(
                    id: $0, cardID: $0, description: $0, amountCents: 1000, startMonth: december,
                    endMonth: nil, notes: nil, isDisabled: false)
            },
            entries: [entry(.balance, "2026-12-20T10:00:00", 50000, id: "s")],
            receivables: [Receivable(id: "r", person: "Bia", amountCents: 700, description: "Show", since: "2026-12-01")])
    }

    @Test func widgetTurnsTheMonthOnItsOwn() throws {
        let glance = Glance(data, now: now)
        #expect(glance.estimated == 50000)
        #expect(glance.month(at: now)?.afterBills == 47000)
        // Em janeiro, as contas de dezembro ainda em aberto continuam contando.
        let january = try #require(Clock.date("2027-01-01T00:00:01.000"))
        #expect(glance.month(at: january)?.month == december + 1)
        #expect(glance.month(at: january)?.afterBills == 44000)
        #expect(glance.receivable == 700)
        #expect(glance.people == [.init(name: "Bia", open: 700)])
        let copy = try JSONDecoder().decode(Glance.self, from: JSONEncoder().encode(glance))
        #expect(copy == glance)
    }

    @Test func dueDaysListOnlyOpenBillsWithADate() {
        #expect(DueDay.upcoming(in: data, now: now).map(\.day) == ["2026-12-22", "2026-12-31", "2027-01-22"])
        var paid = data
        paid.entries.append(entry(.payment, "2026-12-21T10:00:00", id: "p", cardID: "a", month: december))
        #expect(DueDay.upcoming(in: paid, now: now).map(\.day) == ["2026-12-31", "2027-01-22"])
    }

    @Test func shoppingAddsUpAndUndoes() {
        var session = ShoppingSession(startedAt: now)
        let accepted = [("12,90", " Pão "), ("5", ""), ("0", ""), ("21474836,47", "")]
            .map { session.add($0.0, name: $0.1) }
        #expect(accepted == [true, true, false, false])
        #expect(session.total == 1790)
        #expect(session.summary == "Pão")
        session.undo()
        #expect(session.total == 1290)
        session.undo()
        session.undo()
        #expect(session.items.isEmpty)
    }
}

struct DayTests {
    private func movement(_ time: String, _ kind: Entry.Kind = .expense, id: String, cardID: String? = nil)
        -> MonthSummary.Movement
    {
        MonthSummary.Movement(entry: entry(kind, time, 1000, id: id, cardID: cardID), own: 1000)
    }

    @Test func groupsByDayInOrder() {
        let days = [
            movement("2026-12-22T15:00:00", id: "a"), movement("2026-12-22T08:00:00", .income, id: "b"),
            movement("2026-12-17T08:00:00", id: "c"),
        ].byDay
        #expect(days.map(\.day) == ["2026-12-22", "2026-12-17"])
        #expect(days.map { $0.movements.map(\.id) } == [["a", "b"], ["c"]])
        #expect(days.map(\.flow) == [0, -1000])
        #expect([MonthSummary.Movement]().byDay.isEmpty)
    }

    @Test func searchesWithoutAccents() {
        let rows = [
            movement("2026-12-22T15:00:00", id: "a"),
            movement("2026-12-21T15:00:00", .payment, id: "p", cardID: "azul"),
        ]
        #expect(rows.matching(" almoco ").map(\.id) == ["a"])
        #expect(rows.matching("ALIMENTACAO").map(\.id) == ["a"])
        #expect(rows.matching("cartão az", cardNames: ["azul": "Cartao Azul"]).map(\.id) == ["p"])
        #expect(rows.matching("  ").count == 2 && rows.matching("nada").isEmpty)
    }

    @Test func namesTheDay() {
        #expect(CivilDate.dayLabel("2026-12-22", today: "2026-12-22") == "Hoje")
        #expect(CivilDate.dayLabel("2026-12-21", today: "2026-12-22") == "Ontem")
        #expect(CivilDate.dayLabel("2026-12-17", today: "2026-12-22") == "quinta-feira, 17 de dezembro")
        #expect(CivilDate.dayLabel("2025-12-17", today: "2026-12-22").hasSuffix("de 2025"))
    }
}

struct PhotoTests {
    private let saved = [
        Photo(id: "a", entryID: "gasto"), Photo(id: "b", purchaseID: "compra"),
        Photo(id: "c", entryID: "gasto"),
    ]

    @Test func aFormKnowsWhatChanged() {
        var draft = PhotoDraft(Finances(photos: saved).photos(of: "gasto"))
        #expect(draft.saved.map(\.id) == ["a", "c"])
        let original = draft
        draft.add(Data([1]))
        draft.add(Data([1]))
        #expect(draft != original && Set(draft.added.map(\.id)).count == 2)
        // A que nem foi enviada só sai da lista. A já salva precisa ser apagada.
        for photo in draft.added { draft.remove(photo.id) }
        #expect(draft == original)
        draft.remove("a")
        draft.remove("b")
        #expect(draft.saved.map(\.id) == ["c"] && draft.removed == ["a"] && !draft.isEmpty)
    }

    @Test func savingWaitsForThePhoto() throws {
        var draft = EntryDraft(
            kind: .expense, month: december, amount: 100, description: "Feira", category: .groceries,
            balances: [], now: now)
        draft.photos.preparing = 1
        #expect(throws: FormError("Espere a foto terminar de abrir.")) { try draft.change(now: now) }
        draft.photos.preparing = 0
        _ = try draft.change(now: now)
    }

    /// O app abre com os dados que a versão anterior deixou no aparelho.
    @Test func readsDataFromBeforePhotos() throws {
        let old = #"{"cards":[],"purchases":[],"monthlyExpenses":[],"entries":[],"receivables":[],"limits":[]}"#
        #expect(try JSONDecoder().decode(Finances.self, from: Data(old.utf8)) == Finances())
        let data = Finances(photos: saved)
        #expect(try JSONDecoder().decode(Finances.self, from: JSONEncoder().encode(data)) == data)
    }
}
