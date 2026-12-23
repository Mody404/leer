import XCTest
@testable import LeerCore

final class UpnextTests: XCTestCase {
    private func b(_ id: String, _ title: String, _ series: String? = nil, author: String = "Ana Ruiz", progress: Double? = nil, done: Bool? = nil, readAt: Double? = nil, _ format: BookFormat = .epub) -> Book {
        var b = Book(id: id, title: title, authors: [author], format: format)
        b.series = series; b.progress = progress; b.finished = done; b.readAt = readAt
        return b
    }
    private struct Down: Error {}
    private actor Asked { var names: [String] = []; func add(_ n: String) { names.append(n) } }

    // MARK: The series that were read

    func testTheLatestSeriesGoesFirstAndEachOnlyOnce() {
        let done = [b("a1", "A", "Mar 1", done: true, readAt: 10), b("b1", "B", "Sol 1", done: true, readAt: 50), b("a2", "C", "Mar 2", done: true, readAt: 90), b("x", "Suelto", done: true, readAt: 99), b("c", "D", "Luna 1", done: true)]
        XCTAssertEqual(Sequels.last(finished: done, reading: []).map(\.id), ["a2", "b1", "c"], "sin fecha, al final")
        XCTAssertEqual(Sequels.last(finished: done, reading: [], limit: 1).map(\.id), ["a2"])
    }
    func testASeriesBeingReadIsLeftOut() {
        let done = [b("a1", "A", "Mar 1", done: true, readAt: 10), b("b1", "B", "Sol 1", done: true, readAt: 50)]
        XCTAssertEqual(Sequels.last(finished: done, reading: [b("b2", "E", "sol #2", progress: 0.1)]).map(\.id), ["a1"])
    }

    // MARK: The next one

    func testTheNextUnread() {
        let all = [b("1", "A", "Mar 1", done: true), b("2", "B", "Mar 2", done: true), b("3", "C", "Mar 3"), b("4", "D", "Mar 4")]
        XCTAssertEqual(Sequels.next(after: all[0], in: all)?.id, "3")
        XCTAssertNil(Sequels.next(after: all[0], in: Array(all.prefix(2))), "leída entera")
    }
    func testNothingWhileAnotherOfThemIsHalfRead() {
        let all = [b("1", "A", "Mar 1", done: true), b("2", "B", "Mar 2"), b("3", "C", "Mar 3", progress: 0.4)]
        XCTAssertNil(Sequels.next(after: all[0], in: all))
    }
    /// The same volume in another file is not what comes next.
    func testACopyOfWhatWasReadIsNotNext() {
        let all = [b("1", "La marea", "Mar 1", done: true), b("1p", "La marea", "Mar 1", .pdf), b("2", "El norte", "Mar 2")]
        XCTAssertEqual(Series.next(after: all[0], in: all)?.id, "2"); XCTAssertEqual(Sequels.next(after: all[0], in: all)?.id, "2")
        // Though the list still says it has not been finished.
        let late = [b("1", "La marea", "Mar 1", progress: 0.9), all[1], all[2]]
        XCTAssertEqual(Series.next(after: late[0], in: late)?.id, "2")
        XCTAssertNil(Series.next(after: all[0], in: Array(all.prefix(2))))
    }
    func testAnotherFileOfAFinishedBookHoldsNothingUp() {
        let all = [b("1", "La marea", "Mar 1", done: true), b("1p", "La marea", "Mar 1", progress: 0.1, .pdf), b("2", "El norte", "Mar 2")]
        XCTAssertEqual(Sequels.next(after: all[0], in: all)?.id, "2")
    }
    func testOfTwoFilesOfTheNextTheEpub() {
        let all = [b("1", "La marea", "Mar 1", done: true), b("2a", "El norte", "Mar 2", .pdf), b("2b", "El norte", "Mar 2")]
        XCTAssertEqual(Sequels.next(after: all[0], in: all)?.id, "2b")
    }

    // MARK: Asking

    func testAsksAboutAFewAndKeepsTheOrder() async {
        let done = (0..<12).map { b("s\($0)", "Uno \($0)", "Serie\("abcdefghijkl".map(String.init)[$0]) 1", done: true, readAt: Double(100 - $0)) }
        let asked = Asked()
        let r = await Sequels.find(finished: done, reading: []) { name in
            await asked.add(name)
            let one = done.first { Series.isSame($0.series, name) }!
            return [one, self.b(one.id + "n", "Dos \(name)", "\(name) 2")]
        }
        let n = await asked.names
        XCTAssertEqual(n.count, 8); XCTAssertEqual(r.books.map(\.id), (0..<8).map { "s\($0)n" }); XCTAssertTrue(r.whole)
    }
    func testOneThatFailsOnlyLeavesItsPlaceEmpty() async {
        let done = [b("a", "A", "Mar 1", done: true, readAt: 2), b("b", "B", "Sol 1", done: true, readAt: 1)]
        let r = await Sequels.find(finished: done, reading: []) { name in
            if name == "Mar" { throw Down() }
            return [done[1], self.b("b2", "C", "Sol 2")]
        }
        XCTAssertEqual(r.books.map(\.id), ["b2"]); XCTAssertFalse(r.whole)
    }

    // MARK: Where a series stands

    func testWhereToGoOnInASeries() {
        let one = b("1", "A", "Mar 1"), two = b("2", "B", "Mar 2"), half = b("3", "C", "Mar 3", progress: 0.3)
        XCTAssertEqual(Sequels.current(in: [two, one])?.id, "1")
        XCTAssertEqual(Sequels.current(in: [one, two, half])?.id, "3")
        XCTAssertEqual(Sequels.current(in: [b("1", "A", "Mar 1", done: true), two])?.id, "2")
        XCTAssertNil(Sequels.current(in: [b("1", "A", "Mar 1", done: true)])); XCTAssertNil(Sequels.current(in: []))
    }

    // MARK: Nearly done

    func testNearlyDone() {
        let list = [b("a", "A", progress: 0.75), b("b", "B", progress: 0.97), b("c", "C", progress: 0.74), b("d", "D", progress: 1, done: true), b("e", "E")]
        XCTAssertEqual(Nearly.find(in: list).map(\.id), ["b", "a"])
    }

    // MARK: Days and periods

    /// The 1st of October of 2026 is a Thursday: going on by weeks from it, one lands on the 17th of December, and a week more is past Wednesday the 23rd.
    func testTheSamePeriod() {
        XCTAssertFalse(Day.isSame(.week, "2026-12-17", "2026-12-23")); XCTAssertTrue(Day.isSame(.week, "2026-12-21", "2026-12-27"))
        XCTAssertFalse(Day.isSame(.week, "2026-12-20", "2026-12-21")); XCTAssertTrue(Day.isSame(.week, "2026-12-31", "2027-01-03"))
        XCTAssertTrue(Day.isSame(.month, "2026-12-01", "2026-12-31")); XCTAssertFalse(Day.isSame(.month, "2025-12-01", "2026-12-01"))
        XCTAssertTrue(Day.isSame(.year, "2026-01-01", "2026-12-31")); XCTAssertFalse(Day.isSame(.year, "2026-12-31", "2027-01-01"))
    }

    // MARK: The first screen

    /// An order kept before a part existed goes on as it was, with the new part shown at the end.
    func testAnOldOrderTakesInTheNewPart() {
        let a = Arrangement("meta,-parati,curso", all: ["curso", "meta", "series", "parati"])
        XCTAssertEqual(a.parts.map(\.id), ["meta", "parati", "curso", "series"]); XCTAssertEqual(a.shown, ["meta", "curso", "series"])
        XCTAssertEqual(a.saved, "meta,-parati,curso,series")
    }
}
