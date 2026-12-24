import Foundation
import LeerCore
import SwiftUI
import UIKit

enum AppTab: Hashable { case reading, discover, library, downloads, recap }

/// How deep a tab is. Kept apart from the screens, so that they can be drawn again without losing where the person was.
@MainActor
final class Route: ObservableObject { @Published var path = NavigationPath() }

/// The few words over the screen.
@MainActor
final class Saying: ObservableObject { @Published fileprivate(set) var text: String? }

/// Who is signed in, to which server, and everything that belongs to them on this device.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var user: User?
    @Published var reading: Book? { didSet { Appearance.shared.bookOpen = reading != nil; if let b = reading, b.id != oldValue?.id { opened(b) } } }
    /// Where in the book to open it, set just before `reading`. The reader takes it and leaves it empty.
    @Published var openAt: String?
    @Published var account = false
    @Published var tab = AppTab.reading
    /// Asks the library to put the cursor in its search box.
    @Published var wantsSearch = false
    /// Goes up when something was read or marked, so the lists know to look again.
    @Published private(set) var changes = 0
    @Published private(set) var day = Day.today()
    /// A few words shown for a moment over any screen. Apart, so that saying something does not draw every screen again.
    let saying = Saying()
    /// Why the person has to sign in again, if it was not their doing.
    @Published private(set) var expired = false
    /// "Quiero leer", the latest first.
    @Published private(set) var wished: [Book] = [] { didSet { wishes = Set(wished.map(\.id)) } }
    private var wishes: Set<String> = []
    /// The person's own lists, on this device.
    @Published private(set) var lists: [BookList] = []
    /// The books with a thumb up (true) or down.
    @Published private(set) var thumbs: [String: Bool] = [:]
    /// What this person looked for last.
    @Published var searches: [String] = [] { didSet { if user != nil { UserDefaults.standard.set(searches, forKey: "busquedas-\(owner)") } } }
    /// Counts each time the app comes back to the screen: what failed is tried again.
    @Published private(set) var returned = 0
    /// Asks for the name of a new list, to put these books in it.
    @Published var newListWith: [Book]?
    /// A book just finished, to ask what it was like.
    @Published var asking: Book?
    /// A code that arrived from outside, for the sign-in screen.
    @Published var pairing: Pairing?
    /// A book about which something is wrong.
    @Published var reporting: Book?
    /// A book to recommend to someone else.
    @Published var recommending: Book?
    /// The questions about tastes are on screen.
    @Published var askingTastes = false
    /// Goes up when they are answered anew.
    @Published private(set) var tastesChanged = 0
    let downloads = Downloads()
    let routes: [AppTab: Route] = [.reading: Route(), .discover: Route(), .library: Route(), .downloads: Route(), .recap: Route()]

    private(set) var server: URL?
    private(set) var api: API?
    private(set) var store: Store?
    private(set) var sync: Sync?

    /// Books opened and not yet reported as closed. The report comes a moment later, when another may be open already.
    private var opens: [(book: Book, wasFinished: Bool)] = []
    /// Which book each change was about; nil when it could be any.
    private var touchedBooks: [(change: Int, book: String?)] = []
    private var known = BookRecords()
    private var said = 0
    private var sending = false

    private struct Saved: Codable { var server: URL; var user: User; var token: String }
    nonisolated static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("leer", isDirectory: true)

    init() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let d = UIDevice.current
        API.device = "\(d.model), \(d.systemName) \(d.systemVersion)"
        resume()
    }
    private func resume() { if let data = Secret.read(), let s = try? JSONDecoder().decode(Saved.self, from: data) { enter(s, resuming: true) } }

    var lastServer: String { UserDefaults.standard.string(forKey: "server") ?? "" }
    var owner: String { server.map { Server.owner(server: $0, userId: user?.id ?? 0) } ?? "nadie" }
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

    /// With a code shown in another device, or an invitation. False when it is one, and a name has to be chosen.
    func signIn(with p: Pairing, username: String? = nil, password: String? = nil) async throws -> Bool {
        let url = try Server.normalize(p.server), open = API(server: url, token: nil)
        try await open.check()
        guard case .signedIn(let token, let user) = try await open.enter(code: p.code, username: username, password: password) else { return false }
        let s = Saved(server: url, user: user, token: token)
        Secret.write(try? JSONEncoder().encode(s))
        UserDefaults.standard.set(url.absoluteString.replacingOccurrences(of: "https://", with: ""), forKey: "server")
        enter(s)
        return true
    }

    private func enter(_ s: Saved, resuming: Bool = false) {
        let api = API(server: s.server, token: s.token)
        let owner = Server.owner(server: s.server, userId: s.user.id)
        let store = Store.shared(directory: Self.folder.appendingPathComponent("personas"), owner: owner)
        let sync = Sync(store: store, api: api)
        server = s.server; self.api = api; self.store = store; self.sync = sync
        downloads.enter(server: s.server, api: api)
        Notifier.shared.enter(Self.folder.appendingPathComponent("avisos-\(owner).json"))
        user = s.user
        expired = false; tab = .reading
        for r in routes.values { r.path = NavigationPath() }
        inherit(resuming)
        searches = UserDefaults.standard.stringArray(forKey: "busquedas-\(owner)") ?? []
        Scribe.shared.finish() // the same person may have just gone out
        known = (try? Data(contentsOf: file("fichas"))).map { BookRecords($0) } ?? BookRecords()
        Task {
            await showOwn(store)
            guard self.store === store else { return }
            if await store.likings() == nil { await shareOwn() } // answered on another device, perhaps
            guard self.store === store else { return }
            if await store.likings() == nil, !UserDefaults.standard.bool(forKey: askedKey), !UserDefaults.standard.bool(forKey: "sin-preguntas") { askingTastes = true }
            await exchange()
            guard self.store === store else { return }
            reload()
            await downloads.findLost { self.known[$0] }
        }
    }

    // MARK: With the server

    private var exchanging: Task<Void, Never>?
    /// When each thing was last done, so as not to ask for it all each time the person looks at something else for a moment.
    private var lastOwn: Date?, lastNews: Date?
    private var ownTimer: Task<Void, Never>?
    /// The server does not take what is one's own any more: it is said once.
    private var tooMuch = false
    private static func isRecent(_ d: Date?, _ seconds: Double) -> Bool { d.map { (0..<seconds).contains(Date().timeIntervalSince($0)) } ?? false }

    /// What is pending goes, and what is new comes. Opening the app sets it off twice: the second one waits for the first.
    private func exchange() async {
        if let exchanging { await exchanging.value; return }
        guard let sync, let store else { return }
        let task = Task {
            await sync.now()
            var due = !Self.isRecent(lastOwn, 60)
            if !due { due = await store.hasOwnToSend() }
            if due { await shareOwn() }
            guard self.store === store else { return }
            if !Self.isRecent(lastNews, 600) { await lookForNews() }
            guard self.store === store else { return }
            await downloads.catchUp(onlyWifi: Preferences.onlyWifi)
        }
        exchanging = task
        await task.value
        if exchanging == task { exchanging = nil }
    }
    /// A list, a star or a wish has changed: it goes to the other devices a little later, together with whatever comes after it.
    private func ownChanged() {
        ownTimer?.cancel()
        ownTimer = Task { try? await Task.sleep(for: .seconds(8)); if !Task.isCancelled { ownTimer = nil; await shareOwn() } }
    }

    /// Earlier versions kept these for whoever was signed in. They belong to someone only if the session goes on.
    private func inherit(_ resuming: Bool) {
        let d = UserDefaults.standard
        if resuming, let last = d.data(forKey: "ultimo-libro"), d.data(forKey: lastKey) == nil { d.set(last, forKey: lastKey) }
        if resuming, let old = d.string(forKey: "busquedas"), d.object(forKey: "busquedas-\(owner)") == nil { d.set(old.split(separator: "\n").map(String.init), forKey: "busquedas-\(owner)") }
        d.removeObject(forKey: "ultimo-libro"); d.removeObject(forKey: "busquedas")
    }
    private var askedKey: String { "gustos-preguntados-\(owner)" }
    /// They are asked by themselves only once; afterwards, from Descubrir or from the profile.
    func tastesAnswered(_ yes: Bool) {
        UserDefaults.standard.set(true, forKey: askedKey)
        askingTastes = false
        if yes { tastesChanged += 1; tab = .discover }
    }
    private var lastKey: String { "ultimo-libro-\(owner)" }

    /// What was read and downloaded stays on the device.
    func signOut() async {
        let old = api
        if let sync {
            // What is pending goes first, but without waiting for a server that does not answer.
            sending = true
            Task {
                await sync.now()
                if await store?.hasOwnToSend() == true { await shareOwn() }
                sending = false
            }
            for _ in 0..<30 where sending { try? await Task.sleep(for: .milliseconds(100)) }
        }
        forget()
        try? await old?.logout()
    }
    private func forget() {
        Secret.write(nil)
        ownTimer?.cancel(); ownTimer = nil; exchanging = nil; lastOwn = nil; lastNews = nil; tooMuch = false
        account = false; askingTastes = false; openAt = nil; opens = []; wished = []; thumbs = [:]; known = BookRecords()
        lists = []; newListWith = nil; asking = nil; recommending = nil; reporting = nil; reading = nil
        Notifier.shared.leave(); Uploads.shared.leave()
        user = nil; api = nil; store = nil; sync = nil
        searches = []
        downloads.leave()
        Task { await Learned.shared.forget() }
        Finder.clear()
        UIApplication.shared.shortcutItems = []
    }

    /// It may have become another day with the app on screen.
    func newDay() { if day != Day.today() { day = Day.today(); reload() } }

    /// The app is on screen again.
    func arrived() async {
        // Woken in the background before the device was first unlocked, the session could not be read.
        if user == nil, !expired { resume() }
        newDay()
        returned += 1
        await exchange()
    }
    func lookForNews(aloud: Bool = false) async {
        guard let api, let store else { return }
        // Without connection it does not count: it is asked again as soon as there is.
        if await Notifier.shared.look(api, store, aloud: aloud), self.store === store { lastNews = Date() }
    }
    /// Lists, stars, words and tastes, the same on every device. A server from before does not know how: nothing is lost.
    func shareOwn() async {
        guard let api, let store, !tooMuch else { return }
        let before = await store.tastes(), changed: Bool
        do { changed = try await Sync.own(store, api) } catch {
            if let e = error as? APIError, e.status == 413, e.fromServer, self.store === store { tooMuch = true; say(e.message) }
            return
        }
        guard self.store === store else { return }
        lastOwn = Date()
        guard changed else { return }
        await showOwn(store)
        let after = await store.tastes()
        guard self.store === store else { return }
        // What is being suggested starts anew with this: not for a list or a word.
        if after != before { tastesChanged += 1 }
        reload()
    }

    /// Everything is read before any of it is shown: meanwhile someone else may have come in.
    private func showOwn(_ store: Store) async {
        let w = await store.wished(), l = await store.lists(), t = await store.tastes()
        guard self.store === store else { return }
        if wished != w { wished = w }
        if lists != l { lists = l }
        show(t)
    }
    private func show(_ t: Tastes) {
        let new = Dictionary(t.liked.map { ($0.id, true) } + t.disliked.map { ($0.id, false) }) { $1 }
        if thumbs != new { thumbs = new }
    }
    private func showLists(_ store: Store) async { let l = await store.lists(); if self.store === store { lists = l; ownChanged() } }

    /// Turns an error into something to show. An expired session goes back to signing in.
    func message(_ error: Error) -> String {
        if let e = error as? APIError {
            if e.status == 401, e.fromServer, reading == nil, user != nil { forget(); expired = true }
            if e.status == 507, e.fromServer { return e.message } // the server has no room left
            return e.status >= 500 || !e.fromServer ? tr("El servidor no responde bien ahora mismo. Inténtalo dentro de un rato.") : e.message
        }
        if error is DecodingError { return tr("El servidor ha contestado algo que esta versión de la app no entiende.") }
        return tr("Sin conexión. Puedes leer lo que tengas en Descargas.")
    }

    func say(_ text: String) {
        saying.text = text
        said += 1
        let mine = said // the same words may be said again before the first ones go
        UIAccessibility.post(notification: .announcement, argument: text)
        Task { try? await Task.sleep(for: .seconds(3)); if said == mine { saying.text = nil } }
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
        if let data = try? JSONEncoder().encode(book) { UserDefaults.standard.set(data, forKey: lastKey) }
        Task {
            guard let p = await store?.position(book.id), let i = opens.firstIndex(where: { $0.book.id == book.id }) else { return }
            opens[i].wasFinished = p.finished
        }
    }
    var lastBook: Book? {
        guard user != nil, let data = UserDefaults.standard.data(forKey: lastKey) else { return nil }
        return try? JSONDecoder().decode(Book.self, from: data)
    }

    /// What is done on its own after reading for a while: the next of the series, and tidying up what is finished.
    private func closed(_ book: Book, wasFinished: Bool) async {
        guard let store, let p = await store.position(book.id) else { return }
        if p.finished, !wasFinished {
            finished(book)
            if await store.opinion(book.id) == nil {
                // Once the reader has gone from the screen; if another book was opened instead, not at all.
                try? await Task.sleep(for: .milliseconds(700))
                if reading == nil, self.store === store, !account { asking = book }
            }
        }
        if p.finished || p.progress > 0.7 { await fetchNext(after: book) }
    }
    private func finished(_ book: Book) {
        Task { [store] in await store?.noteFinished(book, day: Day.today()) }
        if isWished(book.id) { wish(book, false, quietly: true) }
        if Preferences.removeFinished, downloads.has(book.id) {
            downloads.remove(book.id)
            say(tr("«\(book.title)» terminado. Se ha quitado de tus descargas."))
        }
    }
    private func fetchNext(after book: Book) async {
        guard Preferences.keepNext, let api else { return }
        let full = book.series == nil ? await self.book(book.id) : book
        guard let full, let name = full.series, let all = try? await api.series(name) else { return }
        if let next = Series.next(after: full, in: all) { await downloads.keepWhenPossible(next, onlyWifi: Preferences.onlyWifi) }
    }

    func mark(_ b: Book, done: Bool) async {
        guard let sync, let store else { return }
        if !done {
            // It takes the book back to the beginning. What says it is finished may be old, or about someone else: only what is known now counts.
            guard await sync.open(b.id).position?.finished == true else { say(tr("Este libro no consta como terminado")); touched(b.id); return }
        }
        Haptic.done()
        // Where it was left may only be known by the server, if it was read on another device. Without a place, it opens at the beginning.
        let place = done ? await sync.open(b.id).position?.location ?? "" : ""
        await store.save(b.id, location: place, progress: done ? 1 : 0, finished: done)
        guard self.store === store else { return } // someone else has come in
        touched(b.id)
        if done { finished(b) }
        await sync.now()
        touched(b.id)
        if done { await fetchNext(after: b) }
    }

    /// Several at once, with a single trip to the server at the end.
    func markFinished(_ books: [Book]) async {
        guard let sync, let store else { return }
        said += 1; saying.text = tr("Marcando…")
        // Eight at a time: each may wait a while for a server that does not answer.
        var places: [String: String] = [:], rest = books[...]
        while !rest.isEmpty {
            await withTaskGroup(of: (String, String).self) { group in
                for id in rest.prefix(8).map(\.id) { group.addTask { (id, await sync.open(id).position?.location ?? "") } }
                for await (id, place) in group { places[id] = place }
            }
            rest = rest.dropFirst(8)
        }
        guard self.store === store else { saying.text = nil; return }
        for b in books {
            await store.save(b.id, location: places[b.id] ?? "", progress: 1, finished: true)
            finished(b)
        }
        Haptic.done()
        await sync.now()
        for b in books { touched(b.id) }
        say(books.count == 1 ? tr("1 libro marcado como terminado") : tr("\(books.count) libros marcados como terminados"))
    }

    func stars(of ids: [String]) async -> [String: Int] {
        await store?.stars(of: ids) ?? [:]
    }

    /// Books as they stand for this person. What is downloaded is shared by everyone on the device, and says nothing of who read it.
    func withProgress(_ books: [Book]) async -> [Book] {
        let here = await store?.positions(of: books.map(\.id)) ?? [:]
        return books.map { b in
            var b = b
            if let p = here[b.id] { b.progress = p.progress; b.finished = p.finished }
            else if let k = known[b.id] { b.progress = k.progress; b.finished = k.finished }
            return b
        }
    }

    // MARK: Lists

    func createList(_ name: String, with books: [Book]) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let store else { return }
        Task {
            let l = await store.createList(name)
            for b in books { await store.setInList(l.id, b, true) }
            await showLists(store)
            Haptic.done(); say(tr("Lista «\(name)» creada"))
        }
    }
    func put(_ books: [Book], in list: BookList, _ on: Bool) {
        guard let store else { return }
        Task {
            for b in books { await store.setInList(list.id, b, on) }
            await showLists(store)
            Haptic.done(); say(on ? tr("Añadido a «\(list.name)»") : tr("Quitado de «\(list.name)»"))
        }
    }
    func renameList(_ id: String, _ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let store else { return }
        Task { await store.renameList(id, name); await showLists(store) }
    }
    func deleteList(_ id: String) {
        guard let store else { return }
        Task { await store.deleteList(id); await showLists(store) }
    }

    // MARK: Going places

    /// Opens a screen on top of what a tab shows.
    func go<V: Hashable>(_ place: V, in where_: AppTab? = nil) {
        let t = where_ ?? tab
        account = false
        tab = t
        routes[t]?.path.append(place)
    }

    /// Adds a copy kept in a file to what is here. Says how many things were new.
    func restore(_ data: Data) async throws -> Int {
        guard let store else { return 0 }
        let n = try await store.restore(data)
        var goals = 0
        for (year, goal) in BackupGoals.read(data) where self.goal(of: year) == 0 { setGoal(goal, of: year); goals += 1 }
        await showOwn(store)
        ownChanged()
        reload()
        return n + goals
    }
    /// What is only on this device. The challenges go with the rest.
    func backup() async throws -> Data? {
        guard let store else { return nil }
        let start = goalKey("")
        let keys = UserDefaults.standard.dictionaryRepresentation().keys.filter { $0.hasPrefix(start) }
        var goals: [String: Int] = [:]
        for k in keys { let year = String(k.dropFirst(start.count)), n = goal(of: year); if n > 0 { goals[year] = n } }
        return BackupGoals.add(goals, to: try await store.backup())
    }

    /// How many books the person means to read in a year; 0 when there is no challenge.
    func goal(of year: String) -> Int { UserDefaults.standard.integer(forKey: goalKey(year)) }
    func setGoal(_ n: Int, of year: String) { UserDefaults.standard.set(n, forKey: goalKey(year)) }
    private func goalKey(_ year: String) -> String { "reto-\(owner)-\(year)" }

    // MARK: Quiero leer

    func isWished(_ id: String) -> Bool { wishes.contains(id) }
    func wish(_ book: Book, _ on: Bool, quietly: Bool = false) {
        wished.removeAll { $0.id == book.id }
        if on { wished.insert(book, at: 0) }
        if !quietly { Haptic.done(); say(on ? tr("Guardado en Quiero leer") : tr("Quitado de Quiero leer")) }
        Task { [store] in await store?.setWished(book, on) }
        ownChanged()
    }

    /// Shows an opinion to the others, or takes away the one they were seeing. False when it was not possible.
    func share(_ o: Opinion?, of id: String) async -> Bool {
        let was = await store?.opinion(id)?.shared == true
        guard was || o?.shared == true else { return true }
        do { try await api?.setReview(id, o?.shared == true ? o : nil); return true } catch { return false }
    }

    // MARK: Liking

    /// The same thumb again takes it back.
    func like(_ book: Book, _ up: Bool) {
        let next: Bool? = thumbs[book.id] == up ? nil : up
        thumbs[book.id] = next
        Haptic.tap()
        say(next == nil ? tr("Quitado") : up ? tr("Te sugeriremos más como este") : tr("Te sugeriremos menos como este"))
        Task { [store] in await store?.setLiked(book, next); note(book.id) }
        ownChanged()
    }
    func readThumbs() async {
        guard let store else { return }
        let t = await store.tastes()
        if self.store === store { show(t) }
    }

    // MARK: Downloading

    func keep(_ book: Book) {
        Task {
            do { try await downloads.keep(book); Haptic.done() } catch { complain(error) }
        }
    }
    /// The file has changed in the library: fetches it anew.
    func keepAgain(_ book: Book) {
        Task {
            do { try await downloads.keep(book, again: true); Haptic.done(); say(tr("Descargada la versión nueva")) } catch { complain(error) }
        }
    }
    func keepSeries(_ books: [Book], name: String, done: String = tr("Serie descargada")) {
        Task {
            if let b = downloads.batch { say(tr("Espera a que acabe de descargarse «\(b.name)»")); return }
            do { try await downloads.keepAll(books, name: name); Haptic.done(); say(done) } catch { complain(error) }
        }
    }
    private func complain(_ error: Error) {
        if error is CancellationError { return }
        let code = (error as? CocoaError)?.code, net = (error as? URLError)?.code
        if code == .fileWriteOutOfSpace { say(tr("No queda espacio en el dispositivo")) }
        else if net == .cannotWriteToFile || net == .cannotCreateFile { say(tr("No se ha podido guardar. Puede que no quede espacio en el dispositivo.")) }
        else if error is APIError { say(message(error)) }
        else { say(tr("No se ha podido descargar. Inténtalo de nuevo.")) }
    }

    // MARK: Books by their number

    /// From this device when possible.
    func localBook(_ id: String) -> Book? { known[id] ?? downloads.book(id) }
    func book(_ id: String) async -> Book? {
        if let b = localBook(id) { return b }
        guard let b = try? await api?.book(id) else { return nil }
        remember(b)
        return b
    }
    func remember(_ book: Book) {
        downloads.update(book)
        guard user != nil, known.put(book) else { return }
        let all = known
        Scribe.shared.write(to: file("fichas")) { all.data() }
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
            if await store?.hasOwnToSend() == true { await shareOwn() }
            await Task.detached { Scribe.shared.finish() }.value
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
