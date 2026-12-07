import UserNotifications
import WalkbarCore

/// Shows the link, Garmin and workout notices as silent macOS notifications. Needs the app bundle.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    override init() {
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert]) { _, _ in }
    }

    func post(_ notice: LinkNotice) {
        switch notice {
        case .connected: post(identifier: "link", title: "Pad connected")
        case .disconnected: post(identifier: "link", title: "Pad disconnected")
        }
    }

    func post(_ notice: GarminNotice) {
        post(identifier: "garmin", title: notice.title, body: notice.body)
    }

    func post(_ notice: WorkoutNotice) {
        post(identifier: "workout", title: notice.title)
    }

    // A fixed identifier makes a new notice replace the older one of its kind in Notification Center.
    private func post(identifier: String, title: String, body: String = "") {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    // Without this, macOS shows no banner while the app is active, that is, while the panel is open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}
