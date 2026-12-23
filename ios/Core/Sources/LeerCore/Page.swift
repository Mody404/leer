import Foundation

// What the readers work out about the page, without needing a screen.

/// Taps on the page. A tap at a side turns it at once, never waiting to see whether another one comes. Two taps on their own
/// bring up the bars and put the page back; when more follow, they were someone leafing through, and every one counts.
public struct TapRun {
    public struct Rules: Equatable, Sendable {
        /// How much of the width each side takes.
        public var side: Double
        public var turnsPages: Bool
        /// Either side goes forward.
        public var oneHand: Bool
        public var rightToLeft: Bool
        /// Two taps bring up the bars.
        public var doubleTap: Bool
        public init(side: Double = 0.3, turnsPages: Bool = true, oneHand: Bool = false, rightToLeft: Bool = false, doubleTap: Bool = true) {
            self.side = side; self.turnsPages = turnsPages; self.oneHand = oneHand; self.rightToLeft = rightToLeft; self.doubleTap = doubleTap
        }
    }
    public struct Outcome: Equatable, Sendable {
        /// Pages to move: to the right if positive, to the left if negative.
        public var turn: Int
        /// nil leaves the bars as they are.
        public var bars: Bool?
        public init(turn: Int = 0, bars: Bool? = nil) { self.turn = turn; self.bars = bars }
    }
    private struct Tap { var at: Double, x: Double, y: Double, turn: Int }
    static let pair = 0.33, run = 0.6
    private var last: Tap?
    /// The last tap already came right behind another.
    private var running = false
    /// Two taps whose turns were taken back.
    private var undone: Tap?
    public init() {}

    private func near(_ t: Tap, _ x: Double, _ y: Double) -> Bool { abs(t.x - x) < 44 && abs(t.y - y) < 44 }

    public mutating func tap(at t: Double, x: Double, y: Double, width: Double, barsShown: Bool, rules: Rules) -> Outcome {
        let before = last, taken = undone
        undone = nil
        if let u = taken, t - u.at < Self.run, near(u, x, y) {
            last = Tap(at: t, x: x, y: y, turn: u.turn)
            running = true
            return Outcome(turn: 3 * u.turn, bars: false)
        }
        if rules.doubleTap, !running, let l = before, t - l.at < Self.pair, near(l, x, y) {
            last = nil
            if l.turn != 0 { undone = Tap(at: t, x: x, y: y, turn: l.turn) }
            return Outcome(turn: -l.turn, bars: true)
        }
        var turn = 0
        if !barsShown, rules.turnsPages {
            if x < width * rules.side { turn = -1 } else if x > width * (1 - rules.side) { turn = 1 }
            if turn != 0, rules.oneHand { turn = rules.rightToLeft ? -1 : 1 }
        }
        running = turn != 0 && before.map { $0.turn == turn && t - $0.at < Self.run } ?? false
        last = Tap(at: t, x: x, y: y, turn: turn)
        return turn != 0 ? Outcome(turn: turn) : Outcome(bars: !barsShown)
    }
}

/// The places left behind by jumping around a book, the latest at the end.
public struct Trail: Equatable, Sendable {
    public struct Stop: Identifiable, Equatable, Sendable { public let id: Int; public let location: String; public let label: String }
    public private(set) var stops: [Stop] = []
    private let limit: Int
    private var count = 0
    public init(limit: Int = 20) { self.limit = limit }

    public mutating func leave(_ location: String, label: String) {
        if stops.last?.location == location { stops.removeLast() }
        count += 1
        stops.append(Stop(id: count, location: location, label: label))
        if stops.count > limit { stops.removeFirst(stops.count - limit) }
    }
    public mutating func back() -> Stop? { stops.popLast() }
    /// Goes back several steps at once. The ones in between are forgotten.
    public mutating func back(to id: Int) -> Stop? {
        guard let i = stops.firstIndex(where: { $0.id == id }) else { return nil }
        let stop = stops[i]
        stops.removeSubrange(i...)
        return stop
    }
}

/// Where each chapter begins, from 0 to 1 of the whole book.
public struct ChapterList: Equatable, Sendable {
    public struct Item: Equatable, Sendable { public let title: String; public let start: Double }
    public let items: [Item]
    private static let same = 0.00001

    /// Of several that begin at the same spot, the last one stays: the chapter, rather than the part it opens.
    public init(_ entries: [(title: String, start: Double)]) {
        var out: [Item] = []
        for (_, e) in entries.enumerated().sorted(by: { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }) {
            if let l = out.last, e.start - l.start < Self.same { out.removeLast() }
            out.append(Item(title: e.title, start: e.start))
        }
        items = out
    }
    /// They are in order, so it is looked for by halves: this is asked with every page, and for every line of the contents.
    public func index(at p: Double) -> Int? {
        var low = 0, high = items.count
        while low < high { let m = (low + high) / 2; if items[m].start <= p + Self.same { low = m + 1 } else { high = m } }
        return low > 0 ? low - 1 : nil
    }
    public func end(of i: Int) -> Double { i + 1 < items.count ? items[i + 1].start : 1 }
    public func next(after p: Double) -> Item? {
        let i = index(at: p).map { $0 + 1 } ?? 0
        return i < items.count ? items[i] : nil
    }
    /// The start of this chapter, or the one before when it has barely begun.
    public func previous(before p: Double, slack: Double) -> Item? {
        guard let i = index(at: p) else { return nil }
        if p - items[i].start > slack { return items[i] }
        return i > 0 ? items[i - 1] : nil
    }

    /// How far into a page of HTML, by its text, an anchor is.
    public static func offset(of id: String, in html: String) -> Double? { offsets(of: [id], in: html)[id] }

    /// The same for many at once, going through the page a single time. Those that are not there are left out.
    public static func offsets(of ids: Set<String>, in html: String) -> [String: Double] {
        guard !ids.isEmpty else { return [:] }
        var found: [String: Int] = [:], letters = 0
        let body = html.range(of: "<body", options: .caseInsensitive).map { html.utf8.distance(from: html.startIndex, to: $0.lowerBound) } ?? 0
        var html = html
        html.withUTF8 { b in
            var i = 0
            while i < b.count {
                guard b[i] == 60 else { if i >= body, b[i] != 62 { letters += 1 }; i += 1; continue }
                var end = i + 1
                while end < b.count, b[end] != 62 { end += 1 }
                if end < b.count { for name in Self.names(b, i + 1, end) where found[name] == nil && ids.contains(name) { found[name] = letters } }
                i = end + 1
            }
        }
        return found.mapValues { letters == 0 ? 0 : Double($0) / Double(letters) }
    }
    /// What the `id` and the `name` of a tag say.
    private static func names(_ b: UnsafeBufferPointer<UInt8>, _ from: Int, _ to: Int) -> [String] {
        func blank(_ c: UInt8) -> Bool { c == 32 || (9...13).contains(c) }
        func low(_ i: Int) -> UInt8 { b[i] | 32 }
        var out: [String] = [], i = from
        while i + 4 < to {
            guard blank(b[i]) else { i += 1; continue }
            i += 1
            var j = i
            if low(j) == 105, low(j + 1) == 100 { j += 2 } else if j + 4 <= to, low(j) == 110, low(j + 1) == 97, low(j + 2) == 109, low(j + 3) == 101 { j += 4 } else { continue }
            while j < to, blank(b[j]) { j += 1 }
            guard j < to, b[j] == 61 else { continue }
            j += 1
            while j < to, blank(b[j]) { j += 1 }
            guard j < to, b[j] == 34 || b[j] == 39 else { continue }
            let quote = b[j]
            var end = j + 1
            while end < to, b[end] != quote { end += 1 }
            guard end < to else { return out }
            out.append(String(decoding: b[(j + 1)..<end], as: UTF8.self))
            i = end
        }
        return out
    }
}

/// Measures how fast someone reads, from the pages turned at a believable speed.
public struct PaceMeter: Sendable {
    /// Until enough is known: a position is about 1024 characters, most of a minute.
    public static let usual = 51.0
    static let believable = 12.0...240.0
    static let step = 6.0, batch = 5.0
    private var last: (position: Double, at: Int64)?
    private var positions = 0.0, seconds = 0.0
    public init() {}

    /// The reader is at this position. Now and then, returns what has been read since the last time.
    public mutating func reach(_ position: Double, at t: Int64 = nowMs()) -> (positions: Double, seconds: Double)? {
        if let l = last {
            let read = position - l.position, took = Double(t - l.at) / 1000
            if read > 0, read <= Self.step, Self.believable.contains(took / read) { positions += read; seconds += took }
        }
        last = (position, t)
        return positions >= Self.batch - 0.0001 ? flush() : nil
    }
    /// What comes next is not reading straight on: a jump, a while in the menus, or the book being read aloud.
    public mutating func pause() { last = nil }
    public mutating func flush() -> (positions: Double, seconds: Double)? {
        guard positions > 0 else { return nil }
        defer { positions = 0; seconds = 0 }
        return (positions, seconds)
    }
    /// When that much would be read, going on without a stop. nil while the pace is not known, or when it is too far off to mean anything.
    public static func end(positions: Double, secondsPerPosition: Double?, from now: Date = Date()) -> Date? {
        guard let s = secondsPerPosition, positions > 0 else { return nil }
        let left = positions * s
        return left.isFinite && left < 6 * 3600 ? now.addingTimeInterval(left) : nil
    }
    public static func minutes(positions: Double, secondsPerPosition: Double?) -> Int {
        Int((max(0, positions) * (secondsPerPosition ?? usual) / 60 - 0.0001).rounded(.up))
    }
}

/// Less blue in the colours, for the night.
public enum Warmth {
    /// From 0, as it was, to 1, by candlelight.
    public static func tint(_ rgb: Int, _ amount: Double) -> Int {
        let a = min(1, max(0, amount))
        let r = rgb >> 16 & 255, g = Double(rgb >> 8 & 255) * (1 - 0.24 * a), b = Double(rgb & 255) * (1 - 0.58 * a)
        return r << 16 | Int(g.rounded()) << 8 | Int(b.rounded())
    }
    /// Minutes since midnight. The night may go past it.
    public static func isNight(_ minute: Int, from: Int, to: Int) -> Bool { from <= to ? (from..<to).contains(minute) : minute >= from || minute < to }
}

/// Time spent on one book on this device. Told only when the whole book was read here.
public struct BookClock: Codable, Equatable, Sendable {
    private var seconds = 0, upTo = 0.0, whole = true
    public init() {}
    /// A finished book opened again near its beginning is a new reading, with a time of its own.
    public mutating func open(at progress: Double, finished: Bool = false) {
        if finished, upTo > 0.9, progress < 0.1 { self = BookClock() }
        if progress > upTo + 0.03 { whole = false }
    }
    public mutating func add(_ s: Int, upTo p: Double) { seconds += s; upTo = max(upTo, p) }
    public var total: Int? { whole && seconds > 0 ? seconds : nil }
}

/// The white around the pages of a PDF, and how much of it can go without cutting anything.
public struct PageMargins: Codable, Equatable, Sendable {
    /// Each as a part of the page's width or height.
    public struct Edges: Codable, Equatable, Sendable {
        public var left, top, right, bottom: Double
        public init(left: Double, top: Double, right: Double, bottom: Double) { self.left = left; self.top = top; self.right = right; self.bottom = bottom }
        var isWhole: Bool { max(left, top, right, bottom) < 0.03 }
        func least(_ e: Edges) -> Edges { Edges(left: min(left, e.left), top: min(top, e.top), right: min(right, e.right), bottom: min(bottom, e.bottom)) }
    }
    static let air = 0.012
    /// Odd and even pages are bound on opposite sides.
    private var odd: Edges?, even: Edges?
    /// Covers and pictures that fill the page.
    private var whole: Set<Int> = []

    /// nil is a blank page.
    public init(pages: [Edges?]) {
        for (i, e) in pages.enumerated() {
            guard let e else { continue }
            if e.isWhole { whole.insert(i + 1); continue }
            if i % 2 == 0 { odd = odd?.least(e) ?? e } else { even = even?.least(e) ?? e }
        }
    }
    /// What to take off a page, counting from 1. The same for all alike, so the text stays put from one to the next.
    public func trim(page n: Int) -> Edges? {
        guard !whole.contains(n), let e = n % 2 == 1 ? odd : even else { return nil }
        let t = Edges(left: max(0, e.left - Self.air), top: max(0, e.top - Self.air), right: max(0, e.right - Self.air), bottom: max(0, e.bottom - Self.air))
        return t.left + t.right > 0.7 || t.top + t.bottom > 0.7 ? nil : t
    }
    /// `pixels` in greys, row by row from the top. nil if there is nothing on the page.
    public static func edges(pixels: [UInt8], width: Int, height: Int, white: UInt8 = 236) -> Edges? {
        guard width > 0, height > 0, pixels.count >= width * height else { return nil }
        var left = width, right = -1, top = height, bottom = -1
        for y in 0..<height {
            for x in 0..<width where pixels[y * width + x] < white {
                left = min(left, x); right = max(right, x); top = min(top, y); bottom = y
            }
        }
        guard right >= 0 else { return nil }
        let w = Double(width), h = Double(height)
        return Edges(left: Double(left) / w, top: Double(top) / h, right: Double(width - 1 - right) / w, bottom: Double(height - 1 - bottom) / h)
    }
}

/// What to open when a book is finished.
public enum FollowUp {
    /// The next in its series; failing that, another by the same author. `books` asks the library.
    public static func find(after book: Book, books: @Sendable (Query, Int) async throws -> BookPage) async -> Suggestion? {
        func fresh(_ b: Book) -> Bool { b.id != book.id && b.title.lowercased() != book.title.lowercased() }
        if let s = book.series, !s.isEmpty {
            let others = ((try? await Series.load(s, books: books)) ?? []).filter(fresh), name = Series(s).name
            if let next = Series.next(after: book, in: others + [book]) { return Suggestion(book: next, reason: tr("Sigue la serie \(name)")) }
            if let earlier = others.first(where: { $0.finished != true && ($0.progress ?? 0) == 0 }) { return Suggestion(book: earlier, reason: tr("De la serie \(name)")) }
        }
        if let a = book.authors.first, !a.isEmpty {
            var q = Query(author: a); q.status = .notStarted
            if let next = (try? await books(q, 0))?.items.first(where: fresh) { return Suggestion(book: next, reason: tr("También de \(a)")) }
        }
        return nil
    }
}

/// When the finger was really lifted. A page busy turning tells of a tap late, and two in a row would seem far apart. Or it never tells.
public struct TapClock {
    private typealias Lift = (at: Double, x: Double, y: Double)
    private var lifts: [Lift] = []
    /// Counted without waiting for the page, which may still tell of them.
    private var claimed: [Lift] = []
    public init() {}
    public mutating func lifted(at t: Double, x: Double, y: Double) {
        lifts.append((t, x, y))
        if lifts.count > 8 { lifts.removeFirst() }
    }
    private static func first(_ list: [Lift], _ x: Double, _ y: Double) -> Int? { list.firstIndex { abs($0.x - x) < 24 && abs($0.y - y) < 24 } }
    /// The time of the tap told of now: the first lift there that has not been told of yet. None if it was counted already.
    public mutating func time(x: Double, y: Double, now: Double) -> Double? {
        lifts.removeAll { now - $0.at > 2 }; claimed.removeAll { now - $0.at > 1.2 }
        if let c = Self.first(claimed, x, y) { claimed.removeSubrange(...c); return nil }
        guard let i = Self.first(lifts, x, y) else { return now }
        let t = lifts[i].at
        lifts.removeSubrange(...i)
        return min(t, now)
    }
    /// Counts a lift the page has said nothing of, if it came right behind a tap that turned the page.
    public mutating func claim(at t: Double, after turned: Double?) -> Bool {
        guard let turned, t > turned, t - turned < TapRun.pair, let i = lifts.firstIndex(where: { $0.at == t }) else { return false }
        claimed.append(lifts[i])
        lifts.removeSubrange(...i)
        return true
    }
}
