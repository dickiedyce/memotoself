import SwiftUI

@main
struct MemoToSelfMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Menu-bar-only app: no Dock icon, no main window.
        MenuBarExtra("MemoToSelf", systemImage: "note.text") {
            MenuBarView()
        }
        .menuBarExtraStyle(.window)

        // Preferences pane (Cmd-,).
        Settings {
            SettingsView()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let wake = WakeObserver()
    private let push = PushRegistrar()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Never show a Dock icon; this is a background companion.
        NSApp.setActivationPolicy(.accessory)

        // One-shot self test: `MemoToSelf -memotoself-selftest`
        // (dispatched so the Security-framework entitlement check runs
        // off the main thread)
        DispatchQueue.global().async {
            CloudKitStore.runSelfTestIfRequested()
        }

        wake.start()
        push.register()

        // Initial sync + subscribe to changes.
        Task {
            _ = try? await CloudKitStore.shared.fetchItems()
            await SyncSubscription.register(in: CloudKitStore.shared.privateDBForSubscription)
        }
    }

    func application(_ application: NSApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            CloudKitStore.shared.handleRemoteNotification { _ in
                cont.resume()
            }
        }
    }
}