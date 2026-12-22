import XCTest
@testable import LeerCore

final class PassageTests: XCTestCase {
    func testOnlyWholeNamesCount() {
        let text = "Ana llegó. Mañana, dijo Ána, hablaremos con Anabel y con ANA."
        let found = Passage.mentions(of: "Ana", in: text)
        XCTAssertEqual(found.map(\.match), ["Ana", "Ána", "ANA"])
        XCTAssertEqual(found.last?.after, ".")
        XCTAssertTrue(found[0].before.isEmpty)
        XCTAssertTrue(Passage.mentions(of: "  ", in: text).isEmpty)
    }
    func testANameSplitBetweenLines() {
        XCTAssertEqual(Passage.mentions(of: "Ana  Ruiz", in: "vino Ana\n   Ruiz ayer").map(\.match), ["Ana Ruiz"])
    }
    func testWholeByItsNeighbours() {
        XCTAssertTrue(Passage.isWhole(before: "dijo ", after: ", y"))
        XCTAssertFalse(Passage.isWhole(before: "dijo M", after: " y"))
        XCTAssertFalse(Passage.isWhole(before: "", after: "bel"))
        XCTAssertTrue(Passage.isWhole(before: "", after: ""))
    }
    func testTheSentenceAroundAWord() {
        XCTAssertEqual(Passage.sentence(before: "Era tarde. El viejo ", "faro", after: " no se\n encendía. Nadie supo por qué."), "El viejo faro no se encendía.")
        XCTAssertEqual(Passage.sentence(before: "Llegó el Sr. ", "Ruiz", after: " a las 3.5 horas! Y luego"), "Llegó el Sr. Ruiz a las 3.5 horas!")
        XCTAssertEqual(Passage.sentence(before: "", "solo", after: ""), "solo")
        // Paragraphs may come glued together.
        XCTAssertEqual(Passage.sentence(before: "Se fue.Volvió con el ", "mapa", after: ".Nadie más"), "Volvió con el mapa.")
        XCTAssertEqual(Passage.sentence(before: "—¿Qué dices? —preguntó. ¿Y el ", "mapa", after: "? No sé"), "¿Y el mapa?")
    }
    func testAVeryLongSentenceIsCut() {
        let s = Passage.sentence(before: String(repeating: "largo ", count: 200), "aquí", after: String(repeating: " largo", count: 200))
        XCTAssertLessThanOrEqual(s.count, 420)
        XCTAssertTrue(s.contains("aquí"))
    }
    func testQuotingWithItsBook() {
        XCTAssertEqual(Passage.quote("Hola", title: "El faro", authors: ["Ana Ruiz", "Luis"]), "«Hola»\nEl faro, Ana Ruiz, Luis")
        XCTAssertEqual(Passage.quote("Hola", title: "El faro", authors: []), "«Hola»\nEl faro")
    }
    func testTextOfAPdf() {
        XCTAssertEqual(Passage.joined("una pala-\nbra parti-\nda y\notra"), "una palabra partida y otra")
        XCTAssertEqual(Passage.joined("Ana-\nMaría"), "Ana-María")
    }
    func testOrderInTheBook() {
        func m(_ l: String) -> Mark { Mark(bookId: "b", location: l, label: "") }
        let a = m("{\"href\":\"a\",\"locations\":{\"totalProgression\":0.2}}"), b = m("{\"href\":\"a\",\"locations\":{\"totalProgression\":0.7}}")
        XCTAssertEqual(Passage.inOrder([b, a]).map(\.id), [a.id, b.id])
        let p = m("{\"page\":3,\"start\":50,\"length\":4}"), q = m("{\"page\":3,\"start\":7,\"length\":4}"), r = m("2"), s = m("12")
        XCTAssertEqual(Passage.inOrder([s, p, q, r]).map(\.id), [r.id, q.id, p.id, s.id])
        // What says nothing of its place goes last, as it came.
        let x = m("epubcfi(/6/4)"), y = m("epubcfi(/6/2)")
        XCTAssertEqual(Passage.inOrder([x, y, a]).map(\.id), [a.id, x.id, y.id])
    }
    func testRestReminder() {
        var r = RestClock()
        for n in 0..<19 { XCTAssertFalse(r.tick(minutes: 20, at: Double(n * 60))) }
        XCTAssertFalse(r.tick(minutes: 20, at: 19 * 60))
        XCTAssertTrue(r.tick(minutes: 20, at: 20 * 60))
        for n in 21..<40 { XCTAssertFalse(r.tick(minutes: 20, at: Double(n * 60))) }
        XCTAssertTrue(r.tick(minutes: 20, at: 40 * 60))
        // Away for a good while: that was the rest.
        XCTAssertFalse(r.tick(minutes: 20, at: 60 * 60))
        XCTAssertFalse(r.tick(minutes: 0, at: 61 * 60))
    }
}

final class ReadAgainTests: XCTestCase {
    func testTheTimeStartsOverWithANewReading() {
        var c = BookClock()
        c.open(at: 0); c.add(600, upTo: 1)
        c.open(at: 0.98, finished: true)
        XCTAssertEqual(c.total, 600)
        c.open(at: 0.02, finished: true); c.add(60, upTo: 0.05)
        XCTAssertEqual(c.total, 60)
        c.open(at: 0.05, finished: true)
        XCTAssertEqual(c.total, 60)
    }
}
