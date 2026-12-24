import Foundation

/// What was read on one day.
public struct DayAmount: Equatable, Sendable {
    public let day: String
    public let seconds: Int
    public init(day: String, seconds: Int) { self.day = day; self.seconds = seconds }
}

/// What one person has read, and has yet to send, on this device. Every change is on disk before the call returns.
///
/// On disk there are two files. "<owner>.json" holds everything; "<owner>.diario" the changes since, one to a line, so that
/// turning a page adds a line instead of writing years of reading again. Now and then the second is folded into the first.
public actor Store {
    struct Entry: Codable {
        var position: Position
        var dirty: Bool
        /// The moment of the last version known to be on the server; 0 when there was none, nil when it is not known.
        var base: Int64?
        /// The server turned it away for good. It is still where the reader is.
        var refused: Bool?
    }
    struct Upload: Codable { var mark: Mark; var version: Int64 }
    struct Contents: Codable {
        var positions: [String: Entry] = [:]
        var marks: [String: Mark] = [:]
        var uploads: [String: Upload] = [:]
        var deletions: [String] = []
        var sessions: [ReadingSession] = []
        /// Positions that lost to another device while their book was closed.
        var replaced: [String: Position] = [:]
        /// Seconds read each day on this device. Not in the files of the first version.
        var days: [String: Int]?
        // What came later is optional too: the files of earlier versions have to open.
        var wished: [Book]?
        var hidden: [String]?
        var pace: Pace?
        /// Marks the server turned away for good: they stay on this device.
        var refusedMarks: [String]?
        /// What has to be added to this device's clock to get the server's.
        var clock: Int64?
        // Kept only on this device, like the wishes.
        var lists: [BookList]?
        var opinions: [String: Opinion]?
        var words: [Word]?
        var finished: [Finished]?
        var furthest: [String: Position]?
        var likings: Likings?
        var ownBase: OwnBase?
        var plans: [String: Plan]?
    }
    /// What the server and this device last agreed on.
    struct OwnBase: Codable, Equatable { var version: Int; var hash: String; var trace: OwnTrace? }
    struct Pace: Codable { var positions: Double; var seconds: Double }

    /// One change. Each says how things are afterwards, so taking one in twice does no harm.
    struct Step: Codable {
        var positions: [String: Entry]?
        var marks: [Mark]?, unmarks: [String]?
        var uploads: [Upload]?, uploaded: [String]?
        var deletions: [String]?, deleted: [String]?
        var sessions: [ReadingSession]?, sent: [String]?, days: [String: Int]?
        var replaced: [String: Position]?, taken: [String]?
        var wished: [Book]?, unwished: [String]?, hidden: [String]?
        var pace: Pace?
        var refusedMarks: [String]?, clock: Int64?
        var lists: [ListName]?, unlists: [String]?, listed: [InList]?, unlisted: [OutOfList]?
        var opinions: [String: Opinion]?, unopinions: [String]?
        var words: [Word]?, unwords: [String]?
        var finished: [Finished]?, furthest: [String: Position]?
        /// From a backup: `wished` and `listed` go behind what is there, and `leastDays` only raises.
        var behind: Bool?, leastDays: [String: Int]?
        var likings: Likings?, unhidden: [String]?
        /// All of what is the person's own, in place of what there was.
        var own: Backup?, ownBase: OwnBase?
        var plans: [String: Plan]?
    }
    struct ListName: Codable { var id: String; var name: String }
    struct InList: Codable { var list: String; var book: Book }
    struct OutOfList: Codable { var list: String; var book: String }

    private static let journalLimit = 400_000
    private let file: URL, journal: URL
    /// nil until something is asked for the first time. Reading years of highlights takes a while, and whoever makes this is the
    /// main thread with the app opening.
    private var read: Contents?
    private var c: Contents {
        get { begin(); return read! }
        _modify { begin(); yield &read! } // in place: a copy of everything with each page would be slow
    }
    private var version: Int64 = 0
    private var journalSize = 0
    /// The files are there but could not be read; meanwhile, what has changed.
    private var waiting: [Step]?
    /// The last line could not be written whole: everything has to be written anew.
    private var torn = false
    /// When each mark was last touched, counting changes: an answer asked for before that says nothing about it.
    private var touches: [String: Int64] = [:]
    private var tick: Int64 = 0

    private static let registry = Registry()
    private final class Registry: @unchecked Sendable { let lock = NSLock(); var open: [String: Store] = [:] }
    /// The one for this person in the whole app, however many times they sign in: two on the same files would write over each other.
    public static func shared(directory: URL, owner: String) -> Store {
        registry.lock.lock(); defer { registry.lock.unlock() }
        let key = directory.appendingPathComponent(owner).path
        if let s = registry.open[key] { return s }
        let s = Store(directory: directory, owner: owner)
        registry.open[key] = s
        return s
    }

    public init(directory: URL, owner: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("\(owner).json"), journal = directory.appendingPathComponent("\(owner).diario")
        self.file = file; self.journal = journal
    }
    private func begin() {
        guard read == nil else { return }
        // A broken end cannot wait for the next change: it would swallow it.
        let found = Self.read(file, journal), d = found ?? (Contents(), false, 0)
        let anew = (d.torn || d.size > Self.journalLimit) && Self.write(d.contents, to: file, dropping: journal)
        read = d.contents; torn = d.torn && !anew; journalSize = anew ? 0 : d.size
        version = d.contents.uploads.values.map(\.version).max() ?? 0
        waiting = found == nil ? [] : nil
    }

    // MARK: On disk

    /// nil when there is something that cannot be read now.
    private static func read(_ file: URL, _ journal: URL) -> (contents: Contents, torn: Bool, size: Int)? {
        func bytes(_ f: URL) -> Data?? { FileManager.default.fileExists(atPath: f.path) ? (try? Data(contentsOf: f)).map { .some($0) } : .some(nil) }
        guard let whole = bytes(file), let lines = bytes(journal) else { return nil }
        var c = Contents(), torn = false
        if let whole {
            if let read = try? JSONDecoder().decode(Contents.self, from: whole) { c = read } else {
                // Never write over something that could not be understood.
                try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("roto-\(nowMs())"))
            }
        }
        if let lines, !lines.isEmpty {
            let decoder = JSONDecoder()
            for l in lines.split(separator: 10) { if let step = try? decoder.decode(Step.self, from: Data(l)) { apply(step, to: &c) } else { torn = true } }
            if lines.last != 10 { torn = true }
        }
        return (c, torn, lines?.count ?? 0)
    }
    /// In this order: stopping halfway leaves the changes twice, never nowhere.
    private static func write(_ c: Contents, to file: URL, dropping journal: URL) -> Bool {
        guard let data = try? JSONEncoder().encode(c), (try? data.write(to: file, options: .atomic)) != nil else { return false }
        try? FileManager.default.removeItem(at: journal)
        return true
    }
    func compact() { begin(); if waiting == nil, Self.write(c, to: file, dropping: journal) { torn = false; journalSize = 0 } }
    /// Everything there is, for the tests to compare.
    func snapshot() -> Data { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return (try? e.encode(c)) ?? Data() }

    private static func apply(_ s: Step, to c: inout Contents) {
        for (id, e) in s.positions ?? [:] { c.positions[id] = e }
        for id in s.unmarks ?? [] { c.marks[id] = nil }
        for m in s.marks ?? [] { c.marks[m.id] = m }
        for id in s.uploaded ?? [] { c.uploads[id] = nil }
        for u in s.uploads ?? [] { c.uploads[u.mark.id] = u }
        if let gone = s.deleted { c.deletions.removeAll { gone.contains($0) } }
        for id in s.deletions ?? [] where !c.deletions.contains(id) { c.deletions.append(id) }
        for r in s.sessions ?? [] where !c.sessions.contains(where: { $0.id == r.id }) { c.sessions.append(r) }
        if let gone = s.sent.map(Set.init) { c.sessions.removeAll { gone.contains($0.id) } }
        if let d = s.days { c.days = (c.days ?? [:]).merging(d) { $1 } }
        for id in s.taken ?? [] { c.replaced[id] = nil }
        for (id, p) in s.replaced ?? [:] { c.replaced[id] = p }
        for b in s.wished ?? [] {
            var list = c.wished ?? []
            Self.put(b, in: &list, behind: s.behind == true)
            c.wished = list
        }
        if let gone = s.unwished { c.wished?.removeAll { gone.contains($0.id) } }
        for id in s.hidden ?? [] where !(c.hidden ?? []).contains(id) { c.hidden = (c.hidden ?? []) + [id] }
        if let gone = s.unhidden { c.hidden?.removeAll { gone.contains($0) } }
        if let l = s.likings { c.likings = l }
        if let p = s.plans { c.plans = (c.plans ?? [:]).merging(p) { $1 } }
        if let p = s.pace { c.pace = p }
        if let r = s.refusedMarks { c.refusedMarks = r }
        if let t = s.clock { c.clock = t }
        if let d = s.leastDays { c.days = (c.days ?? [:]).merging(d) { max($0, $1) } }
        applyOwn(s, to: &c)
    }
    private static func put(_ b: Book, in list: inout [Book], behind: Bool) {
        if let i = list.firstIndex(where: { $0.id == b.id }) { list[i] = b } else { list.insert(b, at: behind ? list.count : 0) }
    }
    /// Lists, opinions, words, and what was finished when.
    private static func applyOwn(_ s: Step, to c: inout Contents) {
        if let o = s.own { c.lists = o.lists; c.opinions = o.opinions; c.words = o.words; c.wished = o.wished; c.hidden = o.hidden; c.finished = o.finished; c.likings = o.likings ?? c.likings; c.plans = o.plans ?? c.plans }
        if let b = s.ownBase { c.ownBase = b }
        if s.lists != nil || s.listed != nil {
            var all = c.lists ?? []
            for l in s.lists ?? [] { if let i = all.firstIndex(where: { $0.id == l.id }) { all[i].name = l.name } else { all.append(BookList(id: l.id, name: l.name)) } }
            for l in s.listed ?? [] { if let i = all.firstIndex(where: { $0.id == l.list }) { put(l.book, in: &all[i].books, behind: s.behind == true) } }
            c.lists = all
        }
        for l in s.unlisted ?? [] { if let i = c.lists?.firstIndex(where: { $0.id == l.list }) { c.lists?[i].books.removeAll { $0.id == l.book } } }
        if let gone = s.unlists { c.lists?.removeAll { gone.contains($0.id) } }
        if let o = s.opinions { c.opinions = (c.opinions ?? [:]).merging(o) { $1 } }
        for id in s.unopinions ?? [] { c.opinions?[id] = nil }
        if let new = s.words {
            var all = c.words ?? []
            // Of one, a look is enough; of thousands, looking at all for each would take seconds.
            var places = new.count > 8 ? Dictionary(all.map { ($0.id, $0) }) { $1 } : nil, keys = new.count > 8 ? Set(all.map(\.key)) : nil
            for w in new {
                if places.map({ $0[w.id] != nil }) ?? true, let i = all.firstIndex(where: { $0.id == w.id }) { all[i] = w; continue }
                if let known = keys { if known.contains(w.key) { continue } } else if all.contains(where: { $0.isSame(as: w) }) { continue }
                all.insert(w, at: all.firstIndex { $0.savedAt <= w.savedAt } ?? all.count)
                places?[w.id] = w; keys?.insert(w.key)
            }
            c.words = all
        }
        if let gone = s.unwords { c.words?.removeAll { gone.contains($0.id) } }
        if let new = s.finished {
            var all = c.finished ?? []
            if new.count > 8 {
                var known = Set(all.map { $0.day + $0.book.id })
                all += new.filter { known.insert($0.day + $0.book.id).inserted }
            } else { for f in new where !all.contains(where: { $0.isSame(as: f) }) { all.append(f) } }
            c.finished = all
        }
        if let f = s.furthest { c.furthest = (c.furthest ?? [:]).merging(f) { $1.progress > $0.progress ? $1 : $0 } }
    }

    private func commit(_ step: Step) {
        Self.apply(step, to: &c)
        guard waiting == nil else { waiting?.append(step); readAtLast(); return }
        add(step)
        if torn || journalSize > Self.journalLimit { compact() }
    }
    private func add(_ step: Step) {
        guard var line = try? JSONEncoder().encode(step) else { torn = true; return }
        if torn { line.insert(10, at: 0) }
        line.append(10)
        guard let f = fopen(journal.path, "ab") else { torn = true; return }
        let n = line.withUnsafeBytes { fwrite($0.baseAddress, 1, $0.count, f) }
        // Closing is when a full disk is found out.
        if fclose(f) != 0 || n != line.count { torn = true }
        journalSize += line.count
    }
    /// The files can be read now: puts what has changed meanwhile on top.
    private func readAtLast() {
        guard let steps = waiting, let d = Self.read(file, journal) else { return }
        c = d.contents; torn = d.torn; journalSize = d.size
        waiting = nil
        for var s in steps {
            // These were worked out without knowing what was there.
            s.pace = nil; s.clock = nil
            if let r = s.sessions { s.days = daysAdding(r) }
            for (id, e) in s.positions ?? [:] { if let before = c.positions[id] { s.positions?[id] = Entry(position: e.position, dirty: e.dirty, base: Self.base(before), refused: e.refused) } }
            Self.apply(s, to: &c)
        }
        version = max(version, c.uploads.values.map(\.version).max() ?? 0)
        compact()
        if torn || FileManager.default.fileExists(atPath: journal.path) { for s in steps { add(s) } }
    }

    // MARK: Position

    public func position(_ bookId: String) -> Position? { c.positions[bookId]?.position }
    func entry(_ bookId: String) -> Entry? { c.positions[bookId] }
    /// Many at once: asking one by one costs a trip each.
    public func positions(of ids: [String]) -> [String: Position] { ids.reduce(into: [:]) { t, id in if let e = c.positions[id] { t[id] = e.position } } }
    /// With what was read on this device and has not been sent, which is newer than what the server says.
    public func asTheyStand(_ books: [Book]) -> [Book] {
        books.map { b in
            guard let e = c.positions[b.id], e.dirty else { return b }
            var b = b
            b.progress = e.position.progress; b.finished = e.position.finished; b.readAt = Double(e.position.updatedAt)
            return b
        }
    }
    public func isDirty(_ bookId: String) -> Bool { c.positions[bookId]?.dirty ?? false }
    /// Progress this device has not sent yet: more recent than anything the server says.
    public func unsentProgress() -> [String: Double] { c.positions.filter(\.value.dirty).mapValues(\.position.progress) }

    private static func base(_ e: Entry) -> Int64? { e.base ?? (e.dirty ? nil : e.position.updatedAt) }
    private func set(_ bookId: String, _ e: Entry) { commit(Step(positions: [bookId: e])) }

    /// `jumped`: got there by going somewhere else in the book, not by reading on.
    @discardableResult
    public func save(_ bookId: String, location: String, progress: Double, finished: Bool = false, jumped: Bool = false, at now: Int64 = nowMs()) -> Position {
        let before = c.positions[bookId], last = before?.position.updatedAt ?? 0
        let t = now + (c.clock ?? 0)
        // Strictly increasing, so "which save did the server confirm" is never ambiguous. A moment that has yet to come was
        // written with the clock wrong, and would beat every other device until then.
        let stamp = c.clock != nil && last > t + Self.slack ? t : max(t, last + 1)
        let p = Position(location: location, progress: progress.isNaN ? 0 : min(1, max(0, progress)), updatedAt: stamp, finished: finished)
        commit(Step(positions: [bookId: Entry(position: p, dirty: true, base: before.map(Self.base) ?? 0)], furthest: reached(bookId, p, jumped: jumped)))
        return p
    }
    /// The furthest place, when `p` changes it. Marking a book by hand moves nobody: the place is none, or the one there was.
    private func reached(_ bookId: String, _ p: Position, jumped: Bool = false) -> [String: Position]? {
        let p = Self.whereItIs(p)
        let known = c.furthest?[bookId], before = known ?? c.positions[bookId].map { Self.whereItIs($0.position) } ?? Position(location: "", progress: 0, updatedAt: 0)
        let read = !jumped && !p.location.isEmpty && p.location != c.positions[bookId]?.position.location && (p.progress > before.progress || before.location.isEmpty)
        // The first time, where it was before is written down too: a jump must not pass for reading.
        return read ? [bookId: p] : known == nil ? [bookId: before] : nil
    }
    /// One marked as finished by hand says 100 % and keeps the place it had.
    private static func whereItIs(_ p: Position) -> Position {
        guard p.finished, p.progress >= 1, p.location.hasPrefix("{"), let o = try? JSONSerialization.jsonObject(with: Data(p.location.utf8)) as? [String: Any],
              let whole = ((o["locations"] as? [String: Any])?["totalProgression"] as? NSNumber)?.doubleValue, whole < 0.97 else { return p }
        var q = p
        q.progress = max(0, whole)
        return q
    }
    /// The furthest place ever reached by reading, kept even after going back.
    public func furthest(_ bookId: String) -> Position? {
        let p = c.furthest?[bookId] ?? c.positions[bookId].map { Self.whereItIs($0.position) }
        return p?.location.isEmpty == false ? p : nil
    }
    static let slack: Int64 = 10 * 60_000
    func adopt(_ bookId: String, _ p: Position) { commit(Step(positions: [bookId: Entry(position: p, dirty: false, base: p.updatedAt)], furthest: reached(bookId, p))) }
    func dirty() -> [(String, Position)] { c.positions.filter(\.value.dirty).map { ($0.key, $0.value.position) }.sorted { ($0.1.updatedAt, $0.0) < ($1.1.updatedAt, $1.0) } }
    /// Only if nothing newer was saved while the upload was in flight.
    func markSynced(_ bookId: String, _ updatedAt: Int64) {
        guard var e = c.positions[bookId], e.dirty else { return }
        e.base = updatedAt
        if e.position.updatedAt == updatedAt { e.dirty = false }
        set(bookId, e)
    }
    func refuse(_ bookId: String, _ updatedAt: Int64) {
        guard var e = c.positions[bookId], e.position.updatedAt == updatedAt else { return }
        e.dirty = false; e.refused = true
        set(bookId, e)
    }
    /// The server no longer has what this device sent it.
    func sendAgain(_ bookId: String) {
        guard var e = c.positions[bookId], !e.dirty, e.refused != true else { return }
        e.dirty = true
        set(bookId, e)
    }
    /// The server had something newer than `sent`. Adopts it unless the reader has moved on meanwhile.
    func lost(_ bookId: String, sent: Position, to server: Position) {
        guard c.positions[bookId]?.position.updatedAt == sent.updatedAt else { overtaken(bookId, by: server); return }
        commit(Step(positions: [bookId: Entry(position: server, dirty: false, base: server.updatedAt)], replaced: server.location != sent.location ? [bookId: sent] : nil, furthest: reached(bookId, server)))
    }
    /// Another device read on, and this one is about to write over it: keeps the way there, and that the book was finished.
    func overtaken(_ bookId: String, by server: Position) {
        guard var e = c.positions[bookId], e.dirty else { return }
        e.base = server.updatedAt
        if server.finished, e.position.progress > 0 { e.position.finished = true }
        commit(Step(positions: [bookId: e], replaced: server.progress > e.position.progress && server.location != e.position.location ? [bookId: server] : nil, furthest: reached(bookId, server)))
    }
    func takeReplaced(_ bookId: String) -> Position? {
        guard let p = c.replaced[bookId] else { return nil }
        commit(Step(taken: [bookId]))
        return p
    }

    /// How far the server's clock is from this one, once an answer has told.
    func learnClock(_ offset: Int64, at now: Int64 = nowMs()) {
        let o = abs(offset) < 2 * 60_000 ? 0 : offset
        if let known = c.clock, abs(known - o) < 60_000 { return }
        var step = Step(clock: o)
        // Until now they were written with the clock as it was.
        if c.clock == nil, o != 0 {
            step.positions = c.positions.filter(\.value.dirty).mapValues { e in
                var e = e
                e.position.updatedAt = max((e.base ?? 0) + 1, min(e.position.updatedAt + o, now + o))
                return e
            }
        }
        commit(step)
    }
    func serverNow() -> Int64 { nowMs() + (c.clock ?? 0) }

    // MARK: Bookmarks and highlights

    public func marks(_ bookId: String) -> [Mark] {
        c.marks.values.filter { $0.bookId == bookId }.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
    }
    /// Every highlight on this device, the latest first.
    public func highlights() -> [Mark] { c.marks.values.filter { $0.color != nil }.sorted { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) } }
    /// The sentence of the day, looked for here and not on the main thread.
    public func quote(day: String, after n: Int = 0) -> Mark? { Quote.ofTheDay(Array(c.marks.values), day: day, after: n) }
    private func touch(_ id: String) { tick += 1; touches[id] = tick }
    func moment() -> Int64 { tick }
    private func refused(without id: String) -> [String]? { (c.refusedMarks ?? []).contains(id) ? c.refusedMarks!.filter { $0 != id } : nil }

    public func put(_ m: Mark) {
        let m = m.fitted()
        begin(); version += 1; touch(m.id)
        // Put back after removing it: it must not be removed again.
        commit(Step(marks: [m], uploads: [Upload(mark: m, version: version)], deleted: c.deletions.contains(m.id) ? [m.id] : nil, refusedMarks: refused(without: m.id)))
    }
    public func remove(_ id: String) {
        touch(id)
        // Asked for even when the upload was still waiting: it may be on its way at this very moment.
        commit(Step(unmarks: [id], uploaded: [id], deletions: [id], refusedMarks: refused(without: id)))
    }
    /// `asked` is the `moment()` when the server was asked: what was touched since is newer than its answer.
    func merge(_ bookId: String, remote: [Mark], asked: Int64 = .max) {
        let onServer = Set(remote.map(\.id)), refused = Set(c.refusedMarks ?? []), deletions = Set(c.deletions)
        func settled(_ id: String) -> Bool { c.uploads[id] == nil && (touches[id] ?? 0) <= asked }
        let gone = marks(bookId).map(\.id).filter { !onServer.contains($0) && !refused.contains($0) && settled($0) }
        var changed: [Mark] = []
        for var m in remote where settled(m.id) && !deletions.contains(m.id) {
            // A server from before highlights existed answers without their colour and text: keep ours.
            if m.color == nil, let mine = c.marks[m.id], mine.color != nil { m.color = mine.color; m.text = mine.text; m.note = mine.note }
            if c.marks[m.id] != m { changed.append(m) }
        }
        if !gone.isEmpty || !changed.isEmpty { commit(Step(marks: changed, unmarks: gone)) }
    }
    func uploads() -> [(Mark, Int64)] { c.uploads.values.sorted { $0.version < $1.version }.map { ($0.mark, $0.version) } }
    func uploaded(_ id: String, _ version: Int64) { if c.uploads[id]?.version == version { touch(id); commit(Step(uploaded: [id])) } }
    func refuseMark(_ id: String, _ version: Int64) { if c.uploads[id]?.version == version { touch(id); commit(Step(uploaded: [id], refusedMarks: (c.refusedMarks ?? []) + [id])) } }
    func deletions() -> [String] { c.deletions }
    func deleted(_ id: String) { if c.deletions.contains(id) { touch(id); commit(Step(deleted: [id])) } }

    // MARK: Reading time

    private func daysAdding(_ list: [ReadingSession]) -> [String: Int] {
        var out: [String: Int] = [:]
        for s in list { out[s.day] = (out[s.day] ?? c.days?[s.day] ?? 0) + s.seconds }
        return out
    }
    public func add(_ s: ReadingSession) {
        var s = s
        for k in [\ReadingSession.progressFrom, \ReadingSession.progressTo] { s[keyPath: k] = s[keyPath: k].isNaN ? 0 : min(1, max(0, s[keyPath: k])) }
        commit(Step(sessions: [s], days: daysAdding([s])))
    }
    public func seconds(on day: String) -> Int { c.days?[day] ?? 0 }
    func sessions() -> [ReadingSession] { c.sessions }
    func sent(_ ids: Set<String>) { commit(Step(sent: Array(ids))) }
    /// The last n days, oldest first, those without reading included.
    public func dailySeconds(last n: Int, until day: String) -> [DayAmount] {
        guard n > 0, Day.date(day) != nil else { return [] }
        return (0..<n).reversed().map { back in
            let d = Day.add(-back, to: day)
            return DayAmount(day: d, seconds: seconds(on: d))
        }
    }
    /// Days in a row with the goal reached. Today counts once it is reached, and does not break the streak before.
    public func goalStreak(minutes: Int, today: String) -> Int {
        guard minutes > 0, Day.date(today) != nil else { return 0 }
        var day = today, n = 0
        if seconds(on: day) < minutes * 60 { day = Day.add(-1, to: day) }
        while seconds(on: day) >= minutes * 60 { n += 1; day = Day.add(-1, to: day) }
        return n
    }

    // MARK: How fast this person reads

    /// Readium positions (about 1024 characters each) actually read in that time.
    public func learnPace(positions: Double, seconds: Double) {
        guard positions.isFinite, seconds.isFinite, positions > 0, seconds > 0, (5.0...400).contains(seconds / positions) else { return }
        var p = c.pace ?? Pace(positions: 0, seconds: 0)
        // The latest reading, about a novel's worth, counts the most.
        let room = 400.0
        if p.positions > room { p.seconds *= room / p.positions; p.positions = room }
        p.positions += positions; p.seconds += seconds
        commit(Step(pace: p))
    }
    /// nil until there is enough reading behind it.
    public func secondsPerPosition() -> Double? {
        guard let p = c.pace, p.positions >= 10, p.seconds >= 300 else { return nil }
        return p.seconds / p.positions
    }

    // MARK: Books for later, and suggestions

    public func isWished(_ bookId: String) -> Bool { c.wished?.contains { $0.id == bookId } ?? false }
    /// The latest first.
    public func wished() -> [Book] { c.wished ?? [] }
    public func setWished(_ book: Book, _ on: Bool) {
        if on { commit(Step(wished: [book])) } else if isWished(book.id) { commit(Step(unwished: [book.id])) }
    }
    public func hideSuggestion(_ bookId: String) {
        guard !(c.hidden ?? []).contains(bookId) else { return }
        commit(Step(hidden: [bookId]))
    }
    /// Changed one's mind.
    public func showSuggestion(_ bookId: String) { if (c.hidden ?? []).contains(bookId) { commit(Step(unhidden: [bookId])) } }
    /// nil when it was never asked.
    public func likings() -> Likings? { c.likings }
    public func setLikings(_ l: Likings) { if l != c.likings { commit(Step(likings: l)) } }
    /// To have it finished by a day; nil without one.
    public func plan(_ bookId: String) -> Plan? { c.plans?[bookId].flatMap { $0.until.isEmpty ? nil : $0 } }
    public func setPlan(_ bookId: String, until day: String?, progress: Double) {
        guard day != nil || plan(bookId) != nil else { return }
        commit(Step(plans: [bookId: Plan(until: day ?? "", since: Day.today(), from: min(1, max(0, progress)), set: max(Double(nowMs()), (c.plans?[bookId]?.set ?? 0) + 1))])) // later than the one there was, whatever another device's clock said
    }
    /// What not to suggest: the hidden ones, those not liked, and those already put by for later.
    public func hiddenSuggestions() -> Set<String> { Set(c.hidden ?? []).union(wished().map(\.id)).union((c.opinions ?? [:]).filter { $0.value.liked == false }.keys) }

    // MARK: Lists of one's own, only on this device

    /// In the order they were made.
    public func lists() -> [BookList] { c.lists ?? [] }
    private static func named(_ name: String) -> String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? tr("Lista") : String(n.prefix(80))
    }
    public func createList(_ name: String) -> BookList {
        let l = BookList(name: Self.named(name))
        commit(Step(lists: [ListName(id: l.id, name: l.name)]))
        return l
    }
    public func renameList(_ id: String, _ name: String) {
        guard lists().contains(where: { $0.id == id }) else { return }
        commit(Step(lists: [ListName(id: id, name: Self.named(name))]))
    }
    public func deleteList(_ id: String) { if lists().contains(where: { $0.id == id }) { commit(Step(unlists: [id])) } }
    /// The latest book goes first.
    public func setInList(_ id: String, _ book: Book, _ on: Bool) {
        guard let l = lists().first(where: { $0.id == id }) else { return }
        if on { commit(Step(listed: [InList(list: id, book: book)])) } else if l.books.contains(where: { $0.id == book.id }) { commit(Step(unlisted: [OutOfList(list: id, book: book.id)])) }
    }

    // MARK: Opinions, only on this device

    public func opinion(_ bookId: String) -> Opinion? { c.opinions?[bookId] }
    /// Only those that have some.
    public func stars(of ids: [String]) -> [String: Int] { ids.reduce(into: [:]) { t, id in if let n = c.opinions?[id]?.stars, n > 0 { t[id] = n } } }
    /// One without stars or words is none. The thumb is not touched here: that is `setLiked`.
    public func setOpinion(_ bookId: String, _ o: Opinion?) {
        let had = opinion(bookId)
        var o = o ?? (had?.liked == nil ? nil : Opinion(stars: 0, text: ""))
        o?.liked = had?.liked; o?.book = had?.book
        write(bookId, o)
    }
    public func setLiked(_ book: Book, _ liked: Bool?) {
        var o = opinion(book.id) ?? Opinion(stars: 0, text: "")
        o.liked = liked; o.book = liked == nil ? nil : book
        write(book.id, o)
    }
    public func tastes() -> Tastes {
        let with = (c.opinions ?? [:]).values.compactMap { o in o.liked.flatMap { l in o.book.map { (l, $0) } } }.sorted { ($0.1.title, $0.1.id) < ($1.1.title, $1.1.id) }
        return Tastes(liked: with.filter(\.0).map(\.1), disliked: with.filter { !$0.0 }.map(\.1), likings: c.likings)
    }
    private func write(_ bookId: String, _ o: Opinion?) {
        if let o = o?.fitted { if o != opinion(bookId) { commit(Step(opinions: [bookId: o])) } } else if opinion(bookId) != nil { commit(Step(unopinions: [bookId])) }
    }

    // MARK: Words, only on this device

    /// The latest first.
    public func words() -> [Word] { c.words ?? [] }
    /// The same word in the same book is kept once, as it was first saved. One with nothing in it is not kept.
    @discardableResult
    public func addWord(_ text: String, sentence: String, book: Book) -> Word {
        let new = Word(text: text, sentence: sentence, bookId: book.id, bookTitle: book.title, savedAt: max(nowMs(), (words().first?.savedAt ?? 0) + 1))
        if let known = words().first(where: { $0.isSame(as: new) }) { return known }
        if !new.text.isEmpty { commit(Step(words: [new])) }
        return new
    }
    public func setWordKnown(_ id: String, _ known: Bool) {
        guard var w = words().first(where: { $0.id == id }), w.known != known else { return }
        w.known = known
        commit(Step(words: [w]))
    }
    public func removeWord(_ id: String) { if words().contains(where: { $0.id == id }) { commit(Step(unwords: [id])) } }

    // MARK: Books finished, and when

    /// Once per book and day.
    public func noteFinished(_ book: Book, day: String) {
        let f = Finished(book: book, day: day)
        guard Day.date(day) != nil, !(c.finished ?? []).contains(where: { $0.isSame(as: f) }) else { return }
        commit(Step(finished: [f]))
    }
    /// The latest first.
    public func finished(year: String) -> [Finished] {
        (c.finished ?? []).enumerated().filter { $0.element.day.hasPrefix(year + "-") }.sorted { ($0.element.day, $0.offset) > ($1.element.day, $1.offset) }.map(\.element)
    }

    // MARK: The same on every device

    /// Without the minutes and the pace, which are this device's.
    private func own() throws -> Backup {
        begin()
        guard waiting == nil else { throw BackupError.notReady }
        return Backup(lists: lists(), opinions: c.opinions ?? [:], words: words(), wished: wished(), hidden: c.hidden ?? [], days: [:], finished: c.finished ?? [], pace: nil, likings: c.likings, plans: c.plans)
    }
    /// The version of what this device last had from the server; nil when it had none.
    func ownVersion() -> Int? { c.ownBase?.version }
    func isBehind(_ version: Int) -> Bool { version != (c.ownBase?.version ?? 0) }
    /// What another device left on the server, put together with what has changed here since the last time.
    func take(_ data: Data, version: Int) throws -> Bool {
        let whole = try own(), mine = whole.slim, theirs = try Backup(data).slim
        var since = c.ownBase?.trace
        // Versions before this one only wrote down whether anything had changed.
        if since == nil, let base = c.ownBase, base.hash == OwnTrace.hash(try whole.data()) { since = OwnTrace(mine) }
        // The server has been put back from a copy: what it lacks is not there because of that, not because someone took it away.
        if let base = c.ownBase, version < base.version { since = nil }
        let all = mine.merged(with: theirs, since: since)
        // In one go. What is here and not there is still to be sent.
        commit(Step(own: all, ownBase: OwnBase(version: version, hash: OwnTrace.hash(try theirs.data()), trace: OwnTrace(theirs))))
        return try all.data() != mine.data()
    }
    /// nil when the server, which is at this version, has it all.
    func toSend(at version: Int) throws -> Data? {
        let now = try own().slim, data = try now.data()
        if let base = c.ownBase, base.version == version, base.hash == OwnTrace.hash(data) {
            if base.trace == nil { commit(Step(ownBase: OwnBase(version: version, hash: base.hash, trace: OwnTrace(now)))) }
            return nil
        }
        let nothing = try Backup(lists: [], opinions: [:], words: [], wished: [], hidden: [], days: [:], finished: [], pace: nil).data()
        return c.ownBase == nil && data == nothing ? nil : data
    }
    func sentOwn(_ data: Data, version: Int) throws { commit(Step(ownBase: OwnBase(version: version, hash: OwnTrace.hash(data), trace: OwnTrace(try Backup(data))))) }
    /// Whether something of one's own has changed and the server has not been told.
    public func hasOwnToSend() -> Bool { ((try? toSend()) ?? nil) != nil }
    func toSend() throws -> Data? { try toSend(at: c.ownBase?.version ?? 0) }

    private var turn: Task<Void, Never>?
    /// One after another: an answer from a moment ago, taken in after a newer one, would undo it.
    func inTurn<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let before = turn
        let mine = Task { await before?.value; return try await work() }
        turn = Task { _ = await mine.result }
        return try await mine.value
    }

    // MARK: Backup

    /// What is only on this device, to be kept somewhere else. Neither the session nor a password.
    public func backup() throws -> Data {
        begin()
        // Better no backup than an empty one that looks right.
        guard waiting == nil else { throw BackupError.notReady }
        return try Backup(lists: lists(), opinions: c.opinions ?? [:], words: words(), wished: wished(), hidden: c.hidden ?? [], days: c.days ?? [:], finished: c.finished ?? [], pace: c.pace, likings: c.likings, plans: c.plans).data()
    }
    /// Adds to what is here and never deletes: where both say something, what is here stays. Returns how many things were added.
    public func restore(_ data: Data) throws -> Int {
        let b = try Backup(data)
        var step = Step(behind: true)
        func once<T, K: Hashable>(_ list: [T], but known: some Sequence<K>, _ key: (T) -> K) -> [T] { var seen = Set(known); return list.filter { seen.insert(key($0)).inserted } }

        var names: [ListName] = [], books: [InList] = [], all = lists()
        for l in b.lists {
            let name = Self.named(l.name), i: Int
            // On a new device the same list may have been made again by hand.
            if let known = all.firstIndex(where: { $0.id == l.id }) ?? all.firstIndex(where: { Titles.fold($0.name) == Titles.fold(name) && $0.name.count == name.count }) { i = known } else {
                i = all.count
                all.append(BookList(id: l.id, name: name)); names.append(ListName(id: l.id, name: name))
            }
            let new = once(l.books, but: all[i].books.map(\.id)) { $0.id }
            all[i].books += new
            books += new.map { InList(list: all[i].id, book: $0) }
        }
        step.lists = names; step.listed = books
        let opinions = b.opinions.compactMapValues(\.fitted).filter { opinion($0.key) == nil }
        step.opinions = opinions
        var known = Set(self.words().map(\.id)), keys = Set(self.words().map(\.key)), words: [Word] = []
        for w in b.words.map(\.fitted) where !w.text.isEmpty && !known.contains(w.id) && !keys.contains(w.key) { known.insert(w.id); keys.insert(w.key); words.append(w) }
        step.words = words
        let wishes = once(b.wished, but: wished().map(\.id)) { $0.id }, hidden = once(b.hidden, but: c.hidden ?? []) { $0 }
        step.wished = wishes; step.hidden = hidden
        let days = b.days.mapValues { min($0, 86_400) }.filter { Day.date($0.key) != nil && $0.value > seconds(on: $0.key) }
        step.leastDays = days
        let finished = once(b.finished.filter { Day.date($0.day) != nil }, but: (c.finished ?? []).map { $0.day + $0.book.id }) { $0.day + $0.book.id }
        step.finished = finished
        if c.pace == nil, let p = b.pace, p.positions.isFinite, p.seconds.isFinite, p.positions > 0, (5.0...400).contains(p.seconds / p.positions) { step.pace = p }

        if c.likings == nil { step.likings = b.likings }
        let plans = (b.plans ?? [:]).filter { !$0.value.until.isEmpty && (c.plans ?? [:])[$0.key] == nil }
        if !plans.isEmpty { step.plans = plans }

        let count = names.count + books.count + opinions.count + words.count + wishes.count + hidden.count + days.count + finished.count + plans.count
        if count > 0 || step.pace != nil || step.likings != nil { commit(step) }
        return count
    }
}
