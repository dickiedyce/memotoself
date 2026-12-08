import SwiftUI
import WatchKit

/// Wrist capture: dictate (or type) a reminder and send it to your Mac.
///
/// Opened either normally (tap the app) or via the `memotoself://capture`
/// deep link from the watch complication. In both cases the text field is
/// focused immediately so the system dictation mic is one tap (or automatic)
/// away — no extra menu to navigate.
struct WatchCaptureView: View {
    @State private var text = ""
    @State private var sent = false
    @State private var sending = false
    @FocusState private var textFocused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if sent {
                    Label("Sent to your Mac", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Button("Capture another") {
                        text = ""
                        sent = false
                        textFocused = true
                    }
                } else {
                    // Focusable field: raise your wrist and the system
                    // dictation mic appears alongside the keyboard.
                    TextField("Remember to…", text: $text, axis: .vertical)
                        .lineLimit(2...5)
                        .focused($textFocused)
                        .onAppear {
                            // Auto-focus so dictation is immediately available
                            // (esp. when arriving from the complication deep link).
                            textFocused = true
                        }

                    Button(sending ? "Sending…" : "Send to Mac") { send() }
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || sending)
                        .tint(.blue)
                }
            }
            .padding(.vertical, 8)
        }
        .navigationTitle("MemoToSelf")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Image(systemName: "brain.head.profile")
                    .foregroundStyle(.pink)
                    .accessibilityLabel("MemoToSelf")
            }
        }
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