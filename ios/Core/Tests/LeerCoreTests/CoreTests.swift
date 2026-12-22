import XCTest
@testable import LeerCore

final class CoreTests: XCTestCase {
    func testServerAddresses() throws {
        XCTAssertEqual(try Server.normalize(" libros.example.org/leer/ ").absoluteString, "https://libros.example.org")
        XCTAssertEqual(try Server.normalize("http://192.168.1.5:8080").absoluteString, "http://192.168.1.5:8080")
        for bad in ["", "dos palabras", "ftp://x.org", "https://", "https://yo@x.org"] { XCTAssertThrowsError(try Server.normalize(bad), bad) }
        XCTAssertNotEqual(Server.owner(server: URL(string: "https://a.org")!, userId: 1), Server.owner(server: URL(string: "https://b.org")!, userId: 1))
    }
    func testRequestsEscapeWhatIsTyped() {
        let api = API(server: URL(string: "https://a.org")!, token: "t")
        let r = api.request("/books", query: [URLQueryItem(name: "q", value: "C++ & más")])
        XCTAssertEqual(r.url?.absoluteString, "https://a.org/leer/api/books?q=C%2B%2B%20%26%20m%C3%A1s")
        XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Bearer t")
        XCTAssertEqual(api.fileRequest("a/b").url?.absoluteString, "https://a.org/leer/api/books/a%2Fb/file")
    }
    func testFormats() {
        XCTAssertEqual([0, 0.001, 0.5, 0.999, 1].map(Format.percent), ["0 %", "1 %", "50 %", "99 %", "100 %"])
        XCTAssertEqual([500, 1_572_864, 2_097_152, 24_000_000].map(Format.size), ["1 KB", "1,5 MB", "2 MB", "23 MB"])
        XCTAssertEqual([30, 3600, 5400].map(Format.duration), ["menos de 1 min", "1 h", "1 h 30 min"])
        XCTAssertEqual(Format.period(.week, from: "2026-12-28", to: "2027-01-03"), "28 dic – 3 ene 2027")
        XCTAssertEqual(Format.period(.month, from: "2026-12-01", to: "2026-12-31"), "diciembre 2026")
    }
    func testDays() {
        XCTAssertEqual(Day.shift(.month, "2026-01-31", 1), "2026-02-01")
        XCTAssertEqual(Day.shift(.week, "2026-12-30", 1), "2027-01-06")
        XCTAssertEqual(Day.shift(.year, "2026-05-05", -1), "2025-01-01")
        XCTAssertEqual(Day.between("2026-02-27", "2026-03-01"), ["2026-02-27", "2026-02-28", "2026-03-01"])
        XCTAssertEqual(Day.of(1_766_444_400_000, TimeZone(identifier: "Europe/Berlin")!), "2025-12-23")
    }
    func testPlaces() {
        XCTAssertEqual(Place("12"), .page(12))
        XCTAssertEqual(Place("epubcfi(/6/14!/4/2/1:0)"), .chapter(6))
        XCTAssertEqual(Place("epubcfi(/6/2[c0]!/4,/1:0,/1:4)"), .chapter(0))
        XCTAssertEqual(Place("{\"href\":\"a\"}"), .locator("{\"href\":\"a\"}"))
        for odd in ["", "0", "hola", "epubcfi(/6/3!)"] { XCTAssertEqual(Place(odd), .unknown, odd) }
    }
    func testFootnotes() {
        XCTAssertEqual(Note.text("<aside><p><a href='#r'>1</a> Dibujado &amp; firmado\n en <i>1912</i>. ↩</p><p>Fin</p></aside>"), "1 Dibujado & firmado en 1912.\nFin")
        XCTAssertEqual(Note.text("<p>Uno ↩</p>"), "Uno")
    }
    func testTheTimeReadLeavesOutThePauses() {
        var t = Tracker(bookId: "b", timeZone: Day.utc)
        XCTAssertNil(t.activity(0.1, at: 1_000_000))
        XCTAssertNil(t.activity(0.2, at: 1_060_000))
        XCTAssertNil(t.activity(0.3, at: 9_000_000)) // two hours away: counts as two minutes
        let s = t.stop(at: 9_010_000)
        XCTAssertEqual(s?.seconds, 60 + 120 + 10)
        XCTAssertEqual(s?.progressFrom, 0.1)
        XCTAssertEqual(s?.progressTo, 0.3)
        XCTAssertNil(t.stop(at: 9_900_000))
    }
    func testAGlanceIsNotReading() {
        var t = Tracker(bookId: "b")
        _ = t.activity(0.1, at: 1000)
        XCTAssertNil(t.stop(at: 6000))
    }
    func testTaps() {
        var t = Taps()
        func tap(_ at: Double, _ x: Double, bars: Bool = false) -> Taps.Action { t.tap(at: at, x: x, y: 300, width: 390, barsShown: bars, turnsPages: true) }
        XCTAssertEqual(tap(1, 360), .turnRight)
        XCTAssertEqual(tap(2, 360), .turnRight)
        XCTAssertEqual(tap(2.2, 360), .undoAndShowBars)
        XCTAssertEqual(tap(3, 200, bars: true), .hideBars)
        XCTAssertEqual(tap(4, 200), .showBars)
        XCTAssertEqual(tap(4.2, 200, bars: true), .showBars) // the second tap must not hide them again
        XCTAssertEqual(tap(5, 30), .turnLeft)
        XCTAssertEqual(tap(5.2, 360), .turnRight) // far apart: two separate taps
    }

    /// Against a real server, when one is given: LEER_TEST_SERVER, LEER_TEST_USER, LEER_TEST_PASS.
    func testAgainstARealServer() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let address = env["LEER_TEST_SERVER"], let user = env["LEER_TEST_USER"], let pass = env["LEER_TEST_PASS"] else { throw XCTSkip("no server") }
        let url = try Server.normalize(address)
        try await API(server: url, token: nil).check()
        do { _ = try await API(server: url, token: nil).login(username: user, password: "mal"); XCTFail() } catch let e as APIError { XCTAssertEqual(e.status, 401) }
        let login = try await API(server: url, token: nil).login(username: user, password: pass)
        let api = API(server: url, token: login.token)
        var q = Query(); q.text = "faro"
        let book = try await api.books(q, page: 0).items.first!
        let full = try await api.book(book.id)
        XCTAssertGreaterThan(full.sizeBytes ?? 0, 0)
        _ = try await api.home(); _ = try await api.categories(); _ = try await api.users()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(directory: dir, owner: "t"), sync = Sync(store: store, api: api)
        await store.save(book.id, location: "{\"href\":\"c1.xhtml\"}", progress: 0.42)
        let mark = Mark(bookId: book.id, location: "{\"href\":\"c1.xhtml\"}", label: "Uno", color: .verde, text: "hola", note: "nota")
        await store.put(mark)
        await store.add(ReadingSession(id: UUID().uuidString, bookId: book.id, day: Day.today(), startedAt: nowMs() - 60_000, endedAt: nowMs(), seconds: 60, progressFrom: 0, progressTo: 0.42))
        await sync.now()
        XCTAssertNotNil(api.clockOffset) // told by the server's answers
        let ideas = try await api.suggestions(day: Day.today(), hidden: ["x"])
        XCTAssertFalse(ideas.contains { $0.book.id == book.id })
        if book.authors == ["Ana Ruiz"] { XCTAssertTrue(ideas.contains { $0.book.title == "Marea baja" && $0.reason == "Empieza una serie de Ana Ruiz" }, "\(ideas.map { ($0.book.title, $0.reason) })") }
        let there = try await api.progress(book.id)
        XCTAssertEqual(there?.progress, 0.42)
        let marks = try await api.marks(book.id)
        XCTAssertEqual(marks.first { $0.id == mark.id }, mark)
        let recap = try await api.recap(.week, date: Day.today())
        XCTAssertGreaterThanOrEqual(recap.seconds, 60)
        await store.remove(mark.id); await sync.now()
        let after = try await api.marks(book.id)
        XCTAssertFalse(after.contains { $0.id == mark.id })
        try await api.logout()
        do { _ = try await api.home(); XCTFail() } catch let e as APIError { XCTAssertEqual(e.status, 401) }
    }
}
