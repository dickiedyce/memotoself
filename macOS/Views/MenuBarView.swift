import SwiftUI

/// Menu-bar dropdown: quick capture, pending list, iCloud status.
struct MenuBarView: View {
    @State private var items: [CaptureItem] = []
    @State private var draft = ""
    @State private var account: CloudKitStore.AccountState?
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("memotoself").font(.headline)
                Spacer()
                statusDot
            }

            HStack {
                TextField("Capture a reminder…", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(save)
                Button("Save", action: save)
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || saving)
            }

            let pending = CaptureItem.pending(items)
            if pending.isEmpty {
                Text("Nothing pending. 🎉")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
            } else {
                ForEach(pending) { item in
                    HStack(spacing: 8) {
                        Button {
                            done(item)
                        } label: {
                            Image(systemName: "circle")
                        }
                        .buttonStyle(.plain)
                        .help("Mark done")

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.text)
                                .lineLimit(2)
                            if item.attachmentFileName != nil {
                                Label(item.attachmentFileName ?? "Attachment", systemImage: "paperclip")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            } else if let host = item.url?.host() {
                                Label(host, systemImage: "link")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()

                        if item.url != nil || item.attachmentURL != nil {
                            Button {
                                open(item)
                            } label: {
                                Image(systemName: item.attachmentURL != nil ? "doc" : "arrow.up.forward.app")
                            }
                            .buttonStyle(.borderless)
                            .help(item.attachmentURL != nil ? "Open attachment" : "Open link")
                        }
                    }
                }
            }

            Divider()
            HStack {
                if let account {
                    Text(account.explanation)
                        .font(.caption)
                        .foregroundStyle(account.isReady ? Color.secondary : Color.orange)
                        .lineLimit(2)
                }
                Spacer()
                Button("Settings…") {
                    openSettings()
                }
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(12)
        .frame(width: 320)
        .task {
            account = await CloudKitStore.shared.accountState()
            items = (try? await CloudKitStore.shared.fetchItems()) ?? []
        }
        .onReceive(NotificationCenter.default.publisher(for: CloudKitStore.itemsChanged)) { note in
            if let snapshot = note.object as? [CaptureItem] {
                items = snapshot
            }
        }
    }

    private var statusDot: some View {
        Circle()
            .fill(account?.isReady == true ? Color.green : Color.orange)
            .frame(width: 8, height: 8)
            .help(account?.explanation ?? "")
    }

    private func save() {
        let text = draft.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        saving = true
        // Honor the "New reminders show" preference from Settings.
        let raw = UserDefaults.standard.string(forKey: "defaultDelivery") ?? CaptureItem.Delivery.wakeOnly.rawValue
        let delivery = CaptureItem.Delivery(rawValue: raw) ?? .wakeOnly
        Task {
            try? await CloudKitStore.shared.save(
                CaptureItem(text: text, delivery: delivery)
            )
            await MainActor.run {
                draft = ""
                saving = false
            }
        }
    }

    private func done(_ item: CaptureItem) {
        Task { try? await CloudKitStore.shared.markDone(id: item.id) }
    }

    private func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        // Open the standard Settings window (Cmd-,).
        if #available(macOS 14.0, *) {
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        } else {
            NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
        }
    }

    private func open(_ item: CaptureItem) {
        if let file = item.attachmentURL {
            NSWorkspace.shared.open(file)
        } else if let url = item.url {
            NSWorkspace.shared.open(url)
        }
    }
}