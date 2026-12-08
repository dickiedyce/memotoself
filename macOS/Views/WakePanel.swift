import SwiftUI

/// Floating panel shown at the wake moment.
struct WakePanel: View {
    @ObservedObject var model: WakePanelModel
    let onDone: @Sendable (CaptureItem) -> Void
    let onOpen: @Sendable (CaptureItem) -> Void
    let onReveal: @Sendable (CaptureItem) -> Void
    let onDismiss: @Sendable () -> Void

    var body: some View {
        let items = model.items
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "sun.max.fill")
                    .foregroundStyle(.yellow)
                Text("Before you dive in — remember:")
                    .font(.headline)
                Spacer()
                Button("Dismiss", action: onDismiss)
                    .keyboardShortcut(.cancelAction)
            }

            ForEach(items) { item in
                HStack(alignment: .top, spacing: 12) {
                    Button {
                        onDone(item)
                    } label: {
                        Image(systemName: "circle")
                            .font(.title3)
                    }
                    .buttonStyle(.plain)
                    .help("Mark done")

                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.text)
                            .font(.body)
                            .textSelection(.enabled)
                        if let url = item.url {
                            Button {
                                onOpen(item)
                            } label: {
                                Label(url.host() ?? url.absoluteString, systemImage: "link")
                                    .lineLimit(1)
                            }
                            .buttonStyle(.link)
                        }
                        if item.attachmentFileName != nil {
                            HStack(spacing: 8) {
                                Button {
                                    onOpen(item)
                                } label: {
                                    Label(item.attachmentFileName ?? "Attachment", systemImage: "paperclip")
                                        .lineLimit(1)
                                }
                                .buttonStyle(.link)
                                if item.attachmentURL != nil {
                                    Button {
                                        onReveal(item)
                                    } label: {
                                        Image(systemName: "magnifyingglass")
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Reveal attachment in Finder")
                                }
                            }
                        }
                    }
                    Spacer()
                }
                .padding(10)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
            }

            Text("Captured on your iPhone / Watch · MemoToSelf")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 460)
    }
}