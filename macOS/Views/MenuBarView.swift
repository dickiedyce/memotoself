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
                    HStack {
                        Button {
                            done(item)
                        } label: {
                            Image(systemName: "circle")
                        }
                        .buttonStyle(.plain)
                        Text(item.text)
                            .lineLimit(2)
                        Spacer()
                        if item.url != nil {
                            Image(systemName: "link")
                                .foregroundStyle(.secondary)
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
        Task {
            try? await CloudKitStore.shared.save(
                CaptureItem(text: text, delivery: .wakeOnly)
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
}