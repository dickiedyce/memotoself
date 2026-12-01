import SwiftUI

/// Menu-bar dropdown: quick capture, pending list, iCloud status.
struct MenuBarView: View {
    @Environment(\.openSettings) private var openSettingsAction
    @State private var items: [CaptureItem]
    @State private var draft = ""
    @State private var account: CloudKitStore.AccountState?
    @State private var saving = false
    @State private var tab: Tab
    @State private var historyQuery = ""

    private enum Tab: String, CaseIterable, Identifiable {
        case pending = "Pending"
        case history = "History"
        var id: String { rawValue }
    }

    /// `startOnHistory` is used by previews/tests to open on the History tab;
    /// the real menu bar uses the default (Pending). Items are seeded from the
    /// store's in-memory cache so the list is populated instantly on open — the
    /// CloudKit fetch in `.task` is a background refresh, not a gate on display.
    init(startOnHistory: Bool = false) {
        _tab = State(initialValue: startOnHistory ? .history : .pending)
        _items = State(initialValue: CloudKitStore.shared.items)
    }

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

            Picker("View", selection: $tab) {
                ForEach(Tab.allCases) { t in
                    Text(t.rawValue).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch tab {
            case .pending:
                pendingList
            case .history:
                historyList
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
            // Non-blocking refresh: `items` is already populated from the cache
            // in init, so the popover is never blank. Kick off account status
            // and a background CloudKit refresh concurrently; both update
            // state as they land (the store guards against a stale fetch
            // clobbering a fresher write).
            async let state = CloudKitStore.shared.accountState()
            async let fresh = (try? CloudKitStore.shared.fetchItems()) ?? CloudKitStore.shared.items
            account = await state
            items = await fresh
        }
        .onReceive(NotificationCenter.default.publisher(for: CloudKitStore.itemsChanged)) { note in
            if let snapshot = note.object as? [CaptureItem] {
                items = snapshot
            }
        }
    }

    private var pendingList: some View {
        let pending = CaptureItem.pending(items)
        return Group {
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

                        itemDetail(item)
                        Spacer()
                        itemActions(item)
                    }
                }
            }
        }
    }

    private var historyList: some View {
        let all = CaptureItem.completed(items)
        let filtered = historyQuery.trimmingCharacters(in: .whitespaces).isEmpty
            ? all
            : all.filter { $0.text.localizedCaseInsensitiveContains(historyQuery) }
        return VStack(alignment: .leading, spacing: 8) {
            TextField("Search history…", text: $historyQuery)
                .textFieldStyle(.roundedBorder)

            if filtered.isEmpty {
                Text(historyQuery.isEmpty ? "No completed items yet." : "No matches.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
            } else {
                ForEach(filtered) { item in
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .help("Completed")

                        itemDetail(item)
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

                        Button(role: .destructive) {
                            delete(item)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                        .help("Delete permanently")
                    }
                }
            }
        }
    }

    /// Text + subtitle (attachment name or link host) shared by both tabs.
    private func itemDetail(_ item: CaptureItem) -> some View {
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
    }

    /// Reveal / open buttons shared by both tabs.
    @ViewBuilder
    private func itemActions(_ item: CaptureItem) -> some View {
        if item.attachmentURL != nil {
            Button {
                revealInFinder(item)
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Reveal attachment in Finder")
        }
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
        // markDone updates the store cache and broadcasts itemsChanged; the
        // view follows that (single source of truth) — no local mutation here.
        Task { try? await CloudKitStore.shared.markDone(id: item.id) }
    }

    private func delete(_ item: CaptureItem) {
        // CloudKitStore.delete removes it from the cache and broadcasts
        // itemsChanged, which updates `items` via onReceive. Do NOT also mutate
        // `items` here — two writers racing is what cleared the list before.
        Task { try? await CloudKitStore.shared.delete(id: item.id) }
    }

    private func openSettings() {
        // Use SwiftUI's canonical openSettings action (macOS 14+). This is
        // reliable in a menu-bar-only (accessory) app where the old
        // sendAction(Selector("showSettingsWindow:")) trick can silently fail
        // because there's no key window in the responder chain.
        openSettingsAction()
    }

    private func open(_ item: CaptureItem) {
        if let file = item.attachmentURL {
            NSWorkspace.shared.open(file)
        } else if let url = item.url {
            NSWorkspace.shared.open(url)
        }
    }

    private func revealInFinder(_ item: CaptureItem) {
        guard let file = item.attachmentURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }
}