import XCTest
@testable import LeerCore

final class KeepingTests: XCTestCase {
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("leer-\(UUID().uuidString).json")
    override func tearDown() { try? FileManager.default.removeItem(at: file) }

    func testTheLastOneWritesLast() throws {
        let s = Scribe()
        for n in 0..<200 { s.write(to: file) { Data("\(n)".utf8) } }
        s.finish()
        XCTAssertEqual(String(decoding: try Data(contentsOf: file), as: UTF8.self), "199")
        s.write(to: file) { nil }; s.finish() // what cannot be written leaves what there was
        XCTAssertEqual(String(decoding: try Data(contentsOf: file), as: UTF8.self), "199")
    }
    func testOnlyTheLatestRecordsAreKept() {
        var r = BookRecords()
        for n in 0..<(BookRecords.most + 50) { r.put(Book(id: "\(n)", title: "T\(n)")) }
        XCTAssertEqual(r.books.count, BookRecords.most); XCTAssertNil(r["49"]); XCTAssertEqual(r["50"]?.title, "T50")
        r.put(Book(id: "50", title: "Otra vez")); r.put(Book(id: "nuevo", title: "N"))
        XCTAssertEqual(r["50"]?.title, "Otra vez"); XCTAssertNil(r["51"]); XCTAssertNotNil(r["52"])
        XCTAssertFalse(r.put(Book(id: "nuevo", title: "N")))
        let again = BookRecords(r.data()!)
        XCTAssertEqual(again.books, r.books); XCTAssertEqual(again["nuevo"]?.title, "N")
    }
    func testTheRecordsOfEarlierVersionsAreRead() throws {
        var a = Book(id: "a", title: "A"), b = Book(id: "b", title: "B"); a.readAt = 5; b.readAt = 2
        let r = BookRecords(try JSONEncoder().encode(["a": a, "b": b]))
        XCTAssertEqual(r.books.map(\.id), ["b", "a"])
        XCTAssertTrue(BookRecords(Data("roto".utf8)).books.isEmpty)
    }
}
extension ManageTests {
    func testGoingFromOneBookToTheNext() {
        var r = Round(["a", "b", "c"], total: 5)
        XCTAssertEqual(r.after("a"), "b"); XCTAssertNil(r.after("c")); XCTAssertEqual(r.before("b"), "a"); XCTAssertNil(r.before("a")); XCTAssertNil(r.after("z"))
        XCTAssertEqual(r.place("b"), 2); XCTAssertTrue(r.isShort)
        r.add(["b", "d"]); XCTAssertEqual(r.after("c"), "d"); XCTAssertEqual(r.ids, ["a", "b", "c", "d"])
        r.remove("b"); XCTAssertEqual(r.after("a"), "c"); XCTAssertEqual(r.total, 4)
    }
    func testAnOlderServerSaysLess() throws {
        let page = try JSONDecoder().decode(ManagedPage.self, from: Data(#"{"items":[],"total":0,"page":0}"#.utf8))
        XCTAssertNil(page.filter)
        let o = try JSONDecoder().decode(Overview.self, from: Data(#"{"books":1,"epub":1,"pdf":0,"hidden":0,"missing":0,"noCover":0,"edited":0,"sent":0,"faults":0,"bytes":1,"freeBytes":1,"users":1,"activeUsers":1,"secondsWeek":0,"requests":0,"reports":0,"reviews":0,"check":{"running":false,"done":0,"total":0},"popular":[]}"#.utf8))
        XCTAssertNil(o.noAbout); XCTAssertNil(o.days); XCTAssertEqual(o.lastDays(until: "2026-12-23").count, 0)
    }
    func testTheLastDaysIncludeThoseWithoutReading() throws {
        var o = try JSONDecoder().decode(Overview.self, from: Data(#"{"books":1,"epub":1,"pdf":0,"hidden":0,"missing":0,"noCover":0,"edited":0,"sent":0,"faults":0,"bytes":1,"freeBytes":1,"users":1,"activeUsers":1,"secondsWeek":0,"requests":0,"reports":0,"reviews":0,"check":{"running":false,"done":0,"total":0},"popular":[],"days":[{"day":"2026-12-20","seconds":600,"readers":2,"books":3}]}"#.utf8))
        let d = o.lastDays(until: "2026-12-23")
        XCTAssertEqual(d.count, 30); XCTAssertEqual(d.last?.day, "2026-12-23"); XCTAssertEqual(d[26], Overview.Read(day: "2026-12-20", seconds: 600, readers: 2, books: 3)); XCTAssertEqual(d.first?.seconds, 0)
        XCTAssertEqual(o.backupAge(today: "2026-12-23"), nil); o.lastBackup = "2026-12-20"; XCTAssertEqual(o.backupAge(today: "2026-12-23"), 3)
    }
    func testChangingSeveralSendsOnlyWhatIsAsked() throws {
        var e = BookEdit(); e.category = "Novela"
        let o = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(SeveralEdit(ids: ["a", "b"], edit: e))) as? [String: Any])
        XCTAssertEqual(Set(o.keys), ["ids", "category"])
    }
}

final class DiagnosisTests: XCTestCase {
    func testWhatIsPrivateIsLeftOut() {
        let d = Diagnosis([.init("Conexión", "No se encuentra Libros.Ejemplo.com"), .init("App", "2.1")])
        XCTAssertEqual(d.text(hiding: ["libros.ejemplo.com", "ejemplo.com", "", "a"]), "Conexión: No se encuentra …\nApp: 2.1")
    }
    func testWhatIsWaitingIsCounted() async {
        let s = Store(directory: FileManager.default.temporaryDirectory.appendingPathComponent("leer-\(UUID().uuidString)"), owner: "a")
        var p = await s.pending(); XCTAssertTrue(p.isEmpty)
        await s.save("b", location: "x", progress: 0.2)
        await s.put(Mark(id: "m", bookId: "b", location: "x", label: "y"))
        await s.add(ReadingSession(id: "s", bookId: "b", day: "2026-12-23", startedAt: 1, endedAt: 70_000, seconds: 61, progressFrom: 0, progressTo: 0))
        await s.setWished(Book(id: "b", title: "B"), true)
        p = await s.pending()
        XCTAssertEqual([p.places, p.marks, p.minutes], [1, 1, 2]); XCTAssertTrue(p.own)
    }
    func testWhyThereIsNoServer() {
        XCTAssertEqual(ServerError.from(URLError(.notConnectedToInternet)), .offline); XCTAssertEqual(ServerError.from(URLError(.cannotFindHost)), .noServer)
        XCTAssertEqual(ServerError.from(URLError(.serverCertificateUntrusted)), .unsafe); XCTAssertEqual(ServerError.from(URLError(.timedOut)), .noServer)
        XCTAssertEqual(ServerError.from(APIError(status: 404, message: "x")), .notLeer)
    }
    func testTheDeviceIsSaidInEveryRequest() {
        API.device = "iPad, iPadOS 26"; defer { API.device = nil }
        XCTAssertEqual(API(server: URL(string: "https://a.com")!, token: nil).request("/me").value(forHTTPHeaderField: "X-Leer-Device"), "iPad%2C%20iPadOS%2026")
    }
}
