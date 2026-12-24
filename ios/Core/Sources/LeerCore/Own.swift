import Foundation

// What a person keeps about their books. It is only theirs: the server keeps it for their other devices.

public struct BookList: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var books: [Book]
    public init(id: String = UUID().uuidString.lowercased(), name: String, books: [Book] = []) { self.id = id; self.name = name; self.books = books }
}

public struct Opinion: Codable, Equatable, Sendable {
    /// From 1 to 5; 0 is none.
    public var stars: Int
    public var text: String
    /// The thumb up or down; nil when neither.
    public var liked: Bool?
    /// The book itself, with a thumb: it may be one never opened here, and suggestions go by its author and genre.
    var book: Book?
    /// The others who read from the same server can see it.
    public var shared: Bool?
    public init(stars: Int, text: String, liked: Bool? = nil, shared: Bool? = nil) { self.stars = stars; self.text = text; self.liked = liked; self.shared = shared }
    /// nil when it says nothing.
    var fitted: Opinion? {
        var o = Opinion(stars: min(5, max(0, stars)), text: text.trimmingCharacters(in: .whitespacesAndNewlines), liked: liked)
        if liked != nil { o.book = book }
        if shared == true, o.stars > 0 || !o.text.isEmpty { o.shared = true }
        return o.stars == 0 && o.text.isEmpty && o.liked == nil ? nil : o
    }
}

/// The books with a thumb up and with a thumb down.
public struct Tastes: Equatable, Sendable {
    public var liked: [Book]
    public var disliked: [Book]
    /// What was answered about tastes; nil when it was never asked.
    public var likings: Likings?
    public init(liked: [Book] = [], disliked: [Book] = [], likings: Likings? = nil) { self.liked = liked; self.disliked = disliked; self.likings = likings }
}

/// A word met while reading, with the sentence it was in.
public struct Word: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var text: String
    public var sentence: String
    public var bookId: String
    public var bookTitle: String
    public var savedAt: Int64
    public var known: Bool
    /// Where it was, written by the PocketBook app: it goes with the word, so as not to lose it on the way.
    public var location: String?
    public init(id: String = UUID().uuidString.lowercased(), text: String, sentence: String, bookId: String, bookTitle: String, savedAt: Int64 = nowMs(), known: Bool = false) {
        self.id = id; self.text = text; self.sentence = sentence; self.bookId = bookId; self.bookTitle = bookTitle; self.savedAt = savedAt; self.known = known
        self = fitted
    }
    /// Without the signs around it, that come along when selecting with a finger.
    var fitted: Word {
        func clean(_ s: String, _ n: Int) -> String { String(s.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(n)) }
        var w = self
        w.text = clean(text, 200).trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)); w.sentence = clean(sentence, 600)
        return w
    }
    /// Accents tell words apart; capitals do not.
    func isSame(as o: Word) -> Bool { bookId == o.bookId && text.lowercased() == o.text.lowercased() }
    /// The same for two that are the same.
    var key: String { bookId + "\u{0}" + text.lowercased() }
}

public struct Finished: Codable, Equatable, Sendable {
    public var book: Book
    /// "2026-12-22"
    public var day: String
    public init(book: Book, day: String) { self.book = book; self.day = day }
    func isSame(as o: Finished) -> Bool { book.id == o.book.id && day == o.day }
}

public enum BackupError: LocalizedError, Equatable, Sendable {
    case foreign, damaged, newer, notReady
    public var errorDescription: String? {
        switch self {
        case .foreign: return tr("Ese archivo no es una copia de seguridad de Ratona.")
        case .damaged: return tr("La copia está dañada o incompleta. No se ha cambiado nada.")
        case .newer: return tr("Esta copia se hizo con una versión más nueva de Ratona. Actualiza la app para recuperarla.")
        case .notReady: return tr("Ahora mismo no se pueden leer tus datos. Desbloquea el dispositivo e inténtalo de nuevo.")
        }
    }
}

struct Backup: Codable {
    static let mark = "leer-copia", current = 1
    private struct Head: Decodable { var app: String; var version: Int }
    /// The first of the keys in alphabetical order, so that even half a file can be told to be one of ours.
    var app = Backup.mark
    var version = Backup.current
    var lists: [BookList], opinions: [String: Opinion], words: [Word], wished: [Book], hidden: [String], days: [String: Int], finished: [Finished], pace: Store.Pace?
    var likings: Likings?
    var plans: [String: Plan]?

    init(lists: [BookList], opinions: [String: Opinion], words: [Word], wished: [Book], hidden: [String], days: [String: Int], finished: [Finished], pace: Store.Pace?, likings: Likings? = nil, plans: [String: Plan]? = nil) {
        self.lists = lists; self.opinions = opinions; self.words = words; self.wished = wished; self.hidden = hidden; self.days = days; self.finished = finished; self.pace = pace; self.likings = likings; self.plans = plans
    }
    func data() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try e.encode(self)
    }
    init(_ data: Data) throws {
        let d = JSONDecoder()
        guard let head = try? d.decode(Head.self, from: data) else { throw data.starts(with: Data("{\"app\":\"\(Self.mark)\"".utf8)) ? BackupError.damaged : BackupError.foreign }
        guard head.app == Self.mark else { throw BackupError.foreign }
        guard head.version <= Self.current else { throw BackupError.newer }
        guard let b = try? d.decode(Backup.self, from: data) else { throw BackupError.damaged }
        self = b
    }
}

// MARK: Two devices that have both changed something

/// What this device and the server last agreed on, in few words: enough to tell what each has added, changed or taken away since.
struct OwnTrace: Codable, Equatable {
    struct List: Codable, Equatable { var name: String; var books: [String] }
    struct Said: Codable, Equatable {
        var stars: Int, text: String, liked: Bool?, shared: Bool?
        init(_ o: Opinion) { stars = o.stars; text = o.text.isEmpty ? "" : OwnTrace.hash(o.text.utf8); liked = o.liked; shared = o.shared }
    }
    var lists: [String: List] = [:], opinions: [String: Said] = [:], words: [String: Bool] = [:]
    var wished: [String] = [], hidden: [String] = []
    /// These are never taken away: only whether they are the same.
    var finished = "", likings = ""
    /// nil without any, as in what earlier versions wrote.
    var plans: String?

    init() {}
    init(_ b: Backup) {
        lists = Dictionary(b.lists.map { ($0.id, List(name: $0.name, books: $0.books.map(\.id))) }) { $1 }
        opinions = b.opinions.mapValues(Said.init)
        words = Dictionary(b.words.map { ($0.id, $0.known) }) { $1 }
        wished = b.wished.map(\.id); hidden = b.hidden
        finished = Self.hash(b.finished.map { $0.day + $0.book.id }.joined(separator: "|").utf8)
        likings = Self.mark(b.likings)
        if let p = b.plans, !p.isEmpty { plans = Self.hash(p.sorted { $0.key < $1.key }.map { "\($0.key)\($0.value.until)\($0.value.set)" }.joined(separator: "|").utf8) }
    }
    static func mark(_ l: Likings?) -> String {
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        return l.flatMap { try? e.encode($0) }.map { hash($0) } ?? ""
    }
    static func hash(_ d: some Sequence<UInt8>) -> String { String(d.reduce(UInt64(0xcbf2_9ce4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }, radix: 16) }
}

extension Backup {
    /// Without what the library says each book is about, which would be most of what is sent.
    var slim: Backup {
        func bare(_ b: Book) -> Book { var b = b; b.description = nil; return b }
        var o = self
        for i in o.lists.indices { o.lists[i].books = o.lists[i].books.map(bare) }
        o.opinions = o.opinions.mapValues { var o = $0; o.book = o.book.map(bare); return o }
        o.wished = o.wished.map(bare)
        o.finished = o.finished.map { Finished(book: bare($0.book), day: $0.day) }
        return o
    }

    /// `self` is what is here. What only one side changed stays as that side left it. Where both did, what is here counts, and
    /// something changed always wins over something taken away: better a list too many than one lost.
    /// Without knowing what they last agreed on, nothing is taken away.
    func merged(with theirs: Backup, since: OwnTrace?) -> Backup {
        let was = since ?? OwnTrace()
        // Nothing has changed here: it is as they say, down to the order. Were it put in another one, it would be sent back for ever.
        if since != nil, OwnTrace(self) == was {
            // An app from before the plans, or the tastes, sends everything back without them.
            var out = theirs
            out.plans = Plan.both(plans, theirs.plans)
            out.likings = theirs.likings ?? likings
            return out
        }
        var out = self
        out.lists = lists(with: theirs, was)
        out.opinions = opinions(with: theirs, was)
        out.words = words(with: theirs, was)
        out.wished = Self.both(wished, theirs.wished, was.wished, \.id)
        out.hidden = Self.both(hidden, theirs.hidden, was.hidden, \.self)
        var ended = Set(finished.map { $0.day + $0.book.id })
        out.finished += theirs.finished.filter { ended.insert($0.day + $0.book.id).inserted }
        if likings == nil || (since != nil && OwnTrace.mark(likings) == was.likings) { out.likings = theirs.likings ?? likings }
        out.plans = Plan.both(plans, theirs.plans)
        return out
    }

    private static func both<T>(_ mine: [T], _ theirs: [T], _ was: [String], _ id: (T) -> String) -> [T] {
        if mine.map(id) == was { return theirs }
        let there = Set(theirs.map(id)), before = Set(was)
        var seen = before
        let left = mine.filter { let i = id($0); seen.insert(i); return there.contains(i) || !before.contains(i) }
        return left + theirs.filter { seen.insert(id($0)).inserted }
    }

    private func lists(with theirs: Backup, _ was: OwnTrace) -> [BookList] {
        func same(_ l: BookList, _ t: OwnTrace.List) -> Bool { l.name == t.name && l.books.map(\.id) == t.books }
        let there = Dictionary(theirs.lists.map { ($0.id, $0) }) { a, _ in a }, here = Set(lists.map(\.id))
        var out: [BookList] = []
        for var l in lists {
            let before = was.lists[l.id]
            if let t = there[l.id] {
                if l.name == before?.name { l.name = t.name }
                l.books = Self.both(l.books, t.books, before?.books ?? [], \.id)
            } else if let before, same(l, before) { continue }
            out.append(l)
        }
        for t in theirs.lists where !here.contains(t.id) {
            if let before = was.lists[t.id] { if !same(t, before) { out.append(t) }; continue }
            // Made by hand on both, with the same name.
            if let i = out.firstIndex(where: { there[$0.id] == nil && Titles.fold($0.name) == Titles.fold(t.name) && $0.name.count == t.name.count }) {
                out[i].books = Self.both(out[i].books, t.books, [], \.id)
            } else { out.append(t) }
        }
        return out
    }

    private func opinions(with theirs: Backup, _ was: OwnTrace) -> [String: Opinion] {
        var out: [String: Opinion] = [:]
        for id in Set(opinions.keys).union(theirs.opinions.keys) {
            let before = was.opinions[id]
            switch (opinions[id], theirs.opinions[id]) {
            case (let m?, let t?): out[id] = Self.both(m, t, before)
            // Taken away on the other side, unless it has been changed since.
            case (let o?, nil), (nil, let o?): if before != OwnTrace.Said(o) { out[id] = o }
            case (nil, nil): break
            }
        }
        return out
    }
    /// The thumb may come from one device and the stars from the other.
    private static func both(_ m: Opinion, _ t: Opinion, _ was: OwnTrace.Said?) -> Opinion {
        let mine = OwnTrace.Said(m), none = OwnTrace.Said(Opinion(stars: 0, text: "")), before = was ?? none
        var o = m
        if mine.stars == before.stars { o.stars = t.stars }
        if mine.text == before.text { o.text = t.text }
        if mine.liked == before.liked { o.liked = t.liked }
        if mine.shared == before.shared { o.shared = t.shared }
        o.book = o.liked == nil ? nil : m.book ?? t.book
        return o.fitted ?? m
    }

    private func words(with theirs: Backup, _ was: OwnTrace) -> [Word] {
        let there = Dictionary(theirs.words.map { ($0.id, $0) }) { a, _ in a }
        var out: [Word] = [], here = Set<String>(), same = Set<String>()
        for var w in words {
            here.insert(w.id)
            if let t = there[w.id] { if w.known == was.words[w.id] { w.known = t.known } } else if was.words[w.id] == w.known { continue }
            out.append(w); same.insert(w.key)
        }
        for t in theirs.words where !here.contains(t.id) && was.words[t.id] != t.known && same.insert(t.key).inserted { out.append(t) }
        return out.enumerated().sorted { ($1.element.savedAt, $0.offset) < ($0.element.savedAt, $1.offset) }.map(\.element)
    }
}

/// A stretch of text in a PDF: characters of what the page says, counted as `NSString` does. Pages count from 1.
public struct PdfSpan: Equatable, Sendable {
    public var page: Int
    public var start: Int
    public var length: Int
    public init(page: Int, start: Int, length: Int) { self.page = page; self.start = start; self.length = length }

    private struct Written: Codable { var page: Int; var start: Int; var length: Int }
    public init?(location: String) {
        guard location.hasPrefix("{"), let w = try? JSONDecoder().decode(Written.self, from: Data(location.utf8)), w.page > 0, w.start >= 0, w.length > 0 else { return nil }
        self.init(page: w.page, start: w.start, length: w.length)
    }
    public var location: String { "{\"length\":\(length),\"page\":\(page),\"start\":\(start)}" }
}
