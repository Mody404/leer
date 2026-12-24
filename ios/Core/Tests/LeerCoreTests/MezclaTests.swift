import XCTest
@testable import LeerCore

final class MezclaTests: XCTestCase {
    private struct Case: Decodable { var mine: Backup; var theirs: Backup; var was: Backup? }
    /// Puts together what `pocketbook/prueba-mezcla.py` makes up, for it to compare with what the PocketBook app does.
    func testTheSameAsInThePocketBook() throws {
        guard let from = ProcessInfo.processInfo.environment["LEER_CASOS"] else { throw XCTSkip("solo desde pocketbook/prueba-mezcla.py") }
        var out = Data()
        for l in try Data(contentsOf: URL(fileURLWithPath: from)).split(separator: 10) {
            let c = try JSONDecoder().decode(Case.self, from: Data(l))
            out.append(try c.mine.merged(with: c.theirs, since: c.was.map(OwnTrace.init)).data()); out.append(10)
        }
        try out.write(to: URL(fileURLWithPath: from + ".iphone"))
    }
    private func backup(_ more: String, words: String = "") throws -> Backup { try JSONDecoder().decode(Backup.self, from: Data(#"{"app":"leer-copia","version":1,"lists":[],"opinions":{},"words":[\#(words)],"wished":[],"hidden":[],"days":{},"finished":[]\#(more)}"#.utf8)) }
    /// An app from before them sends everything back without tastes nor plans, and with nothing changed here they were taken for removed.
    func testAnOldAppTakesNothingAway() throws {
        let mine = try backup(#","likings":{"genres":["negra"],"avoided":[],"authors":[],"moods":[],"lengths":[],"languages":[],"lean":{}},"plans":{"b":{"until":"2027-01-01","since":"2026-12-01","from":0,"set":5}}"#)
        let all = mine.merged(with: try backup(""), since: OwnTrace(mine))
        XCTAssertEqual(all.likings?.genres, [.negra]); XCTAssertEqual(all.plans?["b"]?.until, "2027-01-01")
    }
    /// Were each to keep its own, two devices would be correcting each other for ever.
    func testTwoPlansOfTheSameMomentEndUpTheSame() throws {
        let a = try backup(#","plans":{"b":{"until":"2027-01-01","since":"2026-12-01","from":0,"set":5}}"#), b = try backup(#","plans":{"b":{"until":"2027-02-02","since":"2026-12-01","from":0,"set":5}}"#)
        XCTAssertEqual(a.merged(with: b, since: nil).plans, b.plans)
    }
    /// The PocketBook writes down where a word was: it has to come back from here with it.
    func testTheWordKeepsItsPlace() throws {
        let b = try backup("", words: #"{"id":"w","text":"faro","sentence":"","bookId":"b","bookTitle":"T","savedAt":1,"known":false,"location":"aquí"}"#)
        XCTAssertEqual(try JSONDecoder().decode(Backup.self, from: b.data()).words.first?.location, "aquí")
    }
}
