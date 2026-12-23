#if os(iOS)
import FinanceCore
import Foundation

/// A pasta que o app divide com os widgets e a Dynamic Island.
nonisolated enum AppGroup {
    private static var container: URL? {
        (Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String)
            .flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
    }

    /// O resumo dos widgets.
    static var glance: Glance? {
        get { read("resumo.json") }
        set { write(newValue, to: "resumo.json") }
    }

    /// As compras em andamento, com quanto havia livre no limite quando começaram.
    static var shopping: ShoppingRecord? {
        get { read("compras.json") }
        set { write(newValue, to: "compras.json") }
    }

    private static func read<T: Decodable>(_ name: String) -> T? {
        guard let url = container?.appending(path: name), let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func write(_ value: (some Encodable)?, to name: String) {
        guard let url = container?.appending(path: name) else { return }
        if let value, let data = try? JSONEncoder().encode(value) {
            // Legível depois do primeiro desbloqueio, para a atualização em segundo plano.
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

nonisolated struct ShoppingRecord: Codable, Hashable {
    var session: ShoppingSession
    /// Livre para gastar, sem contar estas compras. Vazio quando não há limite.
    var free: Int?
}
#endif
