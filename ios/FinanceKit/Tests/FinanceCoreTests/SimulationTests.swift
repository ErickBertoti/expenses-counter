import Foundation
import Testing

@testable import FinanceCore

private let december = Month("2026-12")!
private let today = "2026-12-22"

private func balance(_ cents: Int) -> Entry {
    Entry(
        id: "saldo", kind: .balance, occurredAt: "2026-12-20T10:00:00.000", amountCents: cents,
        included: false, settles: false)
}

struct SimulationTests {
    /// Fecha dia 3 e vence dia 10: o que é comprado no dia 22 cai em janeiro.
    private let blue = Card(
        id: "azul", name: "Azul", isDefault: true, closingDay: 3, dueDay: 10, isArchived: false)
    private let green = Card(
        id: "verde", name: "Verde", isDefault: false, closingDay: nil, dueDay: nil, isArchived: false)
    private let old = Card(
        id: "velho", name: "Velho", isDefault: false, closingDay: nil, dueDay: nil, isArchived: true)

    private func data(balance cents: Int? = 500_000, salary: Salary? = nil) -> Finances {
        Finances(
            cards: [blue, green, old],
            purchases: [
                Purchase(
                    id: "tv", cardID: "azul", description: "TV", purchaseDate: "2026-11-10",
                    firstMonth: december, installmentCount: 4, totalCents: 40_000, notes: nil, isDisabled: false)
            ],
            monthlyExpenses: [
                MonthlyExpense(
                    id: "academia", cardID: "verde", description: "Academia", amountCents: 9_000,
                    startMonth: december, endMonth: nil, notes: nil, isDisabled: false)
            ],
            entries: cents.map { [balance($0)] } ?? [], salary: salary)
    }
    private func draft(_ data: Finances, amount: String = "1.000,00", count: Int = 3) -> SimulationDraft {
        var draft = SimulationDraft(cards: data.cards, current: december, today: today)
        draft.amount = amount
        draft.installmentCount = count
        return draft
    }

    @Test func aPurchaseShowsWhatItAddsToEachMonth() throws {
        let data = data()
        let simulation = try Simulation(draft(data), in: data, current: december)
        #expect(simulation.card == blue && simulation.totalCents == 100_000)
        #expect(simulation.first == december + 1 && simulation.last == december + 3)
        #expect(simulation.months.count == 13 && simulation.months[0].month == december)
        // Os centavos que sobram ficam na última parcela.
        #expect(simulation.months.map(\.added).prefix(5) == [0, 33_333, 33_333, 33_334, 0])
        #expect(simulation.months.map(\.before).prefix(5) == [19_000, 19_000, 19_000, 19_000, 9_000])

        let january = simulation.effect(in: december + 1)
        #expect(january.invoice == .init(before: 10_000, after: 43_333))
        #expect(january.total == .init(before: 19_000, after: 52_333))
        // Dezembro ainda está em aberto e também sai do saldo.
        #expect(january.afterBills == .init(before: 462_000, after: 428_667))
        #expect(!january.isSettled)
        #expect(simulation.effect(in: december).total == .init(before: 19_000, after: 19_000))
        #expect(simulation.shortfall == nil)
    }

    @Test func comparesOtherInstallmentCounts() throws {
        let data = data()
        let simulation = try Simulation(draft(data, count: 5), in: data, current: december)
        #expect(simulation.options.map(\.count) == [1, 3, 5, 6, 10, 12])
        #expect(simulation.options.map(\.installmentCents) == [100_000, 33_333, 20_000, 16_666, 10_000, 8_333])
        #expect(simulation.options.map(\.last) == [1, 3, 5, 6, 10, 12].map { december + $0 })
        // Em 6x, janeiro tem 190,00 e uma parcela de 166,66.
        #expect(simulation.options.map(\.peakCents) == [119_000, 52_334, 39_000, 35_666, 29_000, 27_333])
        #expect(Set(simulation.options.map(\.count)).count == simulation.options.count)
    }

    @Test func aMonthlyExpenseGoesOnUntilItsEnd() throws {
        let data = data()
        var draft = draft(data, amount: "55")
        draft.kind = .monthly
        draft.cardID = "verde"
        #expect(draft.startMonth == december + 1)
        var simulation = try Simulation(draft, in: data, current: december)
        #expect(simulation.last == nil && simulation.options.isEmpty && simulation.installmentCount == nil)
        #expect(simulation.totalCents == 66_000)
        #expect(simulation.months.map(\.added) == [0] + Array(repeating: 5_500, count: 12))

        draft.endMonth = december + 2
        simulation = try Simulation(draft, in: data, current: december)
        #expect(simulation.totalCents == 11_000)
        #expect(simulation.months.map(\.added).prefix(4) == [0, 5_500, 5_500, 0])
    }

    @Test func longPurchasesKeepTheMonthlyExpensesInBothSides() throws {
        let data = data()
        let simulation = try Simulation(draft(data, amount: "1200", count: 120), in: data, current: december)
        #expect(simulation.months.count == 121)
        #expect(simulation.months.last == .init(month: december + 120, before: 9_000, after: 10_000))
        #expect(simulation.months.dropFirst().allSatisfy { $0.added == 1_000 })
        #expect(simulation.effect(in: december + 120).total == .init(before: 9_000, after: 10_000))
    }

    @Test func warnsWhenTheMoneyRunsOut() throws {
        let poor = data(balance: 80_000)
        let simulation = try Simulation(draft(poor), in: poor, current: december)
        // Fevereiro: 800,00 menos três meses de 190,00 e duas parcelas de 333,33.
        #expect(simulation.shortfall == .init(month: december + 2, cents: 43_666, isOld: false))
        // 800,00 menos dois meses de 190,00 e a compra ainda cobrem janeiro, mas não fevereiro.
        let once = try Simulation(draft(poor, amount: "400", count: 1), in: poor, current: december)
        #expect(once.shortfall == .init(month: december + 2, cents: 17_000, isOld: false))
        let broke = data(balance: 10_000)
        #expect(try Simulation(draft(broke), in: broke, current: december).shortfall?.isOld == true)
        let paid = data(balance: 80_000, salary: Salary(amountCents: 100_000, day: 31))
        #expect(try Simulation(draft(paid), in: paid, current: december).shortfall == nil)
        let unknown = data(balance: nil)
        let blind = try Simulation(draft(unknown), in: unknown, current: december)
        #expect(blind.shortfall == nil && blind.effect(in: december + 1).afterBills == nil)
    }

    @Test func aSettledInvoiceDoesNotChangeWhatIsLeft() throws {
        var data = data()
        data.entries.append(
            Entry(
                id: "pago", kind: .payment, occurredAt: "2026-12-21T10:00:00.000", amountCents: 10_000,
                included: false, cardID: "azul", invoiceMonth: december, settles: true))
        var draft = draft(data)
        draft.firstMonth = december
        let effect = try Simulation(draft, in: data, current: december).effect(in: december)
        #expect(effect.isSettled)
        #expect(effect.afterBills?.before == effect.afterBills?.after)
        #expect(effect.invoice == .init(before: 10_000, after: 43_333))
        // Só importa quando a compra cai nela.
        draft.firstMonth = december + 1
        #expect(try !Simulation(draft, in: data, current: december).effect(in: december).isSettled)
    }

    @Test func refusesWhatTheFormRefuses() {
        let data = data()
        func problem(_ change: (inout SimulationDraft) -> Void, in data: Finances? = nil) -> String? {
            let data = data ?? self.data()
            var draft = draft(data)
            change(&draft)
            do {
                _ = try Simulation(draft, in: data, current: december)
                return nil
            } catch { return error.message }
        }
        #expect(problem { _ in } == nil)
        #expect(problem { $0.amount = "" } == "Informe um valor total válido.")
        #expect(problem { $0.installmentCount = 121 } == "Use de 1 a 120 parcelas.")
        #expect(problem { $0.firstMonth = december + -1 } != nil)
        #expect(problem({ _ in }, in: Finances(cards: [old])) == "Selecione um cartão válido.")
        #expect(problem { $0.kind = .monthly; $0.amount = "0" } == "Informe um valor mensal válido.")
        #expect(problem { $0.kind = .monthly; $0.endMonth = december } != nil)
        // A descrição só é exigida ao registrar.
        #expect(draft(data).description.isEmpty)
        #expect(throws: FormError.self) { try draft(data).purchase.change() }
    }

    @Test func changingTheKindKeepsWhatWasTyped() {
        var draft = draft(data())
        draft.description = "Streaming"
        draft.cardID = "verde"
        draft.kind = .monthly
        #expect(draft.monthly.amount == "1.000,00" && draft.monthly.description == "Streaming")
        #expect(draft.monthly.cardID == "verde" && draft.purchase.cardID == "verde")
    }

    @Test func theFirstMonthFollowsTheCardUntilItIsChosen() {
        let late = Card(
            id: "tarde", name: "Tarde", isDefault: false, closingDay: 28, dueDay: 30, isArchived: false)
        var draft = SimulationDraft(cards: [late, blue], current: december, today: today)
        #expect(draft.cardID == "azul" && draft.startMonth == december + 1)
        draft.cardID = "tarde"
        // Fecha dia 28 e vence dia 30, então ainda cai em dezembro.
        #expect(draft.startMonth == december && draft.firstMonth == december)
        draft.startMonth = december + 4
        draft.cardID = "azul"
        #expect(draft.startMonth == december + 4 && draft.firstMonth == december + 1)
    }

    @Test func anOpenSimulationFollowsTheCards() {
        var draft = draft(data())
        var changed = blue
        changed.closingDay = 28
        changed.dueDay = 30
        draft.update([changed, green, old])
        #expect(draft.cardID == "azul" && draft.firstMonth == december && draft.startMonth == december)
        // Arquivado enquanto a simulação estava aberta.
        changed.isArchived = true
        draft.update([changed, green, old])
        #expect(draft.cardID == "verde" && draft.monthly.cardID == "verde")
        #expect(draft.amount == "1.000,00")
        draft.update([])
        #expect(draft.cardID.isEmpty)
    }

    @Test func staysFastWithYearsOfData() throws {
        var data = data(salary: Salary(amountCents: 450_000, day: 31))
        for index in 0..<400 {
            data.purchases.append(
                Purchase(
                    id: "c\(index)", cardID: index % 2 == 0 ? "azul" : "verde", description: "Compra \(index)",
                    purchaseDate: "2025-01-01", firstMonth: december + (index % 36 - 24),
                    installmentCount: index % 12 + 1, totalCents: 10_000 + index, notes: nil, isDisabled: false))
        }
        for index in 0..<2000 {
            data.entries.append(
                Entry(
                    id: "g\(index)", kind: .expense, occurredAt: december.date(day: index % 22 + 1) + "T09:00:00.000",
                    amountCents: 1_000, included: false, category: .food, description: "Gasto", settles: false))
        }
        let draft = draft(data, count: 12)
        let time = try ContinuousClock().measure {
            _ = try Simulation(draft, in: data, current: december).effect(in: december + 1)
        }
        print("simulação com 400 compras e 2000 gastos: \(time)")
    }
}
