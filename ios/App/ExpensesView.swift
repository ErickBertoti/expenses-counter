import FinanceCore
import SwiftUI

struct ExpensesView: View {
    let report: MonthReport
    @Environment(AppModel.self) private var model
    @State private var showsBalances = false

    private var summary: MonthSummary { report.summary }

    var body: some View {
        MonthSwitcher()
        balance
        free
        afterBills
        if !summary.gaps.isEmpty { gaps }
        bills
        movements(
            "Lançamentos do dia a dia", summary.movements.filter { $0.entry.kind != .payment },
            empty: "Nenhuma entrada ou saída neste mês.")
        categories
        movements(
            "Pagamentos de faturas", summary.movements.filter { $0.entry.kind == .payment },
            empty: "Nenhuma fatura paga neste mês.")
        history
    }

    private var balance: some View {
        Panel(style: .brand) {
            AdaptiveRow {
                Label("Saldo estimado agora", systemImage: "wallet.bifold").font(.headline)
                Spacer()
                PanelButton(
                    title: summary.last == nil ? "Informar" : "Atualizar", onBrand: true,
                    action: model.reportBalance)
            }
            Metric(cents: summary.estimated)
            if let last = summary.last {
                Text("Informado em \(Clock.label(last.occurredAt)) · \(Money.format(last.amountCents))")
                    .font(.footnote)
                if CivilDate.days(from: last.day, to: Clock.today()) >= 3 {
                    Text("Confira se o saldo ainda bate com o banco.").font(.subheadline)
                }
            } else {
                Text("Informe o saldo do banco para começar.").font(.footnote)
            }
        }
    }

    private var free: some View {
        Panel {
            AdaptiveRow {
                Text("Livre para gastar").font(.headline)
                Spacer()
                PanelButton(
                    title: summary.limit == nil ? "Definir limite" : "Editar limite",
                    action: model.editLimit)
            }
            Metric(cents: summary.free)
                .foregroundStyle((summary.free ?? 0) < 0 ? .danger : .ink)
            Text(spentText).font(.subheadline).foregroundStyle(.mutedInk)
            if summary.unknownOut > 0 {
                Text("\(Money.format(summary.unknownOut)) em saídas não identificadas. Pode sobrar menos.")
                    .font(.subheadline)
                    .foregroundStyle(.danger)
            }
        }
    }

    private var spentText: String {
        let spent = Money.format(summary.spent)
        guard let limit = summary.limit else { return "\(spent) gastos no dia a dia" }
        let text = "\(spent) gastos de \(Money.format(limit))"
        guard let month = report.limitMonth, month != report.month else { return text }
        return "\(text) · limite definido em \(month.label.lowercased())"
    }

    private var afterBills: some View {
        Panel {
            AdaptiveRow {
                Text("Após as contas do mês").font(.headline)
                Spacer()
                PanelButton(title: "Salário") {
                    model.sheet = .salary(SalaryDraft(summary.salary))
                }
            }
            Metric(cents: summary.afterBills)
            Text("\(Money.format(summary.outstanding)) em aberto · \(report.month.label)")
                .font(.subheadline)
                .foregroundStyle(.mutedInk)
            if let salaryText { Text(salaryText).font(.subheadline) }
            ForEach(summary.carried) { row in
                Button {
                    model.month = row.month
                } label: {
                    Text("Mais \(Money.format(row.open)) em aberto de \(Text(row.month.label).underline())")
                        .font(.subheadline)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Abre \(row.month.label)")
            }
        }
    }

    private var salaryText: String? {
        guard let salary = summary.salary, let last = summary.paydays.last else { return nil }
        let amount = Money.format(salary.amountCents)
        let day = CivilDate.label(last)
        return summary.paydays.count == 1
            ? "Inclui \(amount) do salário de \(day)"
            : "Inclui \(summary.paydays.count) salários de \(amount), até \(day)"
    }

    private var gaps: some View {
        Panel(style: .notice) {
            Text("Diferenças não identificadas").font(.headline)
            ForEach(summary.gaps) { gap in
                AdaptiveRow(alignment: .firstTextBaseline) {
                    Text("\(Clock.label(gap.from.occurredAt)) até \(Clock.label(gap.to.occurredAt))")
                        .font(.subheadline)
                    Spacer()
                    Text((gap.difference > 0 ? "+" : "") + Money.format(gap.difference))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                }
            }
            Text("Registre o que faltou na data em que aconteceu para explicar a diferença.")
                .font(.footnote)
                .foregroundStyle(.mutedInk)
        }
    }

    private var bills: some View {
        Panel {
            PanelTitle("Contas a pagar")
            if summary.bills.isEmpty {
                Text("Sem contas previstas neste mês.").foregroundStyle(.mutedInk)
            }
            DividedList(items: summary.bills) { bill in
                AdaptiveRow {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(bill.invoice.card.name).fontWeight(.semibold)
                        Text(details(of: bill)).font(.subheadline).foregroundStyle(.mutedInk)
                        if bill.open > 0 {
                            Text("Falta \(Money.format(bill.open))")
                        } else {
                            Text(bill.paid > 0 ? "Quitada" : "Sem cobrança")
                                .fontWeight(.medium)
                                .foregroundStyle(.positive)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 8) {
                        Text(Money.format(bill.invoice.monthCents)).fontWeight(.semibold).monospacedDigit()
                        if bill.open > 0 {
                            PanelButton(title: "Pagar") { model.pay(bill, month: report.month) }
                                .accessibilityLabel("Registrar pagamento de \(bill.invoice.card.name)")
                        }
                    }
                }
                .padding(.vertical, 10)
            }
        }
    }

    private func details(of bill: Bill) -> String {
        let paid = "Pago \(Money.format(bill.paid))"
        return bill.invoice.dueDate.map { "Vence dia \($0.suffix(2)) · \(paid)" } ?? paid
    }

    private var categories: some View {
        Panel {
            PanelTitle("Saídas por categoria", detail: Money.format(summary.spent))
            if summary.byCategory.isEmpty {
                Text("Sem gastos do dia a dia neste mês.").foregroundStyle(.mutedInk)
            }
            ForEach(summary.byCategory) { row in
                BarRow(
                    title: row.category.rawValue, value: Money.format(row.total),
                    share: Double(row.total) / Double(max(1, summary.spent)))
            }
        }
    }

    private func movements(_ title: String, _ rows: [MonthSummary.Movement], empty: String) -> some View {
        Panel {
            PanelTitle(title, detail: "\(rows.count)")
            if rows.isEmpty { Text(empty).foregroundStyle(.mutedInk) }
            DividedList(items: rows) { row in
                EditableRow {
                    model.edit(row.entry)
                } content: {
                    MovementLabel(movement: row, cardNames: cardNames)
                }
            }
        }
    }

    private var cardNames: [String: String] {
        Dictionary((model.data?.cards ?? []).map { ($0.id, $0.name) }, uniquingKeysWith: { $1 })
    }

    private var history: some View {
        Panel {
            DisclosureGroup(isExpanded: $showsBalances) {
                DividedList(items: summary.balances) { entry in
                    EditableRow {
                        model.edit(entry)
                    } content: {
                        Text(Clock.label(entry.occurredAt))
                        Spacer()
                        Text(Money.format(entry.amountCents)).fontWeight(.semibold).monospacedDigit()
                    }
                }
                .padding(.top, 8)
            } label: {
                Text("Histórico de saldos (\(summary.balances.count))").font(.headline)
            }
        }
    }
}

private struct MovementLabel: View {
    let movement: MonthSummary.Movement
    let cardNames: [String: String]

    private var entry: Entry { movement.entry }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.description ?? entry.cardID.flatMap { cardNames[$0] } ?? "Cartão")
                .fontWeight(.medium)
            Text("\(Clock.shortLabel(entry.occurredAt)) · \(kind)")
                .font(.caption)
                .foregroundStyle(.mutedInk)
            if movement.own < entry.amountCents {
                Text("Sua parte: \(Money.format(movement.own))").font(.caption)
            }
        }
        .multilineTextAlignment(.leading)
        Spacer()
        Text((entry.kind == .income ? "+" : "") + Money.format(entry.flow))
            .fontWeight(.medium)
            .monospacedDigit()
            .foregroundStyle(entry.kind == .income ? .positive : .ink)
    }

    private var kind: String {
        entry.receivableID != nil
            ? "Recebimento" : entry.category?.rawValue ?? entry.invoiceMonth?.label ?? ""
    }
}
