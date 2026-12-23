import ServiceManagement
import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(Preferences.menuBar) private var showsMenuBar = true
    @AppStorage(Preferences.reminders) private var remindsBills = true
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?
    @State private var isBlocked = false
    @State private var confirmsSignOut = false

    var body: some View {
        Form {
            if model.isSignedIn {
                Section("Conta") {
                    LabeledContent(model.email) {
                        Button("Sair…") { confirmsSignOut = true }
                            .confirmationDialog("Sair da conta neste Mac?", isPresented: $confirmsSignOut) {
                                Button("Sair", role: .destructive) { Task { await model.signOut() } }
                            } message: {
                                Text("Seus dados continuam salvos na conta.")
                            }
                    }
                }
            }
            Section {
                Toggle("Mostrar na barra de menus", isOn: $showsMenuBar)
                Toggle("Abrir junto com o Mac", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { setLoginItem() }
                if let loginProblem { Text(loginProblem).foregroundStyle(.danger) }
            } footer: {
                Text("Com o app aberto, os dados são buscados a cada 15 minutos.").foregroundStyle(.secondary)
            }
            Section {
                Toggle("Avisar quando uma fatura vence", isOn: $remindsBills)
                    .onChange(of: remindsBills) {
                        Task {
                            if let data = model.data { await DueReminders.sync(data) }
                            await checkPermission()
                        }
                    }
                if remindsBills && isBlocked {
                    LabeledContent("As notificações estão bloqueadas nos Ajustes do Sistema.") {
                        Button("Abrir Ajustes") {
                            NSWorkspace.shared.open(
                                URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                        }
                    }
                }
            } footer: {
                Text(
                    "Às 9h do vencimento, para cartões com dia de vencimento. O aviso não mostra o valor. "
                        + "Se você pagar pelo iPhone, abra o app aqui para o aviso sumir."
                )
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .task { await checkPermission() }
    }

    private func checkPermission() async {
        isBlocked =
            await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    private func setLoginItem() {
        let service = SMAppService.mainApp
        guard opensAtLogin != (service.status == .enabled) else { return }
        do {
            if opensAtLogin { try service.register() } else { try service.unregister() }
            loginProblem = nil
        } catch {
            loginProblem = "O macOS não aceitou a mudança. Confira em Ajustes do Sistema › Geral › Itens de Início."
            opensAtLogin = service.status == .enabled
        }
    }
}
