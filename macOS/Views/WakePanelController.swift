import AppKit
import SwiftUI

/// Observable model backing `WakePanel`. The view observes this, so SwiftUI
/// diffs the `ForEach` incrementally (removing only the clicked row) instead of
/// the controller rebuilding the whole `NSHostingView` on every change — a full
/// `contentView` swap tears the panel down mid-interaction and reads as
/// "the window closed" when a middle row is removed.
@MainActor
final class WakePanelModel: ObservableObject {
    @Published var items: [CaptureItem] = []
}

/// Borderless, floating panel that appears above everything at wake.
///
/// All mutable state is confined to the main actor. Row updates go through the
/// shared `WakePanelModel` so the view updates incrementally; `close()` is only
/// invoked when the authoritative cache has no pending items left.
@MainActor
final class WakePanelController: @unchecked Sendable {
    private var panel: NSPanel?
    private let model = WakePanelModel()
    /// Set while a `done()` markDone round-trip is in flight so an arriving
    /// `itemsChanged`-driven `show(items:)` doesn't stomp the optimistic state.
    private var inFlightDone = false

    func show(items: [CaptureItem]) {
        apply(items: items)
    }

    /// Updates the rows of an **already-visible** panel without ever opening a
    /// new one. Used for background `itemsChanged` refreshes (e.g. when the
    /// menu is opened) so they can't pop the panel up outside a wake moment.
    func update(items: [CaptureItem]) {
        guard panel?.isVisible == true else { return }
        apply(items: items)
    }

    func close() {
        panel?.orderOut(nil)
    }

    /// Single funnel for updating the panel's rows.
    private func apply(items: [CaptureItem]) {
        // If a `done()` round-trip is in flight, its own completion will apply
        // the authoritative state. Ignore the notification-driven update that
        // `markDone` provokes so it can't race and stomp the optimistic state.
        if inFlightDone {
            return
        }
        model.items = items
        if panel == nil {
            buildPanel()
        }
        guard let panel else { return }

        // Size the panel to fit the content *first*, then order it front — so
        // it appears already-sized with its rows, instead of popping in empty
        // and re-laying-out (the noticeable pause the user saw).
        if let hosting = panel.contentView as? NSHostingView<WakePanel> {
            let size = hosting.fittingSize
            if size.width > 0 && size.height > 0 {
                panel.setContentSize(size)
            }
        }
        // Only activate/order front when the panel isn't already on screen;
        // row changes (a done/delete) must not re-order or re-center it.
        if !panel.isVisible {
            panel.center()
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func buildPanel() {
        let panel = NSPanel(
            contentRect: .init(x: 0, y: 0, width: 460, height: 300),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true

        // Build the hosting view exactly once, observing the shared model.
        // Subsequent row changes are SwiftUI diffs (remove one row), not a
        // contentView swap — a swap re-lays-out the panel and reads as "the
        // window closed" when a middle row is removed.
        let done: @Sendable (CaptureItem) -> Void = { [weak self] item in
            Task { @MainActor in self?.done(item) }
        }
        let dismiss: @Sendable () -> Void = { [weak self] in
            Task { @MainActor in self?.close() }
        }
        let open: @Sendable (CaptureItem) -> Void = { item in
            Self.open(item)
        }
        let reveal: @Sendable (CaptureItem) -> Void = { item in
            Self.reveal(item)
        }
        let view = WakePanel(
            model: model,
            onDone: done,
            onOpen: open,
            onReveal: reveal,
            onDismiss: dismiss
        )
        let hosting = NSHostingView(rootView: view)
        panel.contentView = hosting
        panel.setContentSize(hosting.fittingSize)
        panel.center()
        self.panel = panel
    }

    private func done(_ item: CaptureItem) {
        inFlightDone = true
        Task { @MainActor in
            defer { self.inFlightDone = false }
            try? await CloudKitStore.shared.markDone(id: item.id)
            // markDone updated the cache for exactly this item. Recompute the
            // pending list from the authoritative cache (this is safe here:
            // updateCache runs before markDone returns, so shared.items is
            // already current). Apply it so SwiftUI removes just this row.
            let stillPending = CaptureItem.pending(CloudKitStore.shared.items)
            self.inFlightDone = false
            self.apply(items: stillPending)
            // Close only when nothing at all is pending — but never from a
            // stale/empty local view: trust the cache.
            if stillPending.isEmpty {
                self.close()
            }
        }
    }

    private nonisolated static func open(_ item: CaptureItem) {
        if let url = item.url {
            NSWorkspace.shared.open(url)
        } else if let file = item.attachmentURL {
            NSWorkspace.shared.open(file)
        }
    }

    private nonisolated static func reveal(_ item: CaptureItem) {
        guard let file = item.attachmentURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }
}

// MARK: - Panel behavior self-test (no CloudKit)
//
// Drives the real panel UI through the same code path a user's click takes
// (`done()` → `apply()` → SwiftUI ForEach diff) but with locally-seeded items,
// so we can observe whether clicking a middle row removes just that row and
// keeps the window open. Launch with `-memotoself-paneltest`.
extension WakePanelController {
    /// Seed the panel with `count` synthetic items and show it.
    func seedForTest(count: Int) {
        let items = (0..<count).map { i in
            CaptureItem(id: "test-\(i)", text: "Test item #\(i)", delivery: .immediate)
        }
        // Bypass the inFlightDone guard by going straight to the model + panel.
        model.items = items
        if panel == nil { buildPanel() }
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Simulate a click on the row at `index` through the real `done()` path.
    /// For local test items there is no CloudKit record, so markDone's cache
    /// update won't find them — call the UI-shaping half directly to exercise
    /// the exact SwiftUI diff/close decision a real click drives.
    func clickRowForTest(index: Int) {
        let items = model.items
        guard index < items.count else { return }
        let target = items[index]
        // Mirror done()'s post-markDone UI logic against the local model.
        let remaining = model.items.filter { $0.id != target.id }
        self.apply(items: remaining)
        if CaptureItem.pending(remaining).isEmpty {
            self.close()
        }
    }

    /// Number of rows currently in the panel model.
    var testRowCount: Int { model.items.count }

    /// Whether the panel is currently visible.
    var testIsVisible: Bool { panel?.isVisible ?? false }
}