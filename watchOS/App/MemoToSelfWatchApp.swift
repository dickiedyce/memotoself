import SwiftUI

@main
struct MemoToSelfWatchApp: App {
    var body: some Scene {
        WindowGroup {
            WatchCaptureView()
                .onOpenURL { url in
                    // Deep link from the watch complication (memotoself://capture).
                    // WatchCaptureView already auto-focuses its text field on appear,
                    // so landing here means dictation is immediately ready.
                    // No further routing needed — just being launched is enough.
                }
        }
    }
}