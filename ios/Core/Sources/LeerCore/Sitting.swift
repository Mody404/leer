import Foundation

/// What was read from opening a book to closing it, to say so in a line.
public struct Sitting: Sendable {
    static let least = 120
    private var seconds = 0
    private var from: Double?, to = 0.0
    /// Went somewhere else in the book: from one end to the other is no longer what was read.
    public var jumped = false
    public init() {}
    public mutating func add(_ s: ReadingSession) {
        seconds += s.seconds
        if from == nil { from = s.progressFrom }
        to = s.progressTo
    }
    /// nil when it was only a look.
    public var words: String? {
        guard seconds >= Self.least else { return nil }
        let time = Format.duration(Double(seconds)), a = Format.percent(from ?? 0), b = Format.percent(to)
        return jumped || to <= from ?? 0 || a == b ? tr("Has leído \(time)") : tr("Has leído \(time), del \(a) al \(b)")
    }
}

/// Where someone wants to go, as they write it.
public enum Typed {
    private static func digits(_ s: some StringProtocol) -> String? {
        var out = ""
        for c in s { guard c.isNumber, let n = c.wholeNumberValue, n < 10 else { return nil }; out += String(n) }
        return out
    }
    /// "45", "45,5" or "45 %", from 0 to 1.
    public static func percent(_ typed: String) -> Double? {
        var s = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix("%") { s = String(s.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines) }
        let parts = s.split(omittingEmptySubsequences: false) { ",.٫".contains($0) }
        guard parts.count <= 2, let whole = digits(parts[0]), let rest = digits(parts.count > 1 ? parts[1] : ""), !whole.isEmpty,
              let n = Double(whole + "." + (rest.isEmpty ? "0" : rest)), n <= 100 else { return nil }
        return n / 100
    }
    public static func page(_ typed: String, of count: Int) -> Int? {
        guard let d = digits(typed.trimmingCharacters(in: .whitespacesAndNewlines)), let n = Int(d), n >= 1, n <= count else { return nil }
        return n
    }
}

/// Someone who opens a book after some days may not remember where it was.
public enum Comeback {
    static let days: Int64 = 3
    public static func isDue(_ p: Position?, now: Int64 = nowMs()) -> Bool {
        guard let p, !p.finished, p.progress > 0.01, p.updatedAt > 0 else { return false }
        return now - p.updatedAt >= days * 86_400_000
    }
}
