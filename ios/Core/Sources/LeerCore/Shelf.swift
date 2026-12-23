import Foundation

/// Books as they are shown: the copies of a same title take one place.
public struct Stacks: Sendable {
    public struct Stack: Identifiable, Equatable, Sendable {
        public let id: String
        public var copies: [Book]
        /// The copy that is being read; if none is, an epub, which suits any screen.
        public var book: Book {
            copies.first { ($0.progress ?? 0) > 0 && $0.finished != true } ?? copies.first { $0.finished == true } ?? copies.first { $0.format == .epub } ?? copies[0]
        }
    }
    public private(set) var list: [Stack] = []
    private var keys: [String: [(at: Int, key: Titles.Key, language: String?)]] = [:]
    private var place: [String: Int] = [:]

    public init(_ books: [Book] = [], together: Bool = true) { self.together = together; add(books) }
    private let together: Bool
    public var isEmpty: Bool { list.isEmpty }
    public var ids: Set<String> { Set(place.keys) }
    public func contains(_ id: String) -> Bool { place[id] != nil }

    public mutating func add(_ books: [Book]) {
        for b in books where place[b.id] == nil {
            guard together else { append(b); continue }
            let k = Titles.Key(b), language = Titles.language(b)
            if let same = keys[k.full]?.first(where: { Self.isCopy($0.key, $0.language, k, language) }) {
                list[same.at].copies.append(b); place[b.id] = same.at
            } else {
                keys[k.full, default: []].append((list.count, k, language)); append(b)
            }
        }
    }
    private mutating func append(_ b: Book) { place[b.id] = list.count; list.append(Stack(id: b.id, copies: [b])) }

    /// Only when nothing speaks against it: the whole title, someone who wrote both, the same volume, and no other language.
    fileprivate static func isCopy(_ a: Titles.Key, _ la: String?, _ b: Titles.Key, _ lb: String?) -> Bool {
        a.full == b.full && !a.full.isEmpty && a.volume == b.volume && !a.people.isDisjoint(with: b.people) && (la == lb || la == nil || lb == nil)
    }
    public static func copies(of book: Book, in books: [Book]) -> [Book] {
        let k = Titles.Key(book), l = Titles.language(book)
        return books.filter { $0.id != book.id && isCopy(k, l, Titles.Key($0), Titles.language($0)) }
    }

    /// Which of those are copies of another. Each is looked at once, however many there are.
    struct Known {
        private var keys: [String: [(key: Titles.Key, language: String?, id: String)]] = [:]
        init(_ books: [Book]) { for b in books { let k = Titles.Key(b); keys[k.full, default: []].append((k, Titles.language(b), b.id)) } }
        func hasCopy(of b: Book) -> Bool {
            let k = Titles.Key(b), l = Titles.language(b)
            return keys[k.full]?.contains { $0.id != b.id && Stacks.isCopy($0.key, $0.language, k, l) } ?? false
        }
    }

    /// Books that no longer belong here.
    public mutating func remove(_ gone: Set<String>) {
        guard gone.contains(where: { place[$0] != nil }) else { return }
        self = Stacks(list.flatMap(\.copies).filter { !gone.contains($0.id) }, together: together)
    }

    /// What is read of a book has changed.
    public mutating func update(_ id: String, progress: Double?, finished: Bool?) {
        guard let i = place[id], let j = list[i].copies.firstIndex(where: { $0.id == id }) else { return }
        list[i].copies[j].progress = progress; list[i].copies[j].finished = finished
    }
}

/// Something reached by reading, or on its way.
public struct Achievement: Codable, Identifiable, Equatable, Sendable {
    public let id: String, name: String, detail: String
    public let have: Int, goal: Int
    public var done: Bool { have >= goal }

    /// `days` are those with some reading, in any order.
    public static func all(finished: [Book], days: [String], seconds: Double) -> [Achievement] {
        let books = Stacks(finished).list.map(\.book)
        func most(_ names: [String]) -> Int { Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +).values.max() ?? 0 }
        let author = most(books.flatMap { Array(Set($0.authors)) })
        let series = most(books.compactMap { $0.series.map { Series($0).key } })
        let genres = Set(books.map(\.category).filter(Suggestions.isGenre)).count
        let run = longestRun(days), hours = Int(seconds / 3600)
        return [
            Achievement(id: "libro", name: tr("El primero"), detail: tr("Terminar un libro"), have: books.count, goal: 1),
            Achievement(id: "semana", name: tr("Una semana entera"), detail: tr("Leer 7 días seguidos"), have: run, goal: 7),
            Achievement(id: "diez", name: tr("Diez libros"), detail: tr("Terminar 10 libros"), have: books.count, goal: 10),
            Achievement(id: "serie", name: tr("Enganche"), detail: tr("Terminar 3 libros de una serie"), have: series, goal: 3),
            Achievement(id: "generos", name: tr("De todo un poco"), detail: tr("Terminar libros de 5 géneros"), have: genres, goal: 5),
            Achievement(id: "mes", name: tr("Un mes sin faltar"), detail: tr("Leer 30 días seguidos"), have: run, goal: 30),
            Achievement(id: "horas", name: tr("Cien horas"), detail: tr("Leer 100 horas en total"), have: hours, goal: 100),
            Achievement(id: "autor", name: tr("Lector fiel"), detail: tr("Terminar 10 libros de un mismo autor"), have: author, goal: 10),
            Achievement(id: "cincuenta", name: tr("Media biblioteca"), detail: tr("Terminar 50 libros"), have: books.count, goal: 50),
            Achievement(id: "cien", name: tr("Cien libros"), detail: tr("Terminar 100 libros"), have: books.count, goal: 100),
        ]
    }
    static func longestRun(_ days: [String]) -> Int {
        var best = 0, now = 0, last = ""
        for d in Set(days).sorted() {
            now = !last.isEmpty && Day.add(1, to: last) == d ? now + 1 : 1
            best = max(best, now); last = d
        }
        return best
    }
}

/// So many books in a year.
public struct Challenge: Equatable, Sendable {
    public let goal: Int, done: Int
    /// How many books ahead of an even pace; below zero, behind.
    public let ahead: Int
    /// `today` may be in another year: then it is over, or yet to begin.
    public init(year: String, goal: Int, done: Int, today: String) {
        self.goal = goal; self.done = done
        let first = year + "-01-01", end = year + "-12-31"
        let gone = today < first ? 0 : Day.between(first, min(today, end)).count
        ahead = done - goal * gone / max(1, Day.between(first, end).count)
        over = today > end
    }
    public let over: Bool
    public var text: String {
        if done >= goal { return done == goal ? tr("Reto cumplido") : tr("Reto cumplido, y \(done - goal) más") }
        let left = goal - done
        if over { return left == 1 ? tr("Faltó 1 libro") : tr("Faltaron \(left) libros") }
        if ahead > 0 { return ahead == 1 ? tr("Vas 1 libro por delante") : tr("Vas \(ahead) libros por delante") }
        if ahead == 0 { return tr("Vas al día") }
        return left == 1 ? tr("Te queda 1 libro") : tr("Te quedan \(left) libros")
    }
}

public enum Notes {
    /// Saved words as Markdown, book by book.
    public static func words(_ list: [(text: String, sentence: String, book: String)]) -> String {
        var order: [String] = [], by: [String: [String]] = [:]
        for w in list {
            if by[w.book] == nil { order.append(w.book) }
            let sentence = w.sentence.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            by[w.book, default: []].append("- **\(plain(w.text))**" + (sentence.isEmpty ? "" : ": \(plain(sentence))"))
        }
        return ([tr("# Mis palabras")] + order.map { "## \(plain($0))\n\n" + by[$0]!.joined(separator: "\n") }).joined(separator: "\n\n") + "\n"
    }
    private static func plain(_ s: String) -> String { s.reduce(into: "") { if "\\*_`[]<>#".contains($1) { $0.append("\\") }; $0.append($1) } }
    /// A title that can be the name of a file.
    public static func fileName(_ title: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.controlCharacters).union(.newlines)
        let t = title.components(separatedBy: bad).joined(separator: " ").split(separator: " ").joined(separator: " ").drop { $0 == "." }
        var out = String(t.prefix(80)).trimmingCharacters(in: .whitespaces)
        while out.utf8.count > 200 { out.removeLast() }
        return out.isEmpty ? tr("Libro") : out
    }
}

/// The challenges of each year, which the app keeps apart from the rest, inside the same backup.
public enum BackupGoals {
    private struct Part: Codable { var retos: [String: Int] }
    /// `backup` is a JSON object; whoever does not know about this part leaves it aside.
    public static func add(_ goals: [String: Int], to backup: Data) -> Data {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        guard !goals.isEmpty, backup.last == UInt8(ascii: "}"), backup.count > 2, let part = try? e.encode(Part(retos: goals)) else { return backup }
        return backup.dropLast() + Data(",".utf8) + part.dropFirst()
    }
    public static func read(_ backup: Data) -> [String: Int] {
        let all = (try? JSONDecoder().decode(Part.self, from: backup))?.retos ?? [:]
        return all.filter { $0.key.count == 4 && Int($0.key) != nil && (1...500).contains($0.value) }
    }
}
