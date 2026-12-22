import XCTest
@testable import LeerCore

final class ContractTests: XCTestCase {
    private var dir: URL!
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }
    private func open() -> Store { Store(directory: dir, owner: "o") }
    private func read(_ day: String, _ seconds: Int) -> ReadingSession {
        ReadingSession(id: UUID().uuidString, bookId: "b", day: day, startedAt: 1, endedAt: 2, seconds: seconds, progressFrom: 0, progressTo: 0)
    }

    func testTheWishListSurvivesARestartLatestFirst() async {
        let s = open()
        await s.setWished(Book(id: "1", title: "Uno"), true)
        await s.setWished(Book(id: "2", title: "Dos"), true)
        await s.setWished(Book(id: "3", title: "Tres"), true)
        await s.setWished(Book(id: "1", title: "Uno, corregido"), true) // known already: keeps its place
        await s.setWished(Book(id: "2", title: "Dos"), false)
        let again = open()
        let list = await again.wished(), one = await again.isWished("1"), two = await again.isWished("2")
        XCTAssertEqual(list.map(\.title), ["Tres", "Uno, corregido"])
        XCTAssertTrue(one); XCTAssertFalse(two)
    }
    func testHiddenSuggestionsStayHidden() async {
        let s = open()
        await s.hideSuggestion("1"); await s.hideSuggestion("1"); await s.hideSuggestion("2")
        let hidden = await open().hiddenSuggestions()
        XCTAssertEqual(hidden, ["1", "2"])
    }
    func testWhatIsWishedForIsNotSuggestedEither() async {
        let s = open()
        await s.hideSuggestion("1"); await s.setWished(Book(id: "2", title: "Dos"), true)
        let hidden = await s.hiddenSuggestions()
        XCTAssertEqual(hidden, ["1", "2"])
    }
    func testDailySecondsIncludeTheEmptyDays() async {
        let s = open()
        await s.add(read("2026-02-27", 60)); await s.add(read("2026-03-01", 90)); await s.add(read("2026-03-01", 10))
        let days = await s.dailySeconds(last: 4, until: "2026-03-01")
        XCTAssertEqual(days, [DayAmount(day: "2026-02-26", seconds: 0), DayAmount(day: "2026-02-27", seconds: 60), DayAmount(day: "2026-02-28", seconds: 0), DayAmount(day: "2026-03-01", seconds: 100)])
        let none = await s.dailySeconds(last: 0, until: "2026-03-01"), odd = await s.dailySeconds(last: 3, until: "ayer"), long = await s.dailySeconds(last: 800, until: "2026-03-01")
        XCTAssertEqual(none, []); XCTAssertEqual(odd, []); XCTAssertEqual(long.count, 800)
    }
    func testAStreakCountsTodayOnlyOnceItIsReached() async {
        let s = open()
        for d in ["2026-12-31", "2027-01-01", "2027-01-02"] { await s.add(read(d, 600)) }
        await s.add(read("2027-01-03", 599))
        let before = await s.goalStreak(minutes: 10, today: "2027-01-03")
        XCTAssertEqual(before, 3)
        await s.add(read("2027-01-03", 1))
        let after = await s.goalStreak(minutes: 10, today: "2027-01-03"), broken = await s.goalStreak(minutes: 10, today: "2027-01-05"), harder = await s.goalStreak(minutes: 11, today: "2027-01-03")
        XCTAssertEqual(after, 4); XCTAssertEqual(broken, 0); XCTAssertEqual(harder, 0)
        let zero = await s.goalStreak(minutes: 0, today: "2027-01-03")
        XCTAssertEqual(zero, 0) // no goal, no streak; above all, not for ever
    }
    func testThePaceNeedsSomeReadingAndIgnoresNonsense() async {
        let s = open()
        await s.learnPace(positions: 3, seconds: 150)
        let early = await s.secondsPerPosition()
        XCTAssertNil(early)
        for _ in 0..<5 { await s.learnPace(positions: 3, seconds: 150) }
        for (p, t) in [(0, 60), (-2, 60), (3, 0), (.nan, 60), (3, .infinity), (400, 5), (0.01, 900)] as [(Double, Double)] { await s.learnPace(positions: p, seconds: t) }
        let pace = await open().secondsPerPosition()
        XCTAssertEqual(pace ?? 0, 50, accuracy: 0.001)
    }
    func testThePaceFollowsTheReader() async {
        let s = open()
        for _ in 0..<300 { await s.learnPace(positions: 5, seconds: 500) }
        for _ in 0..<150 { await s.learnPace(positions: 5, seconds: 150) }
        let pace = await s.secondsPerPosition() ?? 0
        XCTAssertLessThan(pace, 45)
    }
    func testMarkdown() {
        let marks = [Mark(bookId: "b", location: "1", label: "Uno", color: .verde, text: "La *luz*\nsegunda línea", note: "Mirar\nesto"),
                     Mark(bookId: "b", location: "2", label: "Uno", color: .rosa, text: "Otra"),
                     Mark(bookId: "b", location: "3", label: "Dos"), // a bookmark, not a highlight
                     Mark(bookId: "b", location: "4", label: "Tres", color: .rosa, text: "Fin")]
        XCTAssertEqual(Format.markdown(title: "El faro", authors: ["Ana Ruiz", "Leo"], marks: marks),
                       "# El faro\n\nAna Ruiz, Leo\n\n## Uno\n\n> La \\*luz\\*\n> segunda línea\n\nMirar\nesto\n\n> Otra\n\n## Tres\n\n> Fin\n")
        XCTAssertEqual(Format.markdown(title: "Solo", authors: [], marks: []), "# Solo\n")
    }
}
