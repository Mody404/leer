import XCTest
@testable import LeerCore

/// Suggestions over a library like the real one: the volume inside the name of the series, and most books in folders by year.
final class TasteTests: XCTestCase {
    private final class Counter: @unchecked Sendable { let lock = NSLock(); var n = 0; var asked: [Query] = []; func add(_ q: Query) { lock.lock(); n += 1; asked.append(q); lock.unlock() } }
    private let count = Counter()
    private func book(_ id: String, _ title: String, _ author: String, _ category: String = "2025", series: String? = nil, progress: Double? = nil, format: BookFormat = .epub) -> Book {
        var b = Book(id: id, title: title, authors: [author], category: category, format: format); b.series = series; b.progress = progress; return b
    }
    /// Answers like the server: exact author, series and category; words anywhere in title, author or series; 60 a page.
    private func shelf(_ all: [Book], started: [Book], failing: String? = nil) -> @Sendable (Query, Int) async throws -> BookPage {
        let gone = Set(started.map(\.id)), count = self.count
        return { q, page in
            count.add(q)
            if let failing, q.author == failing || q.category == failing { throw URLError(.timedOut) }
            var r = all
            if let a = q.author { r = r.filter { $0.authors.contains(a) } }
            if let s = q.series { r = r.filter { $0.series == s } }
            if let c = q.category { r = r.filter { $0.category == c } }
            if !q.text.isEmpty { let words = q.text.lowercased().split(separator: " "); r = r.filter { b in let t = "\(b.title) \(b.authors) \(b.series ?? "")".lowercased(); return words.allSatisfy { t.contains($0) } } }
            if q.status == .notStarted { r = r.filter { !gone.contains($0.id) } }
            r.sort { $0.title < $1.title }
            return BookPage(items: Array(r.dropFirst(page * 60).prefix(60)), total: r.count, page: page)
        }
    }
    private func ideas(finished: [Book] = [], reading: [Book] = [], _ all: [Book], hidden: Set<String> = [], day: String = "2026-12-22", genres: [LeerCore.Category] = [], newest: [Book] = [], failing: String? = nil) async -> [Suggestion] {
        await Suggestions.make(finished: finished, reading: reading, day: day, hidden: hidden, genres: genres, newest: newest, books: shelf(all, started: finished + reading, failing: failing))
    }

    func testSeriesNamesCarryTheVolume() {
        func s(_ t: String) -> String { let s = Series(t); return "\(s.name)|\(s.number.map { "\($0)" } ?? "-")" }
        XCTAssertEqual(s("Inspectora Lottie Parker #14"), "Inspectora Lottie Parker|14.0")
        XCTAssertEqual(s("Prometheus 1"), "Prometheus|1.0")
        XCTAssertEqual(s("Faros, libro 2"), "Faros|2.0")
        XCTAssertEqual(s("Faros nº 2,5"), "Faros|2.5")
        XCTAssertEqual(s("Faros 1-3"), "Faros|1.0")
        XCTAssertEqual(s("Faros III"), "Faros|3.0")
        XCTAssertEqual(s("Caballerías"), "Caballerías|-")
        XCTAssertEqual(s("1984"), "1984|-")
        XCTAssertEqual(s("Los 40 principales"), "Los 40 principales|-")
        XCTAssertEqual(Series("LOTTIE  Párker 2").key, Series("Lottie Parker #7").key)
    }
    func testTheNextVolumeIsFoundEvenThoughEachHasItsOwnSeriesName() async {
        let read = [book("3", "Rostros", "Ibon", series: "Ane Cestero 3")]
        let all = read + [book("5", "Cinco", "Ibon", series: "Ane Cestero 5"), book("10", "Diez", "Ibon", series: "Ane Cestero 10"), book("4", "Zeta", "Ibon", series: "Ane Cestero #4"), book("1", "Aa", "Ibon", series: "Ane Cestero 1")]
        let s = await ideas(finished: read, all)
        XCTAssertEqual(s.map(\.book.id), ["4"])
        XCTAssertEqual(s.first?.reason, "Sigue la serie Ane Cestero")
    }
    func testTheSameSeriesUnderALongerName() async {
        let read = [book("1", "Uno", "Patricia", series: "Lottie Parker 1")]
        let s = await ideas(finished: read, read + [book("2", "Dos", "Patricia", series: "Inspectora Lottie Parker #2"), book("3", "Tres", "Patricia", series: "Inspectora Lottie Parker #3")])
        XCTAssertEqual(s.map(\.book.id), ["2"])
    }
    func testASeriesWhoseAuthorHasTooManyBooksIsLookedForByName() async {
        let read = [book("1", "Uno", "Ana", series: "Zafiro 1")]
        let s = await ideas(finished: read, read + (0..<90).map { book("n\($0)", "Aaa \($0)x", "Ana", series: "Otra\($0) 5") } + [book("2", "Zzz", "Ana", series: "Zafiro 2")])
        XCTAssertEqual(s.map(\.book.id), ["2"])
    }
    func testAGapInTheSeriesIsNotCalledTheNext() async {
        let read = [book("1", "Uno", "Ibon", series: "Ane 1")]
        let s = await ideas(finished: read, read + [book("4", "Cuatro", "Ibon", series: "Ane 4")])
        XCTAssertEqual(s.map(\.reason), ["De la serie Ane, número 4"])
    }
    func testSeveralOfOneSeriesInProgressGiveOneSuggestion() async {
        let reading = [book("2", "Dos", "Ibon", series: "Ane 2", progress: 0.4), book("1", "Uno", "Ibon", series: "Ane 1", progress: 0.8), book("3", "Tres", "Ibon", series: "Ane 3", progress: 0.2)]
        let s = await ideas(reading: reading, reading + (4...8).map { book("\($0)", "T\($0)", "Ibon", series: "Ane \($0)") })
        XCTAssertEqual(s.map(\.book.id), ["4"])
    }
    func testANewSeriesStartsAtTheBeginning() async {
        let read = [book("x", "Suelta", "Ibon", "Thriller")]
        let all = read + [book("4", "Aaa", "Ibon", series: "Ane 4"), book("1", "Zzz", "Ibon", series: "Ane 1"), book("7", "Bbb", "Ibon", series: "Otra 7"),
                          book("g4", "Abc", "Eva", "Thriller", series: "Eva 4"), book("g1", "Xyz", "Leo", "Thriller", series: "Leo 1")]
        let s = await ideas(finished: read, all)
        XCTAssertEqual(Set(s.map(\.book.id)), ["1", "g1"])
        XCTAssertEqual(s.first { $0.book.id == "1" }?.reason, "Empieza una serie de Ibon")
    }
    func testAuthorsReadMoreAndLatelyComeFirst() async {
        // Ten authors, only some can be asked about. "Mucho" was read three times, "Ayer" yesterday.
        var read = [book("r0", "Ayer uno", "Ayer")]
        for i in 0..<8 { read.append(book("s\(i)", "Suelto \(i)", "Antes \(i)")) }
        for i in 0..<3 { read.append(book("m\(i)", "Mucho \(i) x", "Mucho")) }
        let all = read + ["Ayer", "Mucho"].map { book("n\($0)", "Nuevo de \($0)", $0) } + (0..<8).map { book("n\($0)", "Nuevo \($0)", "Antes \($0)") }
        let s = await ideas(finished: read, all)
        XCTAssertEqual(Set(s.prefix(2).map(\.book.id)), ["nAyer", "nMucho"])
        XCTAssertFalse(s.contains { $0.book.id == "n7" })
        XCTAssertEqual(s.first { $0.book.id == "nMucho" }?.reason, "Más de Mucho, que lees a menudo")
    }
    func testWhatWasDroppedEarlyCountsAgainst() async {
        let reading = [book("a", "A", "Ana", progress: 0.5), book("b", "B", "Eva", progress: 0.6), book("c", "C", "Leo", progress: 0.4), book("d", "D", "Pesado", "Terror", series: "Lenta 1", progress: 0.03)]
        let s = await ideas(reading: reading, reading + [book("e", "E", "Pesado", "Terror", series: "Lenta 2"), book("f", "F", "Pesado"), book("g", "G", "Ana")])
        XCTAssertEqual(s.map(\.book.id), ["g"])
    }
    func testTheSameBookInAnotherFileIsNotNew() async {
        let read = [book("1", "El ladrón de rostros", "J. K. Martín", "Misterio"), book("2", "Mareas: una novela del norte", "Eva", "Misterio")]
        let all = read + [book("1b", "EL LADRON DE ROSTROS (1)", "J.K. Martin", "Misterio"), book("1c", "El ladrón de rostros (Spanish Edition)", "J. K. Martín"), book("2b", "Mareas", "Eva"),
                          book("3", "Mareas", "Otro Distinto", "Misterio"), book("4", "Bruma", "Leo", "Misterio"), book("4b", "Bruma: thriller", "Leo", "Misterio")]
        let s = await ideas(finished: read, all)
        XCTAssertEqual(s.count, 2)
        XCTAssertTrue(s.contains { $0.book.id == "3" }); XCTAssertTrue(s.contains { $0.book.id.hasPrefix("4") })
    }
    func testBooksInTheLanguageThePersonReadsGoFirst() async {
        let read = [book("1", "La sombra del viento", "Carlos"), book("2", "El juego de los dioses", "Carlos")]
        let all = read + [book("en", "The Shadow of the Wind and the Sea", "Carlos"), book("en2", "The Prince of Mist", "Carlos"), book("en3", "The Watcher in the Shadows", "Carlos"), book("es", "Las luces de septiembre", "Carlos")]
        let s = await ideas(finished: read, all)
        XCTAssertEqual(s.first?.book.id, "es")
    }
    func testOfTwoCopiesOfTheNextVolumeTheOneInTheReadersLanguage() async {
        let read = [book("1", "El faro de la isla", "Ana", series: "Faros 1")]
        let s = await ideas(finished: read, read + [book("2en", "The house of the sea", "Ana", series: "Faros 2"), book("2es", "La casa del mar", "Ana", series: "Faros 2")])
        XCTAssertEqual(s.map(\.book.id), ["2es"])
    }
    func testThereIsAMixAndNoAuthorFillsIt() async {
        let read = [book("r1", "Uno", "Ana", "Romántico"), book("r2", "Dos", "Eva", "Thriller")]
        var all = read
        for a in ["Ana", "Eva"] { for i in 0..<30 { all.append(book("\(a)\(i)", "Obra \(a) \(i)x", a)) } }
        for i in 0..<50 { all.append(book("g\(i)", "Romance \(i)x", "Autora \(i % 25)", "Romántico")); all.append(book("t\(i)", "Crimen \(i)x", "Autor \(i % 25)", "Thriller")) }
        let s = await ideas(finished: read, all)
        XCTAssertGreaterThanOrEqual(s.count, 12); XCTAssertLessThanOrEqual(s.count, 20)
        for (_, l) in Dictionary(grouping: s, by: { $0.book.authors[0] }) { XCTAssertLessThanOrEqual(l.count, 3) }
        XCTAssertGreaterThanOrEqual(Set(s.prefix(4).map { $0.book.authors[0] }).count, 4)
    }
    func testSomeoneWhoHasReadNothingGetsTheBeginningOfThings() async {
        let all = (0..<300).map { i in book("\(i)", "Libro \(i)x", "Autor \(i)", ["Romántico", "Thriller", "2025", "update"][i % 4], series: i % 8 == 0 ? "Saga\(i) 4" : nil) }
        let genres = [LeerCore.Category(name: "2025", count: 75), .init(name: "update", count: 75), .init(name: "Romántico", count: 75), .init(name: "Thriller", count: 75)]
        let s = await ideas(all, genres: genres)
        XCTAssertGreaterThanOrEqual(s.count, 6)
        XCTAssertEqual(Set(s.map(\.reason)), ["Para empezar: Romántico", "Para empezar: Thriller"])
        XCTAssertFalse(s.contains { $0.book.series != nil })
        let bare = await ideas(all, newest: [all[1], all[2]])
        XCTAssertEqual(bare.map(\.reason), ["Recién llegado a la biblioteca", "Recién llegado a la biblioteca"])
    }
    func testHiddenOnesStayOutAndTheRestStaysPut() async {
        let read = [book("r1", "Uno", "Ana", "Romántico", series: "Faros 1")]
        let all = read + [book("n", "Next", "Ana", series: "Faros 2"), book("n3", "Third", "Ana", series: "Faros 3")] + (0..<70).map { book("g\($0)", "Romance \($0)x", "Autora \($0)", "Romántico") }
        let before = await ideas(finished: read, all), again = await ideas(finished: read, all)
        XCTAssertEqual(before, again)
        XCTAssertEqual(before.first?.book.id, "n")
        let out = before[1].id, after = await ideas(finished: read, all, hidden: [out, "n"])
        XCTAssertFalse(after.contains { [out, "n", "n3"].contains($0.id) }) // not wanting the second is not wanting the third
        XCTAssertGreaterThanOrEqual(Set(after.map(\.id)).intersection(before.map(\.id)).count, before.count - 2)
        let tomorrow = await ideas(finished: read, all, day: "2026-12-23")
        XCTAssertNotEqual(before, tomorrow)
    }
    func testAFailureOnlyLeavesItsPartOut() async {
        let read = [book("r1", "Uno", "Ana", "Humor"), book("r2", "Dos", "Eva", "Humor")]
        let s = await ideas(finished: read, read + [book("a", "Aa", "Ana"), book("e", "Ee", "Eva"), book("h", "Hh", "Leo", "Humor")], failing: "Ana")
        XCTAssertEqual(Set(s.map(\.book.id)), ["e", "h"])
    }
    func testFewQuestionsHoweverMuchWasRead() async {
        let read = (0..<60).map { book("\($0)", "Libro \($0)x", "Autor \($0)", ["Humor", "Terror", "Histórico", "Thriller", "Cocina"][$0 % 5], series: "Serie\($0) 1") }
        _ = await ideas(finished: read, read, genres: [LeerCore.Category(name: "Humor", count: 500)])
        XCTAssertLessThanOrEqual(count.n, 7) // and five before, for what has been read
    }

    func testWhatIsLikedWeighsAndWhatIsNotLikedCounts() async {
        func b(_ id: String, _ t: String, _ a: String, _ s: String? = nil) -> Book { book(id, t, a, series: s) }
        let read = [b("a1", "Uno", "Ana Ruiz", "Faros #1"), b("c1", "Tres", "Marta Gil", "Mareas #1")]
        let all = read + [b("a2", "Dos", "Ana Ruiz", "Faros #2"), b("a3", "Suelto", "Ana Ruiz"), b("c2", "Cuatro", "Marta Gil", "Mareas #2"), b("e1", "Cinco", "Eva Sol"), b("e2", "Seis", "Eva Sol")]
        let ask = shelf(all, started: read)
        let t = Tastes(liked: [all[5]], disliked: [read[0]])
        let out = await Suggestions.make(finished: read, reading: [], day: "2026-12-22", tastes: t, books: ask)
        let ids = out.map(\.id)
        XCTAssertFalse(ids.contains("a2") || ids.contains("a3"), "ni la serie ni el autor de lo que no gustó: \(ids)")
        XCTAssertTrue(ids.contains("c2"))
        XCTAssertTrue(ids.contains("e2"), "más del autor de un libro que gusta sin haberlo leído aquí: \(ids)")
    }
}
