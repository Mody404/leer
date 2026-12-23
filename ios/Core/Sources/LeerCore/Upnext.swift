import Foundation

/// What comes next in the series someone has read.
public enum Sequels {
    public struct Found: Sendable {
        public var books: [Book]
        /// Whether every question had an answer.
        public var whole: Bool
    }
    /// The last book read of each series, the latest first. One that is being read needs no reminder.
    public static func last(finished: [Book], reading: [Book], limit: Int = 8) -> [Book] {
        var seen = Set(reading.compactMap { $0.series.map { Series($0).key } })
        // Those without a date keep the order they came in, behind the rest.
        let latest = finished.enumerated().sorted { ($1.element.readAt ?? 0, $0.offset) < ($0.element.readAt ?? 0, $1.offset) }.map(\.element)
        return Array(latest.filter { b in b.series.map { seen.insert(Series($0).key).inserted } ?? false }.prefix(limit))
    }
    /// None when another of them is half read, or there is nothing left.
    public static func next(after book: Book, in all: [Book]) -> Book? {
        // Another file of something already finished, opened once, is not a book half read.
        let done = all.filter { $0.finished == true }
        if all.contains(where: { isHalfRead($0) && Stacks.copies(of: $0, in: done).isEmpty }) { return nil }
        guard let next = Series.next(after: book, in: all) else { return nil }
        // Of several files of the same book, the one that suits any screen.
        return next.format == .epub ? next : Stacks.copies(of: next, in: all).first { $0.format == .epub && $0.finished != true } ?? next
    }
    /// Asks about the latest series, all at once.
    public static func find(finished: [Book], reading: [Book], limit: Int = 8, series: @escaping @Sendable (String) async throws -> [Book]) async -> Found {
        let last = last(finished: finished, reading: reading, limit: limit)
        return await withTaskGroup(of: (Int, Book?, Bool).self) { group in
            for (i, b) in last.enumerated() {
                group.addTask {
                    guard let all = try? await series(Series(b.series ?? "").name) else { return (i, nil, false) }
                    return (i, next(after: b, in: all), true)
                }
            }
            var out = [Book?](repeating: nil, count: last.count), whole = true
            for await (i, b, answered) in group { out[i] = b; whole = whole && answered }
            return Found(books: out.compactMap { $0 }, whole: whole)
        }
    }
    /// The one to open now: the one half read, the next one, or the first if none has been read.
    public static func current(in books: [Book]) -> Book? {
        let all = Series.sorted(books)
        if let half = all.first(where: isHalfRead) { return half }
        guard let last = all.last(where: { $0.finished == true }) else { return all.first }
        return next(after: last, in: all)
    }
    private static func isHalfRead(_ b: Book) -> Bool { b.finished != true && (b.progress ?? 0) > 0 }
}

/// Books with little left to read, the least first.
public enum Nearly {
    public static func find(in books: [Book], from: Double = 0.75) -> [Book] {
        books.filter { $0.finished != true && ($0.progress ?? 0) >= from }.sorted { ($0.progress ?? 0) > ($1.progress ?? 0) }
    }
}

extension Day {
    /// Monday is 0.
    static func weekday(_ day: String) -> Int { date(day).map { (calendar(utc).component(.weekday, from: $0) + 5) % 7 } ?? 0 }
    /// Whether two days are in the same week, month or year. Weeks begin on Monday.
    public static func isSame(_ period: Period, _ a: String, _ b: String) -> Bool {
        func monday(_ day: String) -> String { add(-weekday(day), to: day) }
        switch period {
        case .week: return monday(a) == monday(b)
        case .month: return a.prefix(7) == b.prefix(7)
        case .year: return a.prefix(4) == b.prefix(4)
        }
    }
}
