import XCTest
@testable import LeerCore

final class DuelTests: XCTestCase {
    private func b(_ id: String, readAt: Double? = nil, progress: Double? = nil) -> Book {
        var b = Book(id: id, title: "Libro \(id)"); b.readAt = readAt; b.progress = progress; return b
    }

    // MARK: One against another

    func testTheOneThatWinsStaysUntilThereAreNoMore() {
        var d = Duel(["a", "b", "c", "d"].map { b($0) })!
        XCTAssertEqual([d.left.id, d.right?.id], ["a", "b"]); XCTAssertEqual(d.round, 1); XCTAssertEqual(d.rounds, 3); XCTAssertNil(d.winner)
        d.choose("b")
        // It stays on its side: only the other one changes.
        XCTAssertEqual([d.left.id, d.right?.id], ["c", "b"]); XCTAssertEqual(d.round, 2)
        d.choose("b"); d.choose("d")
        XCTAssertEqual(d.winner?.id, "d"); XCTAssertEqual(d.round, 3)
        XCTAssertEqual(d.ranking.map(\.id), ["d", "b", "c", "a"], "el último en caer, el primero")
    }
    func testAnyOtherAnswerIsLeftAlone() {
        var d = Duel([b("a"), b("b")])!
        d.choose("z"); XCTAssertNil(d.winner)
        d.choose("a"); d.choose("b"); XCTAssertEqual(d.winner?.id, "a", "terminado, ya no cambia")
    }
    func testOneBookOrTheSameTwiceIsNoDuel() {
        XCTAssertNil(Duel([])); XCTAssertNil(Duel([b("a")])); XCTAssertNil(Duel([b("a"), b("a")]))
    }

    // MARK: Left halfway

    func testForgottenAreThoseLeftHalfwayLongAgo() {
        let day = 86_400_000.0, now = 1_000 * day
        let list = [b("hoy", readAt: now, progress: 0.5), b("hace-40", readAt: now - 40 * day, progress: 0.2), b("hace-90", readAt: now - 90 * day, progress: 0.7),
                    b("sin-fecha", progress: 0.5), b("apenas", readAt: now - 90 * day, progress: 0.005), b("justo", readAt: now - 30 * day, progress: 0.3)]
        // The one that is furthest along first: it is the least that is left.
        XCTAssertEqual(Forgotten.find(in: list, now: Int64(now)).map(\.id), ["hace-90", "justo", "hace-40"])
    }

    // MARK: How tastes change

    private func t(_ name: String, _ hours: Double) -> Recap.Amount { .init(name: name, seconds: hours * 3600) }
    func testGenresThatGrowAndThoseThatFade() {
        let c = TasteChange(before: [[t("Negra", 6), t("Viajes", 2)], [t("Negra", 2)]], now: [[t("Negra", 2)], [t("Terror", 6), t("Viajes", 2), t("2025", 5)]])
        XCTAssertEqual(c?.growing.map(\.name), ["Terror"]); XCTAssertEqual(c?.fading.map(\.name), ["Negra"])
        XCTAssertEqual(c?.fading.first?.before ?? 0, 0.8, accuracy: 0.001); XCTAssertEqual(c?.fading.first?.now ?? 0, 0.2, accuracy: 0.001)
    }
    func testWithLittleReadingThereIsNothingToCompare() {
        XCTAssertNil(TasteChange(before: [], now: [[t("Terror", 6)]])); XCTAssertNil(TasteChange(before: [[t("Terror", 0.5)]], now: [[t("Negra", 6)]]))
        XCTAssertNil(TasteChange(before: [[t("Terror", 6)]], now: [[t("Terror", 5)]]), "todo sigue igual")
    }
}
