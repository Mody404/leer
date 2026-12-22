import Foundation

/// What one person has read, and has yet to send, on this device. Every change is on disk before the call returns.
public actor Store {
    struct Entry: Codable { var position: Position; var dirty: Bool }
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
    }

    private let file: URL
    private var c: Contents
    private var version: Int64 = 0

    public init(directory: URL, owner: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        file = directory.appendingPathComponent("\(owner).json")
        if let data = try? Data(contentsOf: file) {
            if let read = try? JSONDecoder().decode(Contents.self, from: data) { c = read } else {
                // Never write over something that could not be understood.
                try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("roto-\(nowMs())"))
                c = Contents()
            }
        } else { c = Contents() }
        version = c.uploads.values.map(\.version).max() ?? 0
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(c) else { return }
        try? data.write(to: file, options: .atomic)
    }

    // MARK: Position

    public func position(_ bookId: String) -> Position? { c.positions[bookId]?.position }
    public func isDirty(_ bookId: String) -> Bool { c.positions[bookId]?.dirty ?? false }
    /// Progress this device has not sent yet: more recent than anything the server says.
    public func unsentProgress() -> [String: Double] { c.positions.filter(\.value.dirty).mapValues(\.position.progress) }

    @discardableResult
    public func save(_ bookId: String, location: String, progress: Double, finished: Bool = false, at now: Int64 = nowMs()) -> Position {
        // Strictly increasing, so "which save did the server confirm" is never ambiguous.
        let p = Position(location: location, progress: min(1, max(0, progress)), updatedAt: max(now, (c.positions[bookId]?.position.updatedAt ?? 0) + 1), finished: finished)
        c.positions[bookId] = Entry(position: p, dirty: true)
        save()
        return p
    }
    func adopt(_ bookId: String, _ p: Position) { c.positions[bookId] = Entry(position: p, dirty: false); save() }
    func dirty() -> [(String, Position)] { c.positions.filter(\.value.dirty).map { ($0.key, $0.value.position) } }
    /// Only if nothing newer was saved while the upload was in flight.
    func markSynced(_ bookId: String, _ updatedAt: Int64) {
        guard c.positions[bookId]?.position.updatedAt == updatedAt else { return }
        c.positions[bookId]?.dirty = false
        save()
    }
    /// The server had something newer than `sent`. Adopts it unless the reader has moved on meanwhile.
    func lost(_ bookId: String, sent: Position, to server: Position) {
        guard c.positions[bookId]?.position.updatedAt == sent.updatedAt else { return }
        if server.location != sent.location { c.replaced[bookId] = sent }
        c.positions[bookId] = Entry(position: server, dirty: false)
        save()
    }
    func takeReplaced(_ bookId: String) -> Position? {
        guard let p = c.replaced.removeValue(forKey: bookId) else { return nil }
        save()
        return p
    }

    // MARK: Bookmarks and highlights

    public func marks(_ bookId: String) -> [Mark] {
        c.marks.values.filter { $0.bookId == bookId }.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
    }
    /// Every highlight on this device, the latest first.
    public func highlights() -> [Mark] { c.marks.values.filter { $0.color != nil }.sorted { $0.createdAt > $1.createdAt } }
    public func put(_ m: Mark) {
        version += 1
        c.marks[m.id] = m
        c.uploads[m.id] = Upload(mark: m, version: version)
        save()
    }
    public func remove(_ id: String) {
        c.marks[id] = nil
        c.uploads[id] = nil
        // Asked for even when the upload was still waiting: it may be on its way at this very moment.
        if !c.deletions.contains(id) { c.deletions.append(id) }
        save()
    }
    func merge(_ bookId: String, remote: [Mark]) {
        let onServer = Set(remote.map(\.id))
        for m in marks(bookId) where !onServer.contains(m.id) && c.uploads[m.id] == nil { c.marks[m.id] = nil }
        for var m in remote where c.uploads[m.id] == nil && !c.deletions.contains(m.id) {
            // A server from before highlights existed answers without their colour and text: keep ours.
            if m.color == nil, let mine = c.marks[m.id], mine.color != nil { m.color = mine.color; m.text = mine.text; m.note = mine.note }
            c.marks[m.id] = m
        }
        save()
    }
    func uploads() -> [(Mark, Int64)] { c.uploads.values.sorted { $0.version < $1.version }.map { ($0.mark, $0.version) } }
    func uploaded(_ id: String, _ version: Int64) { if c.uploads[id]?.version == version { c.uploads[id] = nil; save() } }
    func deletions() -> [String] { c.deletions }
    func deleted(_ id: String) { c.deletions.removeAll { $0 == id }; save() }

    // MARK: Reading time

    public func add(_ s: ReadingSession) { c.sessions.append(s); c.days = (c.days ?? [:]).merging([s.day: s.seconds], uniquingKeysWith: +); save() }
    public func seconds(on day: String) -> Int { c.days?[day] ?? 0 }
    func sessions() -> [ReadingSession] { c.sessions }
    func sent(_ ids: Set<String>) { c.sessions.removeAll { ids.contains($0.id) }; save() }
}
