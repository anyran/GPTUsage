import Foundation
import UserNotifications

/// Lazy so that the offline test host never requests access to the notification center.
@MainActor
final class MacQuotaNotifications: NSObject, QuotaNotificationSending, UNUserNotificationCenterDelegate {
    private lazy var center: UNUserNotificationCenter = {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        return center
    }()

    func permission() async -> QuotaPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: return .notRequested
        case .denied: return .denied
        case .authorized, .provisional: return .allowed
        @unknown default: return .unavailable
        }
    }

    func requestPermission() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert])
    }

    func deliver(id: String, title: String, body: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    func remove(ids: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }
}
