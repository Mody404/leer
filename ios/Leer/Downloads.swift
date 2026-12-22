import Foundation
import LeerCore
import UIKit

/// Books and covers kept on the device. Downloads stay until they are removed; a book only opened to read is kept
/// where the system can reclaim the space.
@MainActor
final class Downloads: ObservableObject {
    struct Item: Codable, Identifiable { var book: Book; var bytes: Double; var id: String { book.id } }

    @Published private(set) var items: [Item] = []
    /// Books on their way, from 0 to 1.
    @Published private(set) var busy: [String: Double] = [:]

    private var api: API?
    private var kept = AppModel.folder
    private var passing = FileManager.default.temporaryDirectory
    private let images = NSCache<NSString, UIImage>()
    private var jobs: [String: Task<URL, Error>] = [:]

    func enter(server: URL, api: API) {
        self.api = api
        let tag = Server.owner(server: server, userId: 0)
        kept = AppModel.folder.appendingPathComponent("libros/\(tag)", isDirectory: true)
        passing = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("libros/\(tag)", isDirectory: true)
        for d in [kept, passing] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        // They can always be fetched again: no need for them to fill the owner's backup.
        var folder = kept, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        images.removeAllObjects()
        items = (try? JSONDecoder().decode([Item].self, from: Data(contentsOf: kept.appendingPathComponent("lista.json")))) ?? []
    }

    func has(_ id: String) -> Bool { items.contains { $0.id == id } }

    private func saveList() { try? JSONEncoder().encode(items).write(to: kept.appendingPathComponent("lista.json"), options: .atomic) }
    private func name(_ id: String) -> String { id.replacingOccurrences(of: "/", with: "_") }
    private func find(_ id: String, in folder: URL) -> URL? {
        ["epub", "pdf"].map { folder.appendingPathComponent("\(name(id)).\($0)") }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Keeps a book on the device.
    func keep(_ book: Book) async throws {
        let from = try await file(for: book)
        let to = kept.appendingPathComponent(from.lastPathComponent)
        if from != to {
            try? FileManager.default.removeItem(at: to)
            try FileManager.default.moveItem(at: from, to: to)
        }
        let bytes = (try? FileManager.default.attributesOfItem(atPath: to.path)[.size] as? Double) ?? book.sizeBytes ?? 0
        items.removeAll { $0.id == book.id }
        items.insert(Item(book: book, bytes: bytes), at: 0)
        saveList()
        _ = await cover(book.id, width: 480)
    }

    func remove(_ id: String) {
        if let f = find(id, in: kept) { try? FileManager.default.removeItem(at: f) }
        items.removeAll { $0.id == id }
        saveList()
    }

    /// The book's file, fetched first if it is not here.
    func file(for book: Book) async throws -> URL {
        if let f = find(book.id, in: kept) ?? find(book.id, in: passing) { return f }
        if let job = jobs[book.id] { return try await job.value }
        guard let api else { throw URLError(.userAuthenticationRequired) }
        let id = book.id, base = passing.appendingPathComponent(name(id))
        busy[id] = 0
        let job = Task {
            try await Fetch.run(api.fileRequest(id), to: base) { fraction in Task { @MainActor in if self.busy[id] != nil { self.busy[id] = fraction } } }
        }
        jobs[id] = job
        defer { jobs[id] = nil; busy[id] = nil }
        return try await job.value
    }

    func cached(_ id: String, width: Int) -> UIImage? { images.object(forKey: "\(id)-\(width)" as NSString) }

    func cover(_ id: String, width: Int) async -> UIImage? {
        if let hit = cached(id, width: width) { return hit }
        let file = passing.appendingPathComponent("\(name(id))-\(width).jpg"), keptFile = kept.appendingPathComponent("\(name(id)).jpg")
        let mine = has(id), api = self.api
        let image = await Task.detached(priority: .utility) { () -> UIImage? in
            for f in [file, keptFile] { if let d = try? Data(contentsOf: f), let i = UIImage(data: d) { return i.preparingForDisplay() ?? i } }
            guard let data = try? await api?.cover(id, width: width), let i = UIImage(data: data) else { return nil }
            try? data.write(to: file, options: .atomic)
            if mine { try? data.write(to: keptFile, options: .atomic) }
            return i.preparingForDisplay() ?? i
        }.value
        if let image { images.setObject(image, forKey: "\(id)-\(width)" as NSString) }
        return image
    }
}

/// Downloads one file to disk, saying how far along it is.
private final class Fetch: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let base: URL
    private let progress: @Sendable (Double) -> Void
    private var done: CheckedContinuation<URL, Error>?
    private var result: Result<URL, Error>?

    private init(base: URL, progress: @escaping @Sendable (Double) -> Void) { self.base = base; self.progress = progress }

    static func run(_ request: URLRequest, to base: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let me = Fetch(base: base, progress: progress)
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        let session = URLSession(configuration: config, delegate: me, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await withCheckedThrowingContinuation { c in
            me.done = c
            session.downloadTask(with: request).resume()
        }
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 { progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) }
    }
    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        result = Result {
            let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(status) else { throw API.failure(status, (try? Data(contentsOf: location)) ?? Data()) }
            // Go by what is inside: some libraries hold epubs that call themselves PDF.
            let handle = try FileHandle(forReadingFrom: location)
            let head = try handle.read(upToCount: 1024) ?? Data()
            try? handle.close()
            let isPDF = head.range(of: Data("%PDF".utf8)) != nil
            let to = base.appendingPathExtension(isPDF ? "pdf" : "epub")
            try? FileManager.default.removeItem(at: to)
            try FileManager.default.moveItem(at: location, to: to)
            return to
        }
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        done?.resume(with: error.map { .failure($0) } ?? result ?? .failure(URLError(.badServerResponse)))
        done = nil
    }
}
