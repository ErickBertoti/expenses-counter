import FinanceCore
import SwiftUI

/// Um formulário em folha, com Cancelar, Salvar e o erro no topo.
struct EditorSheet<Fields: View>: View {
    let title: String
    let hasChanges: Bool
    /// No lugar de só fechar esta folha, quando ela abriu por cima de outra.
    var afterSaving: (() -> Void)?
    let save: () async throws -> Void
    @ViewBuilder let fields: Fields

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var problem: String?
    @State private var confirmsDiscard = false

    var body: some View {
        NavigationStack {
            Form {
                if let problem {
                    Section { Text(problem).foregroundStyle(.danger) }
                        .listRowBackground(Color.panel)
                }
                fields.listRowBackground(Color.panel)
            }
            .environment(\.submitChange, SubmitChange { send($0) })
            .disabled(busy)
            .scrollContentBackground(.hidden)
            .background(.page)
            .scrollDismissesKeyboard(.interactively)
            .formTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar", systemImage: "xmark", role: .cancel) {
                        if hasChanges { confirmsDiscard = true } else { dismiss() }
                    }
                    .sheetButtonStyle()
                    .disabled(busy)
                    .confirmationDialog(
                        "Descartar o que você digitou?", isPresented: $confirmsDiscard,
                        titleVisibility: .visible
                    ) {
                        Button("Descartar", role: .destructive) { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if busy {
                        ProgressView()
                    } else {
                        Button("Salvar") { send(save) }.fontWeight(.semibold)
                    }
                }
            }
        }
        .formSheet()
        .interactiveDismissDisabled(busy || hasChanges)
        .sensoryFeedback(.error, trigger: problem) { $1 != nil }
    }

    private func send(_ write: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        problem = nil
        Task {
            problem = await model.save(write)
            busy = false
            guard problem == nil else { return }
            if let afterSaving { afterSaving() } else { dismiss() }
        }
    }
}

/// Envia outra gravação pelo mesmo formulário, como a exclusão.
struct SubmitChange {
    var action: (@escaping () async throws -> Void) -> Void = { _ in }
    func callAsFunction(_ write: @escaping () async throws -> Void) { action(write) }
}

extension EnvironmentValues {
    @Entry var submitChange = SubmitChange()
}

struct DeleteSection: View {
    let title: String
    let warning: String
    let delete: () async throws -> Void

    @Environment(\.submitChange) private var submit
    @State private var confirms = false

    var body: some View {
        Section {
            Button(title, role: .destructive) { confirms = true }
                .formActionStyle()
                .foregroundStyle(.danger)
                .confirmationDialog(title + "?", isPresented: $confirms, titleVisibility: .visible) {
                    Button("Excluir", role: .destructive) { submit(delete) }
                } message: {
                    Text(warning)
                }
        }
    }
}

struct AmountField: View {
    let title: String
    @Binding var text: String
    var allowsNegative = false
    var focusesOnOpen = true
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            TextField(title, text: $text, prompt: Text(allowsNegative ? "-50,00" : "0,00"))
                .labelsHidden()
                .amountKeyboard(allowsNegative: allowsNegative)
                .multilineTextAlignment(.trailing)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .focused($focused)
                .accessibilityLabel(title)
        }
        .onAppear { if focusesOnOpen && text.isEmpty { focused = true } }
    }
}

/// Escolhe mês e ano. O sistema só oferece a escolha de um dia inteiro.
struct MonthField: View {
    let title: String
    @Binding var month: Month

    var body: some View {
        AdaptiveRow {
            Text(title)
            Spacer()
            HStack {
                Picker("Mês", selection: $month) {
                    ForEach(1...12, id: \.self) { number in
                        let option = month + (number - month.number)
                        Text(option.name).tag(option)
                    }
                }
                Picker("Ano", selection: $month) {
                    let current = Clock.month()
                    let years = min(current.year - 10, month.year)...max(current.year + 10, month.year)
                    ForEach(years, id: \.self) { year in
                        Text(String(year)).tag(month + (year - month.year) * 12)
                    }
                }
            }
            // Sem isto, "Dezembro" quebra em duas linhas.
            .fixedSize()
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .tint(.mutedInk)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

struct InstallmentsField: View {
    @Binding var count: Int

    var body: some View {
        Stepper(value: $count, in: 1...Installments.maxCount) {
            HStack {
                Text("Parcelas").lineLimit(1).minimumScaleFactor(0.6)
                Spacer()
                TextField("1", value: $count, format: .number)
                    .labelsHidden()
                    .countKeyboard()
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .accessibilityLabel("Número de parcelas")
            }
        }
    }
}

/// O fim de uma mensalidade, que pode não ter um.
struct EndMonthField: View {
    let start: Month
    @Binding var end: Month?

    var body: some View {
        Toggle(
            "Tem mês final",
            isOn: Binding(get: { end != nil }, set: { end = $0 ? max(start, Clock.month()) : nil }))
        if let month = end {
            MonthField(title: "Mês final", month: Binding(get: { month }, set: { end = $0 }))
        }
    }
}

struct CardField: View {
    let cards: [Card]
    let selection: String
    let select: (String) -> Void
    /// Recebe o cartão criado sem sair do formulário.
    let add: (Card) -> Void

    private static let newCard = "novo"
    @State private var createsCard = false
    /// Aparecem na lista antes de os dados serem buscados de novo.
    @State private var created: [Card] = []

    var body: some View {
        let known = Set(cards.map(\.id))
        let selection = Binding(
            get: { selection },
            set: { if $0 == Self.newCard { createsCard = true } else { select($0) } })
        Picker("Cartão", selection: selection) {
            ForEach(cards + created.filter { !known.contains($0.id) }) { card in
                Text(card.isArchived ? "\(card.name) (arquivado)" : card.name).tag(card.id)
            }
            Section { Label("Novo cartão…", systemImage: "plus").tag(Self.newCard) }
        }
        .tint(.mutedInk)
        .sheet(isPresented: $createsCard) {
            CardEditor(draft: CardDraft()) { card in
                created.append(card)
                add(card)
            }
            .tint(.brand)
            .foregroundStyle(.ink)
        }
    }
}

/// Um campo de data `AAAA-MM-DD`.
struct DayField: View {
    let title: String
    let day: String
    var upToToday = false
    let select: (String) -> Void

    var body: some View {
        let selection = Binding(
            get: { Clock.date(day + "T12:00:00.000") ?? .now }, set: { select(Clock.today($0)) })
        if upToToday {
            DatePicker(title, selection: selection, in: ...Date.now, displayedComponents: .date)
        } else {
            DatePicker(title, selection: selection, displayedComponents: .date)
        }
    }
}

/// Sugere nomes já usados, para manter um grupo por pessoa.
struct PersonField: View {
    let placeholder: String
    @Binding var name: String
    let people: [String]

    var body: some View {
        HStack {
            TextField(placeholder, text: $name, prompt: Text(placeholder))
                .labelsHidden()
                .capitalizesNames()
                .autocorrectionDisabled()
            if !people.isEmpty {
                Menu("Pessoas já usadas", systemImage: "person.crop.circle.badge.checkmark") {
                    ForEach(people, id: \.self) { person in Button(person) { name = person } }
                }
                .labelStyle(.iconOnly)
                .foregroundStyle(.brand)
                .iconMenuStyle()
            }
        }
    }
}

/// "Dividir com alguém", com a parte de cada pessoa calculada ao digitar.
struct SplitSection: View {
    @Binding var split: SplitDraft
    let total: Int?
    let people: [String]

    var body: some View {
        let result = split.resolve(total: total)
        Section {
            if split.rows.isEmpty {
                Button("Dividir com alguém", systemImage: "person.2") { split.rows.append(.init()) }
                    .formActionStyle()
                    .foregroundStyle(.brand)
            } else {
                Picker("Como dividir", selection: mode) {
                    Text("Partes iguais").tag(SplitDraft.Mode.equal)
                    Text("Valor").tag(SplitDraft.Mode.amount)
                    Text("%").tag(SplitDraft.Mode.percent)
                }
                .pickerStyle(.segmented)
                ForEach($split.rows) { $row in
                    let index = split.rows.firstIndex { $0.id == row.id }
                    let cents = index.flatMap { result.amounts.indices.contains($0) ? result.amounts[$0] : nil }
                    HStack {
                        PersonField(placeholder: "Nome", name: $row.person, people: people)
                        if split.mode != .equal {
                            TextField(
                                "Parte", text: $row.value, prompt: Text(split.mode == .percent ? "50%" : "0,00")
                            )
                            .labelsHidden()
                            .amountKeyboard()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 72)
                            .accessibilityLabel("Parte de \(row.person)")
                        }
                        if split.mode != .amount {
                            Text(cents.map(Money.format) ?? "—")
                                .monospacedDigit()
                                .foregroundStyle(.mutedInk)
                        }
                        #if os(macOS)
                        Button("Tirar \(row.person)", systemImage: "minus.circle") {
                            split.rows.removeAll { $0.id == row.id }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Tirar da divisão")
                        #endif
                    }
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                    .swipeActions {
                        Button("Tirar", role: .destructive) { split.rows.removeAll { $0.id == row.id } }
                    }
                }
                Button("Mais uma pessoa", systemImage: "plus") { split.rows.append(.init()) }
                    .formActionStyle()
                    .foregroundStyle(.brand)
                    .disabled(split.rows.count >= SplitDraft.maxPeople)
                Button("Não dividir", systemImage: "xmark", role: .destructive) { split.rows = [] }
                    .formActionStyle()
                    .foregroundStyle(.danger)
            }
        } header: {
            if !split.rows.isEmpty { Text("Dividido entre \(split.rows.count + 1)") }
        } footer: {
            if !split.rows.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        "Sua parte: \(result.own.flatMap { $0 < 0 ? nil : Money.format($0) } ?? "—") · "
                            + "A receber: \(Money.format(result.owed))")
                    #if os(iOS)
                    Text("Deslize um nome para tirá-lo da divisão.")
                    #endif
                }
                .foregroundStyle(.mutedInk)
            }
        }
    }

    /// Trocar o modo limpa os valores, que mudam de sentido.
    private var mode: Binding<SplitDraft.Mode> {
        Binding {
            split.mode
        } set: { mode in
            split.mode = mode
            for index in split.rows.indices { split.rows[index].value = "" }
        }
    }
}
