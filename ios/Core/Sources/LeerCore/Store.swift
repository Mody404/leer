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
    }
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
    }

    private static let journalLimit = 400_000
    private let file: URL, journal: URL
    private var c: Contents
    private var version: Int64
    private var journalSize: Int
    /// The files are there but could not be read; meanwhile, what has changed.
    private var waiting: [Step]?
    /// The last line could not be written whole: everything has to be written anew.
    private var torn: Bool
    /// When each mark was last touched, counting changes: an answer asked for before that says nothing about it.
    private var touches: [String: Int64] = [:]
    private var tick: Int64 = 0

    public init(directory: URL, owner: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("\(owner).json"), journal = directory.appendingPathComponent("\(owner).diario")
        self.file = file; self.journal = journal
        // A broken end cannot wait for the next change: it would swallow it.
        let read = Self.read(file, journal), d = read ?? (Contents(), false, 0)
        let anew = (d.torn || d.size > Self.journalLimit) && Self.write(d.contents, to: file, dropping: journal)
        c = d.contents; torn = d.torn && !anew; journalSize = anew ? 0 : d.size
        version = d.contents.uploads.values.map(\.version).max() ?? 0
        waiting = read == nil ? [] : nil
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
    func compact() { if waiting == nil, Self.write(c, to: file, dropping: journal) { torn = false; journalSize = 0 } }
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
            if let i = list.firstIndex(where: { $0.id == b.id }) { list[i] = b } else { list.insert(b, at: 0) }
            c.wished = list
        }
        if let gone = s.unwished { c.wished?.removeAll { gone.contains($0.id) } }
        for id in s.hidden ?? [] where !(c.hidden ?? []).contains(id) { c.hidden = (c.hidden ?? []) + [id] }
        if let p = s.pace { c.pace = p }
        if let r = s.refusedMarks { c.refusedMarks = r }
        if let t = s.clock { c.clock = t }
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
    public func isDirty(_ bookId: String) -> Bool { c.positions[bookId]?.dirty ?? false }
    /// Progress this device has not sent yet: more recent than anything the server says.
    public func unsentProgress() -> [String: Double] { c.positions.filter(\.value.dirty).mapValues(\.position.progress) }

    private static func base(_ e: Entry) -> Int64? { e.base ?? (e.dirty ? nil : e.position.updatedAt) }
    private func set(_ bookId: String, _ e: Entry) { commit(Step(positions: [bookId: e])) }

    @discardableResult
    public func save(_ bookId: String, location: String, progress: Double, finished: Bool = false, at now: Int64 = nowMs()) -> Position {
        let before = c.positions[bookId], last = before?.position.updatedAt ?? 0
        let t = now + (c.clock ?? 0)
        // Strictly increasing, so "which save did the server confirm" is never ambiguous. A moment that has yet to come was
        // written with the clock wrong, and would beat every other device until then.
        let stamp = c.clock != nil && last > t + Self.slack ? t : max(t, last + 1)
        let p = Position(location: location, progress: progress.isNaN ? 0 : min(1, max(0, progress)), updatedAt: stamp, finished: finished)
        set(bookId, Entry(position: p, dirty: true, base: before.map(Self.base) ?? 0))
        return p
    }
    static let slack: Int64 = 10 * 60_000
    func adopt(_ bookId: String, _ p: Position) { set(bookId, Entry(position: p, dirty: false, base: p.updatedAt)) }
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
        commit(Step(positions: [bookId: Entry(position: server, dirty: false, base: server.updatedAt)], replaced: server.location != sent.location ? [bookId: sent] : nil))
    }
    /// Another device read on, and this one is about to write over it: keeps the way there, and that the book was finished.
    func overtaken(_ bookId: String, by server: Position) {
        guard var e = c.positions[bookId], e.dirty else { return }
        e.base = server.updatedAt
        if server.finished, e.position.progress > 0 { e.position.finished = true }
        commit(Step(positions: [bookId: e], replaced: server.progress > e.position.progress && server.location != e.position.location ? [bookId: server] : nil))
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
    private func touch(_ id: String) { tick += 1; touches[id] = tick }
    func moment() -> Int64 { tick }
    private func refused(without id: String) -> [String]? { (c.refusedMarks ?? []).contains(id) ? c.refusedMarks!.filter { $0 != id } : nil }

    public func put(_ m: Mark) {
        let m = m.fitted()
        version += 1; touch(m.id)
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
    /// What not to suggest: the hidden ones, and those already put by for later.
    public func hiddenSuggestions() -> Set<String> { Set(c.hidden ?? []).union(wished().map(\.id)) }
}
