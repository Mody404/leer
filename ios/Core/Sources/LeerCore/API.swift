import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct APIError: Error, LocalizedError, Equatable {
    public var status: Int
    public var message: String
    /// False when it was not Leer that answered, but something on the way: a proxy, the sign-in page of a wifi.
    public var fromServer: Bool
    public init(status: Int, message: String, fromServer: Bool = true) { self.status = status; self.message = message; self.fromServer = fromServer }
    public var errorDescription: String? { message }
    /// The server looked at it and said no: sending it again will never work.
    public var isFinal: Bool { fromServer && (400..<500).contains(status) && ![401, 408, 429].contains(status) }
}

public enum PutProgressResult: Equatable, Sendable { case saved, serverIsNewer(Position) }

/// What syncing needs from the server. The app uses `API`; the tests, a stand-in.
public protocol SyncAPI: Sendable {
    func progress(_ bookId: String) async throws -> Position?
    func putProgress(_ bookId: String, _ p: Position) async throws -> PutProgressResult
    func marks(_ bookId: String) async throws -> [Mark]
    func putMark(_ m: Mark) async throws
    func deleteMark(_ id: String) async throws
    func postSessions(_ s: [ReadingSession]) async throws
    /// What has to be added to this device's clock to get the server's, in milliseconds. nil until it has answered.
    var clockOffset: Int64? { get }
}

/// Remembers how far the server's clock is from this device's.
final class ServerClock: @unchecked Sendable {
    private let lock = NSLock()
    private var known: Int64?
    var offset: Int64? { lock.lock(); defer { lock.unlock() }; return known }
    func hear(_ response: URLResponse) {
        guard let date = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Date"), let o = Self.offset(date: date, now: nowMs()) else { return }
        lock.lock(); known = o; lock.unlock()
    }
    /// Making one costs more than using it a hundred times.
    private static let format: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "GMT"); f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return f
    }()
    static func offset(date: String, now: Int64) -> Int64? {
        format.date(from: date).map { Int64($0.timeIntervalSince1970 * 1000) - now }
    }
}

public struct Query: Equatable, Sendable {
    public var text = ""
    public var status = Status.all
    public var sort = Sort.title
    public var category: String?
    public var author: String?
    public var series: String?
    /// Only for a server that can leave the others out: see `BookPage.can`.
    public var format: BookFormat?
    public init(category: String? = nil, author: String? = nil, series: String? = nil) {
        self.category = category; self.author = author; self.series = series
    }
}

public struct API: SyncAPI {
    public let server: URL
    public let token: String?
    private let session: URLSession
    private let clock = ServerClock()
    /// What this app runs on, for its owner to tell their open sessions apart. Set once, at the start.
    public nonisolated(unsafe) static var device: String?
    public var clockOffset: Int64? { clock.offset }

    public init(server: URL, token: String?, session: URLSession = .shared) {
        self.server = server; self.token = token; self.session = session
    }

    public func request(_ path: String, method: String = "GET", query: [URLQueryItem] = [], body: Data? = nil) -> URLRequest {
        var c = URLComponents(url: server, resolvingAgainstBaseURL: false)!
        c.percentEncodedPath = "/leer/api" + path
        if !query.isEmpty {
            c.queryItems = query
            // A plus sign means a space to the server; the system leaves it as it is.
            c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        var r = URLRequest(url: c.url!, timeoutInterval: 20)
        r.httpMethod = method
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let d = Self.device?.addingPercentEncoding(withAllowedCharacters: .alphanumerics) { r.setValue(d, forHTTPHeaderField: "X-Leer-Device") }
        if let body { r.httpBody = body; r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        return r
    }

    func send(_ r: URLRequest, accept: Set<Int> = []) async throws -> (Data, Int) {
        let (data, response) = try await load(r)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(status), !accept.contains(status) { throw Self.failure(status, data) }
        // Something else may answer "200, all good" with a page of its own, and what was sent would be taken for saved.
        if r.httpMethod != "GET" { try Self.confirm(data); clock.hear(response) }
        return (data, status)
    }

    private func load(_ r: URLRequest) async throws -> (Data, URLResponse) {
        #if canImport(FoundationNetworking)
        return try await withCheckedThrowingContinuation { c in
            session.dataTask(with: r) { data, response, error in
                if let error { c.resume(throwing: error) } else { c.resume(returning: (data ?? Data(), response!)) }
            }.resume()
        }
        #else
        return try await session.data(for: r)
        #endif
    }

    public static func failure(_ status: Int, _ data: Data) -> APIError {
        struct Body: Decodable { var message: String? }
        let message = (try? JSONDecoder().decode(Body.self, from: data))?.message
        return APIError(status: status, message: message.map { tr(known: $0) } ?? tr("No se ha podido completar"), fromServer: message != nil)
    }
    /// Leer always answers in JSON.
    static func confirm(_ data: Data) throws {
        if (try? JSONSerialization.jsonObject(with: data)) == nil { throw APIError(status: 0, message: tr("La red no deja llegar al servidor"), fromServer: false) }
    }

    func get<T: Decodable>(_ path: String, _ query: [URLQueryItem] = []) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await send(request(path, query: query)).0)
    }
    @discardableResult
    func send<B: Encodable>(_ method: String, _ path: String, _ body: B, accept: Set<Int> = []) async throws -> (Data, Int) {
        try await send(request(path, method: method, body: try JSONEncoder().encode(body)), accept: accept)
    }
    func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? s
    }

    // MARK: Signing in

    /// Makes sure a Leer server answers there, before any password is sent to it.
    public func check() async throws {
        struct Health: Decodable { var ok: Bool }
        do { let h: Health = try await get("/health"); if !h.ok { throw ServerError.notLeer } } catch let e as ServerError { throw e } catch let e as APIError where e.status >= 500 { throw ServerError.noServer } catch { throw ServerError.from(error) }
    }
    public struct Login: Codable, Sendable { public var token: String; public var user: User }
    public func login(username: String, password: String) async throws -> Login {
        try JSONDecoder().decode(Login.self, from: try await send("POST", "/auth/login", ["username": username, "password": password]).0)
    }
    public func logout() async throws { _ = try await send(request("/auth/logout", method: "POST")) }
    public func changePassword(current: String, next: String) async throws {
        try await send("POST", "/me/password", ["current": current, "next": next])
    }

    // MARK: Books

    public func home() async throws -> Home { try await get("/home") }
    public func categories() async throws -> [Category] { try await get("/categories") }
    public func book(_ id: String) async throws -> Book { try await get("/books/\(enc(id))") }
    public func books(_ q: Query, page: Int) async throws -> BookPage {
        var items = [URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "sort", value: q.sort.rawValue),
                     URLQueryItem(name: "status", value: q.status.rawValue)]
        for (name, value) in [("q", q.text.trimmingCharacters(in: .whitespaces)), ("category", q.category), ("author", q.author), ("series", q.series), ("format", q.format?.rawValue)] as [(String, String?)] {
            if let value, !value.isEmpty { items.append(URLQueryItem(name: name, value: value)) }
        }
        return try await get("/books", items)
    }
    /// Any book that has not been started.
    public func surprise() async throws -> Book? {
        var q = Query(); q.status = .notStarted
        let first = try await books(q, page: 0)
        guard !first.items.isEmpty else { return nil }
        let pages = (first.total + first.items.count - 1) / first.items.count
        return try await books(q, page: Int.random(in: 0..<pages)).items.randomElement() ?? first.items.randomElement()
    }
    public func fileRequest(_ id: String) -> URLRequest { request("/books/\(enc(id))/file") }
    public func cover(_ id: String, width: Int) async throws -> Data {
        var r = request("/books/\(enc(id))/cover", query: [URLQueryItem(name: "w", value: String(width))])
        r.cachePolicy = .reloadIgnoringLocalCacheData // the app keeps its own, and knows when they change
        return try await send(r).0
    }
    public func recap(_ period: Period, date: String, timeZone: TimeZone = .current) async throws -> Recap {
        try await get("/recap", [URLQueryItem(name: "period", value: period.rawValue), URLQueryItem(name: "date", value: date),
                                 URLQueryItem(name: "tz", value: String(Day.offset(date, timeZone)))])
    }

    // MARK: Reading

    public func progress(_ bookId: String) async throws -> Position? {
        let r = request("/progress/\(enc(bookId))"), (data, response) = try await load(r)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 {
            let e = Self.failure(status, data)
            if !e.fromServer { throw e }
            clock.hear(response)
            return nil
        }
        guard (200..<300).contains(status) else { throw Self.failure(status, data) }
        let p = try JSONDecoder().decode(Position.self, from: data)
        clock.hear(response)
        return p
    }
    public func putProgress(_ bookId: String, _ p: Position) async throws -> PutProgressResult {
        let (data, status) = try await send("PUT", "/progress/\(enc(bookId))", p, accept: [409])
        return status == 409 ? .serverIsNewer(try JSONDecoder().decode(Position.self, from: data)) : .saved
    }
    public func marks(_ bookId: String) async throws -> [Mark] { try await get("/books/\(enc(bookId))/bookmarks") }
    public func putMark(_ m: Mark) async throws { try await send("PUT", "/bookmarks/\(enc(m.id))", m) }
    public func deleteMark(_ id: String) async throws { _ = try await send(request("/bookmarks/\(enc(id))", method: "DELETE")) }
    public func postSessions(_ s: [ReadingSession]) async throws { try await send("POST", "/sessions", s) }

    // MARK: Administration

    public func users() async throws -> [AdminUser] { try await get("/admin/users") }
    public func createUser(username: String, password: String, role: Role) async throws {
        try await send("POST", "/admin/users", ["username": username, "password": password, "role": role.rawValue])
    }
    public struct UserPatch: Encodable, Sendable {
        public var active: Bool?; public var password: String?; public var role: Role?
        public init(active: Bool? = nil, password: String? = nil, role: Role? = nil) { self.active = active; self.password = password; self.role = role }
    }
    public func updateUser(_ id: Int, _ patch: UserPatch) async throws { try await send("PATCH", "/admin/users/\(id)", patch) }
    public func deleteUser(_ id: Int) async throws { _ = try await send(request("/admin/users/\(id)", method: "DELETE")) }
    public func rescan() async throws -> ScanResult {
        var r = request("/admin/rescan", method: "POST")
        r.timeoutInterval = 600
        return try JSONDecoder().decode(ScanResult.self, from: try await send(r).0)
    }
}
