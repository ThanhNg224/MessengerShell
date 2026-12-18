import AppKit
import UserNotifications

/// Bridges the page's (shimmed) Notification calls to macOS notifications and routes clicks back to the page.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    weak var web: WebController?
    var shouldSuppress: () -> Bool = { false }
    var onActivate: () -> Void = {}

    func start() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if let error { NSLog("MessengerShell: notification auth error: \(error.localizedDescription)") }
            else if !granted { NSLog("MessengerShell: notification permission not granted") }
        }
    }

    func post(id: Int, title: String, body: String, tag: String) {
        if shouldSuppress() { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["id": id]
        let identifier = tag.isEmpty ? "n-\(id)-\(UUID().uuidString)" : tag
        if !tag.isEmpty { content.threadIdentifier = tag }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
    }

    func remove(id: Int) {
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { delivered in
            let ids = delivered.filter { ($0.request.content.userInfo["id"] as? Int) == id }.map { $0.request.identifier }
            center.removeDeliveredNotifications(withIdentifiers: ids)
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.content.userInfo["id"] as? Int
        DispatchQueue.main.async {
            self.onActivate()
            if let id { self.web?.evaluate("window.__msNotifClick && window.__msNotifClick(\(id))") }
            completionHandler()
        }
    }
}
