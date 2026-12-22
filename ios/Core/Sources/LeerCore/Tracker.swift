import Foundation

/// Counts active reading time for one open book and cuts it into reading sessions.
public struct Tracker {
    static let idle: Int64 = 120_000 // a gap longer than this counts as this much, no more
    static let minSeconds = 10
    static let maxPiece: Int64 = 30 * 60_000

    let bookId: String
    let timeZone: TimeZone
    private var startedAt: Int64?
    private var last: Int64 = 0
    private var active: Int64 = 0
    private var paused = false
    private var from = 0.0, to = 0.0

    public init(bookId: String, timeZone: TimeZone = .autoupdatingCurrent) { self.bookId = bookId; self.timeZone = timeZone }

    /// The reader did something. Returns a session when one is long enough to be put away.
    public mutating func activity(_ progress: Double, at t: Int64 = nowMs()) -> ReadingSession? {
        let progress = progress.isNaN ? to : min(1, max(0, progress))
        if startedAt == nil { startedAt = t; from = progress } else if !paused { active += min(max(0, t - last), Self.idle) }
        paused = false; last = t; to = progress
        // Each day gets its own: reading past midnight counts for both.
        let midnight = active >= Int64(Self.minSeconds) * 1000 && startedAt.map { Day.of($0, timeZone) != Day.of(t, timeZone) } ?? false
        guard active >= Self.maxPiece || midnight else { return nil }
        let s = cut(t)
        startedAt = t; from = progress
        return s
    }

    /// The book was closed or the app is going away. Reading on starts a new session.
    public mutating func stop(at t: Int64 = nowMs()) -> ReadingSession? {
        if startedAt != nil, !paused { active += min(max(0, t - last), Self.idle) }
        return cut(t)
    }

    private mutating func cut(_ end: Int64) -> ReadingSession? {
        guard let start = startedAt else { return nil }
        let active = self.active, seconds = Int((Double(active) / 1000).rounded())
        startedAt = nil; self.active = 0
        guard seconds >= Self.minSeconds else { return nil }
        return ReadingSession(id: UUID().uuidString.lowercased(), bookId: bookId, day: Day.of(start, timeZone), startedAt: start,
                              endedAt: max(end, start + active), // the clock may have been set back meanwhile
                             
                              seconds: seconds, progressFrom: from, progressTo: to)
    }
}
