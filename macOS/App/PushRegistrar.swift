import AppKit
import UserNotifications

/// Registers for CloudKit silent pushes so items captured on iPhone/Watch
/// appear in the menu bar (and wake panel, if scheduled/immediate) promptly.
final class PushRegistrar {
    func register() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        DispatchQueue.main.async {
            NSApplication.shared.registerForRemoteNotifications()
        }
    }
}