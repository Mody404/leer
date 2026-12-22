import XCTest
@testable import LeerCore

/// What is kept only on this device: lists, opinions, words, the furthest place, what was finished, and the backup of it all.
final class OwnTests: XCTestCase {
    private var dir: URL!
    private var file: URL { dir.appendingPathComponent("o.json") }
    private var journal: URL { dir.appendingPathComponent("o.diario") }
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }
    private func open(_ owner: String = "o") -> Store { Store(directory: dir, owner: owner) }
    private func book(_ id: String) -> Book { Book(id: id, title: "Libro \(id)", authors: ["Ana"]) }
    private func text(_ s: Store) async -> String { String(decoding: await s.snapshot(), as: UTF8.self) }
    private func fill(_ s: Store) async {
        let a = await s.createList("Verano"), b = await s.createList("Para regalar"), gone = await s.createList("Sobra")
        await s.setInList(a.id, book("1"), true); await s.setInList(a.id, book("2"), true); await s.setInList(b.id, book("1"), true)
        await s.setInList(a.id, book("3"), true); await s.setInList(a.id, book("3"), false)
        await s.deleteList(gone.id)
        await s.setOpinion("1", Opinion(stars: 4, text: "Muy bueno")); await s.setOpinion("2", Opinion(stars: 1, text: "")); await s.setOpinion("2", nil)
        await s.addWord("faro", sentence: "Encendió el faro.", book: book("1"))
        let w = await s.addWord("bajamar", sentence: "Era bajamar.", book: book("1")); await s.setWordKnown(w.id, true)
        let x = await s.addWord("sobra", sentence: "", book: book("1")); await s.removeWord(x.id)
        await s.setWished(book("7"), true); await s.setWished(book("8"), true); await s.hideSuggestion("9")
        await s.noteFinished(book("1"), day: "2026-03-01")
        await s.add(ReadingSession(id: UUID().uuidString, bookId: "1", day: "2026-03-01", startedAt: 1, endedAt: 2, seconds: 600, progressFrom: 0, progressTo: 1))
        await s.learnPace(positions: 20, seconds: 1000)
        await s.save("1", location: "5", progress: 0.5)
    }

    // MARK: Lists

    func testLists() async {
        let s = open()
        let a = await s.createList("  Verano "), b = await s.createList(" ")
        XCTAssertEqual(a.name, "Verano"); XCTAssertEqual(b.name, "Lista"); XCTAssertNotEqual(a.id, b.id)
        await s.setInList(a.id, book("1"), true); await s.setInList(a.id, book("2"), true); await s.setInList(a.id, book("1"), true)
        await s.renameList(a.id, "Playa"); await s.renameList("nadie", "X"); await s.setInList("nadie", book("1"), true)
        var l = await open().lists()
        XCTAssertEqual(l.map(\.name), ["Playa", "Lista"])
        XCTAssertEqual(l[0].books.map(\.id), ["2", "1"]) // the latest first, once each
        await s.setInList(a.id, book("2"), false); await s.deleteList(b.id)
        l = await open().lists()
        XCTAssertEqual(l.map(\.name), ["Playa"]); XCTAssertEqual(l[0].books.map(\.id), ["1"])
    }

    // MARK: Opinions

    func testOpinions() async {
        let s = open()
        await s.setOpinion("a", Opinion(stars: 9, text: " Bien ")); await s.setOpinion("b", Opinion(stars: 3, text: "")); await s.setOpinion("b", Opinion(stars: 0, text: " \n"))
        let again = open()
        let a = await again.opinion("a"), b = await again.opinion("b")
        XCTAssertEqual(a, Opinion(stars: 5, text: "Bien")); XCTAssertNil(b)
        await again.setOpinion("a", nil)
        let none = await open().opinion("a")
        XCTAssertNil(none)
    }

    // MARK: Words

    func testWordsAreKeptOncePerBookLatestFirst() async {
        let s = open()
        let one = await s.addWord("«Faro»,", sentence: "  El «Faro»,\n dijo. ", book: book("1"))
        XCTAssertEqual(one.text, "Faro"); XCTAssertEqual(one.sentence, "El «Faro», dijo.")
        await s.addWord("papa", sentence: "", book: book("1"))
        let same = await s.addWord("faro", sentence: "Otra frase", book: book("1"))
        XCTAssertEqual(same, one)
        await s.addWord("papá", sentence: "", book: book("1")); await s.addWord("faro", sentence: "", book: book("2")); await s.addWord(" … ", sentence: "", book: book("2"))
        await s.setWordKnown(one.id, true)
        let list = await open().words()
        XCTAssertEqual(list.map { "\($0.bookId) \($0.text)" }, ["2 faro", "1 papá", "1 papa", "1 Faro"])
        XCTAssertEqual(list.map(\.known), [false, false, false, true]); XCTAssertEqual(list[0].bookTitle, "Libro 2")
        await s.removeWord(one.id)
        let n = await open().words().count
        XCTAssertEqual(n, 3)
    }

    // MARK: The furthest place

    func testTheFurthestPlaceIsKeptAfterGoingBack() async {
        let s = open()
        let none = await s.furthest("b")
        XCTAssertNil(none)
        await s.save("b", location: "5", progress: 0.5); await s.save("b", location: "6", progress: 0.6); await s.save("b", location: "1", progress: 0.1)
        let f = await open().furthest("b")
        XCTAssertEqual(f?.location, "6"); XCTAssertEqual(f?.progress, 0.6)
    }
    func testLookingAtTheEndIsNotReadingThatFar() async {
        let s = open()
        await s.save("b", location: "99", progress: 0.99, jumped: true)
        var f = await s.furthest("b")
        XCTAssertNil(f)
        await s.save("b", location: "2", progress: 0.02); await s.save("b", location: "90", progress: 0.9, jumped: true)
        f = await open().furthest("b")
        XCTAssertEqual(f?.location, "2")
        await s.save("b", location: "91", progress: 0.91) // and reads on from there
        f = await s.furthest("b")
        XCTAssertEqual(f?.location, "91")
    }
    func testMarkingByHandReachesNothing() async {
        let s = open()
        await s.save("b", location: "3", progress: 0.3); await s.save("b", location: "3", progress: 1, finished: true)
        await s.save("n", location: "", progress: 1, finished: true); await s.save("n", location: "2", progress: 0.2)
        await s.save("b", location: "4", progress: 0.4)
        let b = await s.furthest("b"), n = await s.furthest("n")
        XCTAssertEqual(b?.location, "4"); XCTAssertEqual(n?.location, "2")
        // From another device, which only says 100 %.
        await s.adopt("c", Position(location: #"{"href":"a","locations":{"totalProgression":0.3}}"#, progress: 1, updatedAt: 5, finished: true))
        await s.save("c", location: "x", progress: 0.4)
        let c = await s.furthest("c")
        XCTAssertEqual(c?.location, "x")
    }
    func testWhatAnotherDeviceReadCountsToo() async {
        let s = open()
        await s.save("b", location: "1", progress: 0.1, at: 5); await s.adopt("b", Position(location: "7", progress: 0.7, updatedAt: 9))
        await s.save("b", location: "2", progress: 0.2)
        let f = await s.furthest("b")
        XCTAssertEqual(f?.location, "7")
    }
    func testAFileFromBeforeKnowsTheFurthestPlaceFromTheOnlyOneThereIs() async throws {
        try #"{"positions":{"b":{"position":{"location":"30","progress":0.3,"updatedAt":5,"finished":false},"dirty":false}},"marks":{},"uploads":{},"deletions":[],"sessions":[],"replaced":{}}"#.write(to: file, atomically: true, encoding: .utf8)
        let s = open()
        let before = await s.furthest("b")
        await s.save("b", location: "1", progress: 0.01)
        let after = await s.furthest("b")
        XCTAssertEqual(before?.location, "30"); XCTAssertEqual(after?.location, "30")
    }

    // MARK: Finished

    func testWhatWasFinishedInAYear() async {
        let s = open()
        for (b, d) in [("1", "2026-03-01"), ("1", "2026-03-01"), ("2", "2026-03-01"), ("3", "2026-01-05"), ("1", "2026-12-31"), ("4", "2025-12-31"), ("5", "ayer")] { await s.noteFinished(book(b), day: d) }
        let y = await open().finished(year: "2026"), before = await open().finished(year: "2025"), none = await open().finished(year: "2024")
        XCTAssertEqual(y.map { $0.book.id + " " + $0.day }, ["1 2026-12-31", "2 2026-03-01", "1 2026-03-01", "3 2026-01-05"])
        XCTAssertEqual(before.map(\.book.id), ["4"]); XCTAssertEqual(none, [])
    }

    // MARK: On disk

    func testItAllComesBackAndTakingTheNotesInTwiceDoesNoHarm() async throws {
        let s = open()
        await fill(s)
        let now = await text(s), read = await text(open())
        XCTAssertEqual(read, now)
        let old = try Data(contentsOf: journal)
        await s.compact()
        try old.write(to: journal)
        let twice = await text(open())
        XCTAssertEqual(twice, now)
    }
    func testANoteFromAnEarlierVersionStillOpens() async throws {
        try (#"{"positions":{"b":{"position":{"location":"3","progress":0.3,"updatedAt":5,"finished":false},"dirty":true,"base":0}}}"# + "\n" + #"{"wished":[{"id":"w","title":"W","authors":[],"category":"","format":"epub","addedAt":0}]}"# + "\n").write(to: journal, atomically: true, encoding: .utf8)
        let s = open()
        let p = await s.position("b"), w = await s.isWished("w"), l = await s.lists(), words = await s.words()
        XCTAssertEqual(p?.location, "3"); XCTAssertTrue(w); XCTAssertEqual(l, []); XCTAssertEqual(words, [])
    }

    // MARK: Backup

    func testABackupGoesToANewDevice() async throws {
        let s = open(), new = open("p")
        await fill(s)
        let n = try await new.restore(await s.backup())
        // 2 lists, 3 books in them, 1 opinion, 2 words, 2 wishes, 1 hidden, 1 day, 1 finished
        XCTAssertEqual(n, 13)
        for (a, b) in [(s, new), (s, open("p"))] {
            let l = await (a.lists(), b.lists()), w = await (a.words(), b.words()), q = await (a.wished(), b.wished()), f = await (a.finished(year: "2026"), b.finished(year: "2026"))
            XCTAssertEqual(l.0, l.1); XCTAssertEqual(w.0, w.1); XCTAssertEqual(q.0, q.1); XCTAssertEqual(f.0, f.1)
            let o = await b.opinion("1"), sec = await b.seconds(on: "2026-03-01"), pace = await b.secondsPerPosition(), h = await b.hiddenSuggestions()
            XCTAssertEqual(o?.stars, 4); XCTAssertEqual(sec, 600); XCTAssertEqual(pace, 50); XCTAssertTrue(h.contains("9"))
        }
    }
    func testRestoringTwiceAddsNothingTheSecondTime() async throws {
        let s = open()
        await fill(s)
        let copy = try await s.backup(), before = await text(s)
        let same = try await s.restore(copy)
        let after = await text(s)
        XCTAssertEqual(same, 0); XCTAssertEqual(after, before)
        let new = open("p")
        _ = try await new.restore(copy)
        let once = await text(new), again = try await new.restore(copy), twice = await text(new)
        XCTAssertEqual(again, 0); XCTAssertEqual(once, twice)
    }
    func testRestoringAddsAndNeverDeletes() async throws {
        let s = open(), here = open("p")
        await fill(s)
        let mine = await here.createList("verano"); await here.setInList(mine.id, book("5"), true)
        await here.setOpinion("1", Opinion(stars: 2, text: "Lo de ahora")); await here.setWished(book("w"), true)
        await here.addWord("Faro", sentence: "Aquí", book: book("1"))
        await here.add(ReadingSession(id: "x", bookId: "1", day: "2026-03-01", startedAt: 1, endedAt: 2, seconds: 900, progressFrom: 0, progressTo: 1))
        _ = try await here.restore(await s.backup())
        let l = await here.lists(), o = await here.opinion("1"), w = await here.wished(), words = await here.words(), sec = await here.seconds(on: "2026-03-01")
        XCTAssertEqual(l.map(\.name), ["verano", "Para regalar"]); XCTAssertEqual(l[0].books.map(\.id), ["5", "2", "1"])
        XCTAssertEqual(o?.text, "Lo de ahora"); XCTAssertEqual(w.map(\.id), ["w", "8", "7"]); XCTAssertEqual(sec, 900)
        XCTAssertEqual(words.filter { $0.text.lowercased() == "faro" }.map(\.sentence), ["Aquí"])
    }
    private func fails(_ data: Data, _ e: BackupError, line: UInt = #line) async {
        let s = open()
        let before = await text(s)
        do { _ = try await s.restore(data); XCTFail("accepted", line: line) } catch { XCTAssertEqual(error as? BackupError, e, line: line); XCTAssertFalse(error.localizedDescription.isEmpty) }
        let after = await text(s)
        XCTAssertEqual(after, before, line: line)
    }
    func testOtherFilesAreTurnedAway() async throws {
        let s = open()
        await fill(s)
        let copy = try await s.backup(), whole = String(decoding: copy, as: UTF8.self)
        await fails(Data(), .foreign); await fails(Data("# Subrayados".utf8), .foreign); await fails(Data("{}".utf8), .foreign); await fails(Data("[1]".utf8), .foreign)
        await fails(try Data(contentsOf: journal), .foreign); await fails(Data(#"{"app":"otra","version":1}"#.utf8), .foreign)
        for part in [30, copy.count / 2, copy.count - 1] { await fails(copy.prefix(part), .damaged) }
        await fails(Data(whole.replacingOccurrences(of: "\"stars\":4", with: "\"stars\":\"x\"").utf8), .damaged)
        await fails(Data(whole.replacingOccurrences(of: "\"version\":1", with: "\"version\":2").utf8), .newer)
        await fails(Data(#"{"app":"leer-copia","version":3,"cosas":[]}"#.utf8), .newer)
    }
    func testABackupHoldsNothingItShouldNot() async throws {
        let s = open()
        await fill(s)
        let o = try JSONSerialization.jsonObject(with: await s.backup()) as? [String: Any]
        XCTAssertEqual(Set(o?.keys.map { $0 } ?? []), ["app", "version", "lists", "opinions", "words", "wished", "hidden", "days", "finished", "pace"])
    }
    func testNonsenseInABackupIsLeftOut() async throws {
        let b = Backup(lists: [], opinions: ["1": Opinion(stars: 0, text: " "), "2": Opinion(stars: 77, text: "")], words: [], wished: [book("1"), book("1")], hidden: ["a", "a"], days: ["ayer": 5, "2026-01-01": -4, "2026-01-02": 9_999_999], finished: [Finished(book: book("1"), day: "x")], pace: .init(positions: 0, seconds: 0))
        let s = open()
        let n = try await s.restore(b.data())
        XCTAssertEqual(n, 4)
        let o = await s.opinion("2"), d = await s.seconds(on: "2026-01-02"), p = await s.secondsPerPosition()
        XCTAssertEqual(o?.stars, 5); XCTAssertEqual(d, 86_400); XCTAssertNil(p)
    }
    /// With the phone just restarted and still locked.
    func testNoBackupWhileTheFilesCannotBeRead() async throws {
        await fill(open()); await open().compact()
        let kept = dir.appendingPathComponent("aparte")
        try FileManager.default.moveItem(at: file, to: kept); try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        let s = open()
        do { _ = try await s.backup(); XCTFail() } catch { XCTAssertEqual(error as? BackupError, .notReady) }
        await s.addWord("faro", sentence: "Otra", book: book("1"))
        await s.save("1", location: "1", progress: 0.1)
        try FileManager.default.removeItem(at: file); try FileManager.default.moveItem(at: kept, to: file)
        await s.hideSuggestion("z")
        let words = await s.words().map(\.text), f = await s.furthest("1"), l = await s.lists().count
        XCTAssertEqual(words, ["bajamar", "faro"]); XCTAssertEqual(f?.location, "5"); XCTAssertEqual(l, 2)
    }

    // MARK: Highlights in a PDF

    func testAStretchOfAPdf() {
        let s = PdfSpan(page: 3, start: 120, length: 45)
        XCTAssertEqual(PdfSpan(location: s.location), s)
        XCTAssertEqual(PdfSpan(location: #"{"page":3,"start":120,"length":45,"estilo":"ondas"}"#), s)
        var m = Mark(bookId: "b", location: s.location, label: "Página 3", color: .verde, text: "algo")
        XCTAssertEqual(m.style, .relleno)
        m.style = .ondas
        XCTAssertEqual(m.style, .ondas); XCTAssertEqual(PdfSpan(location: m.location), s); XCTAssertEqual(Place(m.location), .page(3))
        for bad in ["3", "", "{", #"{"page":0,"start":1,"length":1}"#, #"{"page":1,"start":-1,"length":1}"#, #"{"page":1,"start":1,"length":0}"#, #"{"href":"a","locations":{"position":3}}"#] { XCTAssertNil(PdfSpan(location: bad)) }
        let l = #"{"href":"a","locations":{"position":3}}"#
        XCTAssertEqual(Place(l), .locator(l))
    }

    // MARK: Series

    func testASeriesIsFoundByItsNameWithOrWithoutTheNumber() {
        for name in ["Inspectora Lottie Parker", "Inspectora Lottie Parker #14"] {
            let q = Query(wholeSeries: name)
            XCTAssertEqual(q.text, "Inspectora Lottie Parker"); XCTAssertNil(q.series)
        }
        XCTAssertEqual(Query(wholeSeries: "¡!").series, "¡!") // no word to look for
    }
}
