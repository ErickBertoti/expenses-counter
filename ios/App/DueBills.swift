import ActivityKit
import FinanceCore
import Foundation

/// Agenda "Fatura vence hoje" na Dynamic Island para as 9h de cada vencimento.
enum DueBills {
    private static let startTime = "09:00:00.000"

    static func sync(_ data: Finances, canStart: Bool) async {
        let days = DueDay.upcoming(in: data)
        var requested = Set(UserDefaults.standard.stringArray(forKey: "vencimentosAgendados") ?? [])
        let today = Clock.today()
        requested = requested.filter { $0 >= today }

        for activity in Activity<DueBillsAttributes>.activities {
            let day = activity.attributes.day
            if let due = days.first(where: { $0.day == day }) {
                if activity.content.state != due.state { await activity.update(due.content) }
            } else {
                // Paga, ou o vencimento passou.
                await activity.end(nil, dismissalPolicy: .immediate)
                requested.remove(day)
            }
        }

        if canStart, ActivityAuthorizationInfo().areActivitiesEnabled {
            let scheduled = Set(Activity<DueBillsAttributes>.activities.map(\.attributes.day))
            // Depois de agendada uma vez, não volta no mesmo dia se você a dispensar.
            for due in days where !scheduled.contains(due.day) && !requested.contains(due.day) {
                if start(due) { requested.insert(due.day) }
            }
        }
        UserDefaults.standard.set(requested.sorted(), forKey: "vencimentosAgendados")
    }

    static func endAll() async {
        for activity in Activity<DueBillsAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        UserDefaults.standard.removeObject(forKey: "vencimentosAgendados")
    }

    private static func start(_ due: DueDay) -> Bool {
        guard let date = Clock.date("\(due.day)T\(startTime)") else { return false }
        let attributes = DueBillsAttributes(day: due.day)
        do {
            if date <= .now {
                _ = try Activity.request(attributes: attributes, content: due.content)
            } else {
                _ = try Activity.request(
                    attributes: attributes, content: due.content, pushType: nil, style: .standard,
                    alertConfiguration: AlertConfiguration(
                        title: "Fatura vence hoje", body: "\(due.names)", sound: .default),
                    start: date)
            }
            return true
        } catch {
            return false
        }
    }
}

extension DueDay {
    fileprivate var names: String { bills.map(\.invoice.card.name).formatted(.list(type: .and)) }
    fileprivate var state: DueBillsAttributes.ContentState {
        .init(bills: bills.map { .init(id: $0.id, name: $0.invoice.card.name, open: $0.open) })
    }
    fileprivate var content: ActivityContent<DueBillsAttributes.ContentState> {
        .init(state: state, staleDate: Clock.date("\(day)T23:59:59.000"))
    }
}
