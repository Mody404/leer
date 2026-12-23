import XCTest
@testable import LeerCore

private actor Shelf: OwnAPI {
    var version = 0, data: Data?, puts = 0, intruder: (@Sendable () async -> Void)?
    func own(have: Int?) -> OwnAnswer { OwnAnswer(version: version, data: data) }
    func putOwn(_ d: Data, base: Int) async -> Int? {
        puts += 1
        if let i = intruder { intruder = nil; await i() }
        guard base == version else { return nil }
        version += 1; data = d; return version
    }
    func interrupt(_ f: @escaping @Sendable () async -> Void) { intruder = f }
}

final class SocialTests: XCTestCase {
    private func device() -> Store { Store(directory: FileManager.default.temporaryDirectory.appendingPathComponent("leer-\(UUID().uuidString)"), owner: "a") }
    private func b(_ id: String) -> Book { Book(id: id, title: "T \(id)", authors: ["Ana"]) }

    func testTwoDevicesEndUpWithTheSame() async throws {
        let phone = device(), tablet = device(), s = Shelf()
        await phone.setLiked(b("1"), true); await phone.setWished(b("2"), true)
        try await Sync.own(phone, s)
        let news = try await Sync.own(tablet, s); XCTAssertTrue(news)
        let liked = await tablet.tastes().liked.map(\.id), wished = await tablet.wished().map(\.id)
        XCTAssertEqual(liked, ["1"]); XCTAssertEqual(wished, ["2"])
        // Taken back on one, it goes from the other too.
        await tablet.setWished(b("2"), false); try await Sync.own(tablet, s); try await Sync.own(phone, s)
        let left = await phone.wished(); XCTAssertEqual(left, [])
    }
    func testBothChangedAndNothingIsLost() async throws {
        let phone = device(), tablet = device(), s = Shelf()
        await phone.setWished(b("0"), true); try await Sync.own(phone, s); try await Sync.own(tablet, s)
        let l = await phone.createList("Verano"); await phone.setInList(l.id, b("1"), true)
        await tablet.setWished(b("9"), true)
        try await Sync.own(phone, s); try await Sync.own(tablet, s); try await Sync.own(phone, s)
        for d in [phone, tablet] {
            let lists = await d.lists(), wished = await d.wished()
            XCTAssertEqual(lists.map(\.name), ["Verano"]); XCTAssertEqual(Set(wished.map(\.id)), ["0", "9"])
        }
    }
    func testNothingNewIsNotSentAgain() async throws {
        let phone = device(), s = Shelf()
        try await Sync.own(phone, s); var n = await s.puts; XCTAssertEqual(n, 0, "sin nada que guardar no se manda nada")
        await phone.hideSuggestion("x"); try await Sync.own(phone, s); try await Sync.own(phone, s)
        n = await s.puts; XCTAssertEqual(n, 1)
        let tablet = device(); try await Sync.own(tablet, s); try await Sync.own(tablet, s)
        n = await s.puts; XCTAssertEqual(n, 1, "lo recién traído no se devuelve")
    }
    func testAnotherDeviceWritesInTheMiddle() async throws {
        let phone = device(), tablet = device(), s = Shelf()
        await phone.setWished(b("1"), true); await tablet.setWished(b("2"), true)
        await s.interrupt { try? await Sync.own(tablet, s) }
        try await Sync.own(phone, s); try await Sync.own(tablet, s)
        let a = await phone.wished().map(\.id), c = await tablet.wished().map(\.id)
        XCTAssertEqual(Set(a), ["1", "2"]); XCTAssertEqual(Set(c), ["1", "2"])
    }
    func testTheMinutesStayOnEachDevice() async throws {
        let phone = device(), tablet = device(), s = Shelf()
        await phone.add(ReadingSession(id: "s", bookId: "1", day: "2026-12-22", startedAt: 1, endedAt: 60_001, seconds: 60, progressFrom: 0, progressTo: 0.1)); await phone.setWished(b("1"), true)
        try await Sync.own(phone, s); try await Sync.own(tablet, s)
        let n = await tablet.seconds(on: "2026-12-22"); XCTAssertEqual(n, 0)
    }
    func testWhatToAskFor() throws {
        func item(_ t: String, _ a: String, _ y: String = "2019") -> String { #"{"trackName":"\#(t)","artistName":"\#(a)","releaseDate":"\#(y)-01-01T08:00:00Z","artworkUrl100":"https://is1-ssl.mzstatic.com/image/x/100x100bb.jpg"}"# }
        let d = Data("{\"results\":[\([item("Barrio Alto (Inspectora Vela 1)", "Marcos Olmo"), item("Orilla norte (Serie Inspectora Vela 2)", "Marcos Olmo & Tere Paz"), item("Orilla norte", "Marcos Olmo"), item("Sal (Edición especial)", "Irene Prado"), item("Solo (Otra saga 4)", "Eva Sol")].joined(separator: ","))]}".utf8)
        let w = Wanted.understand(d)
        XCTAssertEqual(w.map { "\($0.kind.rawValue):\($0.title)" }, ["series:Inspectora Vela", "book:Barrio Alto", "book:Orilla norte", "book:Sal", "book:Solo"])
        XCTAssertEqual(w[0].count, 2); XCTAssertEqual(w[1].year, 2019); XCTAssertEqual(w[1].cover, "https://is1-ssl.mzstatic.com/image/x/300x450bb.jpg")
        XCTAssertEqual(w[2].found(in: [Book(id: "z", title: "Orilla Norte", authors: ["Olmo, Marcos"])])?.id, "z")
        XCTAssertNil(w[2].found(in: [Book(id: "z", title: "Orilla sur", authors: ["Marcos Olmo"])]))
        XCTAssertTrue(Wanted.understand(Data("<html>".utf8)).isEmpty)
        XCTAssertTrue(Wanted.question("sol & luna + más").absoluteString.contains("term=sol%20%26%20luna%20%2B%20m%C3%A1s"))
    }
}
