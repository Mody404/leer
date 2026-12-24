import Foundation

public struct Suggestion: Identifiable, Equatable, Codable, Sendable {
    public var book: Book
    public var reason: String
    public var id: String { book.id }
}

/// What to read next, going by what has been read: the next in a series, more by the same authors, more of the same genre.
public enum Suggestions {
    /// Libraries are often sorted into folders by year or by batch. Those say nothing about taste.
    static func isGenre(_ category: String) -> Bool {
        let batch: Set<Substring> = ["update", "updates", "actualizacion", "actualizaciones", "nuevo", "nuevos", "nueva", "nuevas", "novedades", "otros", "varios", "sin", "categoria", "lote", "pack", "libros", "books",
                                     "epub", "pdf", "descargas", "pendientes", "temp", "misc", "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre", "de"]
        return Titles.fold(category).split(separator: " ").contains { w in w.contains { $0.isLetter } && !batch.contains(w) }
    }

    /// The folders of a library are in one language. In another, the genre says it better, when there is no doubt about which it is.
    static func called(_ category: String) -> String {
        let kinds = Language.code == "es" ? [] : Genre.of(category)
        return kinds.count == 1 ? kinds.first!.name : category
    }

    /// The same all day for the same book, different tomorrow, and no matter what else is on the list.
    static func dice(_ day: String, _ id: String) -> UInt64 {
        (day + "|" + id).utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }

    /// Several questions at once. One that fails only leaves its answer out.
    private static func ask(_ questions: [(Query, Int)], _ books: @escaping @Sendable (Query, Int) async throws -> BookPage) async -> [BookPage?] {
        await withTaskGroup(of: (Int, BookPage?).self) { group in
            for (i, q) in questions.enumerated() { group.addTask { (i, try? await books(q.0, q.1)) } }
            var out = [BookPage?](repeating: nil, count: questions.count)
            for await (i, r) in group { out[i] = r }
            return out
        }
    }
    private static func unread(_ q: Query) -> Query { var q = q; q.status = .notStarted; return q }

    private struct Tally {
        var score: [String: Double] = [:], order: [String] = []
        mutating func add(_ n: String, _ w: Double) { if score[n] == nil { order.append(n) }; score[n, default: 0] += w }
        /// The liked ones, most liked first.
        var liked: [String] { order.enumerated().filter { score[$0.element]! > 0 }.sorted { (score[$1.element]!, $0.offset) < (score[$0.element]!, $1.offset) }.map(\.element) }
    }

    /// `finished` and `reading` go the latest first. `genres` are the library's categories with their sizes, and `newest` its latest
    /// arrivals, for someone who has read nothing yet. `books` asks the library, at most `questions` times (once more in a rare case).
    public static func make(finished: [Book], reading: [Book], day: String, hidden: Set<String> = [], genres: [Category] = [], newest: [Book] = [],
                            tastes: Tastes = Tastes(), limit: Int = 20, questions: Int = 7, books: @escaping @Sendable (Query, Int) async throws -> BookPage) async -> [Suggestion] {
        // What each book says about this person. A book left near the start, with others read since, says no.
        var known: [(book: Book, weight: Double)] = finished.enumerated().map { ($1, 1.5 + 2.5 * pow(0.92, Double($0))) }
        for (i, b) in reading.enumerated() {
            let p = b.progress ?? 0.5
            known.append((b, i >= 3 && p < 0.1 ? -2 : 1.5 + p))
        }
        // A thumb says more than having finished it.
        let up = Set(tastes.liked.map(\.id)), down = Set(tastes.disliked.map(\.id)), had = Set(known.map(\.book.id))
        for i in known.indices { let id = known[i].book.id; if up.contains(id) { known[i].weight += 3 } else if down.contains(id) { known[i].weight = -6 } }
        known += tastes.disliked.filter { !had.contains($0.id) }.map { ($0, -4) }
        /// Liked without having opened them here: they tell about tastes, and may still be suggested.
        let admired = tastes.liked.filter { !had.contains($0.id) }.map { (book: $0, weight: 3.0) }
        var used: [String: [Titles.Key]] = [:]
        var usedIds = hidden
        func note(_ b: Book) { let k = Titles.Key(b); usedIds.insert(b.id); used[k.main, default: []].append(k) }
        func fresh(_ b: Book) -> Bool {
            if usedIds.contains(b.id) { return false }
            let k = Titles.Key(b)
            return !(used[k.main] ?? []).contains { $0.same(as: k) }
        }
        known.forEach { note($0.book) }

        var tongues: [String: Int] = [:]
        for k in known { if let l = Titles.language(k.book) { tongues[l, default: 0] += 1 } }
        let mostly = tongues.values.max() ?? 0
        let reads = mostly == 0 ? ["es"] : Set(tongues.filter { $0.value * 5 >= mostly }.keys)
        func foreign(_ b: Book) -> Bool { Titles.language(b).map { !reads.contains($0) } ?? false }

        var authors = Tally(), categories = Tally(), times: [String: Int] = [:]
        var series: [String: (name: String, raw: String, authors: Set<String>, score: Double, volumes: Set<Double>)] = [:], seriesOrder: [String] = []
        /// The series of a book among those started. One author's "Lottie Parker" and "Inspectora Lottie Parker" are the same.
        func mine(_ b: Book) -> String? {
            guard let raw = b.series else { return nil }
            let k = Series(raw).key
            if series[k] != nil { return k }
            return seriesOrder.first { o in
                let (long, short) = o.count > k.count ? (o, k) : (k, o)
                return short.contains(" ") && long.hasSuffix(" " + short) && !series[o]!.authors.isDisjoint(with: b.authors)
            }
        }
        for (b, w) in admired {
            for a in b.authors { authors.add(a, w) }
            if isGenre(b.category) { categories.add(b.category, w) }
        }
        // What was answered when asked, for the kinds this library has a name for.
        if let l = tastes.likings {
            for a in l.authors { authors.add(a, 2.5) }
            for c in genres where isGenre(c.name) {
                let k = Genre.of(c.name)
                if l.avoids(k) { categories.add(c.name, -8) } else if !k.isDisjoint(with: l.genres) { categories.add(c.name, 1.5 + Double(dice(day, c.name) % 100) / 100) }
                if let n = k.compactMap({ l.lean[$0.rawValue] }).max(), n != 0 { categories.add(c.name, n / 2) }
            }
        }
        var votes: [String: Int] = [:]
        for (b, w) in known {
            for a in b.authors { authors.add(a, w); times[a, default: 0] += 1 }
            // One bad book is no reason to leave a genre.
            if isGenre(b.category) { categories.add(b.category, max(w, -2)) }
            guard let raw = b.series else { continue }
            let s = Series(raw), k = mine(b) ?? s.key
            if series[k] == nil { series[k] = (s.name, raw, [], w, []); seriesOrder.append(k) }
            series[k]!.score = max(series[k]!.score, w)
            votes[k, default: 0] += up.contains(b.id) ? 1 : down.contains(b.id) ? -1 : 0
            series[k]!.authors.formUnion(b.authors)
            if let v = b.volume { series[k]!.volumes.insert(v) }
        }

        // First the authors: their books already bring the next ones of most series.
        let favourites = Array(authors.liked.prefix(4))
        var left = questions - favourites.count
        let answers = await ask(favourites.map { (unread(Query(author: $0)), 0) }, books)
        let shelves = zip(favourites, answers).map { (author: $0, items: $1?.items ?? [], whole: $1.map { $0.total <= $0.items.count } ?? true) }
        // A copy in another file of something hidden is not wanted either.
        for s in shelves { for b in s.items where hidden.contains(b.id) { note(b) } }

        let started = seriesOrder.filter { series[$0]!.score > 0 && votes[$0, default: 0] >= 0 }.enumerated().sorted { (series[$1.element]!.score, $0.offset) < (series[$0.element]!.score, $1.offset) }.map(\.element)
        let elsewhere = started.prefix(6).first { k in !shelves.contains { $0.whole && series[k]!.authors.contains($0.author) } }

        // An author's other books tell their genre when the ones read were in a folder by year.
        var from: [String: String] = [:]
        for s in shelves {
            let kinds = s.items.map(\.category).filter(isGenre)
            for (c, n) in Dictionary(kinds.map { ($0, 1) }, uniquingKeysWith: +).sorted(by: { $0.key < $1.key }) {
                if categories.score[c] == nil { from[c] = s.author }
                if from[c] != nil { categories.add(c, 0.5 * Double(n) / Double(kinds.count)) }
            }
        }
        let sizes = Dictionary(genres.map { ($0.name, $0.count) }, uniquingKeysWith: +)
        func page(_ c: String) -> Int {
            guard let n = sizes[c] else { return 0 }
            return Int(dice(day, c) % UInt64(max(1, (n - known.count + 59) / 60)))
        }
        let kinds = Array(categories.liked.prefix(max(0, min(3, left - (elsewhere == nil ? 0 : 1)))))
        var asked = kinds.map { (unread(Query(category: $0)), page($0)) }
        if let k = elsewhere { asked.append((unread(Query(wholeSeries: series[k]!.raw)), 0)) }
        left -= asked.count
        var second = await ask(asked, books)
        let pool = shelves.flatMap(\.items) + (elsewhere == nil ? [] : second.removeLast()?.items ?? [])

        // MARK: Choosing

        /// Better ones first: in a language this person reads, in the right place of its series, and then by the dice.
        func ranked(_ list: [Book]) -> [Book] {
            func rank(_ b: Book) -> Int { (foreign(b) ? 4 : 0) + (b.series != nil && b.volume == nil ? 2 : 0) + (b.format == .pdf ? 1 : 0) }
            return list.map { (rank($0), dice(day, $0.id), $0) }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
        }
        /// A series nobody has started is started at the beginning, and one already started has its turn elsewhere.
        func open(_ b: Book) -> Bool {
            b.series == nil || (mine(b) == nil && (b.volume ?? 1) <= 1)
        }

        var next: [Suggestion] = []
        for k in started.prefix(6) where next.count < 4 {
            let s = series[k]!
            var seen = Set<String>()
            let others = pool.filter { b in mine(b) == k && seen.insert(b.id).inserted }
            guard let least = s.volumes.min() else {
                // No numbers to go by: the first by title, and without saying it is the next.
                if let b = others.filter({ fresh($0) }).min(by: { $0.title.compare($1.title, options: [.numeric, .caseInsensitive]) == .orderedAscending }) { next.append(.init(book: b, reason: tr("De la serie \(s.name)"))) }
                continue
            }
            guard let v = others.compactMap(\.volume).filter({ $0 > least && !s.volumes.contains($0) }).min() else { continue }
            let copies = others.filter { $0.volume == v }
            if copies.contains(where: { hidden.contains($0.id) }) { continue }
            guard let b = ranked(copies.filter { fresh($0) }).first else { continue }
            let follows = v - (s.volumes.filter { $0 < v }.max() ?? v) <= 1
            next.append(.init(book: b, reason: follows ? tr("Sigue la serie \(s.name)") : tr("De la serie \(s.name), número \(v.formatted(.number.locale(Language.locale)))")))
        }
        let byAuthor: [[Suggestion]] = shelves.map { s in
            let often = (times[s.author] ?? 0) >= 3
            return ranked(s.items.filter { open($0) }).map { .init(book: $0, reason: $0.series != nil && $0.volume == 1 ? tr("Empieza una serie de \(s.author)") : tr("Más de \(s.author)") + (often ? tr(", que lees a menudo") : "")) }
        }
        func byGenre(_ names: [String], _ pages: [BookPage?], _ reason: (String) -> String) -> [[Suggestion]] {
            zip(names, pages).map { c, r in
                var people = Set<String>()
                // One of each author, none of them given up on.
                return ranked((r?.items ?? []).filter { open($0) && !hidden.contains($0.id) && !$0.authors.contains { (authors.score[$0] ?? 0) < 0 } })
                    .filter { b in b.authors.first.map { people.insert($0).inserted } ?? true }.map { .init(book: $0, reason: reason(c)) }
            }
        }

        var out: [Suggestion] = [], share: [String: Int] = [:]
        func take(_ s: Suggestion) -> Bool {
            guard fresh(s.book), !s.book.authors.contains(where: { share[$0, default: 0] >= 3 }) else { return false }
            note(s.book)
            for a in s.book.authors { share[a, default: 0] += 1 }
            out.append(s)
            return true
        }
        /// Takes turns: one of a series, one of an author, one of a genre, and the next time another author and another genre.
        func deal(_ kinds: [[[Suggestion]]], each: Int) {
            var hands = kinds.map { $0.map { ArraySlice($0) } }, turn = kinds.map { _ in 0 }, taken = kinds.map { $0.map { _ in 0 } }
            var idle = 0
            while out.count < limit, idle < max(1, hands.count) {
                idle = 0
                for k in hands.indices {
                    var done = false
                    for _ in hands[k].indices where !done && out.count < limit {
                        let i = turn[k] % hands[k].count
                        turn[k] += 1
                        while taken[k][i] < each, !done, let s = hands[k][i].popFirst() { if take(s) { done = true; taken[k][i] += 1 } }
                    }
                    if !done { idle += 1 }
                }
            }
        }
        deal([[next], byAuthor, byGenre(kinds, second) { c in from[c].map { tr("\(called(c)), como otros de \($0)") } ?? tr("Porque lees \(called(c))") }], each: 6)

        // Little or nothing to go by: a bit of what there is most of.
        if out.count < 6, left > 0 {
            let most = genres.filter { isGenre($0.name) && !kinds.contains($0.name) && (categories.score[$0.name] ?? 0) >= 0 }.sorted { ($1.count, $0.name) < ($0.count, $1.name) }.prefix(min(6, left)).map(\.name)
            let more = await ask(most.map { (unread(Query(category: $0)), page($0)) }, books)
            deal([byGenre(most, more) { known.isEmpty ? tr("Para empezar: \(called($0))") : tr("Para variar: \(called($0))") }], each: 3)
        }
        if out.isEmpty, known.isEmpty { deal([[newest.filter { open($0) && ($0.progress ?? 0) == 0 && $0.finished != true }.map { .init(book: $0, reason: tr("Recién llegado a la biblioteca")) }]], each: 10) }
        return out
    }
}

extension API {
    public func suggestions(day: String) async throws -> [Suggestion] { try await suggestions(day: day, hidden: []) }
    /// What to read next. The same all day, as long as nothing else is read. About a dozen questions, most of them at once.
    public func suggestions(day: String, hidden: Set<String>, tastes: Tastes = Tastes()) async throws -> [Suggestion] {
        await suggestions(from: try await history(day: day), day: day, hidden: hidden, tastes: tastes)
    }
    public func suggestions(from h: History, day: String, hidden: Set<String>, tastes: Tastes = Tastes()) async -> [Suggestion] {
        await Suggestions.make(finished: h.finished, reading: h.reading, day: day, hidden: hidden, genres: h.genres, newest: h.newest, tastes: tastes,
                               questions: day.dropFirst(5).hasPrefix("01") ? 6 : 7) { try await books($0, page: $1) }
    }
    /// What has been read and what is being read, the latest first.
    public func history(day: String) async throws -> History {
        var done = Query(), now = Query()
        done.status = .finished; done.sort = .added; now.status = .inProgress; now.sort = .added
        let ended = done, open = now
        // The lists do not say when a book was read; the recap of the year does, and the start page for those in progress.
        let january = day.dropFirst(5).hasPrefix("01"), lastYear = Day.shift(.year, day, -1)
        async let all = books(ended, page: 0), current = books(open, page: 0)
        async let start = try? home(), kinds = try? categories(), year = try? recap(.year, date: day)
        async let before = january ? try? recap(.year, date: lastYear) : nil
        let front: Home? = await start, recaps: [Recap?] = [await year, await before]
        var finished: [Book] = [], reading: [Book] = front?.continueReading ?? []
        for r in recaps { finished += (r?.booksFinished ?? []).reversed() as [Book] } // each tells them in the order they were finished
        finished += try await all.items
        reading += try await current.items
        func once(_ list: [Book]) -> [Book] { var seen = Set<String>(); return list.filter { seen.insert($0.id).inserted } }
        return History(finished: once(finished), reading: once(reading), genres: await kinds ?? [], newest: front?.recentlyAdded ?? [])
    }
}
