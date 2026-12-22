import Foundation

/// What the readers do with the words of a page.
public enum Passage {
    public struct Mention: Equatable, Sendable { public let before: String, match: String, after: String }

    private static func plain(_ s: some StringProtocol) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    private static func partOfWord(_ c: Character?) -> Bool { c.map { $0.isLetter || $0.isNumber } ?? false }

    /// Not a piece of a longer word.
    public static func isWhole(before: String, after: String) -> Bool { !partOfWord(before.last) && !partOfWord(after.first) }

    /// Every time a name appears, in order, whatever its accents and capitals.
    public static func mentions(of name: String, in text: String) -> [Mention] {
        let name = plain(name), text = plain(text)
        guard !name.isEmpty else { return [] }
        var out: [Mention] = [], from = text.startIndex
        while from < text.endIndex, let r = text.range(of: name, options: [.caseInsensitive, .diacriticInsensitive], range: from..<text.endIndex), !r.isEmpty {
            let previous = r.lowerBound > text.startIndex ? text[text.index(before: r.lowerBound)] : nil
            let next = r.upperBound < text.endIndex ? text[r.upperBound] : nil
            if !partOfWord(previous), !partOfWord(next) { out.append(Mention(before: String(text[..<r.lowerBound].suffix(80)), match: String(text[r]), after: String(text[r.upperBound...].prefix(80)))) }
            from = r.upperBound
        }
        return out
    }

    private static let short: Set<String> = ["sr", "sra", "srta", "dr", "dra", "d", "dña", "ud", "uds", "vd", "st", "mr", "mrs", "ms", "prof", "pág", "núm", "cap", "etc"]
    /// Whether a sentence ends at the character `i`.
    private static func ends(_ s: [Character], _ i: Int) -> Bool {
        guard ".!?…".contains(s[i]) else { return false }
        if i + 1 < s.count {
            let n = s[i + 1]
            // Glued to what follows: a figure or an address, unless a new sentence clearly begins.
            if !n.isWhitespace, !n.isUppercase, !"¿¡—«»”\")’".contains(n) { return false }
        }
        guard s[i] == "." else { return true }
        var word = "", j = i - 1
        while j >= 0, s[j].isLetter { word.insert(s[j], at: word.startIndex); j -= 1 }
        return !(short.contains(word.lowercased()) || (word.count == 1 && word.first!.isUppercase))
    }

    /// The sentence that a word is in, from the text around it.
    public static func sentence(before: String, _ word: String, after: String) -> String {
        var head = Array(before), tail = Array(after)
        // The one before is judged with the word behind it, or its last full stop would look like the end of everything.
        let all = head + Array(word)
        var i = head.count - 1
        while i >= 0 { if ends(all, i) { head.removeFirst(i + 1); break }; i -= 1 }
        for k in tail.indices where ends(tail, k) {
            var end = k + 1
            while end < tail.count, "»”\")".contains(tail[end]) { end += 1 }
            tail.removeSubrange(end...)
            break
        }
        while let f = head.first, "»”\")".contains(f) || f.isWhitespace { head.removeFirst() }
        return plain(String(head.suffix(180)) + word.prefix(60) + String(tail.prefix(180)))
    }

    /// To paste elsewhere, saying where it comes from.
    public static func quote(_ text: String, title: String, authors: [String]) -> String { "«\(text)»\n" + ([title] + authors).joined(separator: ", ") }

    /// The text of a PDF comes cut in lines, and its words with a dash.
    public static func joined(_ text: String) -> String {
        plain(text.replacingOccurrences(of: "(?<=\\p{Ll})-[ \\t]*\\n\\s*(?=\\p{Ll})", with: "", options: .regularExpression)
            .replacingOccurrences(of: "-[ \\t]*\\n\\s*(?=\\p{Lu})", with: "-", options: .regularExpression))
    }

    /// As they come in the book, not as they were made.
    public static func inOrder(_ marks: [Mark]) -> [Mark] {
        func place(_ m: Mark) -> (Double, Double)? {
            if let n = Int(m.location) { return (Double(n), -1) }
            guard m.location.hasPrefix("{"), let o = (try? JSONSerialization.jsonObject(with: Data(m.location.utf8))) as? [String: Any] else { return nil }
            if let p = o["page"] as? Double { return (p, o["start"] as? Double ?? 0) }
            return ((o["locations"] as? [String: Any])?["totalProgression"] as? Double).map { ($0, 0) }
        }
        let far = (Double.infinity, 0.0)
        let all = marks.enumerated().map { (n: $0.offset, mark: $0.element, at: place($0.element) ?? far) }
        return all.sorted { $0.at != $1.at ? $0.at < $1.at : ($0.mark.createdAt, $0.n) < ($1.mark.createdAt, $1.n) }.map(\.mark)
    }
}

/// Says when it is time to rest the eyes. Asked every minute while the book is in front.
public struct RestClock: Sendable {
    private var since: Double?
    private var last = 0.0
    public init() {}
    /// `at` in seconds. With 0 minutes, never.
    public mutating func tick(minutes: Int, at t: Double) -> Bool {
        defer { last = t }
        guard minutes > 0 else { since = nil; return false }
        guard let s = since, t - last < 300, t >= last else { since = t; return false }
        guard t - s >= Double(minutes) * 60 else { return false }
        since = t
        return true
    }
}
