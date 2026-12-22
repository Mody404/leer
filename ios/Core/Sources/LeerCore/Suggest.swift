import Foundation

public struct Suggestion: Identifiable, Equatable, Codable, Sendable {
    public var book: Book
    public var reason: String
    public var id: String { book.id }
}

/// What to read next, going by what has been read: the next in a series, more by the same authors, more of the same genre.
public enum Suggestions {
    /// Libraries are often sorted into folders by year or by batch. Those say nothing about taste.
    static func isGenre(_ category: String) -> Bool {
        !category.isEmpty && category.contains { $0.isLetter } && !["update", "nuevos", "otros", "varios", "sin categoría"].contains(category.lowercased())
    }

    private static func favourites(_ names: [(String, Int)]) -> [String] {
        var score: [String: Int] = [:], order: [String] = []
        for (n, w) in names { if score[n] == nil { order.append(n) }; score[n, default: 0] += w }
        return order.enumerated().sorted { (score[$1.element]!, $0.offset) < (score[$0.element]!, $1.offset) }.map(\.element)
    }

    /// `books` asks the library. A question that fails only leaves its answers out.
    public static func make(finished: [Book], reading: [Book], day: String, limit: Int = 20,
                            books: @Sendable (Query, Int) async throws -> BookPage) async -> [Suggestion] {
        let known = finished.map { ($0, 3) } + reading.map { ($0, 2) }
        var usedIds = Set(known.map(\.0.id)), usedTitles = Set(known.map { $0.0.title.lowercased() })
        func fresh(_ b: Book) -> Bool { !usedIds.contains(b.id) && !usedTitles.contains(b.title.lowercased()) }
        var out: [Suggestion] = []
        func take(_ b: Book, _ reason: String) { usedIds.insert(b.id); usedTitles.insert(b.title.lowercased()); out.append(Suggestion(book: b, reason: reason)) }
        // The same all day, different tomorrow.
        let turn = day.unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) } & 0xFFFF

        for s in favourites(known.compactMap { b, w in b.series.map { ($0, w) } }).prefix(5) {
            var q = Query(series: s); q.status = .notStarted
            guard let r = try? await books(q, 0) else { continue }
            if let next = r.items.filter(fresh).min(by: { $0.title.compare($1.title, options: [.numeric, .caseInsensitive]) == .orderedAscending }) { take(next, "Sigue la serie \(s)") }
        }
        for a in favourites(known.flatMap { b, w in b.authors.map { ($0, w) } }).prefix(5) {
            var q = Query(author: a); q.status = .notStarted
            guard let r = try? await books(q, 0) else { continue }
            // The series already have their next book in the list.
            let series = Set(out.compactMap(\.book.series))
            let some = r.items.filter { b in fresh(b) && !(b.series.map(series.contains) ?? false) }
            for i in 0..<min(3, some.count) { let b = some[(turn + i) % some.count]; if fresh(b) { take(b, "Más de \(a)") } }
        }
        for c in favourites(known.map { ($0.0.category, $0.1) }.filter { isGenre($0.0) }).prefix(3) {
            var q = Query(category: c); q.status = .notStarted
            guard let first = try? await books(q, 0), !first.items.isEmpty else { continue }
            let pages = (first.total + first.items.count - 1) / first.items.count
            var items = first.items
            if pages > 1, turn % pages > 0, let r = try? await books(q, turn % pages), !r.items.isEmpty { items = r.items }
            let some = items.filter(fresh)
            for i in 0..<min(4, some.count) { let b = some[(turn + i * 7) % some.count]; if fresh(b) { take(b, "Porque lees \(c)") } }
        }
        return Array(out.prefix(limit))
    }
}
