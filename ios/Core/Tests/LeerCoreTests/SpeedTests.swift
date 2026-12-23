import XCTest
@testable import LeerCore

/// Years of reading in one store: that nothing grows with the square of what there is. The limits are generous.
final class SpeedTests: XCTestCase {
    private var dir: URL!
    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }
    private func timed<T>(_ name: String, under limit: Double, _ work: () async throws -> T) async rethrows -> T {
        let start = Date(), out = try await work(), took = Date().timeIntervalSince(start)
        print("MEDIDA \(name): \(String(format: "%.1f", took * 1000)) ms")
        XCTAssertLessThan(took, limit, name)
        return out
    }
    private static func book(_ i: Int) -> Book { Book(id: "libro\(i)", title: "Título \(i)", authors: ["Autora \(i % 300)"], category: "Novela", addedAt: Double(i)) }
    private static func place(_ n: Int) -> String { #"{"href":"OEBPS/Text/c\#(n % 40).xhtml","type":"application/xhtml+xml","title":"Capítulo \#(n % 40)","locations":{"position":\#(n),"progression":0.4321,"totalProgression":0.1234}}"# }
    private static func contents() -> Store.Contents {
        var c = Store.Contents()
        for i in 0..<5000 { c.positions["libro\(i)"] = .init(position: Position(location: place(i), progress: 0.5, updatedAt: Int64(i + 1)), dirty: i < 500) }
        c.furthest = c.positions.mapValues(\.position)
        for i in 0..<8000 { c.marks["m\(i)"] = Mark(id: "m\(i)", bookId: "libro\(i % 200)", location: place(i), label: "Capítulo", color: .verde, text: String(repeating: "texto subrayado ", count: 12), note: "") }
        c.sessions = (0..<3000).map { ReadingSession(id: "s\($0)", bookId: "libro\($0 % 200)", day: "2026-01-01", startedAt: 1, endedAt: 60_001, seconds: 60, progressFrom: 0, progressTo: 0.1) }
        c.lists = (0..<20).map { l in BookList(id: "l\(l)", name: "Lista \(l)", books: (0..<100).map { book(l * 100 + $0) }) }
        c.words = (0..<4000).map { Word(id: "w\($0)", text: "palabra\($0)", sentence: "Una frase con la palabra\($0) dentro.", bookId: "libro\($0 % 50)", bookTitle: "T", savedAt: Int64(10_000 - $0)) }
        c.opinions = Dictionary(uniqueKeysWithValues: (0..<2000).map { ("libro\($0)", Opinion(stars: $0 % 5 + 1, text: "Bien", liked: true)) })
        c.wished = (0..<500).map(book); c.finished = (0..<2000).map { Finished(book: book($0), day: "2026-01-01") }
        return c
    }

    func testYearsOfReading() async throws {
        try JSONEncoder().encode(Self.contents()).write(to: dir.appendingPathComponent("a.json"))
        let s = await timed("abrir: crear el almacén (hilo principal)", under: 1) { Store(directory: dir, owner: "a") }
        _ = await timed("abrir: primera pregunta", under: 5) { await s.position("libro1") }
        let copy = try await timed("copia entera", under: 5) { try await s.backup() }
        print("MEDIDA tamaño de la copia: \(copy.count / 1000) KB")
        _ = await timed("subrayados, todos", under: 2) { await s.highlights() }
        _ = await timed("frase del día", under: 2) { await s.quote(day: "2026-12-23") }
        _ = await timed("estilo de 8.000 subrayados", under: 2) { await s.highlights().map(\.style) }
        let books = (0..<2000).map(Self.book)
        await timed("posición de 2.000 libros, uno a uno", under: 2) { for b in books { _ = await s.position(b.id) } }
        _ = await timed("posición de 2.000 libros, de una vez", under: 1) { await s.positions(of: books.map(\.id)) }
        await timed("100 sesiones con 3.000 sin enviar", under: 2) { for i in 0..<100 { await s.add(ReadingSession(id: "n\(i)", bookId: "b", day: "2026-01-02", startedAt: 1, endedAt: 60_001, seconds: 60, progressFrom: 0, progressTo: 0.1)) } }
        _ = await timed("¿hay algo propio sin enviar?", under: 2) { await s.hasOwnToSend() }
        let other = Store(directory: dir, owner: "c"), theirs = try await s.toSend()!
        _ = try await timed("juntar lo propio con lo del servidor", under: 5) { try await other.take(theirs, version: 1) }
        await other.setWished(Self.book(9999), true)
        _ = try await timed("juntarlo otra vez, con cambios", under: 5) { try await other.take(theirs, version: 2) }
        await timed("escribirlo todo de nuevo", under: 5) { await s.compact() }
        let new = Store(directory: dir, owner: "b")
        _ = try await timed("recuperar la copia en un dispositivo nuevo", under: 5) { try await new.restore(copy) }
        _ = try await timed("recuperarla otra vez", under: 5) { try await new.restore(copy) }
    }
}
