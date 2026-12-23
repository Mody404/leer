import XCTest
@testable import LeerCore

final class NoticesTests: XCTestCase {
    private func b(_ id: String, _ a: String, series: String? = nil) -> Book { var b = Book(id: id, title: "T \(id)", authors: [a]); b.series = series; return b }
    private func asked(_ id: String, _ s: BookRequest.Status) -> BookRequest { var r = BookRequest(kind: .book, title: "Pedido \(id)", authors: ["X"]); r.id = id; r.status = s; r.bookId = s == .done ? "lib-\(id)" : nil; return r }

    func testTheFirstTimeNothingIsNews() {
        var box = NoticeBox()
        let new = box.take(arrivals: [b("1", "Ana")], history: History(finished: [], reading: []), tastes: Tastes(liked: [b("0", "Ana")]), requests: [asked("p", .done)], recommendations: [], now: 5)
        XCTAssertEqual(new, []); XCTAssertEqual(box.list, [])
    }
    func testWhatIsWorthTelling() {
        var box = NoticeBox(), h = History(finished: [b("s1", "Leo", series: "Faro 1")], reading: []), l = Likings(); l.authors = ["Eva"]
        h.reading = []
        let t = Tastes(liked: [b("0", "Ana")], likings: l)
        _ = box.take(arrivals: [b("viejo", "Ana")], history: h, tastes: t, requests: [asked("p", .pending)], recommendations: [], now: 1)
        let rec = Recommendation(id: "r", from: "luis", book: b("9", "Sol"), note: "Léelo", createdAt: 1)
        let args = [b("viejo", "Ana"), b("a", "Ana"), b("e", "Eva"), b("s2", "Leo", series: "Faro 2"), b("nada", "Otro"), b("s1", "Leo", series: "Faro 1")]
        let new = box.take(arrivals: args, history: h, tastes: t, requests: [asked("p", .done)], recommendations: [rec], now: 2)
        XCTAssertEqual(new.map(\.kind), [.recommendation, .request, .author, .author, .series])
        XCTAssertEqual(new.map(\.bookId), ["9", "lib-p", "a", "e", "s2"]); XCTAssertEqual(new[0].text, "luis: Léelo")
        XCTAssertEqual(box.unread, 5)
        XCTAssertEqual(box.take(arrivals: args, history: h, tastes: t, requests: [asked("p", .done)], recommendations: [rec], now: 3), [], "cada cosa se dice una vez")
        box.readAll(); XCTAssertEqual(box.unread, 0); XCTAssertEqual(box.list.count, 5)
    }
    func testWhatWasReportedAndAnswered() throws {
        var box = NoticeBox(); let h = History(finished: [], reading: [])
        func report(_ s: String) throws -> [Report] { try JSONDecoder().decode([Report].self, from: Data(#"[{"id":"x","kind":"broken","status":"\#(s)","createdAt":1,"book":{"id":"b","title":"Sal","authors":[],"category":"","format":"epub","addedAt":1}}]"#.utf8)) }
        _ = box.take(arrivals: [], history: h, tastes: Tastes(), requests: [], recommendations: [], reports: try report("pending"), now: 1)
        let new = box.take(arrivals: [], history: h, tastes: Tastes(), requests: [], recommendations: [], reports: try report("done"), now: 2)
        XCTAssertEqual(new.map(\.title), ["Arreglado: «Sal»"]); XCTAssertEqual(new.first?.bookId, "b")
    }
    func testManyByOneAuthorAreOneNotice() {
        var box = NoticeBox(); let h = History(finished: [], reading: []), t = Tastes(liked: [b("0", "Ana")])
        _ = box.take(arrivals: [], history: h, tastes: t, requests: [], recommendations: [], now: 1)
        let new = box.take(arrivals: (0..<9).map { b("n\($0)", "Ana") }, history: h, tastes: t, requests: [], recommendations: [], now: 2)
        XCTAssertEqual(new.count, 1); XCTAssertEqual(new[0].title, "9 libros nuevos de Ana")
        for i in 0..<200 { _ = box.take(arrivals: [b("m\(i)", "Ana")], history: h, tastes: t, requests: [], recommendations: [], now: 3) }
        XCTAssertLessThanOrEqual(box.list.count, 60)
    }

    // MARK: Many arrivals

    private func at(_ id: String, _ when: Double, _ a: String = "Ana") -> Book { var x = b(id, a); x.addedAt = when; return x }
    private let none = History(finished: [], reading: []), ana = Tastes(liked: [Book(id: "0", title: "x", authors: ["Ana"])])

    /// One of the latest goes from the library, and an old one takes its place on the page.
    func testAnOldBookThatComesIntoSightIsNotNews() {
        var box = NoticeBox()
        let all = (0..<100).map { at("\($0)", Double(1000 - $0)) }
        _ = box.take(arrivals: Array(all[0..<60]), history: none, tastes: ana, requests: [], recommendations: [], now: 1)
        let new = box.take(arrivals: Array(all[5..<65]), history: none, tastes: ana, requests: [], recommendations: [], now: 2)
        XCTAssertEqual(new, [])
        XCTAssertEqual(box.take(arrivals: [at("n", 2000)] + all[5..<64], history: none, tastes: ana, requests: [], recommendations: [], now: 3).map(\.bookId), ["n"])
    }
    func testThousandsOfArrivalsDoNotBringBackWhatWasTold() {
        var box = NoticeBox()
        let rec = Recommendation(id: "r", from: "luis", book: b("9", "Sol"), note: nil, createdAt: 1)
        _ = box.take(arrivals: [], history: none, tastes: ana, requests: [], recommendations: [], now: 1)
        XCTAssertEqual(box.take(arrivals: [], history: none, tastes: ana, requests: [asked("p", .done)], recommendations: [rec], now: 2).count, 2)
        for i in 0..<50 { _ = box.take(arrivals: (0..<60).map { at("\(i)-\($0)", Double(i * 60 + $0), "Otro") }.reversed(), history: none, tastes: ana, requests: [asked("p", .done)], recommendations: [rec], now: 3) }
        XCTAssertEqual(box.take(arrivals: [], history: none, tastes: ana, requests: [asked("p", .done)], recommendations: [rec], now: 4), [])
        XCTAssertLessThan((try? JSONEncoder().encode(box).count) ?? .max, 100_000)
    }
    func testItLooksFurtherWhileThereIsSomethingNew() async throws {
        var box = NoticeBox()
        let old = (0..<200).map { at("v\($0)", Double(1000 - $0)) }
        _ = box.take(arrivals: Array(old[0..<60]), history: none, tastes: ana, requests: [], recommendations: [], now: 1)
        let all = (0..<150).map { at("n\($0)", Double(5000 - $0)) } + old, asked = Pages()
        let known = box
        let got = try await known.arrivals { p in await asked.add(p); return BookPage(items: Array(all.dropFirst(p * 60).prefix(60)), total: all.count, page: p) }
        let pages = await asked.list
        XCTAssertEqual(pages, [0, 1, 2]); XCTAssertEqual(got.count, 180)
        XCTAssertEqual(box.take(arrivals: got, history: none, tastes: ana, requests: [], recommendations: [], now: 2).map(\.title), ["150 libros nuevos de Ana"])
        // Nothing new: one page is enough. And the first time of all, too.
        let again = Pages(), after = box
        _ = try await after.arrivals { p in await again.add(p); return BookPage(items: Array(all.dropFirst(p * 60).prefix(60)), total: all.count, page: p) }
        _ = try await NoticeBox().arrivals { p in await again.add(p); return BookPage(items: Array(all.dropFirst(p * 60).prefix(60)), total: all.count, page: p) }
        let once = await again.list
        XCTAssertEqual(once, [0, 0])
    }
    func testOneThatComesInTwoPagesIsToldOnce() async throws {
        var box = NoticeBox()
        _ = box.take(arrivals: [at("v", 1)], history: none, tastes: ana, requests: [], recommendations: [], now: 1)
        let first = [at("b", 9), at("a", 8)], second = [at("a", 8), at("v", 1)], known = box
        let got = try await known.arrivals { p in BookPage(items: p == 0 ? first : second, total: 4, page: p) }
        XCTAssertEqual(got.map(\.id), ["b", "a", "v"])
    }
    func testABoxFromTheVersionBefore() throws {
        let seen = (0..<60).map { "\"b-\($0)\"" }.joined(separator: ",")
        var box = try JSONDecoder().decode(NoticeBox.self, from: Data("{\"list\":[],\"seen\":[\(seen),\"r-r\"],\"started\":true}".utf8))
        let rec = Recommendation(id: "r", from: "luis", book: b("9", "Sol"), note: nil, createdAt: 1)
        let new = box.take(arrivals: [at("n", 2000)] + (1..<62).map { at("\($0)", Double(1000 - $0)) }, history: none, tastes: ana, requests: [], recommendations: [rec], now: 1)
        XCTAssertEqual(new.map(\.bookId), ["n"])
    }
}
private actor Pages { var list: [Int] = []; func add(_ p: Int) { list.append(p) } }
