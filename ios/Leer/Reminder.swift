import LeerCore
import Foundation
import UserNotifications

/// A daily nudge to read, made by the device itself. Off until the person turns it on.
enum Reminder {
    static let onKey = "aviso", minutesKey = "aviso-hora"
    static let usual = 21 * 60 + 30
    private static let id = "leer-diario"

    /// Returns false when the person does not let the app send notices.
    static func start(minutes: Int) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let allowed = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard allowed else { return false }
        let content = UNMutableNotificationContent()
        content.title = tr("Un rato de lectura")
        content.body = tr("Tu libro te espera donde lo dejaste.")
        content.sound = .default
        var at = DateComponents()
        at.hour = minutes / 60
        at.minute = minutes % 60
        let trigger = UNCalendarNotificationTrigger(dateMatching: at, repeats: true)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        do { try await center.add(request) } catch { return false } // takes the place of the one before
        return true
    }
    /// The one already set was written in the language there was.
    static func reword() {
        let kept = UserDefaults.standard
        guard kept.bool(forKey: onKey) else { return }
        let minutes = kept.object(forKey: minutesKey) as? Int ?? usual
        Task { _ = await start(minutes: minutes) }
    }
    static func stop() { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id]) }
}
