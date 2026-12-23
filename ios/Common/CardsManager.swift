import FinanceCore
import SwiftUI

/// Criar, editar, arquivar e excluir cartões, e escolher o padrão.
struct CardsManager: View {
    @Environment(AppModel.self) private var model
    @State private var deleting: Card?
    @State private var problem: String?
    @State private var busy = false
    #if os(iOS)
    private static let top: CGFloat = 0
    #else
    private static let top: CGFloat = 20
    #endif

    var body: some View {
        let cards = model.data?.cards ?? []
        let usage = model.data?.cardUsage ?? [:]
        ScrollView {
            VStack(spacing: 16) {
                Text(
                    "O cartão padrão já vem escolhido nas compras novas. Arquivar tira o cartão dos "
                        + "formulários sem apagar o histórico. Só dá para excluir um cartão sem lançamentos."
                )
                .font(.minor)
                .foregroundStyle(.mutedInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let problem {
                    Panel(style: .notice) { Text(problem) }
                }
                ForEach(cards.filter { !$0.isArchived } + cards.filter(\.isArchived)) { card in
                    row(card, usage: usage[card.id] ?? 0)
                }
            }
            .padding(.horizontal)
            .padding(.top, Self.top)
            .padding(.bottom, 24)
        }
        .disabled(busy)
        .background(.page)
        .navigationTitle("Meus cartões")
        .inlineTitle()
        .toolbar {
            Button("Novo cartão", systemImage: "plus") { model.sheet = .card(CardDraft()) }
        }
        .confirmationDialog(
            "Excluir o cartão \(deleting?.name ?? "")?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { card in
            Button("Excluir cartão", role: .destructive) {
                change { try await model.service.deleteCard(card.id) }
            }
        } message: { _ in
            Text("Essa ação não pode ser desfeita.")
        }
    }

    private func row(_ card: Card, usage: Int) -> some View {
        Panel {
            HStack(spacing: 12) {
                Image(systemName: "creditcard").foregroundStyle(.mutedInk)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(card.name).font(.headline)
                        if card.isDefault { Tag(text: "Padrão") }
                        if card.isArchived { Tag(text: "Arquivado") }
                    }
                    Text(card.scheduleLabel.isEmpty ? "Sem dia de fechamento" : card.scheduleLabel)
                        .font(.minor)
                        .foregroundStyle(.mutedInk)
                    Text(usage == 0 ? "Nenhum lançamento" : usage == 1 ? "1 lançamento" : "\(usage) lançamentos")
                        .font(.small)
                        .foregroundStyle(.mutedInk)
                }
                Spacer()
                Menu {
                    actions(card, usage: usage).tint(.primary)
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 44, height: 44)
                        .background(.muted, in: .circle)
                }
                .iconMenuStyle()
                .accessibilityLabel("Opções de \(card.name)")
            }
        }
    }

    @ViewBuilder private func actions(_ card: Card, usage: Int) -> some View {
        Button("Editar", systemImage: "pencil") { model.sheet = .card(CardDraft(card)) }
        if !card.isDefault {
            if !card.isArchived {
                Button("Tornar padrão", systemImage: "star") {
                    change { try await model.service.setDefaultCard(card.id) }
                }
            }
            Button(
                card.isArchived ? "Desarquivar" : "Arquivar",
                systemImage: card.isArchived ? "arrow.uturn.up" : "archivebox"
            ) {
                change { try await model.service.setCard(card.id, archived: !card.isArchived) }
            }
            if usage == 0 {
                Button("Excluir", systemImage: "trash", role: .destructive) { deleting = card }
            }
        }
    }

    private func change(_ write: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            problem = await model.save(write)
            busy = false
        }
    }
}

struct CardEditor: View {
    #if os(iOS)
    private static let reminder = "hoje” na Dynamic Island."
    #else
    private static let reminder = "hoje”."
    #endif

    @State var draft: CardDraft
    private let original: CardDraft
    private let saved: (Card) -> Void
    @Environment(AppModel.self) private var model

    init(draft: CardDraft, saved: @escaping (Card) -> Void = { _ in }) {
        _draft = State(initialValue: draft)
        original = draft
        self.saved = saved
    }

    var body: some View {
        EditorSheet(
            title: draft.cardID == nil ? "Novo cartão" : "Editar cartão", hasChanges: draft != original
        ) {
            saved(try await model.service.save(draft.change()))
        } fields: {
            Section {
                TextField("Nome", text: $draft.name, prompt: .example("Nome", "Nubank, cartão da mãe"))
                    .capitalizesNames()
            }
            Section {
                day("Fecha dia", $draft.closingDay)
                day("Vence dia", $draft.dueDay)
            } footer: {
                Text(
                    "O fechamento sugere o mês da 1ª parcela. O vencimento ativa o aviso “Fatura vence "
                        + Self.reminder
                )
                .foregroundStyle(.mutedInk)
            }
        }
    }

    private func day(_ title: String, _ selection: Binding<Int?>) -> some View {
        Picker(title, selection: selection) {
            Text("Não informado").tag(Int?.none)
            ForEach(1...31, id: \.self) { Text(String($0)).tag(Optional($0)) }
        }
        .tint(.mutedInk)
    }
}
