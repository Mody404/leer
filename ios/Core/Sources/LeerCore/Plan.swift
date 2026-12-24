import Foundation

/// To have a book finished by a day.
public struct Plan: Codable, Equatable, Sendable {
    /// "2027-01-05"; empty when it was taken off, so that the other devices hear of it.
    public var until: String
    public var since: String
    /// How far one was, from 0 to 1, when it was made.
    public var from: Double
    /// When it was made or changed: the latest counts.
    public var set: Double
    public init(until: String, since: String, from: Double, set: Double = Double(nowMs())) { self.until = until; self.since = since; self.from = from; self.set = set }

    static func both(_ mine: [String: Plan]?, _ theirs: [String: Plan]?) -> [String: Plan]? {
        guard let mine, !mine.isEmpty else { return theirs }
        // With the same moment, theirs: were each to keep its own, they would be correcting each other for ever.
        return mine.merging(theirs ?? [:]) { $1.set >= $0.set ? $1 : $0 }
    }
}

/// What a plan asks for today.
public struct Goal: Equatable, Sendable {
    /// How far to be at the end of today, from 0 to 1.
    public let upTo: Double
    public let met: Bool
    /// The day has gone by.
    public let late: Bool
    public let until: String

    public init?(_ p: Plan, progress: Double, today: String = Day.today()) {
        guard progress < 1, let all = Day.between(p.since, p.until), let gone = Day.between(p.since, today) else { return nil }
        let days = max(1, all + 1), day = min(days, max(1, gone + 1))
        until = p.until
        upTo = p.from + (1 - p.from) * Double(day) / Double(days)
        met = progress + 5e-4 >= upTo
        late = today > p.until
    }
}

extension Day {
    /// Days from one to another; nil when one of them is not a day.
    public static func between(_ a: String, _ b: String) -> Int? {
        guard let x = date(a), let y = date(b) else { return nil }
        return Int((y.timeIntervalSince(x) / 86_400).rounded())
    }
}
