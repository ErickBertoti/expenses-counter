import Foundation

/// A foto de um gasto ou compra, como uma nota fiscal. A imagem fica no Supabase; aqui, só qual é.
public struct Photo: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var entryID: String?
    public var purchaseID: String?

    /// O gasto ou a compra a que ela pertence.
    public var ownerID: String? { entryID ?? purchaseID }

    enum CodingKeys: String, CodingKey {
        case id
        case entryID = "entry_id"
        case purchaseID = "purchase_id"
    }
}

/// As fotos em um formulário. Nada é enviado nem apagado antes de salvar.
public struct PhotoDraft: Hashable, Sendable {
    public struct New: Hashable, Identifiable, Sendable {
        /// Escolhido aqui, então tentar salvar de novo não duplica a foto.
        public let id = UUID().uuidString.lowercased()
        public let jpeg: Data
    }

    public private(set) var saved: [Photo]
    public private(set) var added: [New] = []
    public private(set) var removed: [String] = []
    /// Quantas vezes ainda há fotos escolhidas sendo abertas. Salvar antes perderia essas fotos.
    public var preparing = 0

    public init(_ saved: [Photo] = []) { self.saved = saved }

    public var isEmpty: Bool { saved.isEmpty && added.isEmpty }

    func check() throws(FormError) {
        guard preparing == 0 else { throw FormError("Espere a foto terminar de abrir.") }
    }

    public mutating func add(_ jpeg: Data) { added.append(New(jpeg: jpeg)) }

    public mutating func remove(_ id: String) {
        added.removeAll { $0.id == id }
        guard let index = saved.firstIndex(where: { $0.id == id }) else { return }
        saved.remove(at: index)
        removed.append(id)
    }
}

extension Finances {
    public func photos(of ownerID: String) -> [Photo] { photos.filter { $0.ownerID == ownerID } }
}
