import XCTest
@testable import LeerCore

final class PeopleTests: XCTestCase {
    private func b(_ id: String, _ author: String, _ category: String, _ title: String = "", series: String? = nil) -> Book {
        var b = Book(id: id, title: title.isEmpty ? "Libro \(id)" : title, authors: [author], category: category); b.series = series; return b
    }
    private actor Asked { var all: [(String?, Int)] = []; func add(_ q: Query, _ p: Int) { all.append((q.category, p)) } }

    // MARK: Authors alike

    private var ana: [Book] { [b("a1", "Ana Ruiz", "Novela negra"), b("a2", "Ana Ruiz", "Novela negra"), b("a3", "Ana Ruiz", "2025")] }
    private var shelf: [Book] {
        ana + ["Luis Vega", "Marta Gil", "Eva Sanz"].flatMap { n in (0..<2).map { b("\(n)\($0)", n, "Novela negra") } } + [b("s", "Solo Uno", "Novela negra")]
    }
    func testThoseWithSeveralBooksOfTheSameKind() async {
        let list = shelf
        let kin = await Kin.find(author: "Ana Ruiz", books: ana) { _, p in BookPage(items: p == 0 ? list : [], total: list.count, page: p) }
        XCTAssertEqual(Set(kin.map(\.name)), ["Luis Vega", "Marta Gil", "Eva Sanz"], "ni ella misma, ni quien solo tiene uno")
        XCTAssertEqual(kin.first?.shared, ["Novela negra"])
    }
    func testNothingWhenThereAreTooFewToBeOfUse() async {
        let list = shelf.filter { $0.authors != ["Eva Sanz"] }
        let kin = await Kin.find(author: "Ana Ruiz", books: ana) { _, p in BookPage(items: list, total: list.count, page: p) }
        XCTAssertTrue(kin.isEmpty)
    }
    /// Folders by year and "Novela" bring together people who have nothing in common.
    func testAsksNothingWhenTheFoldersSayNothing() async {
        let asked = Asked(), list = shelf
        for c in ["2025", "Novela", ""] {
            let kin = await Kin.find(author: "Ana Ruiz", books: [b("1", "Ana Ruiz", c), b("2", "Ana Ruiz", c)]) { q, p in await asked.add(q, p); return BookPage(items: list, total: 9, page: p) }
            XCTAssertTrue(kin.isEmpty)
        }
        let n = await asked.all.count
        XCTAssertEqual(n, 0)
    }
    func testFewQuestionsWhateverTheSize() async {
        let asked = Asked(), list = shelf
        let mixed = ana + [b("t1", "Ana Ruiz", "Terror"), b("t2", "Ana Ruiz", "Terror"), b("h1", "Ana Ruiz", "Humor"), b("h2", "Ana Ruiz", "Humor")]
        _ = await Kin.find(author: "Ana Ruiz", books: mixed) { q, p in await asked.add(q, p); return BookPage(items: list, total: 6000, page: p) }
        let all = await asked.all
        XCTAssertLessThanOrEqual(all.count, 4); XCTAssertEqual(Set(all.map { "\($0.0 ?? "")\($0.1)" }).count, all.count, "ninguna dos veces")
    }
    /// Two kinds in common say more than one.
    func testMoreInCommonGoesFirst() async {
        let mine = ana + [b("t1", "Ana Ruiz", "Terror"), b("t2", "Ana Ruiz", "Terror")]
        let negra = shelf + [b("c1", "Clara Mar", "Novela negra")], terror = [b("c2", "Clara Mar", "Terror"), b("c3", "Clara Mar", "Terror")]
        let kin = await Kin.find(author: "Ana Ruiz", books: mine) { q, p in let l = q.category == "Terror" ? terror : negra; return BookPage(items: l, total: l.count, page: 0) }
        XCTAssertEqual(kin.first?.name, "Clara Mar"); XCTAssertEqual(kin.first?.shared.count, 2)
    }

    // MARK: Names in what was found

    func testAuthorsAndSeriesThatMatch() {
        let list = [b("1", "Ana Ruiz", "", series: "La costa #1"), b("2", "Ana Ruiz", "", series: "La costa #2"), b("3", "Luis Vega", "", "Ruiz y la costa")]
        XCTAssertEqual(Names.matching("rúiz", in: list), Names(authors: ["Ana Ruiz"], series: []))
        XCTAssertEqual(Names.matching("cost", in: list), Names(authors: [], series: ["La costa"]))
        XCTAssertEqual(Names.matching("ana costa", in: list), Names(authors: [], series: []))
        XCTAssertEqual(Names.matching(" ", in: list), Names(authors: [], series: []))
    }

    // MARK: The days of a month

    func testTheCalendarOfAMonth() {
        // December of 2026 begins on a Tuesday.
        let c = ReadingCalendar(from: "2026-12-01", to: "2026-12-31", read: ["2026-12-02", "2026-12-03", "2026-12-04"], seconds: ["2026-12-01": 40, "2026-12-02": 65 * 60, "2026-12-03": 10 * 60], today: "2026-12-20")
        XCTAssertEqual(c.before, 1); XCTAssertEqual(c.days.count, 31)
        XCTAssertEqual(c.days[0].minutes, nil); XCTAssertEqual(c.days[0].level, 0)
        XCTAssertEqual(c.days[1].minutes, 65); XCTAssertEqual(c.days[1].level, 4)
        XCTAssertEqual(c.days[2].level, 1)
        // Read on another device: that it was read is known, and for how long is not.
        XCTAssertTrue(c.days[3].read); XCTAssertNil(c.days[3].minutes); XCTAssertEqual(c.days[3].level, 1)
        XCTAssertFalse(c.days[4].read); XCTAssertFalse(c.days[4].ahead); XCTAssertTrue(c.days[20].ahead)
    }
    /// Read here a moment ago and not sent yet.
    func testWhatThisDeviceKnowsCountsToo() {
        let c = ReadingCalendar(from: "2026-12-21", to: "2026-12-27", read: [], seconds: ["2026-12-23": 1200], today: "2026-12-23")
        XCTAssertEqual(c.before, 0); XCTAssertTrue(c.days[2].read); XCTAssertEqual(c.days[2].level, 2)
    }
}
