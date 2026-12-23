import FinanceCore
import SwiftUI

struct ReceivablesPage: View {
    let summary: ReceivablesSummary
    @Environment(AppModel.self) private var model
    @Environment(Browser.self) private var browser

    var body: some View {
        let groups = shown
        Page {
            Columns(sideWidth: 300, sideFirst: true) {
                if summary.people.isEmpty {
                    empty
                } else if groups.isEmpty {
                    ContentUnavailableView.search(text: browser.search)
                }
                ForEach(groups, id: \.person) { group in
                    Panel {
                        HStack(spacing: 12) {
                            Avatar(name: group.person)
                            Text(group.person).font(.title3.weight(.semibold))
                            Spacer()
                            Text(Money.format(group.open)).font(.title3.weight(.semibold)).monospacedDigit()
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                        DividedList(items: group.items) { ReceivableRow(item: $0) }
                    }
                }
                if browser.person == nil, browser.search.isEmpty, !summary.settled.isEmpty {
                    SettledPanel(items: summary.settled)
                }
            } side: {
                Panel(style: .brand) {
                    Label("Total a receber", systemImage: "person.2").font(.headline)
                    Metric(cents: summary.open)
                    Text(subtitle).font(.callout)
                }
                if !summary.people.isEmpty { people }
            }
        }
    }

    /// A pessoa escolhida, ou todas, com o que a busca encontrou.
    private var shown: [Group] {
        summary.people
            .filter { browser.person == nil || $0.person == browser.person }
            .compactMap { group in
                let query = browser.search.trimmingCharacters(in: .whitespaces)
                let items =
                    query.isEmpty || group.person.localizedStandardContains(query)
                    ? group.items : group.items.filter { $0.label.localizedStandardContains(query) }
                return items.isEmpty ? nil : Group(person: group.person, open: group.open, items: items)
            }
    }

    private struct Group {
        let person: String
        let open: Int
        let items: [ReceivablesSummary.Item]
    }

    private var people: some View {
        Panel {
            PanelTitle("Quem te deve")
            ForEach(summary.people, id: \.person) { group in
                let isSelected = browser.person == group.person
                Button {
                    browser.place = isSelected ? .receivables : .person(group.person)
                } label: {
                    VStack(spacing: 8) {
                        HStack(spacing: 10) {
                            Avatar(name: group.person, isSelected: isSelected)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(group.person).fontWeight(isSelected ? .semibold : .medium)
                                Text(group.items.count == 1 ? "1 item" : "\(group.items.count) itens")
                                    .font(.callout)
                                    .foregroundStyle(.mutedInk)
                            }
                            Spacer()
                            Text(Money.format(group.open)).fontWeight(.medium).monospacedDigit()
                        }
                        GeometryReader { area in
                            Capsule().fill(.muted)
                            Capsule().fill(.chart)
                                .frame(width: area.size.width * Double(group.open) / Double(max(1, summary.open)))
                        }
                        .frame(height: 5)
                        .accessibilityHidden(true)
                    }
                    .padding(.vertical, 6)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .highlightsUnderPointer()
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityHint(isSelected ? "Mostra todas as pessoas" : "Mostra só esta pessoa")
            }
        }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("Ninguém te deve nada", systemImage: "checkmark.circle")
        } description: {
            Text(
                "Para dividir um gasto ou uma compra no cartão, use “Dividir com alguém” ao registrar. "
                    + "Para algo que não está registrado, use “Nova cobrança”.")
        } actions: {
            Button("Nova cobrança") { model.sheet = .debt(DebtDraft()) }
        }
    }

    private var subtitle: String {
        switch summary.people.count {
        case 0: "Ninguém te deve nada no momento."
        case 1: "De 1 pessoa"
        default: "De \(summary.people.count) pessoas"
        }
    }
}

/// As iniciais de uma pessoa.
private struct Avatar: View {
    let name: String
    var isSelected = false

    var body: some View {
        Text(name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased())
            .font(.callout.weight(.semibold))
            .frame(width: 34, height: 34)
            .foregroundStyle(isSelected ? .onBrand : .ink)
            .background(isSelected ? .brand : .muted, in: .circle)
            .accessibilityHidden(true)
    }
}
