import AppKit
import SwiftUI

/// Borderless, floating panel that appears above everything at wake.
final class WakePanelController: @unchecked Sendable {
    private var panel: NSPanel?
    private var items: [CaptureItem] = []

    func show(items: [CaptureItem]) {
        self.items = items
        if panel == nil {
            buildPanel()
        }
        refresh()
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        panel?.orderOut(nil)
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
        self.panel = panel
    }

    private func refresh() {
        guard let panel else { return }
        let done: @Sendable (CaptureItem) -> Void = { [weak self] item in
            self?.done(item)
        }
        let dismiss: @Sendable () -> Void = { [weak self] in
            self?.close()
        }
        let open: @Sendable (CaptureItem) -> Void = { item in
            Self.open(item)
        }
        let view = WakePanel(
            items: items,
            onDone: done,
            onOpen: open,
            onDismiss: dismiss
        )
        let hosting = NSHostingView(rootView: view)
        panel.contentView = hosting
        panel.setContentSize(hosting.fittingSize)
        panel.center()
    }

    private func done(_ item: CaptureItem) {
        Task { @MainActor in
            try? await CloudKitStore.shared.markDone(id: item.id)
            self.items.removeAll { $0.id == item.id }
            if self.items.isEmpty {
                self.close()
            } else {
                self.refresh()
            }
        }
    }

    private static func open(_ item: CaptureItem) {
        if let url = item.url {
            NSWorkspace.shared.open(url)
        } else if let file = item.attachmentURL {
            NSWorkspace.shared.open(file)
        }
    }
}