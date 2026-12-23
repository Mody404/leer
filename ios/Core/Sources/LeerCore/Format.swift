import Foundation

public enum Format {
    static var short: [String] { list(tr("ene feb mar abr may jun jul ago sep oct nov dic")) }
    static var long: [String] { list(tr("enero febrero marzo abril mayo junio julio agosto septiembre octubre noviembre diciembre")) }
    private static func list(_ s: String) -> [String] { s.split(separator: " ").map(String.init) }
    /// Monday first.
    public static var weekdays: [String] { list(tr("L M X J V S D")) }
    public static var months: [String] { short }

    public static func size(_ bytes: Double) -> String {
        if bytes < 1_048_576 { return tr("\(max(1, Int((bytes / 1024).rounded()))) KB") }
        let mb = bytes / 1_048_576
        if mb >= 1023.5 {
            let tenths = Int((mb / 102.4).rounded())
            return tenths % 10 == 0 ? tr("\(tenths / 10) GB") : tr("\(tenths / 10)\(Language.code == "en" ? "." : ",")\(tenths % 10) GB")
        }
        if mb >= 10 { return tr("\(Int(mb.rounded())) MB") }
        let tenths = Int((mb * 10).rounded())
        return tenths % 10 == 0 ? tr("\(tenths / 10) MB") : tr("\(tenths / 10)\(Language.code == "en" ? "." : ",")\(tenths % 10) MB")
    }
    public static func duration(_ seconds: Double) -> String {
        if seconds < 60 { return tr("menos de 1 min") }
        let total = Int((seconds / 60).rounded()), h = total / 60, m = total % 60
        return [h > 0 ? "\(h) h" : "", m > 0 ? tr("\(m) min") : ""].filter { !$0.isEmpty }.joined(separator: " ")
    }
    /// Whole percent; never 0 once started nor 100 before the end.
    public static func percent(_ p: Double) -> String {
        let sign = ["en", "it", "pt"].contains(Language.code) ? "%" : " %"
        if p >= 1 { return "100" + sign }
        if p <= 0 || p.isNaN { return "0" + sign }
        return "\(min(99, max(1, Int((p * 100).rounded()))))" + sign
    }
    public static func period(_ period: Period, from: String, to: String) -> String {
        let f = from.split(separator: "-").compactMap { Int($0) }, t = to.split(separator: "-").compactMap { Int($0) }
        guard f.count == 3, t.count == 3 else { return "" }
        switch period {
        case .year: return String(f[0])
        case .month: return "\(long[f[1] - 1]) \(f[0])"
        case .week: return f[1] == t[1] ? "\(f[2])–\(t[2]) \(short[t[1] - 1]) \(t[0])" : "\(f[2]) \(short[f[1] - 1]) – \(t[2]) \(short[t[1] - 1]) \(t[0])"
        }
    }
    /// The highlights of a book as text to share.
    public static func notes(title: String, authors: [String], marks: [Mark]) -> String {
        var out = [authors.isEmpty ? title : "\(title), \(authors.joined(separator: ", "))"], chapter = ""
        for m in marks where m.color != nil {
            if !m.label.isEmpty, m.label != chapter { chapter = m.label; out.append(chapter) }
            out.append("«\(m.text ?? "")»" + ((m.note ?? "").isEmpty ? "" : "\n\(m.note!)"))
        }
        return out.joined(separator: "\n\n") + "\n"
    }
    /// The highlights of a book in Markdown, for the apps where people keep their notes.
    public static func markdown(title: String, authors: [String], marks: [Mark]) -> String {
        func plain(_ s: String) -> String { s.reduce(into: "") { if "\\*_`[]<>#".contains($1) { $0.append("\\") }; $0.append($1) } }
        var out = ["# " + plain(title)], chapter = ""
        if !authors.isEmpty { out.append(plain(authors.joined(separator: ", "))) }
        for m in marks where m.color != nil {
            if !m.label.isEmpty, m.label != chapter { chapter = m.label; out.append("## " + plain(chapter)) }
            out.append((m.text ?? "").split(whereSeparator: \.isNewline).map { "> " + plain(String($0)) }.joined(separator: "\n"))
            if let n = m.note, !n.isEmpty { out.append(plain(n)) }
        }
        return out.joined(separator: "\n\n") + "\n"
    }
}

/// Calendar days as "2026-12-22", the way the server writes them.
public enum Day {
    static func calendar(_ tz: TimeZone) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = tz; return c }
    static let utc = TimeZone(identifier: "UTC")!
    static func text(_ d: Date, _ tz: TimeZone) -> String {
        let c = calendar(tz).dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func date(_ day: String) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? calendar(utc).date(from: DateComponents(year: p[0], month: p[1], day: p[2])) : nil
    }
    public static func of(_ ms: Int64, _ tz: TimeZone = .current) -> String { text(Date(timeIntervalSince1970: Double(ms) / 1000), tz) }
    public static func today() -> String { of(nowMs()) }
    /// Minutes from Greenwich on that day, which half the year are not today's.
    static func offset(_ day: String, _ tz: TimeZone) -> Int { tz.secondsFromGMT(for: date(day)?.addingTimeInterval(12 * 3600) ?? Date()) / 60 }
    static func add(_ n: Int, to day: String) -> String {
        date(day).flatMap { calendar(utc).date(byAdding: .day, value: n, to: $0) }.map { text($0, utc) } ?? day
    }
    /// A date inside the period n steps away.
    public static func shift(_ period: Period, _ day: String, _ n: Int) -> String {
        guard let d = date(day) else { return day }
        let cal = calendar(utc)
        switch period {
        case .week: return text(cal.date(byAdding: .day, value: 7 * n, to: d)!, utc)
        case .month: return text(cal.date(byAdding: .month, value: n, to: cal.date(from: cal.dateComponents([.year, .month], from: d))!)!, utc)
        case .year: return String(format: "%04d-01-01", cal.component(.year, from: d) + n)
        }
    }
    public static func between(_ from: String, _ to: String) -> [String] {
        guard var d = date(from) else { return [] }
        var out: [String] = []
        while out.count < 400 { let t = text(d, utc); if t > to { break }; out.append(t); d = calendar(utc).date(byAdding: .day, value: 1, to: d)! }
        return out
    }
}
