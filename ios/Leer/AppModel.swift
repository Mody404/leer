import Foundation
import LeerCore
import UIKit

enum AppTab: Hashable { case reading, library, downloads, recap }

/// Who is signed in, to which server, and everything that belongs to them on this device.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var user: User?
    @Published var reading: Book? { didSet { if let b = reading, b.id != oldValue?.id { opened(b) } } }
    /// Where in the book to open it, set just before `reading`. The reader takes it and leaves it empty.
    @Published var openAt: String?
    @Published var account = false
    @Published var tab = AppTab.reading
    /// Asks the library to put the cursor in its search box.
    @Published var wantsSearch = false
    /// Goes up when something was read or marked, so the lists know to look again.
    @Published private(set) var changes = 0
    @Published private(set) var day = Day.today()
    /// A few words shown for a moment over any screen.
    @Published private(set) var notice: String?
    /// Why the person has to sign in again, if it was not their doing.
    @Published private(set) var expired = false
    /// "Quiero leer", the latest first.
    @Published private(set) var wished: [Book] = []
    let downloads = Downloads()

    private(set) var server: URL?
    private(set) var api: API?
    private(set) var store: Store?
    private(set) var sync: Sync?

    /// Books opened and not yet reported as closed. The report comes a moment later, when another may be open already.
    private var opens: [(book: Book, wasFinished: Bool)] = []
    /// Which book each change was about; nil when it could be any.
    private var touchedBooks: [(change: Int, book: String?)] = []
    private var known: [String: Book] = [:]
    private var sending = false

    private struct Saved: Codable { var server: URL; var user: User; var token: String }
    nonisolated static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("leer", isDirectory: true)

    init() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        if let data = Secret.read(), let s = try? JSONDecoder().decode(Saved.self, from: data) { enter(s) }
    }

    var lastServer: String { UserDefaults.standard.string(forKey: "server") ?? "" }
    private var owner: String { server.map { Server.owner(server: $0, userId: user?.id ?? 0) } ?? "nadie" }
    /// For the files that keep what one person saw last.
    func file(_ name: String) -> URL { Self.folder.appendingPathComponent("\(name)-\(owner).json") }

    func signIn(server typed: String, username: String, password: String) async throws {
        let url = try Server.normalize(typed)
        let open = API(server: url, token: nil)
        try await open.check()
        let login = try await open.login(username: username, password: password)
        let s = Saved(server: url, user: login.user, token: login.token)
        Secret.write(try? JSONEncoder().encode(s))
        UserDefaults.standard.set(url.absoluteString.replacingOccurrences(of: "https://", with: ""), forKey: "server")
        enter(s)
    }

    private func enter(_ s: Saved) {
        let api = API(server: s.server, token: s.token)
        let owner = Server.owner(server: s.server, userId: s.user.id)
        let store = Store(directory: Self.folder.appendingPathComponent("personas"), owner: owner)
        let sync = Sync(store: store, api: api)
        server = s.server; self.api = api; self.store = store; self.sync = sync
        downloads.enter(server: s.server, api: api)
        user = s.user
        expired = false; tab = .reading
        known = (try? JSONDecoder().decode([String: Book].self, from: Data(contentsOf: file("fichas")))) ?? [:]
        Task {
            let wishes = await store.wished()
            guard self.store === store else { return }
            wished = wishes
            await sync.now()
            reload()
            await downloads.catchUp(onlyWifi: Preferences.onlyWifi)
        }
    }

    /// What was read and downloaded stays on the device.
    func signOut() async {
        let old = api
        if let sync {
            // What is pending goes first, but without waiting for a server that does not answer.
            sending = true
            Task { await sync.now(); sending = false }
            for _ in 0..<30 where sending { try? await Task.sleep(for: .milliseconds(100)) }
        }
        forget()
        UserDefaults.standard.removeObject(forKey: "ultimo-libro")
        try? await old?.logout()
    }
    private func forget() {
        Secret.write(nil)
        account = false; openAt = nil; opens = []; wished = []; known = [:]
        user = nil; api = nil; store = nil; sync = nil
        UIApplication.shared.shortcutItems = []
    }

    /// The app is on screen again.
    func arrived() async {
        if day != Day.today() { day = Day.today(); reload() }
        await sync?.now()
        await downloads.catchUp(onlyWifi: Preferences.onlyWifi)
    }

    /// Turns an error into something to show. An expired session goes back to signing in.
    func message(_ error: Error) -> String {
        if let e = error as? APIError {
            if e.status == 401, e.fromServer, reading == nil, user != nil { forget(); expired = true }
            return e.status >= 500 || !e.fromServer ? "El servidor no responde bien ahora mismo. Inténtalo dentro de un rato." : e.message
        }
        if error is DecodingError { return "El servidor ha contestado algo que esta versión de la app no entiende." }
        return "Sin conexión. Puedes leer lo que tengas en Descargas."
    }

    func say(_ text: String) {
        notice = text
        UIAccessibility.post(notification: .announcement, argument: text)
        Task { try? await Task.sleep(for: .seconds(3)); if notice == text { notice = nil } }
    }

    // MARK: Changes

    /// Something changed in a book; without one, in the book that was just open.
    func touched(_ id: String? = nil) {
        if let id { note(id); return }
        let current = reading?.id
        let done = opens.filter { $0.book.id != current }
        opens.removeAll { $0.book.id != current }
        if done.isEmpty { note(current) }
        for d in done { note(d.book.id); Task { await closed(d.book, wasFinished: d.wasFinished) } }
    }
    /// Anything may have changed.
    func reload() { note(nil) }
    private func note(_ id: String?) {
        touchedBooks.append((changes + 1, id))
        if touchedBooks.count > 60 { touchedBooks.removeFirst(30) }
        changes += 1
    }
    /// The books that changed after a certain point; nil when it could be any.
    func changed(since n: Int) -> Set<String>? {
        if n >= changes { return [] }
        let after = touchedBooks.filter { $0.change > n }
        guard after.count == changes - n else { return nil }
        var out: Set<String> = []
        for t in after { if let b = t.book { out.insert(b) } else { return nil } }
        return out
    }

    // MARK: Reading

    /// Opens a book, where it was left or at a certain place.
    func read(_ book: Book, at place: String? = nil) {
        openAt = place
        reading = book
    }
    private func opened(_ book: Book) {
        opens.removeAll { $0.book.id == book.id }
        opens.append((book, book.finished ?? false))
        if let data = try? JSONEncoder().encode(book) { UserDefaults.standard.set(data, forKey: "ultimo-libro") }
        Task {
            guard let p = await store?.position(book.id), let i = opens.firstIndex(where: { $0.book.id == book.id }) else { return }
            opens[i].wasFinished = p.finished
        }
    }
    var lastBook: Book? {
        guard user != nil, let data = UserDefaults.standard.data(forKey: "ultimo-libro") else { return nil }
        return try? JSONDecoder().decode(Book.self, from: data)
    }

    /// What is done on its own after reading for a while: the next of the series, and tidying up what is finished.
    private func closed(_ book: Book, wasFinished: Bool) async {
        guard let store, let p = await store.position(book.id) else { return }
        if p.finished, !wasFinished { finished(book) }
        if p.finished || p.progress > 0.7 { await fetchNext(after: book) }
    }
    private func finished(_ book: Book) {
        if isWished(book.id) { wish(book, false, quietly: true) }
        if Preferences.removeFinished, downloads.has(book.id) {
            downloads.remove(book.id)
            say("«\(book.title)» terminado. Se ha quitado de tus descargas.")
        }
    }
    private func fetchNext(after book: Book) async {
        guard Preferences.keepNext, let api else { return }
        let full = book.series == nil ? await self.book(book.id) : book
        guard let full, let name = full.series, let all = try? await api.series(name) else { return }
        if let next = Series.next(after: full, in: all) { await downloads.keepWhenPossible(next, onlyWifi: Preferences.onlyWifi) }
    }

    func mark(_ b: Book, done: Bool) async {
        Haptic.done()
        // Where it was left may only be known by the server, if it was read on another device. Without a place, it opens at the beginning.
        let place = done ? await sync?.open(b.id).position?.location ?? "" : ""
        await store?.save(b.id, location: place, progress: done ? 1 : 0, finished: done)
        touched(b.id)
        if done { finished(b) }
        await sync?.now()
        touched(b.id)
        if done { await fetchNext(after: b) }
    }

    // MARK: Quiero leer

    func isWished(_ id: String) -> Bool { wished.contains { $0.id == id } }
    func wish(_ book: Book, _ on: Bool, quietly: Bool = false) {
        wished.removeAll { $0.id == book.id }
        if on { wished.insert(book, at: 0) }
        if !quietly { Haptic.done(); say(on ? "Guardado en Quiero leer" : "Quitado de Quiero leer") }
        Task { [store] in await store?.setWished(book, on) }
    }

    // MARK: Downloading

    func keep(_ book: Book) {
        Task {
            do { try await downloads.keep(book); Haptic.done() } catch { complain(error) }
        }
    }
    func keepSeries(_ books: [Book], name: String) {
        Task {
            do { try await downloads.keepAll(books, name: name); Haptic.done(); say("Serie descargada") } catch { complain(error) }
        }
    }
    private func complain(_ error: Error) {
        if error is CancellationError { return }
        let code = (error as? CocoaError)?.code
        if code == .fileWriteOutOfSpace { say("No queda espacio en el dispositivo") }
        else if error is APIError { say(message(error)) }
        else { say("No se ha podido descargar. Inténtalo de nuevo.") }
    }

    // MARK: Books by their number

    /// From this device when possible.
    func localBook(_ id: String) -> Book? { downloads.book(id) ?? known[id] }
    func book(_ id: String) async -> Book? {
        if let b = localBook(id) { return b }
        guard let b = try? await api?.book(id) else { return nil }
        remember(b)
        return b
    }
    func remember(_ book: Book) {
        downloads.update(book)
        guard user != nil, known[book.id] != book else { return }
        known[book.id] = book
        try? JSONEncoder().encode(known).write(to: file("fichas"), options: .atomic)
    }

    /// The app is going to the background: ask for the time it takes to send what is pending.
    func leaving() {
        guard let sync else { return }
        Shortcuts.offer(lastBook)
        var id = UIBackgroundTaskIdentifier.invalid
        id = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(id); id = .invalid }
        Task {
            try? await Task.sleep(for: .milliseconds(200)) // the open book puts its reading time away first
            await sync.now()
            if id != .invalid { UIApplication.shared.endBackgroundTask(id) }
        }
    }
}

/// What the person has chosen the app to do on its own, on this device.
enum Preferences {
    static let keepNextKey = "auto-siguiente", removeFinishedKey = "auto-quitar", onlyWifiKey = "auto-wifi"
    static var keepNext: Bool { UserDefaults.standard.bool(forKey: keepNextKey) }
    static var removeFinished: Bool { UserDefaults.standard.bool(forKey: removeFinishedKey) }
    static var onlyWifi: Bool { UserDefaults.standard.object(forKey: onlyWifiKey) as? Bool ?? true }
}

extension API {
    /// All the books of a series, in order.
    func series(_ name: String) async throws -> [Book] { try await Series.load(name) { q, page in try await books(q, page: page) } }
}

@MainActor
enum Haptic {
    /// Something was done.
    static func done() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
}

/// The session token, in the device's keychain. A build without a signature has no keychain; there it goes in a protected file.
enum Secret {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "leer", kSecAttrAccount as String: "sesion"]
    private static var file: URL { AppModel.folder.appendingPathComponent("sesion") }

    static func read() -> Data? {
        var q = query
        q[kSecReturnData as String] = true
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess { return out as? Data }
        return try? Data(contentsOf: file)
    }
    static func write(_ data: Data?) {
        SecItemDelete(query as CFDictionary)
        try? FileManager.default.removeItem(at: file)
        guard let data else { return }
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if SecItemAdd(q as CFDictionary, nil) != errSecSuccess {
            try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}
