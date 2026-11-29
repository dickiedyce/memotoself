import SwiftUI

/// iOS capture screen: type text (optionally with a link), pick a delivery
/// moment, and see what's pending on your Mac.
struct ContentView: View {
    @State private var text = ""
    @State private var link = ""
    @State private var delivery: CaptureItem.Delivery = .wakeOnly
    @State private var items: [CaptureItem] = []
    @State private var account: CloudKitStore.AccountState?
    @State private var saving = false
    @State private var selfTestResult: String? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section("Capture") {
                    TextField("What should your Mac remind you about?", text: $text, axis: .vertical)
                        .lineLimit(2...6)
                    TextField("Optional link (https://…)", text: $link)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                    Picker("Show on Mac", selection: $delivery) {
                        Text("When Mac wakes").tag(CaptureItem.Delivery.wakeOnly)
                        Text("Right away").tag(CaptureItem.Delivery.immediate)
                    }
                }

                Section {
                    Button(saving ? "Saving…" : "Save to iCloud") { save() }
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || saving)
                }

                Section("Diagnostics") {
                    Button("Run CloudKit self-test") { runSelfTest() }
                    if let selfTestResult {
                        Text(selfTestResult).font(.footnote)
                    }
                }

                Section("Pending on Mac") {
                    if items.isEmpty {
                        Text("Nothing pending").foregroundStyle(.secondary)
                    } else {
                        ForEach(items) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.text)
                                if let url = item.url {
                                    Text(url.host() ?? url.absoluteString)
                                        .font(.caption)
                                        .foregroundStyle(.blue)
                                }
                            }
                            .swipeActions {
                                Button("Done", role: .destructive) {
                                    Task { try? await CloudKitStore.shared.markDone(id: item.id) }
                                }
                            }
                        }
                    }
                }

                if let account, !account.isReady {
                    Section("iCloud") {
                        Text(account.explanation)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle("memotoself")
            .task {
                account = await CloudKitStore.shared.accountState()
                items = CaptureItem.pending((try? await CloudKitStore.shared.fetchItems()) ?? [])
                // One-shot device verification on launch (writes
                // Documents/selftest.txt for offline pull).
                runSelfTest()
            }
            .onReceive(NotificationCenter.default.publisher(for: CloudKitStore.itemsChanged)) { note in
                if let snapshot = note.object as? [CaptureItem] {
                    items = CaptureItem.pending(snapshot)
                }
            }
        }
    }

    private func save() {
        saving = true
        Task {
            let trimmedLink = link.trimmingCharacters(in: .whitespaces)
            let item = CaptureItem(
                text: text.trimmingCharacters(in: .whitespaces),
                url: URL(string: trimmedLink),
                delivery: delivery
            )
            try? await CloudKitStore.shared.save(item)
            await MainActor.run {
                text = ""
                link = ""
                saving = false
            }
        }
    }

    /// Round-trips a probe record through CloudKit on-device and writes the
    /// result to Documents/selftest.txt (pullable via `devicectl device copy
    /// from`), and logs it to the console too.
    private func runSelfTest() {
        selfTestResult = "Running…"
        Task {
            let state = await CloudKitStore.shared.accountState()
            let probe = CaptureItem(text: "memotoself device selftest \(Date())", delivery: .immediate)
            let msg: String
            do {
                try await CloudKitStore.shared.save(probe)
                let items = try await CloudKitStore.shared.fetchItems()
                let found = items.contains { $0.id == probe.id }
                try? await CloudKitStore.shared.delete(id: probe.id)
                msg = found
                    ? "OK account=[\(state.explanation)] save+fetch round-tripped"
                    : "WARN saved but not found on fetch"
            } catch {
                msg = "FAIL account=[\(state.explanation)] error=[\(error.localizedDescription)]"
            }
            print("[MEMOTOSELF SELFTEST] \(msg)")
            Self.writeResult(msg)
            await MainActor.run { selfSelfTestResult(msg) }
        }
    }

    private func selfSelfTestResult(_ msg: String) {
        selfTestResult = msg
    }

    private static func writeResult(_ msg: String) {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("selftest.txt")
        try? ("\(Date()) \(msg)\n").data(using: .utf8)?.write(to: url)
    }
}