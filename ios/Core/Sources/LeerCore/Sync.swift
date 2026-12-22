import Foundation

public struct Opening: Equatable, Sendable {
    public var position: Position?
    /// Where this device was, when another one has read further since.
    public var previous: Position?
    public init(position: Position? = nil, previous: Position? = nil) { self.position = position; self.previous = previous }
}

/// Keeps the device and the server in step. Everything is saved on the device first; a failure here loses nothing.
public actor Sync {
    static let batch = 200 // the most reading sessions the server takes at once
    private let store: Store
    private let api: any SyncAPI
    private let openWait: Duration
    private var timer: Task<Void, Never>?
    private var running: Task<Void, Never>?
    private var again = false

    public init(store: Store, api: any SyncAPI, openWait: Duration = .seconds(4)) {
        self.store = store; self.api = api; self.openWait = openWait
    }

    /// Where to open a book: the newest of this device and the server. Never fails, and never takes long.
    public func open(_ bookId: String) async -> Opening {
        let local = await store.position(bookId)
        let lost = await store.takeReplaced(bookId)
        let kept = Opening(position: local, previous: lost.flatMap { $0.location == local?.location ? nil : $0 })
        guard let answer = await firstAnswer(bookId), let remote = answer else {
            if local != nil { later() }
            return kept
        }
        guard let local else {
            await store.adopt(bookId, remote)
            return Opening(position: remote, previous: nil)
        }
        if remote.updatedAt > local.updatedAt {
            await store.adopt(bookId, remote)
            let from = lost ?? local
            return Opening(position: remote, previous: from.location == remote.location ? nil : from)
        }
        if remote.updatedAt < local.updatedAt { later() }
        return kept
    }

    /// nil when the server cannot be asked in time; .some(nil) when it knows nothing about the book.
    private func firstAnswer(_ bookId: String) async -> Position?? {
        let api = self.api, wait = openWait
        return await withTaskGroup(of: Optional<Optional<Position>>.self) { group in
            group.addTask { do { return .some(try await api.progress(bookId)) } catch { return nil } }
            group.addTask { try? await Task.sleep(for: wait); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// One upload, 5 seconds after the last change.
    public func later() {
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { await self?.now() }
        }
    }

    /// Sends everything pending. Safe at any time.
    public func now() async {
        if let running { again = true; await running.value; return }
        let task = Task { await self.flush() }
        running = task
        await task.value
    }

    private func flush() async {
        repeat {
            again = false
            do { try await send() } catch { break } // offline or signed out: what is left stays queued
        } while again
        running = nil
    }

    /// Runs one upload. What the server refuses for good is given up, so the rest does not wait behind it.
    private func attempt(_ work: () async throws -> Void) async throws {
        do { try await work() } catch let e as APIError where e.isFinal {}
    }

    private func send() async throws {
        for (bookId, p) in await store.dirty() {
            try await attempt {
                if case .serverIsNewer(let theirs) = try await api.putProgress(bookId, p) { await store.lost(bookId, sent: p, to: theirs) }
            }
            await store.markSynced(bookId, p.updatedAt)
        }
        let sessions = await store.sessions()
        for start in stride(from: 0, to: sessions.count, by: Self.batch) {
            let part = Array(sessions[start..<min(start + Self.batch, sessions.count)])
            try await attempt { try await api.postSessions(part) }
            await store.sent(Set(part.map(\.id)))
        }
        for (mark, version) in await store.uploads() {
            try await attempt { try await api.putMark(mark) }
            await store.uploaded(mark.id, version)
        }
        for id in await store.deletions() {
            try await attempt { try await api.deleteMark(id) }
            await store.deleted(id)
        }
    }

    /// This book's bookmarks and highlights, brought up to date with the server when it can be reached.
    public func marks(_ bookId: String) async -> [Mark] {
        if let remote = try? await api.marks(bookId) { await store.merge(bookId, remote: remote) }
        return await store.marks(bookId)
    }
}
