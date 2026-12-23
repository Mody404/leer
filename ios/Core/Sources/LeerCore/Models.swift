import Foundation

public enum BookFormat: String, Codable, Sendable { case epub, pdf }
public enum Status: String, CaseIterable, Sendable {
    case all, inProgress = "in-progress", notStarted = "not-started", finished
}
public enum Sort: String, CaseIterable, Sendable { case title, author, added }
public enum Period: String, Codable, CaseIterable, Sendable { case week, month, year }
public enum Role: String, Codable, CaseIterable, Sendable { case admin, user }

public struct User: Codable, Equatable, Sendable {
    public var id: Int
    public var username: String
    public var role: Role
    public init(id: Int, username: String, role: Role) { self.id = id; self.username = username; self.role = role }
}

/// A book, as listed or in full: the listing leaves the last four fields out.
public struct Book: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var authors: [String]
    public var category: String
    public var series: String?
    public var format: BookFormat
    public var addedAt: Double
    public var progress: Double?
    public var finished: Bool?
    public var description: String?
    public var language: String?
    public var year: String?
    public var sizeBytes: Double?
    /// Changes when the cover does.
    public var coverV: Int?
    /// Whether the server can say what it is about. Earlier ones do not tell.
    public var about: Bool?
    /// When it was last read, on any device.
    public var readAt: Double?
    public init(id: String, title: String, authors: [String] = [], category: String = "", format: BookFormat = .epub, addedAt: Double = 0) {
        self.id = id; self.title = title; self.authors = authors; self.category = category; self.format = format; self.addedAt = addedAt
    }
}

public struct BookPage: Codable, Sendable {
    public var items: [Book]; public var total: Int; public var page: Int
    /// What this server knows how to do that others did not. nil from one before.
    public var can: [String]?
    public init(items: [Book], total: Int, page: Int) { self.items = items; self.total = total; self.page = page }
}
public struct Home: Codable, Sendable { public var continueReading: [Book]; public var recentlyAdded: [Book] }
public struct Category: Codable, Hashable, Sendable { public var name: String; public var count: Int }

public struct Position: Codable, Equatable, Sendable {
    public var location: String
    public var progress: Double
    public var updatedAt: Int64
    public var finished: Bool
    public init(location: String, progress: Double, updatedAt: Int64, finished: Bool = false) {
        self.location = location; self.progress = progress; self.updatedAt = updatedAt; self.finished = finished
    }
}

public enum HighlightColor: String, Codable, CaseIterable, Sendable { case amarillo, verde, azul, rosa }

/// How a highlight is drawn.
public enum HighlightStyle: String, CaseIterable, Sendable { case relleno, marcador, subrayado, doble, punteado, ondas, rayas, lunares, cuadros, recuadro, tachado }

extension Mark {
    /// Kept inside the place, where every server lets it through. Only this app's own places have room for it.
    public var style: HighlightStyle {
        get { !location.utf8.has("estilo") ? .relleno : (place?["estilo"] as? String).flatMap(HighlightStyle.init) ?? .relleno }
        set {
            guard var p = place else { return }
            p["estilo"] = newValue.rawValue
            if let d = try? JSONSerialization.data(withJSONObject: p, options: [.sortedKeys, .withoutEscapingSlashes]) { location = String(decoding: d, as: UTF8.self) }
        }
    }
    private var place: [String: Any]? { location.hasPrefix("{") ? (try? JSONSerialization.jsonObject(with: Data(location.utf8))) as? [String: Any] : nil }
}

/// A marked place. With a colour it is a highlight: `location` is then a stretch of text, and `text` what it says.
public struct Mark: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var bookId: String
    public var location: String
    public var label: String
    public var createdAt: Int64
    public var color: HighlightColor?
    public var text: String?
    public var note: String?
    public init(id: String = UUID().uuidString.lowercased(), bookId: String, location: String, label: String, createdAt: Int64 = nowMs(),
                color: HighlightColor? = nil, text: String? = nil, note: String? = nil) {
        self.id = id; self.bookId = bookId; self.location = location; self.createdAt = createdAt; self.color = color
        self.label = label; self.text = text; self.note = note
        self = fitted()
    }
    /// The server turns away anything longer, and it counts as JavaScript does: an accent of its own or an emoji is more than one.
    func fitted() -> Mark {
        func cut(_ s: String, _ n: Int) -> String {
            if s.utf16.count <= n { return s }
            var out = String(s.prefix(n))
            while out.utf16.count > n { out.removeLast(max(1, (out.utf16.count - n) / 12)) }
            return out
        }
        var m = self
        m.label = cut(label, 300); m.text = text.map { cut($0, 4000) }; m.note = note.map { cut($0, 4000) }
        return m
    }
}

public struct ReadingSession: Codable, Equatable, Sendable {
    public var id: String
    public var bookId: String
    public var day: String
    public var startedAt: Int64
    public var endedAt: Int64
    public var seconds: Int
    public var progressFrom: Double
    public var progressTo: Double
}

public struct Recap: Codable, Sendable {
    public struct Amount: Codable, Hashable, Sendable { public var name: String; public var seconds: Double }
    public struct Top: Codable, Sendable { public var id: String; public var title: String; public var seconds: Double }
    public var period: Period
    public var from: String
    public var to: String
    public var seconds: Double
    public var daysRead: [String]
    public var streakDays: Int
    public var booksFinished: [Book]
    public var topAuthors: [Amount]
    public var topCategories: [Amount]
    public var topBook: Top?
}

public struct AdminUser: Codable, Identifiable, Sendable {
    public var id: Int
    public var username: String
    public var role: Role
    public var active: Bool
    public var lastSeenAt: Double?
    public var finishedCount: Int
}
public struct ScanResult: Codable, Sendable { public var added: Int; public var updated: Int; public var missing: Int }

public func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

extension String.UTF8View {
    /// Quicker than understanding the whole of it, when there are thousands to go through.
    func has(_ word: StaticString) -> Bool {
        let n = word.utf8CodeUnitCount
        return withContiguousStorageIfAvailable { b in b.count >= n && memmem(b.baseAddress!, b.count, word.utf8Start, n) != nil } ?? true
    }
}
