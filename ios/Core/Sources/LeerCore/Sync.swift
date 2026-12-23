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
    /// How long to wait before trying again when there was no way to the server.
    private let waits: [Duration]
    private var tries = 0
    private var retry: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var running: Task<Void, Never>?
    private var again = false
    /// When the server's version of each book was last seen.
    private var seen: [String: Date] = [:]

    public init(store: Store, api: any SyncAPI, openWait: Duration = .seconds(4), waits: [Duration] = [.seconds(20), .seconds(60), .seconds(180), .seconds(600)]) {
        self.store = store; self.api = api; self.openWait = openWait; self.waits = waits
    }

    /// Where to open a book: the newest of this device and the server. Never fails, and never takes long.
    public func open(_ bookId: String) async -> Opening {
        let api = self.api
        let answer = await inTime { try await api.progress(bookId) }
        if answer != nil { await learnClock(); seen[bookId] = Date() }
        let entry = await store.entry(bookId), local = entry?.position
        let lost = await store.takeReplaced(bookId)
        let kept = Opening(position: local, previous: lost.flatMap { $0.location == local?.location ? nil : $0 })
        guard let answer else {
            if entry?.dirty == true { later() }
            return kept
        }
        guard let remote = answer else {
            // The server knew about it once and no longer does.
            if entry != nil { await store.sendAgain(bookId); later() }
            return kept
        }
        guard let entry, let local else {
            await store.adopt(bookId, remote)
            return Opening(position: remote, previous: nil)
        }
        // Sent with this device's clock running ahead; the server wrote down the right time.
        let now = await store.serverNow()
        let fromTheFuture = !entry.dirty && entry.refused != true && local.updatedAt > now + Store.slack
        if remote.updatedAt > local.updatedAt || fromTheFuture {
            await store.adopt(bookId, remote)
            let from = lost ?? local
            return Opening(position: remote, previous: from.location == remote.location ? nil : from)
        }
        if remote.updatedAt < local.updatedAt {
            // Already sent, and yet the server has something older: it was put back from a copy.
            if !entry.dirty, remote.location != local.location { await store.sendAgain(bookId) }
            later()
        }
        return kept
    }

    /// nil when the server cannot be asked, or not in time.
    private func inTime<T: Sendable>(_ ask: @escaping @Sendable () async throws -> T) async -> T? {
        let wait = openWait
        return await withTaskGroup(of: Optional<T>.self) { group in
            group.addTask { try? await ask() }
            group.addTask { try? await Task.sleep(for: wait); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
    private func learnClock() async { if let o = api.clockOffset { await store.learnClock(o) } }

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
        var problem: Error?
        repeat {
            again = false
            do { try await send(); problem = nil } catch { problem = error; break } // offline or signed out: what is left stays queued
        } while again
        running = nil
        retry?.cancel(); retry = nil
        // With nothing else to set it off, what was read without connection would wait until the app is opened again.
        if let problem, (problem as? APIError)?.status != 401, !waits.isEmpty {
            let wait = waits[min(tries, waits.count - 1)]
            tries += 1
            retry = Task { [weak self] in
                try? await Task.sleep(for: wait)
                if !Task.isCancelled { await self?.now() }
            }
        } else { tries = 0 }
    }

    /// Runs one upload. What the server refuses for good is given up, and what it chokes on is left for another time, so the
    /// rest does not wait behind either. With nobody at the other end, or signed out, there is no point in going on.
    private func attempt(_ failures: inout Int, _ work: () async throws -> Void, refused: () async -> Void) async throws {
        do { try await work() } catch let e as APIError where e.isFinal { await refused() } catch let e as APIError where [401, 408, 429].contains(e.status) { throw e } catch let e as URLError { throw e } catch let e as CancellationError { throw e } catch {
            failures += 1
            if failures >= 3 { throw error }
        }
    }

    private func send() async throws {
        let store = self.store, api = self.api
        var failures = 0
        await learnClock()
        for (bookId, _) in await store.dirty() {
            try await attempt(&failures) {
                try await self.look(bookId)
                guard let e = await store.entry(bookId), e.dirty else { return }
                let p = e.position
                switch try await api.putProgress(bookId, p) {
                case .saved: await store.markSynced(bookId, p.updatedAt)
                case .serverIsNewer(let theirs): await store.lost(bookId, sent: p, to: theirs)
                }
                self.seen[bookId] = Date()
            } refused: { if let p = await store.position(bookId) { await store.refuse(bookId, p.updatedAt) } }
        }
        let sessions = await store.sessions()
        for start in stride(from: 0, to: sessions.count, by: Self.batch) {
            let part = Array(sessions[start..<min(start + Self.batch, sessions.count)]), ids = Set(part.map(\.id))
            try await attempt(&failures) { try await api.postSessions(part); await store.sent(ids) } refused: { await store.sent(ids) }
        }
        for (mark, version) in await store.uploads() {
            try await attempt(&failures) { try await api.putMark(mark); await store.uploaded(mark.id, version) } refused: { await store.refuseMark(mark.id, version) }
        }
        for id in await store.deletions() {
            try await attempt(&failures) { try await api.deleteMark(id); await store.deleted(id) } refused: { await store.deleted(id) }
        }
    }

    /// Before writing over a place not seen for a while: another device may have read on since.
    private func look(_ bookId: String) async throws {
        if let at = seen[bookId], (0..<600).contains(Date().timeIntervalSince(at)) { return }
        let theirs = try await api.progress(bookId)
        await learnClock()
        seen[bookId] = Date()
        guard let theirs, let e = await store.entry(bookId), let base = e.base, theirs.updatedAt > base, theirs.updatedAt < e.position.updatedAt else { return }
        await store.overtaken(bookId, by: theirs)
    }

    /// This book's bookmarks and highlights, brought up to date with the server when it can be reached.
    public func marks(_ bookId: String) async -> [Mark] {
        let api = self.api, asked = await store.moment()
        let mine = await store.marks(bookId)
        // With some to show, a slow server does not keep them waiting.
        let remote = mine.isEmpty ? try? await api.marks(bookId) : await inTime { try await api.marks(bookId) }
        if let remote { await store.merge(bookId, remote: remote, asked: asked) }
        return await store.marks(bookId)
    }
}
