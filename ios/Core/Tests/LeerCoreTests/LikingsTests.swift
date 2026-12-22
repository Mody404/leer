import XCTest
@testable import LeerCore

final class LikingsTests: XCTestCase {
    private func b(_ id: String, _ a: String = "Ana", _ c: String = "2025", series: String? = nil, language: String? = nil) -> Book {
        var b = Book(id: id, title: "Título \(id)", authors: [a], category: c); b.series = series; b.language = language; return b
    }
    func testNamesOfLibrariesAndCatalogues() {
        XCTAssertEqual(Genre.of("Ciencia ficción y fantasía"), [.cienciaFiccion, .fantasia])
        XCTAssertEqual(Genre.of("Ciencia y naturaleza"), [.ciencia])
        XCTAssertEqual(Genre.of("Misterio y suspense"), [.suspense])
        XCTAssertEqual(Genre.of("Novela histórica"), [.historica])
        XCTAssertEqual(Genre.of("Historia"), [.historia])
        XCTAssertEqual(Genre.of("Biografías y memorias"), [.biografia])
        XCTAssertEqual(Genre.of("Ficción y literatura"), [.narrativa])
        XCTAssertEqual(Genre.of(["Libros", "Novela negra", "Ficción y literatura"]), [.negra])
        XCTAssertEqual(Genre.of("No ficción"), [.ensayo])
        for none in ["2025", "Libros", "Updates enero", ""] { XCTAssertTrue(Genre.of(none).isEmpty, none) }
    }
    func testEveryGenreIsFoundByItsOwnName() { for g in Genre.allCases { XCTAssertEqual(Genre.of(g.name), [g]) } }
    func testMoods() {
        XCTAssertEqual(Mood.gripping.fits([.negra], pages: nil), true); XCTAssertEqual(Mood.gripping.fits([.poesia], pages: nil), false); XCTAssertNil(Mood.gripping.fits([], pages: 90))
        XCTAssertEqual(Mood.short.fits([], pages: 200), true); XCTAssertEqual(Mood.short.fits([], pages: 600), false); XCTAssertNil(Mood.short.fits([.negra], pages: nil))
    }
    func testScoreAndLearning() {
        var l = Likings(); l.genres = [.negra]; l.avoided = [.terror, .suspense]; l.authors = ["Eva Gómez"]; l.languages = ["es"]
        XCTAssertGreaterThan(l.score(b("1"), kinds: [.negra]), l.score(b("1"), kinds: []))
        XCTAssertLessThan(l.score(b("1"), kinds: [.terror]), 0)
        XCTAssertFalse(l.avoids([.negra, .suspense]), "lo que se pidió manda"); XCTAssertTrue(l.avoids([.terror]))
        XCTAssertGreaterThan(l.score(b("1", "EVA GOMEZ"), kinds: []), 3)
        XCTAssertLessThan(l.score(b("1", language: "en"), kinds: [.negra]), 0)
        let before = l
        l.learn([.poesia], wanted: true); XCTAssertGreaterThan(l.score(b("1"), kinds: [.poesia]), 0)
        l.learn([.poesia], wanted: true, back: true); XCTAssertEqual(l.score(b("1"), kinds: [.poesia]), before.score(b("1"), kinds: [.poesia]), accuracy: 0.001)
        for _ in 0..<50 { l.learn([.humor], wanted: false) }
        XCTAssertGreaterThanOrEqual(l.lean["humor"]!, -4)
    }
    func testDeck() async {
        var l = Likings(); l.genres = [.negra]; l.avoided = [.terror]; l.authors = ["Eva"]
        let h = History(finished: [b("leido", "Ana", "Policiaca")], reading: [], genres: ["Policiaca", "Terror", "2025"].map { Category(name: $0, count: 20) })
        let all = [b("leido", "Ana", "Policiaca"), b("n1", "Leo", "Policiaca"), b("n2", "Leo", "Policiaca"), b("n3", "Pío", "Policiaca"), b("t", "Sam", "Terror"), b("e", "Eva"), b("s3", "Mar", "Policiaca", series: "Faro 3"), b("fuera", "Noa"), b("x", "Zoe")]
        let deck = await Suggestions.deck(suited: [], from: h, tastes: Tastes(likings: l), hidden: ["fuera"], day: "2026-12-23") { q, p in
            let r = all.filter { (q.author == nil || $0.authors.contains(q.author!)) && (q.category == nil || $0.category == q.category) }
            return BookPage(items: p == 0 ? r : [], total: r.count, page: p)
        }
        XCTAssertEqual(Set(deck.map(\.id)), ["n1", "n2", "n3", "e", "x"]); XCTAssertEqual(deck.count, 5)
        XCTAssertEqual(deck.first?.id, "e"); XCTAssertEqual(deck.last?.id, "x")
        XCTAssertEqual(deck.first?.reason, "Elegiste a Eva"); XCTAssertEqual(deck.first { $0.id == "n1" }?.reason, "Porque te gusta Policiaca")
        XCTAssertFalse(zip(deck, deck.dropFirst()).contains { $0.book.authors == $1.book.authors })
    }
    func testAnswersGuideSuggestionsWithNothingRead() async {
        var l = Likings(); l.genres = [.fantasia]; l.avoided = [.terror]
        let genres = [Category(name: "Terror", count: 900), Category(name: "Ensayo", count: 800), Category(name: "Fantasía", count: 30)]
        let s = await Suggestions.make(finished: [], reading: [], day: "2026-12-23", genres: genres, tastes: Tastes(likings: l)) { q, _ in
            let r = (0..<8).map { Book(id: "\(q.category ?? "")\($0)", title: "\(q.category ?? "") \($0) x", authors: ["\(q.category ?? "")\($0)"], category: q.category ?? "") }
            return BookPage(items: r, total: 8, page: 0)
        }
        XCTAssertEqual(s.first?.book.category, "Fantasía"); XCTAssertFalse(s.contains { $0.book.category == "Terror" })
    }
    func testKeptOnTheDeviceAndInTheBackup() async throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), other = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: d); try? FileManager.default.removeItem(at: other) }
        let s = Store(directory: d, owner: "a")
        let none = await s.likings(); XCTAssertNil(none)
        var l = Likings(); l.genres = [.humor]; l.lean = ["humor": 1]
        await s.setLikings(l); await s.hideSuggestion("q"); await s.hideSuggestion("w"); await s.showSuggestion("q")
        let again = Store(directory: d, owner: "a")
        let kept = await again.likings(), hidden = await again.hiddenSuggestions(), t = await again.tastes()
        XCTAssertEqual(kept, l); XCTAssertEqual(hidden, ["w"]); XCTAssertEqual(t.likings, l)
        let new = Store(directory: other, owner: "b"); _ = try await new.restore(try await again.backup())
        let restored = await new.likings(); XCTAssertEqual(restored, l)
    }
}
