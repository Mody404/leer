import XCTest
@testable import LeerCore

final class PageTests: XCTestCase {
    private func taps(_ list: [(Double, Double)], bars: Bool = false, rules: TapRun.Rules = .init()) -> [TapRun.Outcome] {
        var run = TapRun(), shown = bars
        return list.map { t, x in
            let o = run.tap(at: t, x: x, y: 300, width: 400, barsShown: shown, rules: rules)
            if let b = o.bars { shown = b }
            return o
        }
    }
    func testASingleTap() {
        XCTAssertEqual(taps([(0, 20), (2, 200), (4, 200), (6, 390)]), [.init(turn: -1), .init(bars: true), .init(bars: false), .init(turn: 1)])
        XCTAssertEqual(taps([(0, 390)], bars: true), [.init(bars: false)])
        XCTAssertEqual(taps([(0, 390)], rules: .init(turnsPages: false)), [.init(bars: true)])
    }
    func testOneHandGoesForwardWhicheverTheDirectionOfTheBook() {
        XCTAssertEqual(taps([(0, 20), (2, 390)], rules: .init(oneHand: true)).map(\.turn), [1, 1])
        XCTAssertEqual(taps([(0, 20), (2, 390)], rules: .init(oneHand: true, rightToLeft: true)).map(\.turn), [-1, -1])
    }
    func testWiderSides() {
        XCTAssertEqual(taps([(0, 150)], rules: .init(side: 0.45)).map(\.turn), [-1])
        XCTAssertEqual(taps([(0, 150)], rules: .init(side: 0.2)), [.init(bars: true)])
    }
    func testTwoTapsBringTheBarsAndLeaveThePage() {
        XCTAssertEqual(taps([(0, 380), (0.15, 382)]), [.init(turn: 1), .init(turn: -1, bars: true)])
        XCTAssertEqual(taps([(0, 380), (0.15, 382)], rules: .init(doubleTap: false)).map(\.turn), [1, 1])
    }
    func testManyQuickTapsAreAllCounted() {
        for step in [0.12, 0.2, 0.24, 0.3, 0.5] {
            let out = taps((0..<9).map { (Double($0) * step, 380) })
            XCTAssertEqual(out.reduce(0) { $0 + $1.turn }, 9, "cada \(step)")
            XCTAssertNotEqual(out.last { $0.bars != nil }?.bars, true)
        }
    }
    func testAPairAfterReadingOnItsOwn() {
        XCTAssertEqual(taps([(0, 380), (9, 380), (9.15, 380)]).map(\.turn), [1, 1, -1])
    }

    func testTrail() {
        var t = Trail(limit: 3)
        for n in 1...5 { t.leave("\(n)", label: "Volver a \(n)") }
        t.leave("5", label: "otra vez")
        XCTAssertEqual(t.stops.map(\.location), ["3", "4", "5"])
        XCTAssertEqual(t.stops.last?.label, "otra vez")
        XCTAssertEqual(t.back()?.location, "5")
        XCTAssertEqual(t.back(to: t.stops[0].id)?.location, "3")
        XCTAssertTrue(t.stops.isEmpty)
        XCTAssertNil(t.back())
    }

    func testChapters() {
        let c = ChapterList([("Uno", 0.1), ("Parte", 0.5), ("Dos", 0.5), ("Portada", 0)])
        XCTAssertEqual(c.items.map(\.title), ["Portada", "Uno", "Dos"])
        XCTAssertEqual(c.index(at: 0.1), 1)
        XCTAssertEqual(c.index(at: 0.49), 1)
        XCTAssertEqual(c.end(of: 1), 0.5)
        XCTAssertEqual(c.end(of: 2), 1)
        XCTAssertEqual(c.next(after: 0.2)?.title, "Dos")
        XCTAssertNil(c.next(after: 0.6))
        XCTAssertEqual(c.previous(before: 0.3, slack: 0.01)?.title, "Uno")
        XCTAssertEqual(c.previous(before: 0.505, slack: 0.01)?.title, "Uno")
        XCTAssertNil(c.previous(before: 0, slack: 0.01))
        XCTAssertNil(ChapterList([("Uno", 0.1)]).index(at: 0.05))
        XCTAssertNil(ChapterList([]).index(at: 0.05))
    }
    func testWhereAnAnchorIs() {
        let html = "<html><head><title>xxxxxxxxxx</title></head><body><p>12345</p><h2 class=\"a\" id=\"dos\">67890</h2><a name='tres'/></body></html>"
        XCTAssertEqual(ChapterList.offset(of: "dos", in: html) ?? -1, 0.5, accuracy: 0.001)
        XCTAssertEqual(ChapterList.offset(of: "tres", in: html) ?? -1, 1, accuracy: 0.001)
        XCTAssertNil(ChapterList.offset(of: "cuatro", in: html))
    }

    func testPaceCountsOnlyBelievableReading() {
        var m = PaceMeter()
        XCTAssertNil(m.reach(10, at: 0))
        XCTAssertNil(m.reach(11, at: 40_000))
        XCTAssertNil(m.reach(12, at: 41_000)) // leafed through
        XCTAssertNil(m.reach(13, at: 900_000)) // left on the table
        XCTAssertNil(m.reach(60, at: 940_000)) // a jump
        XCTAssertNil(m.reach(59, at: 980_000)) // back
        for i in 1...3 { XCTAssertNil(m.reach(59 + Double(i), at: 980_000 + Int64(i) * 50_000)) }
        let got = m.reach(63, at: 980_000 + 200_000)
        XCTAssertEqual(got?.positions ?? 0, 5, accuracy: 0.001)
        XCTAssertEqual(got?.seconds ?? 0, 240, accuracy: 0.001)
        XCTAssertNil(m.flush())
        XCTAssertNil(m.reach(64, at: 1_220_000))
        XCTAssertEqual(m.flush()?.positions ?? 0, 1, accuracy: 0.001)
        m.pause()
        XCTAssertNil(m.reach(65, at: 1_260_000))
        XCTAssertNil(m.flush())
    }
    func testMinutesLeft() {
        XCTAssertEqual(PaceMeter.minutes(positions: 10, secondsPerPosition: nil), 9)
        XCTAssertEqual(PaceMeter.minutes(positions: 10, secondsPerPosition: 30), 5)
        XCTAssertEqual(PaceMeter.minutes(positions: 0, secondsPerPosition: 30), 0)
    }

    func testWarmth() {
        XCTAssertEqual(Warmth.tint(0x112233, 0), 0x112233)
        XCTAssertEqual(Warmth.tint(0, 1), 0)
        let w = Warmth.tint(0xFFFFFF, 1)
        XCTAssertEqual(w >> 16, 255)
        XCTAssertGreaterThan(w >> 8 & 255, w & 255)
        XCTAssertEqual([1259, 1260, 0, 419, 420].map { Warmth.isNight($0, from: 21 * 60, to: 7 * 60) }, [false, true, true, true, false])
        XCTAssertEqual([59, 60, 119, 120].map { Warmth.isNight($0, from: 60, to: 120) }, [false, true, true, false])
    }

    func testTimeOfABookIsOnlyToldWhenAllOfItWasSeen() {
        var c = BookClock()
        c.open(at: 0); c.add(600, upTo: 0.2); c.open(at: 0.21); c.add(600, upTo: 1)
        XCTAssertEqual(c.total, 1200)
        c.open(at: 0.5)
        XCTAssertEqual(c.total, 1200)
        var other = BookClock()
        other.open(at: 0); other.add(600, upTo: 0.2); other.open(at: 0.5); other.add(600, upTo: 1)
        XCTAssertNil(other.total)
        var late = BookClock()
        late.open(at: 0.4); late.add(600, upTo: 1)
        XCTAssertNil(late.total)
    }

    func testMargins() {
        var page = [UInt8](repeating: 255, count: 100 * 200)
        for y in 40..<160 { for x in 20..<90 { page[y * 100 + x] = 0 } }
        XCTAssertEqual(PageMargins.edges(pixels: page, width: 100, height: 200), .init(left: 0.2, top: 0.2, right: 0.1, bottom: 0.2))
        XCTAssertNil(PageMargins.edges(pixels: [UInt8](repeating: 255, count: 100), width: 10, height: 10))
        let full = PageMargins.Edges(left: 0, top: 0, right: 0, bottom: 0)
        let a = PageMargins.Edges(left: 0.2, top: 0.1, right: 0.1, bottom: 0.1), b = PageMargins.Edges(left: 0.1, top: 0.12, right: 0.2, bottom: 0.1)
        let m = PageMargins(pages: [full, b, a, nil, a, b])
        XCTAssertNil(m.trim(page: 1))
        XCTAssertEqual(m.trim(page: 2)?.left ?? 0, 0.1 - PageMargins.air, accuracy: 0.0001)
        XCTAssertEqual(m.trim(page: 3)?.left ?? 0, 0.2 - PageMargins.air, accuracy: 0.0001)
        XCTAssertEqual(m.trim(page: 4), m.trim(page: 2)) // blank
    }

    private func book(_ id: String, _ title: String, series: String? = nil, authors: [String] = ["Ana"]) -> Book {
        var b = Book(id: id, title: title, authors: authors); b.series = series; return b
    }
    func testWhatToReadNext() async {
        let here = book("2", "Faro 2", series: "Faro"), saga = [book("10", "Faro 10", series: "Faro"), book("3", "Faro 3", series: "Faro"), book("1", "Faro 1", series: "Faro")]
        let more = [book("2", "Faro 2"), book("9", "Otro")]
        let next = await FollowUp.find(after: here) { q, _ in BookPage(items: q.series != nil ? saga : more, total: 3, page: 0) }
        XCTAssertEqual(next?.book.id, "3")
        XCTAssertEqual(next?.reason, "Sigue la serie Faro")
        let author = await FollowUp.find(after: here) { q, _ in if q.series != nil { throw URLError(.timedOut) }; return BookPage(items: more, total: 2, page: 0) }
        XCTAssertEqual(author?.book.id, "9")
        XCTAssertEqual(author?.reason, "También de Ana")
        let none = await FollowUp.find(after: book("5", "Solo", authors: [])) { _, _ in BookPage(items: [], total: 0, page: 0) }
        XCTAssertNil(none)
    }
    /// In the library each volume has its own series name, so asking for the exact one answers with the book just finished.
    func testTheNextOfASeriesWhoseNamesCarryTheVolume() async {
        let all = [book("a", "Zeta", series: "Faro #1"), book("b", "Alfa", series: "Faro #2"), book("c", "Beta", series: "Faro #3")]
        let ask: @Sendable (Query, Int) async throws -> BookPage = { q, _ in
            let found = all.filter { b in (q.series == nil || b.series == q.series) && q.text.split(separator: " ").allSatisfy { (b.series ?? "").contains($0) } }
            return BookPage(items: q.author != nil ? [] : found, total: found.count, page: 0)
        }
        let next = await FollowUp.find(after: all[0], books: ask), last = await FollowUp.find(after: all[2], books: ask)
        XCTAssertEqual(next?.book.id, "b"); XCTAssertEqual(next?.reason, "Sigue la serie Faro")
        XCTAssertEqual(last?.book.id, "a"); XCTAssertEqual(last?.reason, "De la serie Faro") // the last one: what was skipped
    }
}

final class PaceEndTests: XCTestCase {
    func testWhenTheChapterWouldBeFinished() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(PaceMeter.end(positions: 20, secondsPerPosition: 60, from: now), now.addingTimeInterval(1200))
        XCTAssertNil(PaceMeter.end(positions: 20, secondsPerPosition: nil, from: now))
        XCTAssertNil(PaceMeter.end(positions: 0, secondsPerPosition: 60, from: now))
        XCTAssertNil(PaceMeter.end(positions: -2, secondsPerPosition: 60, from: now))
        XCTAssertNil(PaceMeter.end(positions: 1000, secondsPerPosition: 60, from: now))
    }
}
