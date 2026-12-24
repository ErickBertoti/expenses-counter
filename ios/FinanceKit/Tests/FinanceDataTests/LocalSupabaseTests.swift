import Foundation
import Supabase
import Testing

@testable import FinanceCore
@testable import FinanceData

private let key = ProcessInfo.processInfo.environment["LOCAL_SUPABASE_KEY"]

private final class MemoryStorage: AuthLocalStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    func store(key: String, value: Data) { lock.withLock { values[key] = value } }
    func retrieve(key: String) -> Data? { lock.withLock { values[key] } }
    func remove(key: String) { lock.withLock { values[key] = nil } }
}

/// Usa a conta fictícia de `supabase/seed.sql` e só fala com este computador.
@Suite(.serialized, .enabled(if: key != nil, "defina LOCAL_SUPABASE_KEY"))
struct LocalSupabaseTests {
    private func service() async throws -> FinanceService {
        let service = FinanceService(
            url: URL(string: "http://127.0.0.1:54321")!, key: key!, storage: MemoryStorage())
        try await service.signIn(email: "teste@example.com", password: "senha-de-teste")
        return service
    }
    private func ago(_ seconds: TimeInterval) -> String { Clock.time(.now.addingTimeInterval(-seconds)) }
    private func expense(
        _ name: String, id: String? = nil, cents: Int = 9000, time: String? = nil, included: Bool = false,
        parts: [SplitPart] = []
    ) -> AccountChange {
        .entry(
            id: id, kind: .expense, moment: .init(time: time ?? ago(60), included: included), cents: cents,
            description: name, category: .leisure, parts: parts)
    }
    private func message(_ action: () async throws -> Void) async -> String? {
        do {
            try await action()
            return nil
        } catch { return (error as? ServiceError)?.message ?? "\(error)" }
    }

    @Test func refusesAWrongPassword() async throws {
        let service = FinanceService(
            url: URL(string: "http://127.0.0.1:54321")!, key: key!, storage: MemoryStorage())
        #expect(await message { _ = try await service.load() } == ServiceError.sessionExpired.message)
        #expect(
            await message { try await service.signIn(email: "teste@example.com", password: "outra-senha") }
                == "Email ou senha inválidos.")
    }

    @Test func splitExpenseFromStartToFinish() async throws {
        let service = try await service()
        let before = try await service.load()
        #expect(before.cards.count >= 3)
        #expect(before.cards.first?.isDefault == true)

        let name = "Teste \(UUID())"
        try await service.apply(
            expense(name, parts: [.init(person: "Bia", amountCents: 3000), .init(person: "Caio", amountCents: 3000)]))
        var data = try await service.load()
        let entry = try #require(data.entries.first { $0.description == name })
        var parts = data.receivables.filter { $0.entryID == entry.id }
        #expect(parts.map(\.amountCents) == [3000, 3000])

        // Tira uma pessoa e muda o valor da outra.
        let bia = try #require(parts.first { $0.person == "Bia" })
        try await service.apply(
            expense(name, id: entry.id, parts: [.init(id: bia.id, person: "Bia", amountCents: 4500)]))
        data = try await service.load()
        parts = data.receivables.filter { $0.entryID == entry.id }
        #expect(parts.map(\.id) == [bia.id])
        #expect(parts.first?.amountCents == 4500)

        // Com um recebimento registrado, nem a divisão nem o gasto podem sumir.
        let receipt = AccountChange.receipt(
            id: nil, receivableID: bia.id, moment: .init(time: ago(30), included: false), cents: 1000,
            description: "Bia · \(name)")
        try await service.apply(receipt)
        #expect(await message { try await service.apply(.deleteEntry(id: entry.id)) }?.contains("recebimento") == true)
        #expect(await message { try await service.apply(expense(name, id: entry.id)) }?.contains("recebimento") == true)
        #expect(
            await message {
                try await service.apply(
                    expense(name, id: entry.id, parts: [.init(id: UUID().uuidString, person: "X", amountCents: 1)]))
            } != nil)

        data = try await service.load()
        let received = try #require(data.entries.first { $0.receivableID == bia.id })
        #expect(received.kind == .income)
        try await service.apply(
            .receipt(
                id: received.id, receivableID: bia.id, moment: .init(time: ago(30), included: false),
                cents: 4500, description: ""))
        data = try await service.load()
        #expect(data.receivablesSummary.settled.contains { $0.id == bia.id })

        try await service.apply(.deleteEntry(id: received.id))
        try await service.apply(.deleteEntry(id: entry.id))
        #expect(try await service.load() == before)
        #expect(await message { try await service.apply(.deleteEntry(id: entry.id)) } == "Não foi possível salvar. Atualize e tente novamente.")
    }

    @Test func includedEntriesFollowTheirBalance() async throws {
        let service = try await service()
        let before = try await service.load()
        let (first, later, earlier) = (ago(600), ago(500), ago(700))
        try await service.apply(.balance(id: nil, time: first, cents: 100_000))
        #expect(
            await message { try await service.apply(.balance(id: nil, time: first, cents: 1)) }
                == "Já existe um saldo nesse horário.")
        let name = "Teste \(UUID())"
        try await service.apply(expense(name, time: first, included: true))
        let balance = try #require(
            try await service.load().entries.first {
                $0.kind == .balance && Clock.normalize($0.occurredAt) == first
            })
        for time in [later, earlier] {
            try await service.apply(.balance(id: balance.id, time: time, cents: 90_000))
            let data = try await service.load()
            let moved = data.entries.filter { $0.id == balance.id || $0.description == name }
            #expect(moved.map { Clock.normalize($0.occurredAt) } == [time, time])
            #expect(data.entries.first { $0.id == balance.id }?.amountCents == 90_000)
        }
        // Mover para cima de outro saldo falha e devolve o lançamento ao lugar.
        try await service.apply(.balance(id: nil, time: first, cents: 1))
        try await service.apply(.balance(id: nil, time: ago(900), cents: 2))
        let data = try await service.load()
        let older = try #require(data.entries.first { $0.kind == .balance && $0.amountCents == 2 })
        #expect(
            await message {
                try await service.apply(
                    .balance(id: balance.id, time: Clock.normalize(older.occurredAt), cents: 1))
            } == "Já existe um saldo nesse horário.")
        let after = try await service.load()
        #expect(after.entries.first { $0.description == name }.map { Clock.normalize($0.occurredAt) } == earlier)

        for entry in after.entries where !before.entries.contains(where: { $0.id == entry.id }) {
            try await service.apply(.deleteEntry(id: entry.id))
        }
        #expect(try await service.load() == before)
    }

    @Test func paymentsLimitsAndDebts() async throws {
        let service = try await service()
        let before = try await service.load()
        let month = Clock.month()
        func bills(_ data: Finances) -> [Bill] { data.month(month, current: month).summary.bills }
        // Precisa de uma fatura em aberto. Se todas foram pagas à mão, rode `npx supabase db reset`.
        let unpaid = try #require(bills(before).first { $0.open > 100 })
        let (card, open) = (unpaid.invoice.card, unpaid.open)
        func bill(_ data: Finances) -> Bill? { bills(data).first { $0.id == card.id } }
        func payment(_ id: String?, settles: Bool) -> AccountChange {
            .payment(
                id: id, moment: .init(time: ago(20), included: false), cents: 100, cardID: card.id,
                month: month, settles: settles)
        }
        try await service.apply(payment(nil, settles: false))
        var data = try await service.load()
        #expect(bill(data)?.open == open - 100)
        let saved = try #require(data.entries.first { $0.cardID == card.id && $0.amountCents == 100 })
        try await service.apply(payment(saved.id, settles: true))
        #expect(bill(try await service.load())?.open == 0)
        try await service.apply(.deleteEntry(id: saved.id))

        try await service.apply(.limit(month: month, cents: 5000))
        try await service.apply(.limit(month: month, cents: 7000))
        #expect(try await service.load().limit(for: month)?.amountCents == 7000)
        try await service.apply(.removeLimit(month: month))
        #expect(try await service.load().limit(for: month) == before.limit(for: month))

        let salary = Salary(amountCents: 450_000, day: 30)
        try await service.apply(.salary(salary))
        #expect(try await service.load().salary == salary)
        try await service.apply(.removeSalary)
        #expect(try await service.load().salary == nil)
        if let original = before.salary { try await service.apply(.salary(original)) }

        let name = "Teste \(UUID())"
        try await service.apply(.debt(id: nil, person: "Eva", cents: 100, description: name, since: "2026-01-02"))
        data = try await service.load()
        let debt = try #require(data.receivables.first { $0.description == name })
        try await service.apply(.debt(id: debt.id, person: "Eva", cents: 250, description: name, since: "2026-01-03"))
        #expect(try await service.load().receivables.first { $0.id == debt.id }?.amountCents == 250)
        try await service.apply(.deleteDebt(id: debt.id))
        #expect(try await service.load() == before)
    }

    @Test func purchasesAndMonthlyExpenses() async throws {
        let service = try await service()
        let before = try await service.load()
        let month = Clock.month()
        let name = "Teste \(UUID())"
        var draft = PurchaseDraft(cards: before.cards, month: month)
        draft.description = name
        draft.amount = "300"
        draft.installmentCount = 3
        draft.split.rows = [.init(person: "Bia")]
        try await service.save(draft.change())
        var data = try await service.load()
        let purchase = try #require(data.purchases.first { $0.description == name })
        #expect(purchase.notes == nil)
        #expect(data.receivables.first { $0.purchaseID == purchase.id }?.amountCents == 15000)

        var edit = PurchaseDraft(editing: purchase, cards: data.cards, receivables: data.receivables)
        #expect(edit.split.mode == .equal)
        edit.amount = "400"
        edit.notes = "Nota"
        try await service.save(edit.change())
        try await service.setPurchase(purchase.id, disabled: true)
        data = try await service.load()
        let edited = try #require(data.purchases.first { $0.id == purchase.id })
        #expect(edited.totalCents == 40000 && edited.notes == "Nota" && edited.isDisabled)

        var monthly = MonthlyExpenseDraft(cards: before.cards, month: month)
        monthly.description = name
        monthly.amount = "10"
        monthly.endMonth = month + 2
        try await service.save(monthly.change())
        data = try await service.load()
        let expense = try #require(data.monthlyExpenses.first { $0.description == name })
        var change = MonthlyExpenseDraft(editing: expense)
        change.endMonth = nil
        try await service.save(change.change())
        try await service.setMonthlyExpense(expense.id, disabled: true)
        data = try await service.load()
        let changed = try #require(data.monthlyExpenses.first { $0.id == expense.id })
        #expect(changed.endMonth == nil && changed.isDisabled)

        // O app não exclui compras nem mensalidades, como o site. O teste limpa direto.
        try await service.client.from("purchases").delete().eq("id", value: purchase.id).execute()
        try await service.client.from("monthly_expenses").delete().eq("id", value: expense.id).execute()
        #expect(try await service.load() == before)
    }

    /// Simular não grava nada, e o resultado é o mesmo de criar o registro.
    @Test func aSimulationMatchesTheRealRecord() async throws {
        let service = try await service()
        let before = try await service.load()
        let current = Clock.month()
        let name = "Teste \(UUID())"

        func check(_ draft: SimulationDraft, save: () async throws -> Void) async throws {
            let simulation = try Simulation(draft, in: before, current: current)
            #expect(try await service.load() == before)
            try await save()
            let after = try await service.load()
            for total in simulation.months {
                let real = after.month(total.month, current: current)
                let effect = simulation.effect(in: total.month)
                #expect(total.after == real.breakdown.totalCents)
                #expect(effect.total.after == real.breakdown.totalCents)
                #expect(effect.afterBills?.after == real.summary.afterBills)
                #expect(
                    effect.invoice.after
                        == real.summary.bills.first { $0.id == simulation.card.id }?.invoice.monthCents)
            }
        }

        var draft = SimulationDraft(cards: before.cards, current: current)
        draft.amount = "1.234,57"
        draft.installmentCount = 7
        draft.description = name
        try await check(draft) { try await service.save(draft.purchase.change()) }
        try await service.client.from("purchases").delete().eq("description", value: name).execute()

        draft.kind = .monthly
        draft.amount = "39,90"
        try await check(draft) { try await service.save(draft.monthly.change()) }
        try await service.client.from("monthly_expenses").delete().eq("description", value: name).execute()
        #expect(try await service.load() == before)
    }

    @Test func photosFollowTheirExpenseOrPurchase() async throws {
        let service = try await service()
        let before = try await service.load()
        let user = try await service.client.auth.session.user.id.uuidString.lowercased()
        let bucket = service.client.storage.from("photos")
        func files() async throws -> Set<String> {
            Set(try await bucket.list(path: user).map { String($0.name.dropLast(4)) })
        }
        let filesBefore = try await files()
        let name = "Teste \(UUID())"

        // Se salvar falhar depois do envio, tentar de novo não duplica nada.
        var photos = PhotoDraft()
        photos.add(Data("primeira".utf8))
        photos.add(Data("segunda".utf8))
        let ids = photos.added.map(\.id)
        #expect(await message { try await service.apply(expense(name, cents: -1), photos: photos) } != nil)
        #expect(try await service.load() == before)
        try await service.apply(expense(name), photos: photos)
        var data = try await service.load()
        let entry = try #require(data.entries.first { $0.description == name })
        #expect(data.photos(of: entry.id).map(\.id) == ids)
        #expect(try await service.photo(ids[1]) == Data("segunda".utf8))

        // Um formulário aberto antes não apaga a foto que outro aparelho colocou.
        let old = PhotoDraft(data.photos(of: entry.id))
        var other = old
        other.add(Data("terceira".utf8))
        try await service.apply(expense(name, id: entry.id), photos: other)
        var mine = old
        mine.remove(ids[0])
        try await service.apply(expense(name, id: entry.id), photos: mine)
        // Salvar sem falar de fotos, como o site faz, também deixa todas no lugar.
        try await service.client.rpc(
            "save_entry",
            params: [
                "p_id": .string(entry.id), "p_kind": "expense", "p_occurred_at": .string(entry.occurredAt),
                "p_included": false, "p_amount_cents": 100, "p_description": .string(name),
                "p_category": "Lazer", "p_parts": [],
            ] as JSONObject
        ).execute()
        data = try await service.load()
        let left = [ids[1], other.added[0].id]
        #expect(data.photos(of: entry.id).map(\.id) == left)
        #expect(try await files() == filesBefore.union(left))

        try await service.apply(.deleteEntry(id: entry.id))
        #expect(try await service.load() == before)
        #expect(try await files() == filesBefore)

        var purchase = PurchaseDraft(cards: before.cards, month: Clock.month())
        purchase.description = name
        purchase.amount = "50"
        purchase.photos.add(Data("nota".utf8))
        let note = purchase.photos.added[0].id
        try await service.save(purchase.change(), photos: purchase.photos)
        data = try await service.load()
        let saved = try #require(data.purchases.first { $0.description == name })
        #expect(data.photos(of: saved.id).map(\.id) == [note])

        // Excluir por fora do app deixa o arquivo. Ele só some depois de um tempo, para não apagar
        // o que outro aparelho está enviando agora.
        try await service.client.from("purchases").delete().eq("id", value: saved.id).execute()
        try await service.deleteUnusedFiles()
        #expect(try await files() == filesBefore.union([note]))
        try await service.deleteUnusedFiles(olderThan: -60)
        #expect(try await files() == Set(before.photos.map(\.id)))
        #expect(try await service.load() == before)
    }

    @Test func cardsFromStartToFinish() async throws {
        let service = try await service()
        let before = try await service.load()
        let original = try #require(before.cards.first { $0.isDefault })
        let name = "Teste \(UUID())"
        var draft = CardDraft()
        draft.name = " \(name) "
        draft.closingDay = 28
        let created = try await service.save(draft.change())
        #expect(
            await message { try await service.save(CardChange(name: name.uppercased())) }
                == "Já existe um cartão com esse nome.")
        var card = try #require(try await service.load().cards.first { $0.name == name })
        #expect(card == created && card.closingDay == 28 && card.dueDay == nil && !card.isDefault)
        let edited = try await service.save(CardChange(id: card.id, name: name, closingDay: nil, dueDay: 5))
        #expect(edited.id == card.id && edited.dueDay == 5)

        try await service.setDefaultCard(card.id)
        var cards = try await service.load().cards
        #expect(cards.filter(\.isDefault).map(\.id) == [card.id])
        card = try #require(cards.first { $0.id == card.id })
        #expect(card.closingDay == nil && card.dueDay == 5)
        #expect(await message { try await service.setCard(card.id, archived: true) }?.contains("padrão") == true)
        #expect(await message { try await service.deleteCard(card.id) }?.contains("padrão") == true)

        // Um cartão arquivado não pode virar padrão, e o padrão atual continua.
        let archived = try #require(cards.first { $0.isArchived })
        #expect(await message { try await service.setDefaultCard(archived.id) } != nil)
        #expect(try await service.load().cards.filter(\.isDefault).map(\.id) == [card.id])

        try await service.setDefaultCard(original.id)
        #expect(await message { try await service.deleteCard(
            before.cards.first { !$0.isDefault && !$0.isArchived }!.id) }?.contains("Arquive") == true)
        try await service.setCard(card.id, archived: true)
        cards = try await service.load().cards
        #expect(cards.first { $0.id == card.id }?.isArchived == true)
        try await service.deleteCard(card.id)
        #expect(try await service.load() == before)
    }
}
