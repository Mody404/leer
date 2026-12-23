import Combine
import Foundation
import LeerCore
import UIKit

struct TocEntry: Identifiable {
    let id: Int, title: String, depth: Int
    /// Where it begins, from 0 to 1 of the book, when that is known.
    let start: Double?
    let go: @MainActor () -> Void
}
struct Hit: Identifiable { let id: Int; let before: String; let match: String; let after: String; let place: String; let go: @MainActor () -> Void }

/// The one sheet over the page. There is never more than one, so none can get in another's way.
enum Panel: Identifiable {
    case contents, search, settings, who, names, recap(String), mark(Mark), note(Mark), footnote(String), report
    var id: String {
        switch self {
        case .contents: return "indice"
        case .search: return "buscar"
        case .settings: return "ajustes"
        case .who: return "quien"
        case .names: return "nombres"
        case .recap: return "repaso"
        case .mark(let m): return "marca-\(m.id)"
        case .note(let m): return "nota-\(m.id)"
        case .footnote(let t): return "pie-\(t)"
        case .report: return "avisar"
        }
    }
}

/// Where the page is. It changes with every one of them, so it is kept apart: only what shows it is drawn again, and not the whole screen.
@MainActor
final class Spot: ObservableObject {
    @Published var progress = 0.0
    @Published var chapter = ""
    @Published var foot = ""
    /// How long is left, for the bar at the bottom.
    @Published var remaining = ""
}

/// What both readers share: where the reader is, what is saved, and the way back after a jump.
@MainActor
class ReadingModel: ObservableObject {
    let book: Book
    let app: AppModel
    @Published var bars = false { didSet { if bars { fresh = nil; if !oldValue { refresh() } } } }
    @Published var panel: Panel?
    @Published var settings: ReaderSettings {
        didSet {
            guard settings != oldValue else { return }
            keepSettingsSoon()
            let now = settings.isNight
            if now != night { night = now }
            // The brightness, for one, comes in dozens of steps and changes nothing in the page itself.
            if !settings.showsSame(as: oldValue) { applySettings() }
        }
    }
    /// What is changed here stays in this book.
    @Published private(set) var ownSettings: Bool
    let spot = Spot()
    var progress: Double { get { spot.progress } set { if newValue != spot.progress { spot.progress = newValue } } }
    var chapter: String { get { spot.chapter } set { if newValue != spot.chapter { spot.chapter = newValue } } }
    var foot: String { get { spot.foot } set { if newValue != spot.foot { spot.foot = newValue } } }
    var remaining: String { get { spot.remaining } set { if newValue != spot.remaining { spot.remaining = newValue } } }
    @Published var toc: [TocEntry] = []
    /// The contents have been looked for, whether there were any or not.
    @Published var tocReady = false
    /// Where another device has got to while this one was away.
    @Published var elsewhere: Position?
    @Published var chapters = ChapterList([])
    @Published var marks: [Mark] = [] {
        didSet {
            let before = highlights
            bookmarks = marks.filter { $0.color == nil }
            highlights = marks.filter { $0.color != nil }
            inOrder = nil
            // A bookmark is not drawn on the page.
            if highlights != before { drawMarks() }
        }
    }
    private(set) var bookmarks: [Mark] = []
    private(set) var highlights: [Mark] = []
    private var inOrder: (bookmarks: [Mark], highlights: [Mark])?
    /// As they come in the book. Finding out takes reading the place of each one, so it is done once.
    var ordered: (bookmarks: [Mark], highlights: [Mark]) {
        if let inOrder { return inOrder }
        let all = (bookmarks: Passage.inOrder(bookmarks), highlights: Passage.inOrder(highlights))
        inOrder = all
        return all
    }
    @Published var hits: [Hit] = []
    @Published var searching = false
    @Published var searched = ""
    /// Where a name has come up so far.
    @Published private(set) var mentions: [Hit] = []
    @Published private(set) var askedName = ""
    /// Who and what has come up so far; nil while it is being looked for.
    @Published private(set) var names: [Passage.Name]?
    private var namer: Task<Void, Never>?
    @Published private(set) var asking = false
    @Published private(set) var trail = Trail()
    /// The way back, offered for a few pages after a jump. Older ones stay in the contents.
    @Published var offersBack = false
    /// What has just been underlined, while its colours are at hand.
    @Published var fresh: Mark?
    @Published var freshOnTop = false
    /// The closing screen.
    @Published var ending = false
    @Published private(set) var next: Suggestion?
    @Published private(set) var timeSpent: String?
    @Published private(set) var toast: String?
    /// A mark that has just been taken away, while it can still be put back.
    @Published private(set) var removed: Mark?
    /// The book had been closed for days: offers to read again what came right before.
    @Published private(set) var offersRecap = false
    /// Asks which page, or how far, to go to.
    @Published var asksPlace = false
    /// What the page says, on its way to the translator of the system.
    @Published var translating: String?
    @Published var deviceIsDark = false { didSet { if deviceIsDark != oldValue { applySettings() } } }
    @Published private(set) var night = false
    /// What shows around the page.
    var around: Int { paper.background }
    var paper: ReaderTheme.Paper { settings.paper(deviceIsDark: deviceIsDark, night: night) }
    var warmth: Double { settings.warmthNow(night: night) }

    /// How the reader last moved. Opening a book is not moving: just looking inside must not stamp an old place as the newest.
    enum Travel { case none, jumped, turned }
    var travel = Travel.none

    private var tracker: Tracker
    /// What is being written on the device. One at a time, or an old place could land after a newer one.
    private var saving: Task<Void, Never>?
    private var clock = BookClock()
    private var finished = false
    /// Its end has been written down. Someone reading it again has to come from further back for it to count again.
    private var noted: Bool
    private var rest = RestClock()
    private var asker: Task<Void, Never>?
    private var closed = false
    private var away: Date?
    private var moves = 0
    /// Pages turned since the last jump. A look at the last pages is not having read the book.
    private var turnsInARow = 1000
    private var turnsSinceJump = 0
    private var turnsSinceNews = 0
    private var lightHeld = 0.0
    private var search: Task<Void, Never>?
    private var freshTimer: Task<Void, Never>?
    private var toastTimer: Task<Void, Never>?
    private var undoTimer: Task<Void, Never>?
    private var recapTimer: Task<Void, Never>?
    private var turnsWithOffer = 0
    private var gathering = false
    private var settingsTimer: Task<Void, Never>?
    private var sitting = Sitting()
    /// The end was reached since it was opened.
    private var reachedEnd = false
    private var watchers: Set<AnyCancellable> = []
    /// Marks changed here: what the server answers was asked for before that.
    private var changed: Set<String> = []

    init(book: Book, app: AppModel, opening: Opening) {
        self.book = book; self.app = app
        settings = ReaderSettings.load(for: book.id)
        ownSettings = ReaderSettings.hasOwn(book.id)
        tracker = Tracker(bookId: book.id)
        finished = opening.position?.finished ?? false
        // One marked as finished by hand has no place, and opens at the beginning.
        let start = opening.position.map { $0.finished && $0.location.isEmpty ? 0 : $0.progress } ?? 0
        noted = finished && start > 0.9
        progress = start
        clock = UserDefaults.standard.data(forKey: clockKey).flatMap { try? JSONDecoder().decode(BookClock.self, from: $0) } ?? BookClock()
        clock.open(at: start, finished: finished)
        night = settings.isNight
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification).sink { [weak self] _ in self?.goingAway() }.store(in: &watchers)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification).sink { [weak self] _ in self?.lookAtTheTime(); self?.isBack(); self?.cameBack() }.store(in: &watchers)
        Timer.publish(every: 60, on: .main, in: .common).autoconnect().sink { [weak self] _ in self?.lookAtTheTime(); self?.thinkOfResting(); if self?.bars == true { self?.refresh() } }.store(in: &watchers)
        // What is on the device first: the server may take long to answer, or never do it.
        Task { [weak self] in
            if let mine = await app.store?.marks(book.id) { self?.take(mine) }
            if let all = await app.sync?.marks(book.id) { self?.take(all) }
        }
    }
    private func take(_ list: [Mark]) {
        let mine = marks.filter { changed.contains($0.id) }
        let all = list.filter { !changed.contains($0.id) } + mine
        if all != marks { marks = all }
    }
    /// A slider under the finger changes them many times a second: they are written down when it rests.
    private func keepSettingsSoon() {
        settingsTimer?.cancel()
        settingsTimer = Self.after(0.4) { [weak self] in self?.keepSettingsNow() }
    }
    private func keepSettingsNow() {
        guard settingsTimer != nil else { return }
        settingsTimer?.cancel(); settingsTimer = nil
        settings.save(for: ownSettings ? book.id : nil)
    }
    private func lookAtTheTime() {
        guard settings.warm == .hours else { return }
        let now = settings.isNight
        if now != night { night = now; applySettings() }
    }

    private func thinkOfResting() {
        guard UIApplication.shared.applicationState == .active, !ending, rest.tick(minutes: settings.rest, at: Date().timeIntervalSinceReferenceDate) else { return }
        say(tr("Llevas \(settings.rest) minutos leyendo. Mira un momento a lo lejos."), for: 8)
    }
    /// The page says where it is a little after being turned, and the app may be put to sleep before that.
    private func goingAway() {
        away = Date()
        keepSettingsNow()
        keepWriting()
        putAwayTime()
        let system = UIApplication.shared
        var id = UIBackgroundTaskIdentifier.invalid
        id = system.beginBackgroundTask { system.endBackgroundTask(id); id = .invalid }
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            await saving?.value
            if id != .invalid { system.endBackgroundTask(id); id = .invalid }
        }
    }
    private func isBack() {
        guard let since = away, !closed else { return }
        away = nil
        // The page is being read again, before any is turned.
        if !ending, let s = tracker.activity(progress) { count(s); save { [app] in await app.store?.add(s) } }
        guard Date().timeIntervalSince(since) > 60 else { return }
        let id = book.id, before = moves
        Task { [weak self, app] in
            guard let o = await app.sync?.open(id), o.previous != nil, let there = o.position, let self, !self.closed else { return }
            if there.finished { self.finished = true; self.noted = true }
            guard abs(there.progress - self.progress) > 0.001 else { return }
            // The other place is already the good one. This page must not be written over it just for being drawn again.
            if self.moves == before { self.standStill() }
            self.offersBack = false
            self.elsewhere = there
        }
    }
    func goElsewhere() {
        guard let p = elsewhere else { return }
        elsewhere = nil
        jump(toRead: p)
    }
    func keepSettings(here: Bool) {
        guard here != ownSettings else { return }
        // What was changed before this belongs where it was changed.
        keepSettingsNow()
        ownSettings = here
        if here { settings.save(for: book.id) } else {
            ReaderSettings.forgetOwn(book.id)
            settings = ReaderSettings.load()
        }
    }

    // For each kind of book to fill in.
    var view: UIViewController { fatalError() }
    var currentPlace: (location: String, label: String)? { nil }
    var canListen: Bool { false }
    /// Free space above and below the text inside `view`, so that the bars never have to cover any of it.
    func margins(safe: (top: CGFloat, bottom: CGFloat)) -> (top: CGFloat, bottom: CGFloat) { safe }
    var pageIsWhole: Bool { true }
    /// How much of the book the smallest step is, to tell the start of a chapter from what follows.
    var step: Double { 0.001 }
    func applySettings() {}
    /// Puts away at once what is written by hand.
    func keepWriting() {}
    /// Works out again what depends on the time of day.
    func refresh() {}
    /// What was read right before the page in sight. Empty when there is nothing.
    func lastRead() async -> String { "" }
    /// What the book says from the beginning to the end of this page, and nothing beyond.
    func soFar() async -> [String] { [] }
    /// As the book says it: "es", "de-AT".
    var tongue: String? { book.language }
    /// What the page in sight says, and no more.
    func pageText() async -> String { "" }
    /// The place someone has written: a page, or how far into the book. nil when it is neither.
    func typedPlace(_ typed: String) -> (@MainActor () -> Void)? {
        guard let p = Typed.percent(typed) else { return nil }
        return { [weak self] in self?.bars = false; self?.slide(to: p) }
    }
    /// What is on screen counts as just opened again: only moving from here is reading.
    func standStill() { travel = .none }
    /// So little is left that the book is as good as read.
    func isNearEnd(_ p: Double) -> Bool { false }
    /// The app is in front again.
    func cameBack() {}
    func drawMarks() {}
    func go(to location: String, text: String?) {}
    func go(toProgress p: Double) {}
    func go(toChapter c: ChapterList.Item) { go(toProgress: c.start) }
    func results(for query: String) -> AsyncStream<Hit> { AsyncStream { $0.finish() } }
    func pageLabel(at p: Double) -> String { "" }
    /// The next page is the one on the left.
    var readsLeftward: Bool { false }
    /// For VoiceOver, which has no sides to touch.
    func turn(onward: Bool) {}
    /// Where a name comes up from the beginning to the page in sight, and never a word further.
    func mentions(of name: String) -> AsyncStream<Hit> { AsyncStream { $0.finish() } }
    /// Whether a bookmark is on the page in sight.
    func isHere(_ m: Mark) -> Bool { m.location == currentPlace?.location }

    /// The reader is at a new place. Saved here first; sent on its own a little later.
    func moved(to location: String, progress p: Double, end: Bool = false, sure: Bool = false) {
        progress = p
        if travel == .jumped { turnsInARow = 0; sitting.jumped = true } else if travel == .turned { turnsInARow += 1 }
        if travel != .none { moves += 1 }
        // Only by turning pages: a jump to the end is someone having a look. It stays finished until they say otherwise on the book's page.
        let reached = sure || (travel == .turned && turnsInARow >= 3 && (end || isNearEnd(p)))
        if reached { finished = true; reachedEnd = true }
        let done = finished, first = reached && !noted
        if first { noted = true }
        // A page or two turned after a jump is still looking around, not the furthest they have read.
        let id = book.id, looking = travel == .jumped || turnsInARow < 3, book = self.book
        // The last page may arrive once the book is already closed: it is saved, but no more time is counted.
        let session = closed ? nil : tracker.activity(p)
        if let session { count(session) }
        let real = travel != .none
        save { [app] in
            if let session { await app.store?.add(session) }
            guard real else { return }
            await app.store?.save(id, location: location, progress: p, finished: done, jumped: looking)
            if first { await app.store?.noteFinished(book, day: Day.today()) }
            await app.sync?.later()
        }
        if elsewhere != nil, real { turnsSinceNews += 1; if turnsSinceNews > 6 { elsewhere = nil } } else { turnsSinceNews = 0 }
        if offersRecap, real { turnsWithOffer += 1; if turnsWithOffer > 3 { dropRecap() } }
        if offersBack { turnsSinceJump += 1; if turnsSinceJump > 6 { offersBack = false } }
    }

    private func save(_ work: @escaping @MainActor () async -> Void) {
        let before = saving
        saving = Task { await before?.value; await work() }
    }

    func close() {
        guard !closed else { return }
        keepSettingsNow()
        for t in [search, freshTimer, asker, toastTimer, undoTimer, recapTimer] { t?.cancel() }
        ScreenLock.hold(.free)
        putAwayTime()
        closed = true
        if !reachedEnd, let words = sitting.words { app.say(words) }
        watchers = []
        // The page says where it is a little after being turned. Until then the book must stay around to hear it.
        Task {
            try? await Task.sleep(for: .milliseconds(800))
            await saving?.value
            app.touched()
            // The server may take long to answer, and the whole book need not wait with it in memory.
            let id = book.id
            Task { [app] in
                await app.sync?.now()
                app.touched(id)
            }
        }
    }
    private func putAwayTime() {
        guard let s = tracker.stop() else { return }
        count(s)
        save { [app] in await app.store?.add(s) }
    }

    // MARK: Time spent on this book

    private var clockKey: String { BookClock.key(user: app.user?.id ?? 0, book: book.id) }
    private func count(_ s: ReadingSession) {
        sitting.add(s)
        clock.add(s.seconds, upTo: s.progressTo)
        UserDefaults.standard.set(try? JSONEncoder().encode(clock), forKey: clockKey)
    }

    /// Past the last page.
    func finish() {
        guard !ending, !closed else { return }
        travel = .turned
        if let here = currentPlace { moved(to: here.location, progress: progress, end: true, sure: true) }
        putAwayTime()
        timeSpent = clock.total.map { Format.duration(Double($0)) }
        bars = false; fresh = nil
        ending = true
        guard next == nil, let api = app.api else { return }
        let book = self.book
        Task { [weak self] in
            let found = await FollowUp.find(after: book) { try await api.books($0, page: $1) }
            self?.next = found
        }
    }

    // MARK: Going elsewhere in the book, and back

    /// Before going elsewhere in the book, keeps the way back.
    func leave(label: String? = nil) {
        guard let here = currentPlace else { return }
        trail.leave(here.location, label: label ?? tr("Volver al \(Format.percent(progress))"))
        turnsSinceJump = 0
        offersBack = true
    }
    /// The last place, or an earlier one.
    func goBack(to id: Int? = nil) {
        let stop: Trail.Stop?
        if let id { stop = trail.back(to: id) } else { stop = trail.back() }
        guard let stop else { offersBack = false; return }
        turnsSinceJump = 0
        offersBack = !trail.stops.isEmpty
        go(to: stop.location, text: nil)
    }
    func jump(to location: String, text: String? = nil) {
        leave()
        bars = false
        go(to: location, text: text)
    }
    func slide(to p: Double) {
        leave()
        go(toProgress: p)
    }
    var chapterAhead: ChapterList.Item? { chapters.next(after: progress) }
    var chapterBehind: ChapterList.Item? { chapters.previous(before: progress, slack: step) }
    func go(toNeighbour c: ChapterList.Item) {
        leave()
        go(toChapter: c)
    }
    /// The furthest page ever read, when it lies ahead of this one.
    func furthestAhead() async -> Position? {
        guard let p = await app.store?.furthest(book.id), p.progress > progress + max(step * 2, 0.003) else { return nil }
        return p
    }
    func jump(toRead p: Position) {
        leave()
        bars = false
        switch Place(p.location) {
        case .locator, .page: go(to: p.location, text: nil)
        default: go(toProgress: p.progress) // written by another app: how far it is says more than the chapter
        }
    }
    func chapterTitle(at p: Double) -> String { chapters.index(at: p).map { chapters.items[$0].title } ?? "" }
    /// The line of the contents the page is in.
    var currentEntry: Int? {
        guard let i = chapters.index(at: progress) else { return nil }
        let start = chapters.items[i].start
        // Several can begin at the same spot; only the last of them is the chapter.
        return toc.last { t in t.start.map { abs($0 - start) < 0.00001 } ?? false }?.id
    }
    func offerWayBack(_ previous: Position?) {
        guard let previous else { return }
        trail.leave(previous.location, label: tr("Has seguido en otro dispositivo. Volver al \(Format.percent(previous.progress))"))
        turnsSinceJump = 0
        offersBack = true
    }

    /// Opened at a certain place, such as a highlight: the way back is to where the reading was.
    func offerWayBack(toReading p: Position?) {
        guard let p, p.progress > 0, !p.finished, !p.location.isEmpty else { return }
        trail.leave(p.location, label: tr("Volver al \(Format.percent(p.progress))"))
        turnsSinceJump = 0
        offersBack = true
    }

    // MARK: Bookmarks

    var bookmarkHere: Mark? {
        bookmarks.first { isHere($0) }
    }
    /// The name goes where the chapter was, so it is seen in the other apps too.
    func name(_ m: Mark, _ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != m.label else { return }
        var m = m
        m.label = String(name.prefix(200))
        put(m)
    }
    /// Where in the book a bookmark is, whatever it is called.
    func whereabouts(_ m: Mark) -> String {
        if case .page(let n) = Place(m.location) { return tr("Página \(n)") }
        return Self.part(of: m.location).map { Format.percent($0) } ?? ""
    }
    /// How far into the book a saved place is, from 0 to 1.
    static func part(of location: String) -> Double? {
        guard location.hasPrefix("{"), let o = (try? JSONSerialization.jsonObject(with: Data(location.utf8))) as? [String: Any] else { return nil }
        return ((o["locations"] as? [String: Any])?["totalProgression"] as? NSNumber)?.doubleValue
    }
    func toggleBookmark() {
        if let b = bookmarkHere { takeAway(b); return }
        guard let here = currentPlace else { return }
        put(Mark(bookId: book.id, location: here.location, label: here.label))
        say(tr("Marcador añadido"))
    }
    func put(_ m: Mark) {
        changed.insert(m.id)
        if let i = marks.firstIndex(where: { $0.id == m.id }) { marks[i] = m } else { marks.append(m) }
        save { [app] in await app.store?.put(m); await app.sync?.later() }
    }
    func remove(_ m: Mark) {
        changed.insert(m.id)
        marks.removeAll { $0.id == m.id }
        save { [app] in await app.store?.remove(m.id); await app.sync?.later() }
    }

    /// Takes a mark away, and leaves the way to put it back at hand for a moment.
    func takeAway(_ m: Mark) {
        remove(m)
        if fresh?.id == m.id { fresh = nil }
        // What it said, the new words say it too.
        toastTimer?.cancel(); toast = nil
        removed = m
        UIAccessibility.post(notification: .announcement, argument: Self.goneText(m))
        undoTimer?.cancel()
        undoTimer = Self.after(UIAccessibility.isVoiceOverRunning ? 30 : 6) { [weak self] in self?.removed = nil }
    }
    static func goneText(_ m: Mark) -> String { m.color == nil ? tr("Marcador quitado") : tr("Subrayado quitado") }
    func putBack() {
        undoTimer?.cancel()
        guard let m = removed else { return }
        removed = nil
        put(m)
    }
    /// Something to do in a while, unless it is cancelled first.
    fileprivate static func after(_ seconds: Double, _ work: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        Task { try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled { work() } }
    }

    // MARK: What came before, another language, and going to a number

    func offerRecap() {
        offersRecap = true
        recapTimer = Self.after(UIAccessibility.isVoiceOverRunning ? 45 : 15) { [weak self] in self?.offersRecap = false }
    }
    func dropRecap() { recapTimer?.cancel(); offersRecap = false }
    func review() {
        dropRecap()
        gather { await $0.lastRead() } then: { m, text in
            if text.isEmpty { m.say(tr("No hay texto antes de esta página"), for: 3) } else { m.panel = .recap(text) }
        }
    }
    func translate() {
        gather { await $0.pageText() } then: { m, text in
            if text.isEmpty { m.say(tr("Esta página no tiene texto"), for: 3) } else if m.bars { m.translating = text }
        }
    }
    /// One at a time, and nothing comes up over a book already closed or over another sheet.
    private func gather(_ read: @escaping @MainActor (ReadingModel) async -> String, then show: @escaping @MainActor (ReadingModel, String) -> Void) {
        guard !gathering else { return }
        gathering = true
        Task { [weak self] in
            guard let self else { return }
            let text = await read(self).trimmingCharacters(in: .whitespacesAndNewlines)
            self.gathering = false
            if !self.closed, self.panel == nil { show(self, text) }
        }
    }

    /// Leaves the colours at hand for a moment. Every use of them starts the moment again.
    func offerColours(_ m: Mark) {
        fresh = m
        freshTimer?.cancel()
        let wait: Double = UIAccessibility.isVoiceOverRunning ? 30 : 6
        freshTimer = Self.after(wait) { [weak self] in self?.fresh = nil }
    }

    func say(_ text: String, for seconds: Double = 2) {
        show(text, for: seconds)
        UIAccessibility.post(notification: .announcement, argument: text)
    }
    /// The time starts again even when it says the same as before.
    private func show(_ text: String, for seconds: Double) {
        toast = text
        toastTimer?.cancel()
        toastTimer = Self.after(seconds) { [weak self] in self?.toast = nil }
    }

    // MARK: Gestures

    func light(_ gone: Double) {
        // In steps, or it would be written down with every point the finger moves.
        lightHeld += gone
        guard abs(lightHeld) >= 0.02 else { return }
        settings.brightness = min(1, max(0.3, ((settings.brightness + lightHeld) * 50).rounded() / 50))
        lightHeld = 0
        show(tr("Brillo \(Format.percent(settings.brightness))"), for: 1)
    }

    // MARK: Words

    static func shortName(_ s: String) -> String? {
        let words = s.split(whereSeparator: \.isWhitespace), name = words.joined(separator: " ").trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces))
        return name.isEmpty || name.count > 60 || words.count > 5 ? nil : name
    }
    /// Who someone was, from what has been read. What comes later stays unsaid.
    func whoIs(_ selected: String) {
        guard let name = Self.shortName(selected) else { say(tr("Selecciona solo un nombre")); return }
        asker?.cancel()
        askedName = name; mentions = []; asking = true
        bars = false
        panel = .who
        asker = Task { [weak self] in
            guard let stream = self?.mentions(of: name) else { return }
            await Self.pour(stream, most: 200) { self?.mentions += $0 }
            if !Task.isCancelled { self?.asking = false }
        }
    }
    func showNames() {
        namer?.cancel()
        names = nil; panel = .names
        namer = Task { [weak self] in
            guard let read = await self?.soFar(), !Task.isCancelled else { return }
            let language = self?.tongue
            let found = await Task.detached(priority: .userInitiated) { Passage.names(in: read, language: language) }.value
            if !Task.isCancelled { self?.names = found }
        }
    }
    func stopNaming() { namer?.cancel() }
    func stopAsking() { asker?.cancel(); asking = false }
    func keepWord(_ selected: String, before: String, after: String) {
        guard let word = Self.shortName(selected) else { say(tr("Selecciona solo una palabra")); return }
        let sentence = Passage.sentence(before: before, word, after: after), book = self.book
        Task { [weak self, app] in
            guard let store = app.store else { return }
            await store.addWord(word, sentence: sentence, book: book)
            self?.say(tr("«\(word)» guardada en tus palabras"), for: 3)
        }
    }

    // MARK: Search

    /// Hands over what is found: the first at once, and then in handfuls, so that the list is not drawn again for each one.
    private static func pour(_ stream: AsyncStream<Hit>, most: Int, into add: @escaping @MainActor ([Hit]) -> Void) async {
        let bucket = Bucket(add)
        var n = 0
        for await h in stream {
            if Task.isCancelled { break }
            bucket.take(h)
            n += 1
            if n >= most { break }
        }
        bucket.empty(keeping: !Task.isCancelled)
    }
    @MainActor private final class Bucket {
        private var hits: [Hit] = [], timer: Task<Void, Never>?, first = true
        private let add: @MainActor ([Hit]) -> Void
        init(_ add: @escaping @MainActor ([Hit]) -> Void) { self.add = add }
        func take(_ h: Hit) {
            hits.append(h)
            if first { first = false; empty(keeping: true) } else if timer == nil { timer = ReadingModel.after(0.12) { [weak self] in self?.empty(keeping: true) } }
        }
        func empty(keeping: Bool) {
            timer?.cancel(); timer = nil
            if keeping, !hits.isEmpty { add(hits) }
            hits = []
        }
    }

    func find(_ query: String) {
        search?.cancel()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        hits = []; searched = q; searching = !q.isEmpty
        guard !q.isEmpty else { return }
        search = Task { [weak self] in
            guard let stream = self?.results(for: q) else { return }
            await Self.pour(stream, most: 300) { self?.hits += $0 }
            if !Task.isCancelled { self?.searching = false }
        }
    }
}

extension BookClock {
    static func key(user: Int, book: String) -> String { "reloj-\(user)-\(book)" }
    static func load(user: Int, book: String) -> BookClock? { UserDefaults.standard.data(forKey: key(user: user, book: book)).flatMap { try? JSONDecoder().decode(BookClock.self, from: $0) } }
}
