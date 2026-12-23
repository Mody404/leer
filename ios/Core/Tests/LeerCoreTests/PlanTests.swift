import XCTest
@testable import LeerCore

final class PlanTests: XCTestCase {
    private func plan(_ until: String, since: String = "2026-12-01", from: Double = 0, set: Double = 1) -> Plan { Plan(until: until, since: since, from: from, set: set) }

    func testEachDayAsksForALittleMore() {
        let p = plan("2026-12-10", from: 0.5)
        XCTAssertEqual(Goal(p, progress: 0.5, today: "2026-12-01")!.upTo, 0.55, accuracy: 1e-9)
        XCTAssertEqual(Goal(p, progress: 0.5, today: "2026-12-05")!.upTo, 0.75, accuracy: 1e-9)
        XCTAssertEqual(Goal(p, progress: 0.5, today: "2026-12-10")!.upTo, 1, accuracy: 1e-9)
    }
    func testMetAndLate() {
        let p = plan("2026-12-10")
        XCTAssertTrue(Goal(p, progress: 0.1, today: "2026-12-01")!.met)
        XCTAssertFalse(Goal(p, progress: 0.09, today: "2026-12-01")!.met)
        XCTAssertFalse(Goal(p, progress: 0.9, today: "2026-12-10")!.late)
        XCTAssertTrue(Goal(p, progress: 0.9, today: "2026-12-11")!.late)
    }
    func testNothingWithoutADayOrWhenFinished() {
        XCTAssertNil(Goal(plan(""), progress: 0.2, today: "2026-12-01"))
        XCTAssertNil(Goal(plan("mañana"), progress: 0.2, today: "2026-12-01"))
        XCTAssertNil(Goal(plan("2026-12-10"), progress: 1, today: "2026-12-01"))
    }

    private func backup(_ plans: [String: Plan]?) -> Backup { var b = Backup(lists: [], opinions: [:], words: [], wished: [], hidden: [], days: [:], finished: [], pace: nil); b.plans = plans; return b }
    func testTheLatestPlanWinsOnBothSides() {
        let mine = backup(["a": plan("2026-12-10", set: 5), "b": plan("2026-12-11", set: 1)]), theirs = backup(["a": plan("2026-12-20", set: 2), "b": plan("", set: 9), "c": plan("2027-01-01")])
        for m in [mine.merged(with: theirs, since: nil), theirs.merged(with: mine, since: OwnTrace(backup(nil)))] {
            XCTAssertEqual(m.plans?["a"]?.until, "2026-12-10"); XCTAssertEqual(m.plans?["b"]?.until, ""); XCTAssertEqual(m.plans?["c"]?.until, "2027-01-01")
        }
    }
    /// An app that does not know of plans sends everything back without them.
    func testAnOlderAppDoesNotTakeThemAway() {
        let mine = backup(["a": plan("2026-12-10")])
        XCTAssertEqual(mine.merged(with: backup(nil), since: OwnTrace(mine)).plans, mine.plans)
    }
    func testWhatThePocketBookWrites() throws {
        let b = try Backup(Data(#"{"app":"leer-copia","version":1,"lists":[],"opinions":{},"words":[],"wished":[],"hidden":[],"days":{},"finished":[],"plans":{"x":{"until":"2027-01-05","since":"2026-12-23","from":0,"set":1766500000000.0}}}"#.utf8))
        XCTAssertEqual(b.plans?["x"]?.until, "2027-01-05")
        XCTAssertNil(try Backup(Data(#"{"app":"leer-copia","version":1,"lists":[],"opinions":{},"words":[],"wished":[],"hidden":[],"days":{},"finished":[]}"#.utf8)).plans)
    }
    func testKeptByTheStore() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = Store(directory: dir, owner: "a")
        let none = await s.plan("x"); XCTAssertNil(none)
        await s.setPlan("x", until: "2027-01-05", progress: 0.25)
        let there = await Store(directory: dir, owner: "a").plan("x"); XCTAssertEqual(there?.until, "2027-01-05"); XCTAssertEqual(there?.from, 0.25)
        let copy = try await s.backup(), other = Store(directory: dir, owner: "b")
        let n = try await other.restore(copy); XCTAssertEqual(n, 1)
        let back = await other.plan("x"); XCTAssertEqual(back?.until, "2027-01-05")
        await s.setPlan("x", until: nil, progress: 0.3)
        let gone = await s.plan("x"); XCTAssertNil(gone)
    }
}

final class NamesTests: XCTestCase {
    private func names(_ t: String..., language: String? = "es") -> [String: Int] { Dictionary(uniqueKeysWithValues: Passage.names(in: t, language: language).map { ($0.text, $0.times) }) }

    func testOnlyTheOnesThatAreNames() {
        let t = "Ayer vino Clara. Mañana vendrá otra vez. Mañana dijo Clara que sí. Mañana no. —Mañana —dijo Clara. La calle Mayor. En la calle Mayor vive Clara, y en Mayor compra."
        let n = names(t)
        XCTAssertEqual(n["Clara"], 4); XCTAssertEqual(n["Mayor"], 3); XCTAssertNil(n["Mañana"])
    }
    func testWholeNamesTogether() {
        let t = "Saludó a Ana Valdés. Luego Ana Valdés se fue. Vio a Ana y habló con Ana."
        XCTAssertEqual(names(t), ["Ana Valdés": 4])
    }
    func testNoTitlesNorMonthsNorShouting() {
        let t = String(repeating: "El lunes, en Enero, el Sr. Ruiz leyó el cartel PELIGRO y saludó a don Pedro. ", count: 3)
        XCTAssertEqual(names(t), ["Ruiz": 3, "Pedro": 3])
    }
    func testCommonWordsAreNot() {
        let t = String(repeating: "La casa de la playa era de Marta. Me dijo que la calle de La Cripta y la del bar me gustarían, y La Cripta cerró la puerta. Nueva York. Fue a Nueva York en una nueva nave. ", count: 3)
        XCTAssertEqual(names(t), ["Marta": 3, "Cripta": 6, "Nueva York": 6])
    }
    func testNotInGerman() { XCTAssertTrue(names("Der Hund sah den Hund und den Hund.", language: "de").isEmpty) }
    func testTheMostNamedFirstAndFast() {
        let long = String(repeating: "Entonces miró a Clara y después a Bruno, que hablaba con Clara de otras cosas sin importancia. ", count: 8000), from = Date()
        XCTAssertEqual(Passage.names(in: [long], language: "es").map(\.text), ["Clara", "Bruno"])
        XCTAssertLessThan(Date().timeIntervalSince(from), 12)
    }
}
