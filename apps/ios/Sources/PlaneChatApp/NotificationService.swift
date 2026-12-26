import Foundation
import UserNotifications

/// Local notifications for incoming Bluetooth messages. There is
/// no push server (PlaneChat is offline/BLE only): when a message
/// arrives while the app is backgrounded, or while a different
/// chat is on screen, the app itself posts a local notification.
/// If iOS has suspended/killed the app, no message can arrive
/// over BLE either, so nothing can notify — that is a platform
/// limit, not something a server could fix here.
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()

    /// Called on the main actor with the peer ID when the user
    /// taps a message notification, so the UI can open that chat
    /// (locked chats still go through Face ID / passcode).
    var onOpenChat: (@MainActor (String) -> Void)?

    private override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    /// Ask once; iOS only shows the prompt the first time and
    /// remembers the answer. Safe to call on every launch.
    func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(
            options: [.alert, .sound, .badge]) { _, _ in }
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current()
            .notificationSettings().authorizationStatus
    }

    /// Post a message notification. Locked chats never show the
    /// message text (or anything from it) on the lock screen.
    func notifyMessage(peerID: String, senderName: String,
                       preview: String, isLocked: Bool,
                       badgeCount: Int) {
        let content = UNMutableNotificationContent()
        content.title = senderName
        content.body = isLocked ? "New message" : preview
        content.sound = .default
        content.badge = NSNumber(value: badgeCount)
        content.threadIdentifier = peerID
        content.userInfo = ["peerID": peerID]
        // Unique per message so several messages from one person
        // stack as separate notifications in their thread group
        // instead of replacing each other.
        let request = UNNotificationRequest(
            identifier: "planechat-msg-\(peerID)-\(UUID().uuidString)",
            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// Keep the app-icon badge in step with unread conversations.
    func setBadgeCount(_ count: Int) {
        UNUserNotificationCenter.current().setBadgeCount(count)
    }

    /// Drop delivered notifications for a chat once it is read,
    /// so stale banners do not linger in Notification Centre.
    func clearDelivered(peerID: String) {
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { delivered in
            let ids = delivered
                .filter { $0.request.content.threadIdentifier == peerID }
                .map { $0.request.identifier }
            if !ids.isEmpty {
                center.removeDeliveredNotifications(
                    withIdentifiers: ids)
            }
        }
    }

    // MARK: UNUserNotificationCenterDelegate

    /// Foreground delivery: AppModel only posts when the message
    /// is not for the chat on screen, so always show the banner.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler:
            @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .badge])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void) {
        let peerID = response.notification.request.content
            .userInfo["peerID"] as? String
        if let peerID, let onOpenChat {
            Task { @MainActor in onOpenChat(peerID) }
        }
        completionHandler()
    }
}
