import XCTest
@testable import LeerCore

final class ProfileTests: XCTestCase {
    private func b(_ id: String, _ a: String, _ c: String, series: String? = nil, progress: Double? = nil) -> Book {
        var b = Book(id: id, title: "Libro \(id)", authors: [a], category: c); b.series = series; b.progress = progress; return b
    }
    func testGenresAndAuthorsGoByWhatWasReadAndLiked() {
        let p = ReaderProfile(finished: [b("1", "Ana", "Negra"), b("2", "Ana", "Negra"), b("3", "Eva", "Viajes")], reading: [b("4", "Luis", "2025", progress: 0.3)],
                              tastes: Tastes(liked: [b("9", "Eva", "Viajes"), b("1", "Ana", "Negra")]))
        XCTAssertEqual(p.genres.map(\.name), ["Negra", "Viajes"]); XCTAssertEqual(p.genres.map(\.books), [2, 2], "una carpeta por año no es un género, y lo leído y gustado cuenta una vez")
        XCTAssertEqual(p.genres.map(\.share).reduce(0, +), 1, accuracy: 0.001)
        XCTAssertEqual(p.authors.map(\.name), ["Ana", "Eva", "Luis"])
    }
    func testDislikedOnesDoNotCount() {
        let p = ReaderProfile(finished: [b("1", "Ana", "Negra"), b("2", "Eva", "Viajes")], reading: [], tastes: Tastes(disliked: [b("1", "Ana", "Negra")]))
        XCTAssertEqual(p.genres.map(\.name), ["Viajes"]); XCTAssertEqual(p.authors.map(\.name), ["Eva"])
    }
    func testKindOfReader() {
        func kind(_ l: [Book]) -> ReaderProfile.Kind? { ReaderProfile(finished: l, reading: [], tastes: Tastes()).kind }
        XCTAssertNil(kind([b("1", "Ana", "Negra"), b("2", "Ana", "Negra")]), "con dos libros no se sabe")
        XCTAssertEqual(kind((0..<6).map { b("\($0)", "A\($0)", "G\($0)", series: $0 < 4 ? "S #\($0)" : nil) }), .series)
        XCTAssertEqual(kind((0..<6).map { b("\($0)", $0 < 4 ? "Ana" : "A\($0)", "G\($0)") }), .author("Ana"))
        XCTAssertEqual(kind((0..<6).map { b("\($0)", "A\($0 % 4)", $0 < 5 ? "Negra" : "Viajes") }), .genre("Negra"))
        XCTAssertEqual(kind((0..<6).map { b("\($0)", "A\($0)", "G\($0)") }), .explorer)
        XCTAssertEqual(kind((0..<6).map { b("\($0)", "A\($0 % 3)", "G\($0 % 3)") }), .varied)
    }
    func testSomethingDifferentLeavesOutWhatIsKnown() async {
        let genres = ["Negra", "Viajes", "Poesía", "Terror", "2025"].map { Category(name: $0, count: 10) }
        let history = History(finished: [b("1", "Ana", "Negra")], reading: [], genres: genres)
        let all = [b("a", "Ana", "Viajes"), b("c", "Eva", "Viajes"), b("d", "Pío", "Poesía"), b("e", "Leo", "Terror"), b("f", "Noa", "Negra"), b("g", "Mar", "2025"), b("h", "Sol", "Poesía")]
        let out = await Suggestions.different(from: history, tastes: Tastes(disliked: [b("x", "Zoe", "Terror")]), hidden: ["h"], day: "2026-12-23") { q, _ in
            let r = all.filter { $0.category == q.category }; return BookPage(items: r, total: r.count, page: 0)
        }
        XCTAssertEqual(Set(out.map(\.id)), ["c", "d"])
        XCTAssertEqual(out.first { $0.id == "d" }?.reason, "Aún no has leído Poesía")
    }
}
