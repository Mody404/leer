import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: Coming in with a code

/// What the picture with a code says: where the server is and the code. It opens the app when the camera of the device reads it.
public struct Pairing: Equatable, Sendable {
    public var server: String, code: String
    public init(server: String, code: String) { self.server = server; self.code = code }
    public var url: URL {
        var c = URLComponents(); c.scheme = "leer"; c.host = "vincular"
        c.queryItems = [URLQueryItem(name: "servidor", value: server), URLQueryItem(name: "codigo", value: code)]
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url!
    }
    public init?(_ text: String) {
        guard let c = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), c.scheme?.lowercased() == "leer", c.host == "vincular" else { return nil }
        func item(_ n: String) -> String { c.queryItems?.first { $0.name == n }?.value ?? "" }
        let s = item("servidor"), k = item("codigo")
        guard (try? Server.normalize(s)) != nil, Self.fits(k) else { return nil }
        server = s; code = k
    }
    /// Eight letters or numbers, with whatever between them.
    public static func fits(_ code: String) -> Bool { code.filter { $0.isLetter || $0.isNumber }.count == 8 }
}
public struct Code: Decodable, Equatable, Sendable { public var code: String; public var expiresAt: Double }
public enum CodeAnswer: Equatable, Sendable {
    case signedIn(token: String, user: User)
    /// It is an invitation: a name and a password have to be chosen.
    case invited
}

extension API {
    public func enter(code: String, username: String? = nil, password: String? = nil) async throws -> CodeAnswer {
        struct Body: Encodable { var code: String, username: String?, password: String? }
        struct Answer: Decodable { var token: String?, user: User? }
        let a = try JSONDecoder().decode(Answer.self, from: try await send("POST", "/auth/code", Body(code: code, username: username, password: password)).0)
        if let t = a.token, let u = a.user { return .signedIn(token: t, user: u) }
        return .invited
    }
    public func myCode() async throws -> Code { try JSONDecoder().decode(Code.self, from: try await send(request("/me/code", method: "POST")).0) }
    public func invite() async throws -> Code { try JSONDecoder().decode(Code.self, from: try await send(request("/admin/invites", method: "POST")).0) }
    public func devices() async throws -> [Device] { try await get("/me/devices") }
    public func close(_ d: Device) async throws { _ = try await send(request("/me/devices/\(enc(d.id))", method: "DELETE")) }
    public func about() async throws -> About { try await get("/about") }
    public func otherSessions() async throws -> Int { struct A: Decodable { var others: Int }; let a: A = try await get("/me/sessions"); return a.others }
    public func closeOtherSessions() async throws { _ = try await send(request("/me/sessions", method: "DELETE")) }
}

/// An open session of the person's own.
public struct Device: Decodable, Identifiable, Equatable, Sendable { public var id: String, device: String?, createdAt: Double, usedAt: Double?, current: Bool }
public struct About: Decodable, Equatable, Sendable { public var version: String, database: Int, now: Double }

// MARK: What people say of the books

public struct Review: Codable, Equatable, Sendable, Identifiable {
    public var userId: Int, username: String, stars: Int, text: String, updatedAt: Double, mine: Bool
    public var removed: Bool?, book: Book?
    public var id: String { "\(userId)-\(book?.id ?? "")" }
}
public struct Report: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case broken, wrong, details, cover, other }
    public var id: String, kind: Kind, note: String?, status: BookRequest.Status, reply: String?, createdAt: Double, book: Book?, username: String?
}
extension API {
    public func reviews(_ bookId: String) async throws -> [Review] { try await get("/books/\(enc(bookId))/reviews") }
    /// nil takes it back.
    public func setReview(_ bookId: String, _ o: Opinion?) async throws {
        struct Body: Encodable { var stars: Int, text: String }
        if let o, o.stars > 0 || !o.text.isEmpty { try await send("PUT", "/books/\(enc(bookId))/review", Body(stars: o.stars, text: String(o.text.prefix(5000)))) }
        else { _ = try await send(request("/books/\(enc(bookId))/review", method: "DELETE")) }
    }
    public func reports() async throws -> [Report] { try await get("/reports") }
    public func report(_ bookId: String, _ kind: Report.Kind, note: String) async throws {
        let id = UUID().uuidString.lowercased(), n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        try await send("PUT", "/reports/\(id)", ["id": id, "bookId": bookId, "kind": kind.rawValue].merging(n.isEmpty ? [:] : ["note": String(n.prefix(1000))]) { $1 })
    }
}

// MARK: Running the library

public struct ManagedBook: Codable, Identifiable, Equatable, Sendable {
    public enum State: String, Codable, Sendable { case visible, hidden, missing }
    public var id: String, title: String, authors: [String], category: String, series: String?, format: BookFormat, addedAt: Double
    public var description: String?, language: String?, year: String?, sizeBytes: Double?, coverV: Int?
    public var state: State, edited: Bool, sent: Bool, newFile: Bool, hasCover: Bool, path: String, fault: String?, reports: Int, readers: Int
    public var book: Book {
        var b = Book(id: id, title: title, authors: authors, category: category, format: format, addedAt: addedAt)
        b.series = series; b.description = description; b.language = language; b.year = year; b.sizeBytes = sizeBytes; b.coverV = coverV
        return b
    }
}
/// `filter` is the one the server understood; one from before says none, and takes those it does not know for "all".
public struct ManagedPage: Decodable, Sendable { public var items: [ManagedBook]; public var total: Int; public var page: Int; public var filter: String? }
public struct SentBook: Decodable, Sendable { public var book: ManagedBook; public var similar: [ManagedBook] }
public struct Overview: Decodable, Equatable, Sendable {
    public struct Check: Decodable, Equatable, Sendable { public var running: Bool; public var done: Int; public var total: Int; public var at: Double? }
    public struct Popular: Decodable, Equatable, Sendable { public var book: Book; public var readers: Int }
    public var books: Int, epub: Int, pdf: Int, hidden: Int, missing: Int, noCover: Int, edited: Int, sent: Int, faults: Int
    public var bytes: Double, freeBytes: Double, users: Int, activeUsers: Int, secondsWeek: Double
    public var requests: Int, reports: Int, reviews: Int, lastBackup: String?, check: Check, popular: [Popular]
    // Not in the answers of earlier servers.
    public var noAuthor: Int?, noAbout: Int?, noYear: Int?, noCategory: Int?, unread: Int?, repeated: Int?, days: [Read]?
    public struct Read: Decodable, Equatable, Sendable { public var day: String; public var seconds: Double; public var readers: Int; public var books: Int }
    /// A month, those without reading included. Empty when the server does not tell.
    public func lastDays(until today: String) -> [Read] {
        guard let days else { return [] }
        return (0..<30).reversed().map { back in let d = Day.add(-back, to: today); return days.first { $0.day == d } ?? Read(day: d, seconds: 0, readers: 0, books: 0) }
    }
    /// Days since the last copy; nil when there is none.
    public func backupAge(today: String) -> Int? { lastBackup.flatMap { $0 > today ? 0 : Day.between($0, today).count - 1 } }
}
public struct LogLine: Decodable, Identifiable, Equatable, Sendable { public var id: Int, action: String, detail: String, at: Double, username: String? }
public enum BookFilter: String, CaseIterable, Sendable { 
    case all, sent, hidden, edited, faults, repeated, nocover, noauthor, missing, noabout, noyear, nocategory, unread
    /// Those that earlier servers do not know.
    public var isNew: Bool { [.noabout, .noyear, .nocategory, .unread].contains(self) }
}
public enum ManagedSort: String, CaseIterable, Sendable { case title, added, readers, size }

/// The books of a list, to go through them one after another while the list itself changes.
public struct Round: Equatable, Sendable {
    public private(set) var ids: [String]
    public private(set) var total: Int
    public init(_ ids: [String], total: Int) { self.ids = ids; self.total = max(total, ids.count) }
    private func at(_ id: String, _ step: Int) -> String? { ids.firstIndex(of: id).flatMap { ids.indices.contains($0 + step) ? ids[$0 + step] : nil } }
    public func after(_ id: String) -> String? { at(id, 1) }
    public func before(_ id: String) -> String? { at(id, -1) }
    /// From 1.
    public func place(_ id: String) -> Int? { ids.firstIndex(of: id).map { $0 + 1 } }
    /// There are more than those known.
    public var isShort: Bool { ids.count < total }
    public mutating func add(_ more: [String]) { let had = Set(ids); ids += more.filter { !had.contains($0) }; total = max(total, ids.count) }
    public mutating func remove(_ id: String) { if let i = ids.firstIndex(of: id) { ids.remove(at: i); total -= 1 } }
}

/// What was changed in the page of a book. Only that is sent.
public struct BookEdit: Encodable, Equatable, Sendable {
    public var title: String?, authors: [String]?, category: String?, series: String?, description: String?, language: String?, year: String?, hidden: Bool?
    public init(hidden: Bool? = nil) { self.hidden = hidden }
    /// An empty text takes it off; nil says nothing about it.
    public init(from b: ManagedBook, title: String, authors: String, category: String, series: String, description: String, language: String, year: String) {
        func changed(_ new: String, _ old: String?) -> String? { let n = new.trimmingCharacters(in: .whitespacesAndNewlines); return n == (old ?? "").trimmingCharacters(in: .whitespacesAndNewlines) ? nil : n }
        if let t = changed(title, b.title), !t.isEmpty { self.title = t }
        if let c = changed(category, b.category), !c.isEmpty { self.category = c }
        let people = Self.people(authors)
        if people != b.authors { self.authors = people }
        self.series = changed(series, b.series); self.description = changed(description, b.description); self.language = changed(language, b.language); self.year = changed(year, b.year)
    }
    /// One on each line: names may carry commas.
    public static func people(_ t: String) -> [String] { t.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    public var isEmpty: Bool { self == BookEdit() }
}
struct SeveralEdit: Encodable {
    var ids: [String], edit: BookEdit
    private enum Key: String, CodingKey { case ids }
    func encode(to e: Encoder) throws { try edit.encode(to: e); var c = e.container(keyedBy: Key.self); try c.encode(ids, forKey: .ids) }
}

extension API {
    public func overview() async throws -> Overview { try await get("/admin/overview") }
    public func managed(_ filter: BookFilter, text: String, category: String? = nil, sort: ManagedSort = .title, page: Int) async throws -> ManagedPage {
        var q = [("filter", filter.rawValue), ("q", text), ("page", String(page))]
        if let category { q.append(("category", category)) }
        // Those sent come the latest first unless something else is asked for.
        if sort != .title { q.append(("sort", sort.rawValue)) }
        return try await get("/admin/books", q.map { URLQueryItem(name: $0.0, value: $0.1) })
    }
    /// The most books the server changes at once.
    public static let mostAtOnce = 500
    /// The same change in many books: all or none. Returns what to say to take it back.
    public func edit(several ids: [String], _ e: BookEdit) async throws -> Int {
        struct Done: Decodable { var undo: Int }
        return try JSONDecoder().decode(Done.self, from: try await send("POST", "/admin/books/batch", SeveralEdit(ids: ids, edit: e)).0).undo
    }
    public func undo(_ change: Int) async throws { _ = try await send(request("/admin/books/batch/\(change)/undo", method: "POST")) }
    public func managed(_ id: String) async throws -> ManagedBook { try await get("/admin/books/\(enc(id))") }
    public func edit(_ id: String, _ e: BookEdit) async throws -> ManagedBook { try JSONDecoder().decode(ManagedBook.self, from: try await send("PATCH", "/admin/books/\(enc(id))", e).0) }
    public func restore(_ id: String) async throws -> ManagedBook { try JSONDecoder().decode(ManagedBook.self, from: try await send(request("/admin/books/\(enc(id))/restore", method: "POST")).0) }
    public func erase(_ id: String) async throws { _ = try await send(request("/admin/books/\(enc(id))", method: "DELETE")) }
    public func setCover(_ id: String, _ picture: Data) async throws -> ManagedBook {
        var r = request("/admin/books/\(enc(id))/cover", method: "PUT")
        r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type"); r.httpBody = picture; r.timeoutInterval = 120
        return try JSONDecoder().decode(ManagedBook.self, from: try await send(r).0)
    }
    /// The file goes by itself, as an upload that does not take up memory.
    public func sendRequest(name: String) -> URLRequest { upload(request("/admin/books", method: "POST", query: [URLQueryItem(name: "name", value: name)])) }
    public func replaceRequest(_ id: String) -> URLRequest { upload(request("/admin/books/\(enc(id))/file", method: "PUT")) }
    private func upload(_ r: URLRequest) -> URLRequest { var r = r; r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type"); r.timeoutInterval = 600; return r }
    public func allReviews() async throws -> [Review] { try await get("/admin/reviews") }
    public func takeDown(_ r: Review, _ yes: Bool) async throws { try await send("PATCH", "/admin/reviews/\(r.userId)/\(enc(r.book?.id ?? ""))", ["removed": yes]) }
    public func allReports() async throws -> [Report] { try await get("/admin/reports") }
    public func answerReport(_ id: String, _ status: BookRequest.Status, reply: String?) async throws {
        try await send("PATCH", "/admin/reports/\(enc(id))", ["status": status.rawValue].merging(reply.map { ["reply": $0] } ?? [:]) { $1 })
    }
    public func checkBooks() async throws { _ = try await send(request("/admin/check", method: "POST")) }
    public func backupServer() async throws { var r = request("/admin/backup", method: "POST"); r.timeoutInterval = 120; _ = try await send(r) }
    /// The latest, or those from before one of them.
    public func log(before id: Int? = nil) async throws -> [LogLine] { try await get("/admin/log", id.map { [URLQueryItem(name: "before", value: String($0))] } ?? []) }
}
