import Foundation
import ServiceManagement

/// Manages "Launch at Login" via the modern `SMAppService` API (macOS 13+).
///
/// This registers the app as a Login Item in System Settings → General →
/// Login Items — no helper tool, no AppleScript, no prompt each launch.
@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var isEnabled: Bool
    @Published private(set) var statusDescription: String = ""

    static let shared = LoginItem()

    private init() {
        isEnabled = Self.readStatus()
        refreshDescription()
    }

    /// Toggle launch-at-login. Returns the resulting state.
    func toggle() {
        setEnabled(!isEnabled)
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Registration can fail if the app isn't in /Applications or the
            // user denied it. Reflect the true state regardless.
            NSLog("memotoself: login item change failed: \(error)")
        }
        isEnabled = Self.readStatus()
        refreshDescription()
    }

    private static func readStatus() -> Bool {
        SMAppService.mainApp.status == .enabled
    }

    private func refreshDescription() {
        switch SMAppService.mainApp.status {
        case .enabled:
            statusDescription = "memotoself starts automatically when you log in."
        case .requiresApproval:
            statusDescription = "Allow memotoself in System Settings → General → Login Items."
        case .notFound:
            statusDescription = "Not registered as a login item."
        case .notRegistered:
            statusDescription = "Not registered as a login item."
        @unknown default:
            statusDescription = ""
        }
    }
}