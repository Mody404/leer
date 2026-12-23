import XCTest
@testable import LeerCore

/// A server that keeps what is one's own, and two devices that change it.
private actor Shelf: OwnAPI {
    var version = 0, data: Data?, puts = 0, sent = 0, slow = false
    func own(have: Int?) async -> OwnAnswer {
        let a = OwnAnswer(version: version, data: have == version ? nil : data)
        if a.data != nil { sent += 1 }
        if slow { slow = false; try? await Task.sleep(for: .milliseconds(80)) }
        return a
    }
    func putOwn(_ d: Data, base: Int) -> Int? {
        puts += 1
        guard base == version else { return nil }
        version += 1; data = d; return version
    }
    func put(back d: Data?, _ v: Int) { data = d; version = v }
    func beSlow() { slow = true }
}

final class OwnSyncTests: XCTestCase {
    private var a: Store!, b: Store!, dir: URL!
    private var s: Shelf!
    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("leer-\(UUID().uuidString)")
        a = Store(directory: dir, owner: "a"); b = Store(directory: dir, owner: "b"); s = Shelf()
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }
    private func book(_ id: String) -> Book { Book(id: id, title: "T \(id)", authors: ["Ana"]) }
    /// Until both know what the other did. Neither has anything to say afterwards.
    private func settle(line: UInt = #line) async throws {
        for d in [a!, b!, a!] { try await Sync.own(d, s) }
        let before = await s.puts
        for d in [b!, a!, b!] { let new = try await Sync.own(d, s); XCTAssertFalse(new, line: line) }
        let after = await s.puts
        XCTAssertEqual(before, after, "se siguen mandando cosas", line: line)
        let x = try await a.backup(), y = try await b.backup()
        XCTAssertEqual(String(decoding: x, as: UTF8.self), String(decoding: y, as: UTF8.self), line: line)
    }

    func testWhatWasTakenAwayDoesNotComeBack() async throws {
        let list = await a.createList("Verano"), other = await a.createList("Playa")
        await a.setInList(list.id, book("1"), true); await a.setInList(other.id, book("1"), true); await a.setInList(other.id, book("2"), true)
        await a.setWished(book("w"), true); await a.setLiked(book("t"), true); await a.hideSuggestion("h")
        let word = await a.addWord("faro", sentence: "", book: book("1"))
        try await settle()
        await a.deleteList(list.id); await a.setInList(other.id, book("1"), false); await a.setWished(book("w"), false); await a.setLiked(book("t"), nil); await a.showSuggestion("h"); await a.removeWord(word.id)
        await b.setWished(book("nuevo"), true) // the other one has something to say too
        try await settle()
        for d in [a!, b!] {
            let l = await d.lists(), w = await d.wished(), t = await d.tastes(), h = await d.hiddenSuggestions(), words = await d.words()
            XCTAssertEqual(l.map(\.name), ["Playa"]); XCTAssertEqual(l[0].books.map(\.id), ["2"]); XCTAssertEqual(w.map(\.id), ["nuevo"])
            XCTAssertEqual(t.liked, []); XCTAssertEqual(h, ["nuevo"]); XCTAssertEqual(words, [])
        }
    }
    func testAChangeOnOneSideIsNotUndoneByTheOther() async throws {
        let l = await a.createList("Verano"), w = await a.addWord("faro", sentence: "", book: book("1"))
        await a.setOpinion("1", Opinion(stars: 3, text: "Bien"))
        try await settle()
        await a.setOpinion("1", Opinion(stars: 5, text: "Bien")); await a.renameList(l.id, "Agosto"); await a.setWordKnown(w.id, true)
        await b.setLiked(book("1"), true)
        // The one with the old ones is the last to speak.
        try await Sync.own(a, s); try await settle()
        for d in [a!, b!] {
            let o = await d.opinion("1"), lists = await d.lists(), words = await d.words()
            XCTAssertEqual(o?.stars, 5); XCTAssertEqual(o?.liked, true); XCTAssertEqual(lists.map(\.name), ["Agosto"]); XCTAssertEqual(words.map(\.known), [true])
        }
    }
    func testWhatIsChangedWinsOverWhatIsTakenAway() async throws {
        let l = await a.createList("Verano"); await a.setInList(l.id, book("1"), true); await a.setOpinion("1", Opinion(stars: 3, text: ""))
        try await settle()
        await a.deleteList(l.id); await a.setOpinion("1", nil)
        await b.setInList(l.id, book("2"), true); await b.setOpinion("1", Opinion(stars: 4, text: ""))
        try await settle()
        let lists = await a.lists(), o = await a.opinion("1")
        XCTAssertEqual(lists.map { $0.books.map(\.id) }, [["2", "1"]]); XCTAssertEqual(o?.stars, 4)
    }
    func testTheSameListMadeByHandOnBoth() async throws {
        let x = await a.createList("Verano"), y = await b.createList("verano")
        await a.setInList(x.id, book("1"), true); await b.setInList(y.id, book("2"), true)
        try await settle()
        let lists = await b.lists()
        XCTAssertEqual(lists.count, 1); XCTAssertEqual(Set(lists.flatMap { $0.books.map(\.id) }), ["1", "2"])
    }
    func testWhatWasFinishedIsNeverLost() async throws {
        await a.setWished(book("0"), true); try await settle()
        await a.noteFinished(book("1"), day: "2026-01-01"); await b.setWished(book("9"), true)
        try await Sync.own(b, s); try await settle()
        let f = await b.finished(year: "2026")
        XCTAssertEqual(f.map(\.book.id), ["1"])
    }
    /// Put back from yesterday's copy, or made anew.
    func testAServerThatGoesBackTakesNothingAway() async throws {
        await a.setWished(book("1"), true); try await settle()
        let old = await s.data, v = await s.version
        await a.setWished(book("2"), true); await a.createList("Verano"); try await settle()
        await s.put(back: old, v); try await settle()
        for d in [a!, b!] { let w = await d.wished(), l = await d.lists(); XCTAssertEqual(Set(w.map(\.id)), ["1", "2"]); XCTAssertEqual(l.count, 1) }
        await s.put(back: nil, 0); try await settle()
        let there = await s.data
        XCTAssertNotNil(there)
    }
    /// An answer from before arriving after a newer one.
    func testTwoRoundsAtOnce() async throws {
        await a.setWished(book("1"), true); try await settle()
        let a = self.a!, s = self.s!
        await b.setWished(book("1"), false); try await Sync.own(b, s)
        await s.beSlow()
        async let one = Sync.own(a, s), two = Sync.own(a, s)
        _ = try await (one, two)
        try await settle()
        let w = await a.wished()
        XCTAssertEqual(w, [])
    }
    func testComingFromTheVersionBefore() async throws {
        // It only wrote down the version and whether anything had changed.
        let l = await a.createList("Verano"); try await settle()
        for name in ["a", "b"] {
            let store = name == "a" ? a! : b!
            await store.compact()
            let file = dir.appendingPathComponent("\(name).json")
            var o = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any], base = o["ownBase"] as! [String: Any]
            base["trace"] = nil; o["ownBase"] = base
            try JSONSerialization.data(withJSONObject: o).write(to: file)
        }
        a = Store(directory: dir, owner: "a"); b = Store(directory: dir, owner: "b")
        try await settle()
        await a.deleteList(l.id); await b.setWished(book("1"), true)
        try await settle()
        let lists = await b.lists()
        XCTAssertEqual(lists, [])
    }
    func testItIsNotBroughtAgainWhenNothingIsNew() async throws {
        await a.setWished(book("1"), true); try await settle()
        let n = await s.sent
        try await Sync.own(a, s); try await Sync.own(b, s)
        let after = await s.sent, pending = await a.hasOwnToSend()
        XCTAssertEqual(n, after); XCTAssertFalse(pending)
        await a.setWished(book("2"), true)
        let now = await a.hasOwnToSend()
        XCTAssertTrue(now)
    }
    func testWhatABookIsAboutIsNotSent() async throws {
        var x = book("1"); x.description = String(repeating: "resumen ", count: 200)
        await a.setWished(x, true)
        for d in [a!, b!, a!] { try await Sync.own(d, s) }
        let puts = await s.puts
        XCTAssertEqual(puts, 1)
        let n = await s.data?.count ?? 0, mine = await a.wished().first?.description
        XCTAssertLessThan(n, 1000); XCTAssertNotNil(mine)
    }
}
