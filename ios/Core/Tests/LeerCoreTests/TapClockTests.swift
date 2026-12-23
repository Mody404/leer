import XCTest
@testable import LeerCore

final class TapClockTests: XCTestCase {
    /// The page was busy and told of both taps late, and far apart: they were still a double tap.
    func testTapsCountFromWhenTheFingerWasLifted() {
        var c = TapClock(), run = TapRun()
        let rules = TapRun.Rules()
        c.lifted(at: 10, x: 900, y: 500)
        let first = run.tap(at: c.time(x: 901, y: 500, now: 10.02), x: 901, y: 500, width: 1000, barsShown: false, rules: rules)
        XCTAssertEqual(first.turn, 1)
        c.lifted(at: 10.15, x: 902, y: 501)
        let second = run.tap(at: c.time(x: 902, y: 501, now: 10.9), x: 902, y: 501, width: 1000, barsShown: false, rules: rules)
        XCTAssertEqual(second.bars, true)
    }
    func testBothAlreadyLiftedAreTakenInOrder() {
        var c = TapClock()
        c.lifted(at: 10, x: 900, y: 500); c.lifted(at: 10.2, x: 900, y: 500)
        XCTAssertEqual(c.time(x: 900, y: 500, now: 10.6), 10); XCTAssertEqual(c.time(x: 900, y: 500, now: 10.7), 10.2)
        XCTAssertEqual(c.time(x: 900, y: 500, now: 10.8), 10.8, "cada uno sirve una vez")
    }
    func testOneElsewhereOrFromLongAgoIsNotIt() {
        var c = TapClock()
        c.lifted(at: 10, x: 100, y: 100); XCTAssertEqual(c.time(x: 900, y: 500, now: 10.1), 10.1)
        c.lifted(at: 11, x: 900, y: 500); XCTAssertEqual(c.time(x: 900, y: 500, now: 14), 14)
    }
}
