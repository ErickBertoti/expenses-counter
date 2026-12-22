import FinanceCore
import SwiftUI

struct CardsView: View {
    private enum Section: String, CaseIterable {
        case purchases = "Compras", summary = "Resumo", monthly = "Mensais"
    }

    let report: MonthReport
    @Environment(AppModel.self) private var model
    @State private var section = Section.purchases
    @State private var filters = CardFilters()
    @State private var sort = PurchaseSort.standard
    @State private var showsFilters = false
    @State private var problem: String?

    var body: some View {
        let view = FilteredCards(report, filters: filters, sort: sort)
        MonthSwitcher()
        Panel(style: .brand) {
            Label(filters.isActive ? "Total do mês, com filtros" : "Total do mês", systemImage: "creditcard")
                .font(.headline)
            Metric(cents: view.breakdown.totalCents)
            Text(
                "\(Money.format(view.breakdown.installmentCents)) em parcelas · "
                    + "\(Money.format(view.breakdown.monthlyCents)) em mensalidades"
            )
            .font(.footnote)
        }
        invoices
        Picker("Mostrar", selection: $section) {
            ForEach(Section.allCases, id: \.self) { Text($0.rawValue) }
        }
        .pickerStyle(.segmented)
        search
        if filters.isActive { activeFilters }
        if let problem { Text(problem).foregroundStyle(.danger) }
        switch section {
        case .purchases: purchases(view)
        case .summary: SummaryView(view: view, report: report)
        case .monthly: monthlyExpenses(view)
        }
    }

    private var invoices: some View {
        Panel {
            HStack {
                Text("Fatura por cartão").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                NavigationLink("Gerenciar") { CardsManager() }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.brand)
            }
            DividedList(items: report.invoices) { invoice in
                Button {
                    filters.cardID = filters.cardID == invoice.id ? nil : invoice.id
                } label: {
                    HStack {
                        Image(systemName: filters.cardID == invoice.id ? "checkmark.circle.fill" : "creditcard")
                            .foregroundStyle(filters.cardID == invoice.id ? .brand : .mutedInk)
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
                .accessibilityAddTraits(filters.cardID == invoice.id ? .isSelected : [])
                .accessibilityHint("Mostra só este cartão")
            }
        }
    }

    private func details(of invoice: Invoice) -> String {
        [
            invoice.itemCount == 0
                ? "Nada neste mês" : invoice.itemCount == 1 ? "1 item" : "\(invoice.itemCount) itens",
            invoice.dueDate.map { "vence \(CivilDate.shortLabel($0))" },
            invoice.remainingCents > 0 ? "falta \(Money.format(invoice.remainingCents)) em parcelas" : nil,
        ].compactMap { $0 }.joined(separator: " · ")
    }

    private var search: some View {
        HStack(spacing: 10) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.mutedInk)
                TextField("Buscar por descrição", text: $filters.query)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !filters.query.isEmpty {
                    Button("Limpar busca", systemImage: "xmark.circle.fill") { filters.query = "" }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.mutedInk)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(.panel, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.line) }
            Button {
                showsFilters = true
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .frame(width: 44, height: 44)
                    .background(.panel, in: .rect(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.line) }
            }
            .accessibilityLabel("Filtros e ordem")
        }
        .sheet(isPresented: $showsFilters) {
            FiltersSheet(
                filters: $filters, sort: $sort, cards: model.data?.cards ?? [], month: report.month)
        }
    }

    private var activeFilters: some View {
        HStack {
            Text(filterLabels.joined(separator: " · ")).font(.footnote).foregroundStyle(.mutedInk)
            Spacer()
            Button("Limpar") { filters = CardFilters() }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.brand)
        }
    }

    private var filterLabels: [String] {
        [
            filters.query.isEmpty ? nil : "“\(filters.query)”",
            filters.status.map(FiltersSheet.label),
            filters.cardID.flatMap { id in model.data?.cards.first { $0.id == id }?.name },
            filters.onlyThisMonth ? "só \(report.month.name.lowercased())" : nil,
            filters.includesDisabled ? "com desativadas" : nil,
        ].compactMap { $0 }
    }

    private func listTotal(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.mutedInk)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func purchases(_ view: FilteredCards) -> some View {
        let rows = view.purchases
        if rows.isEmpty {
            ContentUnavailableView(
                "Nenhuma compra encontrada", systemImage: "creditcard",
                description: Text("Ajuste os filtros ou cadastre uma compra."))
        }
        if !rows.isEmpty {
            listTotal(
                [
                    view.remainingCents > 0
                        ? "Falta \(Money.format(view.remainingCents))" : "Nada a pagar nestas compras",
                    view.activePurchaseCount == 0
                        ? nil
                        : "\(view.activePurchaseCount) \(view.activePurchaseCount == 1 ? "compra" : "compras") em andamento",
                ].compactMap { $0 }.joined(separator: " · "))
        }
        ForEach(rows) { row in
            PurchasePanel(row: row, month: report.month) {
                model.edit(row.purchase)
            } toggle: {
                change { try await model.service.setPurchase(row.id, disabled: !row.purchase.isDisabled) }
            }
        }
    }

    @ViewBuilder private func monthlyExpenses(_ view: FilteredCards) -> some View {
        let rows = view.monthlyExpenses
        let count = view.activeMonthlyExpenseCount
        if rows.isEmpty {
            ContentUnavailableView(
                "Nenhuma mensalidade encontrada", systemImage: "calendar",
                description: Text("Cadastre academia, assinatura ou outro custo que se repete."))
        }
        let disabled = rows.count - count
        if !rows.isEmpty {
            // Como no site, a que já terminou conta. Só as desativadas ficam à parte.
            listTotal(
                [
                    count == 0 ? nil : count == 1 ? "1 mensalidade" : "\(count) mensalidades",
                    disabled == 0 ? nil : disabled == 1 ? "1 desativada" : "\(disabled) desativadas",
                ].compactMap { $0 }.joined(separator: " · "))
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
    @Environment(\.dynamicTypeSize) private var size
    @State private var showsDetails = false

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
            AdaptiveRow {
                RecordActions(isDisabled: purchase.isDisabled, edit: edit, toggle: toggle)
                Spacer()
                DetailsButton(label: "Detalhes de \(purchase.description)", isOpen: $showsDetails)
            }
            if showsDetails {
                Rectangle().fill(.line).frame(height: 1)
                detail("Valor total", Money.format(purchase.totalCents))
                detail("Data da compra", CivilDate.label(purchase.purchaseDate))
                detail("1ª parcela", purchase.firstMonth.label)
            }
        }
        .opacity(purchase.isDisabled ? 0.7 : 1)
    }

    private func detail(_ label: String, _ value: String) -> some View {
        AdaptiveRow {
            Text(label).foregroundStyle(.mutedInk)
            // Empilhados, o valor fica logo abaixo do seu nome.
            if !size.isAccessibilitySize { Spacer() }
            Text(value).monospacedDigit()
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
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

/// Status, cartão, ordem e o que entra nos totais.
private struct FiltersSheet: View {
    @Binding var filters: CardFilters
    @Binding var sort: PurchaseSort
    let cards: [Card]
    let month: Month
    @Environment(\.dismiss) private var dismiss

    static func label(_ status: PurchaseStatus) -> String {
        switch status {
        case .active: "Em andamento"
        case .completed: "Concluídas"
        case .disabled: "Desativadas"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Status", selection: $filters.status) {
                        Text("Ativas e concluídas").tag(PurchaseStatus?.none)
                        ForEach([PurchaseStatus.active, .completed, .disabled], id: \.self) {
                            Text(Self.label($0)).tag(Optional($0))
                        }
                    }
                    Picker("Cartão", selection: $filters.cardID) {
                        Text("Todos").tag(String?.none)
                        ForEach(cards) { card in
                            Text(card.isArchived ? "\(card.name) (arquivado)" : card.name)
                                .tag(Optional(card.id))
                        }
                    }
                    Picker("Ordenar compras", selection: $sort) {
                        ForEach(PurchaseSort.allCases) { Text($0.label) }
                    }
                }
                .listRowBackground(Color.panel)
                Section {
                    Toggle("Só o que cai em \(month.name.lowercased())", isOn: $filters.onlyThisMonth)
                    Toggle("Incluir desativadas nos totais", isOn: $filters.includesDisabled)
                } footer: {
                    Text("Incluir as desativadas mostra e soma os valores delas, sem reativar nada.")
                        .foregroundStyle(.mutedInk)
                }
                .listRowBackground(Color.panel)
                Section {
                    Button("Limpar filtros") {
                        filters = CardFilters()
                        sort = .standard
                    }
                    .foregroundStyle(.brand)
                    .disabled(!filters.isActive && sort == .standard)
                }
                .listRowBackground(Color.panel)
            }
            .tint(.brand)
            .foregroundStyle(.ink)
            .scrollContentBackground(.hidden)
            .background(.page)
            .navigationTitle("Filtros")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Pronto") { dismiss() }.fontWeight(.semibold) }
        }
        .presentationDetents([.medium, .large])
    }
}
