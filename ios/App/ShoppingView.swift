import FinanceCore
import SwiftUI

/// Modo compras: soma os itens enquanto você compra e mostra quanto resta do limite.
struct ShoppingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @State private var name = ""
    @State private var problem: String?
    @State private var confirmsDiscard = false
    @FocusState private var typesAmount: Bool

    var body: some View {
        NavigationStack {
            Form {
                if let record = model.shopping {
                    Group {
                        total(record)
                        newItem
                        if !record.session.items.isEmpty { items(record.session) }
                        finish(record.session)
                    }
                    .listRowBackground(Color.panel)
                }
            }
            .scrollContentBackground(.hidden)
            .background(.page)
            .navigationTitle("Modo compras")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Continuar depois", systemImage: "chevron.down") { dismiss() }
                }
            }
        }
        .onAppear { typesAmount = true }
        .sensoryFeedback(.increase, trigger: model.shopping?.session.items.count)
    }

    private func total(_ record: ShoppingRecord) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Metric(cents: record.session.total)
                if let free = record.free {
                    let left = free - record.session.total
                    Text(
                        left < 0
                            ? "Passou \(Money.format(-left)) do limite do mês"
                            : "Restam \(Money.format(left)) do limite do mês"
                    )
                    .foregroundStyle(left < 0 ? .danger : .mutedInk)
                }
            }
            .animation(.snappy, value: record)
        }
    }

    private var newItem: some View {
        Section {
            HStack {
                TextField("0,00", text: $amount)
                    .keyboardType(.decimalPad)
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .focused($typesAmount)
                    .accessibilityLabel("Valor do item em reais")
                TextField("Item (opcional)", text: $name)
                    .submitLabel(.done)
                    .onSubmit(add)
                Button("Adicionar item", systemImage: "plus.circle.fill", action: add)
                    .labelStyle(.iconOnly)
                    .font(.title)
                    .foregroundStyle(.brand)
                    .disabled(amount.isEmpty)
            }
        } footer: {
            if let problem { Text(problem).foregroundStyle(.danger) }
        }
    }

    private func items(_ session: ShoppingSession) -> some View {
        Section("\(session.items.count) \(session.items.count == 1 ? "item" : "itens")") {
            ForEach(session.items.reversed()) { item in
                HStack {
                    Text(item.name.isEmpty ? "Item" : item.name)
                    Spacer()
                    Text(Money.format(item.cents)).monospacedDigit()
                }
                .swipeActions {
                    Button("Tirar", role: .destructive) {
                        model.changeShopping { $0.remove(item.id) }
                    }
                }
            }
        }
    }

    private func finish(_ session: ShoppingSession) -> some View {
        Section {
            Button("Terminar e registrar como gasto", systemImage: "wallet.bifold") {
                model.registerShopping(onCard: false)
            }
            .disabled(session.items.isEmpty)
            Button("Terminar e registrar no cartão", systemImage: "creditcard") {
                model.registerShopping(onCard: true)
            }
            .disabled(session.items.isEmpty)
            Button("Descartar compras", systemImage: "trash", role: .destructive) {
                if session.items.isEmpty { discard() } else { confirmsDiscard = true }
            }
            .foregroundStyle(.danger)
            .confirmationDialog(
                "Descartar as compras?", isPresented: $confirmsDiscard, titleVisibility: .visible
            ) {
                Button("Descartar", role: .destructive, action: discard)
            } message: {
                Text("Nada será registrado.")
            }
        } footer: {
            Text("Você confere o valor antes de salvar. Compras no cartão não entram no limite do mês.")
                .foregroundStyle(.mutedInk)
        }
    }

    private func add() {
        var accepted = false
        model.changeShopping { accepted = $0.add(amount, name: name) }
        problem = accepted ? nil : "Informe um valor válido."
        guard accepted else { return }
        amount = ""
        name = ""
        typesAmount = true
    }

    private func discard() {
        dismiss()
        Task { await model.finishShopping() }
    }
}
