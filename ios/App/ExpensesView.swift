import FinanceCore
import SwiftUI

struct ExpensesView: View {
    let report: MonthReport
    @Environment(AppModel.self) private var model

    private var summary: MonthSummary { report.summary }

    var body: some View {
        MonthSwitcher()
        balance
        FreePanel(report: report)
        afterBills
        if !summary.gaps.isEmpty { GapsPanel(summary: summary) }
        BillsPanel(report: report)
        MovementsPanel(
            title: "Lançamentos do dia a dia",
            rows: summary.movements.filter { $0.entry.kind != .payment },
            empty: "Nenhuma entrada ou saída neste mês.")
        CategoriesPanel(summary: summary)
        MovementsPanel(
            title: "Pagamentos de faturas", rows: summary.movements.filter { $0.entry.kind == .payment },
            empty: "Nenhuma fatura paga neste mês.")
        BalancesPanel(summary: summary)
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

}
