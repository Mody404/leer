import XCTest
@testable import LeerCore

/// What is on disk: that nothing is lost, whatever happens, and that saving is quick.
final class StoreTests: XCTestCase {
    private var dir: URL!
    private var file: URL { dir.appendingPathComponent("o.json") }
    private var journal: URL { dir.appendingPathComponent("o.diario") }
    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }
    private func open() -> Store { Store(directory: dir, owner: "o") }
    private func place(_ n: Int) -> String { #"{"href":"OEBPS/Text/capitulo\#(n % 40).xhtml","type":"application/xhtml+xml","title":"Capítulo \#(n % 40)","locations":{"position":\#(n),"progression":0.4321,"totalProgression":0.1234}}"# }

    /// Thousands of books and highlights, years of reading.
    private func big() throws {
        var c = Store.Contents()
        for i in 0..<3000 { c.positions["libro\(i)"] = .init(position: Position(location: place(i), progress: 0.5, updatedAt: Int64(i + 1)), dirty: false) }
        for i in 0..<6000 { c.marks["m\(i)"] = Mark(id: "m\(i)", bookId: "libro\(i % 200)", location: place(i), label: "Capítulo", color: .verde, text: String(repeating: "texto subrayado ", count: 12), note: "") }
        try JSONEncoder().encode(c).write(to: file)
    }

    func testTurningAPageIsQuickEvenWithAHugeStore() async throws {
        try big()
        let s = open()
        let start = Date()
        for i in 0..<200 { await s.save("libro7", location: place(i), progress: Double(i) / 200) }
        let each = Date().timeIntervalSince(start) / 200 * 1000
        print("ms per page:", each, "MB:", (try Data(contentsOf: file)).count / 1_000_000)
        XCTAssertLessThan(each, 5)
        let p = await open().position("libro7")
        XCTAssertEqual(p?.location, place(199))
        let marks = await open().highlights().count
        XCTAssertEqual(marks, 6000)
    }
    func testEverythingComesBackAfterClosing() async {
        let s = open()
        await s.save("b", location: "3", progress: 0.3, at: 10)
        await s.save("c", location: "4", progress: 0.4, at: 10); await s.markSynced("c", 10)
        await s.save("d", location: "5", progress: 0.5, at: 10); await s.lost("d", sent: s.position("d")!, to: Position(location: "9", progress: 0.9, updatedAt: 99))
        await s.put(Mark(id: "m", bookId: "b", location: "1", label: "")); await s.put(Mark(id: "n", bookId: "b", location: "2", label: ""))
        await s.uploaded("n", 2); await s.put(Mark(id: "x", bookId: "b", location: "2", label: "")); await s.remove("x")
        let one = ReadingSession(id: "1", bookId: "b", day: "2026-01-01", startedAt: 1, endedAt: 2, seconds: 20, progressFrom: 0, progressTo: 0)
        var two = one; two.id = "2"
        await s.add(one); await s.add(two); await s.sent(["1"])
        await s.setWished(Book(id: "w", title: "W"), true); await s.hideSuggestion("h"); await s.learnPace(positions: 20, seconds: 1000)
        let a = open()
        let now = await s.snapshot(), read = await a.snapshot()
        XCTAssertEqual(String(decoding: read, as: UTF8.self), String(decoding: now, as: UTF8.self))
        let sessions = await a.sessions().map(\.id), seconds = await a.seconds(on: "2026-01-01"), dirty = await a.unsentProgress(), gone = await a.deletions(), ups = await a.uploads().map(\.0.id)
        XCTAssertEqual(sessions, ["2"]); XCTAssertEqual(seconds, 40); XCTAssertEqual(dirty, ["b": 0.3]); XCTAssertEqual(gone, ["x"]); XCTAssertEqual(ups, ["m"])
    }
    func testAWriteCutShortLosesOnlyItself() async throws {
        let s = open()
        await s.save("b", location: "3", progress: 0.3)
        await s.save("c", location: "4", progress: 0.4)
        var bytes = try Data(contentsOf: journal)
        bytes.removeLast(9)
        try bytes.write(to: journal)
        let after = open()
        let b = await after.position("b"), c = await after.position("c")
        XCTAssertEqual(b?.location, "3"); XCTAssertNil(c)
        await after.save("d", location: "5", progress: 0.5) // must not be glued to the broken end
        let d = await open().position("d")
        XCTAssertEqual(d?.location, "5")
    }
    /// The app stopped between writing everything anew and dropping the notes that were already in it.
    func testNotesAlreadyTakenInDoNoHarm() async throws {
        let s = open()
        await s.add(ReadingSession(id: "1", bookId: "b", day: "2026-01-01", startedAt: 1, endedAt: 2, seconds: 20, progressFrom: 0, progressTo: 0))
        await s.put(Mark(id: "m", bookId: "b", location: "1", label: "")); await s.remove("m")
        await s.save("b", location: "3", progress: 0.3)
        let old = try Data(contentsOf: journal)
        await s.compact()
        XCTAssertFalse(FileManager.default.fileExists(atPath: journal.path))
        try old.write(to: journal)
        let again = open()
        let seconds = await again.seconds(on: "2026-01-01"), n = await again.sessions().count, marks = await again.marks("b"), p = await again.position("b")
        XCTAssertEqual(seconds, 20); XCTAssertEqual(n, 1); XCTAssertEqual(marks, []); XCTAssertEqual(p?.location, "3")
    }
    func testTheNotesDoNotGrowForEver() async throws {
        let s = open()
        for i in 0..<4000 { await s.save("b", location: place(i), progress: 0.5) }
        let size = (try? Data(contentsOf: journal))?.count ?? 0
        XCTAssertLessThan(size, 600_000)
        let p = await open().position("b")
        XCTAssertEqual(p?.location, place(3999))
    }
    /// With the phone just restarted and still locked, a file is there but cannot be read.
    func testAFileThatCannotBeReadYetIsNotWrittenOver() async throws {
        await open().save("b", location: "3", progress: 0.3, at: 5)
        await open().compact()
        let kept = dir.appendingPathComponent("aparte")
        try FileManager.default.moveItem(at: file, to: kept)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true) // stands for a file that will not open
        let s = open()
        await s.save("c", location: "4", progress: 0.4)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: kept, to: file)
        await s.save("d", location: "5", progress: 0.5)
        for store in [s, open()] {
            let b = await store.position("b"), c = await store.position("c"), d = await store.position("d")
            XCTAssertEqual([b?.location, c?.location, d?.location], ["3", "4", "5"])
        }
    }
    func testNumbersThatAreNotNumbersDoNotStopTheSaving() async {
        let s = open()
        await s.save("b", location: "3", progress: .nan)
        await s.add(ReadingSession(id: "1", bookId: "b", day: "2026-01-01", startedAt: 1, endedAt: 2, seconds: 20, progressFrom: .nan, progressTo: .infinity))
        await s.save("c", location: "4", progress: 0.4)
        let again = open()
        let c = await again.position("c"), first = await again.sessions().first
        XCTAssertEqual(c?.location, "4"); XCTAssertEqual(first?.progressFrom, 0); XCTAssertEqual(first?.progressTo, 1)
    }
    /// The session expires and the same person signs in again while the old one is still finishing. Two of them, each with its own
    /// idea of what there is, would write over each other.
    func testSigningInAgainUsesTheSameStore() async {
        let old = Store.shared(directory: dir, owner: "o"), new = Store.shared(directory: dir, owner: "o"), other = Store.shared(directory: dir, owner: "p")
        XCTAssertTrue(old === new); XCTAssertFalse(old === other)
        await new.save("b", location: "3", progress: 0.3)
        await old.compact()
        let p = await open().position("b")
        XCTAssertEqual(p?.location, "3")
    }
}
