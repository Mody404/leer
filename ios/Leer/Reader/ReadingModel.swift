import Combine
import Foundation
import LeerCore
import UIKit

struct TocEntry: Identifiable { let id: Int; let title: String; let depth: Int; let go: @MainActor () -> Void; var isCurrent: @MainActor () -> Bool = { false } }
struct Hit: Identifiable { let id: Int; let before: String; let match: String; let after: String; let place: String; let go: @MainActor () -> Void }

/// What both readers share: where the reader is, what is saved, and the way back after a jump.
@MainActor
class ReadingModel: ObservableObject {
    let book: Book
    let app: AppModel
    @Published var bars = false
    @Published var settings = ReaderSettings.load() { didSet { if settings != oldValue { settings.save(); applySettings() } } }
    @Published var progress = 0.0
    @Published var chapter = ""
    @Published var foot = ""
    @Published var toc: [TocEntry] = []
    @Published var marks: [Mark] = [] { didSet { drawMarks() } }
    @Published var hits: [Hit] = []
    @Published var searching = false
    @Published var searched = ""
    /// Offered after a jump, for a few pages.
    @Published var back: (label: String, go: () -> Void)?
    @Published var toast: String?
    var deviceIsDark = false { didSet { if deviceIsDark != oldValue { applySettings() } } }
    var paper: ReaderTheme.Paper { settings.theme.paper(deviceIsDark: deviceIsDark) }

    private var tracker: Tracker
    private var finished = false
    private var turnsSinceJump = 0
    private var search: Task<Void, Never>?
    private var watchers: Set<AnyCancellable> = []

    init(book: Book, app: AppModel, opening: Opening) {
        self.book = book; self.app = app
        tracker = Tracker(bookId: book.id)
        finished = opening.position?.finished ?? false
        progress = opening.position?.progress ?? 0
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification).sink { [weak self] _ in self?.putAwayTime() }.store(in: &watchers)
        Task { if let m = await app.sync?.marks(book.id) { marks = m } }
    }

    // For each kind of book to fill in.
    var view: UIViewController { fatalError() }
    var currentPlace: (location: String, label: String)? { nil }
    var canListen: Bool { false }
    /// Free space above and below the text inside `view`, so that the bars never have to cover any of it.
    func margins(safe: (top: CGFloat, bottom: CGFloat)) -> (top: CGFloat, bottom: CGFloat) { safe }
    var pageIsWhole: Bool { true }
    func applySettings() {}
    func drawMarks() {}
    func go(to location: String, text: String?) {}
    func go(toProgress p: Double) {}
    func results(for query: String) -> AsyncStream<Hit> { AsyncStream { $0.finish() } }

    /// The reader is at a new place. Saved here first; sent on its own a little later.
    func moved(to location: String, progress p: Double) {
        progress = p
        if p >= 0.99 { finished = true } // stays finished until the reader says otherwise on the book's page
        let done = finished, id = book.id
        let session = tracker.activity(p)
        Task { [app] in
            if let session { await app.store?.add(session) }
            await app.store?.save(id, location: location, progress: p, finished: done)
            await app.sync?.later()
        }
        if back != nil { turnsSinceJump += 1; if turnsSinceJump > 6 { back = nil } }
    }

    func close() {
        search?.cancel()
        putAwayTime()
        Task { [app] in
            try? await Task.sleep(for: .milliseconds(300)) // after the last position is saved
            await app.sync?.now()
            app.touched()
        }
    }
    private func putAwayTime() {
        guard let s = tracker.stop() else { return }
        Task { [app] in await app.store?.add(s) }
    }

    /// Before going elsewhere in the book, keeps the way back.
    func leaving(from label: String? = nil, _ go: @escaping () -> Void) {
        turnsSinceJump = 0
        back = (label ?? "Volver al \(Format.percent(progress))", go)
    }
    func jump(to location: String, text: String? = nil) {
        if let here = currentPlace { leaving { [weak self] in self?.go(to: here.location, text: nil) } }
        bars = false
        go(to: location, text: text)
    }
    func offerWayBack(_ previous: Position?) {
        guard let previous else { return }
        leaving(from: "Has seguido en otro dispositivo. Volver al \(Format.percent(previous.progress))") { [weak self] in self?.go(to: previous.location, text: nil) }
    }

    // MARK: Bookmarks

    var bookmarks: [Mark] { marks.filter { $0.color == nil } }
    var highlights: [Mark] { marks.filter { $0.color != nil } }
    var bookmarkHere: Mark? {
        guard let here = currentPlace else { return nil }
        return bookmarks.first { $0.location == here.location }
    }
    func toggleBookmark() {
        if let b = bookmarkHere { remove(b); say("Marcador quitado"); return }
        guard let here = currentPlace else { return }
        put(Mark(bookId: book.id, location: here.location, label: here.label))
        say("Marcador añadido")
    }
    func put(_ m: Mark) {
        if let i = marks.firstIndex(where: { $0.id == m.id }) { marks[i] = m } else { marks.append(m) }
        Task { [app] in await app.store?.put(m); await app.sync?.later() }
    }
    func remove(_ m: Mark) {
        marks.removeAll { $0.id == m.id }
        Task { [app] in await app.store?.remove(m.id); await app.sync?.later() }
    }

    func say(_ text: String) {
        toast = text
        Task { try? await Task.sleep(for: .seconds(2)); if toast == text { toast = nil } }
    }

    // MARK: Search

    func find(_ query: String) {
        search?.cancel()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        hits = []; searched = q; searching = !q.isEmpty
        guard !q.isEmpty else { return }
        search = Task { [weak self] in
            guard let stream = self?.results(for: q) else { return }
            var n = 0
            for await h in stream {
                if Task.isCancelled { return }
                self?.hits.append(h)
                n += 1
                if n >= 300 { break }
            }
            if !Task.isCancelled { self?.searching = false }
        }
    }
}
