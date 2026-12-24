import FinanceCore
import SwiftUI

/// Os menus e atalhos. Tudo o que está aqui também tem um botão na janela.
struct AppCommands: Commands {
    let model: AppModel
    let browser: Browser

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Group {
                Button("Novo lançamento", action: model.newEntry).keyboardShortcut("n")
                Button("Compra no cartão", action: model.newPurchase)
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Mensalidade", action: model.newMonthlyExpense)
                    .keyboardShortcut("n", modifiers: [.command, .option])
                Button("Nova cobrança") { model.sheet = .debt(DebtDraft()) }
                    .keyboardShortcut("n", modifiers: [.command, .control])
                Divider()
                Button("Atualizar saldo", action: model.reportBalance)
            }
            .disabled(model.data == nil || model.sheet != nil)
        }
        CommandGroup(after: .textEditing) {
            Button("Buscar", action: browser.focusSearch)
                .keyboardShortcut("f")
                .disabled(model.data == nil || browser.area == .simulation)
        }
        CommandMenu("Ir") {
            Button("Meus gastos") { browser.place = .expenses }.keyboardShortcut("1")
            Button("Cartões") { browser.place = .cards }.keyboardShortcut("2")
            Button("A receber") { browser.place = .receivables }.keyboardShortcut("3")
            Button("Simular compra") { browser.place = .simulation }.keyboardShortcut("4")
            Divider()
            Button("Mês anterior") { model.month = model.month + -1 }.keyboardShortcut("[")
            Button("Próximo mês") { model.month = model.month + 1 }.keyboardShortcut("]")
            Button("Mês atual") { model.month = model.current }
                .keyboardShortcut("0")
                .disabled(model.month == model.current)
            Divider()
            Button("Atualizar dados") { Task { await model.refresh() } }
                .keyboardShortcut("r")
                .disabled(!model.isSignedIn)
        }
    }
}
