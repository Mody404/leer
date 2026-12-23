import Foundation

/// What is on this device and not yet on the server.
public struct Pending: Equatable, Sendable {
    public var places = 0, marks = 0, minutes = 0
    /// Lists, stars, words and the rest of what is one's own.
    public var own = false
    /// What is on disk cannot be read at the moment.
    public var locked = false
    public init() {}
    public var isEmpty: Bool { places == 0 && marks == 0 && minutes == 0 && !own }
}
extension Store {
    public func pending() -> Pending {
        var p = Pending()
        p.places = dirty().count; p.marks = uploads().count + deletions().count
        p.minutes = Int((Double(sessions().reduce(0) { $0 + $1.seconds }) / 60).rounded(.up))
        do { p.own = try toSend() != nil } catch { p.locked = true }
        return p
    }
}

/// What is told to whoever helps when something fails: names and values, one on each line.
public struct Diagnosis: Equatable, Sendable {
    public struct Line: Equatable, Sendable, Identifiable { public var name: String, value: String; public var id: String { name }; public init(_ name: String, _ value: String) { self.name = name; self.value = value } }
    public var lines: [Line]
    public init(_ lines: [Line]) { self.lines = lines }
    /// Never with what is private, wherever it may have got in: an error of the system may carry the address in its words.
    public func text(hiding secrets: [String]) -> String {
        var all = lines.map { "\($0.name): \($0.value)" }.joined(separator: "\n")
        // The longest first: one may be a part of another.
        for s in secrets.filter({ $0.count >= 3 }).sorted(by: { $0.count > $1.count }) { all = all.replacingOccurrences(of: s, with: "…", options: .caseInsensitive) }
        return all
    }
}
