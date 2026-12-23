import Foundation

/// Writes files away from the main thread, one after another. Of what is still waiting for the same file, only the latest is written.
public final class Scribe: @unchecked Sendable {
    public static let shared = Scribe()
    private let queue = DispatchQueue(label: "leer.escribir", qos: .utility), lock = NSLock()
    private var waiting: [URL: () -> Data?] = [:]
    public init() {}
    public func write(to file: URL, _ make: @escaping @Sendable () -> Data?) {
        lock.lock(); let first = waiting.updateValue(make, forKey: file) == nil; lock.unlock()
        guard first else { return }
        queue.async { [self] in
            lock.lock(); let make = waiting.removeValue(forKey: file); lock.unlock()
            try? make?()?.write(to: file, options: .atomic)
        }
    }
    /// Until all of it is on disk.
    public func finish() { queue.sync {} }
}

/// The details of the books opened last, to show them without asking. Only so many: with a big library they would never stop growing.
public struct BookRecords: Sendable {
    public static let most = 400
    /// The latest at the end.
    public private(set) var books: [Book] = []
    private var places: [String: Int] = [:]
    public init() {}
    public init(_ data: Data) {
        // Before there was an end to them they were kept by their number, in no order.
        let read = (try? JSONDecoder().decode([Book].self, from: data)) ?? (try? JSONDecoder().decode([String: Book].self, from: data))?.values.sorted { ($0.readAt ?? 0, $0.addedAt, $0.id) < ($1.readAt ?? 0, $1.addedAt, $1.id) } ?? []
        books = Array(read.suffix(Self.most)); index()
    }
    public subscript(id: String) -> Book? { places[id].map { books[$0] } }
    /// False when nothing changes.
    @discardableResult
    public mutating func put(_ b: Book) -> Bool {
        if books.last == b { return false }
        if let i = places[b.id] { books.remove(at: i) }
        books.append(b)
        if books.count > Self.most { books.removeFirst(books.count - Self.most) }
        index()
        return true
    }
    private mutating func index() { places = Dictionary(books.enumerated().map { ($1.id, $0) }) { $1 } }
    public func data() -> Data? { try? JSONEncoder().encode(books) }
}
