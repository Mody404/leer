import Foundation
import LeerCore
import SwiftUI
import UIKit

/// Books kept on the device. Downloads stay until they are removed; a book only opened to read is kept
/// where the system can reclaim the space.
@MainActor
final class Downloads: ObservableObject {
    struct Item: Codable, Identifiable { var book: Book; var bytes: Double; var id: String { book.id } }
    /// Several books of a series, one after another.
    struct Batch: Equatable { var name: String; var done: Int; var total: Int }

    @Published private(set) var items: [Item] = [] { didSet { ids = Set(items.map(\.id)) } }
    /// Books on their way. This changes when one begins or ends; how far along each is, only in `arriving`.
    @Published private(set) var going: Set<String> = []
    let arriving = Arriving()
    /// From 0 to 1. Whoever draws it has to be inside an `Arrival`, or it will not move.
    var busy: [String: Double] { arriving.now }
    /// The ones among them that will stay on the device.
    @Published private(set) var coming: [Book] = []
    @Published private(set) var batch: Batch?

    private var ids: Set<String> = []
    private var api: API?
    private var kept = AppModel.folder
    private var passing = FileManager.default.temporaryDirectory
    private final class Job {
        var task: Task<URL, Error>!
        let onlyWifi: Bool
        init(onlyWifi: Bool) { self.onlyWifi = onlyWifi }
    }
    private var jobs: [String: Job] = [:]
    /// What had arrived of a download cut short, to go on from there. Only good for the same way of asking.
    private var halves: [String: (data: Data, onlyWifi: Bool, apart: Bool)] = [:]
    private func start(_ id: String) { arriving.now[id] = 0; if !going.contains(id) { going.insert(id) } }
    private func end(_ id: String) { if arriving.now[id] != nil { arriving.now[id] = nil }; if going.contains(id) { going.remove(id) } }
    /// The book of the batch that is on its way, unless the person also asked for it by itself.
    private var batchBook: String?
    private var asked: Set<String> = []
    private var batchStopped = false
    /// Changes when someone comes in or goes out.
    private var turn = 0
    /// The size the library gave for a book when its file was last fetched anew.
    private var fetchedAt: [String: Double] = [:]
    private var catchingUp = false

    func enter(server: URL, api: API) {
        cancelAll()
        Scribe.shared.finish() // the list may be on its way to the disk
        self.api = api
        let tag = Server.owner(server: server, userId: 0)
        kept = AppModel.folder.appendingPathComponent("libros/\(tag)", isDirectory: true)
        passing = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("libros/\(tag)", isDirectory: true)
        for d in [kept, passing] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        // They can always be fetched again: no need for them to fill the owner's backup.
        var folder = kept, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        Covers.shared.enter(api: api, kept: kept, passing: passing)
        items = readList()
        Finder.offerAll(items.map(\.book))
    }

    private var listFile: URL { kept.appendingPathComponent("lista.json") }
    private func readList() -> [Item] {
        guard let data = try? Data(contentsOf: listFile) else { return [] }
        guard let all = try? JSONDecoder().decode([Item].self, from: data) else {
            // Never write over something that could not be understood.
            try? FileManager.default.moveItem(at: listFile, to: listFile.appendingPathExtension("roto-\(nowMs())"))
            return []
        }
        let here = Self.names(in: kept)
        return all.filter { here.contains(Self.name($0.id)) }.map { Item(book: Self.bare($0.book), bytes: $0.bytes) }
    }
    /// With nobody signed in the list is empty only in memory: writing it would lose every download.
    private func saveList() {
        guard api != nil else { return }
        let all = items
        Scribe.shared.write(to: listFile) { try? JSONEncoder().encode(all) }
    }
    /// What the books in a folder are called, asking the disk only once.
    private static func names(in folder: URL) -> Set<String> {
        Set(folders(in: folder).filter { ["epub", "pdf"].contains($0.pathExtension) }.map { $0.deletingPathExtension().lastPathComponent })
    }
    /// Files that are here and not in the list, which was broken or could not be written in time: they took up room and nobody saw them.
    func findLost(known: (String) -> Book?) async {
        let now = turn, listed = Set(items.map { Self.name($0.id) })
        for id in Self.names(in: kept).subtracting(listed).sorted() {
            var book = known(id)
            if book == nil { book = try? await api?.book(id) }
            guard now == turn else { return }
            guard let book, !has(book.id), let f = find(book.id, in: kept) else { continue }
            let size = (try? FileManager.default.attributesOfItem(atPath: f.path))?[.size] as? NSNumber
            items.append(Item(book: Self.bare(book), bytes: size?.doubleValue ?? 0))
            saveList()
        }
    }

    /// Everyone who uses this device shares the downloads: how far each has read does not belong here.
    private static func bare(_ b: Book) -> Book { var b = b; b.progress = nil; b.finished = nil; return b }

    func has(_ id: String) -> Bool { ids.contains(id) }
    func book(_ id: String) -> Book? { items.first { $0.id == id }?.book }
    var totalBytes: Double { items.reduce(0) { $0 + $1.bytes } }

    /// Newer details of a book that is already here.
    func update(_ book: Book) {
        let new = Self.bare(book)
        guard let i = items.firstIndex(where: { $0.id == book.id }), items[i].book != new else { return }
        items[i].book = new
        saveList()
    }

    private static func name(_ id: String) -> String { id.replacingOccurrences(of: "/", with: "_") }
    private func find(_ id: String, in folder: URL) -> URL? {
        let base = folder.appendingPathComponent(Self.name(id))
        return ["epub", "pdf"].map { base.appendingPathExtension($0) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Keeps a book on the device. `again` fetches it even if it is here: the file there was stays until the new one has arrived whole.
    func keep(_ book: Book, again: Bool = false, onlyWifi: Bool = false) async throws {
        if !again, has(book.id), find(book.id, in: kept) != nil { return }
        let alone = !onlyWifi && batchBook != book.id
        if alone { asked.insert(book.id) }
        defer { if alone { asked.remove(book.id) } }
        if !coming.contains(where: { $0.id == book.id }) { coming.append(book) }
        defer { coming.removeAll { $0.id == book.id } }
        let now = turn
        let from = try await again ? fetch(book, onlyWifi: onlyWifi, apart: true) : file(for: book, onlyWifi: onlyWifi)
        guard now == turn else { throw CancellationError() } // signed out, or someone else in, meanwhile
        let to = kept.appendingPathComponent(Self.name(book.id)).appendingPathExtension(from.pathExtension)
        if again {
            if FileManager.default.fileExists(atPath: to.path) { _ = try FileManager.default.replaceItemAt(to, withItemAt: from) } else { try FileManager.default.moveItem(at: from, to: to) }
            // The old ones: under the other kind of file, on its way through, and with its name to be shared.
            let other = kept.appendingPathComponent(Self.name(book.id)).appendingPathExtension(from.pathExtension == "pdf" ? "epub" : "pdf")
            try? FileManager.default.removeItem(at: other)
            if let f = find(book.id, in: passing) { try? FileManager.default.removeItem(at: f) }
            try? FileManager.default.removeItem(at: sharing(book.id))
            if let size = book.sizeBytes { fetchedAt[book.id] = size }
        } else if from != to {
            // A second name for the same file, not a move: the reader may have it open under the first one.
            try? FileManager.default.removeItem(at: to)
            do { try FileManager.default.linkItem(at: from, to: to) } catch {
                // Half a copy, with the device full, would be taken for the book.
                do { try FileManager.default.copyItem(at: from, to: to) } catch { try? FileManager.default.removeItem(at: to); throw error }
            }
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: to.path)
        let bytes: Double = (attributes?[.size] as? NSNumber)?.doubleValue ?? book.sizeBytes ?? 0
        items.removeAll { $0.id == book.id }
        items.insert(Item(book: Self.bare(book), bytes: bytes), at: 0)
        saveList()
        Finder.offer([book])
        await Covers.shared.keep(book.id)
    }

    func remove(_ id: String) { remove([id]) }
    func remove(_ gone: Set<String>) {
        for id in gone {
            for folder in [kept, passing] { if let f = find(id, in: folder) { try? FileManager.default.removeItem(at: f) } }
            // Its other name would keep the space taken.
            try? FileManager.default.removeItem(at: sharing(id))
            Covers.shared.discard(id)
        }
        items.removeAll { gone.contains($0.id) }
        saveList()
        Finder.remove(gone)
    }

    private func sharing(_ id: String) -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("compartir/\(Self.name(id))", isDirectory: true) }

    /// The library has another file for this book than the one downloaded. Needs its full details.
    func isOld(_ book: Book) -> Bool {
        guard let f = find(book.id, in: kept) else { return false }
        return differs(f, book)
    }
    /// The same for a copy that was only passing through, which nobody will miss.
    func dropOld(_ book: Book) {
        guard let f = find(book.id, in: passing), jobs[book.id] == nil, differs(f, book) else { return }
        fetchedAt[book.id] = book.sizeBytes
        try? FileManager.default.removeItem(at: f)
    }
    private func differs(_ file: URL, _ book: Book) -> Bool {
        // The library may take a while to notice its own changes: once fetched again, that size is not asked about any more.
        guard let size = book.sizeBytes, size > 0, fetchedAt[book.id] != size else { return false }
        let here = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber
        return here.map { $0.doubleValue != size } ?? false
    }

    /// Downloads kept under other servers, or an earlier address of this one.
    func strays() async -> Double {
        let home = AppModel.folder.appendingPathComponent("libros", isDirectory: true), mine = kept.lastPathComponent
        return await Task.detached { () -> Double in
            var sum = 0.0
            for folder in Self.folders(in: home) where folder.lastPathComponent != mine {
                let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
                for f in files { sum += Double((try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
            }
            return sum
        }.value
    }
    func removeStrays() {
        let home = AppModel.folder.appendingPathComponent("libros", isDirectory: true)
        guard api != nil else { return }
        let mine = kept.lastPathComponent
        Task.detached(priority: .utility) { for folder in Self.folders(in: home) where folder.lastPathComponent != mine { try? FileManager.default.removeItem(at: folder) } }
    }
    nonisolated private static func folders(in home: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at: home, includingPropertiesForKeys: nil)) ?? [] }

    /// The file of a downloaded book under its own title, to give to another app.
    func toShare(_ book: Book) -> URL? {
        guard let from = find(book.id, in: kept) else { return nil }
        let folder = sharing(book.id)
        let to = folder.appendingPathComponent(Notes.fileName(book.title)).appendingPathExtension(from.pathExtension)
        if FileManager.default.fileExists(atPath: to.path) { return to }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            do { try FileManager.default.linkItem(at: from, to: to) } catch { try FileManager.default.copyItem(at: from, to: to) }
        } catch { return nil }
        return to
    }

    /// Only the copy that was made to read it: the next time it is fetched again.
    func forget(_ id: String) { if let f = find(id, in: passing) { try? FileManager.default.removeItem(at: f) } }

    /// Out of the way at once: asked for again right after, it has to start anew.
    func cancel(_ id: String) {
        halves[id] = nil; end(id)
        jobs.removeValue(forKey: id)?.task.cancel()
    }
    /// Nobody is signed in: what was on its way has no one to go to.
    func leave() { cancelAll(); api = nil; items = [] }
    private func cancelAll() {
        turn += 1
        batchStopped = true; batchBook = nil; batch = nil
        let all = jobs
        jobs = [:]; arriving.now = [:]; going = []; coming = []; halves = [:]; asked = []
        for job in all.values { job.task.cancel() }
    }

    // MARK: Several at once

    /// What the library no longer has is skipped; anything else that goes wrong stops the rest.
    func keepAll(_ books: [Book], name: String) async throws {
        guard batch == nil else { return }
        let missing = books.filter { !has($0.id) }
        batchStopped = false
        batch = Batch(name: name, done: 0, total: missing.count)
        let now = turn
        defer { if now == turn { batch = nil; batchBook = nil } }
        var refused: APIError?
        for b in missing {
            if batchStopped || now != turn { throw CancellationError() }
            if !asked.contains(b.id) { batchBook = b.id }
            do { try await keep(b) } catch let e as APIError where e.isFinal { refused = e } catch is CancellationError { if batchStopped || now != turn { throw CancellationError() } }
            batchBook = nil
            batch?.done += 1
        }
        if let refused { throw refused }
    }
    func cancelBatch() {
        batchStopped = true
        // The others on their way were asked for one by one.
        if let id = batchBook, !asked.contains(id) { cancel(id) }
    }

    // MARK: On its own

    private var queueFile: URL { kept.appendingPathComponent("pendientes.json") }
    private func queue() -> [Book] { (try? JSONDecoder().decode([Book].self, from: Data(contentsOf: queueFile))) ?? [] }
    private func setQueue(_ books: [Book]) { guard api != nil else { return }; try? JSONEncoder().encode(books).write(to: queueFile, options: .atomic) }

    /// Downloads it when there is a good moment: now if possible, or the next time the app is opened.
    func keepWhenPossible(_ book: Book, onlyWifi: Bool) async {
        guard !has(book.id) else { return }
        setQueue(queue().filter { $0.id != book.id } + [book])
        await catchUp(onlyWifi: onlyWifi)
    }
    func catchUp(onlyWifi: Bool) async {
        guard api != nil, !catchingUp else { return }
        catchingUp = true
        defer { catchingUp = false }
        for b in queue() {
            let now = turn
            do { try await keep(b, onlyWifi: onlyWifi) } catch let e as APIError where e.isFinal {
            } catch is CancellationError {
            } catch { return }
            // Stopped because the person went out: it stays in the queue.
            guard now == turn else { return }
            setQueue(queue().filter { $0.id != b.id })
        }
    }

    // MARK: Files

    /// The book's file, fetched first if it is not here.
    func file(for book: Book) async throws -> URL { try await file(for: book, onlyWifi: false) }

    private func file(for book: Book, onlyWifi: Bool) async throws -> URL {
        let id = book.id
        if let f = find(id, in: kept) ?? find(id, in: passing) { return f }
        return try await fetch(book, onlyWifi: onlyWifi, apart: false)
    }
    /// `apart`: beside whatever there is of the book, not over it.
    private func fetch(_ book: Book, onlyWifi: Bool, apart: Bool) async throws -> URL {
        let id = book.id
        // One that waits for a wifi is of no use to someone who wants it now.
        if let job = jobs[id], onlyWifi || !job.onlyWifi { return try await wait(for: job, id) }
        guard let api else { throw URLError(.userAuthenticationRequired) }
        var request = api.fileRequest(id)
        if onlyWifi { request.allowsCellularAccess = false; request.allowsExpensiveNetworkAccess = false }
        let base = passing.appendingPathComponent(Self.name(id) + (apart ? ".nuevo" : "")), asked = request
        start(id)
        let half = halves.removeValue(forKey: id).flatMap { $0.onlyWifi == onlyWifi && $0.apart == apart ? $0.data : nil }
        let job = Job(onlyWifi: onlyWifi), before = jobs[id]
        job.task = Task<URL, Error> {
            // Leaving the app for a moment should not lose what is half way.
            let time = UIApplication.shared.beginBackgroundTask(expirationHandler: nil)
            defer {
                if jobs[id] === job { jobs[id] = nil; end(id) }
                if time != .invalid { UIApplication.shared.endBackgroundTask(time) }
            }
            var rest = half, tries = 0
            while true {
                do {
                    return try await Fetch.run(asked, from: rest, to: base) { [weak self] fraction in
                        Task { @MainActor [weak self] in if self?.jobs[id] === job { self?.advance(id, fraction) } }
                    }
                } catch let e as URLError {
                    if e.code == .cancelled || Task.isCancelled { throw CancellationError() }
                    let had = rest != nil
                    rest = e.downloadTaskResumeData; tries += 1
                    // The network went for a moment: goes on from there. What had arrived may also be of no more use.
                    if tries < 3, rest != nil || had { try await Task.sleep(for: .seconds(tries)); continue }
                    if let rest, jobs[id] === job { halves[id] = (rest, onlyWifi, apart) }
                    throw e
                } catch let e as APIError where rest != nil && e.status != 401 { rest = nil } // from the beginning
            }
        }
        jobs[id] = job
        before?.task.cancel()
        return try await wait(for: job, id)
    }
    private func wait(for job: Job, _ id: String) async throws -> URL {
        do { return try await job.task.value } catch is CancellationError {
            // Another took its place, for someone in more of a hurry.
            if let next = jobs[id], next !== job { return try await wait(for: next, id) }
            throw CancellationError()
        }
    }
    private func advance(_ id: String, _ fraction: Double) { if let now = arriving.now[id], fraction > now { arriving.now[id] = fraction } }

    func cached(_ id: String, width: Int) -> UIImage? { Covers.shared.cached(id, width: width) }
    func cover(_ id: String, width: Int) async -> UIImage? { await Covers.shared.cover(id, width: width) }
}

/// How far along each download is, from 0 to 1. Apart from `Downloads`: it changes many times a second, and every screen with books looks at those.
@MainActor
final class Arriving: ObservableObject { @Published fileprivate(set) var now: [String: Double] = [:] }

/// What shows how far along a download is. It is drawn again with each step, and nothing around it is.
struct Arrival<Content: View>: View {
    private let ids: [String]
    private let content: (Double?) -> Content
    @EnvironmentObject private var downloads: Downloads
    init(_ id: String, @ViewBuilder content: @escaping (Double?) -> Content) { ids = [id]; self.content = content }
    /// Of several, the first one on its way.
    init(anyOf ids: [String], @ViewBuilder content: @escaping (Double?) -> Content) { self.ids = ids; self.content = content }
    var body: some View { Inside(ids: ids, content: content, arriving: downloads.arriving) }
    private struct Inside: View {
        let ids: [String]
        let content: (Double?) -> Content
        @ObservedObject var arriving: Arriving
        var body: some View { content(ids.lazy.compactMap { arriving.now[$0] }.first) }
    }
}

/// The covers, apart from the downloads so that drawing one does not depend on how a download is going.
@MainActor
final class Covers {
    static let shared = Covers()
    private let images = NSCache<NSString, UIImage>()
    private var api: API?
    private var kept = AppModel.folder
    private var passing = FileManager.default.temporaryDirectory
    /// Books the server has no cover for: asking again each time they go by is of no use.
    private var without: Set<String> = []

    /// Which cover of each book is known here, for when whoever runs the library changes it.
    private static let versionsKey = "portadas-cambiadas"
    private var versions = UserDefaults.standard.dictionary(forKey: Covers.versionsKey) as? [String: Int] ?? [:]
    /// A newer cover puts the ones kept out of use.
    func hear(_ book: Book) {
        guard let v = book.coverV, v > versions[book.id] ?? 0 else { return }
        versions[book.id] = v
        writeVersions()
        forget(book.id)
    }
    private var writing: Task<Void, Never>?
    /// Many may come one after another while going down a list.
    private func writeVersions() {
        writing?.cancel()
        writing = Task { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { UserDefaults.standard.set(versions, forKey: Self.versionsKey) } }
    }
    func forget(_ id: String) {
        without.remove(id)
        for w in [240, 480] { loading.removeValue(forKey: Self.key(id, w))?.task.cancel() } // what is on its way is the old one
        for w in [240, 480] { images.removeObject(forKey: Self.key(id, w)); try? FileManager.default.removeItem(at: passingFile(id, w)) }
        let kept = keptFile(id)
        if FileManager.default.fileExists(atPath: kept.path) { try? FileManager.default.removeItem(at: kept); Task { await keep(id) } }
    }

    private init() { images.totalCostLimit = 120_000_000 }

    func enter(api: API, kept: URL, passing: URL) {
        self.api = api; self.kept = kept; self.passing = passing
        images.removeAllObjects(); without = []; loading = [:]; turn += 1
    }

    private static func name(_ id: String) -> String { id.replacingOccurrences(of: "/", with: "_") }
    private static func key(_ id: String, _ width: Int) -> NSString { "\(id)-\(width)" as NSString }
    private func keptFile(_ id: String) -> URL { kept.appendingPathComponent("\(Self.name(id)).jpg") }
    private func passingFile(_ id: String, _ width: Int) -> URL { passing.appendingPathComponent("\(Self.name(id))-\(width).jpg") }

    func cached(_ id: String, width: Int) -> UIImage? { images.object(forKey: Self.key(id, width)) }

    /// The same cover may be in several rows at once: it is brought only once, and given up when nobody waits for it any more.
    private final class Loading {
        let task: Task<Answer, Never>
        var waiting = 0
        init(_ t: Task<Answer, Never>) { task = t }
    }
    private var loading: [NSString: Loading] = [:]
    /// Changes when someone comes in, perhaps to another server.
    private var turn = 0
    private func gone(_ l: Loading, _ key: NSString) {
        l.waiting -= 1
        guard l.waiting == 0 else { return }
        l.task.cancel()
        if loading[key] === l { loading[key] = nil }
    }

    func cover(_ id: String, width: Int) async -> UIImage? {
        if let hit = cached(id, width: width) { return hit }
        let key = Self.key(id, width), now = turn, l: Loading
        if let there = loading[key] { l = there } else {
            let files: [URL] = [passingFile(id, width), keptFile(id)], source: API? = without.contains(id) ? nil : api
            l = Loading(Task.detached { await Self.load(files: files, id: id, width: width, api: source) })
            loading[key] = l
        }
        l.waiting += 1
        let answer = await withTaskCancellationHandler { await l.task.value } onCancel: { Task { @MainActor [weak self] in self?.gone(l, key) } }
        guard now == turn else { return nil }
        if loading[key] === l { loading[key] = nil } else if l.task.isCancelled { return Task.isCancelled ? nil : await cover(id, width: width) }
        if answer.none { without.insert(id) }
        guard let image = answer.image else { return nil }
        let cost = Int(image.size.width * image.scale * image.size.height * image.scale) * 4
        images.setObject(image, forKey: Self.key(id, width), cost: cost)
        return image
    }

    private struct Answer { var image: UIImage?; var none = false }
    /// Off the main thread. Stops when the cover that asked has gone by.
    nonisolated private static func load(files: [URL], id: String, width: Int, api: API?) async -> Answer {
        for f in files {
            guard !Task.isCancelled else { return Answer(image: nil) }
            guard let d = try? Data(contentsOf: f), let i = UIImage(data: d) else { continue }
            // The one beside the book is a large one: in a small place it would take four times the memory.
            let wide = i.size.width * i.scale, times = CGFloat(width) / max(1, wide)
            if times < 0.75, let small = i.preparingThumbnail(of: CGSize(width: CGFloat(width), height: i.size.height * i.scale * times)) { return Answer(image: small) }
            return Answer(image: i.preparingForDisplay() ?? i)
        }
        guard let api, !Task.isCancelled else { return Answer(image: nil) }
        do {
            let data = try await api.cover(id, width: width)
            guard !Task.isCancelled else { return Answer(image: nil) }
            guard let i = UIImage(data: data) else { return Answer(image: nil, none: true) }
            try? data.write(to: files[0], options: .atomic)
            return Answer(image: i.preparingForDisplay() ?? i)
        } catch let e as APIError { return Answer(image: nil, none: e.status == 404 && e.fromServer)
        } catch { return Answer(image: nil) }
    }

    /// A good copy beside the book, for when there is no connection.
    func keep(_ id: String) async {
        let to = keptFile(id), from = passingFile(id, 480)
        let source: API? = without.contains(id) ? nil : api
        await Task.detached(priority: .utility) {
            if let data = try? Data(contentsOf: from) { try? data.write(to: to, options: .atomic); return }
            guard let data = try? await source?.cover(id, width: 480) else { return }
            try? data.write(to: to, options: .atomic)
        }.value
    }
    func discard(_ id: String) { try? FileManager.default.removeItem(at: keptFile(id)) }
}

/// Downloads one file to disk, saying how far along it is.
private final class Fetch: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let base: URL
    private let progress: @Sendable (Double) -> Void
    private var done: CheckedContinuation<URL, Error>?
    private var result: Result<URL, Error>?
    private var said = 0

    private init(base: URL, progress: @escaping @Sendable (Double) -> Void) { self.base = base; self.progress = progress }

    static func run(_ request: URLRequest, from half: Data?, to base: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let me = Fetch(base: base, progress: progress)
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        let session = URLSession(configuration: config, delegate: me, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = half.map { session.downloadTask(withResumeData: $0) } ?? session.downloadTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                me.done = c
                task.resume()
            }
        } onCancel: { task.cancel() }
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        // Whole percents: every one of these draws the screen again.
        let percent = Int(totalBytesWritten * 100 / totalBytesExpectedToWrite)
        if percent > said { said = percent; progress(Double(percent) / 100) }
    }
    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        result = Result {
            let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(status) else { throw API.failure(status, (try? Data(contentsOf: location)) ?? Data()) }
            // Go by what is inside: some libraries hold epubs that call themselves PDF.
            let handle = try FileHandle(forReadingFrom: location)
            let head = try handle.read(upToCount: 1024) ?? Data()
            try? handle.close()
            let isEpub = head.starts(with: [0x50, 0x4B, 0x03, 0x04]), isPDF = !isEpub && head.range(of: Data("%PDF".utf8)) != nil
            // The sign-in page of a wifi, for one.
            guard isEpub || isPDF else { throw APIError(status: 0, message: tr("La red no deja llegar al servidor")) }
            let to = base.appendingPathExtension(isPDF ? "pdf" : "epub")
            try? FileManager.default.removeItem(at: to)
            try FileManager.default.moveItem(at: location, to: to)
            return to
        }
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        done?.resume(with: error.map { .failure($0) } ?? result ?? .failure(URLError(.badServerResponse)))
        done = nil
    }
}
