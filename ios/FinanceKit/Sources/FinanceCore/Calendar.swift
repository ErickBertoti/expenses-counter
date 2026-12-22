import Foundation

/// Um mês do calendário. No banco é o primeiro dia dele (`2026-12-01`).
public struct Month: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    private let index: Int

    private init(index: Int) { self.index = index }

    /// Lê `AAAA-MM`, e também uma data, da qual usa só o mês.
    public init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 || (parts.count == 3 && CivilDate.isValid(text)),
            parts[0].count == 4, parts[0].isDigits, parts[1].count == 2, parts[1].isDigits,
            let year = Int(parts[0]), year >= 1, let month = Int(parts[1]), (1...12).contains(month)
        else { return nil }
        index = year * 12 + month - 1
    }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let month = Month(text) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Mês inválido: \(text)"))
        }
        self = month
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(firstDay)
    }

    public var year: Int { index / 12 }
    public var number: Int { index % 12 + 1 }
    public var description: String { String(format: "%04d-%02d", year, number) }
    public var firstDay: String { "\(self)-01" }

    /// "Dezembro de 2026"
    public var label: String { "\(name) de \(year)" }
    /// "dez/26"
    public var shortLabel: String {
        name.prefix(3).lowercased() + "/" + String(format: "%02d", year % 100)
    }
    /// "Dezembro"
    public var name: String { Month.names[number - 1] }

    public var dayCount: Int {
        switch number {
        case 2: year.isMultiple(of: 4) && (!year.isMultiple(of: 100) || year.isMultiple(of: 400)) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// O dia dentro do mês, sem passar do último.
    public func date(day: Int) -> String {
        "\(self)-" + String(format: "%02d", min(day, dayCount))
    }

    public static func < (left: Month, right: Month) -> Bool { left.index < right.index }
    public static func + (month: Month, count: Int) -> Month { Month(index: month.index + count) }
    public static func - (left: Month, right: Month) -> Int { left.index - right.index }

    private static let names = [
        "Janeiro", "Fevereiro", "Março", "Abril", "Maio", "Junho", "Julho", "Agosto",
        "Setembro", "Outubro", "Novembro", "Dezembro",
    ]
}

/// Datas `AAAA-MM-DD`.
public enum CivilDate {
    public static func isValid(_ text: String) -> Bool {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, parts[2].count == 2, parts[2].isDigits, let day = Int(parts[2]),
            let month = Month("\(parts[0])-\(parts[1])")
        else { return false }
        return (1...month.dayCount).contains(day)
    }

    /// "22/12/2026"
    public static func label(_ date: String) -> String {
        date.split(separator: "-").reversed().joined(separator: "/")
    }

    /// "22/12"
    public static func shortLabel(_ date: String) -> String { String(label(date).prefix(5)) }

    /// Dias entre duas datas, sem depender do fuso do aparelho.
    public static func days(from start: String, to end: String) -> Int {
        guard let start = Clock.date(start + "T12:00:00.000"), let end = Clock.date(end + "T12:00:00.000")
        else { return 0 }
        return Int((end.timeIntervalSince(start) / 86400).rounded())
    }
}

/// O relógio do app é sempre o de São Paulo. Os horários ficam em texto, como no banco:
/// assim a ordem dos lançamentos não muda com o fuso do aparelho.
public enum Clock {
    public static let timeZone = TimeZone(identifier: "America/Sao_Paulo")!

    public static var calendar: Foundation.Calendar {
        var calendar = Foundation.Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = brazil
        return calendar
    }

    /// `2026-12-22T15:30:00.000`
    public static func time(_ date: Date) -> String {
        let parts = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second, .nanosecond], from: date)
        return String(
            format: "%04d-%02d-%02dT%02d:%02d:%02d.%03d", parts.year!, parts.month!, parts.day!,
            parts.hour!, parts.minute!, parts.second!, parts.nanosecond! / 1_000_000)
    }

    public static func today(_ date: Date = .now) -> String { String(time(date).prefix(10)) }
    public static func month(_ date: Date = .now) -> Month { Month(today(date))! }

    public static func date(_ time: String) -> Date? {
        let numbers = normalize(time).split { !$0.isNumber }.compactMap { Int($0) }
        guard numbers.count == 7 else { return nil }
        return calendar.date(
            from: DateComponents(
                year: numbers[0], month: numbers[1], day: numbers[2], hour: numbers[3],
                minute: numbers[4], second: numbers[5], nanosecond: numbers[6] * 1_000_000))
    }

    /// O banco omite zeros no fim da fração. Sempre três casas, para comparar como texto.
    public static func normalize(_ time: String) -> String {
        let fraction = time.split(separator: ".").dropFirst().first.map(String.init) ?? ""
        return time.prefix(19) + "." + fraction.padding(toLength: 3, withPad: "0", startingAt: 0)
    }

    /// "22/12 às 15:30"
    public static func shortLabel(_ time: String) -> String {
        CivilDate.shortLabel(String(time.prefix(10))) + " às " + time.dropFirst(11).prefix(5)
    }

    /// "22/12/2026 às 15:30"
    public static func label(_ time: String) -> String {
        CivilDate.label(String(time.prefix(10))) + " às " + time.dropFirst(11).prefix(5)
    }
}
