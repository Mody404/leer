import Foundation

/// Something that happened in the library and that this person may want to know.
public struct Notice: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case recommendation, request, report, author, series }
    public var id: String, kind: Kind, title: String, text: String
    public var bookId: String?
    public var at: Int64
    public var read = false
}

/// The notices of one person on this device. Each thing is told once.
public struct NoticeBox: Codable, Equatable, Sendable {
    public private(set) var list: [Notice] = []
    /// What has been told already. Books go apart: thousands may arrive at once, and would push the rest out.
    private var seen: [String] = []
    /// The latest arrivals known, and when each came.
    private var books: [String: Double]?
    /// All that came from then on is known. What is older and not known is not news: it only took the place of one that has gone.
    private var from: Double?
    public private(set) var started = false
    public init() {}
    public var unread: Int { list.filter { !$0.read }.count }
    public mutating func readAll() { for i in list.indices { list[i].read = true } }
    public mutating func remove(_ id: String) { list.removeAll { $0.id == id } }

    private static let most = 1500
    private func knows(_ b: Book) -> Bool { books?[b.id] != nil || (from.map { b.addedAt < $0 } ?? false) || seen.contains("b-" + b.id) }
    /// The latest arrivals, page by page for as long as there is something new in them.
    public func arrivals(_ page: @Sendable (Int) async throws -> BookPage) async throws -> [Book] {
        var out: [Book] = [], n = 0, had = Set<String>()
        let old = Set(seen)
        while n < 10 {
            let r = try await page(n)
            // One that arrives meanwhile pushes the rest down, and the last of a page comes again in the next.
            out += r.items.filter { had.insert($0.id).inserted }; n += 1
            // The first time there is nothing to compare with.
            if !started || r.items.isEmpty || out.count >= r.total { break }
            if r.items.contains(where: { b in books?[b.id] != nil || (from.map { b.addedAt < $0 } ?? false) || old.contains("b-" + b.id) }) { break }
        }
        return out
    }
    private mutating func learn(_ arrivals: [Book]) {
        var all = books ?? [:]
        let before = !all.isEmpty || from != nil
        for b in arrivals { all[b.id] = b.addedAt }
        if !before { from = arrivals.map(\.addedAt).min() }
        if all.count > Self.most {
            let latest = all.sorted { ($0.value, $0.key) > ($1.value, $1.key) }.prefix(Self.most)
            from = max(from ?? 0, latest.last?.value ?? 0)
            all = Dictionary(uniqueKeysWithValues: latest.map { ($0.key, $0.value) })
        }
        books = all
        seen.removeAll { $0.hasPrefix("b-") }
    }

    /// Returns what is new. The first time there is nothing to compare with, so nothing is.
    public mutating func take(arrivals: [Book], history h: History, tastes: Tastes, requests: [BookRequest], recommendations: [Recommendation], reports: [Report] = [], now: Int64 = nowMs()) -> [Notice] {
        let known = Set(seen)
        func fresh(_ id: String) -> Bool { !known.contains(id) }
        var out: [Notice] = [], marks: [String] = []
        for r in recommendations where fresh("r-" + r.id) {
            marks.append("r-" + r.id)
            out.append(Notice(id: "r-" + r.id, kind: .recommendation, title: tr("Te recomiendan «\(r.book.title)»"), text: r.note.map { "\(r.from): \($0)" } ?? tr("De parte de \(r.from)"), bookId: r.book.id, at: now))
        }
        for r in requests where r.status != .pending && fresh("p-" + r.id) {
            marks.append("p-" + r.id)
            out.append(Notice(id: "p-" + r.id, kind: .request, title: r.status == .done ? tr("Ya está «\(r.title)»") : tr("No se ha podido conseguir «\(r.title)»"), text: r.reply ?? (r.status == .done ? tr("Lo que pediste ya está en la biblioteca") : tr("Era una de tus peticiones")), bookId: r.bookId, at: now))
        }
        for r in reports where r.status != .pending && fresh("a-" + r.id) {
            marks.append("a-" + r.id)
            let title = r.book?.title ?? tr("un libro")
            out.append(Notice(id: "a-" + r.id, kind: .report, title: r.status == .done ? tr("Arreglado: «\(title)»") : tr("Han revisado «\(title)»"), text: r.reply ?? (r.status == .done ? tr("Ya está resuelto lo que avisaste") : tr("No ha hecho falta cambiar nada")), bookId: r.book?.id, at: now))
        }
        let mine = Set(tastes.liked.flatMap(\.authors) + (tastes.likings?.authors ?? [])), had = Set((h.finished + h.reading).map(\.id))
        var reached: [String: Double] = [:]
        for b in h.finished + h.reading { if let s = b.series, let v = b.volume { let k = Series(s).key; reached[k] = max(reached[k] ?? 0, v) } }
        var byAuthor: [String: [Book]] = [:], order: [String] = [], next: [Notice] = []
        for b in arrivals where !knows(b) {
            if had.contains(b.id) { continue }
            if let s = b.series, let v = b.volume, let last = reached[Series(s).key], v > last {
                next.append(Notice(id: "b-" + b.id, kind: .series, title: tr("Ha llegado «\(b.title)»"), text: tr("Sigue la serie \(Series(s).name)"), bookId: b.id, at: now))
            } else if let a = b.authors.first(where: mine.contains) {
                if byAuthor[a] == nil { order.append(a) }
                byAuthor[a, default: []].append(b)
            }
        }
        for a in order {
            let books = byAuthor[a]!
            out.append(Notice(id: "b-" + books[0].id, kind: .author, title: books.count == 1 ? tr("Ha llegado «\(books[0].title)»") : tr("\(books.count) libros nuevos de \(a)"), text: books.count == 1 ? tr("De \(a)") : books.prefix(3).map(\.title).joined(separator: ", "), bookId: books[0].id, at: now))
        }
        out += next
        learn(arrivals)
        seen = Array((seen + marks).suffix(Self.most))
        guard started else { started = true; return [] }
        list = Array((out + list).prefix(60))
        return out
    }
}
