import Charts
import FinanceCore
import SwiftUI

/// A evolução por mês em um quadro baixo. O ponteiro mostra o valor; clicar vai para o mês.
struct MiniTimeline: View {
    let analytics: CardAnalytics
    let focus: Month
    @Environment(AppModel.self) private var model
    @State private var hovered: Month?

    private var point: CardAnalytics.Point {
        let month = hovered ?? focus
        return analytics.timeline.first { $0.month == month } ?? analytics.timeline[0]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(hovered == nil ? "Compromissos por mês" : point.month.label).foregroundStyle(.mutedInk)
                Spacer()
                Text(Money.format(point.totalCents)).fontWeight(.semibold).monospacedDigit()
            }
            .font(.callout)
            chart.padding(.top, 10)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxHeight: .infinity)
        .background(.panel, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.line) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Compromissos por mês")
        .accessibilityValue("\(point.month.label), \(Money.format(point.totalCents)). Todos os valores estão em Resumo.")
    }

    private var chart: some View {
        Chart {
            ForEach(analytics.timeline) { point in
                AreaMark(x: .value("Mês", point.month.shortLabel), y: .value("Total", point.totalCents))
                    .foregroundStyle(.chart.opacity(0.1))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Mês", point.month.shortLabel), y: .value("Total", point.totalCents))
                    .foregroundStyle(.chart)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            PointMark(x: .value("Mês", point.month.shortLabel), y: .value("Total", point.totalCents))
                .symbol {
                    Circle().fill(.chart).frame(width: 9, height: 9).padding(2).background(.panel, in: .circle)
                }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: .automatic(includesZero: true))
        .monthPicking(analytics.timeline.map(\.month), hovered: $hovered) { model.month = $0 }
    }
}
