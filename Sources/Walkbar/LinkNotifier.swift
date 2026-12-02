import UserNotifications
import WalkbarCore

/// Shows the link notices as silent macOS notifications. Needs the app bundle.
@MainActor
final class LinkNotifier: NSObject, UNUserNotificationCenterDelegate {
    override init() {
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert]) { _, _ in }
    }

    func post(_ notice: LinkNotice) {
        let content = UNMutableNotificationContent()
        switch notice {
        case .connected: content.title = "Pad connected"
        case .disconnected: content.title = "Pad disconnected"
        }
        // A fixed identifier makes a new notice replace the older one in Notification Center.
        let request = UNNotificationRequest(identifier: "link", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    // Without this, macOS shows no banner while the app is active, that is, while the panel is open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}
