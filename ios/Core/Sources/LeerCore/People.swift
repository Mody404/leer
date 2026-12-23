import Foundation

/// Authors who write the same kind of thing as another, going by the folders of the library.
public struct Kin: Identifiable, Equatable, Sendable {
    public let name: String
    /// The kinds they have in common.
    public let shared: [String]
    /// One of their books, for its cover.
    public let book: Book
    public var id: String { name }

    /// At most four questions. Nothing when the folders of this author say little, or when fewer than three others come out of it.
    public static func find(author: String, books mine: [Book], limit: Int = 10, ask: @escaping @Sendable (Query, Int) async throws -> BookPage) async -> [Kin] {
        var times: [String: Int] = [:]
        // "Novela" brings together people with nothing in common.
        for b in mine where Suggestions.isGenre(b.category) && Genre.of(b.category) != [.narrativa] { times[b.category, default: 0] += 1 }
        let kinds = times.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(2).map(\.key)
        let found = await withTaskGroup(of: [Book].self) { group in
            for k in kinds {
                group.addTask {
                    guard let first = try? await ask(Query(category: k), 0), !first.items.isEmpty else { return [] }
                    let pages = (first.total + first.items.count - 1) / first.items.count
                    // They come by title: in a long list, another page brings other people.
                    guard pages > 1, let more = try? await ask(Query(category: k), 1 + Int(Suggestions.dice(author, k) % UInt64(pages - 1))) else { return first.items }
                    return first.items + more.items
                }
            }
            return await group.reduce(into: []) { $0 += $1 }
        }
        var by: [String: (books: [Book], kinds: Set<String>)] = [:], seen = Set<String>()
        for b in found where seen.insert(b.id).inserted && !b.authors.contains(author) {
            guard let a = b.authors.first, !a.isEmpty else { continue }
            by[a, default: ([], [])].books.append(b); by[a]!.kinds.insert(b.category)
        }
        // A single book may be there by chance.
        let good = by.filter { $0.value.books.count > 1 }.sorted { a, b in
            if a.value.kinds.count != b.value.kinds.count { return a.value.kinds.count > b.value.kinds.count }
            if a.value.books.count != b.value.books.count { return a.value.books.count > b.value.books.count }
            return a.key < b.key
        }
        guard good.count > 2 else { return [] }
        return good.prefix(limit).map { n, v in Kin(name: n, shared: kinds.filter(v.kinds.contains), book: v.books.min { $0.id < $1.id }!) }
    }
}

/// The authors and the series, among some books, that have in their name what was looked for.
public struct Names: Equatable, Sendable {
    public var authors: [String], series: [String]
    public init(authors: [String] = [], series: [String] = []) { self.authors = authors; self.series = series }
    public var isEmpty: Bool { authors.isEmpty && series.isEmpty }

    public static func matching(_ text: String, in books: [Book], limit: Int = 4) -> Names {
        let wanted = Titles.fold(text).split(separator: " ")
        guard !wanted.isEmpty else { return Names() }
        func fits(_ name: String) -> Bool { let have = Titles.fold(name).split(separator: " "); return wanted.allSatisfy { w in have.contains { $0.hasPrefix(w) } } }
        /// Those with most books first, each once however it is written.
        func most(_ names: [String]) -> [String] {
            var n: [String: Int] = [:], first: [String: (at: Int, name: String)] = [:]
            for (i, name) in names.enumerated() where fits(name) { let k = Titles.fold(name); n[k, default: 0] += 1; if first[k] == nil { first[k] = (i, name) } }
            return n.sorted { ($1.value, first[$0.key]!.at) < ($0.value, first[$1.key]!.at) }.prefix(limit).map { first[$0.key]!.name }
        }
        return Names(authors: most(books.flatMap(\.authors)), series: most(books.compactMap { $0.series.map { Series($0).name } }))
    }
}

/// The days of a week or a month, with how much was read on each.
public struct ReadingCalendar: Equatable, Sendable {
    public struct Cell: Equatable, Identifiable, Sendable {
        public let day: String
        public let read: Bool
        /// nil when nothing was read, or when that was on another device: the server only says that there was some reading.
        public let minutes: Int?
        /// From 0, nothing, to 4, an hour or more.
        public let level: Int
        /// Still to come.
        public let ahead: Bool
        public var id: String { day }
        public var number: Int { Int(day.suffix(2)) ?? 0 }
    }
    public let days: [Cell]
    /// How many places are empty before the first, with the weeks beginning on Monday.
    public let before: Int

    /// `read` is what the server tells, from every device; `seconds`, what this one knows.
    public init(from: String, to: String, read: Set<String>, seconds: [String: Int], today: String) {
        days = Day.between(from, to).map { d in
            // Less than a minute is opening a book by mistake, and the server does not count it either.
            let minutes = (seconds[d] ?? 0) / 60, some = minutes > 0
            return Cell(day: d, read: some || read.contains(d), minutes: some ? minutes : nil, level: some ? (minutes < 15 ? 1 : minutes < 30 ? 2 : minutes < 60 ? 3 : 4) : read.contains(d) ? 1 : 0, ahead: d > today)
        }
        before = Day.weekday(from)
    }
}
