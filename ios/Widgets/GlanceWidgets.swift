import FinanceCore
import SwiftUI
import WidgetKit

struct GlanceEntry: TimelineEntry {
    let date: Date
    let glance: Glance?
}

/// Só lê o resumo que o app deixou pronto. O widget não usa a conta, para não disputar com o
/// app a renovação do login.
struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry { .init(date: .now, glance: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        completion(.init(date: .now, glance: context.isPreview ? .sample : AppGroup.glance))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        let glance = AppGroup.glance
        var entries = [GlanceEntry(date: .now, glance: glance)]
        // Na virada do mês, as contas do mês novo entram sem o app precisar abrir.
        if let next = Clock.date("\((Clock.month() + 1).firstDay)T00:00:00.000") {
            entries.append(GlanceEntry(date: next, glance: glance))
        }
        completion(Timeline(entries: entries, policy: .never))
    }
}

struct BalanceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "saldo", provider: GlanceProvider()) { entry in
            WidgetFrame(entry: entry, link: .expenses) { BalanceContent(glance: $0, date: entry.date) }
        }
        .configurationDisplayName("Saldo e após as contas")
        .description("Quanto você tem agora e quanto sobra depois das contas do mês.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct ReceivablesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "receber", provider: GlanceProvider()) { entry in
            WidgetFrame(entry: entry, link: .receivables) { ReceivablesContent(glance: $0) }
        }
        .configurationDisplayName("A receber")
        .description("Quanto te devem e quem mais deve.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct WidgetFrame<Content: View>: View {
    let entry: GlanceEntry
    let link: AppLink
    @ViewBuilder let content: (Glance) -> Content

    var body: some View {
        Group {
            if let glance = entry.glance {
                content(glance)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "wallet.bifold").font(.title2).foregroundStyle(.brand)
                    Text("Abra o app e entre na sua conta para ver os valores.")
                        .font(.footnote)
                        .foregroundStyle(.mutedInk)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(.ink)
        .containerBackground(.panel, for: .widget)
        .widgetURL(link.url)
    }
}

private struct BalanceContent: View {
    let glance: Glance
    let date: Date
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let month = glance.month(at: date)
        VStack(alignment: .leading, spacing: 0) {
            if family == .systemMedium {
                HStack(alignment: .top, spacing: 16) {
                    Figure(title: "Saldo estimado", cents: glance.estimated, isMain: true)
                    Figure(title: "Após as contas", cents: month?.afterBills, isMain: true)
                }
                Spacer(minLength: 4)
                if let month {
                    Text("\(Text(Money.format(month.outstanding)).fontWeight(.medium)) em contas em aberto")
                        .font(.footnote)
                        .foregroundStyle(.mutedInk)
                        .privacySensitive()
                }
            } else {
                Figure(title: "Saldo estimado", cents: glance.estimated, isMain: true)
                Spacer(minLength: 4)
                Figure(title: "Após as contas", cents: month?.afterBills, isMain: false)
                Spacer(minLength: 4)
            }
            UpdatedAt(date: glance.updatedAt)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct ReceivablesContent: View {
    let glance: Glance
    @Environment(\.widgetFamily) private var family

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Figure(title: "A receber", cents: glance.receivable, isMain: true)
                Spacer(minLength: 4)
                if family == .systemSmall, let first = glance.people.first {
                    Text("Quem mais deve").font(.caption2).foregroundStyle(.mutedInk)
                    Text(first.name).font(.footnote.weight(.medium)).lineLimit(1).privacySensitive()
                    Spacer(minLength: 4)
                }
                UpdatedAt(date: glance.updatedAt)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            if family == .systemMedium {
                VStack(alignment: .leading, spacing: 7) {
                    if glance.people.isEmpty {
                        Text("Ninguém te deve nada no momento.").foregroundStyle(.mutedInk)
                    }
                    ForEach(glance.people, id: \.name) { person in
                        HStack {
                            Text(person.name).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(Money.format(person.open)).monospacedDigit().fixedSize()
                        }
                    }
                }
                .font(.footnote)
                .privacySensitive()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }
}

private struct Figure: View {
    let title: String
    let cents: Int?
    let isMain: Bool
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.mutedInk)
            Text(cents.map(Money.format) ?? "—")
                .font(font)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle((cents ?? 0) < 0 ? .danger : .ink)
                .privacySensitive()
                .widgetAccentable(isMain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var font: Font {
        if !isMain { return .callout.weight(.medium) }
        return (family == .systemMedium ? Font.title2 : .title3).weight(.semibold)
    }
}

/// Os dados podem ter mudado no site depois disso.
private struct UpdatedAt: View {
    let date: Date

    var body: some View {
        let time = Clock.time(date)
        Text("Atualizado \(CivilDate.shortLabel(String(time.prefix(10)))), \(time.dropFirst(11).prefix(5))")
            .font(.caption2)
            .foregroundStyle(.mutedInk)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}
