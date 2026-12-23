import FinanceCore
import SwiftUI

struct ExpensesPage: View {
    let report: MonthReport
    @Environment(AppModel.self) private var model
    @Environment(Browser.self) private var browser

    private var summary: MonthSummary { report.summary }

    var body: some View {
        let cards = Dictionary(
            (model.data?.cards ?? []).map { ($0.id, $0.name) }, uniquingKeysWith: { $1 })
        Page {
            PathPanel(report: report)
            Columns {
                DaysPanel(
                    movements: summary.movements.filter { $0.entry.kind != .payment }, search: browser.search)
                MovementsPanel(
                    title: "Pagamentos de faturas",
                    rows: summary.movements.filter { $0.entry.kind == .payment }
                        .matching(browser.search, cardNames: cards),
                    empty: browser.search.isEmpty
                        ? "Nenhuma fatura paga neste mês." : "Nada encontrado com “\(browser.search)”.")
                if browser.search.isEmpty { BalancesPanel(summary: summary) }
            } side: {
                FreePanel(report: report)
                if !summary.gaps.isEmpty { GapsPanel(summary: summary) }
                BillsPanel(report: report)
                CategoriesPanel(summary: summary)
            }
        }
    }
}

/// O caminho do dinheiro: o que há agora, o que entra, o que sai e o que sobra.
private struct PathPanel: View {
    let report: MonthReport
    @Environment(AppModel.self) private var model
    @State private var isWide = true

    private var summary: MonthSummary { report.summary }
    private var bills: Int { summary.outstanding + summary.carried.reduce(0) { $0 + $1.open } }
    private var salaries: Int { summary.paydays.count * (summary.salary?.amountCents ?? 0) }

    var body: some View {
        Panel(style: .brand) {
            Group {
                if isWide {
                    HStack(alignment: .center, spacing: 14) {
                        now
                        Operator(symbol: "plus")
                        salary
                        Operator(symbol: "minus")
                        invoices
                        Operator(symbol: "equal")
                        after
                    }
                } else {
                    Grid(alignment: .topLeading, horizontalSpacing: 24, verticalSpacing: 18) {
                        GridRow { now; salary }
                        GridRow { invoices; after }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: Bool.self) { $0.size.width > 780 } action: { isWide = $0 }
            if let estimated = summary.estimated, estimated + salaries > 0, bills > 0 {
                share(of: estimated + salaries)
            }
        }
    }

    private var now: some View {
        Step(
            title: "Saldo agora", cents: summary.estimated, isMain: true,
            caption: summary.last.map { "Informado em \(Clock.shortLabel($0.occurredAt))" }
                ?? "Informe o saldo do banco para começar",
            button: summary.last == nil ? "Informar" : "Atualizar", action: model.reportBalance)
    }

    private var salary: some View {
        let caption =
            switch summary.paydays.count {
            case 0: summary.salary == nil ? "Entra na previsão" : "Já está no saldo"
            case 1: "Cai em \(CivilDate.shortLabel(summary.paydays[0]))"
            default: "\(summary.paydays.count) salários, até \(CivilDate.shortLabel(summary.paydays.last!))"
            }
        return Step(
            title: "Salário", cents: summary.salary == nil ? nil : salaries, caption: caption,
            button: summary.salary == nil ? "Informar" : "Editar"
        ) { model.sheet = .salary(SalaryDraft(summary.salary)) }
    }

    private var invoices: some View {
        let open = summary.bills.count { $0.open > 0 }
        let late = summary.carried.reduce(0) { $0 + $1.open }
        return Step(
            title: "Faturas em aberto", cents: bills,
            caption: late > 0
                ? "\(Money.format(late)) de meses anteriores"
                : open == 0 ? "Tudo pago" : open == 1 ? "1 cartão" : "\(open) cartões")
    }

    private var after: some View {
        Step(
            title: "Após as contas", cents: summary.afterBills, isMain: true,
            caption: "Fim de \(report.month.label.lowercased())")
    }

    /// Quanto do dinheiro que existe até o fim do mês já tem destino.
    private func share(of total: Int) -> some View {
        let part = min(1, Double(bills) / Double(total))
        return VStack(alignment: .leading, spacing: 6) {
            GeometryReader { area in
                HStack(spacing: 2) {
                    Capsule().fill(.onBrand.opacity(0.35)).frame(width: max(4, area.size.width * part - 1))
                    Capsule().fill(.onBrand)
                }
            }
            .frame(height: 6)
            Text(
                bills >= total
                    ? "As faturas passam do que você tem até lá."
                    : "\(Int((part * 100).rounded()))% vai para as faturas."
            )
            .font(.callout)
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
    }
}

private struct Operator: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.callout.weight(.bold))
            .frame(width: 26, height: 26)
            .background(.onBrand.opacity(0.14), in: .circle)
            .accessibilityHidden(true)
    }
}

private struct Step: View {
    let title: String
    let cents: Int?
    var isMain = false
    let caption: String
    var button: String?
    var action: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(title).font(.callout.weight(.medium)).lineLimit(1).frame(height: 20)
                if let button {
                    Button(button, action: action)
                        .buttonStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.onBrand.opacity(0.16), in: .capsule)
                        .accessibilityLabel("\(button) \(title.lowercased())")
                }
            }
            Text(cents.map(Money.format) ?? "—")
                .font(.system(size: isMain ? 28 : 21, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
                // A mesma altura nos quatro, para os textos ficarem na mesma linha.
                .frame(height: 34, alignment: .bottom)
            Text(caption).font(.callout).lineLimit(1).minimumScaleFactor(0.8).opacity(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

/// Os lançamentos do dia a dia, separados por data.
private struct DaysPanel: View {
    let movements: [MonthSummary.Movement]
    let search: String

    var body: some View {
        let found = movements.matching(search)
        Panel {
            PanelTitle("Lançamentos do dia a dia", detail: "\(found.count)")
            if found.isEmpty {
                Text(movements.isEmpty ? "Nenhuma entrada ou saída neste mês." : "Nada encontrado com “\(search)”.")
                    .foregroundStyle(.mutedInk)
            }
            ForEach(found.byDay) { day in
                VStack(spacing: 2) {
                    HStack {
                        Text(CivilDate.dayLabel(day.day).firstUppercased)
                        Spacer()
                        Text((day.flow > 0 ? "+" : "") + Money.format(day.flow)).monospacedDigit()
                    }
                    .font(.callout)
                    .foregroundStyle(.mutedInk)
                    .padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)
                    ForEach(day.movements) { MovementRow(movement: $0) }
                }
            }
        }
    }
}

private struct MovementRow: View {
    let movement: MonthSummary.Movement
    @Environment(AppModel.self) private var model

    private var entry: Entry { movement.entry }

    var body: some View {
        Button {
            model.edit(entry)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: entry.receivableID != nil ? "person.2" : entry.category?.symbol ?? "tag")
                    .frame(width: 32, height: 32)
                    .foregroundStyle(entry.kind == .income ? .positive : .mutedInk)
                    .background(.muted, in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.description ?? "Lançamento").fontWeight(.medium).lineLimit(1)
                    PhotoLabel(detail, hasPhoto: model.withPhotos.contains(entry.id)).font(.callout).foregroundStyle(.mutedInk).lineLimit(1)
                }
                Spacer()
                Text((entry.kind == .income ? "+" : "") + Money.format(entry.flow))
                    .fontWeight(.medium)
                    .monospacedDigit()
                    .foregroundStyle(entry.kind == .income ? .positive : .ink)
            }
            .padding(.vertical, 5)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .highlightsUnderPointer()
        .modifier(EntryMenu(entry: entry))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Abre para editar")
    }

    private var detail: String {
        [
            entry.receivableID != nil ? "Recebimento" : entry.category?.rawValue,
            String(entry.occurredAt.dropFirst(11).prefix(5)),
            movement.own < entry.amountCents ? "sua parte \(Money.format(movement.own))" : nil,
        ].compactMap { $0 }.joined(separator: " · ")
    }
}

/// O menu do botão direito de um lançamento.
struct EntryMenu: ViewModifier {
    let entry: Entry
    @Environment(AppModel.self) private var model
    @State private var confirmsDelete = false
    @State private var openPhoto: PhotoItem?
    @State private var problem: String?

    private var name: String {
        switch entry.kind {
        case .payment: "Pagamento de \(Money.format(entry.amountCents))"
        case .balance: "Saldo de \(Clock.shortLabel(entry.occurredAt))"
        case .expense, .income: entry.description ?? "Lançamento"
        }
    }

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button("Editar…", systemImage: "pencil") { model.edit(entry) }
                if let photo = model.photos(of: entry.id).first {
                    Button("Ver foto", systemImage: "photo") { openPhoto = photo }
                }
                Button("Excluir…", systemImage: "trash", role: .destructive) { confirmsDelete = true }
            }
            .sheet(item: $openPhoto) { PhotoViewer(photos: model.photos(of: entry.id), first: $0.id) }
            .confirmationDialog(
                "Excluir “\(name)”?", isPresented: $confirmsDelete
            ) {
                Button("Excluir", role: .destructive) {
                    Task { problem = await model.save { try await model.service.apply(.deleteEntry(id: entry.id)) } }
                }
            } message: {
                Text("Os totais serão recalculados. Não dá para desfazer.")
            }
            .alert("Não deu para excluir", isPresented: .init(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            } message: {
                Text(problem ?? "")
            }
    }
}

extension FinanceCore.Category {
    var symbol: String {
        switch self {
        case .food: "fork.knife"
        case .groceries: "cart"
        case .transport: "car"
        case .home: "house"
        case .health: "heart"
        case .leisure: "ticket"
        case .salary: "banknote"
        case .other: "tag"
        }
    }
}

extension String {
    var firstUppercased: String { prefix(1).uppercased() + dropFirst() }
}
