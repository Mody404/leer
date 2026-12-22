import Foundation

/// When a book will be finished, going by how long it has taken so far and what is read a day.
public struct Forecast: Equatable, Sendable {
    public let minutes: Int
    /// "2027-01-01"; nil when nothing has been read lately, or it would be too far away to mean anything.
    public let day: String?
    /// `seconds` is what has been read of this book, on this device. nil with too little to go by.
    public init?(progress p: Double, seconds: Double, lately: [DayAmount], today: String) {
        guard p >= 0.05, p < 1, seconds >= 600 else { return nil }
        let left = seconds * (1 - p) / p
        minutes = max(1, Int((left / 60).rounded()))
        let daily = lately.isEmpty ? 0 : Double(lately.reduce(0) { $0 + $1.seconds }) / Double(lately.count)
        guard daily >= 60 else { day = nil; return }
        // What is left of today counts as the first of the days.
        let days = left <= daily ? 0 : Int((left / daily).rounded(.up))
        guard days <= 120 else { day = nil; return }
        day = Day.add(days, to: today)
    }
}

public enum Quote {
    /// One of the sentences underlined: the same all day. `after` goes on to another one.
    public static func ofTheDay(_ marks: [Mark], day: String, after n: Int = 0) -> Mark? {
        let good = marks.filter { m in m.color != nil && (30...420).contains(m.text?.trimmingCharacters(in: .whitespacesAndNewlines).count ?? 0) }.sorted { $0.id < $1.id }
        guard !good.isEmpty else { return nil }
        let dice = Suggestions.dice(day, "frase")
        return good[(Int(dice % UInt64(good.count)) + n) % good.count]
    }
}

extension Suggestions {
    /// Others of its kind by other people: the rest of the series and of the author have a place of their own.
    public static func like(_ book: Book, hidden: Set<String> = [], day: String, books: @escaping @Sendable (Query, Int) async throws -> BookPage) async -> [Book] {
        await make(finished: [book], reading: [], day: day, hidden: hidden, limit: 24, questions: 3, books: books)
            .map(\.book).filter { b in Set(b.authors).isDisjoint(with: book.authors) }.prefix(12).map { $0 }
    }
}
