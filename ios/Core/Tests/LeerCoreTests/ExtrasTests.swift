import XCTest
@testable import LeerCore

final class ExtrasTests: XCTestCase {
    func testForecastGoesByWhatIsReadADay() {
        // Half read in 5 hours, half an hour a day: five hours left are ten days.
        let week = (0..<7).map { DayAmount(day: "2026-12-\(16 + $0)", seconds: 1800) }
        let f = Forecast(progress: 0.5, seconds: 18_000, lately: week, today: "2026-12-22")
        XCTAssertEqual(f?.minutes, 300); XCTAssertEqual(f?.day, "2027-01-01")
        XCTAssertEqual(Forecast(progress: 0.98, seconds: 18_000, lately: week, today: "2026-12-22")?.day, "2026-12-22")
    }
    func testForecastKeepsQuietWithoutEnoughToGoBy() {
        let week = (0..<7).map { DayAmount(day: "d\($0)", seconds: 1800) }, idle = week.map { DayAmount(day: $0.day, seconds: 0) }
        XCTAssertNil(Forecast(progress: 0.02, seconds: 18_000, lately: week, today: "2026-12-22"))
        XCTAssertNil(Forecast(progress: 0.5, seconds: 300, lately: week, today: "2026-12-22"))
        XCTAssertNil(Forecast(progress: 1, seconds: 18_000, lately: week, today: "2026-12-22"))
        let f = Forecast(progress: 0.5, seconds: 18_000, lately: idle, today: "2026-12-22")
        XCTAssertEqual(f?.minutes, 300); XCTAssertNil(f?.day, "sin leer esta semana no hay fecha")
        XCTAssertNil(Forecast(progress: 0.06, seconds: 90_000, lately: [DayAmount(day: "a", seconds: 60)], today: "2026-12-22")?.day, "de aquí a años no es una previsión")
    }
    func testQuoteOfTheDay() {
        func m(_ id: String, _ t: String?) -> Mark { Mark(id: id, bookId: "b", location: "l", label: "", createdAt: 1, color: .azul, text: t) }
        let good = (0..<8).map { m("g\($0)", "Una frase con bastante que decir, la número \($0).") }, all = good + [m("x", "Clara"), m("y", nil), m("z", String(repeating: "largo ", count: 90))]
        let a = Quote.ofTheDay(all, day: "2026-12-22")
        XCTAssertEqual(a, Quote.ofTheDay(all.reversed(), day: "2026-12-22"))
        let month = (1...28).compactMap { Quote.ofTheDay(all, day: String(format: "2026-12-%02d", $0))?.id }
        XCTAssertEqual(month.count, 28); XCTAssertGreaterThan(Set(month).count, 3); XCTAssertTrue(month.allSatisfy { $0.hasPrefix("g") })
        XCTAssertNil(Quote.ofTheDay([m("x", "Clara")], day: "2026-12-22"))
        XCTAssertNotEqual(Quote.ofTheDay(all, day: "2026-12-22", after: 1)?.id, a?.id)
    }
    func testBooksLikeThisOneLeaveOutItsAuthorAndItsSeries() async {
        func b(_ id: String, _ t: String, _ a: String, _ c: String) -> Book { Book(id: id, title: t, authors: [a], category: c) }
        let this = b("a", "Uno", "Ana Ruiz", "Negra")
        let all = [this, b("b", "Dos", "Ana Ruiz", "Negra"), b("c", "Tres", "Eva Sol", "Negra"), b("d", "Cuatro", "Luis Vega", "Negra"), b("e", "Cinco", "Marta Gil", "Viajes"), b("f", "Seis", "Pío Mar", "Negra")]
        let out = await Suggestions.like(this, hidden: ["f"], day: "2026-12-22") { q, _ in
            let r = all.filter { (q.author == nil || $0.authors.contains(q.author!)) && (q.category == nil || $0.category == q.category) }
            return BookPage(items: r, total: r.count, page: 0)
        }
        XCTAssertEqual(Set(out.map(\.id)), ["c", "d"])
    }
    func testAuthorsPicture() {
        let d = Data(#"{"query":{"pages":[{"title":"Frank Herbert","index":1,"description":"escritor","extract":"Fue un escritor.","thumbnail":{"source":"https://upload.wikimedia.org/a.jpg","width":200,"height":300}},{"title":"Dune","index":2,"description":"novela de Frank Herbert","extract":"Novela.","thumbnail":{"source":"http://otro.sitio/b.jpg"}}]}}"#.utf8)
        let w = Facts.wikipedia(d, for: Book(id: "x", title: "Dune", authors: ["Frank Herbert"]))
        XCTAssertEqual(w.author?.image, "https://upload.wikimedia.org/a.jpg")
        XCTAssertNil(w.work?.image, "solo de Wikimedia")
    }
}
