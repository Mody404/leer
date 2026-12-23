import Foundation

/// A book, or a whole series, that someone would like the library to have.
public struct BookRequest: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case book, series }
    public enum Status: String, Codable, Sendable { case pending, done, refused }
    public var id: String, kind: Kind, title: String, authors: [String]
    public var status: Status
    public var createdAt: Double
    public var year: Int?, cover: String?, note: String?, reply: String?, bookId: String?
    /// Whose it is. Only whoever runs the server is told.
    public var username: String?
    public init(kind: Kind, title: String, authors: [String], year: Int? = nil, cover: String? = nil, note: String? = nil) {
        id = UUID().uuidString.lowercased(); status = .pending; createdAt = Double(nowMs())
        self.kind = kind; self.title = title; self.authors = authors; self.year = year; self.cover = cover; self.note = note
    }
    public func isSame(as o: BookRequest) -> Bool { kind == o.kind && Titles.fold(title) == Titles.fold(o.title) && Titles.fold(authors.joined(separator: " ")) == Titles.fold(o.authors.joined(separator: " ")) }
}
public struct Person: Codable, Identifiable, Hashable, Sendable { public var id: Int; public var username: String }
public struct Recommendation: Codable, Identifiable, Equatable, Sendable { public var id: String, from: String, book: Book, note: String?, createdAt: Double }

extension API {
    public func requests() async throws -> [BookRequest] { try await get("/requests") }
    public func gaps(_ text: String = "", page: Int = 0) async throws -> SeriesGaps { try await get("/series/gaps", [URLQueryItem(name: "q", value: text), URLQueryItem(name: "page", value: String(page))]) }
    /// What comes back may be one asked for before.
    public func ask(_ r: BookRequest) async throws -> BookRequest { try JSONDecoder().decode(BookRequest.self, from: try await send("PUT", "/requests/\(enc(r.id))", r).0) }
    public func withdraw(_ id: String) async throws { _ = try await send(request("/requests/\(enc(id))", method: "DELETE")) }
    public func allRequests() async throws -> [BookRequest] { try await get("/admin/requests") }
    public func answer(_ id: String, _ status: BookRequest.Status, reply: String? = nil) async throws {
        try await send("PATCH", "/admin/requests/\(enc(id))", ["status": status.rawValue].merging(reply.map { ["reply": $0] } ?? [:]) { $1 })
    }
    public func people() async throws -> [Person] { try await get("/people") }
    public func recommendations() async throws -> [Recommendation] { try await get("/recommendations") }
    public func recommend(_ bookId: String, to person: Int, note: String?) async throws {
        struct Body: Encodable { var id: String, to: Int, bookId: String, note: String? }
        let b = Body(id: UUID().uuidString.lowercased(), to: person, bookId: bookId, note: note)
        try await send("PUT", "/recommendations/\(b.id)", b)
    }
    public func putAway(_ id: String) async throws { _ = try await send(request("/recommendations/\(enc(id))", method: "DELETE")) }
}

// MARK: Finding what to ask for

/// Something the catalogue knows and that can be asked for.
public struct Wanted: Equatable, Sendable, Identifiable {
    public var kind: BookRequest.Kind, title: String, authors: [String], year: Int?, cover: String?
    /// Of a series, how many of its books have been seen.
    public var count = 1
    public var id: String { "\(kind.rawValue)|\(Titles.fold(title))|\(Titles.fold(authors.joined(separator: " ")))" }
    public var request: BookRequest { BookRequest(kind: kind, title: title, authors: authors, year: year, cover: cover) }

    static func question(_ text: String) -> URL {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [("term", text), ("media", "ebook"), ("country", "es"), ("limit", "40")].map { URLQueryItem(name: $0.0, value: $0.1) }
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url!
    }
    /// Asks Apple Books, which is told what was typed and nothing else.
    public static func find(_ text: String, get: @Sendable (URL) async throws -> Data = Facts.get) async throws -> [Wanted] { understand(try await get(question(text))) }

    private struct Answer: Decodable {
        struct Item: Decodable { var trackName: String?; var artistName: String?; var releaseDate: String?; var artworkUrl100: String? }
        var results: [Item]
    }
    private static let brackets = try! NSRegularExpression(pattern: #"\s*[(\[]([^)\]]+)[)\]]\s*$"#)
    /// Series first, then books, each once.
    static func understand(_ data: Data) -> [Wanted] {
        var books: [Wanted] = [], series: [Wanted] = [], volumes: [String: Set<String>] = [:]
        for i in (try? JSONDecoder().decode(Answer.self, from: data).results) ?? [] {
            guard var title = i.trackName?.trimmingCharacters(in: .whitespaces), !title.isEmpty, let artist = i.artistName, !artist.isEmpty else { continue }
            let people = artist.replacingOccurrences(of: " & ", with: ", ").components(separatedBy: ", ").filter { !$0.isEmpty }
            // What is in brackets at the end is the series, when it has a number, or the kind of edition.
            var saga: Series?
            while let m = brackets.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)), let all = Range(m.range, in: title), let inside = Range(m.range(at: 1), in: title) {
                let s = Series(String(title[inside]).replacingOccurrences(of: #"^(la\s+)?(serie|saga|trilogía|bilogía)\s+"#, with: "", options: [.regularExpression, .caseInsensitive]))
                if s.number != nil, saga == nil { saga = s }
                let rest = String(title[..<all.lowerBound])
                if rest.isEmpty { break }
                title = rest
            }
            let cover = i.artworkUrl100.flatMap { u in u.range(of: #"^https://[a-z0-9-]+\.mzstatic\.com/"#, options: .regularExpression) != nil ? u.replacingOccurrences(of: "100x100bb", with: "300x450bb") : nil }
            let b = Wanted(kind: .book, title: title, authors: Array(people.prefix(4)), year: i.releaseDate.flatMap { Int($0.prefix(4)) }, cover: cover)
            // The same one again: another edition, or with the translator among its authors.
            if !books.contains(where: { Titles.fold($0.title) == Titles.fold(title) && $0.authors.first.map(Titles.fold) == b.authors.first.map(Titles.fold) }) { books.append(b) }
            if let saga, let author = people.first {
                let w = Wanted(kind: .series, title: saga.name, authors: [author], year: nil, cover: cover)
                volumes[w.id, default: []].insert(Titles.fold(title))
                if !series.contains(where: { $0.id == w.id }) { series.append(w) }
            }
        }
        return series.map { var w = $0; w.count = volumes[w.id]?.count ?? 1; return w }.filter { $0.count > 1 } + books
    }
    /// The one in the library, if it is there.
    public func found(in library: [Book]) -> Book? { kind == .book ? library.first { Facts.isSame(title, authors, as: $0) } : nil }
}

// MARK: The same on every device

/// Lists, stars, words, wishes and tastes: the last ones are on the server, and two devices that changed theirs end up with both.
public struct OwnAnswer: Sendable {
    var version: Int
    /// A backup, as it came.
    var data: Data?
    public init(version: Int, data: Data?) { self.version = version; self.data = data }
}
public protocol OwnAPI: Sendable {
    /// `have` is the version this device already knows: with that same one there may be no need to send it all again.
    func own(have: Int?) async throws -> OwnAnswer
    /// nil when another device wrote first.
    func putOwn(_ data: Data, base: Int) async throws -> Int?
}
extension API: OwnAPI {
    public func own(have: Int?) async throws -> OwnAnswer {
        struct Answer: Decodable { var version: Int; var data: Backup? }
        let a: Answer = try await get("/own", have.map { [URLQueryItem(name: "have", value: String($0))] } ?? [])
        return OwnAnswer(version: a.version, data: try a.data?.data())
    }
    public func putOwn(_ data: Data, base: Int) async throws -> Int? {
        struct Done: Decodable { var version: Int }
        var body = Data("{\"base\":\(base),\"data\":".utf8); body.append(data); body.append(Data("}".utf8))
        let (d, status) = try await send(request("/own", method: "PUT", body: body), accept: [409])
        return status == 409 ? nil : try JSONDecoder().decode(Done.self, from: d).version
    }
}
extension Sync {
    /// Brings what other devices changed and sends what this one did. Says whether anything here is different now.
    @discardableResult
    public static func own(_ store: Store, _ api: OwnAPI) async throws -> Bool {
        try await store.inTurn {
            var changed = false
            for _ in 0..<4 {
                let there = try await api.own(have: await store.ownVersion())
                if let data = there.data, await store.isBehind(there.version) { if try await store.take(data, version: there.version) { changed = true } }
                guard let mine = try await store.toSend(at: there.version) else { return changed }
                guard let v = try await api.putOwn(mine, base: there.version) else { continue }
                try await store.sentOwn(mine, version: v)
                return changed
            }
            return changed
        }
    }
}
