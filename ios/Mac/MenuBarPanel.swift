import FinanceCore
import SwiftUI

/// O que aparece ao clicar no ícone da barra de menus.
struct MenuBarPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(Browser.self) private var browser

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let data = model.data {
                let summary = data.month(model.current, current: model.current).summary
                balance(summary)
                bills(summary)
                QuickExpense(balances: summary.balances)
            } else {
                Text(model.isSignedIn ? model.loadProblem ?? "Buscando seus dados…" : "Entre na sua conta para ver os valores.")
                    .foregroundStyle(.mutedInk)
            }
            HStack {
                Button(model.isSignedIn ? "Abrir Despesas" : "Entrar") { browser.showWindow() }
                Spacer()
                if let date = model.updatedAt {
                    Text("Atualizado às \(Clock.time(date).dropFirst(11).prefix(5))")
                        .font(.small)
                        .foregroundStyle(.mutedInk)
                }
                Button("Encerrar", systemImage: "power") { NSApp.terminate(nil) }
                    .labelStyle(.iconOnly)
                    .help("Encerrar o Despesas")
            }
            .buttonStyle(.borderless)
        }
        .padding(16)
        .frame(width: 330)
        .foregroundStyle(.ink)
        .background(.page)
        .task { await model.becomeActive() }
    }

    private func balance(_ summary: MonthSummary) -> some View {
        Panel(style: .brand) {
            HStack(alignment: .top) {
                figure("Saldo agora", summary.estimated)
                Spacer()
                figure("Após as contas", summary.afterBills)
            }
        }
    }

    private func figure(_ title: String, _ cents: Int?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout)
            Text(cents.map(Money.format) ?? "—")
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func bills(_ summary: MonthSummary) -> some View {
        let open = summary.bills.filter { $0.open > 0 }
        VStack(alignment: .leading, spacing: 6) {
            Text(open.isEmpty ? "Nenhuma fatura em aberto neste mês" : "Faturas em aberto")
                .font(.callout)
                .foregroundStyle(.mutedInk)
            ForEach(open) { bill in
                Button {
                    browser.place = .expenses
                    browser.showWindow()
                    model.open(.pay(cardID: bill.id, month: model.current))
                } label: {
                    HStack {
                        Text(bill.invoice.card.name).fontWeight(.medium)
                        if let due = bill.invoice.dueDate {
                            let isLate = due < Clock.today()
                            Text("\(isLate ? "venceu" : "vence") \(CivilDate.shortLabel(due))")
                                .foregroundStyle(isLate ? .danger : .mutedInk)
                        }
                        Spacer()
                        Text(Money.format(bill.open)).monospacedDigit()
                    }
                    .padding(.vertical, 2)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .highlightsUnderPointer()
                .accessibilityHint("Registra o pagamento")
            }
        }
    }
}

/// Um gasto sem abrir a janela. Usa as mesmas regras do formulário completo.
private struct QuickExpense: View {
    let balances: [Entry]
    @Environment(AppModel.self) private var model
    @State private var amount = ""
    @State private var text = ""
    @State private var category: FinanceCore.Category?
    @State private var problem: String?
    @State private var saved: String?
    @State private var busy = false
    @FocusState private var typesAmount: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Gasto rápido").font(.headline)
            HStack {
                TextField("Valor", text: $amount, prompt: Text("0,00"))
                    .frame(width: 88)
                    .monospacedDigit()
                    .focused($typesAmount)
                TextField("Descrição", text: $text, prompt: Text("Ex.: Almoço"))
            }
            HStack {
                Picker("Categoria", selection: $category) {
                    Text("Categoria").tag(FinanceCore.Category?.none)
                    ForEach(FinanceCore.Category.allCases) {
                        Label($0.rawValue, systemImage: $0.symbol).tag(Optional($0))
                    }
                }
                .labelsHidden()
                Button(busy ? "Salvando…" : "Salvar", action: save)
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || amount.isEmpty)
            }
            if let problem { Text(problem).font(.callout).foregroundStyle(.danger) }
            if let saved { Label(saved, systemImage: "checkmark").font(.callout).foregroundStyle(.positive) }
        }
        .textFieldStyle(.roundedBorder)
        .onSubmit(save)
        .onChange(of: amount) { if !amount.isEmpty { saved = nil } }
    }

    private func save() {
        guard !busy, !amount.isEmpty else { return }
        var draft = EntryDraft(kind: .expense, month: model.current, balances: balances)
        draft.amount = amount
        draft.description = text
        draft.category = category
        busy = true
        Task {
            problem = await model.save { try await model.service.apply(draft.change()) }
            busy = false
            guard problem == nil else { return }
            saved = "\(Money.parse(amount).map(Money.format) ?? amount) em \(category?.rawValue ?? "")"
            amount = ""
            text = ""
            typesAmount = true
        }
    }
}
