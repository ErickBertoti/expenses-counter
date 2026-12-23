import FinanceCore
import SwiftUI

/// O resumo dos cartões: a evolução por mês e o que pesa no mês escolhido.
struct SummaryView: View {
    let view: FilteredCards
    let report: MonthReport
    @Environment(AppModel.self) private var model

    var body: some View {
        TimelinePanel(timeline: view.analytics.timeline, focus: report.month, current: report.current) {
            model.month = $0
        }
        CompositionPanel(view: view, report: report)
        InsightsPanel(analytics: view.analytics)
        ImpactsPanel(view: view, report: report)
        RankingsPanel(analytics: view.analytics)
        if view.breakdown.byCard.count > 1 { CardTotalsPanel(view: view) }
        ExportPanel(export: MonthExport(report))
        MonthsPanel(view: view, report: report)
    }
}
