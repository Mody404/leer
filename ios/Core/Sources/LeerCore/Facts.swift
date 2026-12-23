import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// What free catalogues on the internet say of a book: Apple Books, Open Library and Wikipedia. None asks for a key.
// They are told the title and the author, and nothing else.

public struct Score: Codable, Equatable, Sendable {
    public var source: String
    /// Out of 5.
    public var stars: Double
    public var votes: Int
    public var link: String?
}

/// The beginning of an article of Wikipedia.
public struct Extract: Codable, Equatable, Sendable {
    public var title: String
    public var text: String
    public var link: String?
    public var image: String?
}

public struct Facts: Codable, Equatable, Sendable {
    public var scores: [Score] = []
    /// What the publisher says it is about.
    public var summary: String?
    public var summaryLink: String?
    public var genres: [String] = []
    public var pages: Int?
    public var year: Int?
    public var work: Extract?
    public var author: Extract?
    /// Whether all of them answered.
    public var whole = true
    public var at: Int64 = 0

    public var isEmpty: Bool { scores.isEmpty && summary == nil && genres.isEmpty && pages == nil && year == nil && work == nil && author == nil }
    public func isFresh(now: Int64 = nowMs()) -> Bool {
        now - at < (whole ? 30 * 86_400_000 : 3_600_000)
    }

    // MARK: Asking

    /// Without what follows a colon, a dash or a bracket: catalogues often leave it out.
    static func short(_ title: String) -> String? {
        guard let r = title.range(of: #"\s*[:(\[]|\s[-–—]\s|\.\s"#, options: .regularExpression) else { return nil }
        let t = title[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
        return t.count >= 4 ? t : nil
    }
    /// The shop of the country where its language is spoken knows it best.
    static func shop(_ book: Book) -> String { ["en": "us", "de": "de", "fr": "fr", "it": "it", "pt": "pt"][book.language?.prefix(2).lowercased() ?? ""] ?? "es" }
    static func questions(_ book: Book) -> (apple: URL, openLibrary: URL, wikipedia: URL)? {
        guard let author = book.authors.first, !book.title.isEmpty else { return nil }
        func url(_ base: String, _ q: [(String, String)]) -> URL {
            var free = CharacterSet.urlQueryAllowed; free.remove(charactersIn: "&+=?;")
            return URL(string: base + "?" + q.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: free) ?? "")" }.joined(separator: "&"))!
        }
        return (url("https://itunes.apple.com/search", [("term", "\(book.title) \(author)"), ("media", "ebook"), ("country", shop(book)), ("limit", "8")]),
                url("https://openlibrary.org/search.json", [("title", book.title), ("author", author), ("limit", "8"), ("fields", "key,title,author_name,ratings_average,ratings_count,first_publish_year,number_of_pages_median")]),
                url("https://es.wikipedia.org/w/api.php", [("action", "query"), ("generator", "search"), ("gsrsearch", "\(book.title) \(author)"), ("gsrlimit", "5"), ("prop", "extracts|description|info|pageimages"), ("piprop", "thumbnail"), ("pithumbsize", "240"), ("pilimit", "5"), ("inprop", "url"),
                                                          ("exintro", "1"), ("explaintext", "1"), ("exchars", "900"), ("exlimit", "5"), ("format", "json"), ("formatversion", "2")]))
    }

    /// Never fails: what cannot be had is left out.
    public static func find(_ book: Book, get: @escaping @Sendable (URL) async throws -> Data = Facts.get) async -> Facts {
        var f = Facts()
        f.at = nowMs()
        guard let q = questions(book) else { return f }
        async let a = try? get(q.apple), o = try? get(q.openLibrary), w = try? get(q.wikipedia)
        let (apple, open, wiki) = await (a, o, w)
        f.whole = apple != nil && open != nil && wiki != nil
        var known = apple.flatMap { Facts.apple($0, for: book) }
        if apple != nil, known?.text == nil, let less = short(book.title) {
            var b = book; b.title = less
            if let again = questions(b)?.apple {
                if let d = try? await get(again) { known = Facts.apple(d, for: book) ?? known } else { f.whole = false }
            }
        }
        if let r = known {
            if let s = r.score { f.scores.append(s) }
            f.summary = r.text; f.summaryLink = r.link; f.genres = r.genres
        }
        if let r = open.flatMap({ Facts.openLibrary($0, for: book) }) {
            if let s = r.score { f.scores.append(s) }
            f.pages = r.pages; f.year = r.year
        }
        if let wiki { let r = wikipedia(wiki, for: book); f.work = r.work; f.author = r.author }
        return f
    }

    private static let session: URLSession = {
        // Nothing that would tell one visit from another.
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never
        c.timeoutIntervalForRequest = 12
        c.httpAdditionalHeaders = ["User-Agent": "Leer/2 (app de lectura)"]
        return URLSession(configuration: c)
    }()
    @Sendable public static func get(_ url: URL) async throws -> Data {
        let (data, r) = try await session.data(from: url)
        guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    // MARK: Understanding the answers

    /// The same book and by the same person. In doubt, no: another book's rating is worse than none.
    static func isSame(_ title: String, _ people: [String], as book: Book) -> Bool {
        let mine = Titles.Key(book), its = Titles.Key(Book(id: "", title: title, authors: people))
        guard !mine.people.isEmpty, !its.people.isEmpty else { return false }
        let bundle = Titles.fold(title).split(separator: " ").contains { ["pack", "guia", "resumen", "estuche", "trilogia", "bilogia", "saga", "comic"].contains($0) }
        return !bundle && !title.contains("+") && mine.same(as: its) && mine.people.intersection(its.people).count >= min(2, mine.people.count, its.people.count)
    }

    private struct AppleAnswer: Decodable {
        struct Item: Decodable { var trackName: String?; var artistName: String?; var averageUserRating: Double?; var userRatingCount: Int?; var description: String?; var genres: [String]?; var trackViewUrl: String? }
        var results: [Item]
    }
    static func apple(_ data: Data, for book: Book) -> (score: Score?, text: String?, link: String?, genres: [String])? {
        guard let all = try? JSONDecoder().decode(AppleAnswer.self, from: data).results else { return nil }
        let good = all.filter { i in isSame(i.trackName ?? "", [i.artistName ?? ""], as: book) && !(i.genres ?? []).contains { Titles.fold($0).contains("comic") } }
        // Several editions: the one most people have rated.
        guard let i = good.max(by: { ($0.userRatingCount ?? 0) < ($1.userRatingCount ?? 0) }) else { return nil }
        let score = i.averageUserRating.flatMap { s in i.userRatingCount.flatMap { n in n > 0 && (0...5).contains(s) ? Score(source: "Apple Books", stars: s, votes: n, link: i.trackViewUrl) : nil } }
        let text = plain(i.description ?? "")
        return (score, text.isEmpty ? nil : text, i.trackViewUrl, (i.genres ?? []).filter { $0 != "Libros" && $0 != "Books" })
    }

    private struct OpenAnswer: Decodable {
        struct Doc: Decodable { var key: String?; var title: String?; var author_name: [String]?; var ratings_average: Double?; var ratings_count: Int?; var first_publish_year: Int?; var number_of_pages_median: Int? }
        var docs: [Doc]
    }
    static func openLibrary(_ data: Data, for book: Book) -> (score: Score?, pages: Int?, year: Int?)? {
        guard let all = try? JSONDecoder().decode(OpenAnswer.self, from: data).docs,
              let d = all.filter({ isSame($0.title ?? "", $0.author_name ?? [], as: book) }).max(by: { ($0.ratings_count ?? 0) < ($1.ratings_count ?? 0) }) else { return nil }
        // The opinion of one or two people is not a rating.
        let score = d.ratings_average.flatMap { s in (d.ratings_count ?? 0) >= 5 && (0...5).contains(s) ? Score(source: "Open Library", stars: s, votes: d.ratings_count!, link: d.key.map { "https://openlibrary.org\($0)" }) : nil }
        return (score, d.number_of_pages_median.flatMap { $0 > 0 ? $0 : nil }, d.first_publish_year)
    }

    private struct WikiAnswer: Decodable {
        struct Page: Decodable { var title: String; var index: Int?; var description: String?; var extract: String?; var fullurl: String?; var thumbnail: Picture? }
        struct Picture: Decodable { var source: String? }
        struct Pages: Decodable { var pages: [Page]? }
        var query: Pages?
    }
    static func wikipedia(_ data: Data, for book: Book) -> (work: Extract?, author: Extract?) {
        let pages = ((try? JSONDecoder().decode(WikiAnswer.self, from: data))?.query?.pages ?? []).sorted { ($0.index ?? 99) < ($1.index ?? 99) }
        let mine = Titles.Key(book)
        func head(_ t: String) -> String { Titles.fold(t.range(of: " (").map { String(t[..<$0.lowerBound]) } ?? t) }
        func extract(_ p: WikiAnswer.Page) -> Extract? {
            let t = String((p.extract ?? "").unicodeScalars.filter { $0 != "\u{200B}" }).trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : Extract(title: p.title, text: t, link: p.fullurl, image: p.thumbnail?.source.flatMap { $0.hasPrefix("https://upload.wikimedia.org/") ? $0 : nil })
        }
        func words(_ s: String) -> Set<Substring> { Set(Titles.fold(s).split(separator: " ")) }
        let books: Set<Substring> = ["novela", "libro", "ensayo", "cuento", "cuentos", "relato", "relatos", "obra", "poemario", "autobiografia", "memorias", "tragedia", "comedia", "novelas"]
        let others: Set<Substring> = ["pelicula", "serie", "miniserie", "film", "videojuego", "album", "cancion", "desambiguacion", "telenovela", "opera"]
        let work = pages.first { p in
            let says = words("\(p.description ?? "") \(p.title)"), all = words("\(p.description ?? "") \(p.extract ?? "")")
            return [mine.main, mine.full].contains(head(p.title)) && says.isDisjoint(with: others) && !all.isDisjoint(with: books)
                && mine.people.intersection(all).count >= min(1, mine.people.count) && !mine.people.isEmpty
        }
        let author = pages.first { p in
            let name = words(head(p.title)).filter { $0.count > 2 }
            return !name.isEmpty && name == Set(book.authors.first.map { Titles.fold($0).split(separator: " ") }?.filter { $0.count > 2 } ?? []) && words(p.description ?? "").isDisjoint(with: others.union(["desambiguacion"]))
        }
        return (work.flatMap(extract), author.flatMap(extract))
    }

    /// The text of a bit of HTML.
    static func plain(_ html: String) -> String {
        var t = html.replacingOccurrences(of: #"<br\s*/?>|</p>|</li>"#, with: "\n", options: [.regularExpression, .caseInsensitive]).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (a, b) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&#xa0;", " "), ("&amp;", "&")] { t = t.replacingOccurrences(of: a, with: b) }
        let lines = t.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
        return lines.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
