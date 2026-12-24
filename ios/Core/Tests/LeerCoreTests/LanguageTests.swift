import XCTest
@testable import LeerCore

final class LanguageTests: XCTestCase {
    override func tearDown() { Language.set("es", words: [:]) }

    func testSpanishIsWrittenAsItIs() {
        Language.set("es", words: [:])
        XCTAssertEqual(tr("Página \(3) de \(10)"), "Página 3 de 10")
        XCTAssertEqual(tr("Guardar"), "Guardar")
    }
    func testAnotherLanguageMayChangeTheOrder() {
        Language.set("de", words: ["Guardar": "Sichern", "Página {} de {}": "Seite {} von {}", "«{}», de {}": "{2}: „{1}“"])
        XCTAssertEqual(tr("Guardar"), "Sichern")
        XCTAssertEqual(tr("Página \(3) de \(10)"), "Seite 3 von 10")
        XCTAssertEqual(tr("«\("Momo")», de \("Ende")"), "Ende: „Momo“")
    }
    func testWhatIsPutInIsNotReadAsAGap() {
        Language.set("de", words: ["«{}» y «{}»": "„{}“ und „{}“"])
        XCTAssertEqual(tr("«\("{}")» y «\("{2}")»"), "„{}“ und „{2}“")
    }
    func testTheNumbersInWhatTheServerAnswersAreNotPartOfTheText() {
        Language.set("en", words: ["Ya tienes {} peticiones pendientes": "You already have {} pending requests", "Datos no válidos": "Invalid data"])
        XCTAssertEqual(tr(known: "Ya tienes 50 peticiones pendientes"), "You already have 50 pending requests")
        XCTAssertEqual(tr(known: "Datos no válidos"), "Invalid data")
        XCTAssertEqual(tr(known: "Quedan 3 días"), "Quedan 3 días")
    }
    func testWhatIsMissingStaysInSpanish() {
        Language.set("de", words: [:])
        XCTAssertEqual(tr("Faltan \(2)"), "Faltan 2")
    }
    func testChoosesTheFirstLanguageItKnows() {
        XCTAssertEqual(Language.best(["pl-PL", "de-AT", "en"]), "de")
        XCTAssertEqual(Language.best(["pt-BR"]), "pt")
        XCTAssertEqual(Language.best(["ja"]), "en")
        XCTAssertEqual(Language.best([]), "es")
    }
    func testNumbersFollowTheLanguage() {
        Language.set("en", words: [:])
        XCTAssertEqual(Format.size(1_572_864), "1.5 MB"); XCTAssertEqual(Format.percent(0.45), "45%")
        Language.set("de", words: [:])
        XCTAssertEqual(Format.size(1_572_864), "1,5 MB"); XCTAssertEqual(Format.percent(0.45), "45 %")
    }
    /// The files of the app: the same texts in all of them, each with the same gaps.
    func testEveryLanguageIsComplete() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Leer/Idiomas").standardized
        func words(_ code: String) throws -> [String: String] { try JSONDecoder().decode([String: String].self, from: Data(contentsOf: folder.appendingPathComponent("\(code).json"))) }
        let all = Set(try words("en").keys)
        XCTAssertGreaterThan(all.count, 1000)
        for code in Language.known where code != "es" {
            let w = try words(code)
            XCTAssertEqual(Set(w.keys).symmetricDifference(all), [], code)
            for (k, v) in w {
                XCTAssertEqual(Language.gaps(k), Language.gaps(v), "\(code): \(k)")
                XCTAssertFalse(v.isEmpty, "\(code): \(k)")
                XCTAssertEqual(k.hasPrefix(" "), v.hasPrefix(" "), "\(code): \(k)"); XCTAssertEqual(k.hasSuffix(" "), v.hasSuffix(" "), "\(code): \(k)")
            }
        }
    }
}
