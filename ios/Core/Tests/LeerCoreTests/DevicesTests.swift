import XCTest
@testable import LeerCore

/// Two devices, one server, and everything that can go wrong between them.
final class DevicesTests: XCTestCase {
    private var dir: URL!, api: FakeAPI!, store: Store!, sync: Sync!
    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        api = FakeAPI(); store = Store(directory: dir, owner: "a-1"); sync = Sync(store: store, api: api, openWait: .milliseconds(150))
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }
    private let hour: Int64 = 3_600_000
    private func highlight(_ id: String, book: String = "b") -> Mark { Mark(id: id, bookId: book, location: "3", label: "", color: .verde, text: "x") }

    // MARK: Clocks

    /// This device's clock was an hour fast. What it sent is stamped on the server with the right time.
    func testAPlaceSentWithAFastClockDoesNotHideWhatAnotherDeviceReadsLater() async {
        await store.save("b", location: "3", progress: 0.3, at: nowMs() + hour)
        await sync.now()
        api.positions["b"] = Position(location: "9", progress: 0.9, updatedAt: nowMs())
        let o = await sync.open("b")
        XCTAssertEqual(o.position?.location, "9")
    }
    func testAFastClockDoesNotWinOverNewerReading() async {
        api.clockOffset = -hour // the server is an hour behind this device, which read two hours ago
        api.positions["b"] = Position(location: "9", progress: 0.9, updatedAt: nowMs() - 2 * hour) // by the server's clock, one hour ago
        await store.save("b", location: "3", progress: 0.3, at: nowMs() - 2 * hour)
        await sync.now()
        XCTAssertEqual(api.positions["b"]?.location, "9")
    }
    func testASlowClockDoesNotLoseWhatWasJustRead() async {
        api.clockOffset = hour
        api.positions["b"] = Position(location: "2", progress: 0.2, updatedAt: nowMs() + hour / 2) // half an hour ago for the server
        await store.save("b", location: "3", progress: 0.3)
        await sync.now()
        XCTAssertEqual(api.positions["b"]?.location, "3")
    }
    func testTheClockIsRemembered() async {
        api.clockOffset = hour
        await store.save("b", location: "3", progress: 0.3); await sync.now()
        let p = await Store(directory: dir, owner: "a-1").save("c", location: "1", progress: 0.1, at: 5_000_000)
        XCTAssertEqual(p.updatedAt, 5_000_000 + hour)
    }
    func testAMomentFromTheYear2030DoesNotLastUntilThen() async {
        await store.save("b", location: "3", progress: 0.3, at: nowMs() + 30_000 * hour)
        api.clockOffset = 0; await sync.now()
        let p = await store.save("b", location: "4", progress: 0.4)
        XCTAssertLessThan(p.updatedAt, nowMs() + hour)
    }

    // MARK: Places

    /// Opened without connection, a few pages read, and only then does the server answer: the other device was further on.
    func testReadingOfflineKeepsTheWayToWhereTheOtherDeviceWas() async {
        api.positions["b"] = Position(location: "1", progress: 0.1, updatedAt: 1000)
        _ = await sync.open("b")
        api.positions["b"] = Position(location: "9", progress: 0.9, updatedAt: 2000)
        await store.save("b", location: "2", progress: 0.2)
        let later = Sync(store: store, api: api)
        await later.now()
        XCTAssertEqual(api.positions["b"]?.location, "2")
        let o = await later.open("b")
        XCTAssertEqual(o.position?.location, "2")
        XCTAssertEqual(o.previous?.location, "9")
    }
    func testABookFinishedOnAnotherDeviceStaysFinished() async {
        api.positions["b"] = Position(location: "1", progress: 0.1, updatedAt: 1000)
        _ = await sync.open("b")
        api.positions["b"] = Position(location: "9", progress: 1, updatedAt: 2000, finished: true)
        await store.save("b", location: "2", progress: 0.2)
        await Sync(store: store, api: api).now()
        XCTAssertEqual(api.positions["b"]?.finished, true)
        await store.save("b", location: "", progress: 0, finished: false) // but it can still be marked as not read
        await sync.now()
        XCTAssertEqual(api.positions["b"]?.finished, false)
    }
    func testTheServerIsAskedOnlyOnceForEachBook() async {
        _ = await sync.open("b")
        for i in 1...4 { await store.save("b", location: "\(i)", progress: 0.1); await sync.now() }
        XCTAssertEqual(api.asked, 1)
    }
    func testAServerRestoredFromACopyGetsTheProgressBack() async {
        await store.save("b", location: "3", progress: 0.3); await sync.now()
        api.positions["b"] = Position(location: "1", progress: 0.1, updatedAt: 1000)
        let o = await sync.open("b")
        XCTAssertEqual(o.position?.location, "3")
        await sync.now()
        XCTAssertEqual(api.positions["b"]?.location, "3")
        api.positions["b"] = nil
        _ = await sync.open("b"); await sync.now()
        XCTAssertEqual(api.positions["b"]?.location, "3")
    }
    func testARefusedPlaceIsStillWhereTheReaderIs() async {
        api.positions["b"] = Position(location: "1", progress: 0.1, updatedAt: 1000)
        await store.save("b", location: "3", progress: 0.3); api.refuseBook = "b"
        await sync.now()
        let o = await sync.open("b")
        XCTAssertEqual(o.position?.location, "3")
    }

    // MARK: One failure does not hold up the rest

    func testABookTheServerChokesOnDoesNotBlockTheRest() async {
        api.brokenBook = "a"
        await store.save("a", location: "1", progress: 0.1, at: 1); await store.save("b", location: "3", progress: 0.3, at: 2)
        await store.put(highlight("m"))
        await sync.now()
        XCTAssertEqual(api.positions["b"]?.location, "3"); XCTAssertNotNil(api.marks["m"])
        let kept = await store.isDirty("a")
        XCTAssertTrue(kept)
    }
    func testSigningOutHalfwayLosesNothing() async {
        let api = self.api!
        for i in 0..<5 { await store.save("b\(i)", location: "1", progress: 0.1); await store.put(highlight("m\(i)")) }
        api.during = { if api.positions.count == 2 { api.failure = APIError(status: 401, message: "") } }
        await sync.now()
        api.during = nil; api.failure = nil
        await sync.now()
        XCTAssertEqual(api.positions.count, 5); XCTAssertEqual(api.marks.count, 5)
    }

    // MARK: Marks

    func testAMarkRemovedWhileItUploadsDoesNotStay() async {
        let store = self.store!, api = self.api!
        await store.put(highlight("m"))
        api.during = { api.during = nil; await store.remove("m") }
        await sync.now(); await sync.now()
        let shown = await sync.marks("b")
        XCTAssertNil(api.marks["m"]); XCTAssertEqual(shown, [])
    }
    func testAMarkPutBackAfterRemovingItStays() async {
        await store.put(highlight("m")); await sync.now()
        await store.remove("m"); await store.put(highlight("m"))
        await sync.now()
        let shown = await sync.marks("b")
        XCTAssertNotNil(api.marks["m"]); XCTAssertEqual(shown.count, 1)
    }
    /// The list was asked for before the mark got there, and arrives after.
    func testAnOldAnswerDoesNotEraseAMarkJustSent() async {
        let store = self.store!, api = self.api!, sync = self.sync!
        let m = highlight("m")
        api.afterMarks = { api.afterMarks = nil; await store.put(m); await sync.now() }
        let shown = await sync.marks("b")
        XCTAssertEqual(shown, [m])
    }
    func testAnOldAnswerDoesNotBringBackAMarkJustRemoved() async {
        let store = self.store!, api = self.api!, sync = self.sync!
        await store.put(highlight("m")); await sync.now()
        api.afterMarks = { api.afterMarks = nil; await store.remove("m"); await sync.now() }
        let shown = await sync.marks("b")
        XCTAssertEqual(shown, [])
    }
    /// The book has moved in the library, so the server knows nothing of it: the highlights stay here.
    func testMarksTheServerRefusesStayOnTheDevice() async {
        api.refuseBook = "b"
        await store.put(highlight("m")); await sync.now()
        let shown = await sync.marks("b"), again = await Store(directory: dir, owner: "a-1").marks("b")
        XCTAssertEqual(shown.count, 1); XCTAssertEqual(again.count, 1)
    }
    func testASlowServerDoesNotHideTheMarks() async {
        await store.put(highlight("m"))
        api.delay = .seconds(3)
        let start = Date(), shown = await sync.marks("b")
        XCTAssertEqual(shown.count, 1); XCTAssertLessThan(Date().timeIntervalSince(start), 1.5)
    }
    func testLongTextsFitTheWayTheServerCounts() {
        let long = String(repeating: "👩‍👩‍👧‍👦 ", count: 4500)
        var m = Mark(bookId: "b", location: "1", label: long, color: .rosa, text: long)
        m.note = long
        m = m.fitted()
        XCTAssertLessThanOrEqual(m.label.utf16.count, 300); XCTAssertLessThanOrEqual(m.text!.utf16.count, 4000); XCTAssertLessThanOrEqual(m.note!.utf16.count, 4000)
        XCTAssertGreaterThan(m.text!.utf16.count, 3900)
    }

    // MARK: Someone else answering

    /// A proxy with the server down, or the page of a hotel's wifi: neither is a "no" from the server.
    func testOnlyTheServerItselfCanRefuse() {
        XCTAssertTrue(API.failure(404, Data(#"{"message":"Ese libro no existe"}"#.utf8)).isFinal)
        XCTAssertFalse(API.failure(404, Data("<html>404 page not found</html>".utf8)).isFinal)
        XCTAssertFalse(API.failure(403, Data()).isFinal)
        XCTAssertFalse(API.failure(401, Data(#"{"message":"Sesión no válida"}"#.utf8)).isFinal)
    }
    func testAWifiSignInPageIsNotASavedMark() throws {
        XCTAssertThrowsError(try API.confirm(Data("<html>Acepta las condiciones</html>".utf8)))
        XCTAssertNoThrow(try API.confirm(Data(#"{"ok":true}"#.utf8)))
    }
    func testTheServersClockIsReadFromItsAnswers() {
        XCTAssertEqual(ServerClock.offset(date: "Tue, 22 Dec 2026 22:00:00 GMT", now: 1_798_000_000_000).map { $0 / 1000 }, 1_797_976_800 - 1_798_000_000)
        XCTAssertNil(ServerClock.offset(date: "ayer", now: 0))
    }
}

final class TimeTests: XCTestCase {
    private let madrid = TimeZone(identifier: "Europe/Madrid")!
    private func at(_ s: String) -> Int64 { let f = ISO8601DateFormatter(); return Int64(f.date(from: s)!.timeIntervalSince1970 * 1000) }

    func testReadingAcrossMidnightCountsForBothDays() {
        var t = Tracker(bookId: "b", timeZone: madrid)
        var out: [ReadingSession] = []
        let start = at("2026-12-22T22:50:00Z") // ten to midnight in Madrid
        for i in 0...20 { if let s = t.activity(0.1, at: start + Int64(i) * 60_000) { out.append(s) } }
        if let s = t.stop(at: start + 20 * 60_000) { out.append(s) }
        XCTAssertEqual(out.map(\.day), ["2026-12-22", "2026-12-23"])
        XCTAssertEqual(out.map(\.seconds).reduce(0, +), 20 * 60)
    }
    func testAClockSetBackDoesNotLoseTheTimeRead() {
        var t = Tracker(bookId: "b", timeZone: madrid)
        _ = t.activity(0.1, at: 10_000_000)
        _ = t.activity(0.2, at: 10_100_000)
        _ = t.activity(0.2, at: 6_000_000) // an hour back
        let s = t.stop(at: 6_050_000)
        XCTAssertEqual(s?.seconds, 150)
        XCTAssertGreaterThanOrEqual((s?.endedAt ?? 0) - (s?.startedAt ?? 0), 150_000) // the server does not believe less
    }
    func testAPageWithoutAPlaceDoesNotSpoilTheTime() throws {
        var t = Tracker(bookId: "b")
        _ = t.activity(.nan, at: 0)
        let s = t.stop(at: 60_000)
        XCTAssertNoThrow(try JSONEncoder().encode(s))
    }
    func testDaysAreRightWhenTheClocksChange() {
        XCTAssertEqual(Day.of(at("2026-03-29T00:30:00Z"), madrid), "2026-03-29")
        XCTAssertEqual(Day.of(at("2026-03-29T21:59:00Z"), madrid), "2026-03-29")
        XCTAssertEqual(Day.of(at("2026-10-25T22:59:00Z"), madrid), "2026-10-25")
        XCTAssertEqual(Day.of(at("2026-10-25T23:00:00Z"), madrid), "2026-10-26")
        XCTAssertEqual(Day.between("2026-03-28", "2026-03-30").count, 3)
    }
    func testTheRecapAsksWithTheHourOfThatDate() {
        XCTAssertEqual(Day.offset("2026-07-01", madrid), 120)
        XCTAssertEqual(Day.offset("2026-12-22", madrid), 60)
    }
}
