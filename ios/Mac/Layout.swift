import SwiftUI

/// Uma página que rola, com o aviso de conexão no topo.
struct Page<Content: View>: View {
    nonisolated static var maxWidth: CGFloat { 1280 }

    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                LoadProblemNotice()
                content
            }
            .padding(20)
            .frame(maxWidth: Self.maxWidth)
            .frame(maxWidth: .infinity)
        }
    }
}

/// Aparece quando os dados na tela podem estar desatualizados.
struct LoadProblemNotice: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let problem = model.loadProblem {
            Panel(style: .notice) {
                HStack {
                    Text(problem)
                    Spacer()
                    Button("Tentar de novo") { Task { await model.refresh() } }
                }
            }
        }
    }
}

/// Uma coluna larga e outra ao lado. Em uma janela estreita, uma embaixo da outra.
struct Columns<Main: View, Side: View>: View {
    var sideWidth: CGFloat = 320
    /// A coluna menor vem antes.
    var sideFirst = false
    @ViewBuilder let main: Main
    @ViewBuilder let side: Side
    @State private var isWide = true

    var body: some View {
        let layout =
            isWide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
        layout {
            if sideFirst { sideColumn }
            VStack(spacing: 16) { main }.frame(maxWidth: .infinity)
            if !sideFirst { sideColumn }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width > 720 } action: { isWide = $0 }
    }

    private var sideColumn: some View {
        VStack(spacing: 16) { side }.frame(maxWidth: isWide ? sideWidth : .infinity)
    }
}
