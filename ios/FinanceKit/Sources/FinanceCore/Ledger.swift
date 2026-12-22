import Foundation

public struct Reconciliation: Sendable {
    public struct Interval: Hashable, Identifiable, Sendable {
        public let from: Entry
        public let to: Entry
        public let difference: Int
        public var id: String { to.id }
    }

    public private(set) var estimated: Int?
    public private(set) var last: Entry?
    public private(set) var intervals: [Interval] = []
    public let ordered: [Entry]

    /// Parte do último saldo informado e soma só o que veio depois.
    public init(_ entries: [Entry]) {
        // No mesmo horário: o que já estava no saldo, o saldo e depois o resto.
        func rank(_ entry: Entry) -> Int { entry.kind == .balance ? 1 : entry.included ? 0 : 2 }
        ordered = entries
            .map { (entry: $0, time: Clock.normalize($0.occurredAt)) }
            .stableSorted { left, right in
                left.time == right.time
                    ? order(rank(left.entry), rank(right.entry)) : order(left.time, right.time)
            }
            .map(\.entry)
        for entry in ordered {
            if entry.kind == .balance {
                if let last, let estimated {
                    intervals.append(
                        Interval(from: last, to: entry, difference: entry.amountCents - estimated))
                }
                estimated = entry.amountCents
                last = entry
            } else if let current = estimated {
                estimated = current + entry.flow
            }
        }
    }
}

/// Uma fatura com o que já foi pago e o que falta.
public struct Bill: Hashable, Identifiable, Sendable {
    public let invoice: Invoice
    public let paid: Int
    public let open: Int
    public var id: String { invoice.id }

    static func settle(_ invoices: [Invoice], with entries: [Entry], in month: Month) -> [Bill] {
        let payments = entries.filter { $0.kind == .payment && $0.invoiceMonth == month }
        return invoices.map { invoice in
            let matching = payments.filter { $0.cardID == invoice.card.id }
            let paid = matching.reduce(0) { $0 + $1.amountCents }
            let open = matching.contains(where: \.settles) ? 0 : max(0, invoice.monthCents - paid)
            return Bill(invoice: invoice, paid: paid, open: open)
        }
    }
}

public struct MonthSummary: Sendable {
    public struct Movement: Hashable, Identifiable, Sendable {
        public let entry: Entry
        /// Sem a parte que outras pessoas devem.
        public let own: Int
        public var id: String { entry.id }
    }
    public struct CategoryTotal: Hashable, Identifiable, Sendable {
        public let category: Category
        public let total: Int
        public var id: Category { category }
    }
    public struct Carried: Hashable, Identifiable, Sendable {
        public let month: Month
        public let open: Int
        public var id: Month { month }
    }

    public let month: Month
    /// Saldo estimado agora. Não muda com o mês escolhido.
    public let estimated: Int?
    public let last: Entry?
    public let gaps: [Reconciliation.Interval]
    public let unknownOut: Int
    public let bills: [Bill]
    public let outstanding: Int
    /// Contas em aberto de meses anteriores, desde o primeiro saldo informado.
    public let carried: [Carried]
    public let salary: Salary?
    /// Os dias de pagamento cujo salário entra em `afterBills`.
    public let paydays: [String]
    public let afterBills: Int?
    public let balances: [Entry]
    public let movements: [Movement]
    public let byCategory: [CategoryTotal]
    public let spent: Int
    public let limit: Int?
    public let free: Int?

    public init(
        entries: [Entry], month: Month, limit: Int?, invoices: [Invoice],
        earlier: [(month: Month, invoices: [Invoice])], shared: [String: Int], salary: Salary?
    ) {
        let reconciliation = Reconciliation(entries)
        self.month = month
        self.limit = limit
        estimated = reconciliation.estimated
        last = reconciliation.last
        balances = reconciliation.ordered.filter { $0.kind == .balance }.reversed()

        let prefix = month.description
        let movements = reconciliation.ordered
            .filter { $0.kind != .balance && $0.occurredAt.hasPrefix(prefix) }
            .map { Movement(entry: $0, own: $0.amountCents - (shared[$0.id] ?? 0)) }
        self.movements = movements.reversed()
        byCategory = Category.allCases
            .map { category in
                CategoryTotal(
                    category: category,
                    total: movements.reduce(0) {
                        $1.entry.kind == .expense && $1.entry.category == category ? $0 + $1.own : $0
                    })
            }
            .filter { $0.total != 0 }
            .stableSorted { order($1.total, $0.total) }
        spent = byCategory.reduce(0) { $0 + $1.total }
        free = limit.map { [spent] in $0 - spent }

        bills = Bill.settle(invoices, with: entries, in: month)
        outstanding = bills.reduce(0) { $0 + $1.open }
        let trackedSince = balances.last.flatMap { Month($0.day) }
        carried = earlier
            .filter { row in row.month < month && (trackedSince.map { row.month >= $0 } ?? false) }
            .map { row in
                Carried(
                    month: row.month,
                    open: Bill.settle(row.invoices, with: entries, in: row.month)
                        .reduce(0) { $0 + $1.open })
            }
            .filter { $0.open != 0 }
            .sorted { $0.month < $1.month }
        let pending = outstanding + carried.reduce(0) { $0 + $1.open }
        self.salary = salary
        paydays =
            salary?.pendingPaydays(since: last, through: month, entries: reconciliation.ordered) ?? []
        let expected = paydays.count * (salary?.amountCents ?? 0)
        afterBills = estimated.map { $0 + expected - pending }

        gaps = reconciliation.intervals.filter {
            $0.difference != 0 && $0.to.occurredAt.hasPrefix(prefix)
        }
        unknownOut = gaps.reduce(0) { $0 - min(0, $1.difference) }
    }
}
