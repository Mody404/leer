import XCTest
@testable import LeerCore

final class SuggestTests: XCTestCase {
    private func book(_ id: String, _ title: String, _ author: String, category: String = "2025", series: String? = nil) -> Book {
        var b = Book(id: id, title: title, authors: [author], category: category); b.series = series; return b
    }
    /// A library that answers like the server: filters by author, series or category, and leaves out what was started.
    private func shelf(_ all: [Book], started: Set<String>) -> @Sendable (Query, Int) async throws -> BookPage {
        { q, page in
            var r = all
            if let a = q.author { r = r.filter { $0.authors.contains(a) } }
            if let s = q.series { r = r.filter { $0.series == s } }
            if let c = q.category { r = r.filter { $0.category == c } }
            if q.status == .notStarted { r = r.filter { !started.contains($0.id) } }
            return BookPage(items: page == 0 ? r : [], total: r.count, page: page)
        }
    }

    func testTheReasonSaysTheGenreInTheLanguageOfTheApp() async {
        defer { Language.set("es", words: [:]) }
        let read = book("1", "Uno", "Ana", category: "Fantasía"), other = book("2", "Dos", "Eva", category: "Fantasía")
        let ask = shelf([read, other], started: ["1"])
        let here = await Suggestions.make(finished: [read], reading: [], day: "2026-07-10", books: ask)
        XCTAssertEqual(here.first?.reason, "Porque lees Fantasía")
        Language.set("en", words: ["Porque lees {}": "Because you read {}", "Fantasía": "Fantasy"])
        let there = await Suggestions.make(finished: [read], reading: [], day: "2026-07-10", books: ask)
        XCTAssertEqual(there.first?.reason, "Because you read Fantasy")
        // A folder that is no genre, or more than one, keeps its own name.
        XCTAssertEqual(Suggestions.called("Club del jueves"), "Club del jueves")
    }

    func testNextInTheSeriesComesFirstThenAuthorThenGenre() async {
        let read = [book("1", "Trilogía 1", "Ana", category: "Terror", series: "Faros")]
        let all = read + [book("3", "Trilogía 10", "Ana", series: "Faros"), book("2", "Trilogía 2", "Ana", series: "Faros"),
                          book("4", "Suelta", "Ana"), book("5", "Miedo", "Eva", category: "Terror"), book("6", "Nada que ver", "Leo", category: "Cocina")]
        let s = await Suggestions.make(finished: read, reading: [], day: "2026-12-22", books: shelf(all, started: ["1"]))
        XCTAssertEqual(s.map(\.book.id), ["2", "4", "5"])
        XCTAssertEqual(s.map(\.reason), ["Sigue la serie Faros", "Más de Ana", "Porque lees Terror"])
    }
    func testFoldersThatAreNotGenresSayNothing() async {
        let read = [book("1", "Uno", "Ana", category: "2025"), book("9", "Nueve", "Ana", category: "update")]
        let s = await Suggestions.make(finished: read, reading: [], day: "2026-12-22", books: shelf(read + [book("2", "Dos", "Eva", category: "2025"), book("3", "Tres", "Eva", category: "update")], started: ["1", "9"]))
        XCTAssertTrue(s.isEmpty)
    }
    func testNothingTwiceAndNothingAlreadyBeingRead() async {
        let reading = [book("1", "Uno", "Ana", category: "Humor", series: "S")]
        let all = reading + [book("2", "Dos", "Ana", category: "Humor", series: "S"), book("2b", "dos", "Ana", category: "Humor")]
        let s = await Suggestions.make(finished: [], reading: reading, day: "2026-12-22", books: shelf(all, started: []))
        XCTAssertEqual(s.map(\.book.id), ["2"])
    }
    func testAnAuthorDoesNotFillTheList() async {
        let read = [book("1", "Uno", "Ana")]
        let s = await Suggestions.make(finished: read, reading: [], day: "2026-12-22", books: shelf(read + (2...30).map { book("\($0)", "T\($0)", "Ana") }, started: ["1"]))
        XCTAssertEqual(s.count, 3)
    }

    func testHighlightStyleTravelsInsideThePlace() {
        var m = Mark(bookId: "b", location: #"{"href":"a.xhtml","locations":{"progression":0.5}}"#, label: "", color: .verde, text: "hola")
        XCTAssertEqual(m.style, .relleno)
        m.style = .ondas
        XCTAssertEqual(m.style, .ondas)
        XCTAssertTrue(m.location.contains("a.xhtml"))
        m.style = .rayas
        XCTAssertEqual(m.style, .rayas)
        var android = Mark(bookId: "b", location: "epubcfi(/6/4!/2)", label: "", color: .verde)
        android.style = .ondas // the Android app has to go on finding it
        XCTAssertEqual(android.location, "epubcfi(/6/4!/2)")
        XCTAssertEqual(android.style, .relleno)
    }

    func testMinutesReadTodaySurviveSending() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(directory: dir, owner: "o")
        await store.add(ReadingSession(id: "s", bookId: "b", day: "2026-12-22", startedAt: 0, endedAt: 1, seconds: 90, progressFrom: 0, progressTo: 0.1))
        await store.sent(["s"])
        let again = Store(directory: dir, owner: "o")
        let today = await again.seconds(on: "2026-12-22"), other = await again.seconds(on: "2026-12-21")
        XCTAssertEqual(today, 90); XCTAssertEqual(other, 0)
    }
    func testAStoreFromTheFirstVersionStillOpens() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try #"{"positions":{"b":{"position":{"location":"3","progress":0.3,"updatedAt":5,"finished":false},"dirty":true}},"marks":{},"uploads":{},"deletions":[],"sessions":[],"replaced":{}}"#.write(to: dir.appendingPathComponent("o.json"), atomically: true, encoding: .utf8)
        let p = await Store(directory: dir, owner: "o").position("b")
        XCTAssertEqual(p?.location, "3")
    }
}
