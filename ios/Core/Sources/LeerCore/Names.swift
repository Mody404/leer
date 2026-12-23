import Foundation

extension Passage {
    public struct Name: Equatable, Identifiable, Sendable { public let text: String, times: Int; public var id: String { text } }

    private static let skipped = Set("enero febrero marzo abril mayo junio julio agosto septiembre setiembre octubre noviembre diciembre lunes martes miercoles jueves viernes sabado domingo january february march april may june july august september october november december monday tuesday wednesday thursday friday saturday sunday janvier fevrier mars avril mai juin juillet aout septembre octobre novembre decembre gennaio febbraio aprile maggio giugno luglio settembre ottobre dicembre janeiro fevereiro marco maio junho julho setembro outubro novembro dezembro capitulo chapter chapitre capitolo parte part prologo epilogo nota si no ya pero que".split(separator: " ").map(String.init))
    private static let titles = Set("senor senora senorita sr sra srta don dona dr dra doctor doctora mr mrs ms miss mister sir lord lady madame monsieur mademoiselle signor signora senhor senhora senyor senyora tio tia padre madre papa mama abuelo abuela rey reina capitan coronel general inspector inspectora comisario usted ustedes vd ud".split(separator: " ").map(String.init))
    private static let links: Set<String> = ["de", "del", "la", "van", "von", "of", "di", "da", "du"]

    private struct Cased { var text: String; var opens: Bool }
    private typealias U = Unicode.Scalar

    private static func letter(_ c: U) -> Bool { c.value < 128 ? (65...90).contains(c.value) || (97...122).contains(c.value) : c.properties.isAlphabetic }
    private static func capital(_ c: U) -> Bool { c.value < 128 ? (65...90).contains(c.value) : c.properties.isUppercase }
    private static func folded(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    /// The words with a capital, and whether each opens a sentence. Once it is known which are names, those that go together are joined.
    /// `small` counts the words without a capital, the first time, and tells common words from names the second.
    private static func capitals(_ t: [U], _ known: [String: Int]?, _ small: inout [String: Int]) -> [Cased] {
        let n = t.count
        func end(_ from: Int) -> Int {
            var k = from
            while k < n, letter(t[k]) || ("'’-".unicodeScalars.contains(t[k]) && k + 1 < n && letter(t[k + 1])) { k += 1 }
            return k
        }
        func word(_ a: Int, _ b: Int) -> String { var s = String.UnicodeScalarView(); s.append(contentsOf: t[a..<b]); return String(s) }
        func shouts(_ a: Int, _ b: Int) -> Bool { b - a > 1 && t[a..<b].allSatisfy { !letter($0) || capital($0) } }
        let few = small
        func common(_ s: String) -> Bool { few[s.lowercased(), default: 0] > known?[s] ?? 0 }
        func good(_ s: String) -> Bool { let f = folded(s); return !skipped.contains(f) && !titles.contains(f) && !(s.count < 4 && common(s)) }

        var out: [Cased] = [], first = true, i = 0
        while i < n {
            let c = t[i]
            if !letter(c) {
                switch c {
                // The full stop of an initial, or of "Sr.", ends nothing.
                case ".":
                    var a = i
                    while a > 0, i - a < 6, letter(t[a - 1]) { a -= 1 }
                    if !(i - a == 1 || (i - a > 1 && titles.contains(folded(word(a, i))))) { first = true }
                case "\n", "!", "?", "…", ":", "—", "–", "«", "¿", "¡", "“", "‘", "\"", "(", "[": first = true
                case "0"..."9": first = false
                default: break
                }
                i += 1; continue
            }
            let e = end(i)
            if !capital(c) || e - i < 2 || shouts(i, e) {
                if known == nil, !capital(c) { small[word(i, e), default: 0] += 1 }
                first = false; i = e; continue
            }
            guard let known else { out.append(Cased(text: word(i, e), opens: first)); first = false; i = e; continue }

            var parts = [(i, e)], k = e
            while parts.count < 4, k + 1 < n, t[k] == " " {
                let a = k + 1, b = end(a)
                if b - a > 1, capital(t[a]) { if shouts(a, b) { break }; parts.append((a, b)); k = b; continue }
                guard b > a, b - a < 4, links.contains(word(a, b)), b + 1 < n, t[b] == " ", capital(t[b + 1]) else { break }
                let last = end(b + 1)
                if last - b < 3 { break }
                parts.append((b + 1, last)); k = last
            }
            var p = 0
            while p < parts.count {
                let w = word(parts[p].0, parts[p].1)
                if !good(w) || (p == 0 && first && (known[w, default: 0] < 2 || common(w))) { p += 1 } else { break }
            }
            if p < parts.count {
                var q = parts.count
                while q > p + 1, !good(word(parts[q - 1].0, parts[q - 1].1)) { q -= 1 }
                let whole = word(parts[p].0, parts[q - 1].1)
                if q - p > 1 || !common(whole) { out.append(Cased(text: whole, opens: false)) }
            }
            first = false; i = k
        }
        return out
    }

    /// Those who, and the places that, have come up, the most named first. Capitals tell: a word that only has one after a full stop
    /// is not a name. In German every noun has one, so there it says nothing.
    public static func names(in chapters: [String], language: String?) -> [Name] {
        guard language?.lowercased().hasPrefix("de") != true else { return [] }
        let all = chapters.map { Array($0.unicodeScalars) }
        var middle: [String: Int] = [:], count: [String: Int] = [:], small: [String: Int] = [:]
        for t in all { for w in capitals(t, nil, &small) where !w.opens { middle[w.text, default: 0] += 1 } }
        for t in all { for w in capitals(t, middle, &small) { count[w.text, default: 0] += 1 } }

        // "Ana" and "Ana Valdés" are one, unless there is more than one Ana.
        let long = count.filter { $0.value > 1 && $0.key.contains(" ") }.keys
        func has(_ l: String, _ s: String) -> Bool { l != s && " \(l) ".contains(" \(s) ") }
        var sum = count
        for (name, times) in count {
            let of = long.filter { has($0, name) }, top = of.filter { l in !of.contains { has($0, l) } }
            if top.count == 1 { sum[top[0], default: 0] += times; sum[name] = nil }
        }
        return sum.filter { $0.value > 2 }.map { Name(text: $0.key, times: $0.value) }.sorted { ($1.times, $0.text) < ($0.times, $1.text) }.prefix(80).map { $0 }
    }
}
