import Foundation

/// What has been read, as far as the library tells: the latest first.
public struct History: Sendable {
    public var finished: [Book], reading: [Book], genres: [Category], newest: [Book]
    public init(finished: [Book], reading: [Book], genres: [Category] = [], newest: [Book] = []) { self.finished = finished; self.reading = reading; self.genres = genres; self.newest = newest }
}

/// What someone likes to read, drawn from their books and their thumbs.
public struct ReaderProfile: Equatable, Sendable {
    public struct Liking: Equatable, Sendable, Identifiable {
        public let name: String, books: Int
        /// Of all of its kind, from 0 to 1.
        public let share: Double
        public var id: String { name }
    }
    public enum Kind: Equatable, Sendable { case series, author(String), genre(String), explorer, varied }

    public let genres: [Liking], authors: [Liking]
    public let kind: Kind?
    public let finished: Int, reading: Int

    public init(finished: [Book], reading: [Book], tastes: Tastes) {
        let no = Set(tastes.disliked.map(\.id))
        var seen = Set<String>()
        let mine = (finished + reading + tastes.liked).filter { !no.contains($0.id) && seen.insert($0.id).inserted }
        func most(_ names: [String]) -> [Liking] {
            var first: [String: Int] = [:], times: [String: Int] = [:]
            for (i, n) in names.enumerated() { if first[n] == nil { first[n] = i }; times[n, default: 0] += 1 }
            return times.sorted { ($1.value, first[$0.key]!) < ($0.value, first[$1.key]!) }.map { Liking(name: $0.key, books: $0.value, share: Double($0.value) / Double(names.count)) }
        }
        genres = most(mine.map(\.category).filter(Suggestions.isGenre))
        authors = most(mine.flatMap(\.authors))
        self.finished = finished.count; self.reading = reading.count

        let n = Double(mine.count)
        if mine.count < 5 { kind = nil
        } else if Double(mine.filter { $0.series != nil }.count) / n >= 0.6 { kind = .series
        } else if let a = authors.first, Double(a.books) / n >= 0.4 { kind = .author(a.name)
        } else if let g = genres.first, Double(g.books) / n >= 0.6 { kind = .genre(g.name)
        } else if Double(authors.count) / n >= 0.9 { kind = .explorer
        } else { kind = .varied }
    }
}

extension Suggestions {
    /// Out of the usual: genres not read yet, by authors not known.
    public static func different(from h: History, tastes: Tastes, hidden: Set<String> = [], day: String, books: @escaping @Sendable (Query, Int) async throws -> BookPage) async -> [Suggestion] {
        let known = h.finished + h.reading + tastes.liked + tastes.disliked
        let genres = Set(known.map(\.category)), people = Set(known.flatMap(\.authors)), ids = hidden.union(known.map(\.id))
        let tongues = Set(known.compactMap { Titles.language($0) })
        let new = h.genres.filter { isGenre($0.name) && !genres.contains($0.name) }.sorted { dice(day, $0.name) < dice(day, $1.name) }.prefix(4).map(\.name)
        let pages = await withTaskGroup(of: (Int, [Book]).self) { group in
            for (i, g) in new.enumerated() { group.addTask { var q = Query(category: g); q.status = .notStarted; return (i, (try? await books(q, 0))?.items ?? []) } }
            var out = [[Book]](repeating: [], count: new.count)
            for await (i, l) in group { out[i] = l }
            return out
        }
        var used = Set<String>()
        let rows = zip(new, pages).map { g, list -> [Suggestion] in
            list.filter { b in
                !ids.contains(b.id) && people.isDisjoint(with: b.authors) && (b.series == nil || (b.volume ?? 1) <= 1) && (tongues.isEmpty || Titles.language(b).map(tongues.contains) ?? true)
            }.sorted { dice(day, $0.id) < dice(day, $1.id) }.filter { used.insert($0.id).inserted }.prefix(2).map { Suggestion(book: $0, reason: tr("Aún no has leído \(g)")) }
        }
        return (0..<2).flatMap { n in rows.compactMap { $0.count > n ? $0[n] : nil } }
    }
}
