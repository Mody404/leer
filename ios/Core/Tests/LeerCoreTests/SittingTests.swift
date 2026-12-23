import XCTest
@testable import LeerCore

final class SittingTests: XCTestCase {
    private func piece(_ seconds: Int, _ from: Double, _ to: Double) -> ReadingSession {
        ReadingSession(id: "s", bookId: "b", day: "2026-01-01", startedAt: 0, endedAt: 0, seconds: seconds, progressFrom: from, progressTo: to)
    }

    func testTellsTheTimeAndTheStretch() {
        var s = Sitting()
        s.add(piece(600, 0.34, 0.36)); s.add(piece(480, 0.36, 0.38))
        XCTAssertEqual(s.words, "Has leído 18 min, del 34 % al 38 %")
    }
    func testAShortLookSaysNothing() {
        var s = Sitting()
        XCTAssertNil(s.words)
        s.add(piece(119, 0.1, 0.2))
        XCTAssertNil(s.words)
        s.add(piece(1, 0.2, 0.2))
        XCTAssertNotNil(s.words)
    }
    /// The same percentage twice says nothing, and going back is not a stretch read.
    func testOnlyTheTimeWhenItDidNotMoveOn() {
        var s = Sitting()
        s.add(piece(300, 0.341, 0.343))
        XCTAssertEqual(s.words, "Has leído 5 min")
        s.add(piece(300, 0.343, 0.2))
        XCTAssertEqual(s.words, "Has leído 10 min")
    }
    func testAJumpIsNotReading() {
        var s = Sitting()
        s.add(piece(300, 0.1, 0.8)); s.jumped = true
        XCTAssertEqual(s.words, "Has leído 5 min")
    }
}

final class TypedTests: XCTestCase {
    func testPercentagesAsPeopleWriteThem() {
        XCTAssertEqual(Typed.percent("45"), 0.45)
        XCTAssertEqual(Typed.percent("45,5")!, 0.455, accuracy: 0.00001)
        XCTAssertEqual(Typed.percent("45.5%")!, 0.455, accuracy: 0.00001)
        XCTAssertEqual(Typed.percent(" 45 % "), 0.45)
        XCTAssertEqual(Typed.percent("45\u{A0}%"), 0.45)
        XCTAssertEqual(Typed.percent("0"), 0); XCTAssertEqual(Typed.percent("100"), 1)
        XCTAssertEqual(Typed.percent("٤٥"), 0.45)
    }
    func testWhatIsNotAPercentage() {
        for s in ["", " ", "%", "abc", "101", "-3", "4 5", "1e1", "nan", "inf", "4,5,6", "45%%", "0x10", ","] { XCTAssertNil(Typed.percent(s), s) }
    }
    func testPages() {
        XCTAssertEqual(Typed.page("7", of: 12), 7); XCTAssertEqual(Typed.page(" 12 ", of: 12), 12)
        for s in ["", "0", "13", "-1", "7,5", "siete", "99999999999999999999"] { XCTAssertNil(Typed.page(s, of: 12), s) }
    }
}

final class ComebackTests: XCTestCase {
    private let day: Int64 = 86_400_000
    func testOfferedAfterThreeDays() {
        let now = 1000 * day
        func p(_ days: Double, _ progress: Double = 0.4, finished: Bool = false) -> Position { Position(location: "x", progress: progress, updatedAt: now - Int64(days * Double(day)), finished: finished) }
        XCTAssertTrue(Comeback.isDue(p(3), now: now)); XCTAssertTrue(Comeback.isDue(p(400), now: now))
        XCTAssertFalse(Comeback.isDue(p(2.9), now: now))
        XCTAssertFalse(Comeback.isDue(p(5, 0.01), now: now))
        XCTAssertFalse(Comeback.isDue(p(5, finished: true), now: now))
        XCTAssertFalse(Comeback.isDue(nil, now: now))
        // Without a moment it is not known when it was.
        XCTAssertFalse(Comeback.isDue(Position(location: "x", progress: 0.4, updatedAt: 0), now: now))
    }
}
