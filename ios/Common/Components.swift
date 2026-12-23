import FinanceCore
import SwiftUI

/// O cartão do site, com borda fina e cantos arredondados.
struct Panel<Content: View>: View {
    enum Style { case plain, brand, notice }

    var style = Style.plain
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .foregroundStyle(style == .brand ? .onBrand : .ink)
            .background(fill, in: .rect(cornerRadius: 18))
            .overlay {
                if style != .brand {
                    RoundedRectangle(cornerRadius: 18).strokeBorder(style == .notice ? .noticeLine : .line)
                }
            }
    }

    private var fill: Color {
        switch style {
        case .plain: .panel
        case .brand: .brand
        case .notice: .noticeFill
        }
    }
}

/// Uma linha com dois lados. Com letra muito grande, um fica embaixo do outro.
struct AdaptiveRow<Content: View>: View {
    var alignment = VerticalAlignment.center
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout =
            size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: alignment))
        layout { content }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PanelTitle: View {
    let text: String
    var detail: String?

    init(_ text: String, detail: String? = nil) {
        self.text = text
        self.detail = detail
    }

    var body: some View {
        AdaptiveRow(alignment: .firstTextBaseline) {
            Text(text).font(.headline)
            Spacer()
            if let detail { Text(detail).foregroundStyle(.mutedInk).monospacedDigit() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// O valor grande de um painel. Diminui a letra antes de quebrar a linha.
struct Metric: View {
    let cents: Int?

    var body: some View {
        Text(cents.map(Money.format) ?? "—")
            .font(.system(.largeTitle, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .contentTransition(.numericText())
    }
}

/// Botão pequeno dentro de um painel.
struct PanelButton: View {
    #if os(iOS)
    private static let height: CGFloat = 32
    #else
    private static let height: CGFloat = 26
    #endif

    let title: String
    var onBrand = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.minor.weight(.medium))
                .foregroundStyle(onBrand ? .brand : .ink)
                .padding(.horizontal, 12)
                .frame(minHeight: Self.height)
                .background(onBrand ? .onBrand : .muted, in: .capsule)
                .contentShape(.rect.inset(by: -6))
        }
        .buttonStyle(.plain)
    }
}

struct MonthSwitcher: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @State private var choosesMonth = false

    var body: some View {
        HStack {
            step("Mês anterior", image: "chevron.left", by: -1)
            Spacer()
            Button {
                choosesMonth = true
            } label: {
                Text(model.month.label)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .contentTransition(.numericText())
                    // Por cima, para o nome continuar no centro.
                    .overlay(alignment: .trailing) {
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.mutedInk)
                            // Com letras maiores, não há espaço até a seta ao lado.
                            .opacity(size <= .accessibility2 ? 1 : 0)
                            .alignmentGuide(.trailing) { $0[.leading] - 6 }
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect.inset(by: -10))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.month.label)
            .accessibilityHint("Escolhe outro mês")
            .popover(isPresented: $choosesMonth) {
                MonthGrid(selection: model.month, current: model.current) {
                    model.month = $0
                    choosesMonth = false
                }
                .presentationCompactAdaptation(size.isAccessibilitySize ? .sheet : .popover)
            }
            Spacer()
            step("Próximo mês", image: "chevron.right", by: 1)
        }
        .animation(.snappy, value: model.month)
    }

    private func step(_ label: String, image: String, by count: Int) -> some View {
        Button {
            model.month = model.month + count
        } label: {
            Image(systemName: image)
                .frame(width: 44, height: 44)
                .background(.panel, in: .rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.line) }
        }
        .accessibilityLabel(label)
    }
}

/// Um ano por vez, para ir direto a qualquer mês.
struct MonthGrid: View {
    let selection: Month
    let current: Month
    let select: (Month) -> Void
    /// O mês escolhido, no ano que está à mostra.
    @State private var shown: Month

    init(selection: Month, current: Month, select: @escaping (Month) -> Void) {
        self.selection = selection
        self.current = current
        self.select = select
        _shown = State(initialValue: selection)
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                step("Ano anterior", image: "chevron.left", by: -1)
                Spacer()
                Text(String(shown.year)).font(.headline).monospacedDigit()
                Spacer()
                step("Próximo ano", image: "chevron.right", by: 1)
            }
            LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 3), spacing: 8) {
                ForEach(1...12, id: \.self) { number in
                    option(shown + (number - shown.number))
                }
            }
            if selection != current {
                Button("Voltar para o mês atual") { select(current) }
                    .font(.minor.weight(.semibold))
                    .foregroundStyle(.brand)
                    .frame(minHeight: 32)
            }
        }
        .padding(16)
        .frame(minWidth: 280)
        .foregroundStyle(.ink)
        .presentationBackground(.panel)
        .presentationDetents([.medium, .large])
    }

    private func option(_ month: Month) -> some View {
        Button {
            select(month)
        } label: {
            Text(month.name.prefix(3))
                .fontWeight(month == selection ? .semibold : .regular)
                .foregroundStyle(month == selection ? .onBrand : .ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(month == selection ? .brand : .muted, in: .rect(cornerRadius: 10))
                .overlay {
                    if month == current && month != selection {
                        RoundedRectangle(cornerRadius: 10).strokeBorder(.brand, lineWidth: 1.5)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(month == current ? "\(month.label), mês atual" : month.label)
        .accessibilityAddTraits(month == selection ? .isSelected : [])
    }

    private func step(_ label: String, image: String, by years: Int) -> some View {
        Button {
            shown = shown + 12 * years
        } label: {
            Image(systemName: image).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Abre e fecha o que fica escondido até alguém querer ver.
struct DetailsButton: View {
    /// Para o VoiceOver, por exemplo "Detalhes de Notebook".
    let label: String
    @Binding var isOpen: Bool

    var body: some View {
        Button {
            withAnimation(.snappy) { isOpen.toggle() }
        } label: {
            HStack(spacing: 4) {
                Text("Detalhes")
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .font(.minor.weight(.medium))
            .foregroundStyle(.mutedInk)
            .contentShape(.rect.inset(by: -12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(isOpen ? "Aberto" : "Fechado")
    }
}

/// Uma linha de lista dentro de um painel que abre a edição.
struct EditableRow<Content: View>: View {
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                AdaptiveRow { content }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.mutedInk)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .highlightsUnderPointer()
        .accessibilityElement(children: .combine)
        .accessibilityHint("Abre para editar")
    }
}

/// Itens separados por uma linha fina.
struct DividedList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                if item.id != items.first?.id { Rectangle().fill(.line).frame(height: 1) }
                row(item)
            }
        }
    }
}

/// Um nome, um valor e uma barra fina com a parte que ele representa.
struct BarRow: View {
    let title: String
    var detail: String?
    let value: String
    /// De 0 a 1.
    let share: Double
    var color = Color.chart

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AdaptiveRow(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let detail { Text(detail).font(.small).foregroundStyle(.mutedInk) }
                }
                Spacer()
                Text(value).monospacedDigit()
            }
            GeometryReader { area in
                Capsule().fill(.muted)
                Capsule().fill(color).frame(width: area.size.width * min(1, max(0, share)))
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

struct Tag: View {
    let text: String
    var color = Color.mutedInk

    var body: some View {
        Text(text)
            .font(.small.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.muted, in: .capsule)
    }
}
