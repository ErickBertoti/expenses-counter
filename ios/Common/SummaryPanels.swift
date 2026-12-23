import Charts
import FinanceCore
import SwiftUI

// Os quadros do resumo dos cartões que o iPhone e o Mac mostram.

struct CompositionPanel: View {
    let view: FilteredCards
    let report: MonthReport

    private var analytics: CardAnalytics { view.analytics }

    var body: some View {
        Panel {
            PanelTitle("Composição de \(report.month.name.lowercased())")
            GeometryReader { area in
                let width = area.size.width - 2
                HStack(spacing: 2) {
                    Rectangle().fill(.installments)
                        .frame(width: width * Double(analytics.installmentPercentage) / 100)
                    Rectangle().fill(view.breakdown.totalCents > 0 ? .monthly : .muted)
                }
                .clipShape(.capsule)
            }
            .frame(height: 12)
            .accessibilityHidden(true)
            legend(
                "Parcelas", .installments, view.breakdown.installmentCents,
                analytics.installmentPercentage)
            legend("Mensalidades", .monthly, view.breakdown.monthlyCents, analytics.monthlyPercentage)
        }

    }

    private func legend(_ name: String, _ color: Color, _ cents: Int, _ percentage: Int) -> some View {
        AdaptiveRow {
            HStack {
                Circle().fill(color).frame(width: 10, height: 10)
                Text(name)
            }
            Spacer()
            Text("\(percentage)%").foregroundStyle(.mutedInk)
            Text(Money.format(cents)).fontWeight(.medium)
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
}

struct InsightsPanel: View {
    let analytics: CardAnalytics

    var body: some View {
        Panel {
            insight(
                "Mês mais pesado", analytics.peak.map { Money.format($0.totalCents) } ?? "Sem compromissos",
                analytics.peak.map { "\($0.month.label) · \(items($0.itemCount))" }
                    ?? "Nenhum mês tem valor previsto.")
            Rectangle().fill(.line).frame(height: 1)
            insight(
                "Próxima redução",
                analytics.nextDrop.map { "− \(Money.format($0.cents))" } ?? "Sem queda prevista",
                analytics.nextDrop.map { drop in
                    drop.leaving.isEmpty
                        ? drop.to.label
                        : "\(drop.to.label) · \(drop.leaving.count == 1 ? "sai" : "saem") "
                            + drop.leaving.formatted(.list(type: .and).locale(Locale(identifier: "pt_BR")))
                } ?? "O total não diminui nos próximos meses.")
        }

    }

    private func insight(_ title: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.minor).foregroundStyle(.mutedInk)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(detail).font(.note).foregroundStyle(.mutedInk)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ImpactsPanel: View {
    let view: FilteredCards
    let report: MonthReport

    private var analytics: CardAnalytics { view.analytics }

    var body: some View {
        Panel {
            PanelTitle("O que pesa em \(report.month.name.lowercased())")
            if analytics.impacts.isEmpty {
                Text("Sem itens previstos neste mês.").foregroundStyle(.mutedInk)
            }
            ForEach(analytics.impacts) { item in
                BarRow(
                    title: item.description, detail: "\(item.detail) · \(item.percentage)% do mês",
                    value: Money.format(item.cents),
                    share: Double(item.cents) / Double(max(1, view.breakdown.totalCents)),
                    color: item.isOther ? .mutedInk : .chart)
            }
        }
    }
}

struct RankingsPanel: View {
    let analytics: CardAnalytics
    @State private var ranking = CardAnalytics.Ranking.installment

    var body: some View {
        let rows = analytics.ranking(by: ranking)
        let largest = rows.first.map(ranking.value) ?? 0
        return Panel {
            PanelTitle("Maiores compras")
            Picker("Comparar por", selection: $ranking) {
                ForEach(CardAnalytics.Ranking.allCases) { Text($0.label) }
            }
            .pickerStyle(.segmented)
            if rows.isEmpty {
                Text("Nenhuma compra para comparar.").foregroundStyle(.mutedInk)
            }
            ForEach(rows) { row in
                BarRow(
                    title: row.purchase.description, detail: detail(of: row),
                    value: ranking == .duration
                        ? "\(row.purchase.installmentCount) \(row.purchase.installmentCount == 1 ? "mês" : "meses")"
                        : Money.format(ranking.value(of: row)),
                    share: Double(ranking.value(of: row)) / Double(max(1, largest)))
            }
        }
        .animation(.snappy, value: ranking)
    }

    private func detail(of row: PurchaseProgress) -> String {
        let count = row.purchase.installmentCount
        let remaining = count - row.paidInstallments
        switch ranking {
        case .installment:
            return "\(count) \(count == 1 ? "parcela" : "parcelas") · \(row.cardName)"
        case .total:
            return "Falta \(Money.format(row.remainingCents)) · \(row.cardName)"
        case .duration:
            return row.status == .completed
                ? "Terminou em \(row.completionMonth.label.lowercased())"
                : "\(remaining) restantes · termina em \(row.completionMonth.label.lowercased())"
        case .remaining:
            return "\(remaining) \(remaining == 1 ? "parcela restante" : "parcelas restantes")"
        }
    }
}

struct CardTotalsPanel: View {
    let view: FilteredCards

    var body: some View {
        Panel {
            PanelTitle("Origem por cartão")
            ForEach(view.breakdown.byCard) { card in
                BarRow(
                    title: card.name, detail: items(card.itemCount), value: Money.format(card.cents),
                    share: Double(card.cents) / Double(max(1, view.breakdown.totalCents)))
            }
        }
    }
}

/// Todos os valores do gráfico, em texto.
struct MonthsPanel: View {
    let view: FilteredCards
    let report: MonthReport
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @AppStorage("mesesComDetalhes") private var showsMonthDetails = false

    private var analytics: CardAnalytics { view.analytics }

    var body: some View {
        Panel {
            AdaptiveRow {
                PanelTitle("Mês a mês")
                if !analytics.rows.isEmpty {
                    DetailsButton(label: "Detalhes de cada mês", isOpen: $showsMonthDetails)
                }
            }
            if analytics.rows.isEmpty {
                Text("Cadastre uma compra ou mensalidade para ver os meses.").foregroundStyle(.mutedInk)
            }
            DividedList(items: analytics.rows) { row in
                Button {
                    model.month = row.point.month
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        AdaptiveRow {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(row.point.month.label)
                                        .fontWeight(.medium)
                                        .lineLimit(size.isAccessibilitySize ? nil : 1)
                                        .minimumScaleFactor(0.85)
                                    if row.point.month == report.month { Tag(text: "Em foco") }
                                }
                                Text(change(of: row)).font(.small).foregroundStyle(.mutedInk)
                            }
                            .layoutPriority(1)
                            Spacer()
                            Text(Money.format(row.point.totalCents))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .fixedSize()
                        }
                        if showsMonthDetails { details(of: row.point) }
                    }
                    .padding(.vertical, 8)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Mostra este mês")
            }
        }
    }

    @ViewBuilder private func details(of point: CardAnalytics.Point) -> some View {
        Group {
            Text(
                "\(Money.format(point.installmentCents)) em parcelas · "
                    + "\(Money.format(point.monthlyCents)) em mensalidades")
            if let top = point.top { Text("Maior: \(top.description), \(Money.format(top.cents))") }
        }
        .font(.small)
        .foregroundStyle(.mutedInk)
        .multilineTextAlignment(.leading)
    }

    private func change(of row: CardAnalytics.Row) -> String {
        let count = items(row.point.itemCount)
        guard let percentage = row.changePercentage else { return "\(count) · sem mês anterior" }
        if row.change == 0 { return "\(count) · igual ao mês anterior" }
        let sign = row.change > 0 ? "+" : "−"
        let amount = "\(count) · \(sign)\(Money.format(abs(row.change)))"
        return percentage == 0 ? amount : "\(amount) (\(sign)\(abs(percentage))%)"
    }
}

private func items(_ count: Int) -> String { count == 1 ? "1 item" : "\(count) itens" }

/// A linha do total por mês. Tocar em um ponto passa a aba para aquele mês.
struct TimelinePanel: View {
    let timeline: [CardAnalytics.Point]
    let focus: Month
    let current: Month
    let select: (Month) -> Void

    /// O mês sob o ponteiro do Mac.
    @State private var hovered: Month?

    private var point: CardAnalytics.Point {
        timeline.first { $0.month == hovered ?? focus } ?? timeline[0]
    }

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: 2) {
                Text("Compromissos por mês").font(.headline)
                Text(point.month.label).font(.minor).foregroundStyle(.mutedInk)
                Metric(cents: point.totalCents)
                Text(detail(of: point)).font(.note).foregroundStyle(.mutedInk)
            }
            .accessibilityElement(children: .combine)
            chart
        }
        .sensoryFeedback(.selection, trigger: focus)
    }

    private func detail(of point: CardAnalytics.Point) -> String {
        guard let top = point.top else { return "Nada previsto neste mês." }
        return "\(items(point.itemCount)) · maior: \(top.description), \(Money.format(top.cents))"
    }

    private var chart: some View {
        Chart {
            if timeline.contains(where: { $0.month == current }) {
                RuleMark(x: .value("Mês", current.shortLabel))
                    .foregroundStyle(.mutedInk)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            }
            ForEach(timeline) { point in
                AreaMark(x: .value("Mês", point.month.shortLabel), y: .value("Total", reais(point)))
                    .foregroundStyle(.chart.opacity(0.1))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Mês", point.month.shortLabel), y: .value("Total", reais(point)))
                    .foregroundStyle(.chart)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            PointMark(x: .value("Mês", point.month.shortLabel), y: .value("Total", reais(point)))
                .symbol {
                    Circle().fill(.chart).frame(width: 10, height: 10)
                        .padding(2).background(.panel, in: .circle)
                }
        }
        .chartXScale(domain: timeline.map(\.month.shortLabel))
        .chartYScale(domain: .automatic(includesZero: true))
        .monthPicking(timeline.map(\.month), hovered: $hovered, select: select)
        .chartXAxis {
            AxisMarks(position: .top) { value in
                if value.as(String.self) == current.shortLabel {
                    AxisValueLabel { Text("Hoje").foregroundStyle(.mutedInk) }
                }
            }
            // Um rótulo a cada três meses, para caber.
            AxisMarks { value in
                if value.index.isMultiple(of: 3) { AxisValueLabel().foregroundStyle(.mutedInk) }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(.line)
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(Self.axisLabel(amount)).foregroundStyle(.mutedInk)
                    }
                }
            }
        }
        .frame(height: 220)
        // Rótulos maiores se sobreporiam. Os valores do mês, acima, crescem com a letra.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        // Os mesmos valores estão em "Mês a mês", que o VoiceOver lê melhor.
        .accessibilityHidden(true)
    }

    private func reais(_ point: CardAnalytics.Point) -> Double { Double(point.totalCents) / 100 }

    /// "R$ 1.500", ou "R$ 15 mil" quando não caberia.
    private static func axisLabel(_ amount: Double) -> String {
        amount < 10_000
            ? "R$ " + amount.formatted(.number.precision(.fractionLength(0)))
            : "R$ " + (amount / 1000).formatted(.number.precision(.fractionLength(0...1))) + " mil"
    }
}

extension View {
    /// Tocar ou clicar em um ponto do gráfico escolhe o mês. No Mac, passar o ponteiro o mostra.
    func monthPicking(_ months: [Month], hovered: Binding<Month?>, select: @escaping (Month) -> Void) -> some View {
        chartOverlay { chart in
            GeometryReader { area in
                let month = { (location: CGPoint) -> Month? in
                    let start = chart.plotFrame.map { area[$0].minX } ?? 0
                    let label = chart.value(atX: location.x - start, as: String.self)
                    return months.first { $0.shortLabel == label }
                }
                Color.clear
                    .contentShape(.rect)
                    .onTapGesture { location in month(location).map(select) }
                    #if os(macOS)
                    .onContinuousHover { phase in
                        if case .active(let location) = phase { hovered.wrappedValue = month(location) } else { hovered.wrappedValue = nil }
                    }
                    #endif
            }
        }
    }
}
