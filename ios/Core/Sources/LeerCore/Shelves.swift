import Foundation

private func fold(_ s: String) -> String {
    s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Language.locale).lowercased()
}
private func words(_ s: String) -> [String] { fold(s).split { !$0.isLetter && !$0.isNumber }.map(String.init) }

extension Series {
    /// Whether two names are of the same series, each with its volume or without.
    public static func isSame(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return false }
        return Series(a).key == Series(b).key
    }
    /// In the order they are meant to be read, as far as names and numbers tell.
    public static func sorted(_ books: [Book]) -> [Book] {
        books.map { (book: $0, volume: $0.volume) }.sorted { a, b in
            if let x = a.volume, let y = b.volume, x != y { return x < y }
            if (a.volume == nil) != (b.volume == nil) { return a.volume != nil }
            let order = a.book.title.compare(b.book.title, options: [.numeric, .caseInsensitive, .diacriticInsensitive])
            return order == .orderedSame ? a.book.id < b.book.id : order == .orderedAscending
        }.map(\.book)
    }
    /// The first one after `book` that has not been finished: one half read goes before the one that follows it, and another file of
    /// a book already read does not count.
    public static func next(after book: Book, in books: [Book]) -> Book? {
        let all = sorted(books)
        guard let i = all.firstIndex(where: { $0.id == book.id }) else { return nil }
        let read = Stacks.Known([book] + all.filter { $0.finished == true })
        return all[(i + 1)...].first { b in b.finished != true && !read.hasCopy(of: b) }
    }
    /// Asks the library for the whole series, in order.
    public static func load(_ name: String, books: @Sendable (Query, Int) async throws -> BookPage) async throws -> [Book] {
        let found = try await everything(Query(wholeSeries: name), upTo: 300, books: books).filter { isSame($0.series, name) }
        return sorted(found.isEmpty ? try await everything(Query(series: name), upTo: 300, books: books) : found)
    }
}

/// Every page of a question, one after another.
public func everything(_ q: Query, upTo limit: Int, books: @Sendable (Query, Int) async throws -> BookPage) async throws -> [Book] {
    var out: [Book] = [], seen: Set<String> = [], page = 0
    while true {
        let r = try await books(q, page)
        let before = out.count
        for b in r.items where seen.insert(b.id).inserted { out.append(b) }
        page += 1
        // A page with nothing new is the end, whatever the total says: the library may have changed meanwhile.
        if out.count == before || out.count >= min(r.total, limit) { return out }
    }
}

/// Finds a letter in a long list sorted by title, by asking for a few of its pages.
public enum Alphabet {
    /// Accents and opening signs come after the Z in the server's order.
    public static let others = "Otros"
    public static let letters: [String] = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init) + [others]

    /// The way the server compares titles. The first ones only knew the plain letters; for those that sort as people do, `folded`, É is E and ¿ is nothing.
    static func key(_ s: String, folded: Bool = false) -> [UInt32] {
        folded ? Titles.order(s).unicodeScalars.map(\.value) : s.unicodeScalars.map { $0.value >= 65 && $0.value <= 90 ? $0.value + 32 : $0.value }
    }
    static func isBefore(_ title: String, _ letter: String, folded: Bool = false) -> Bool {
        let limit: [UInt32] = letter == others ? [123] : key(letter)
        return key(title, folded: folded).lexicographicallyPrecedes(limit)
    }
    /// The books of a page from the letter on.
    public static func from(_ letter: String, in page: BookPage) -> [Book] { Array(page.items.drop { isBefore($0.title, letter, folded: page.sortsAsPeopleDo) }) }
    public struct Spot: Sendable { public var page: Int; public var items: [Book]; public var total: Int; public var pageSize: Int }

    /// The page where the letter starts, with what comes before it left out. nil when nothing starts there or later.
    public static func find(_ letter: String, page load: @Sendable (Int) async throws -> BookPage) async throws -> Spot? {
        let first = try await load(0)
        guard !first.items.isEmpty else { return nil }
        let size = first.items.count, pages = max(1, (first.total + size - 1) / size)
        var low = 0, high = pages, seen: [Int: BookPage] = [0: first]
        // The first page whose last book is not before the letter.
        while low < high {
            let middle = (low + high) / 2
            var p = seen[middle]
            if p == nil { p = try await load(middle); seen[middle] = p }
            if let last = p?.items.last, isBefore(last.title, letter, folded: first.sortsAsPeopleDo) { low = middle + 1 } else { high = middle }
        }
        guard low < pages, let p = seen[low] else { return nil }
        return Spot(page: low, items: from(letter, in: p), total: first.total, pageSize: size)
    }
}

extension BookPage {
    /// What this server knows how to do that the first ones did not.
    public var sortsAsPeopleDo: Bool { can?.contains("fold") == true }
    public var knowsFormats: Bool { can?.contains("format") == true }
}

extension Query {
    /// Whether a book as it stands belongs in the answer, as far as its reading goes.
    public func fits(progress: Double?, finished: Bool?) -> Bool {
        let started = (progress ?? 0) > 0 || finished == true
        switch status {
        case .all: return true
        case .inProgress: return started && finished != true
        case .notStarted: return !started
        case .finished: return finished == true
        }
    }
    /// The same question, answered with the books at hand.
    public func answer(from books: [Book]) -> [Book] {
        let wanted = words(text)
        let found = books.filter { b in
            if let category, b.category != category { return false }
            if let author, !b.authors.contains(author) { return false }
            if let series, b.series != series { return false }
            if let format, b.format != format { return false }
            if !fits(progress: b.progress, finished: b.finished) { return false }
            guard !wanted.isEmpty else { return true }
            let have = words(b.title + " " + b.authors.joined(separator: " ") + " " + (b.series ?? ""))
            return wanted.allSatisfy { w in have.contains { $0.hasPrefix(w) } }
        }
        // Worked out once for each, and not each time two are compared.
        struct Key { let text: String, digits: Bool
            init(_ s: String) { text = Titles.order(s); digits = text.utf8.contains { (48...57).contains($0) } }
            /// Only when both have numbers does "10" have to go after "9".
            func compare(_ o: Key) -> ComparisonResult { digits && o.digits ? text.compare(o.text, options: .numeric) : text == o.text ? .orderedSame : text < o.text ? .orderedAscending : .orderedDescending }
        }
        let keyed = found.map { (book: $0, title: Key($0.title), author: Key(sort == .author ? $0.authors.first ?? "" : "")) }
        return keyed.sorted { a, b in
            if sort == .added, a.book.addedAt != b.book.addedAt { return a.book.addedAt > b.book.addedAt }
            let who = a.author.compare(b.author)
            if who != .orderedSame { return who == .orderedAscending }
            let r = a.title.compare(b.title)
            return r == .orderedSame ? a.book.id < b.book.id : r == .orderedAscending
        }.map(\.book)
    }
}

/// The latest searches, the last one first.
public enum Recents {
    public static func adding(_ text: String, to list: [String], limit: Int = 8) -> [String] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 2 else { return list }
        return Array(([t] + list.filter { fold($0) != fold(t) }).prefix(limit))
    }
}

/// Which parts of a screen are shown and in what order, kept as "a,-b,c": the dash hides one.
public struct Arrangement: Equatable, Sendable {
    public struct Part: Equatable, Identifiable, Sendable { public let id: String; public var shown: Bool }
    public var parts: [Part]
    /// Parts added by a later version go at the end; those that no longer exist are left out.
    public init(_ saved: String, all: [String]) {
        var out: [Part] = []
        for word in saved.split(separator: ",") {
            let hidden = word.hasPrefix("-"), id = String(hidden ? word.dropFirst() : word)
            if all.contains(id), !out.contains(where: { $0.id == id }) { out.append(Part(id: id, shown: !hidden)) }
        }
        for id in all where !out.contains(where: { $0.id == id }) { out.append(Part(id: id, shown: true)) }
        parts = out
    }
    public var saved: String { parts.map { ($0.shown ? "" : "-") + $0.id }.joined(separator: ",") }
    public var shown: [String] { parts.filter(\.shown).map(\.id) }
}

/// The authors in a list of books sorted by author, each with their series.
public struct Writer: Identifiable, Equatable, Sendable {
    public var name: String
    public var series: [String]
    public var id: String { name }
    public static func adding(_ books: [Book], to list: [Writer]) -> [Writer] {
        var out = list, place: [String: Int] = [:]
        for (i, w) in out.enumerated() { place[w.name] = i }
        for b in books {
            guard let name = b.authors.first, !name.isEmpty else { continue }
            let i = place[name] ?? out.count
            if i == out.count { out.append(Writer(name: name, series: [])); place[name] = i }
            if let s = b.series.map({ Series($0).name }), !out[i].series.contains(where: { Series.isSame($0, s) }) { out[i].series.append(s) }
        }
        return out
    }
}

/// Colours as 0xRRGGBB, and whether they can be told apart.
public enum Tone {
    static func light(_ rgb: Int) -> Double {
        func c(_ shift: Int) -> Double { let v: Double = Double((rgb >> shift) & 255) / 255; return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * c(16) + 0.7152 * c(8) + 0.0722 * c(0)
    }
    public static func contrast(_ a: Int, _ b: Int) -> Double {
        let x = light(a), y = light(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
    public static func mix(_ a: Int, _ b: Int, _ t: Double) -> Int {
        func c(_ shift: Int) -> Int {
            let from = Double((a >> shift) & 255), to = Double((b >> shift) & 255)
            let v: Double = from + (to - from) * t
            return Int(v.rounded()) << shift
        }
        return c(16) | c(8) | c(0)
    }
    /// The colour itself, or as little darker or lighter as it takes to read it on `page`.
    public static func readable(_ rgb: Int, on page: Int, least: Double = 3.5) -> Int {
        let end = contrast(0x000000, page) > contrast(0xFFFFFF, page) ? 0x000000 : 0xFFFFFF
        for step in 0...20 { let c = mix(rgb, end, Double(step) / 20); if contrast(c, page) >= least { return c } }
        return end
    }
    /// White or near black, whichever reads better on top.
    public static func over(_ rgb: Int) -> Int { contrast(0xFFFFFF, rgb) >= 3.5 || contrast(0xFFFFFF, rgb) >= contrast(0x141414, rgb) ? 0xFFFFFF : 0x141414 }
}
