import CoreTransferable
import FinanceCore
import SwiftUI

/// Compartilha o mês como imagem ou texto. Sem filtros e sem os itens desativados.
struct ExportPanel: View {
    let export: MonthExport
    @State private var copies = 0
    #if os(macOS)
    @State private var savesImage = false
    #endif

    var body: some View {
        let image = ExportImage(export: export)
        Panel {
            PanelTitle("Exportar \(export.month.name.lowercased())")
            Text("O mês completo, sem filtros e sem itens desativados.")
                .font(.minor)
                .foregroundStyle(.mutedInk)
            AdaptiveRow {
                ShareLink(
                    item: image,
                    preview: SharePreview("Resumo de \(export.month.label.lowercased())", image: image)
                ) {
                    ExportButtonLabel("Enviar imagem", systemImage: "square.and.arrow.up")
                }
                Button {
                    Pasteboard.copy(export.text)
                    copies += 1
                } label: {
                    ExportButtonLabel(
                        copies > 0 ? "Copiado" : "Copiar texto",
                        systemImage: copies > 0 ? "checkmark" : "doc.on.doc")
                }
            }
            .buttonStyle(.plain)
            #if os(macOS)
            Button("Salvar imagem…") { savesImage = true }
                .buttonStyle(.link)
                .fileExporter(
                    isPresented: $savesImage, item: image, contentTypes: [.png],
                    defaultFilename: export.fileName) { _ in }
            #endif
        }
        .sensoryFeedback(.success, trigger: copies) { $1 > $0 }
        .task(id: copies) {
            guard copies > 0 else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copies = 0 }
        }
        .onChange(of: export.month) { copies = 0 }
    }
}

private struct ExportButtonLabel: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.minor.weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(.muted, in: .capsule)
            .contentShape(.capsule)
    }
}

/// A imagem só é desenhada quando alguém escolhe para onde enviar.
nonisolated struct ExportImage: Transferable, Sendable {
    let export: MonthExport

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { try await $0.png() }
            .suggestedFileName { $0.export.fileName }
    }

    @MainActor func png() throws -> Data {
        let renderer = ImageRenderer(
            content: ExportDocument(export: export)
                .environment(\.colorScheme, .dark)
                .environment(\.dynamicTypeSize, .large)
                .environment(\.locale, Locale(identifier: "pt_BR")))
        renderer.scale = 3
        renderer.isOpaque = true
        guard let data = renderer.png else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}

/// O documento da imagem, com 1080 pixels de largura e as cores escuras do site.
struct ExportDocument: View {
    let export: MonthExport

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Resumo de \(export.month.label.lowercased())").font(.document(.title3).weight(.semibold))
                Text(Money.format(export.totalCents)).font(.document(.largeTitle).weight(.semibold))
                Text("\(export.itemCount) \(export.itemCount == 1 ? "item" : "itens") no mês")
                    .font(.document(.footnote))
                    .foregroundStyle(.mutedInk)
            }
            HStack(spacing: 10) {
                tile("Parcelas", export.installmentCents)
                tile("Mensalidades", export.monthlyCents)
            }
            if export.byCard.count > 1 {
                section("Por cartão") {
                    ForEach(export.byCard) { line($0.name, value: $0.cents) }
                }
            }
            section("Compras parceladas") {
                if export.purchases.isEmpty { empty("Nenhuma compra parcelada neste mês.") }
                ForEach(export.purchases) { item in
                    line(
                        item.line.description,
                        details: [
                            "\(item.line.cardName) · \(item.line.detail)", item.notes.map { "Obs.: \($0)" },
                        ], value: item.line.cents)
                }
            }
            section("Mensalidades") {
                if export.monthlyExpenses.isEmpty { empty("Nenhuma mensalidade neste mês.") }
                ForEach(export.monthlyExpenses) { item in
                    line(
                        item.line.description,
                        details: [
                            "\(item.line.cardName) · \(item.period?.lowercased() ?? "")",
                            item.notes.map { "Obs.: \($0)" },
                        ], value: item.line.cents)
                }
            }
            Text("Itens desativados não entram neste resumo.").font(.document(.caption)).foregroundStyle(.mutedInk)
        }
        .monospacedDigit()
        .foregroundStyle(.ink)
        .padding(24)
        .frame(width: 360, alignment: .leading)
        .background(.page)
    }

    private func tile(_ title: String, _ cents: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.document(.caption)).foregroundStyle(.mutedInk)
            Text(Money.format(cents)).font(.document(.headline))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.muted, in: .rect(cornerRadius: 12))
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.document(.headline)).foregroundStyle(.brand)
            content()
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.document(.subheadline)).foregroundStyle(.mutedInk)
    }

    private func line(_ title: String, details: [String?] = [], value: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.document(.subheadline).weight(.medium))
                ForEach(details.compactMap { $0 }, id: \.self) {
                    Text($0).font(.document(.caption)).foregroundStyle(.mutedInk)
                }
            }
            Spacer(minLength: 12)
            Text(Money.format(value)).font(.document(.subheadline).weight(.semibold)).fixedSize()
        }
    }
}
