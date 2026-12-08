import AppKit
import SwiftUI

// Test-only support for `-memotoself-menutest`: hosts the real MenuBarView in a
// window on the History tab with seeded data, so the Pending | History segmented
// control and the per-row red trash icons can be screenshotted.

extension AppDelegate {
    /// Run the fetch-vs-delete race test and write the verdict to a file.
    func runRaceTest() {
        Task { @MainActor in
            let verdict = await CloudKitStore.shared.testFetchDeleteRace()
            let path = "/tmp/racetest.txt"
            try? (verdict + "\n").data(using: .utf8)?.write(to: URL(fileURLWithPath: path))
            print("[racetest] \(verdict)")
        }
    }

    /// Seed pending + completed items into the store cache, then show
    /// MenuBarView in a window already on the History tab.
    func runMenuPreview() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            let seed = [
                CaptureItem(id: "hist-1", text: "Email the quarterly report", delivery: .immediate, done: true),
                CaptureItem(id: "hist-2", text: "Book dentist appointment", delivery: .immediate, done: true),
                CaptureItem(id: "pend-1", text: "Buy milk", delivery: .immediate),
                CaptureItem(id: "pend-2", text: "Review PR #42", delivery: .immediate),
            ]
            CloudKitStore.shared.testSeed(seed)
            try? await Task.sleep(for: .seconds(1))

            let window = NSWindow(
                contentRect: NSRect(x: 220, y: 160, width: 340, height: 480),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "MemoToSelf"
            window.contentView = NSHostingView(rootView: MenuBarView(startOnHistory: true))
            window.makeKeyAndOrderFront(nil)
            window.isReleasedWhenClosed = false
            NSApp.activate(ignoringOtherApps: true)
            self.menuWindow = window

            try? await Task.sleep(for: .seconds(1))
            let shot = "/tmp/menutest.png"
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            task.arguments = ["-x", shot]
            try? task.run()
            task.waitUntilExit()
            print("[menutest] screenshot: \(shot)")
        }
    }
}
