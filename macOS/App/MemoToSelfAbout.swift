import AppKit
import HouseStyle

/// memotoself's About box, built on the shared HouseStyle ``AboutView`` /
/// ``AboutWindowController``. The app supplies only its data (name,
/// description, credits) via ``AppAboutInfo``; HouseStyle renders the box and
/// owns the window. This keeps memotoself's About box consistent with the whole
/// app family and free of hard-coded fonts/sizes (they come from `HouseStyle`
/// tokens).
enum MemoToSelfAbout {

    /// The app-supplied content for the About box. Version and build are read
    /// from `Bundle.main`'s Info.plist by `AppAboutInfo` (so they stay in sync
    /// with the built app); the description and credits rows are memotoself's.
    static var info: AppAboutInfo {
        AppAboutInfo(
            name: "MemoToSelf",
            description: "A macOS menu bar companion that captures reminders and shows them on a wake panel the moment you lift your Mac's lid — synced across your devices through your personal iCloud.",
            credits: [
                .init(label: "Storage", value: "iCloud (CloudKit) in your personal account — no third-party servers"),
                .init(label: "Sync", value: "iPhone · iPad · Apple Watch · Mac, via silent CloudKit pushes"),
                .init(label: "Dependencies", value: "HouseStyle"),
            ]
        )
    }

    /// Shows (or re-shows) the About box. Must be called from the main actor —
    /// HouseStyle's `AboutWindowController` is `@MainActor`.
    @MainActor
    static func show() {
        AboutWindowController.shared.show(info: info)
    }
}
