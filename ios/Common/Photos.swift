import FinanceCore
import ImageIO
import PDFKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// As fotos de um gasto ou compra. Sem foto, nenhuma lista muda.

/// Uma foto na tela: já no Supabase, ou só no formulário até salvar.
struct PhotoItem: Identifiable, Hashable {
    let id: String
    var jpeg: Data?
}

extension PhotoDraft {
    var items: [PhotoItem] {
        saved.map { PhotoItem(id: $0.id) } + added.map { PhotoItem(id: $0.id, jpeg: $0.jpeg) }
    }
}

nonisolated enum PhotoFile {
    /// Menor, mas com a nota legível, e sem os dados da câmera, como o lugar da foto.
    @concurrent static func jpeg(from original: Data) async -> Data? {
        // O limite é a área, porque uma nota comprida ficaria estreita demais para ler.
        guard let image = reduced(original, scale: { (3_000_000 / ($0 * $1)).squareRoot() })
        else { return nil }
        let data = NSMutableData()
        guard
            let file = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(
            file, image, [kCGImageDestinationLossyCompressionQuality: 0.6] as CFDictionary)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }

    @concurrent static func thumbnail(from jpeg: Data) async -> CGImage? {
        // O lado menor preenche a miniatura.
        reduced(jpeg, scale: { 260 / min($0, $1) })
    }

    /// Já virada para cima.
    private static func reduced(_ data: Data, scale: (Double, Double) -> Double) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = info[kCGImagePropertyPixelWidth] as? Double,
            let height = info[kCGImagePropertyPixelHeight] as? Double, width > 0, height > 0
        else { return nil }
        let side = max(width, height) * min(1, scale(width, height))
        return CGImageSourceCreateThumbnailAtIndex(
            source, 0,
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: side.rounded(),
            ] as CFDictionary)
    }
}

/// Um texto com um clipe no fim quando há foto.
struct PhotoLabel: View {
    let text: String
    let hasPhoto: Bool

    init(_ text: String, hasPhoto: Bool) {
        self.text = text
        self.hasPhoto = hasPhoto
    }

    var body: some View {
        if hasPhoto {
            // O espaço fixo não deixa o clipe sozinho em outra linha.
            Text("\(text)\u{00A0}\u{00A0}\(Image(systemName: "paperclip"))").accessibilityLabel("\(text), com foto")
        } else {
            Text(text)
        }
    }
}

// MARK: No formulário

struct PhotosSection: View {
    @Binding var photos: PhotoDraft
    @State private var picked: [PhotosPickerItem] = []
    @State private var showsLibrary = false
    @State private var problem: String?
    #if os(iOS)
    @State private var camera: CameraView.Mode?
    #else
    @State private var showsFiles = false
    #endif

    var body: some View {
        Section {
            if !photos.isEmpty {
                PhotoStrip(photos: photos.items) { photos.remove($0) }
            }
            HStack {
                Menu {
                    sources
                } label: {
                    Label(photos.isEmpty ? "Adicionar foto" : "Adicionar outra foto", systemImage: "camera")
                        // A linha toda abre o menu, não só o texto.
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .iconMenuStyle()
                .foregroundStyle(.brand)
                if photos.preparing > 0 {
                    Spacer()
                    ProgressView().controlSize(.small).accessibilityLabel("Preparando a foto")
                }
            }
            .photosPicker(
                isPresented: $showsLibrary, selection: $picked, maxSelectionCount: 10,
                selectionBehavior: .ordered, matching: .images)
            .onChange(of: picked) {
                guard !picked.isEmpty else { return }
                add(picked.map { item in { try await item.loadTransferable(type: Data.self) } })
                picked = []
            }
            #if os(iOS)
            .fullScreenCover(item: $camera) { mode in
                CameraView(mode: mode) { images in
                    camera = nil
                    add(images.map { image in { image.jpegData(compressionQuality: 0.95) } })
                }
                .ignoresSafeArea()
            }
            #else
            .fileImporter(
                isPresented: $showsFiles, allowedContentTypes: [.image], allowsMultipleSelection: true
            ) { result in
                add(((try? result.get()) ?? []).map { url in { try Self.read(url) } })
            }
            .onDrop(of: [.image], isTargeted: nil) { providers in
                add(providers.map { provider in { try await Self.read(provider) } })
                return true
            }
            #endif
        } footer: {
            if let problem { Text(problem).foregroundStyle(.danger) }
        }
    }

    @ViewBuilder private var sources: some View {
        #if os(iOS)
        ForEach(CameraView.Mode.available) { mode in
            Button(mode.title, systemImage: mode.symbol) {
                if CameraView.isBlocked {
                    problem = "Para usar a câmera, permita o acesso em Ajustes > Apps > Despesas."
                } else {
                    camera = mode
                }
            }
        }
        Button("Escolher das fotos", systemImage: "photo.on.rectangle") { showsLibrary = true }
        #else
        Button("Escolher arquivo…", systemImage: "folder") { showsFiles = true }
        Button("Escolher do app Fotos…", systemImage: "photo.on.rectangle") { showsLibrary = true }
        #endif
    }

    /// Uma de cada vez, para manter a ordem e não abrir várias fotos grandes na memória.
    private func add(_ originals: [() async throws -> Data?]) {
        guard !originals.isEmpty else { return }
        problem = nil
        photos.preparing += 1
        Task {
            for original in originals {
                if let data = try? await original(), let jpeg = await PhotoFile.jpeg(from: data) {
                    photos.add(jpeg)
                } else {
                    problem = "Não foi possível abrir uma das fotos."
                }
            }
            photos.preparing -= 1
        }
    }

    #if os(macOS)
    private static func read(_ url: URL) throws -> Data {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: url)
    }

    private static func read(_ provider: NSItemProvider) async throws -> Data? {
        try await withCheckedThrowingContinuation { done in
            _ = provider.loadDataRepresentation(for: .image) { data, error in
                if let error { done.resume(throwing: error) } else { done.resume(returning: data) }
            }
        }
    }
    #endif
}

// MARK: Miniaturas

struct PhotoStrip: View {
    let photos: [PhotoItem]
    /// Só no formulário.
    var remove: ((String) -> Void)?
    @State private var open: PhotoItem?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                    PhotoThumbnail(photo: photo, name: "Foto \(index + 1)") { open = photo }
                        .overlay(alignment: .topTrailing) {
                            if let remove {
                                Button("Remover foto \(index + 1)", systemImage: "xmark.circle.fill") {
                                    remove(photo.id)
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.plain)
                                .font(.title3)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .black.opacity(0.6))
                                .padding(4)
                                // Menor que meia foto, para tocar no meio dela abrir e não remover.
                                .frame(width: 36, height: 36, alignment: .topTrailing)
                                .contentShape(.rect)
                            }
                        }
                }
            }
        }
        .scrollIndicators(.hidden)
        .sheet(item: $open) { PhotoViewer(photos: photos, first: $0.id) }
    }
}

private struct PhotoThumbnail: View {
    let photo: PhotoItem
    let name: String
    let open: () -> Void
    @Environment(AppModel.self) private var model
    @State private var image: CGImage?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Button {
            if failed { attempt += 1 } else { open() }
        } label: {
            ZStack {
                Color.muted
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else if failed {
                    Image(systemName: "arrow.clockwise").foregroundStyle(.mutedInk)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(width: 84, height: 84)
            .clipShape(.rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.line) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(failed ? "\(name) não carregou" : name)
        .accessibilityHint(failed ? "Tenta de novo" : "Abre a foto")
        .task(id: attempt) {
            failed = false
            if let jpeg = try? await model.jpeg(of: photo) {
                image = await PhotoFile.thumbnail(from: jpeg)
            }
            failed = image == nil && !Task.isCancelled
        }
    }
}

// MARK: Foto aberta

/// As fotos em tamanho grande, com zoom.
struct PhotoViewer: View {
    let photos: [PhotoItem]
    let first: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var document: PDFDocument?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Group {
                if let document {
                    PhotoPages(document: document, first: photos.firstIndex { $0.id == first } ?? 0)
                        .accessibilityLabel(photos.count == 1 ? "Foto" : "Fotos")
                } else if failed {
                    ContentUnavailableView {
                        Label("A foto não carregou", systemImage: "photo")
                    } description: {
                        Text("Ela fica só no Supabase, então precisa de internet para abrir.")
                    } actions: {
                        Button("Tentar de novo") { Task { await load() } }
                    }
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.page)
            .navigationTitle(photos.count == 1 ? "Foto" : "\(photos.count) fotos")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar", systemImage: "xmark", role: .cancel) { dismiss() }.sheetButtonStyle()
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 640, minHeight: 480, idealHeight: 620)
        #endif
        .task { await load() }
    }

    private func load() async {
        failed = false
        let pages = PDFDocument()
        for photo in photos {
            guard let jpeg = try? await model.jpeg(of: photo), let page = PDFPage(jpeg: jpeg) else {
                failed = true
                return
            }
            pages.insert(page, at: pages.pageCount)
        }
        document = pages
    }
}

extension PDFPage {
    /// Todas com a mesma largura, para cada uma ocupar a tela toda.
    fileprivate convenience init?(jpeg: Data) {
        let width = 400.0
        #if os(iOS)
        guard let original = UIImage(data: jpeg), let pixels = original.cgImage else { return nil }
        let image = UIImage(cgImage: pixels, scale: Double(pixels.width) / width, orientation: .up)
        #else
        guard let image = NSImage(data: jpeg), image.size.width > 0 else { return nil }
        image.size = NSSize(width: width, height: image.size.height * width / image.size.width)
        #endif
        self.init(image: image)
    }
}

/// O visor do sistema já traz zoom e rolagem no iPhone e no Mac.
private struct PhotoPages {
    let document: PDFDocument
    let first: Int

    private func makeView() -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.backgroundColor = .clear
        view.document = document
        if first > 0, let page = document.page(at: first) {
            // Só depois de ter tamanho a página certa pode ficar no alto.
            Task { view.go(to: page) }
        }
        return view
    }
}

#if os(iOS)
extension PhotoPages: UIViewRepresentable {
    func makeUIView(context: Context) -> PDFView { makeView() }
    func updateUIView(_ view: PDFView, context: Context) {}
}
#else
extension PhotoPages: NSViewRepresentable {
    func makeNSView(context: Context) -> PDFView { makeView() }
    func updateNSView(_ view: PDFView, context: Context) {}
}
#endif
