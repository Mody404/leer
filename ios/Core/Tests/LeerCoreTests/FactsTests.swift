import XCTest
@testable import LeerCore

/// What the free catalogues say of a book. The answers have the shape of the real ones, shortened.
final class FactsTests: XCTestCase {
    private func book(_ title: String, _ author: String) -> Book { Book(id: "b", title: title, authors: [author]) }
    private func data(_ s: String) -> Data { Data(s.utf8) }

    func testAppleTakesTheBookAndNotThePackOrTheComic() {
        let d = data(#"""
        {"resultCount":4,"results":[
        {"trackName":"Reina roja (la novela gráfica)","artistName":"Juan Gómez-Jurado & Luis","genres":["Cómics y novelas gráficas","Libros"],"description":"Cómic","trackViewUrl":"https://books.apple.com/es/book/3"},
        {"trackName":"Reina roja + Loba negra (pack)","artistName":"Juan Gómez-Jurado","averageUserRating":5,"userRatingCount":9000,"genres":["Libros"],"description":"Pack"},
        {"trackName":"Reina roja (Antonia Scott 1)","artistName":"Juan Gómez-Jurado","averageUserRating":4.5,"userRatingCount":3134,"genres":["Misterio y suspense","Libros"],"description":"<b>Antonia Scott<\/b> es especial.<br /><br />Muy &amp; especial.","trackViewUrl":"https://books.apple.com/es/book/1"},
        {"trackName":"Reina roja","artistName":"Victoria Aveyard","averageUserRating":4,"userRatingCount":99999,"genres":["Libros"],"description":"Otra"}]}
        """#)
        let a = Facts.apple(d, for: book("Reina roja", "Gómez-Jurado, Juan"))
        XCTAssertEqual(a?.score, Score(source: "Apple Books", stars: 4.5, votes: 3134, link: "https://books.apple.com/es/book/1"))
        XCTAssertEqual(a?.text, "Antonia Scott es especial.\n\nMuy & especial.")
        XCTAssertEqual(a?.genres, ["Misterio y suspense"])
    }
    func testAsksAgainWithoutTheSubtitle() async {
        XCTAssertEqual(Facts.short("Orilla norte: una historia"), "Orilla norte")
        XCTAssertEqual(Facts.short("Orilla norte (Faros 2)"), "Orilla norte")
        XCTAssertNil(Facts.short("Orilla norte"))
        let f = await Facts.find(book("Orilla norte: una historia", "Marcos Olmo")) { u in
            let q = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "term" }?.value
            return Data((q == "Orilla norte Marcos Olmo" ? #"{"results":[{"trackName":"Orilla norte","artistName":"Marcos Olmo","description":"Un faro."}]}"# : #"{"results":[],"docs":[]}"#).utf8)
        }
        XCTAssertEqual(f.summary, "Un faro.")
        var b = book("Emma", "Jane Austen"); b.language = "en"
        XCTAssertEqual(Facts.shop(b), "us"); XCTAssertEqual(Facts.shop(book("Emma", "Jane Austen")), "es")
    }
    func testNothingIsBetterThanAnotherBook() {
        let d = data(#"{"results":[{"trackName":"La niña que se tragó una nube","artistName":"Romain Puértolas","averageUserRating":4,"userRatingCount":10,"description":"x"}]}"#)
        XCTAssertNil(Facts.apple(d, for: book("Come como una niña", "Autor Inventado")))
        XCTAssertNil(Facts.apple(d, for: Book(id: "b", title: "La niña que se tragó una nube")), "sin autor no se puede saber")
        XCTAssertNil(Facts.apple(data("<html>"), for: book("Dune", "Frank Herbert")))
        XCTAssertNil(Facts.openLibrary(data("{}"), for: book("Dune", "Frank Herbert")))
    }
    func testOpenLibraryNeedsAFewVotes() {
        func answer(_ n: Int) -> Data { data(#"{"docs":[{"key":"/works/OL2W","title":"Dune Messiah","author_name":["Frank Herbert"],"ratings_average":3.9,"ratings_count":154},{"key":"/works/OL1W","title":"Dune","author_name":["Frank Herbert"],"ratings_average":4.327044,"ratings_count":\#(n),"first_publish_year":1965,"number_of_pages_median":592}]}"#) }
        let o = Facts.openLibrary(answer(477), for: book("Dune", "Frank Herbert"))
        XCTAssertEqual(o?.score, Score(source: "Open Library", stars: 4.327044, votes: 477, link: "https://openlibrary.org/works/OL1W"))
        XCTAssertEqual(o?.pages, 592); XCTAssertEqual(o?.year, 1965)
        let few = Facts.openLibrary(answer(2), for: book("Dune", "Frank Herbert"))
        XCTAssertNil(few?.score); XCTAssertEqual(few?.year, 1965)
    }
    func testWikipediaTellsTheBookFromTheFilmAndTheAuthor() {
        let d = data(#"""
        {"query":{"pages":[
        {"title":"La chica del tren (película)","index":3,"description":"película de 2016","extract":"La chica del tren es una película basada en la novela de Paula Hawkins."},
        {"title":"Paula Hawkins","index":2,"description":"escritora británica","extract":"Paula Hawkins es una escritora.","fullurl":"https://es.wikipedia.org/wiki/Paula_Hawkins"},
        {"title":"La chica del tren (novela)","index":1,"description":"novela de Paula Hawkins","extract":"La chica del tren es una novela.\u200b\u200b","fullurl":"https://es.wikipedia.org/wiki/N"}]}}
        """#)
        let w = Facts.wikipedia(d, for: book("La chica del tren", "Paula Hawkins"))
        XCTAssertEqual(w.work, Extract(title: "La chica del tren (novela)", text: "La chica del tren es una novela.", link: "https://es.wikipedia.org/wiki/N"))
        XCTAssertEqual(w.author?.title, "Paula Hawkins")
        let other = Facts.wikipedia(d, for: book("La chica del tren", "Otro Escritor"))
        XCTAssertNil(other.work); XCTAssertNil(other.author)
    }
    func testOneThatDoesNotAnswerLeavesTheOthersAndIsAskedAgain() async {
        let dune = book("Dune", "Frank Herbert")
        let f = await Facts.find(dune) { url in
            if url.host == "itunes.apple.com" { throw URLError(.timedOut) }
            if url.host == "openlibrary.org" { return Data(#"{"docs":[{"key":"/works/OL1W","title":"Dune","author_name":["Frank Herbert"],"ratings_average":4.3,"ratings_count":477}]}"#.utf8) }
            return Data("{}".utf8)
        }
        XCTAssertEqual(f.scores.map(\.source), ["Open Library"])
        XCTAssertFalse(f.whole)
        XCTAssertFalse(f.isFresh(now: f.at + 3_700_000)); XCTAssertTrue(f.isFresh(now: f.at + 60_000))
        let none = await Facts.find(dune) { _ in Data("{}".utf8) }
        XCTAssertTrue(none.whole); XCTAssertTrue(none.isEmpty)
        XCTAssertTrue(none.isFresh(now: none.at + 3 * 86_400_000)); XCTAssertFalse(none.isFresh(now: none.at + 40 * 86_400_000))
    }
    func testOnlyTitleAndAuthorAreSent() async {
        let seen = Seen()
        var b = book("Dune & otros", "Frank Herbert"); b.category = "Privada"; b.series = "Secreta"
        _ = await Facts.find(b) { seen.add($0); return Data("{}".utf8) }
        XCTAssertEqual(Set(seen.all.compactMap(\.host)), ["itunes.apple.com", "openlibrary.org", "es.wikipedia.org"])
        for u in seen.all { XCTAssertEqual(u.scheme, "https"); XCTAssertFalse(u.absoluteString.contains("Privada") || u.absoluteString.contains("Secreta")); XCTAssertTrue(u.absoluteString.contains("Dune%20%26%20otros"), u.absoluteString) }
    }
    private final class Seen: @unchecked Sendable { let lock = NSLock(); var all: [URL] = []; func add(_ u: URL) { lock.lock(); all.append(u); lock.unlock() } }

    // MARK: Liking and disliking

    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    func testLikesAreKeptAndLeaveTheOpinionAlone() async throws {
        let dir = folder(), dune = book("Dune", "Frank Herbert")
        let s = Store(directory: dir, owner: "a")
        await s.setOpinion("b", Opinion(stars: 3, text: "Largo"))
        await s.setLiked(dune, true)
        let again = await Store(directory: dir, owner: "a").opinion("b")
        XCTAssertEqual(again?.liked, true); XCTAssertEqual(again?.stars, 3); XCTAssertEqual(again?.text, "Largo")
        var t = await s.tastes()
        XCTAssertEqual(t.liked.map(\.id), ["b"]); XCTAssertEqual(t.disliked, [])
        await s.setOpinion("b", Opinion(stars: 0, text: ""))
        t = await s.tastes(); XCTAssertEqual(t.liked.map(\.id), ["b"], "quitar las estrellas no quita el me gusta")
        await s.setLiked(dune, false)
        t = await s.tastes(); XCTAssertEqual(t.disliked.map(\.id), ["b"]); XCTAssertEqual(t.liked, [])
        let hidden = await s.hiddenSuggestions(); XCTAssertTrue(hidden.contains("b"))
        await s.setLiked(dune, nil)
        let none = await s.opinion("b"); XCTAssertNil(none)
        let free = await s.hiddenSuggestions(); XCTAssertFalse(free.contains("b"))
    }
    func testLikesTravelInTheBackup() async throws {
        let s = Store(directory: folder(), owner: "a"), o = Store(directory: folder(), owner: "a")
        await s.setLiked(book("Dune", "Frank Herbert"), true)
        let n = try await o.restore(s.backup()); XCTAssertEqual(n, 1)
        let t = await o.tastes(); XCTAssertEqual(t.liked.map(\.title), ["Dune"])
    }
    func testAnOpinionFromBeforeLikesStillOpens() throws {
        let o = try JSONDecoder().decode(Opinion.self, from: Data(#"{"stars":4,"text":"Bien"}"#.utf8))
        XCTAssertNil(o.liked); XCTAssertEqual(o.stars, 4)
    }
}
