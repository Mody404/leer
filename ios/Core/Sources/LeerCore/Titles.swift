import Foundation

/// A series as the library names it. Most carry the volume in the name ("Inspectora Lottie Parker #14"), so no two books of
/// the same series have the same one: looking for the others takes the name without it.
public struct Series: Equatable, Sendable {
    public let name: String
    public let number: Double?
    /// The same for the same series, however it is written.
    let key: String

    public init(_ text: String) {
        let (rest, n) = Self.split(text)
        name = rest; number = n; key = Titles.fold(rest)
    }

    private static let volume = try! NSRegularExpression(pattern: #"^(.*?\p{L}.*?)[\s,.:;(\-–]*(?:[\s,(](?:libro|book|volumen|vol\.?|tomo|parte|n\.?[ºo°]|núm\.?)\s*|\s+|\s*#\s*)#?(\d{1,2}(?:[.,]\d)?)(?:\s*[-–/]\s*(\d{1,2}))?\)?$"#, options: .caseInsensitive)
    private static let roman = ["II": 2.0, "III": 3, "IV": 4, "VI": 6, "VII": 7, "VIII": 8, "IX": 9]
    /// "Faros, libro 2" → "Faros", 2
    static func split(_ text: String) -> (String, Double?) {
        let t = text.trimmingCharacters(in: .whitespaces)
        // Most have no number, and looking for one takes its time.
        guard t.utf8.contains(where: { (48...57).contains($0) || $0 == 73 || $0 == 86 || $0 == 88 }) else { return (t, nil) } // 0–9, I, V, X
        if let m = volume.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let a = Range(m.range(at: 1), in: t), let b = Range(m.range(at: 2), in: t) {
            return (String(t[a]).trimmingCharacters(in: CharacterSet(charactersIn: " ,.:;(-–#")), Double(t[b].replacingOccurrences(of: ",", with: ".")))
        }
        if let i = t.lastIndex(of: " "), let n = roman[String(t[t.index(after: i)...])] { return (String(t[..<i]).trimmingCharacters(in: .whitespaces), n) }
        return (t, nil)
    }
}

extension Series {
    /// The whole volumes a name covers: "Faros 1-3" has three.
    static func volumes(_ text: String) -> ClosedRange<Int>? {
        guard let from = split(text).1 else { return nil }
        let t = text.trimmingCharacters(in: .whitespaces)
        var to = from
        if let m = volume.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let r = Range(m.range(at: 3), in: t), let n = Double(t[r]) { to = max(from, n) }
        let a = Int(from.rounded(.up)), b = Int(to.rounded(.down))
        return a <= b ? a...b : nil
    }
    /// The volumes between those there are. The same rule as in the server: none when some book does not say which it is, or when hardly any of the series is here.
    public static func missing(in books: [Book]) -> [Int] {
        var have = Set<Int>(), loose = 0
        for b in books { if b.volume == nil { loose += 1 } else if let v = volumes(Series(b.series ?? "").number != nil ? b.series! : b.title) { have.formUnion(v) } }
        have = have.filter { $0 > 0 }
        guard have.count >= 2, let last = have.max() else { return [] }
        let gaps = (1..<last).filter { !have.contains($0) }
        return gaps.isEmpty || loose >= gaps.count || gaps.count > have.count + 2 ? [] : gaps
    }
}
/// A series with some of its books and not the ones in between.
public struct SeriesGap: Codable, Identifiable, Equatable, Sendable {
    public var name: String, authors: [String], have: [Int], missing: [Int], book: Book?
    public var id: String { name }
    public init(name: String, authors: [String], have: [Int], missing: [Int], book: Book?) { self.name = name; self.authors = authors; self.have = have; self.missing = missing; self.book = book }
    /// How each is asked for. The server knows it by this name when it arrives.
    public func request(_ n: Int) -> BookRequest { BookRequest(kind: .book, title: "\(name) \(n)", authors: authors) }
}
public struct SeriesGaps: Codable, Equatable, Sendable { public var page: Int, total: Int, items: [SeriesGap] }

extension Book {
    /// Which one of its series it is, when its name or its title says so.
    public var volume: Double? { series.flatMap { Series($0).number ?? Series.split(title).1 } }
}
extension Query {
    /// The books of a series, whichever way each one names it.
    public init(wholeSeries series: String) {
        let name = Series(series).name
        // By its words even when this name has no volume: those of the others may have one. Without a word to look for, the
        // server would answer with the whole library.
        if Titles.fold(name).isEmpty { self.init(series: series) } else { self.init(); text = name }
    }
}

/// Telling whether two files are the same book, and in what language a title is.
enum Titles {
    /// Without accents, capitals or signs.
    static func fold(_ s: String) -> String {
        // The plain ones, which are most of them, letter by letter: the system's way is ten times slower.
        if let quick = plain(s) { return quick }
        return s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
    private static func plain(_ s: String) -> String? {
        var out: [UInt8] = [], gap = false
        out.reserveCapacity(s.utf8.count)
        for c in s.utf8 {
            switch c {
            case 128...: return nil
            case 65...90, 97...122, 48...57:
                if gap, !out.isEmpty { out.append(32) }
                gap = false; out.append(c >= 65 && c <= 90 ? c + 32 : c)
            default: gap = true
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// By what a title is sorted, the same as in the server: without accents, capitals, or the signs it opens with.
    static func order(_ s: String) -> String {
        if s.utf8.allSatisfy({ $0 < 128 }) {
            let low = s.utf8.map { $0 >= 65 && $0 <= 90 ? $0 + 32 : $0 }
            let rest = low.drop { !(97...122).contains($0) && !(48...57).contains($0) }
            return String(decoding: rest.isEmpty ? low[...] : rest, as: UTF8.self)
        }
        func isMark(_ c: Unicode.Scalar) -> Bool { switch c.properties.generalCategory { case .nonspacingMark, .spacingMark, .enclosingMark: return true; default: return false } }
        func counts(_ c: Unicode.Scalar) -> Bool {
            switch c.properties.generalCategory { case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber, .otherNumber: return true; default: return false }
        }
        var bare = String.UnicodeScalarView()
        for c in s.decomposedStringWithCanonicalMapping.unicodeScalars where !isMark(c) { bare.append(c) }
        let low = String(bare).lowercased(), rest = low.unicodeScalars.drop { !counts($0) }
        return rest.isEmpty ? low : String(rest)
    }

    struct Key {
        /// Without the subtitle.
        let main: String
        let full: String
        let people: Set<Substring>
        let volume: Double?
        init(_ b: Book) {
            // Only those with something in brackets at the end have anything to take off, and only those with one of these signs a subtitle.
            let last = b.title.last { !$0.isWhitespace }
            let t = last != ")" && last != "]" ? b.title : b.title.replacingOccurrences(of: #"(\s*[(\[](\d+|[^)\]]*(edition|edición|copia|epub|pdf|retail|c\.\d)[^)\]]*)[)\]])+\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            full = Titles.fold(t.isEmpty ? b.title : t)
            let cut = t.contains { ":(-–—".contains($0) } ? t.range(of: #"\s*[:(]|\s+[-–—]\s+"#, options: .regularExpression) : nil
            let head = cut.map { Titles.fold(String(t[..<$0.lowerBound])) } ?? full
            main = head.count < 3 ? full : head
            people = Set(b.authors.flatMap { Titles.fold($0).split(separator: " ") }.filter { $0.count > 2 })
            volume = b.volume
        }
        func same(as o: Key) -> Bool {
            guard main == o.main, full == o.full || full == main || o.full == o.main else { return false }
            if let volume, let v = o.volume, volume != v { return false }
            return people.isEmpty || o.people.isEmpty || !people.isDisjoint(with: o.people)
        }
    }

    private static let words: [(String, Set<Substring>)] = [
        ("es", ["el", "la", "los", "las", "un", "una", "de", "del", "y", "en", "que", "con", "por", "para", "al", "su", "mi", "tu", "sin", "se", "lo", "es", "mas", "cuando", "donde", "como"]),
        ("en", ["the", "of", "and", "to", "in", "with", "for", "my", "his", "her", "you", "is", "from", "at", "on", "an", "your", "who", "how", "when"]),
        ("fr", ["le", "la", "les", "des", "du", "et", "une", "dans", "de", "au", "aux", "pour", "sur"]),
        ("it", ["il", "la", "gli", "di", "della", "del", "che", "nel", "una", "un", "e"]),
        ("pt", ["o", "os", "as", "do", "da", "dos", "das", "e", "um", "uma", "em", "de", "no", "na"]),
    ]
    /// nil when the title does not make it plain, or the book does not say.
    static func language(_ b: Book) -> String? {
        if let l = b.language, !l.isEmpty {
            let l = fold(l)
            return ["spa": "es", "spanish": "es", "espanol": "es", "castellano": "es", "eng": "en", "english": "en", "ingles": "en"][l] ?? String(l.prefix(2))
        }
        if b.title.lowercased().contains(where: { "ñ¿¡".contains($0) }) { return "es" }
        let title = fold(b.title).split(separator: " ")
        let found = words.map { l, w in (l, title.filter(w.contains).count) }.sorted { $0.1 > $1.1 }
        return found[0].1 > 0 && found[0].1 > found[1].1 ? found[0].0 : nil
    }
}
