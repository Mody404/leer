import XCTest
@testable import LeerCore

final class ManageTests: XCTestCase {
    func testThePictureWithTheCode() {
        for s in ["libros.ejemplo.com", "http://192.168.1.4:8080", "libros.ejemplo.com/a+b"] {
            let p = Pairing(server: s, code: "K7QM-4RXD"); XCTAssertEqual(Pairing(p.url.absoluteString), p)
        }
        for t in ["", "hola", "https://vincular?servidor=a.com&codigo=K7QM4RXD", "leer://otra?servidor=a.com&codigo=K7QM4RXD", "leer://vincular?servidor=a.com&codigo=K7", "leer://vincular?codigo=K7QM4RXD"] { XCTAssertNil(Pairing(t), t) }
        XCTAssertTrue(Pairing.fits("k7qm 4rxd")); XCTAssertFalse(Pairing.fits("k7qm 4rx"))
    }
    private func book() throws -> ManagedBook {
        try JSONDecoder().decode(ManagedBook.self, from: Data(#"{"id":"b","title":"Orila","authors":["Olmo, Marcos"],"category":"2025","series":"Bahía 2","format":"epub","addedAt":1,"state":"hidden","edited":false,"sent":true,"newFile":false,"hasCover":true,"path":"b.epub","reports":0,"readers":2,"coverV":3}"#.utf8))
    }
    func testOnlyWhatChangedIsSent() throws {
        let b = try book()
        XCTAssertEqual(b.book.coverV, 3)
        let same = BookEdit(from: b, title: " Orila ", authors: "Olmo, Marcos\n", category: "2025", series: "Bahía 2", description: "", language: "", year: "")
        XCTAssertTrue(same.isEmpty)
        let e = BookEdit(from: b, title: "Orilla", authors: "Marcos Olmo\n\nTere Paz", category: " ", series: "", description: "", language: "es", year: "")
        let sent = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(e)) as? [String: Any])
        XCTAssertEqual(Set(sent.keys), ["title", "authors", "series", "language"], "sin género no se queda: vacío no cuenta")
        XCTAssertEqual(sent["authors"] as? [String], ["Marcos Olmo", "Tere Paz"]); XCTAssertEqual(sent["series"] as? String, "")
    }
}
extension ManageTests {
    func testAnOpinionRemembersWhetherItIsShared() async throws {
        let s = Store(directory: FileManager.default.temporaryDirectory.appendingPathComponent("leer-\(UUID().uuidString)"), owner: "a")
        await s.setOpinion("1", Opinion(stars: 4, text: "", shared: true))
        await s.setLiked(Book(id: "1", title: "T"), true)
        let o = await s.opinion("1"); XCTAssertEqual(o?.shared, true); XCTAssertEqual(o?.liked, true)
        await s.setOpinion("1", nil); let left = await s.opinion("1"); XCTAssertNil(left?.shared); XCTAssertEqual(left?.liked, true)
    }
}
