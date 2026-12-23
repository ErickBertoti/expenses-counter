import FinanceCore
import SwiftUI

struct PurchasesTable: View {
    let rows: [PurchaseProgress]
    let month: Month
    @Binding var order: [ColumnOrder]
    @Binding var selection: PurchaseProgress.ID?
    let change: (@escaping () async throws -> Void) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        Table(rows, selection: $selection, sortOrder: $order) {
            TableColumn("Compra", sortUsing: ColumnOrder(.name)) { row in
                PhotoLabel(row.purchase.description, hasPhoto: model.withPhotos.contains(row.id))
                    .fontWeight(.medium)
                    .modifier(Cell(row: row))
            }
            .width(min: 120, ideal: 140)
            TableColumn("Cartão", sortUsing: ColumnOrder(.card)) { row in
                Text(row.cardName).modifier(Cell(row: row, isMuted: true))
            }
            .width(min: 80, ideal: 92)
            TableColumn("Em \(month.shortLabel)", sortUsing: ColumnOrder(.installment)) { row in
                amount(row.installment(in: month), of: row)
            }
            .width(min: 80, ideal: 90)
            .alignment(.trailing)
            TableColumn("Falta", sortUsing: ColumnOrder(.remaining)) { row in
                amount(row.remainingCents, of: row)
            }
            .width(min: 80, ideal: 92)
            .alignment(.trailing)
            TableColumn("Total", sortUsing: ColumnOrder(.total)) { row in
                amount(row.purchase.totalCents, of: row)
            }
            .width(min: 80, ideal: 92)
            .alignment(.trailing)
            TableColumn("Parcelas", sortUsing: ColumnOrder(.duration)) { row in
                InstallmentsCell(row: row)
            }
            .width(min: 105, ideal: 118)
            TableColumn("Termina", sortUsing: ColumnOrder(.completion)) { row in
                Text(row.status == .disabled ? "Desativada" : row.completionMonth.shortLabel)
                    .monospacedDigit()
                    .modifier(Cell(row: row, isMuted: true))
            }
            .width(min: 66, ideal: 70)
        }
        .contextMenu(forSelectionType: PurchaseProgress.ID.self) { ids in
            if let row = rows.first(where: { ids.contains($0.id) }) {
                Button("Editar…", systemImage: "pencil") { model.edit(row.purchase) }
                Button(
                    row.purchase.isDisabled ? "Reativar" : "Desativar",
                    systemImage: row.purchase.isDisabled ? "play.circle" : "pause.circle"
                ) { toggle(row) }
            }
        } primaryAction: { ids in
            if let row = rows.first(where: { ids.contains($0.id) }) { model.edit(row.purchase) }
        }
        .alternatingRowBackgrounds(.disabled)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 34)
        .background(.panel)
        .clipShape(.rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.line) }
        .overlay {
            if rows.isEmpty {
                ContentUnavailableView(
                    "Nenhuma compra encontrada", systemImage: "creditcard",
                    description: Text("Ajuste os filtros ou cadastre uma compra."))
            }
        }
    }

    private func amount(_ cents: Int?, of row: PurchaseProgress) -> some View {
        Text(cents.map(Money.format) ?? "—")
            .monospacedDigit()
            .modifier(Cell(row: row, isMuted: cents == nil))
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func toggle(_ row: PurchaseProgress) {
        change { try await model.service.setPurchase(row.id, disabled: !row.purchase.isDisabled) }
    }
}

/// A cor do texto de uma célula. Sobre a linha escolhida, a cor da marca pede o texto claro.
private struct Cell: ViewModifier {
    let row: PurchaseProgress
    var isMuted = false
    @Environment(\.backgroundProminence) private var prominence

    func body(content: Content) -> some View {
        content
            .foregroundStyle(prominence == .increased ? .onBrand : isMuted ? .mutedInk : .ink)
            .opacity(row.status == .active ? 1 : 0.6)
    }
}

/// "3 de 10" com a barra do que já foi pago.
private struct InstallmentsCell: View {
    let row: PurchaseProgress
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        HStack(spacing: 8) {
            ProgressView(value: Double(row.paidInstallments), total: Double(row.purchase.installmentCount))
                .tint(prominence == .increased ? .onBrand : .chart)
                .accessibilityHidden(true)
            Text("\(row.paidInstallments) de \(row.purchase.installmentCount)")
                .font(.callout)
                .monospacedDigit()
                .fixedSize()
        }
        .modifier(Cell(row: row, isMuted: true))
    }
}

/// O painel ao lado da tabela, com tudo sobre a compra escolhida.
struct PurchaseDetails: View {
    let row: PurchaseProgress
    let month: Month
    let change: (@escaping () async throws -> Void) -> Void
    let close: () -> Void
    @Environment(AppModel.self) private var model

    private var purchase: Purchase { row.purchase }
    private var parts: [Receivable] { model.data?.receivables.filter { $0.purchaseID == row.id } ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text(purchase.description).font(.title3.weight(.semibold))
                    Spacer()
                    Button("Fechar detalhes", systemImage: "xmark", action: close)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .keyboardShortcut(.cancelAction)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Falta").foregroundStyle(.mutedInk)
                    Metric(cents: row.remainingCents)
                    ProgressView(value: Double(row.paidInstallments), total: Double(purchase.installmentCount))
                        .tint(.chart)
                        .accessibilityHidden(true)
                    Text("\(row.paidInstallments) de \(purchase.installmentCount) pagas · \(status)")
                        .font(.callout)
                        .foregroundStyle(.mutedInk)
                }
                Divider()
                VStack(spacing: 8) {
                    line("Parcela em \(month.name.lowercased())", row.installment(in: month).map(Money.format) ?? "Sem parcela")
                    line("Valor total", Money.format(purchase.totalCents))
                    line("Cartão", row.cardName)
                    line("Data da compra", CivilDate.label(purchase.purchaseDate))
                    line("1ª parcela", purchase.firstMonth.label)
                    line("Última parcela", row.completionMonth.label)
                }
                if !parts.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Dividida com").font(.headline)
                        ForEach(parts) { line($0.person, Money.format($0.amountCents)) }
                    }
                }
                if let notes = purchase.notes {
                    Divider()
                    Text(notes).textSelection(.enabled)
                }
                let photos = model.photos(of: row.id)
                if !photos.isEmpty {
                    Divider()
                    PhotoStrip(photos: photos)
                }
                HStack {
                    Button("Editar…") { model.edit(purchase) }
                    Button(purchase.isDisabled ? "Reativar" : "Desativar") {
                        change { try await model.service.setPurchase(row.id, disabled: !purchase.isDisabled) }
                    }
                }
            }
            .padding(16)
        }
        .background(.page)
        .foregroundStyle(.ink)
    }

    private var status: String {
        switch row.status {
        case .active: "em andamento"
        case .completed: "concluída"
        case .disabled: "desativada"
        }
    }

    private func line(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.mutedInk)
            Spacer()
            Text(value).monospacedDigit().multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
