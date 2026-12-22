import Foundation

/// Valores em centavos, com as mesmas regras de `src/lib/purchases.ts`.
public enum Money {
    public static let maxCents = 2_147_483_647

    /// Lê um valor digitado. Aceita vírgula ou ponto e recusa o que for ambíguo.
    public static func parse(_ raw: String) -> Int? {
        var text = raw.trimmed
        if text.lowercased().hasPrefix("r$") { text = String(text.dropFirst(2)).trimmed }
        let isSeparator = { (character: Character) in character == "," || character == "." }
        guard !text.isEmpty, text.allSatisfy({ isSeparator($0) || String($0).isDigits }) else {
            return nil
        }

        var integer = text
        var decimals = ""
        if isGrouped(text) {
            guard Set(text.filter(isSeparator)).count == 1 else { return nil }
            integer = text.filter { !isSeparator($0) }
        } else if let last = text.lastIndex(where: isSeparator) {
            integer = String(text[..<last])
            decimals = String(text[text.index(after: last)...])
            guard decimals.isDigits, decimals.count <= 2 else { return nil }
            if integer.contains(where: isSeparator) {
                guard isGrouped(integer), Set(integer.filter(isSeparator)).count == 1,
                    !integer.contains(text[last])
                else { return nil }
                integer = integer.filter { !isSeparator($0) }
            } else if !integer.isDigits {
                return nil
            }
        }

        guard let units = Int(integer), units <= maxCents,
            let fraction = Int(decimals.padding(toLength: 2, withPad: "0", startingAt: 0))
        else { return nil }
        let cents = units * 100 + fraction
        return cents <= maxCents ? cents : nil
    }

    /// O saldo do banco pode ser negativo.
    public static func parseBalance(_ raw: String) -> Int? {
        var text = raw.trimmed
        if text.lowercased().hasPrefix("r$") { text = String(text.dropFirst(2)).trimmed }
        guard text.hasPrefix("-") else { return parse(text) }
        return parse(String(text.dropFirst())).map { -$0 }
    }

    public static func input(_ cents: Int) -> String {
        let value = abs(cents)
        let fraction = value % 100
        return "\(cents < 0 ? "-" : "")\(value / 100),\(fraction < 10 ? "0" : "")\(fraction)"
    }

    public static func format(_ cents: Int) -> String {
        (Decimal(cents) / 100).formatted(.currency(code: "BRL").locale(brazil))
    }

    /// 1 a 3 dígitos e depois grupos de 3, com qualquer separador.
    private static func isGrouped(_ text: String) -> Bool {
        let groups = text.split(omittingEmptySubsequences: false) { $0 == "," || $0 == "." }
        guard groups.count > 1, let first = groups.first else { return false }
        return (1...3).contains(first.count) && groups.dropFirst().allSatisfy { $0.count == 3 }
    }
}
