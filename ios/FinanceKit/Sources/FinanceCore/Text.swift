import Foundation

let brazil = Locale(identifier: "pt_BR")

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Só dígitos de 0 a 9. `Character.isNumber` também aceita outros alfabetos.
    var isDigits: Bool { !isEmpty && utf8.allSatisfy { (48...57).contains($0) } }

    func brazilianOrder(_ other: String) -> ComparisonResult {
        compare(other, options: [], range: nil, locale: brazil)
    }
}

extension Sequence {
    /// Mantém a ordem original nos empates, como o `sort` do JavaScript.
    func stableSorted(by order: (Element, Element) -> ComparisonResult) -> [Element] {
        enumerated()
            .sorted { left, right in
                switch order(left.element, right.element) {
                case .orderedAscending: true
                case .orderedDescending: false
                case .orderedSame: left.offset < right.offset
                }
            }
            .map(\.element)
    }
}

func order<T: Comparable>(_ left: T, _ right: T) -> ComparisonResult {
    left < right ? .orderedAscending : left > right ? .orderedDescending : .orderedSame
}
