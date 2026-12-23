import XCTest
@testable import LeerCore

final class ShelvesTests: XCTestCase {
    private func book(_ id: String, _ title: String, _ author: String = "", series: String? = nil, progress: Double? = nil, finished: Bool? = nil) -> Book {
        var b = Book(id: id, title: title, authors: author.isEmpty ? [] : [author])
        b.series = series; b.progress = progress; b.finished = finished
        return b
    }
    private actor Count { var n = 0; func up() { n += 1 } }

    func testSameSeries() {
        XCTAssertTrue(Series.isSame("Inspectora Lottie Parker #14", "inspectora lottie parker #2")); XCTAssertTrue(Series.isSame("Canción de hielo 1", "cancion de hielo"))
        XCTAssertFalse(Series.isSame("Dune", nil)); XCTAssertFalse(Series.isSame("Dune", "Dunas"))
    }
    func testSeriesOrder() {
        let list = [book("c", "Tomo 10", series: "S"), book("a", "Tomo 2", series: "S"), book("b", "Tomo 1", series: "S", finished: true)]
        XCTAssertEqual(Series.sorted(list).map(\.id), ["b", "a", "c"])
        XCTAssertEqual(Series.next(after: list[2], in: list)?.id, "a")
        XCTAssertNil(Series.next(after: list[0], in: list))
        let numbered = [book("x", "Zeta", series: "Saga #1"), book("y", "Alfa", series: "Saga #2")]
        XCTAssertEqual(Series.sorted(numbered).map(\.id), ["x", "y"])
    }
    func testTheNextIsTheOneAlreadyStartedRatherThanTheOneAfter() {
        var half = book("2", "Tomo 2", series: "S 2"); half.progress = 0.4
        let list = [book("1", "Tomo 1", series: "S 1"), half, book("3", "Tomo 3", series: "S 3")]
        XCTAssertEqual(Series.next(after: list[0], in: list)?.id, "2")
    }
    func testLoadsTheWholeSeries() async throws {
        let all = (1...70).map { book("\($0)", "Tomo \($0)", series: "Serie \($0)") } + [book("z", "Serie negra")]
        let found = try await Series.load("Serie 4") { q, p in
            XCTAssertEqual(q.text, "Serie")
            return BookPage(items: Array(all.dropFirst(p * 60).prefix(60)), total: all.count, page: p)
        }
        XCTAssertEqual(found.count, 70); XCTAssertEqual(found.first?.id, "1"); XCTAssertEqual(found.last?.id, "70")
    }
    func testFindsALetter() async throws {
        let titles = (["1984"] + "ABCDEFGHIJKLMNOPQRSTUVWX".flatMap { l in (0..<40).map { "\(l)\(String(format: "%03d", $0))" } } + ["Ágata", "¿Quién?"])
        // The server's order.
        let books = titles.enumerated().map { book("\($0)", $1) }.sorted { Alphabet.key($0.title).lexicographicallyPrecedes(Alphabet.key($1.title)) }
        let asked = Count()
        @Sendable func page(_ p: Int) async -> BookPage { await asked.up(); return BookPage(items: Array(books.dropFirst(p * 60).prefix(60)), total: books.count, page: p) }
        for l in ["A", "M", "X"] { let s = try await Alphabet.find(l, page: page); XCTAssertEqual(s?.items.first?.title, "\(l)000") }
        let y = try await Alphabet.find("Y", page: page)
        XCTAssertEqual(y?.items.first?.title, "¿Quién?")
        let n = await asked.n
        XCTAssertLessThan(n, 32)
        let none = try await Alphabet.find("Z") { _ in BookPage(items: [self.book("1", "Alfa")], total: 1, page: 0) }
        XCTAssertNil(none)
    }
    func testAnswersOffline() {
        let list = [book("a", "El árbol", "Ana Ruiz", finished: true), book("b", "Marea", "Luis Gil", series: "Árboles", progress: 0.3), book("c", "Niebla", "Ana Ruiz")]
        var q = Query(); q.text = "arbol"
        XCTAssertEqual(q.answer(from: list).map(\.id), ["a", "b"])
        q.text = "ruiz ni"; XCTAssertEqual(q.answer(from: list).map(\.id), ["c"])
        q.text = ""; q.status = .inProgress; XCTAssertEqual(q.answer(from: list).map(\.id), ["b"])
        q.status = .notStarted; XCTAssertEqual(q.answer(from: list).map(\.id), ["c"])
        q.status = .all; q.sort = .author; XCTAssertEqual(q.answer(from: list).map(\.id), ["a", "c", "b"])
        XCTAssertEqual(Query(author: "Ana Ruiz").answer(from: list).count, 2)
    }
    func testRecents() {
        XCTAssertEqual(Recents.adding(" Árbol ", to: ["mar", "arbol"]), ["Árbol", "mar"])
        XCTAssertEqual(Recents.adding("a", to: ["mar"]), ["mar"])
        XCTAssertEqual(Recents.adding("nuevo", to: ["1x", "2x"], limit: 2), ["nuevo", "1x"])
    }
    func testArrangement() {
        var a = Arrangement("b,-a,vieja,b", all: ["a", "b", "c"])
        XCTAssertEqual(a.shown, ["b", "c"]); XCTAssertEqual(a.saved, "b,-a,c")
        a.parts[1].shown = true
        XCTAssertEqual(Arrangement(a.saved, all: ["a", "b", "c"]).shown, ["b", "a", "c"])
        XCTAssertEqual(Arrangement("", all: ["a"]).shown, ["a"])
    }
    func testWriters() {
        let one = Writer.adding([book("1", "A", "Ana", series: "Mar 1"), book("2", "B", "Ana", series: "Mar 2"), book("3", "C")], to: [])
        XCTAssertEqual(one, [Writer(name: "Ana", series: ["Mar"])])
        XCTAssertEqual(Writer.adding([book("4", "D", "Ana", series: "Sol"), book("5", "E", "Luis")], to: one), [Writer(name: "Ana", series: ["Mar", "Sol"]), Writer(name: "Luis", series: [])])
    }
    func testTones() {
        XCTAssertEqual(Tone.contrast(0, 0xFFFFFF), 21, accuracy: 0.01)
        XCTAssertEqual(Tone.readable(0x1F5F93, on: 0xFFFFFF), 0x1F5F93)
        for c in [0xFFFF00, 0xFFFFFF, 0x808080] { XCTAssertGreaterThanOrEqual(Tone.contrast(Tone.readable(c, on: 0xF2F1EE), 0xF2F1EE), 3.5) }
        XCTAssertGreaterThanOrEqual(Tone.contrast(Tone.readable(0x101030, on: 0x161615), 0x161615), 3.5)
        XCTAssertEqual(Tone.over(0xF6C945), 0x141414); XCTAssertEqual(Tone.over(0x2F6B47), 0xFFFFFF)
    }

    // MARK: The order of titles, and what a newer server can do

    func testTitlesInTheOrderPeopleExpect() {
        XCTAssertEqual(["Zorro", "¿Quién?", "Ébano", "…¡Ay!", "ñu", "Élite 2", "¿?"].map(Titles.order), ["zorro", "quien?", "ebano", "ay!", "nu", "elite 2", "¿?"])
        let list = ["Zorro", "¿Quién mató a Ana?", "Ébano", "Casa", "Tomo 10", "Tomo 9", "Élite"].enumerated().map { book("\($0)", $1) }
        XCTAssertEqual(Query().answer(from: list).map(\.title), ["Casa", "Ébano", "Élite", "¿Quién mató a Ana?", "Tomo 9", "Tomo 10", "Zorro"])
    }
    func testLettersInAServerThatSortsAsPeopleDo() async throws {
        var titles = (0..<500).map { "\(["Árbol", "Casa", "¿Dónde", "Élite", "Mar", "Ñandú", "Óxido", "Zorro"][$0 % 8]) \(String(format: "%03d", $0))" }
        titles.sort { Titles.order($0).unicodeScalars.lexicographicallyPrecedes(Titles.order($1).unicodeScalars) }
        let all = titles.enumerated().map { book("\($0)", $1) }
        let page: @Sendable (Int) async throws -> BookPage = { p in
            var r = BookPage(items: Array(all.dropFirst(p * 60).prefix(60)), total: all.count, page: p); r.can = ["fold", "format"]; return r
        }
        for (l, start) in [("A", "Árbol"), ("B", "Casa"), ("D", "¿Dónde"), ("E", "Élite"), ("N", "Ñandú"), ("O", "Óxido"), ("P", "Zorro")] {
            let s = try await Alphabet.find(l, page: page)
            XCTAssertTrue(s?.items.first?.title.hasPrefix(start) == true, "\(l): \(s?.items.first?.title ?? "nada")")
        }
    }
    func testFormatAndStatusTogether() {
        var a = book("a", "Uno"), b = book("b", "Dos"), c = book("c", "Tres")
        a.format = .pdf; b.format = .pdf; b.progress = 0.4; c.progress = 0.4
        var q = Query(); q.format = .pdf
        XCTAssertEqual(q.answer(from: [a, b, c]).map(\.id), ["b", "a"])
        q.status = .inProgress; XCTAssertEqual(q.answer(from: [a, b, c]).map(\.id), ["b"])
        XCTAssertFalse(q.fits(progress: 1, finished: true)); XCTAssertTrue(q.fits(progress: 0.1, finished: false)); XCTAssertFalse(q.fits(progress: nil, finished: nil))
    }
    func testStacksLetGoOfABook() {
        var s = Stacks([book("1", "Mar", "Ana"), book("2", "Mar", "Ana"), book("3", "Sol", "Ana")])
        s.remove(["1", "9"]); XCTAssertEqual(s.list.map(\.id), ["2", "3"]); XCTAssertFalse(s.contains("1")); XCTAssertTrue(s.contains("3"))
        s.add([book("1", "Mar", "Ana")]); XCTAssertEqual(s.list.count, 2); XCTAssertEqual(s.list[0].copies.count, 2)
    }
    func testTheQuickWayFoldsTheSame() {
        for t in ["", "  ", "El Faro", "a-b_c: D (2)", "¿Quién?", "Ángel 3", "--x--", "O'Neill"] {
            let slow = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
            XCTAssertEqual(Titles.fold(t), slow)
        }
    }
}
