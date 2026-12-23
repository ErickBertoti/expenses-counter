import Foundation
import Testing

@testable import FinanceCore

/// Compara com o que o site calcula. Os arquivos vêm de `src/lib/ios-fixtures.test.ts`.
func fixture<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
    let url = try #require(
        Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
}

struct AmountParity {
    struct File: Decodable {
        struct Typed: Decodable { let text: String, amount: Int?, balance: Int? }
        struct Cents: Decodable { let value: Int, input: String, currency: String }
        let typed: [Typed], cents: [Cents]
    }

    @Test func amounts() throws {
        let file = try fixture("amounts", as: File.self)
        for row in file.typed {
            #expect(Money.parse(row.text) == row.amount, "valor \(row.text)")
            #expect(Money.parseBalance(row.text) == row.balance, "saldo \(row.text)")
        }
        for row in file.cents {
            #expect(Money.input(row.value) == row.input)
            #expect(Money.format(row.value) == row.currency)
        }
    }
}

struct CalendarParity {
    struct File: Decodable {
        struct Label: Decodable { let text: String, valid: Bool, label: String? }
        struct Add: Decodable { let month: Month, delta: Int, result: Month }
        struct Today: Decodable { let instant: String, day: String }
        struct Parts: Decodable { let total: Int, count: Int, parts: [Int] }
        struct Schedule: Decodable { let month: Month, count: Int, valid: Bool }
        struct Due: Decodable { let month: Month, day: Int, result: String }
        struct Suggestion: Decodable { let date: String, closing: Int, due: Int?, result: Month }
        let months: [Label], dates: [Label], add: [Add], today: [Today], installments: [Parts]
        let schedules: [Schedule], dueDates: [Due], suggestions: [Suggestion]
    }

    @Test func calendar() throws {
        let file = try fixture("calendar", as: File.self)
        for row in file.months { #expect(Month(row.text)?.label == row.label, "mês \(row.text)") }
        for row in file.dates {
            #expect(CivilDate.isValid(row.text) == row.valid, "data \(row.text)")
            if row.valid { #expect(CivilDate.label(row.text) == row.label) }
        }
        for row in file.add { #expect(row.month + row.delta == row.result) }
        for row in file.today {
            #expect(Clock.today(try Date(row.instant, strategy: .iso8601)) == row.day)
        }
        for row in file.installments {
            #expect(Installments.split(row.total, into: row.count) == row.parts)
        }
        for row in file.schedules {
            #expect(Installments.isValid(firstMonth: row.month, count: row.count) == row.valid)
        }
        for row in file.dueDates { #expect(row.month.date(day: row.day) == row.result) }
        for row in file.suggestions {
            let card = Card(
                id: "c", name: "C", isDefault: true, closingDay: row.closing, dueDay: row.due,
                isArchived: false)
            #expect(card.suggestedFirstMonth(purchaseDate: row.date) == row.result)
        }
    }
}

struct SplitParity {
    struct Row: Decodable { let id: String?, person: String, value: String }
    struct Draft: Decodable { let mode: SplitDraft.Mode, rows: [Row] }
    struct File: Decodable {
        struct Resolve: Decodable {
            let mode: SplitDraft.Mode, rows: [Row], total: Int?, amounts: [Int?], owed: Int
            let own: Int?, error: String?, parts: [SplitPart]
        }
        struct Saved: Decodable { let amounts: [Int], total: Int, draft: Draft }
        let resolve: [Resolve], drafts: [Saved]
    }

    @Test func splits() throws {
        let file = try fixture("splits", as: File.self)
        for row in file.resolve {
            let draft = SplitDraft(
                mode: row.mode, rows: row.rows.map { .init(person: $0.person, value: $0.value) })
            let result = draft.resolve(total: row.total)
            #expect(result.amounts == row.amounts)
            #expect(result.owed == row.owed)
            #expect(result.own == row.own)
            #expect(result.error == row.error)
            #expect(result.parts == row.parts)
        }
        for row in file.drafts {
            let parts = row.amounts.enumerated().map {
                Receivable(id: "p\($0)", person: "P\($0)", amountCents: $1)
            }
            let draft = SplitDraft(parts: parts, total: row.total)
            #expect(draft.mode == row.draft.mode)
            #expect(draft.rows.map(\.value) == row.draft.rows.map(\.value))
            #expect(draft.rows.map(\.partID) == row.draft.rows.map(\.id))
        }
    }
}

struct FinancesParity {
    struct Input: Decodable {
        let month: Month, cards: [Card], purchases: [Purchase], monthlyExpenses: [MonthlyExpense]
        let entries: [Entry], receivables: [Receivable], limits: [SpendingLimit]
        let salary: Salary?, filters: Filters
    }
    struct Filters: Decodable {
        let query: String, status: String?, cardID: String?, includesDisabled: Bool, onlyThisMonth: Bool

        var value: CardFilters {
            var filters = CardFilters()
            filters.query = query
            filters.status = status.flatMap(PurchaseStatus.init)
            filters.cardID = cardID
            filters.includesDisabled = includesDisabled
            filters.onlyThisMonth = onlyThisMonth
            return filters
        }
    }
    struct Expected: Decodable, Equatable {
        struct Purchase: Decodable, Equatable {
            let id: String, status: String, paidInstallments: Int, remainingCents: Int
            let completionMonth: Month
        }
        struct Monthly: Decodable, Equatable { let id: String, period: String }
        struct Breakdown: Decodable, Equatable {
            let month: Month, totalCents: Int, installmentCents: Int, monthlyCents: Int, itemCount: Int
        }
        struct Line: Decodable, Equatable { let id: String, cents: Int, installment: Int? }
        struct Invoice: Decodable, Equatable {
            let cardID: String, dueDate: String?, monthCents: Int, itemCount: Int, remainingCents: Int
        }
        struct Summary: Decodable, Equatable {
            struct Gap: Decodable, Equatable { let from: String, to: String, difference: Int }
            struct Bill: Decodable, Equatable { let cardID: String, paid: Int, open: Int }
            struct Carried: Decodable, Equatable { let month: Month, open: Int }
            struct Movement: Decodable, Equatable { let id: String, own: Int }
            struct Total: Decodable, Equatable { let category: FinanceCore.Category, total: Int }
            let estimated: Int?, last: String?, gaps: [Gap], unknownOut: Int, bills: [Bill]
            let outstanding: Int, carried: [Carried], paydays: [String], afterBills: Int?
            let balances: [String]
            let movements: [Movement], byCategory: [Total], spent: Int, free: Int?, limit: Int?
        }
        struct Receivables: Decodable, Equatable {
            struct Item: Decodable, Equatable {
                let id: String, label: String, date: String, received: Int, open: Int
                let disabled: Bool, receipts: [String]
            }
            struct Person: Decodable, Equatable { let person: String, open: Int, items: [Item] }
            let open: Int, people: [Person], settled: [Item], known: [String]
        }
        struct Filtered: Decodable, Equatable {
            struct Point: Decodable, Equatable {
                let month: Month, label: String, totalCents: Int, installmentCents: Int
                let monthlyCents: Int, itemCount: Int, top: String?
            }
            struct Impact: Decodable, Equatable {
                let description: String, detail: String, cents: Int, percentage: Int, isOther: Bool
            }
            struct Drop: Decodable, Equatable { let from: Month, to: Month, cents: Int, leaving: [String] }
            struct Card: Decodable, Equatable { let id: String, cents: Int, itemCount: Int }
            struct Row: Decodable, Equatable { let month: Month, change: Int, percentage: Int? }
            let remainingCents: Int, activePurchases: Int, activeMonthlyExpenses: Int
            let reversedSorts: [String: [String]]
            let sorts: [String: [String]], monthlyExpenses: [String], timeline: [Point]
            let impacts: [Impact], rankings: [String: [String]], peak: Month?, nextDrop: Drop?
            let percentages: [Int], byCard: [Card], rows: [Row]
        }
        let filtered: Filtered, exportText: String, schedules: [String], usage: [String: Int]
        let purchases: [Purchase], monthlyExpenses: [Monthly], breakdowns: [Breakdown]
        let lineItems: [Line], invoices: [Invoice], summary: Summary, receivables: Receivables
    }
    struct File: Decodable {
        struct Scenario: Decodable { let input: Input, expected: Expected }
        let current: Month, scenarios: [Scenario]
    }

    @Test func everyScreen() throws {
        let file = try fixture("finances", as: File.self)
        #expect(file.scenarios.count >= 30)
        for (index, scenario) in file.scenarios.enumerated() {
            let input = scenario.input
            let data = Finances(
                cards: input.cards, purchases: input.purchases,
                monthlyExpenses: input.monthlyExpenses, entries: input.entries,
                receivables: input.receivables, limits: input.limits, salary: input.salary)
            let report = data.month(input.month, current: file.current)
            let actual = Expected(report, data, filters: input.filters.value)
            let expected = scenario.expected
            #expect(actual.purchases == expected.purchases, "cenário \(index)")
            #expect(actual.monthlyExpenses == expected.monthlyExpenses, "cenário \(index)")
            #expect(actual.breakdowns == expected.breakdowns, "cenário \(index)")
            #expect(actual.lineItems == expected.lineItems, "cenário \(index)")
            #expect(actual.invoices == expected.invoices, "cenário \(index)")
            #expect(actual.summary == expected.summary, "cenário \(index)")
            #expect(actual.receivables == expected.receivables, "cenário \(index)")
            #expect(actual.filtered.sorts == expected.filtered.sorts, "cenário \(index)")
            #expect(actual.filtered.reversedSorts == expected.filtered.reversedSorts, "cenário \(index)")
            #expect(actual.filtered.rankings == expected.filtered.rankings, "cenário \(index)")
            #expect(actual.filtered == expected.filtered, "cenário \(index)")
            #expect(actual.exportText == expected.exportText, "cenário \(index)")
            #expect(actual.schedules == expected.schedules, "cenário \(index)")
            #expect(actual.usage == expected.usage, "cenário \(index)")
        }
    }
}

extension FinancesParity.Expected {
    init(_ report: MonthReport, _ data: Finances, filters: CardFilters) {
        let owed = data.receivablesSummary
        let known = data.receivables.knownPeople
        exportText = MonthExport(report).text
        schedules = data.cards.map(\.scheduleLabel)
        usage = data.cardUsage
        filtered = Filtered(report, filters)
        func item(_ row: ReceivablesSummary.Item) -> Receivables.Item {
            .init(
                id: row.id, label: row.label, date: row.date, received: row.received, open: row.open,
                disabled: row.isDisabled, receipts: row.receipts.map(\.id))
        }
        let summary = report.summary
        purchases = report.purchases.map {
            .init(
                id: $0.id, status: $0.status.rawValue, paidInstallments: $0.paidInstallments,
                remainingCents: $0.remainingCents, completionMonth: $0.completionMonth)
        }
        monthlyExpenses = report.monthlyExpenses.map { .init(id: $0.id, period: $0.periodLabel) }
        breakdowns = report.breakdowns.map {
            .init(
                month: $0.month, totalCents: $0.totalCents, installmentCents: $0.installmentCents,
                monthlyCents: $0.monthlyCents, itemCount: $0.lineItems.count)
        }
        lineItems = report.breakdown.lineItems.map {
            .init(id: $0.id, cents: $0.cents, installment: $0.installment)
        }
        invoices = report.invoices.map {
            .init(
                cardID: $0.card.id, dueDate: $0.dueDate, monthCents: $0.monthCents,
                itemCount: $0.itemCount, remainingCents: $0.remainingCents)
        }
        self.summary = .init(
            estimated: summary.estimated, last: summary.last?.id,
            gaps: summary.gaps.map { .init(from: $0.from.id, to: $0.to.id, difference: $0.difference) },
            unknownOut: summary.unknownOut,
            bills: summary.bills.map { .init(cardID: $0.id, paid: $0.paid, open: $0.open) },
            outstanding: summary.outstanding,
            carried: summary.carried.map { .init(month: $0.month, open: $0.open) },
            paydays: summary.paydays, afterBills: summary.afterBills, balances: summary.balances.map(\.id),
            movements: summary.movements.map { .init(id: $0.id, own: $0.own) },
            byCategory: summary.byCategory.map { .init(category: $0.category, total: $0.total) },
            spent: summary.spent, free: summary.free, limit: summary.limit)
        receivables = .init(
            open: owed.open,
            people: owed.people.map { .init(person: $0.person, open: $0.open, items: $0.items.map(item)) },
            settled: owed.settled.map(item), known: known)
    }
}

extension FinancesParity.Expected.Filtered {
    init(_ report: MonthReport, _ filters: CardFilters) {
        let view = FilteredCards(report, filters: filters)
        let analytics = view.analytics
        remainingCents = view.remainingCents
        activePurchases = view.activePurchaseCount
        activeMonthlyExpenses = view.activeMonthlyExpenseCount
        sorts = Dictionary(
            uniqueKeysWithValues: PurchaseSort.allCases.map {
                ($0.rawValue, FilteredCards(report, filters: filters, sort: $0).purchases.map(\.id))
            })
        reversedSorts = Dictionary(
            uniqueKeysWithValues: PurchaseSort.allCases.filter { $0 != .standard }.map {
                let order = PurchaseOrder(
                    $0, month: report.month, order: $0.naturalOrder == .forward ? .reverse : .forward)
                return ($0.rawValue, FilteredCards(report, filters: filters, order: order).purchases.map(\.id))
            })
        monthlyExpenses = view.monthlyExpenses.map(\.id)
        timeline = analytics.timeline.map {
            .init(
                month: $0.month, label: $0.month.shortLabel, totalCents: $0.totalCents,
                installmentCents: $0.installmentCents, monthlyCents: $0.monthlyCents,
                itemCount: $0.itemCount, top: $0.top?.description)
        }
        impacts = analytics.impacts.map {
            .init(
                description: $0.description, detail: $0.detail, cents: $0.cents,
                percentage: $0.percentage, isOther: $0.isOther)
        }
        rankings = Dictionary(
            uniqueKeysWithValues: CardAnalytics.Ranking.allCases.map {
                ($0.rawValue, analytics.ranking(by: $0).map(\.id))
            })
        peak = analytics.peak?.month
        nextDrop = analytics.nextDrop.map {
            .init(from: $0.from, to: $0.to, cents: $0.cents, leaving: $0.leaving)
        }
        percentages = [analytics.installmentPercentage, analytics.monthlyPercentage]
        byCard = view.breakdown.byCard.map { .init(id: $0.id, cents: $0.cents, itemCount: $0.itemCount) }
        rows = analytics.rows.map {
            .init(month: $0.point.month, change: $0.change, percentage: $0.changePercentage)
        }
    }
}
