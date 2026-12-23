import Foundation

/// Kinds of book as people talk about them. Libraries and catalogues each have names of their own, and all come down to these.
public enum Genre: String, Codable, CaseIterable, Sendable, Identifiable {
    case negra, suspense, fantasia, cienciaFiccion, terror, romantica, historica, narrativa, clasicos, aventuras, juvenil, infantil, humor, poesia, comic, biografia, historia, ciencia, ensayo, crecimiento, viajes, cocina
    public var id: String { rawValue }
    public var name: String {
        switch self {
        case .negra: return tr("Novela negra")
        case .suspense: return tr("Suspense")
        case .fantasia: return tr("Fantasía")
        case .cienciaFiccion: return tr("Ciencia ficción")
        case .terror: return tr("Terror")
        case .romantica: return tr("Romántica")
        case .historica: return tr("Novela histórica")
        case .narrativa: return tr("Narrativa")
        case .clasicos: return tr("Clásicos")
        case .aventuras: return tr("Aventuras")
        case .juvenil: return tr("Juvenil")
        case .infantil: return tr("Infantil")
        case .humor: return tr("Humor")
        case .poesia: return tr("Poesía")
        case .comic: return tr("Cómic")
        case .biografia: return tr("Biografías")
        case .historia: return tr("Historia")
        case .ciencia: return tr("Ciencia")
        case .ensayo: return tr("Ensayo")
        case .crecimiento: return tr("Crecimiento personal")
        case .viajes: return tr("Viajes")
        case .cocina: return tr("Cocina")
        }
    }
    /// Without accents or capitals. The longer ones go first, and what one has taken is not there for the next: "ciencia ficcion" is not science.
    private static let words: [(String, Genre)] = [
        ("ciencia ficcion", .cienciaFiccion), ("science fiction", .cienciaFiccion), ("sci fi", .cienciaFiccion), ("distop", .cienciaFiccion),
        ("no ficcion", .ensayo), ("nonfiction", .ensayo), ("novela negra", .negra), ("policiac", .negra), ("policial", .negra), ("detectiv", .negra), ("crimen", .negra), ("crime", .negra), ("noir", .negra), ("negra", .negra),
        ("ficcion historica", .historica), ("historical fiction", .historica), ("novela historica", .historica), ("historica", .historica),
        ("suspense", .suspense), ("thriller", .suspense), ("misterio", .suspense), ("mystery", .suspense), ("intriga", .suspense),
        ("fantas", .fantasia), ("terror", .terror), ("horror", .terror), ("romant", .romantica), ("romance", .romantica), ("erotic", .romantica),
        ("clasic", .clasicos), ("classic", .clasicos), ("aventura", .aventuras), ("adventure", .aventuras), ("juvenil", .juvenil), ("young adult", .juvenil), ("adolescent", .juvenil), ("infantil", .infantil), ("children", .infantil), ("cuentos para ninos", .infantil),
        ("humor", .humor), ("comedia", .humor), ("poesia", .poesia), ("poetry", .poesia), ("novelas graficas", .comic), ("novela grafica", .comic), ("comic", .comic), ("manga", .comic),
        ("biograf", .biografia), ("memorias", .biografia), ("biography", .biografia), ("autoayuda", .crecimiento), ("crecimiento personal", .crecimiento), ("superacion", .crecimiento), ("self help", .crecimiento), ("mente y cuerpo", .crecimiento), ("espiritual", .crecimiento),
        ("viaje", .viajes), ("travel", .viajes), ("cocina", .cocina), ("gastronom", .cocina), ("recetas", .cocina), ("cooking", .cocina),
        ("divulgacion", .ciencia), ("ciencia", .ciencia), ("science", .ciencia), ("naturaleza", .ciencia), ("historia", .historia), ("history", .historia),
        ("ensayo", .ensayo), ("filosof", .ensayo), ("politica", .ensayo), ("sociedad", .ensayo), ("psicolog", .ensayo), ("negocios", .ensayo), ("econom", .ensayo),
        ("narrativa", .narrativa), ("ficcion", .narrativa), ("literatura", .narrativa), ("contemporanea", .narrativa), ("fiction", .narrativa), ("novela", .narrativa),
    ]
    /// The kinds a label speaks of; "2025" speaks of none.
    public static func of(_ label: String) -> Set<Genre> {
        var t = " " + Titles.fold(label).replacingOccurrences(of: "-", with: " ") + " ", out: Set<Genre> = []
        for (w, g) in words where t.contains(" " + w) { out.insert(g); t = t.replacingOccurrences(of: " " + w, with: " ·") }
        // "Novela" and "fiction" only mean something when there is nothing better.
        if out.count > 1 { out.remove(.narrativa) }
        return out
    }
    public static func of(_ labels: [String]) -> Set<Genre> {
        let all = labels.reduce(into: Set<Genre>()) { $0.formUnion(of($1)) }
        return all.count > 1 ? all.subtracting([.narrativa]) : all
    }
}

/// What someone is in the mood for.
public enum Mood: String, Codable, CaseIterable, Sendable, Identifiable {
    case short, gripping, light, moving, thinking, learning
    public var id: String { rawValue }
    public var name: String {
        switch self {
        case .short: return tr("Algo corto")
        case .gripping: return tr("Que enganche")
        case .light: return tr("Ligero")
        case .moving: return tr("Que emocione")
        case .thinking: return tr("Para pensar")
        case .learning: return tr("Para aprender")
        }
    }
    public var genres: Set<Genre> {
        switch self {
        case .short: return []
        case .gripping: return [.negra, .suspense, .terror, .aventuras]
        case .light: return [.humor, .romantica, .juvenil, .comic, .aventuras]
        case .moving: return [.romantica, .historica, .poesia, .biografia, .narrativa]
        case .thinking: return [.ensayo, .clasicos, .cienciaFiccion, .poesia, .narrativa]
        case .learning: return [.historia, .ciencia, .ensayo, .biografia, .crecimiento, .cocina, .viajes]
        }
    }
    /// nil when there is no telling.
    public func fits(_ genres: Set<Genre>, pages: Int?) -> Bool? {
        if self == .short { return pages.map { $0 <= 250 } }
        return genres.isEmpty ? nil : !genres.isDisjoint(with: self.genres)
    }
}

public enum Length: String, Codable, CaseIterable, Sendable, Identifiable {
    case short, medium, long
    public var id: String { rawValue }
    public var name: String { self == .short ? tr("Cortos, hasta 250 páginas") : self == .medium ? tr("Normales") : tr("Largos, más de 450 páginas") }
    static func of(pages: Int) -> Length { pages <= 250 ? .short : pages <= 450 ? .medium : .long }
}

/// What someone answered about their tastes, and what they have been choosing since.
public struct Likings: Codable, Equatable, Sendable {
    public var genres: Set<Genre> = [], avoided: Set<Genre> = []
    public var authors: [String] = []
    public var moods: Set<Mood> = [], lengths: Set<Length> = []
    /// "es", "en"… Empty is any.
    public var languages: Set<String> = []
    /// How each kind has fared among the books shown one by one.
    public var lean: [String: Double] = [:]
    public init() {}

    /// A book shown was wanted, or passed over: a pass says much less.
    public mutating func learn(_ kinds: Set<Genre>, wanted: Bool, back: Bool = false) {
        for g in kinds { lean[g.rawValue] = min(4, max(-4, (lean[g.rawValue] ?? 0) + (wanted ? 1 : -0.4) * (back ? -1 : 1))) }
    }
    /// How well a book suits: 0 says nothing for or against.
    public func score(_ b: Book, kinds: Set<Genre>, pages: Int? = nil) -> Double {
        var s = 0.0
        if !kinds.isDisjoint(with: genres) { s += 2 }
        if avoids(kinds) { s -= 6 }
        if moods.contains(where: { $0.fits(kinds, pages: pages) == true }) { s += 0.7 }
        s += kinds.map { lean[$0.rawValue] ?? 0 }.max() ?? 0
        let mine = Set(authors.map(Titles.fold))
        if b.authors.contains(where: { mine.contains(Titles.fold($0)) }) { s += 4 }
        if let pages, !lengths.isEmpty { s += lengths.contains(Length.of(pages: pages)) ? 0.7 : -0.7 }
        if let l = Titles.language(b), !languages.isEmpty, !languages.contains(l) { s -= 8 }
        return s
    }
    /// Something asked not to see, unless it is also something asked for.
    public func avoids(_ kinds: Set<Genre>) -> Bool { !kinds.isDisjoint(with: avoided) && kinds.isDisjoint(with: genres) }
}

extension Suggestions {
    /// The books to be shown one by one: those that suit best first, with some chance in it. `suited` come from what has been read.
    public static func deck(suited: [Suggestion], from h: History, tastes: Tastes, hidden: Set<String> = [], day: String, books: @escaping @Sendable (Query, Int) async throws -> BookPage) async -> [Suggestion] {
        let l = tastes.likings ?? Likings()
        func unread(_ q: Query) -> Query { var q = q; q.status = .notStarted; return q }
        func some(_ n: Int, _ salt: String) -> Int { Int(dice(day, salt) % UInt64(max(1, (n + 59) / 60))) }
        var asked: [(query: Query, page: Int, reason: String?)] = l.authors.prefix(4).map { (unread(Query(author: $0)), 0, tr("Elegiste a \($0)")) }
        let shelves = h.genres.filter { c in let k = Genre.of(c.name); return !k.isDisjoint(with: l.genres) && !l.avoids(k) }.sorted { dice(day, $0.name) < dice(day, $1.name) }
        asked += shelves.prefix(4).map { (unread(Query(category: $0.name)), some($0.count, $0.name), tr("Porque te gusta \($0.name)")) }
        let total = h.genres.reduce(0) { $0 + $1.count }
        var pages = Set<Int>()
        for n in 0..<3 where pages.insert(some(total, "azar\(n)")).inserted { asked.append((Query(), some(total, "azar\(n)"), nil)) }

        let answers = await withTaskGroup(of: (Int, [Book]).self) { group in
            for (i, a) in asked.enumerated() { group.addTask { (i, (try? await books(a.query, a.page))?.items ?? []) } }
            var out = [[Book]](repeating: [], count: asked.count)
            for await (i, r) in group { out[i] = r }
            return out
        }
        let known = h.finished + h.reading + tastes.liked + tastes.disliked
        let ids = hidden.union(known.map(\.id))
        var used = Dictionary(grouping: known.map { Titles.Key($0) }, by: \.main), out: [(Suggestion, Double)] = []
        func take(_ s: Suggestion, bonus: Double) {
            let b = s.book, k = Titles.Key(b), kinds = Genre.of(b.category)
            guard !ids.contains(b.id), b.finished != true, (b.progress ?? 0) == 0, !(used[k.main] ?? []).contains(where: { $0.same(as: k) }), !l.avoids(kinds) else { return }
            used[k.main, default: []].append(k)
            out.append((s, l.score(b, kinds: kinds) + bonus + Double(dice(day, b.id) % 1000) / 600))
        }
        for s in suited { take(s, bonus: 1.5) }
        for (a, list) in zip(asked, answers) { for b in list where b.series == nil || (b.volume ?? 1) <= 1 { take(Suggestion(book: b, reason: a.reason ?? ""), bonus: 0) } }

        // Never two in a row by the same person.
        var rest = out.sorted { ($1.1, $0.0.id) < ($0.1, $1.0.id) }.map(\.0), deck: [Suggestion] = []
        while !rest.isEmpty {
            let last = Set(deck.last?.book.authors ?? [])
            deck.append(rest.remove(at: rest.firstIndex { last.isDisjoint(with: $0.book.authors) } ?? 0))
        }
        return deck
    }
}
