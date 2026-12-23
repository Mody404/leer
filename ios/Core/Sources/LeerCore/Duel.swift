import Foundation

/// Two books face to face: the one that is preferred stays, and another comes against it, until there are no more.
public struct Duel: Equatable, Sendable {
    public private(set) var left: Book
    /// None once it is over.
    public private(set) var right: Book?
    public private(set) var round = 1
    public let rounds: Int
    private var waiting: [Book]
    private var out: [Book] = []

    public init?(_ books: [Book]) {
        var seen = Set<String>()
        let all = books.filter { seen.insert($0.id).inserted }
        guard all.count > 1 else { return nil }
        left = all[0]; right = all[1]; waiting = Array(all.dropFirst(2)); rounds = all.count - 1
    }
    public var winner: Book? { right == nil ? left : nil }
    /// The best first, by how long each one held.
    public var ranking: [Book] { [left] + [right].compactMap { $0 } + out.reversed() }

    public mutating func choose(_ id: String) {
        guard let other = right, id == left.id || id == other.id else { return }
        let stays = id == left.id ? left : other
        out.append(id == left.id ? other : left)
        guard !waiting.isEmpty else { left = stays; right = nil; return }
        let next = waiting.removeFirst()
        if id == left.id { right = next } else { left = next }
        round += 1
    }
}

/// Books left halfway some time ago.
public enum Forgotten {
    public static func find(in books: [Book], now: Int64 = nowMs(), days: Int = 30) -> [Book] {
        let since = Double(now) - Double(days) * 86_400_000
        return books.filter { b in b.finished != true && (b.progress ?? 0) >= 0.01 && b.readAt.map { $0 <= since } ?? false }.sorted { ($0.progress ?? 0) > ($1.progress ?? 0) }
    }
}

/// What is read more than before, and what is read less, by the share of the time.
public struct TasteChange: Equatable, Sendable {
    public struct Move: Equatable, Identifiable, Sendable {
        public let name: String, before: Double, now: Double
        public var id: String { name }
    }
    public let growing: [Move], fading: [Move]

    /// None without an hour of reading on each side, or when it is all much the same.
    public init?(before: [[Recap.Amount]], now: [[Recap.Amount]]) {
        func shares(_ months: [[Recap.Amount]]) -> [String: Double]? {
            var sum: [String: Double] = [:]
            for a in months.joined() where Suggestions.isGenre(a.name) { sum[a.name, default: 0] += a.seconds }
            let all = sum.values.reduce(0, +)
            return all < 3600 ? nil : sum.mapValues { $0 / all }
        }
        guard let was = shares(before), let is_ = shares(now) else { return nil }
        var moves: [Move] = []
        for n in Set(was.keys).union(is_.keys).sorted() { moves.append(Move(name: n, before: was[n] ?? 0, now: is_[n] ?? 0)) }
        func most(_ sign: Double) -> [Move] { Array(moves.filter { ($0.now - $0.before) * sign >= 0.1 }.sorted { ($0.now - $0.before) * sign > ($1.now - $1.before) * sign }.prefix(3)) }
        growing = most(1); fading = most(-1)
        if growing.isEmpty && fading.isEmpty { return nil }
    }
}
