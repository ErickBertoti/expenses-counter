import FinanceCore
import SwiftUI

struct CardsView: View {
    private enum Section: String, CaseIterable { case purchases = "Compras", monthly = "Mensalidades" }

    let report: MonthReport
    @Environment(AppModel.self) private var model
    @State private var section = Section.purchases
    @State private var query = ""
    @State private var cardID: String?
    @State private var showsDisabled = false
    @State private var problem: String?

    var body: some View {
        MonthSwitcher()
        Panel(style: .brand) {
            Label("Total do mês", systemImage: "creditcard").font(.headline)
            Metric(cents: report.breakdown.totalCents)
            Text(
                "\(Money.format(report.breakdown.installmentCents)) em parcelas · "
                    + "\(Money.format(report.breakdown.monthlyCents)) em mensalidades"
            )
            .font(.footnote)
        }
        if !report.invoices.isEmpty { invoices }
        filters
        if let problem { Text(problem).foregroundStyle(.danger) }
        switch section {
        case .purchases: purchases
        case .monthly: monthlyExpenses
        }
    }

    private var invoices: some View {
        Panel {
            PanelTitle("Fatura por cartão")
            DividedList(items: report.invoices) { invoice in
                Button {
                    cardID = cardID == invoice.id ? nil : invoice.id
                } label: {
                    HStack {
                        Image(systemName: cardID == invoice.id ? "checkmark.circle.fill" : "creditcard")
                            .foregroundStyle(cardID == invoice.id ? .brand : .mutedInk)
                            .frame(width: 26)
                        AdaptiveRow {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(invoice.card.name).fontWeight(.medium)
                                    if invoice.card.isArchived { Tag(text: "Arquivado") }
                                }
                                Text(details(of: invoice)).font(.caption).foregroundStyle(.mutedInk)
                            }
                            Spacer()
                            Text(Money.format(invoice.monthCents))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                        }
                    }
                    .padding(.vertical, 10)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(cardID == invoice.id ? .isSelected : [])
                .accessibilityHint("Mostra só este cartão")
            }
        }
    }

    private func details(of invoice: Invoice) -> String {
        var parts = [invoice.itemCount == 1 ? "1 item" : "\(invoice.itemCount) itens"]
        if let date = invoice.dueDate { parts.append("vence \(CivilDate.shortLabel(date))") }
        parts.append("falta \(Money.format(invoice.remainingCents)) em parcelas")
        return parts.joined(separator: " · ")
    }

    private var filters: some View {
        VStack(spacing: 12) {
            Picker("Mostrar", selection: $section) {
                ForEach(Section.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.mutedInk)
                TextField("Buscar por descrição", text: $query)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button("Limpar busca", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.mutedInk)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(.panel, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.line) }
            Toggle("Mostrar desativadas", isOn: $showsDisabled).font(.subheadline)
        }
    }

    private func matches(_ description: String, card: String, isDisabled: Bool) -> Bool {
        (showsDisabled || !isDisabled) && (cardID == nil || cardID == card)
            && (query.isEmpty || description.localizedStandardContains(query))
    }

    @ViewBuilder private var purchases: some View {
        let rows = report.purchases.filter {
            matches($0.purchase.description, card: $0.purchase.cardID, isDisabled: $0.purchase.isDisabled)
        }
        if rows.isEmpty {
            ContentUnavailableView(
                "Nenhuma compra encontrada", systemImage: "creditcard",
                description: Text("Ajuste os filtros ou cadastre uma compra."))
        }
        ForEach(rows) { row in
            PurchasePanel(row: row, month: report.month) {
                model.edit(row.purchase)
            } toggle: {
                change { try await model.service.setPurchase(row.id, disabled: !row.purchase.isDisabled) }
            }
        }
    }

    @ViewBuilder private var monthlyExpenses: some View {
        let rows = report.monthlyExpenses.filter {
            matches($0.description, card: $0.cardID, isDisabled: $0.isDisabled)
        }
        if rows.isEmpty {
            ContentUnavailableView(
                "Nenhuma mensalidade encontrada", systemImage: "calendar",
                description: Text("Cadastre academia, assinatura ou outro custo que se repete."))
        }
        ForEach(rows) { expense in
            Panel {
                AdaptiveRow(alignment: .firstTextBaseline) {
                    Text(expense.description).font(.headline)
                    Spacer()
                    Text(Money.format(expense.amountCents)).fontWeight(.semibold).monospacedDigit()
                }
                Text(
                    "\(model.data?.cards.first { $0.id == expense.cardID }?.name ?? "Cartão") · "
                        + expense.periodLabel
                )
                .font(.subheadline)
                .foregroundStyle(.mutedInk)
                if let notes = expense.notes { Text(notes).font(.subheadline) }
                RecordActions(isDisabled: expense.isDisabled) {
                    model.sheet = .monthlyExpense(MonthlyExpenseDraft(editing: expense))
                } toggle: {
                    change {
                        try await model.service.setMonthlyExpense(
                            expense.id, disabled: !expense.isDisabled)
                    }
                }
            }
            .opacity(expense.isDisabled ? 0.7 : 1)
        }
    }

    private func change(_ write: @escaping () async throws -> Void) {
        Task { problem = await model.save(write) }
    }
}

private struct PurchasePanel: View {
    let row: PurchaseProgress
    let month: Month
    let edit: () -> Void
    let toggle: () -> Void

    var body: some View {
        let purchase = row.purchase
        Panel {
            AdaptiveRow(alignment: .firstTextBaseline) {
                Text(purchase.description).font(.headline)
                Spacer()
                Tag(text: status.text, color: status.color)
            }
            AdaptiveRow(alignment: .top) {
                figure(
                    "Parcela em \(month.name.lowercased())",
                    row.installment(in: month).map(Money.format) ?? "Sem parcela")
                Spacer()
                figure("Saldo restante", Money.format(row.remainingCents))
            }
            ProgressView(value: Double(row.paidInstallments), total: Double(purchase.installmentCount))
                .tint(.chart)
                .accessibilityHidden(true)
            Text(
                "\(row.paidInstallments) de \(purchase.installmentCount) pagas · \(row.cardName) · "
                    + "\(row.status == .completed ? "terminou" : "termina") em "
                    + row.completionMonth.label.lowercased()
            )
            .font(.caption)
            .foregroundStyle(.mutedInk)
            if let notes = purchase.notes { Text(notes).font(.subheadline) }
            RecordActions(isDisabled: purchase.isDisabled, edit: edit, toggle: toggle)
        }
        .opacity(purchase.isDisabled ? 0.7 : 1)
    }

    private var status: (text: String, color: Color) {
        switch row.status {
        case .active: ("Em andamento", .positive)
        case .completed: ("Concluída", .mutedInk)
        case .disabled: ("Desativada", .mutedInk)
        }
    }

    private func figure(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.mutedInk)
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

private struct RecordActions: View {
    let isDisabled: Bool
    let edit: () -> Void
    let toggle: () -> Void

    var body: some View {
        HStack {
            PanelButton(title: "Editar", action: edit)
            PanelButton(title: isDisabled ? "Reativar" : "Desativar", action: toggle)
        }
    }
}
