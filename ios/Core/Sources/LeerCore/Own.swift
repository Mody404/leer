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
        case .foreign: return tr("Ese archivo no es una copia de seguridad de Leer.")
        case .damaged: return tr("La copia está dañada o incompleta. No se ha cambiado nada.")
        case .newer: return tr("Esta copia se hizo con una versión más nueva de Leer. Actualiza la app para recuperarla.")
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

    init(lists: [BookList], opinions: [String: Opinion], words: [Word], wished: [Book], hidden: [String], days: [String: Int], finished: [Finished], pace: Store.Pace?, likings: Likings? = nil) {
        self.lists = lists; self.opinions = opinions; self.words = words; self.wished = wished; self.hidden = hidden; self.days = days; self.finished = finished; self.pace = pace; self.likings = likings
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
