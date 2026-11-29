import SwiftUI
import WatchKit

/// Wrist capture: dictate (or type) a reminder and send it to your Mac.
struct WatchCaptureView: View {
    @State private var text = ""
    @State private var sent = false
    @State private var sending = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if sent {
                    Label("Sent to your Mac", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Button("Capture another") {
                        text = ""
                        sent = false
                    }
                } else {
                    // Focusable field: raise your wrist and the system
                    // dictation mic appears alongside the keyboard.
                    TextField("Remember to…", text: $text, axis: .vertical)
                        .lineLimit(2...5)
                        .focusable()

                    Button(sending ? "Sending…" : "Send to Mac") { send() }
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || sending)
                        .tint(.blue)
                }
            }
            .padding(.vertical, 8)
        }
        .navigationTitle("memotoself")
    }

    private func send() {
        sending = true
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        Task {
            try? await CloudKitStore.shared.save(CaptureItem(text: trimmed, delivery: .wakeOnly))
            await MainActor.run {
                sending = false
                sent = true
                WKInterfaceDevice.current().play(.success)
            }
        }
    }
}