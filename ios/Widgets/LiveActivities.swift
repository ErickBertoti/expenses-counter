import ActivityKit
import FinanceCore
import SwiftUI
import WidgetKit

struct ShoppingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShoppingAttributes.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Modo compras", systemImage: "cart.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.brand)
                    Spacer()
                    Text(context.state.countLabel).font(.footnote).foregroundStyle(.mutedInk)
                }
                HStack(alignment: .lastTextBaseline) {
                    Text(Money.format(context.state.total))
                        .font(.title.weight(.semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Spacer()
                    LeftLabel(state: context.state)
                }
                ShoppingProgress(state: context.state)
                ShoppingButtons(canUndo: context.state.count > 0)
            }
            .padding(16)
            .foregroundStyle(.ink)
            .activityBackgroundTint(.panel)
            .widgetURL(AppLink.shopping.url)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 0) {
                        Label("Total", systemImage: "cart.fill").font(.caption).foregroundStyle(.secondary)
                        Text(Money.format(context.state.total))
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .minimumScaleFactor(0.7)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let left = context.state.left {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(left < 0 ? "Passou" : "Restam").font(.caption).foregroundStyle(.secondary)
                            Text(Money.format(abs(left)))
                                .font(.title3.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(left < 0 ? IslandColor.danger : .white)
                                .minimumScaleFactor(0.7)
                        }
                        .padding(.trailing, 4)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        if let item = context.state.lastItem {
                            Text("Último: \(item)").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        }
                        ShoppingButtons(canUndo: context.state.count > 0)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: "cart.fill").foregroundStyle(IslandColor.brand)
            } compactTrailing: {
                // Sem centavos: o espaço é pequeno e o valor exato está na versão expandida.
                Text(ShortMoney.format(context.state.left ?? context.state.total))
                    .monospacedDigit()
                    .foregroundStyle((context.state.left ?? 0) < 0 ? IslandColor.danger : .white)
            } minimal: {
                Image(systemName: "cart.fill").foregroundStyle(IslandColor.brand)
            }
            .widgetURL(AppLink.shopping.url)
            .keylineTint(IslandColor.brand)
        }
    }
}

extension ShoppingAttributes.ContentState {
    fileprivate var countLabel: String { count == 1 ? "1 item" : "\(count) itens" }
}

private struct LeftLabel: View {
    let state: ShoppingAttributes.ContentState

    var body: some View {
        if let left = state.left {
            Text(left < 0 ? "Passou \(Money.format(-left))" : "Restam \(Money.format(left))")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(left < 0 ? .danger : .mutedInk)
        }
    }
}

private struct ShoppingProgress: View {
    let state: ShoppingAttributes.ContentState

    var body: some View {
        if let progress = state.progress {
            ProgressView(value: progress)
                .tint((state.left ?? 0) < 0 ? .danger : .chart)
                .accessibilityLabel("Parte do limite usada")
        }
    }
}

private struct ShoppingButtons: View {
    let canUndo: Bool

    var body: some View {
        HStack {
            // Digitar um valor só é possível no app.
            Link(destination: AppLink.shopping.url) {
                Label("Adicionar", systemImage: "plus").activityButton(isMain: true)
            }
            Button(intent: UndoShoppingItem()) {
                Label("Desfazer", systemImage: "arrow.uturn.backward").activityButton(isMain: false)
            }
            .buttonStyle(.plain)
            .disabled(!canUndo)
            .opacity(canUndo ? 1 : 0.5)
        }
    }
}

struct DueBillsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DueBillsAttributes.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                Label(context.state.title(isPast: context.isStale), systemImage: "creditcard.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.brand)
                BillRows(bills: context.state.bills)
                Link(destination: context.attributes.link(context.state)) {
                    Label("Registrar pagamento", systemImage: "checkmark").activityButton(isMain: true)
                }
            }
            .padding(16)
            .foregroundStyle(.ink)
            .activityBackgroundTint(.panel)
            .widgetURL(context.attributes.link(context.state))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "creditcard.fill")
                        .font(.title2)
                        .foregroundStyle(IslandColor.brand)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.title(isPast: context.isStale)).font(.headline)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        BillRows(bills: context.state.bills)
                        Link(destination: context.attributes.link(context.state)) {
                            Label("Registrar pagamento", systemImage: "checkmark")
                                .activityButton(isMain: true)
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 6)
                }
            } compactLeading: {
                Image(systemName: "creditcard.fill").foregroundStyle(IslandColor.brand)
            } compactTrailing: {
                Text(ShortMoney.format(context.state.total)).monospacedDigit()
            } minimal: {
                Image(systemName: "creditcard.fill").foregroundStyle(IslandColor.brand)
            }
            .widgetURL(context.attributes.link(context.state))
            .keylineTint(IslandColor.brand)
        }
    }
}

extension DueBillsAttributes.ContentState {
    fileprivate func title(isPast: Bool) -> String {
        let name = bills.count == 1 ? "Fatura" : "\(bills.count) faturas"
        return isPast
            ? "\(name) em aberto" : bills.count == 1 ? "\(name) vence hoje" : "\(name) vencem hoje"
    }
}

private struct BillRows: View {
    let bills: [DueBillsAttributes.Bill]

    var body: some View {
        // Mais de três não cabem na altura da Dynamic Island.
        ForEach(bills.prefix(bills.count > 3 ? 2 : 3)) { bill in
            HStack {
                Text(bill.name).lineLimit(1)
                Spacer()
                Text(Money.format(bill.open)).fontWeight(.semibold).monospacedDigit()
            }
        }
        if bills.count > 3 { Text("e mais \(bills.count - 2)").font(.footnote) }
    }
}

/// Na Dynamic Island o fundo é sempre preto, então a cor não segue o modo claro.
private enum IslandColor {
    static let brand = Color(.displayP3, red: 0.981, green: 0.491, blue: 0.385)
    static let danger = Color(.displayP3, red: 0.95, green: 0.42, blue: 0.40)
}

private enum ShortMoney {
    /// "R$ 1.234", arredondado para baixo para nunca mostrar mais do que resta.
    static func format(_ cents: Int) -> String {
        String(Money.format(Int((Double(cents) / 100).rounded(.down)) * 100).dropLast(3))
    }
}

extension View {
    fileprivate func activityButton(isMain: Bool) -> some View {
        font(.subheadline.weight(.semibold))
            .foregroundStyle(isMain ? .black : .primary)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(isMain ? IslandColor.brand : Color.gray.opacity(0.25), in: .capsule)
    }
}
