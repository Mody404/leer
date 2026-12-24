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
    func testAPhraseIsFoundThoughThePDFCutsItsLines() {
        let page = "La luz del\nfaro cruzaba la ba-\nhía cada doce"
        let found = Passage.found("DEL FARO cruzaba", inPDF: page)
        XCTAssertEqual(found.map(\.match), ["del faro cruzaba"])
        XCTAssertEqual(found.first?.before, "La luz ")
        XCTAssertEqual(Passage.found("bahia", inPDF: page).map(\.match), ["bahía"])
        // Unlike a name, what is looked for may be a piece of a word.
        XCTAssertEqual(Passage.found("cruz", inPDF: page).count, 1)
        XCTAssertTrue(Passage.found(" ", inPDF: page).isEmpty)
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

final class FindingMarksTests: XCTestCase {
    private let marks = [
        Mark(bookId: "b", location: "1", label: "Capítulo uno", color: .azul, text: "El faro no se encendía", note: "Preguntar a Luis"),
        Mark(bookId: "b", location: "2", label: "Capítulo dos", color: .rosa, text: "Ana bajó al puerto"),
        Mark(bookId: "b", location: "3", label: "El mapa"),
    ]
    private func found(_ words: String, _ c: HighlightColor? = nil) -> [String] { Passage.found(marks, words, color: c).map(\.location) }
    func testInTheTextTheNoteAndTheName() {
        XCTAssertEqual(found("FARO"), ["1"]); XCTAssertEqual(found("luis"), ["1"]); XCTAssertEqual(found("mapa"), ["3"])
        XCTAssertEqual(found("capitulo"), ["1", "2"])
        XCTAssertEqual(found("puerto  ana"), ["2"])
        XCTAssertEqual(found("  "), ["1", "2", "3"]); XCTAssertEqual(found("nada"), [])
    }
    func testByColour() {
        XCTAssertEqual(found("", .azul), ["1"]); XCTAssertEqual(found("capítulo", .rosa), ["2"]); XCTAssertEqual(found("faro", .rosa), [])
    }
}

/// "¿Por dónde ibas?": what came right before the page.
final class LastReadTests: XCTestCase {
    func testWholeSentencesAndParagraphs() {
        let before = "Capítulo uno\nEra tarde. El faro no se encendía.\nNadie supo por qué. Ana bajó al puerto."
        XCTAssertEqual(Passage.lastRead(before: before, page: "\nAl día siguiente llovió."), before)
        XCTAssertEqual(Passage.lastRead(before: before, page: "\nAl día siguiente llovió.", limit: 60), "Nadie supo por qué. Ana bajó al puerto.")
        XCTAssertEqual(Passage.lastRead(before: before, page: "\nAl día", limit: 70), "El faro no se encendía.\nNadie supo por qué. Ana bajó al puerto.")
    }
    /// The sentence that goes on on the page is finished with it, and nothing after that is told.
    func testTheSentenceThatRunsOntoThePage() {
        XCTAssertEqual(Passage.lastRead(before: "Era tarde. El fa", page: "ro no se encendía. Murió el capitán."), "Era tarde. El faro no se encendía.")
        // It ends with its paragraph, whether it has a full stop or not.
        XCTAssertEqual(Passage.lastRead(before: "Era tarde. El faro", page: " de siempre\nMurió el capitán."), "Era tarde. El faro de siempre")
        // It does not end on the page: what follows is still unread.
        XCTAssertEqual(Passage.lastRead(before: "Era tarde. El faro", page: " no se"), "Era tarde.")
    }
    func testASentenceThatEndedRightThere() {
        XCTAssertEqual(Passage.lastRead(before: "Era tarde. El faro ardía. ", page: "Murió el capitán."), "Era tarde. El faro ardía.")
        XCTAssertEqual(Passage.lastRead(before: "«Era tarde.", page: "» Murió el capitán."), "«Era tarde.»")
        XCTAssertEqual(Passage.lastRead(before: "Era tarde.", page: " Murió el capitán."), "Era tarde.")
    }
    func testNothingBefore() {
        XCTAssertEqual(Passage.lastRead(before: "", page: "Era tarde."), "")
        XCTAssertEqual(Passage.lastRead(before: " \n ", page: "Era tarde."), "")
    }
    /// A sentence longer than there is room for is better cut than left out.
    func testOneEndlessSentence() {
        let long = String(repeating: "largo ", count: 100)
        let out = Passage.lastRead(before: long, page: " y más", limit: 120)
        XCTAssertTrue(out.hasPrefix("… largo")); XCTAssertTrue(out.hasSuffix("largo…"))
        XCTAssertLessThanOrEqual(out.count, 130)
        XCTAssertFalse(out.contains("más"))
    }
    func testTheLimitCounts() {
        let before = (1...200).map { "Esta es la frase \($0)." }.joined(separator: " ")
        let out = Passage.lastRead(before: before, page: "\nFin")
        XCTAssertLessThanOrEqual(out.count, 1400); XCTAssertGreaterThan(out.count, 1300)
        XCTAssertTrue(out.hasPrefix("Esta es la frase")); XCTAssertTrue(out.hasSuffix("frase 200."))
    }
    func testPlainTextOfAChapter() {
        let html = "<html><head><title>No</title><style>p{}</style></head><body><h1>Uno</h1><p>Ma&ntilde;ana, dijo&nbsp;<i>Ana</i> &#8212; y &#x201C;s&iacute;&#x201D;.</p>\n<p>Fin &amp; ya&hellip;</p><script>x()</script></body></html>"
        XCTAssertEqual(Passage.plainText(html: html), "Uno\nMañana, dijo Ana — y “sí”.\nFin & ya…")
        XCTAssertEqual(Passage.plainText(html: "&amp;lt; &nada; &#0; &"), "&lt; &nada; &#0; &")
    }
}

/// A PDF has lines, not paragraphs, and on each page its number and the name of the book.
final class PdfTextTests: XCTestCase {
    func testLinesBecomeParagraphs() {
        let page = "La primera línea es bastante larga, y sigue en la segun-\nda línea, que también lo es, y en la tercera ya\nse acaba.\nOtro párrafo que ocupa igualmente lo que una línea y\nse corta en la siguiente"
        XCTAssertEqual(Passage.ofPDF(before: [], page: page).page, "La primera línea es bastante larga, y sigue en la segunda línea, que también lo es, y en la tercera ya se acaba.\nOtro párrafo que ocupa igualmente lo que una línea y se corta en la siguiente")
    }
    func testAParagraphOverTwoPages() {
        let a = "EL FARO\nEra una noche oscura y muy larga, y el pobre hom-\n12", b = "EL FARO\nbre no sabía qué hacer con ella, ni con nada de nada.\n13"
        let t = Passage.ofPDF(before: [a], page: b)
        XCTAssertEqual(t.before + t.page, "Era una noche oscura y muy larga, y el pobre hombre no sabía qué hacer con ella, ni con nada de nada.")
        XCTAssertEqual(t.before, "Era una noche oscura y muy larga, y el pobre hom")
    }
    func testWordsOfTwoPagesDoNotStick() {
        let t = Passage.ofPDF(before: ["Era una noche oscura y"], page: "muy larga.")
        XCTAssertEqual(t.before + t.page, "Era una noche oscura y muy larga.\n")
    }
    func testDialogueStaysInItsLines() {
        XCTAssertEqual(Passage.ofPDF(before: [], page: "—¿Vienes con nosotros al faro esta noche?\n—No.\n—Pues adiós.").page, "—¿Vienes con nosotros al faro esta noche?\n—No.\n—Pues adiós.\n")
    }
    func testAPageOfNothing() {
        let t = Passage.ofPDF(before: ["", "  \n"], page: "")
        XCTAssertEqual(t.before, ""); XCTAssertEqual(t.page, "")
        XCTAssertEqual(Passage.lastRead(before: t.before, page: t.page), "")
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
