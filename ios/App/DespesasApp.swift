import BackgroundTasks
import FinanceCore
import SwiftUI

@main
struct DespesasApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    private static let refreshTask = (Bundle.main.bundleIdentifier ?? "") + ".atualizar"

    var body: some Scene {
        WindowGroup {
            Group {
                if model.isSignedIn { RootView() } else { LoginView() }
            }
            .environment(model)
            .environment(\.timeZone, Clock.timeZone)
            .environment(\.calendar, Clock.calendar)
            .environment(\.locale, Locale(identifier: "pt_BR"))
            .tint(.brand)
            .foregroundStyle(.ink)
            .onOpenURL { url in AppLink(url).map(model.open) }
            .onReceive(NotificationCenter.default.publisher(for: .shoppingChanged)) { _ in
                model.reloadShopping()
            }
        }
        .onChange(of: phase, initial: true) {
            switch phase {
            case .active: Task { await model.becomeActive() }
            case .background: Task { await scheduleRefresh() }
            default: break
            }
        }
        .backgroundTask(.appRefresh(Self.refreshTask)) {
            await scheduleRefresh()
            await model.refresh(inBackground: true)
        }
    }

    /// O iOS escolhe a hora de verdade, pelo uso do app e pela bateria.
    private func scheduleRefresh() async {
        guard model.isSignedIn else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTask)
        request.earliestBeginDate = .now.addingTimeInterval(2 * 3600)
        try? await BGTaskScheduler.shared.submitTaskRequest(request)
    }
}
