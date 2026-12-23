import XCTest
@testable import LeerCore

/// A library the size of the real one. The limits are generous: they are there for what grows badly, not for a slow computer.
final class BigTests: XCTestCase {
    private static let words = ["marea", "Faro", "sombra", "Último", "invierno", "costa", "Ángel", "secreto", "noche", "río", "¿Quién", "luz", "tormenta", "ñandú", "casa"]
    private static func book(_ i: Int) -> Book {
        let w = words
        var b = Book(id: "id\(i)", title: "\(w[i % 15]) \(w[(i / 15) % 15]) \(i)", authors: ["Autor \(w[(i * 7) % 15]) \(i % 900)"], category: "Carpeta \(i % 40)", addedAt: Double((i * 7919) % 10_000))
        if i % 3 == 0 { b.series = "Serie \(i % 900) #\(i % 9 + 1)" }
        if i % 5 == 0 { b.finished = true; b.progress = 1; b.readAt = Double(i) }
        return b
    }
    private static let library = (0..<10_000).map(book)

    @discardableResult
    private func timed<T>(_ name: String, under limit: Double, _ work: () throws -> T) rethrows -> T {
        let start = Date(), out = try work(), took = Date().timeIntervalSince(start)
        print("MEDIDA \(name): \(Int(took * 1000)) ms")
        XCTAssertLessThan(took, limit, name)
        return out
    }

    func testTheWholeLibraryAtOnce() {
        let all = Self.library
        var s = Stacks()
        timed("Stacks, de 60 en 60", under: 8) { for p in stride(from: 0, to: all.count, by: 60) { s.add(Array(all[p..<min(p + 60, all.count)])) } }
        XCTAssertEqual(s.ids.count, 10_000)
        timed("Buscar y ordenar por título", under: 8) { var q = Query(); q.text = "fa"; _ = q.answer(from: all) }
        timed("Ordenar por título", under: 8) { XCTAssertEqual(Query().answer(from: all).count, 10_000) }
        timed("Ordenar por autor", under: 8) { var q = Query(); q.sort = .author; XCTAssertEqual(q.answer(from: all).count, 10_000) }
    }
    func testWritersPageByPage() {
        let all = Self.library.sorted { $0.authors[0] < $1.authors[0] }
        var w: [Writer] = []
        timed("Autores, de 60 en 60", under: 8) { for p in stride(from: 0, to: all.count, by: 60) { w = Writer.adding(Array(all[p..<min(p + 60, all.count)]), to: w) } }
        XCTAssertGreaterThan(w.count, 800)
    }
    func testLongSeries() {
        let one = (0..<300).map { i -> Book in var b = Book(id: "s\(i)", title: "Tomo \(i)", authors: ["Ana Ruiz"]); b.series = "Crónicas del mar #\(i % 90 + 1)"; b.finished = i % 2 == 0; return b }
        timed("Ordenar una serie de 300", under: 4) { _ = Series.sorted(one) }
        timed("El siguiente de una serie de 300", under: 4) { _ = Sequels.current(in: one) }
        let done = Self.library.filter { $0.finished == true }
        timed("Últimas series entre 2.000 terminados", under: 4) { _ = Sequels.last(finished: done, reading: []) }
        timed("Logros con 2.000 terminados", under: 4) { _ = Achievement.all(finished: done, days: [], seconds: 0) }
    }
}
