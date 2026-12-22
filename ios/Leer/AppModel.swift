import Foundation
import LeerCore
import UIKit

/// Who is signed in, to which server, and everything that belongs to them on this device.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var user: User?
    @Published var reading: Book?
    @Published var account = false
    /// Goes up when something was read or marked, so the lists know to look again.
    @Published private(set) var changes = 0
    let downloads = Downloads()

    private(set) var server: URL?
    private(set) var api: API?
    private(set) var store: Store?
    private(set) var sync: Sync?

    private struct Saved: Codable { var server: URL; var user: User; var token: String }
    nonisolated static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("leer", isDirectory: true)

    init() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        if let data = Secret.read(), let s = try? JSONDecoder().decode(Saved.self, from: data) { enter(s) }
    }

    var lastServer: String { UserDefaults.standard.string(forKey: "server") ?? "" }

    func signIn(server typed: String, username: String, password: String) async throws {
        let url = try Server.normalize(typed)
        let open = API(server: url, token: nil)
        try await open.check()
        let login = try await open.login(username: username, password: password)
        let s = Saved(server: url, user: login.user, token: login.token)
        Secret.write(try? JSONEncoder().encode(s))
        UserDefaults.standard.set(url.absoluteString.replacingOccurrences(of: "https://", with: ""), forKey: "server")
        enter(s)
    }

    private func enter(_ s: Saved) {
        let api = API(server: s.server, token: s.token)
        let owner = Server.owner(server: s.server, userId: s.user.id)
        let store = Store(directory: Self.folder.appendingPathComponent("personas"), owner: owner)
        let sync = Sync(store: store, api: api)
        server = s.server; self.api = api; self.store = store; self.sync = sync
        downloads.enter(server: s.server, api: api)
        user = s.user
        Task { await sync.now(); changes += 1 }
    }

    /// What was read and downloaded stays on the device.
    func signOut() async {
        await sync?.now()
        let old = api
        forget()
        try? await old?.logout()
    }
    private func forget() {
        Secret.write(nil)
        user = nil; api = nil; store = nil; sync = nil
    }

    /// Turns an error into something to show. An expired session goes back to signing in.
    func message(_ error: Error) -> String {
        if let e = error as? APIError {
            if e.status == 401, reading == nil { forget() }
            return e.message
        }
        return "Sin conexión. Puedes leer lo que tengas en Descargas."
    }

    func touched() { changes += 1 }

    func mark(_ b: Book, done: Bool) async {
        let place = await store?.position(b.id)?.location ?? ""
        await store?.save(b.id, location: done ? place : "", progress: done ? 1 : 0, finished: done)
        await sync?.now()
        touched()
    }

    /// The app is going to the background: ask for the time it takes to send what is pending.
    func leaving() {
        guard let sync else { return }
        var id = UIBackgroundTaskIdentifier.invalid
        id = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(id); id = .invalid }
        Task {
            try? await Task.sleep(for: .milliseconds(200)) // the open book puts its reading time away first
            await sync.now()
            if id != .invalid { UIApplication.shared.endBackgroundTask(id) }
        }
    }
}

/// The session token, in the device's keychain. A build without a signature has no keychain; there it goes in a protected file.
enum Secret {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "leer", kSecAttrAccount as String: "sesion"]
    private static var file: URL { AppModel.folder.appendingPathComponent("sesion") }

    static func read() -> Data? {
        var q = query
        q[kSecReturnData as String] = true
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess { return out as? Data }
        return try? Data(contentsOf: file)
    }
    static func write(_ data: Data?) {
        SecItemDelete(query as CFDictionary)
        try? FileManager.default.removeItem(at: file)
        guard let data else { return }
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if SecItemAdd(q as CFDictionary, nil) != errSecSuccess {
            try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}
