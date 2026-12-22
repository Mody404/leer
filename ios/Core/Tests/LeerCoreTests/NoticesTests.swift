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
}
