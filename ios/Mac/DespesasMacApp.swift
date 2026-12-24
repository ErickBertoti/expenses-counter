import AppKit
import FinanceCore
import SwiftUI
import UserNotifications

@main
struct DespesasMacApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Preferences.menuBar) private var showsMenuBar = true

    private var browser: Browser { delegate.browser }

    var body: some Scene {
        Window("Despesas", id: "principal") {
            Group {
                if delegate.model.isSignedIn { MainWindow() } else { LoginPage() }
            }
            .modifier(AppStyle(model: delegate.model, browser: browser))
            // A simulação usa os cartões da conta que saiu.
            .onChange(of: delegate.model.isSignedIn) { browser.simulation = nil }
        }
        .defaultSize(width: 1180, height: 780)
        .windowResizability(.contentMinSize)
        .commands { AppCommands(model: delegate.model, browser: browser) }
        .onChange(of: browser.windowRequests) {
            openWindow(id: "principal")
            NSApp.activate()
        }

        MenuBarExtra("Despesas", systemImage: "wallet.bifold", isInserted: $showsMenuBar) {
            MenuBarPanel().modifier(AppStyle(model: delegate.model, browser: browser))
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView().modifier(AppStyle(model: delegate.model, browser: browser))
        }
    }
}

private struct LoginPage: View {
    var body: some View {
        LoginView()
            .frame(maxWidth: 420)
            .frame(minWidth: 520, maxWidth: .infinity, minHeight: 460, maxHeight: .infinity)
            .background(.page)
            .foregroundStyle(.ink)
    }
}

/// O que toda janela do app precisa.
struct AppStyle: ViewModifier {
    let model: AppModel
    let browser: Browser

    func body(content: Content) -> some View {
        content
            .environment(model)
            .environment(browser)
            .environment(\.timeZone, Clock.timeZone)
            .environment(\.calendar, Clock.calendar)
            .environment(\.locale, Locale(identifier: "pt_BR"))
            .tint(.brand)
    }
}

enum Preferences {
    static let menuBar = "mostraNaBarraDeMenus"
    static let reminders = "avisaVencimentos"
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    let browser = Browser()

    /// Com o app na barra de menus, os dados não podem envelhecer.
    private static let refreshInterval = Duration.seconds(15 * 60)

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [Preferences.menuBar: true, Preferences.reminders: true])
        UNUserNotificationCenter.current().delegate = self
        DueReminders.registerActions()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        Task {
            while true {
                try? await Task.sleep(for: Self.refreshInterval)
                await model.becomeActive()
            }
        }
    }

    /// Fechar a janela deixa o app na barra de menus. ⌘Q encerra.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await model.becomeActive() }
    }

    @objc private func didWake() {
        Task { await model.becomeActive() }
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    /// Com o app aberto, o aviso também aparece.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    /// Clicar no aviso ou em "Registrar pagamento" abre o formulário preenchido.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier != UNNotificationDismissActionIdentifier,
            let bill = DueReminders.bill(in: response.notification.request.content)
        else { return }
        browser.place = .expenses
        browser.showWindow()
        model.open(.pay(cardID: bill.cardID, month: bill.month))
    }
}
