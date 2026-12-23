#if os(iOS)
import ActivityKit
import AppIntents
import FinanceCore
import Foundation

nonisolated struct ShoppingAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var total: Int
        var count: Int
        /// Quanto resta do limite depois destas compras. Vazio quando não há limite.
        var left: Int?
        /// Quanto havia livre no começo.
        var free: Int?
        var lastItem: String?

        init(_ record: ShoppingRecord) {
            total = record.session.total
            count = record.session.items.count
            free = record.free
            left = record.free.map { $0 - record.session.total }
            lastItem = record.session.items.last.map {
                $0.name.isEmpty ? Money.format($0.cents) : "\($0.name) · \(Money.format($0.cents))"
            }
        }

        /// Parte do valor livre já usada, de 0 a 1.
        var progress: Double? {
            guard let free, free > 0 else { return nil }
            return min(1, Double(total) / Double(free))
        }
    }

    var startedAt: Date
}

/// Mantém a Dynamic Island igual às compras salvas.
nonisolated enum ShoppingActivity {
    static func sync() async {
        guard let record = AppGroup.shopping else {
            for activity in Activity<ShoppingAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            return
        }
        let content = ActivityContent(state: ShoppingAttributes.ContentState(record), staleDate: nil)
        let running = Activity<ShoppingAttributes>.activities.filter {
            $0.activityState == .active || $0.activityState == .stale
        }
        for activity in running { await activity.update(content) }
    }

    /// Só funciona com o app aberto. O iOS encerra a atividade depois de 8 horas; as compras
    /// continuam salvas, e ela volta quando o app abrir de novo.
    static func startIfNeeded() async {
        await sync()
        guard let record = AppGroup.shopping, ActivityAuthorizationInfo().areActivitiesEnabled,
            !Activity<ShoppingAttributes>.activities.contains(where: {
                $0.activityState == .active || $0.activityState == .stale
            })
        else { return }
        _ = try? Activity.request(
            attributes: ShoppingAttributes(startedAt: record.session.startedAt),
            content: .init(state: .init(record), staleDate: nil))
    }
}

/// O botão "Desfazer" da Dynamic Island. Roda no processo do app, sem abri-lo.
nonisolated struct UndoShoppingItem: LiveActivityIntent {
    static let title: LocalizedStringResource = "Desfazer último item"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        AppGroup.shopping?.session.undo()
        await ShoppingActivity.sync()
        await MainActor.run { NotificationCenter.default.post(name: .shoppingChanged, object: nil) }
        return .result()
    }
}

extension Notification.Name {
    nonisolated static let shoppingChanged = Notification.Name("shoppingChanged")
}
#endif
