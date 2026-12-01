import AppKit
import Combine

/// The heart of the "wake moment": watches for system wake and screen
/// unlock, then presents the pending items in a floating panel — before
/// any other app gets a chance to grab attention.
///
/// Main-actor confined: it owns the panel (also main-actor) and reacts to UI
/// events, so all state mutation happens on the main actor.
@MainActor
final class WakeObserver: @unchecked Sendable {
    private let center = NSWorkspace.shared.notificationCenter
    private var cancellables = Set<AnyCancellable>()
    let panel = WakePanelController()

    func start() {
        center.addObserver(
            self,
            selector: #selector(onWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(onUnlock),
            name: NSNotification.Name("com.apple.screenIsUnlocked"),
            object: nil
        )

        // Refresh sync whenever new items land from CloudKit. The sink already
        // delivers on the main run loop, but the callback is nonisolated, so
        // hop onto the main actor before touching `self`.
        NotificationCenter.default.publisher(for: CloudKitStore.itemsChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                let snapshot = note.object as? [CaptureItem]
                Task { @MainActor in
                    self?.refresh(snapshot)
                }
            }
            .store(in: &cancellables)
    }

    @objc private nonisolated func onWake() {
        Task { @MainActor in await self.trigger() }
    }

    @objc private nonisolated func onUnlock() {
        Task { @MainActor in await self.trigger() }
    }

    private func trigger() async {
        // Show what we already know immediately so the panel appears with no
        // network wait; the CloudKit fetch below is a background refresh.
        refresh(CloudKitStore.shared.items)
        let fresh = (try? await CloudKitStore.shared.fetchItems()) ?? CloudKitStore.shared.items
        refresh(fresh)
    }

    private func refresh(_ items: [CaptureItem]?) {
        let items = items ?? CloudKitStore.shared.items
        let pending = CaptureItem.pending(items)
        // Respect the "Show reminder panel when my Mac wakes" preference.
        let showPanel = UserDefaults.standard.object(forKey: "showWakePanel") as? Bool ?? true
        if pending.isEmpty || !showPanel {
            panel.close()
        } else {
            panel.show(items: pending)
        }
    }
}