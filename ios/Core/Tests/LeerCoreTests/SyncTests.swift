import XCTest
@testable import LeerCore

/// A server in memory that can also be offline, slow or stubborn.
final class FakeAPI: SyncAPI, @unchecked Sendable {
    private let lock = NSLock()
    var positions: [String: Position] = [:], marks: [String: Mark] = [:], sessions: [ReadingSession] = [], deleted: [String] = []
    var failure: Error?
    var delay: Duration?
    var refuseBook: String?
    var during: (@Sendable () async -> Void)?
    /// Runs once an answer with marks is on its way back.
    var afterMarks: (@Sendable () async -> Void)?
    var brokenBook: String?
    var clockOffset: Int64?
    var asked = 0
    private func gate() async throws {
        if let d = delay { try await Task.sleep(for: d) }
        if let f = failure { throw f }
    }
    private func locked<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }
    func progress(_ bookId: String) async throws -> Position? { locked { asked += 1 }; try await gate(); return locked { positions[bookId] } }
    func putProgress(_ bookId: String, _ p: Position) async throws -> PutProgressResult {
        try await gate()
        if bookId == brokenBook { throw APIError(status: 500, message: "") }
        if bookId == refuseBook { throw APIError(status: 404, message: "") }
        await during?()
        return locked {
            if let now = positions[bookId], p.updatedAt <= now.updatedAt { return .serverIsNewer(now) }
            positions[bookId] = p; return .saved
        }
    }
    func marks(_ bookId: String) async throws -> [Mark] {
        try await gate()
        let r = locked { marks.values.filter { $0.bookId == bookId } }
        await afterMarks?()
        return r
    }
    func putMark(_ m: Mark) async throws { try await gate(); if m.bookId == refuseBook { throw APIError(status: 404, message: "") }; await during?(); locked { marks[m.id] = m } }
    func deleteMark(_ id: String) async throws { try await gate(); locked { marks[id] = nil; deleted.append(id) } }
    func postSessions(_ s: [ReadingSession]) async throws { try await gate(); XCTAssertLessThanOrEqual(s.count, 200); locked { sessions += s } }
}

final class SyncTests: XCTestCase {
    func testItTriesAgainByItselfWhenTheConnectionComesBack() async throws {
        let s = Sync(store: store, api: api, waits: [.milliseconds(40)])
        api.failure = URLError(.notConnectedToInternet)
        await store.save("b", location: "3", progress: 0.3)
        await s.now()
        XCTAssertNil(api.positions["b"])
        api.failure = nil
        for _ in 0..<50 where api.positions["b"] == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(api.positions["b"]?.location, "3")
    }
    func testWithTheSessionGoneItDoesNotInsist() async throws {
        let s = Sync(store: store, api: api, waits: [.milliseconds(20)])
        api.failure = APIError(status: 401, message: "")
        await store.save("b", location: "3", progress: 0.3)
        await s.now()
        let n = api.asked
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(api.asked, n)
    }
    var dir: URL!, api: FakeAPI!, store: Store!, sync: Sync!
    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        api = FakeAPI(); store = Store(directory: dir, owner: "a-1"); sync = Sync(store: store, api: api, openWait: .milliseconds(150))
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func testReadingSurvivesARestartAndReachesTheServer() async {
        await store.save("b", location: "3", progress: 0.3)
        let again = Store(directory: dir, owner: "a-1")
        let p = await again.position("b")
        XCTAssertEqual(p?.location, "3")
        await Sync(store: again, api: api).now()
        XCTAssertEqual(api.positions["b"]?.location, "3")
        let dirty = await again.isDirty("b")
        XCTAssertFalse(dirty)
    }
    func testPeopleDoNotShareWhatTheyRead() async {
        await store.save("b", location: "3", progress: 0.3)
        let other = await Store(directory: dir, owner: "a-2").position("b")
        XCTAssertNil(other)
    }
    func testOfflineKeepsEverythingAndSendsItLater() async {
        api.failure = URLError(.notConnectedToInternet)
        await store.save("b", location: "3", progress: 0.3)
        await store.put(Mark(id: "m", bookId: "b", location: "3", label: ""))
        await sync.now()
        let opened = await sync.open("b")
        XCTAssertEqual(opened.position?.location, "3")
        api.failure = nil
        await sync.now()
        XCTAssertEqual(api.positions["b"]?.location, "3")
        XCTAssertNotNil(api.marks["m"])
    }
    func testOpensWhereAnotherDeviceLeftOffAndRemembersTheWayBack() async {
        await store.save("b", location: "3", progress: 0.3, at: 1000)
        api.positions["b"] = Position(location: "9", progress: 0.9, updatedAt: 2000)
        let o = await sync.open("b")
        XCTAssertEqual(o.position?.location, "9")
        XCTAssertEqual(o.previous?.location, "3")
        let second = await sync.open("b")
        XCTAssertNil(second.previous)
    }
    func testAnUploadThatLosesIsToldAtTheNextOpening() async {
        await store.save("b", location: "3", progress: 0.3, at: 1000)
        api.positions["b"] = Position(location: "9", progress: 0.9, updatedAt: 2000)
        await sync.now()
        let o = await sync.open("b")
        XCTAssertEqual(o.position?.location, "9")
        XCTAssertEqual(o.previous?.location, "3")
    }
    func testANewerPlaceOnThisDeviceWins() async {
        api.positions["b"] = Position(location: "1", progress: 0.1, updatedAt: 1000)
        await store.save("b", location: "3", progress: 0.3, at: 2000)
        let o = await sync.open("b")
        XCTAssertEqual(o.position?.location, "3")
        XCTAssertNil(o.previous)
    }
    func testASlowServerDoesNotKeepABookClosed() async {
        api.delay = .seconds(5)
        await store.save("b", location: "3", progress: 0.3)
        let start = Date()
        let o = await sync.open("b")
        XCTAssertEqual(o.position?.location, "3")
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }
    func testTurningAPageDuringTheUploadIsNotForgotten() async {
        let store = self.store!, api = self.api!
        await store.save("b", location: "3", progress: 0.3)
        api.during = { api.during = nil; await store.save("b", location: "4", progress: 0.4) }
        await sync.now()
        let dirty = await store.isDirty("b")
        XCTAssertTrue(dirty)
        await sync.now()
        XCTAssertEqual(api.positions["b"]?.location, "4")
    }
    func testARefusedBookDoesNotBlockTheRest() async {
        api.refuseBook = "gone"
        await store.save("gone", location: "1", progress: 0.1)
        await store.save("b", location: "3", progress: 0.3)
        await sync.now()
        XCTAssertEqual(api.positions["b"]?.location, "3")
        let dirty = await store.isDirty("gone")
        XCTAssertFalse(dirty)
    }
    func testAnExpiredSessionLosesNothing() async {
        api.failure = APIError(status: 401, message: "")
        await store.save("b", location: "3", progress: 0.3)
        await sync.now()
        let dirty = await store.isDirty("b")
        XCTAssertTrue(dirty)
    }
    func testANoteEditedDuringTheUploadIsSentAgain() async {
        let store = self.store!, api = self.api!
        var m = Mark(id: "m", bookId: "b", location: "3", label: "", color: .verde, text: "hola", note: "uno")
        await store.put(m)
        m.note = "dos"
        let edited = m
        api.during = { api.during = nil; await store.put(edited) }
        await sync.now(); await sync.now()
        XCTAssertEqual(api.marks["m"]?.note, "dos")
    }
    func testRemovingAHighlightReachesTheServerAndItDoesNotComeBack() async {
        await store.put(Mark(id: "m", bookId: "b", location: "3", label: "", color: .rosa, text: "x"))
        await sync.now()
        api.failure = URLError(.notConnectedToInternet)
        await store.remove("m")
        await sync.now()
        api.failure = nil
        let shown = await sync.marks("b")
        XCTAssertEqual(shown, [])
        await sync.now()
        XCTAssertNil(api.marks["m"])
    }
    func testAnOldServerDoesNotWashOutTheColours() async {
        await store.put(Mark(id: "m", bookId: "b", location: "3", label: "", color: .azul, text: "x", note: "n"))
        await sync.now()
        api.marks["m"]?.color = nil; api.marks["m"]?.text = nil; api.marks["m"]?.note = nil
        let shown = await sync.marks("b")
        XCTAssertEqual(shown.first?.color, .azul)
        XCTAssertEqual(shown.first?.note, "n")
    }
    func testManyReadingSessionsGoInParts() async {
        for i in 0..<450 { await store.add(ReadingSession(id: "\(i)", bookId: "b", day: "2026-01-01", startedAt: 1, endedAt: 2, seconds: 20, progressFrom: 0, progressTo: 0)) }
        await sync.now()
        XCTAssertEqual(api.sessions.count, 450)
    }
    func testADamagedFileIsPutAsideNotOverwritten() async throws {
        try Data("{roto".utf8).write(to: dir.appendingPathComponent("z.json"))
        let s = Store(directory: dir, owner: "z")
        await s.save("b", location: "1", progress: 0.1)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(names.contains { $0.contains("roto") })
    }
}
