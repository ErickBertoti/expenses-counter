import Charts
import FinanceCore
import SwiftUI

// A simulação de uma compra ou mensalidade, no iPhone e no Mac. Nada daqui é salvo.

extension SimulationDraft.Kind {
    var name: String { self == .purchase ? "a compra" : "a mensalidade" }
}

/// O que se digita. Fica dentro de um formulário.
struct SimulationFields: View {
    @Binding var draft: SimulationDraft
    let cards: [Card]
    var focusesAmount = true

    var body: some View {
        Section {
            Picker("O que simular", selection: $draft.kind) {
                Text("Compra").tag(SimulationDraft.Kind.purchase)
                Text("Mensalidade").tag(SimulationDraft.Kind.monthly)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            AmountField(
                title: draft.kind == .purchase ? "Valor total (R$)" : "Valor mensal (R$)", text: $draft.amount,
                focusesOnOpen: focusesAmount)
            if draft.kind == .purchase { InstallmentsField(count: $draft.installmentCount) }
            Picker("Cartão", selection: $draft.cardID) {
                ForEach(cards) { Text($0.name).tag($0.id) }
            }
            .tint(.mutedInk)
        }
        Section {
            switch draft.kind {
            case .purchase: purchase
            case .monthly: monthly
            }
            TextField("Descrição (opcional)", text: $draft.description)
        }
    }

    @ViewBuilder private var purchase: some View {
        DayField(title: "Data da compra", day: draft.purchaseDate) { draft.purchaseDate = $0 }
        MonthField(title: "1ª parcela", month: $draft.firstMonth)
        if let month = draft.purchase.suggestedMonth, month != draft.firstMonth {
            Button("Usar \(month.label.lowercased()), pelo fechamento do cartão") { draft.useSuggestion() }
                .formActionStyle()
                .font(.minor)
                .foregroundStyle(.brand)
        }
    }

    @ViewBuilder private var monthly: some View {
        MonthField(title: "Mês inicial", month: $draft.startMonth)
        EndMonthField(start: draft.startMonth, end: $draft.endMonth)
    }
}

/// O efeito nos totais, do resumo ao mês a mês.
struct SimulationPanels: View {
    let simulation: Simulation
    @Binding var installmentCount: Int
    /// Em uma janela larga, o mês a mês fica ao lado do resto.
    var isWide = false
    /// Vazio acompanha o primeiro mês da simulação.
    @State private var chosen: Month?

    private var month: Month {
        // Com menos parcelas, o mês escolhido pode sair do gráfico.
        if let chosen, simulation.months.contains(where: { $0.month == chosen }) { return chosen }
        return max(simulation.first, simulation.months[0].month)
    }
    private var focus: Binding<Month> { Binding(get: { month }, set: { chosen = $0 }) }

    var body: some View {
        let layout =
            isWide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
        layout {
            VStack(spacing: 16) {
                SimulationSummary(simulation: simulation)
                if let shortfall = simulation.shortfall {
                    ShortfallNotice(shortfall: shortfall, kind: simulation.kind)
                }
                EffectPanel(simulation: simulation, month: focus)
                if !simulation.options.isEmpty {
                    OptionsPanel(simulation: simulation, count: $installmentCount)
                }
            }
            SimulatedMonths(simulation: simulation, month: focus)
        }
        // Dentro de uma lista, os textos encolheriam para caber na altura estimada.
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: simulation.first) { chosen = nil }
        .sensoryFeedback(.selection, trigger: month)
    }
}

private struct SimulationSummary: View {
    let simulation: Simulation

    var body: some View {
        Panel(style: .brand) {
            Label("Simulação", systemImage: "plus.forwardslash.minus").font(.headline)
            Text(title)
                .font(.system(.title, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
            Text(detail).font(.note)
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        let amount = Money.format(simulation.monthCents)
        return switch simulation.installmentCount {
        case nil: "\(amount) por mês"
        case 1: amount
        case let count?: "\(count)x de \(amount)"
        }
    }

    private var detail: String {
        let (first, last) = (simulation.first, simulation.last)
        let total = Money.format(simulation.totalCents)
        guard let last else { return "A partir de \(first.label.lowercased()) · \(total) por ano" }
        if first == last { return "\(simulation.installmentCount == nil ? "Só" : "À vista,") em \(first.label.lowercased())" }
        let start = first.year == last.year ? first.name : first.label
        return "De \(start.lowercased()) a \(last.label.lowercased()) · \(total) no total"
    }
}

private struct ShortfallNotice: View {
    let shortfall: Simulation.Shortfall
    let kind: SimulationDraft.Kind

    var body: some View {
        Panel(style: .notice) {
            Label("Falta dinheiro em \(shortfall.month.label.lowercased())", systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(
                "Com \(kind.name), “Após as contas” fica em \(Money.format(-shortfall.cents)). "
                    + (shortfall.isOld ? "Sem ela, já ficaria negativo." : "Sem ela, não ficaria negativo.")
            )
            .font(.minor)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Um mês de perto, hoje e com a compra.
private struct EffectPanel: View {
    let simulation: Simulation
    @Binding var month: Month
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let effect = simulation.effect(in: month)
        Panel {
            HStack(spacing: 4) {
                Text("Em \(month.label.lowercased())")
                    .font(.headline)
                    .contentTransition(.numericText())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                step("Mês anterior", image: "chevron.left", by: -1)
                step("Próximo mês", image: "chevron.right", by: 1)
            }
            // Com letras maiores, três colunas não cabem no iPhone.
            if size > .xLarge {
                ForEach(rows(effect), id: \.name) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.name).fontWeight(.semibold)
                        Text("Hoje: \(Money.format(row.change.before))").foregroundStyle(.mutedInk)
                        Text("Com \(simulation.kind.name): \(Money.format(row.change.after))")
                    }
                    .monospacedDigit()
                    .accessibilityElement(children: .combine)
                }
            } else {
                table(effect)
            }
            Text(note(effect)).font(.note).foregroundStyle(.mutedInk)
        }
        .animation(.snappy, value: month)
    }

    private func table(_ effect: Simulation.Effect) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                Color.clear.frame(height: 0).gridColumnAlignment(.leading)
                Text("Hoje")
                Text("Com ela")
            }
            .font(.small)
            .foregroundStyle(.mutedInk)
            .accessibilityHidden(true)
            ForEach(rows(effect), id: \.name) { row in
                Rectangle().fill(.line).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                GridRow {
                    // O VoiceOver lê a linha inteira de uma vez.
                    Text(row.name)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityValue(
                            "Hoje \(Money.format(row.change.before)), com \(simulation.kind.name) \(Money.format(row.change.after))"
                        )
                    Text(Money.format(row.change.before))
                        .foregroundStyle(.mutedInk)
                        .fixedSize()
                        .accessibilityHidden(true)
                    Text(Money.format(row.change.after))
                        .fontWeight(.semibold)
                        .foregroundStyle(row.change.after < 0 ? .danger : .ink)
                        .fixedSize()
                        .accessibilityHidden(true)
                }
                .font(.minor)
                .monospacedDigit()
                .contentTransition(.numericText())
            }
        }
    }

    private func rows(_ effect: Simulation.Effect) -> [(name: String, change: Simulation.Change)] {
        [(simulation.card.name, effect.invoice), ("Total dos cartões", effect.total)]
            + (effect.afterBills.map { [("Após as contas", $0)] } ?? [])
    }

    private func note(_ effect: Simulation.Effect) -> String {
        if effect.isSettled {
            return "Esta fatura já foi quitada, então “Após as contas” não muda."
        }
        return effect.afterBills == nil
            ? "Informe o saldo em Meus gastos para ver quanto sobra após as contas."
            : "“Após as contas” é o saldo mais os salários, menos as faturas até este mês. Os gastos do dia a dia não entram."
    }

    private func step(_ label: String, image: String, by count: Int) -> some View {
        let target = month + count
        return Button {
            month = target
        } label: {
            Image(systemName: image)
                .font(.minor.weight(.semibold))
                .frame(width: 36, height: 32)
                .background(.muted, in: .rect(cornerRadius: 10))
                .contentShape(.rect.inset(by: -6))
        }
        .buttonStyle(.plain)
        .disabled(!simulation.months.contains { $0.month == target })
        .accessibilityLabel(label)
    }
}

/// A mesma compra em mais ou menos parcelas. Tocar em uma passa a usá-la.
private struct OptionsPanel: View {
    let simulation: Simulation
    @Binding var count: Int

    var body: some View {
        Panel {
            AdaptiveRow(alignment: .firstTextBaseline) {
                Text("Comparar parcelas").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("Mês mais pesado").font(.small).foregroundStyle(.mutedInk)
            }
            DividedList(items: simulation.options) { option in
                let isChosen = option.count == simulation.installmentCount
                Button {
                    count = option.count
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isChosen ? .brand : .mutedInk)
                            .accessibilityHidden(true)
                        AdaptiveRow {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(
                                    option.count == 1
                                        ? "À vista (1x)"
                                        : "\(option.count)x de \(Money.format(option.installmentCents))"
                                )
                                .fontWeight(.medium)
                                Text("\(option.count == 1 ? "em" : "até") \(option.last.label.lowercased())")
                                    .font(.small)
                                    .foregroundStyle(.mutedInk)
                            }
                            Spacer()
                            Text(Money.format(option.peakCents)).fontWeight(.semibold)
                        }
                        .monospacedDigit()
                    }
                    .padding(.vertical, 8)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .highlightsUnderPointer()
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
                .accessibilityHint("Usa este número de parcelas")
            }
            Text("O maior total dos cartões entre os meses com parcela. Sem juros nem desconto.")
                .font(.note)
                .foregroundStyle(.mutedInk)
        }
    }
}

/// O gráfico com a parte da compra por cima do que já existe, e os valores em texto.
private struct SimulatedMonths: View {
    private static let shortList = 12

    let simulation: Simulation
    @Binding var month: Month
    @State private var hovered: Month?
    @State private var showsAll = false

    private var shown: Simulation.MonthTotal {
        simulation.months.first { $0.month == hovered ?? month } ?? simulation.months[0]
    }

    var body: some View {
        let changed = simulation.months.filter { $0.added != 0 }
        Panel {
            VStack(alignment: .leading, spacing: 2) {
                Text("Mês a mês").font(.headline).accessibilityAddTraits(.isHeader)
                Text(shown.month.label).font(.minor).foregroundStyle(.mutedInk)
                Metric(cents: shown.after)
                Text(shown.added == 0 ? "Sem mudança neste mês" : "\(Money.format(shown.added)) são \(simulation.kind == .purchase ? "desta compra" : "desta mensalidade")")
                    .font(.note)
                    .foregroundStyle(.mutedInk)
            }
            chart
            HStack(spacing: 16) {
                legend("Já previsto", Self.existing)
                legend(simulation.kind == .purchase ? "Esta compra" : "Esta mensalidade", .chart)
            }
            DividedList(items: showsAll ? changed : Array(changed.prefix(Self.shortList))) { row in
                Button {
                    month = row.month
                } label: {
                    AdaptiveRow {
                        HStack {
                            Text(row.month.label).fontWeight(row.month == month ? .semibold : .regular)
                            if row.month == month { Tag(text: "Em foco") }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Money.format(row.after)).fontWeight(.semibold)
                            Text("hoje \(Money.format(row.before))").font(.small).foregroundStyle(.mutedInk)
                        }
                        .monospacedDigit()
                    }
                    .padding(.vertical, 8)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .highlightsUnderPointer()
                .accessibilityElement(children: .combine)
                .accessibilityHint("Mostra este mês")
            }
            if changed.count > Self.shortList {
                PanelButton(title: showsAll ? "Mostrar menos" : "Mostrar os \(changed.count) meses") {
                    withAnimation(.snappy) { showsAll.toggle() }
                }
            }
        }
    }

    /// Mais claro que a compra, para ela se destacar também sem distinguir as cores.
    private static let existing = Color.mutedInk.opacity(0.4)

    private var chart: some View {
        let months = simulation.months
        // Uns cinco rótulos, para caber.
        let stride = max(3, (months.count + 4) / 5)
        return Chart {
            RectangleMark(x: .value("Mês", shown.month.shortLabel), width: .ratio(1)).foregroundStyle(.muted)
            ForEach(months) { row in
                BarMark(x: .value("Mês", row.month.shortLabel), y: .value("Total", reais(row.before)))
                    .foregroundStyle(Self.existing)
                BarMark(x: .value("Mês", row.month.shortLabel), y: .value("Total", reais(row.added)))
                    .foregroundStyle(.chart)
            }
        }
        .chartXScale(domain: months.map(\.month.shortLabel))
        .chartYScale(domain: .automatic(includesZero: true))
        .chartXAxis {
            AxisMarks { value in
                if value.index.isMultiple(of: stride), let label = value.as(String.self) {
                    // Nas pontas, o espaço de uma barra estreita cortaria o nome.
                    AxisValueLabel { Text(label).foregroundStyle(.mutedInk).fixedSize() }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(.line)
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(TimelinePanel.axisLabel(amount)).foregroundStyle(.mutedInk)
                    }
                }
            }
        }
        .monthPicking(months.map(\.month), hovered: $hovered) { month = $0 }
        .frame(height: 180)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        // Os mesmos valores estão na lista abaixo, que o VoiceOver lê melhor.
        .accessibilityHidden(true)
    }

    private func reais(_ cents: Int) -> Double { Double(cents) / 100 }

    private func legend(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(name).font(.small)
        }
        .accessibilityHidden(true)
    }
}
