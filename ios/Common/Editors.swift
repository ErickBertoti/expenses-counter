import FinanceCore
import SwiftUI

/// Lançamento, saldo, recebimento, pagamento de fatura e limite.
struct EntryEditor: View {
    @State var draft: EntryDraft
    let fromShopping: Bool
    private let original: EntryDraft
    @Environment(AppModel.self) private var model

    init(draft: EntryDraft, fromShopping: Bool) {
        _draft = State(initialValue: draft)
        original = draft
        self.fromShopping = fromShopping
    }

    var body: some View {
        EditorSheet(title: title, hasChanges: draft != original) {
            try await model.service.apply(draft.change(), photos: draft.photos)
            #if os(iOS)
            if fromShopping { await model.finishShopping() }
            #endif
        } fields: {
            Section {
                if draft.isDaily {
                    Picker("Tipo", selection: $draft.kind) {
                        Text("Saída").tag(EntryDraft.Kind.expense)
                        Text("Entrada").tag(EntryDraft.Kind.income)
                    }
                    .pickerStyle(.segmented)
                }
                AmountField(
                    title: "Valor (R$)", text: $draft.amount, allowsNegative: draft.kind == .balance)
                if draft.isDaily {
                    TextField("Descrição", text: $draft.description, prompt: .example("Descrição", "Almoço"))
                    Picker("Categoria", selection: $draft.category) {
                        if draft.category == nil { Text("Escolha").tag(FinanceCore.Category?.none) }
                        ForEach(FinanceCore.Category.allCases) { Text($0.rawValue).tag(Optional($0)) }
                    }
                    .tint(.mutedInk)
                }
            } footer: {
                if let context { Text(context).foregroundStyle(.mutedInk) }
            }
            if draft.isDaily && draft.kind == .expense {
                SplitSection(
                    split: $draft.split, total: Money.parse(draft.amount),
                    people: model.data?.receivables.knownPeople ?? [])
            }
            if draft.kind != .limit { when }
            if draft.isDaily { PhotosSection(photos: $draft.photos) }
            if draft.kind == .payment {
                Section { Toggle("Quitar mesmo se pagar menos que o previsto", isOn: $draft.settles) }
            }
            if draft.canDelete {
                DeleteSection(title: "Excluir \(noun)", warning: deleteWarning) {
                    try await model.service.apply(draft.deletion)
                }
            }
        }
    }

    private var when: some View {
        Section {
            DatePicker(
                "Quando", selection: $draft.date, in: ...Date.now,
                displayedComponents: draft.included ? .date : [.date, .hourAndMinute])
            if let observation = draft.observation {
                Toggle(
                    "Já estava no saldo que informei às \(observation.occurredAt.dropFirst(11).prefix(5))",
                    isOn: $draft.included)
            }
        } footer: {
            Text("Horário de São Paulo.").foregroundStyle(.mutedInk)
        }
    }

    private var noun: String {
        if draft.receipt != nil { return "recebimento" }
        return switch draft.kind {
        case .expense, .income: "lançamento"
        case .payment: "pagamento"
        case .balance: "saldo"
        case .limit: "limite"
        }
    }

    private var title: String {
        if draft.isEditing { return "Editar \(noun)" }
        return switch draft.kind {
        case .limit: "Definir limite"
        case .balance: "Informar saldo"
        default: "Novo \(noun)"
        }
    }

    private var context: String? {
        if let receipt = draft.receipt { return receipt.label }
        switch draft.kind {
        case .payment:
            let card = model.data?.cards.first { $0.id == draft.cardID }?.name ?? "Cartão"
            return "\(card) · fatura de \(draft.month.label.lowercased()). Só registra; nada é pago no banco."
        case .limit:
            return "Vale de \(draft.month.label.lowercased()) em diante, até você mudar."
        case .balance:
            return "O valor que aparece no app do banco agora."
        default:
            return nil
        }
    }

    private var deleteWarning: String {
        if draft.kind == .limit { return "Se houver um limite de um mês anterior, ele volta a valer." }
        return original.split.rows.isEmpty
            ? "Os totais serão recalculados."
            : "A divisão e o que as pessoas te devem por ela também somem."
    }
}

struct SalaryEditor: View {
    @State var draft: SalaryDraft
    private let original: SalaryDraft
    @Environment(AppModel.self) private var model

    init(draft: SalaryDraft) {
        _draft = State(initialValue: draft)
        original = draft
    }

    var body: some View {
        EditorSheet(
            title: draft.isEditing ? "Editar salário" : "Informar salário", hasChanges: draft != original
        ) {
            try await model.service.apply(draft.change())
        } fields: {
            Section {
                AmountField(title: "Valor (R$)", text: $draft.amount)
                Picker("Dia em que cai", selection: $draft.day) {
                    ForEach(1...31, id: \.self) { Text(String($0)) }
                }
                .tint(.mutedInk)
            } footer: {
                Text(
                    "Soma em “Após as contas do mês” até você informar um saldo a partir desse dia ou "
                        + "lançar uma entrada com a categoria Salário."
                )
                .foregroundStyle(.mutedInk)
            }
            if draft.isEditing {
                DeleteSection(
                    title: "Excluir salário", warning: "A previsão volta a contar só com o saldo."
                ) {
                    try await model.service.apply(.removeSalary)
                }
            }
        }
    }
}

struct DebtEditor: View {
    @State var draft: DebtDraft
    private let original: DebtDraft
    @Environment(AppModel.self) private var model

    init(draft: DebtDraft) {
        _draft = State(initialValue: draft)
        original = draft
    }

    var body: some View {
        EditorSheet(
            title: draft.debtID == nil ? "Nova cobrança" : "Editar cobrança",
            hasChanges: draft != original
        ) {
            try await model.service.apply(draft.change())
        } fields: {
            Section {
                AmountField(title: "Valor (R$)", text: $draft.amount)
                PersonField(
                    placeholder: "Quem te deve", name: $draft.person,
                    people: model.data?.receivables.knownPeople ?? [])
                TextField("Do quê", text: $draft.description, prompt: .example("Do quê", "Uber da festa"))
                DayField(title: "Desde quando", day: draft.since, upToToday: true) { draft.since = $0 }
            }
            if let id = draft.debtID {
                DeleteSection(
                    title: "Excluir cobrança",
                    warning: "Essa pessoa deixa de aparecer como devendo este valor."
                ) {
                    try await model.service.apply(.deleteDebt(id: id))
                }
            }
        }
    }
}

struct PurchaseEditor: View {
    @State var draft: PurchaseDraft
    let fromShopping: Bool
    private let original: PurchaseDraft
    @Environment(AppModel.self) private var model

    init(draft: PurchaseDraft, fromShopping: Bool) {
        _draft = State(initialValue: draft)
        original = draft
        self.fromShopping = fromShopping
    }

    var body: some View {
        EditorSheet(
            title: draft.purchaseID == nil ? "Nova compra" : "Editar compra",
            hasChanges: draft != original
        ) {
            try await model.service.save(draft.change(), photos: draft.photos)
            #if os(iOS)
            if fromShopping { await model.finishShopping() }
            #endif
        } fields: {
            Section {
                AmountField(title: "Valor total (R$)", text: $draft.amount)
                TextField(
                    "Descrição", text: $draft.description, prompt: .example("Descrição", "Notebook, viagem"))
                CardField(
                    cards: (model.data?.cards ?? []).selectable(including: original.cardID),
                    selection: draft.cardID
                ) {
                    draft.setCard($0)
                } add: {
                    draft.add($0)
                }
            }
            Section {
                DayField(title: "Data da compra", day: draft.purchaseDate) { draft.setPurchaseDate($0) }
                Stepper(value: $draft.installmentCount, in: 1...Installments.maxCount) {
                    HStack {
                        Text("Parcelas")
                        Spacer()
                        TextField("1", value: $draft.installmentCount, format: .number)
                            .labelsHidden()
                            .countKeyboard()
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .accessibilityLabel("Número de parcelas")
                    }
                }
                MonthField(
                    title: "1ª parcela",
                    month: Binding(get: { draft.firstMonth }, set: { draft.setFirstMonth($0) }))
                if let month = draft.suggestedMonth, month != draft.firstMonth {
                    Button("Usar \(month.label.lowercased()), pelo fechamento do cartão") {
                        draft.useSuggestion()
                    }
                    .formActionStyle()
                    .font(.minor)
                    .foregroundStyle(.brand)
                }
            } footer: {
                Text(installments).foregroundStyle(.mutedInk)
            }
            SplitSection(
                split: $draft.split, total: Money.parse(draft.amount),
                people: model.data?.receivables.knownPeople ?? [])
            Section {
                TextField("Observações (opcional)", text: $draft.notes, axis: .vertical).lineLimit(2...5)
            }
            PhotosSection(photos: $draft.photos)
        }
    }

    private var installments: String {
        guard let total = Money.parse(draft.amount), total > 0,
            (1...Installments.maxCount).contains(draft.installmentCount),
            let first = Installments.split(total, into: draft.installmentCount).first
        else { return "O mês da 1ª parcela é quando a compra começa a pesar no total." }
        let end = draft.firstMonth + (draft.installmentCount - 1)
        return draft.installmentCount == 1
            ? "\(Money.format(first)) em \(end.label.lowercased())."
            : "\(draft.installmentCount)x de \(Money.format(first)), até \(end.label.lowercased())."
    }
}

struct MonthlyExpenseEditor: View {
    @State var draft: MonthlyExpenseDraft
    private let original: MonthlyExpenseDraft
    @Environment(AppModel.self) private var model

    init(draft: MonthlyExpenseDraft) {
        _draft = State(initialValue: draft)
        original = draft
    }

    var body: some View {
        EditorSheet(
            title: draft.expenseID == nil ? "Nova mensalidade" : "Editar mensalidade",
            hasChanges: draft != original
        ) {
            try await model.service.save(draft.change())
        } fields: {
            Section {
                AmountField(title: "Valor mensal (R$)", text: $draft.amount)
                TextField(
                    "Descrição", text: $draft.description, prompt: .example("Descrição", "Academia"))
                CardField(
                    cards: (model.data?.cards ?? []).selectable(including: original.cardID),
                    selection: draft.cardID
                ) {
                    draft.cardID = $0
                } add: {
                    draft.cardID = $0.id
                }
            }
            Section {
                MonthField(title: "Mês inicial", month: $draft.startMonth)
                Toggle(
                    "Tem mês final",
                    isOn: Binding(
                        get: { draft.endMonth != nil },
                        set: { draft.endMonth = $0 ? max(draft.startMonth, Clock.month()) : nil }))
                if let end = draft.endMonth {
                    MonthField(
                        title: "Mês final", month: Binding(get: { end }, set: { draft.endMonth = $0 }))
                }
            }
            Section {
                TextField("Observações (opcional)", text: $draft.notes, axis: .vertical).lineLimit(2...5)
            }
        }
    }
}
