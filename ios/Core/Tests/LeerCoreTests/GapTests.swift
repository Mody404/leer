import XCTest
@testable import LeerCore

final class GapTests: XCTestCase {
    private func b(_ series: String, _ title: String = "x") -> Book { var b = Book(id: UUID().uuidString, title: title, authors: ["Ana Ruiz"]); b.series = series; return b }
    func testVolumes() {
        XCTAssertEqual(Series.volumes("Faros 1-3"), 1...3)
        XCTAssertEqual(Series.volumes("Faros, libro 2"), 2...2)
        XCTAssertEqual(Series.volumes("Faros III"), 3...3)
        XCTAssertNil(Series.volumes("Faros 1.5"))
        XCTAssertNil(Series.volumes("Faros"))
    }
    func testMissing() {
        XCTAssertEqual(Series.missing(in: [b("Faros #1"), b("Faros, libro 4")]), [2, 3])
        XCTAssertEqual(Series.missing(in: [b("Mares 1-2"), b("Mares 4")]), [3])
        XCTAssertEqual(Series.missing(in: [b("Diario", "Diario 1"), b("Diario", "Diario 3")]), [2])
        XCTAssertEqual(Series.missing(in: [b("Isla 7")]), [])
        XCTAssertEqual(Series.missing(in: [b("Larga 1"), b("Larga 40")]), [])
        XCTAssertEqual(Series.missing(in: [b("Faros 1"), b("Faros 3"), b("Faros", "El fin")]), [])
        XCTAssertEqual(Series.missing(in: []), [])
    }
    func testAsksByItsNumber() throws {
        let g = try JSONDecoder().decode(SeriesGaps.self, from: Data(#"{"page":0,"total":1,"items":[{"name":"Faros","authors":["Ana Ruiz"],"have":[1,4],"missing":[2,3]}]}"#.utf8))
        XCTAssertEqual(g.items[0].request(2).title, "Faros 2")
        XCTAssertTrue(g.items[0].request(2).isSame(as: g.items[0].request(2)))
    }
}
