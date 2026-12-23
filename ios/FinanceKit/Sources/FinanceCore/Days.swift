import Foundation

/// Os lançamentos de um dia, do mais recente para o mais antigo.
public struct MovementDay: Hashable, Identifiable, Sendable {
    public let day: String
    public let movements: [MonthSummary.Movement]
    public var id: String { day }

    /// Quanto entrou menos quanto saiu.
    public var flow: Int { movements.reduce(0) { $0 + $1.entry.flow } }
}

extension [MonthSummary.Movement] {
    /// Mantém a ordem da lista.
    public var byDay: [MovementDay] {
        chunked { $0.entry.day }.map { MovementDay(day: $0, movements: $1) }
    }

    private func chunked(by key: (Element) -> String) -> [(String, [Element])] {
        reduce(into: []) { groups, element in
            if groups.last?.0 == key(element) {
                groups[groups.count - 1].1.append(element)
            } else {
                groups.append((key(element), [element]))
            }
        }
    }

    /// Procura na descrição, na categoria e no nome do cartão, sem diferenciar acentos.
    public func matching(_ query: String, cardNames: [String: String] = [:]) -> [Element] {
        let query = query.trimmed
        guard !query.isEmpty else { return self }
        return filter { movement in
            let entry = movement.entry
            return [entry.description, entry.category?.rawValue, entry.cardID.flatMap { cardNames[$0] }]
                .contains {
                    $0?.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], locale: brazil)
                        != nil
                }
        }
    }
}

extension CivilDate {
    /// "Hoje", "Ontem" ou "quinta-feira, 17 de dezembro".
    public static func dayLabel(_ date: String, today: String = Clock.today()) -> String {
        switch days(from: date, to: today) {
        case 0: return "Hoje"
        case 1: return "Ontem"
        default:
            guard let moment = Clock.date(date + "T12:00:00.000") else { return label(date) }
            var style = Date.FormatStyle(
                locale: brazil, calendar: Clock.calendar, timeZone: Clock.timeZone
            ).weekday(.wide).day().month(.wide)
            if date.prefix(4) != today.prefix(4) { style = style.year() }
            return moment.formatted(style)
        }
    }
}
