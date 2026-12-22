import XCTest
@testable import LeerCore

final class ShelfTests: XCTestCase {
    private func book(_ id: String, _ title: String, _ author: String = "Ana Ruiz", format: BookFormat = .epub, series: String? = nil, category: String = "") -> Book {
        var b = Book(id: id, title: title, authors: author.isEmpty ? [] : [author], category: category, format: format)
        b.series = series
        return b
    }

    func testCopiesTakeOnePlace() {
        var s = Stacks([book("p", "El faro", format: .pdf), book("x", "Marea"), book("e", "El Faro")])
        XCTAssertEqual(s.list.map(\.id), ["p", "x"]); XCTAssertEqual(s.list[0].copies.count, 2); XCTAssertEqual(s.list[0].book.id, "e")
        s.update("p", progress: 0.4, finished: false)
        XCTAssertEqual(s.list[0].book.id, "p")
        s.add([book("e", "El Faro"), book("e2", "el faro")])
        XCTAssertEqual(s.list[0].copies.count, 3); XCTAssertEqual(s.ids.count, 4)
    }
    func testWhatIsNotACopy() {
        let s = Stacks([book("1", "El faro"), book("2", "El faro", "Luis Vega"), book("3", "El faro", ""), book("4", "El faro", ""), book("5", "El faro: la guía"), book("6", "El faro", series: "Costa 2")])
        XCTAssertEqual(s.list.count, 6)
        XCTAssertEqual(Stacks([book("1", "El faro"), book("2", "El faro")], together: false).list.count, 2)
        XCTAssertEqual(Stacks.copies(of: book("1", "El faro"), in: [book("1", "El faro"), book("2", "El faro", format: .pdf), book("3", "Marea")]).map(\.id), ["2"])
    }
    func testAchievements() {
        let done = (1...10).map { book("\($0)", "Libro número \($0)", series: "Costa \($0)", category: "Género \($0 % 2 == 0 ? "a" : "b")") }
        let a = Achievement.all(finished: done, days: ["2026-12-31", "2027-01-01", "2027-01-02", "2027-01-04", "2027-01-01"], seconds: 7300)
        func have(_ id: String) -> Int { a.first { $0.id == id }!.have }
        XCTAssertEqual(have("diez"), 10); XCTAssertEqual(have("autor"), 10); XCTAssertEqual(have("serie"), 10)
        XCTAssertEqual(have("semana"), 3); XCTAssertEqual(have("horas"), 2); XCTAssertEqual(have("generos"), 2)
        XCTAssertEqual(Achievement.all(finished: [], days: [], seconds: 0).filter(\.done).count, 0)
    }
    func testChallenge() {
        XCTAssertEqual(Challenge(year: "2027", goal: 24, done: 12, today: "2027-07-02").ahead, 0)
        XCTAssertEqual(Challenge(year: "2027", goal: 24, done: 0, today: "2026-12-22").text, "Vas al día")
        XCTAssertEqual(Challenge(year: "2027", goal: 24, done: 3, today: "2027-01-10").text, "Vas 3 libros por delante")
        XCTAssertEqual(Challenge(year: "2027", goal: 24, done: 2, today: "2027-12-01").text, "Te quedan 22 libros")
        XCTAssertEqual(Challenge(year: "2026", goal: 24, done: 23, today: "2027-01-01").text, "Faltó 1 libro")
        XCTAssertEqual(Challenge(year: "2026", goal: 24, done: 26, today: "2026-12-22").text, "Reto cumplido, y 2 más")
    }
    func testGoalsTravelInTheBackup() throws {
        let plain = Data("{\"app\":\"leer-copia\",\"version\":1}".utf8), full = BackupGoals.add(["2027": 24, "2026": 12], to: plain)
        XCTAssertEqual(String(decoding: full, as: UTF8.self), "{\"app\":\"leer-copia\",\"version\":1,\"retos\":{\"2026\":12,\"2027\":24}}")
        XCTAssertEqual(BackupGoals.read(full), ["2027": 24, "2026": 12])
        XCTAssertEqual(BackupGoals.add([:], to: plain), plain); XCTAssertEqual(BackupGoals.read(plain), [:])
        XCTAssertEqual(BackupGoals.read(Data("{\"retos\":{\"x\":3,\"2027\":0,\"2028\":9999}}".utf8)), [:])
    }
    func testWordsAndNames() {
        XCTAssertEqual(Notes.words([("faro", "La luz\ndel faro", "Mar"), ("*a*", "", "Mar"), ("ola", "", "Sol")]), "# Mis palabras\n\n## Mar\n\n- **faro**: La luz del faro\n- **\\*a\\***\n\n## Sol\n\n- **ola**\n")
        XCTAssertEqual(Notes.fileName("¿Quién? 1/2: el mar"), "¿Quién 1 2 el mar"); XCTAssertEqual(Notes.fileName("../"), "Libro")
    }
}
