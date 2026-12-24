import Foundation

/// The texts of the app. They are written in Spanish in the code, and that is also their name in the files of the other languages.
public enum Language {
    public static let known = ["es", "en", "de", "fr", "it", "pt", "ca"]
    private static let lock = NSLock()
    private static var words: [String: String] = [:]
    private static var chosen = "es"

    public static var code: String { lock.lock(); defer { lock.unlock() }; return chosen }
    public static var locale: Locale { Locale(identifier: code) }
    public static func set(_ code: String, words w: [String: String]) { lock.lock(); chosen = code; words = w; lock.unlock() }

    /// The first of the languages of the device that the app speaks; English for someone who speaks none of them.
    public static func best(_ preferred: [String]) -> String {
        for p in preferred { if let c = p.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init), known.contains(c) { return c } }
        return preferred.isEmpty ? "es" : "en"
    }
    static func find(_ key: String) -> String? { lock.lock(); defer { lock.unlock() }; return words[key] }

    /// The gaps of a text, each by its number: "{}" is the next one and "{2}" the second.
    static func pieces(_ s: String) -> [(text: String, gap: Int?)] {
        var out: [(String, Int?)] = [], text = "", next = 1, i = s.startIndex
        while i < s.endIndex {
            if s[i] == "{", let end = s[i...].firstIndex(of: "}") {
                let inside = s[s.index(after: i)..<end]
                if inside.isEmpty || Int(inside) != nil {
                    out.append((text, Int(inside) ?? next)); text = ""; next += 1; i = s.index(after: end); continue
                }
            }
            text.append(s[i]); i = s.index(after: i)
        }
        out.append((text, nil))
        return out
    }
    static func gaps(_ s: String) -> [Int] { pieces(s).compactMap(\.gap).sorted() }
}

/// A text with gaps, which remembers what goes in each.
public struct Phrase: ExpressibleByStringInterpolation {
    public struct StringInterpolation: StringInterpolationProtocol {
        var key = "", values: [String] = []
        public init(literalCapacity: Int, interpolationCount: Int) { key.reserveCapacity(literalCapacity + interpolationCount * 2) }
        public mutating func appendLiteral(_ s: String) { key += s }
        public mutating func appendInterpolation<T>(_ v: T) { key += "{}"; values.append(String(describing: v)) }
    }
    let key: String, values: [String]
    public init(stringLiteral s: String) { key = s; values = [] }
    public init(stringInterpolation i: StringInterpolation) { key = i.key; values = i.values }
}

/// The text in the language of the app.
public func tr(_ p: Phrase) -> String {
    let text = Language.find(p.key) ?? p.key
    if p.values.isEmpty { return text }
    return Language.pieces(text).reduce(into: "") { out, piece in
        out += piece.text
        if let g = piece.gap, p.values.indices.contains(g - 1) { out += p.values[g - 1] }
    }
}
/// A text that comes from elsewhere, such as what the server answers. As it is when it is not known.
public func tr(known s: String) -> String {
    if let t = Language.find(s) { return t }
    // Its numbers are not part of the text.
    var p = Phrase.StringInterpolation(literalCapacity: s.count, interpolationCount: 1), rest = s[...]
    while let i = rest.firstIndex(where: { $0.isASCII && $0.isNumber }) {
        let n = rest[i...].prefix { $0.isASCII && $0.isNumber }
        p.appendLiteral(String(rest[..<i])); p.appendInterpolation(n); rest = rest[n.endIndex...]
    }
    p.appendLiteral(String(rest))
    let phrase = Phrase(stringInterpolation: p)
    return !phrase.values.isEmpty && Language.find(phrase.key) != nil ? tr(phrase) : s
}
