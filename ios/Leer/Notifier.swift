import BackgroundTasks
import LeerCore
import UIKit
import UserNotifications

/// Looks now and then for news in the library, and tells the person. The device itself does it: no one else's server takes part,
/// which is why it is the system that decides when.
@MainActor
final class Notifier: NSObject, ObservableObject {
    static let shared = Notifier()
    nonisolated static let task = "io.github.mody404.leer.avisos", onKey = "avisos-biblioteca"
    @Published private(set) var box = NoticeBox()
    private var file: URL?
    private var looking = false
    /// Touching one of them, with the app closed even.
    @Published var opened: String?

    func enter(_ file: URL) {
        self.file = file
        box = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(NoticeBox.self, from: $0) } ?? NoticeBox()
    }
    func leave() { file = nil; box = NoticeBox(); badge(0) }
    private func keep() { if let file { try? JSONEncoder().encode(box).write(to: file, options: .atomic) } }
    func readAll() { guard box.unread > 0 else { return }; box.readAll(); keep(); badge(0) }
    func remove(_ id: String) { box.remove(id); keep() }
    private func badge(_ n: Int) { UNUserNotificationCenter.current().setBadgeCount(n) { _ in } }

    static func allow() async -> Bool { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false }

    /// `aloud` when the app is not on screen.
    /// False when it could not be found out.
    func look(_ api: API, _ store: Store, aloud: Bool) async -> Bool {
        guard !looking, let mine = file else { return false }
        looking = true
        defer { looking = false }
        var q = Query(); q.sort = .added
        let recent = q
        let before = box
        async let arrivals = before.arrivals { try await api.books(recent, page: $0) }
        async let history = api.history(day: Day.today())
        async let asked = Self.answer { try await api.requests() }, recs = Self.answer { try await api.recommendations() }, told = Self.answer { try await api.reports() }
        guard let a = try? await arrivals, let h = try? await history else { return false }
        let tastes = await store.tastes()
        let all = await (asked, recs, told)
        // The first time what there is counts as known: with a part missing, it would pass for news the next time.
        if !before.started, all.0 == nil || all.1 == nil || all.2 == nil { return false }
        let (r, s, t) = (all.0 ?? [], all.1 ?? [], all.2 ?? [])
        guard file == mine else { return false } // someone else has come in
        let new = box.take(arrivals: a, history: h, tastes: tastes, requests: r, recommendations: s, reports: t)
        if box != before { keep() }
        // The system may wake the app and both look at once: the one that comes first tells it.
        guard aloud || UIApplication.shared.applicationState == .background, UserDefaults.standard.bool(forKey: Self.onKey) else { return true }
        // Four at most: more would be a nuisance, and the rest are in the app.
        for n in new.prefix(4) {
            let c = UNMutableNotificationContent()
            c.title = n.title; c.body = n.text; c.sound = .default
            c.badge = NSNumber(value: box.unread)
            if let b = n.bookId { c.userInfo = ["libro": b] }
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: n.id, content: c, trigger: nil))
        }
        return true
    }

    /// nil when there was no answer. A server that does not know how has nothing to tell.
    nonisolated private static func answer<T: Sendable>(_ ask: () async throws -> [T]) async -> [T]? {
        do { return try await ask() } catch let e as APIError where e.isFinal { return [] } catch { return nil }
    }

    // MARK: In the background

    nonisolated static func plan() {
        guard UserDefaults.standard.bool(forKey: onKey) else { return }
        let r = BGAppRefreshTaskRequest(identifier: task)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 3 * 3600)
        try? BGTaskScheduler.shared.submit(r)
    }
}

extension Notifier: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        guard let id = r.notification.request.content.userInfo["libro"] as? String else { return }
        await MainActor.run { opened = id }
    }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list] }
}
