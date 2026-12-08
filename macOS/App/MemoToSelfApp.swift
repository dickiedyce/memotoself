import SwiftUI

@main
struct MemoToSelfMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Menu-bar-only app: no Dock icon, no main window.
        MenuBarExtra("MemoToSelf", systemImage: "brain.head.profile") {
            MenuBarView()
        }
        .menuBarExtraStyle(.window)

        // Settings window. The menu-bar "Settings…" button opens it via
        // SettingsWindowController (which sizes the window for our narrow
        // panes); this scene keeps the standard Cmd-, / app-menu integration.
        Settings {
            SettingsView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let wake = WakeObserver()
    private let push = PushRegistrar()
    var menuWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Never show a Dock icon; this is a background companion.
        NSApp.setActivationPolicy(.accessory)

        // One-shot self test: `MemoToSelf -memotoself-selftest`
        // One-shot purge:    `MemoToSelf -memotoself-purge`
        // (dispatched so the Security-framework entitlement check runs
        // off the main thread)
        DispatchQueue.global().async {
            CloudKitStore.runSelfTestIfRequested()
            CloudKitStore.runPurgeIfRequested()
        }

        wake.start()
        push.register()

        // One-shot panel behavior test: `MemoToSelf -memotoself-paneltest`
        if CommandLine.arguments.contains("-memotoself-paneltest") {
            runPanelTest()
        }
        // One-shot menu-bar UI preview: `MemoToSelf -memotoself-menutest`
        if CommandLine.arguments.contains("-memotoself-menutest") {
            runMenuPreview()
        }
        // One-shot fetch-vs-delete race test: `MemoToSelf -memotoself-racetest`
        if CommandLine.arguments.contains("-memotoself-racetest") {
            runRaceTest()
        }

        // Initial sync + subscribe to changes.
        Task {
            _ = try? await CloudKitStore.shared.fetchItems()
            await SyncSubscription.register(in: CloudKitStore.shared.privateDBForSubscription)
        }
    }

    /// Seeds 3 rows, clicks the middle one, and logs before/after row counts
    /// plus panel visibility — the exact repro (3 items, click middle).
    private func runPanelTest() {
        let panel = wake.panel
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            panel.seedForTest(count: 3)
            try? await Task.sleep(for: .seconds(1))
            let before = panel.testRowCount
            let beforeVis = panel.testIsVisible
            print("[paneltest] before: rows=\(before) visible=\(beforeVis)")

            panel.clickRowForTest(index: 1) // middle of 3
            try? await Task.sleep(for: .seconds(1))
            let after = panel.testRowCount
            let afterVis = panel.testIsVisible
            print("[paneltest] after click middle: rows=\(after) visible=\(afterVis)")
            let pass = (after == 2) && afterVis
            print("[paneltest] \(pass ? "PASS" : "FAIL") — expected rows=2 visible=true")
            // Capture the post-click state for visual inspection.
            let shot = "/tmp/paneltest-after.png"
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            task.arguments = ["-x", shot]
            try? task.run()
            task.waitUntilExit()
            print("[paneltest] screenshot: \(shot)")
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