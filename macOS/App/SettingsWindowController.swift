import AppKit
import SwiftUI

/// Presents the house-style settings surface in a dedicated window.
///
/// The SwiftUI `Settings` scene opens at a large default width and ignores
/// content `frame` sizing, so memotoself (whose panes are narrow — toggles, a
/// picker, status rows) owns its settings `NSWindow` here and sets the size
/// explicitly, the same way Vocoder does. This mirrors HouseStyle's
/// `AboutWindowController` pattern.
///
/// Owns an `NSWindow` and calls main-actor AppKit APIs, so it is `@MainActor`
/// — which also makes the `shared` singleton concurrency-safe in Swift 6.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()

    private var window: NSWindow?

    private init() {}

    /// Shows (or re-shows) the settings window at its fixed house-style size.
    func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let hosting = NSHostingController(rootView: SettingsView())
        let window = NSWindow(contentViewController: hosting)
        window.title = "Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 480, height: 460))
        window.center()
        window.isReleasedWhenClosed = false
        self.window = window

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
