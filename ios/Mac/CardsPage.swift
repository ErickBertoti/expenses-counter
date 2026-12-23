import FinanceCore
import SwiftUI

struct CardsPage: View {
    private enum Section: String, CaseIterable {
        case purchases = "Compras", monthly = "Mensais", summary = "Resumo"
    }

    let report: MonthReport
    @Environment(AppModel.self) private var model
    @Environment(Browser.self) private var browser
    @State private var section = Section.purchases
    @State private var order: [ColumnOrder] = []
    @State private var selection: PurchaseProgress.ID?
    @State private var problem: String?
    /// A largura decide o que cabe. `ViewThatFits` entrava em laço com os botões do sistema.
    @State private var width: CGFloat = 900

    var body: some View {
        let view = FilteredCards(
            report, filters: browser.filters,
            order: PurchaseOrder(order.first?.sort ?? .standard, month: report.month, order: order.first?.order))
        Group {
            if section == .purchases {
                // A tabela tem a rolagem dela, então o alto da página fica parado.
                VStack(spacing: 16) {
                    top(view)
                    PurchasesTable(
                        rows: view.purchases, month: report.month, order: $order, selection: $selection,
                        change: change)
                }
                .padding(20)
            } else {
                Page {
                    top(view)
                    if section == .monthly { monthly(view) } else { summary(view) }
                }
            }
        }
        // Sem um ideal largo, o painel de detalhes guarda a sobra da janela mesmo fechado.
        .frame(minWidth: 380, idealWidth: 2000, maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { min($0.size.width, Page<EmptyView>.maxWidth) - 40 } action: { width = $0 }
        .inspector(isPresented: .init(get: { selected(in: view) != nil }, set: { if !$0 { selection = nil } })) {
            if let row = selected(in: view) {
                PurchaseDetails(row: row, month: report.month, change: change) { selection = nil }
                    .inspectorColumnWidth(min: 250, ideal: 280, max: 340)
            }
        }
        .onChange(of: section) { selection = nil }
        .alert("Não deu para salvar", isPresented: .init(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
        } message: {
            Text(problem ?? "")
        }
    }

    private func selected(in view: FilteredCards) -> PurchaseProgress? {
        section == .purchases ? view.purchases.first { $0.id == selection } : nil
    }

    @ViewBuilder private func top(_ view: FilteredCards) -> some View {
        if section == .purchases { LoadProblemNotice() }
        HStack(spacing: 16) {
            ScrollViewReader { scroll in
                ScrollView(.horizontal) { CardStrip(report: report) }
                    .scrollIndicators(.never)
                    .onChange(of: browser.filters.cardID, initial: true) { _, card in
                        withAnimation { scroll.scrollTo(card, anchor: .center) }
                    }
            }
            // O Resumo já tem o gráfico grande.
            if section != .summary, CardStrip.width(for: report) + 306 <= width {
                MiniTimeline(analytics: view.analytics, focus: report.month).frame(width: 290)
            }
        }
        .frame(height: 124)
        controls(view)
    }

    private func controls(_ view: FilteredCards) -> some View {
        let isCompact = width < (browser.filters.isActive ? 860 : 770)
        return HStack(spacing: 12) {
            Picker("Mostrar", selection: $section) {
                ForEach(Section.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            if !isCompact {
                Text(totals(view)).font(.callout).foregroundStyle(.mutedInk).fixedSize()
            }
            Spacer(minLength: 0)
            if browser.filters.isActive {
                Button(isCompact ? "Limpar" : "Limpar filtros") { clearFilters() }.buttonStyle(.link).fixedSize()
            }
            if isCompact {
                FiltersMenu(month: report.month, order: $order, clear: clearFilters).labelStyle(.iconOnly)
            } else {
                FiltersMenu(month: report.month, order: $order, clear: clearFilters)
            }
            NavigationLink(value: Browser.Subpage.cardsManager) {
                if isCompact {
                    Label("Gerenciar cartões", systemImage: "creditcard.and.123").labelStyle(.iconOnly)
                } else {
                    Text("Gerenciar cartões").fixedSize()
                }
            }
            .help("Gerenciar cartões")
        }
    }

    private func clearFilters() {
        browser.search = ""
        browser.filters = CardFilters()
        browser.place = .cards
    }

    private func totals(_ view: FilteredCards) -> String {
        switch section {
        case .purchases:
            guard !view.purchases.isEmpty else { return "" }
            let left = view.remainingCents > 0 ? "Falta \(Money.format(view.remainingCents))" : "Nada a pagar"
            let count = view.activePurchaseCount
            return count == 0 ? left : "\(left) · \(count) em andamento"
        case .monthly:
            let count = view.activeMonthlyExpenseCount
            return count == 1 ? "1 mensalidade" : "\(count) mensalidades"
        case .summary: return ""
        }
    }

    @ViewBuilder private func monthly(_ view: FilteredCards) -> some View {
        if view.monthlyExpenses.isEmpty {
            ContentUnavailableView(
                "Nenhuma mensalidade encontrada", systemImage: "calendar",
                description: Text("Cadastre academia, assinatura ou outro custo que se repete."))
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 16, alignment: .top)], spacing: 16) {
            ForEach(view.monthlyExpenses) { MonthlyExpensePanel(expense: $0, change: change) }
        }
    }

    @ViewBuilder private func summary(_ view: FilteredCards) -> some View {
        TimelinePanel(timeline: view.analytics.timeline, focus: report.month, current: report.current) {
            model.month = $0
        }
        Columns {
            ImpactsPanel(view: view, report: report)
            RankingsPanel(analytics: view.analytics)
            MonthsPanel(view: view, report: report)
        } side: {
            CompositionPanel(view: view, report: report)
            InsightsPanel(analytics: view.analytics)
            if view.breakdown.byCard.count > 1 { CardTotalsPanel(view: view) }
            ExportPanel(export: MonthExport(report))
        }
    }

    private func change(_ write: @escaping () async throws -> Void) {
        Task { problem = await model.save(write) }
    }
}

/// A coluna que ordena a tabela. Quem ordena de verdade é `PurchaseOrder`, que conhece o mês.
struct ColumnOrder: SortComparator, Hashable {
    let sort: PurchaseSort
    var order: SortOrder

    init(_ sort: PurchaseSort) {
        self.sort = sort
        order = sort.naturalOrder
    }

    func compare(_ left: PurchaseProgress, _ right: PurchaseProgress) -> ComparisonResult { .orderedSame }
}

/// O total do mês e um cartão ao lado do outro. Clicar em um mostra só ele.
private struct CardStrip: View {
    let report: MonthReport

    static func width(for report: MonthReport) -> CGFloat {
        CGFloat(report.summary.bills.count + 1) * (CardTile.width + 12) - 12
    }

    @Environment(Browser.self) private var browser

    var body: some View {
        HStack(spacing: 12) {
            CardTile(
                name: "Total do mês", symbol: "sum", cents: report.breakdown.totalCents,
                detail: "\(Money.format(report.breakdown.monthlyCents)) em mensalidades",
                isSelected: browser.filters.cardID == nil
            ) { browser.place = .cards }
            ForEach(report.summary.bills) { bill in
                let isSelected = browser.filters.cardID == bill.id
                CardTile(
                    name: bill.invoice.card.name, symbol: "creditcard", cents: bill.invoice.monthCents,
                    detail: detail(of: bill), isSelected: isSelected
                ) { browser.place = isSelected ? .cards : .card(bill.id) }
                .id(Optional(bill.id))
            }
        }
    }

    private func detail(of bill: Bill) -> String {
        if bill.invoice.monthCents == 0 { return "Nada neste mês" }
        if bill.open == 0 { return "Fatura paga" }
        let due =
            bill.invoice.dueDate.map {
                "\($0 < Clock.today() ? "Venceu" : "Vence") \(CivilDate.shortLabel($0))"
            } ?? "Em aberto"
        return bill.paid > 0 ? "\(due) · falta \(Money.format(bill.open))" : due
    }
}

private struct CardTile: View {
    static let width: CGFloat = 196

    let name: String
    let symbol: String
    let cents: Int
    let detail: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(name).fontWeight(.medium).lineLimit(1)
                    Spacer(minLength: 8)
                    Image(systemName: symbol).opacity(0.7)
                }
                Spacer(minLength: 0)
                Text(Money.format(cents)).font(.title2.weight(.semibold)).monospacedDigit().lineLimit(1)
                Text(detail).font(.callout).lineLimit(1).opacity(0.8)
            }
            .padding(14)
            // A proporção de um cartão de verdade.
            .frame(width: Self.width, height: 124)
            .foregroundStyle(isSelected ? .onBrand : .ink)
            .background(isSelected ? .brand : .panel, in: .rect(cornerRadius: 14))
            .overlay {
                if !isSelected { RoundedRectangle(cornerRadius: 14).strokeBorder(.line) }
            }
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint("Mostra só este cartão")
    }
}

/// Status e o que entra nos totais.
private struct FiltersMenu: View {
    let month: Month
    @Binding var order: [ColumnOrder]
    let clear: () -> Void
    @Environment(Browser.self) private var browser

    var body: some View {
        @Bindable var browser = browser
        Menu {
            Picker("Status", selection: $browser.filters.status) {
                Text("Ativas e concluídas").tag(PurchaseStatus?.none)
                ForEach([PurchaseStatus.active, .completed, .disabled], id: \.self) {
                    Text(FiltersSheet.label($0)).tag(Optional($0))
                }
            }
            .pickerStyle(.inline)
            Divider()
            Toggle("Só o que cai em \(month.name.lowercased())", isOn: $browser.filters.onlyThisMonth)
            Toggle("Incluir desativadas nos totais", isOn: $browser.filters.includesDisabled)
            Divider()
            Button("Voltar à ordem padrão") { order = [] }.disabled(order.isEmpty)
            Button("Limpar filtros", action: clear).disabled(!browser.filters.isActive)
        } label: {
            Label("Filtros", systemImage: "line.3.horizontal.decrease")
        }
        .fixedSize()
        .help("Filtros")
    }
}
