import FinanceCore
import Foundation
import UserNotifications

/// Avisa às 9h do dia em que uma fatura em aberto vence. O sistema guarda os avisos, então eles
/// aparecem com o app fechado. O valor não aparece, porque a tela pode estar sendo vista por mais gente.
enum DueReminders {
    private static let prefix = "vencimento-"
    private static let category = "vencimento"
    private static let deliveredKey = "vencimentosAvisados"

    static func registerActions() {
        let pay = UNNotificationAction(
            identifier: "pagar", title: "Registrar pagamento", options: .foreground)
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: category, actions: [pay], intentIdentifiers: [])
        ])
    }

    static func sync(_ data: Finances, now: Date = .now) async {
        let center = UNUserNotificationCenter.current()
        let scheduled = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        guard UserDefaults.standard.bool(forKey: Preferences.reminders) else {
            return center.removePendingNotificationRequests(withIdentifiers: scheduled)
        }
        let due = DueDay.upcoming(in: data, now: now).flatMap { day in day.bills.map { (day.day, $0) } }
        // Uma fatura paga ou com outro vencimento perde o aviso antigo.
        let wanted = Set(due.map { identifier(day: $0.0, bill: $0.1) })
        center.removePendingNotificationRequests(withIdentifiers: scheduled.filter { !wanted.contains($0) })
        guard !due.isEmpty, (try? await center.requestAuthorization(options: [.alert, .sound])) == true else {
            return
        }

        let today = Clock.today(now)
        var delivered = Set(UserDefaults.standard.stringArray(forKey: deliveredKey) ?? [])
        for (day, bill) in due {
            let id = identifier(day: day, bill: bill)
            guard let time = Clock.date("\(day)T09:00:00.000") else { continue }
            var trigger: UNNotificationTrigger?
            if time > now {
                var parts = Clock.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: time)
                parts.calendar = Clock.calendar
                parts.timeZone = Clock.timeZone
                trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            } else if day != today || delivered.contains(id) {
                continue
            }
            // Vence hoje e já passou das 9h: avisa agora, uma vez só.
            if day == today { delivered.insert(id) }
            try? await center.add(UNNotificationRequest(identifier: id, content: content(bill), trigger: trigger))
        }
        delivered = delivered.filter { $0.dropFirst(prefix.count).prefix(10) >= today }
        UserDefaults.standard.set(delivered.sorted(), forKey: deliveredKey)
    }

    static func removeAll() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        UserDefaults.standard.removeObject(forKey: deliveredKey)
    }

    static func bill(in content: UNNotificationContent) -> (cardID: String, month: Month)? {
        guard let cardID = content.userInfo["cardID"] as? String,
            let month = (content.userInfo["month"] as? String).flatMap(Month.init)
        else { return nil }
        return (cardID, month)
    }

    private static func identifier(day: String, bill: Bill) -> String { "\(prefix)\(day)-\(bill.id)" }

    private static func content(_ bill: Bill) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "Fatura vence hoje"
        content.body = bill.invoice.card.name
        content.sound = .default
        content.categoryIdentifier = category
        content.userInfo = [
            "cardID": bill.id, "month": bill.invoice.dueDate.flatMap(Month.init)?.description ?? "",
        ]
        return content
    }
}
