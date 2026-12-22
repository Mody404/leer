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

    private static let volume = try! NSRegularExpression(pattern: #"^(.*?\p{L}.*?)[\s,.:;(\-–]*(?:[\s,(](?:libro|book|volumen|vol\.?|tomo|parte|n\.?[ºo°]|núm\.?)\s*|\s+|\s*#\s*)#?(\d{1,2}(?:[.,]\d)?)(?:\s*[-–/]\s*\d{1,2})?\)?$"#, options: .caseInsensitive)
    private static let roman = ["II": 2.0, "III": 3, "IV": 4, "VI": 6, "VII": 7, "VIII": 8, "IX": 9]
    /// "Faros, libro 2" → "Faros", 2
    static func split(_ text: String) -> (String, Double?) {
        let t = text.trimmingCharacters(in: .whitespaces)
        if let m = volume.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let a = Range(m.range(at: 1), in: t), let b = Range(m.range(at: 2), in: t) {
            return (String(t[a]).trimmingCharacters(in: CharacterSet(charactersIn: " ,.:;(-–#")), Double(t[b].replacingOccurrences(of: ",", with: ".")))
        }
        if let i = t.lastIndex(of: " "), let n = roman[String(t[t.index(after: i)...])] { return (String(t[..<i]).trimmingCharacters(in: .whitespaces), n) }
        return (t, nil)
    }
}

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
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    struct Key {
        /// Without the subtitle.
        let main: String
        let full: String
        let people: Set<Substring>
        let volume: Double?
        init(_ b: Book) {
            let t = b.title.replacingOccurrences(of: #"(\s*[(\[](\d+|[^)\]]*(edition|edición|copia|epub|pdf|retail|c\.\d)[^)\]]*)[)\]])+\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            full = Titles.fold(t.isEmpty ? b.title : t)
            let head = Titles.fold(t.range(of: #"\s*[:(]|\s+[-–—]\s+"#, options: .regularExpression).map { String(t[..<$0.lowerBound]) } ?? t)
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
