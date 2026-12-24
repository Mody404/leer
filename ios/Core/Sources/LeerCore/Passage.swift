import Foundation

/// What the readers do with the words of a page.
public enum Passage {
    public struct Mention: Equatable, Sendable { public let before: String, match: String, after: String }

    private static func plain(_ s: some StringProtocol) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    private static func partOfWord(_ c: Character?) -> Bool { c.map { $0.isLetter || $0.isNumber } ?? false }

    /// Not a piece of a longer word.
    public static func isWhole(before: String, after: String) -> Bool { !partOfWord(before.last) && !partOfWord(after.first) }

    /// Every time a name appears, in order, whatever its accents and capitals.
    public static func mentions(of name: String, in text: String) -> [Mention] { every(name, in: plain(text), whole: true) }
    /// Where a page of a PDF says something. Its lines are cut anywhere, and what is looked for may go on in the next one.
    public static func found(_ query: String, inPDF text: String) -> [Mention] { every(query, in: joined(text), whole: false) }

    private static func every(_ name: String, in text: String, whole: Bool) -> [Mention] {
        let name = plain(name)
        guard !name.isEmpty else { return [] }
        var out: [Mention] = [], from = text.startIndex
        while from < text.endIndex, let r = text.range(of: name, options: [.caseInsensitive, .diacriticInsensitive], range: from..<text.endIndex), !r.isEmpty {
            let previous = r.lowerBound > text.startIndex ? text[text.index(before: r.lowerBound)] : nil
            let next = r.upperBound < text.endIndex ? text[r.upperBound] : nil
            if !whole || (!partOfWord(previous) && !partOfWord(next)) { out.append(Mention(before: String(text[..<r.lowerBound].suffix(80)), match: String(text[r]), after: String(text[r.upperBound...].prefix(80)))) }
            from = r.upperBound
        }
        return out
    }

    private static let short: Set<String> = ["sr", "sra", "srta", "dr", "dra", "d", "dña", "ud", "uds", "vd", "st", "mr", "mrs", "ms", "prof", "pág", "núm", "cap", "etc"]
    /// Whether a sentence ends at the character `i`.
    private static func ends(_ s: [Character], _ i: Int) -> Bool {
        if "。！？".contains(s[i]) { return true }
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

    private static let closing = "»”\")’」』"
    /// Where each sentence ends, past the quotes that close with it.
    private static func stops(_ s: [Character]) -> [Int] {
        var out: [Int] = []
        for i in s.indices where ends(s, i) {
            var end = i + 1
            while end < s.count, closing.contains(s[end]) { end += 1 }
            if end > out.last ?? 0 { out.append(end) }
        }
        return out
    }
    private static func sentences(_ paragraph: String) -> [String] {
        let s = Array(paragraph)
        var out: [String] = [], from = 0
        for end in stops(s) + [s.count] where end > from { out.append(plain(String(s[from..<end]))); from = end }
        return out.filter { !$0.isEmpty }
    }

    /// The end of what was read before a page, to remember where the story was: whole sentences, with their paragraphs a line each.
    /// `page` is what the page itself says. The sentence that runs on into it is finished with it, and nothing beyond is ever used.
    public static func lastRead(before: String, page: String, limit: Int = 1400) -> String {
        var done = before.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var cut: String?
        if let last = done.popLast(), !plain(last).isEmpty {
            let next = page.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init), rest = next.first ?? ""
            let all = Array(last + rest), read = Array(last).lastIndex { !$0.isWhitespace }.map { $0 + 1 } ?? 0, ends = stops(all)
            if let end = ends.first(where: { $0 >= read }) { done.append(String(all[..<end])) }
            else if next.count > 1 { done.append(last + rest) }
            else if let end = ends.last { done.append(String(all[..<end])) }
            else { cut = plain(last) }
        }
        done = done.map { plain($0) }.filter { !$0.isEmpty }
        if done.isEmpty { return cut.map { tail($0, limit) + "…" } ?? "" }

        var out: [String] = [], room = limit
        for p in done.reversed() {
            if p.count <= room { out.insert(p, at: 0); room -= p.count + 1; continue }
            var some: [String] = []
            for s in sentences(p).reversed() { if s.count > room { break }; some.insert(s, at: 0); room -= s.count + 1 }
            if !some.isEmpty { out.insert(some.joined(separator: " "), at: 0) } else if out.isEmpty { out = [tail(sentences(p).last ?? p, limit)] }
            break
        }
        return out.joined(separator: "\n")
    }
    /// The end of something too long, from the beginning of a word.
    private static func tail(_ s: String, _ limit: Int) -> String {
        guard s.count > limit else { return s }
        let end = s.suffix(limit)
        return "… " + (end.firstIndex(of: " ").map { String(end[end.index(after: $0)...]) } ?? String(end))
    }

    private static let named: [String: String] = [
        "nbsp": " ", "hellip": "…", "mdash": "—", "ndash": "–", "laquo": "«", "raquo": "»", "ldquo": "“", "rdquo": "”", "lsquo": "‘", "rsquo": "’", "iexcl": "¡", "iquest": "¿", "shy": "", "middot": "·", "deg": "°",
        "ordf": "ª", "ordm": "º", "aacute": "á", "eacute": "é", "iacute": "í", "oacute": "ó", "uacute": "ú", "agrave": "à", "egrave": "è", "igrave": "ì", "ograve": "ò", "ugrave": "ù", "acirc": "â", "ecirc": "ê", "icirc": "î", "ocirc": "ô", "ucirc": "û",
        "auml": "ä", "euml": "ë", "iuml": "ï", "ouml": "ö", "uuml": "ü", "atilde": "ã", "otilde": "õ", "ntilde": "ñ", "ccedil": "ç", "szlig": "ß", "oelig": "œ", "aelig": "æ",
        "Aacute": "Á", "Eacute": "É", "Iacute": "Í", "Oacute": "Ó", "Uacute": "Ú", "Agrave": "À", "Egrave": "È", "Ntilde": "Ñ", "Ccedil": "Ç", "Auml": "Ä", "Ouml": "Ö", "Uuml": "Ü",
    ]
    /// What a file of a book says, a line for each paragraph.
    public static func plainText(html: String) -> String {
        let html = html.replacingOccurrences(of: "<head[\\s>][\\s\\S]*?</head>", with: "", options: [.regularExpression, .caseInsensitive])
        var out = "", rest = html[...]
        while let at = rest.firstIndex(of: "&") {
            out += rest[..<at]
            rest = rest[at...]
            guard let end = rest.prefix(12).firstIndex(of: ";") else { out += "&"; rest = rest.dropFirst(); continue }
            let name = String(rest[rest.index(after: at)..<end]), known: String?
            if name.hasPrefix("#") {
                let n = name.dropFirst().lowercased(), code = n.hasPrefix("x") ? UInt32(n.dropFirst(), radix: 16) : UInt32(n)
                // Those that mean something to HTML are left for the end.
                known = code == 38 ? "&amp;" : code == 60 ? "&lt;" : code == 62 ? "&gt;" : code.flatMap { $0 > 31 ? Unicode.Scalar($0) : nil }.map { String(Character($0)) }
            } else { known = named[name] }
            out += known ?? String(rest[...end])
            rest = rest[rest.index(after: end)...]
        }
        return Note.text(out + rest)
    }

    /// The text of some pages of a PDF and of the one after them, with its paragraphs guessed from how long the lines are, and
    /// without the numbers and titles that are on every page. Together they read as one.
    public static func ofPDF(before: [String], page: String) -> (before: String, page: String) {
        var pages: [[String]] = (before + [page]).map { $0.split(whereSeparator: \.isNewline).map { plain($0) }.filter { !$0.isEmpty } }
        func name(_ s: String?) -> String { (s ?? "").filter(\.isLetter).lowercased() }
        func dropNumbers() {
            for i in pages.indices {
                if let l = pages[i].first, name(l).isEmpty, l.contains(where: \.isNumber), pages[i].count > 1 { pages[i].removeFirst() }
                if let l = pages[i].last, name(l).isEmpty, l.contains(where: \.isNumber), pages[i].count > 1 { pages[i].removeLast() }
            }
        }
        dropNumbers()
        let heads = pages.map { name($0.first) }, feet = pages.map { name($0.last) }
        for i in pages.indices where pages[i].count > 1 {
            if !heads[i].isEmpty, heads.filter({ $0 == heads[i] }).count > 1 { pages[i].removeFirst() }
            if !feet[i].isEmpty, pages[i].count > 1, feet.filter({ $0 == feet[i] }).count > 1 { pages[i].removeLast() }
        }
        dropNumbers()

        let widest = Double(pages.joined().map(\.count).max() ?? 0)
        var out = "", read = ""
        for (i, lines) in pages.enumerated() {
            if i == pages.count - 1, lines.isEmpty { read = out; out = "" }
            for (n, line) in lines.enumerated() {
                let speaks = line.first.map { "—–•".contains($0) } ?? false
                if out.hasSuffix("-"), let next = line.first {
                    // A word cut in two; the dash of a name stays.
                    if next.isLowercase, out.dropLast().last?.isLowercase == true { out.removeLast() }
                } else if !out.isEmpty, !out.hasSuffix("\n") { out += speaks ? "\n" : " " }
                if i == pages.count - 1, n == 0 { read = out; out = "" }
                out += line
                if let l = line.last, ".!?…:»”\"".contains(l), Double(line.count) < widest * 0.8 { out += "\n" }
            }
        }
        return (read, out)
    }

    /// To paste elsewhere, saying where it comes from.
    public static func quote(_ text: String, title: String, authors: [String]) -> String { "«\(text)»\n" + ([title] + authors).joined(separator: ", ") }

    /// The text of a PDF comes cut in lines, and its words with a dash.
    public static func joined(_ text: String) -> String {
        plain(text.replacingOccurrences(of: "(?<=\\p{Ll})-[ \\t]*\\n\\s*(?=\\p{Ll})", with: "", options: .regularExpression)
            .replacingOccurrences(of: "-[ \\t]*\\n\\s*(?=\\p{Lu})", with: "-", options: .regularExpression))
    }

    /// Those that have every one of these words, whatever their accents, and that colour.
    public static func found(_ marks: [Mark], _ words: String, color: HighlightColor? = nil) -> [Mark] {
        let words = words.split(whereSeparator: \.isWhitespace)
        return marks.filter { m in
            if let color, m.color != color { return false }
            let all = [m.text ?? "", m.note ?? "", m.label].joined(separator: "\n")
            return words.allSatisfy { all.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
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
