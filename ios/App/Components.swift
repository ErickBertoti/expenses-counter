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
    let title: String
    var onBrand = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(onBrand ? .brand : .ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(onBrand ? .onBrand : .muted, in: .capsule)
                .contentShape(.rect.inset(by: -6))
        }
        .buttonStyle(.plain)
    }
}

struct MonthSwitcher: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack {
            step("Mês anterior", image: "chevron.left", by: -1)
            Spacer()
            Text(model.month.label)
                .font(.headline)
                .multilineTextAlignment(.center)
                .contentTransition(.numericText())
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
                    if let detail { Text(detail).font(.caption).foregroundStyle(.mutedInk) }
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
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.muted, in: .capsule)
    }
}
