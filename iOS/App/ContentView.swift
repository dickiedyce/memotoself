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
    @State private var historyQuery = ""
    @State private var tab: Tab = .history

    private enum Tab: String, CaseIterable, Identifiable {
        case history = "History"
        case pending = "Pending"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Capture") {
                    TextField("What should your Mac remind you about?", text: $text, axis: .vertical)
                        .lineLimit(2...4)
                    TextField("Optional link (https://…)", text: $link)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("Show on Mac", selection: $delivery) {
                        Text("When Mac wakes").tag(CaptureItem.Delivery.wakeOnly)
                        Text("Right away").tag(CaptureItem.Delivery.immediate)
                    }
                    Button(saving ? "Saving…" : "Save to iCloud") { save() }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity)
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || saving)
                }

                Section {
                    Picker("View", selection: $tab) {
                        ForEach(Tab.allCases) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    switch tab {
                    case .history:
                        TextField("Search history…", text: $historyQuery)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if historyItems.isEmpty {
                            Text(historyQuery.isEmpty ? "No completed items yet." : "No matches.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(historyItems) { item in
                                HStack(spacing: 8) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.text)
                                        if let url = item.url {
                                            Text(url.host() ?? url.absoluteString)
                                                .font(.caption)
                                                .foregroundStyle(.blue)
                                        }
                                    }
                                    Spacer()
                                    Button(role: .destructive) {
                                        delete(item)
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundStyle(.red)
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .swipeActions {
                                    Button(role: .destructive) {
                                        delete(item)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    case .pending:
                        if pendingItems.isEmpty {
                            Text("Nothing pending").foregroundStyle(.secondary)
                        } else {
                            ForEach(pendingItems) { item in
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
                }

                if let account, !account.isReady {
                    Section {
                        Text(account.explanation)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Memo to Self")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                account = await CloudKitStore.shared.accountState()
                items = (try? await CloudKitStore.shared.fetchItems()) ?? CloudKitStore.shared.items
            }
            .onReceive(NotificationCenter.default.publisher(for: CloudKitStore.itemsChanged)) { note in
                if let snapshot = note.object as? [CaptureItem] {
                    items = snapshot
                }
            }
        }
    }

    /// Items still to be shown on the Mac.
    private var pendingItems: [CaptureItem] {
        CaptureItem.pending(items)
    }

    /// Completed items for the History list, newest first, filtered by search.
    private var historyItems: [CaptureItem] {
        let done = CaptureItem.completed(items)
        let q = historyQuery.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? done : done.filter { $0.text.localizedCaseInsensitiveContains(q) }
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

    private func delete(_ item: CaptureItem) {
        // CloudKitStore.delete removes it from the cache and broadcasts
        // itemsChanged, which updates `items` via onReceive — single writer.
        Task { try? await CloudKitStore.shared.delete(id: item.id) }
    }
}