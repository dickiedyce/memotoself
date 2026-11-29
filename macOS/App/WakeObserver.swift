import AppKit
import Combine

/// The heart of the "wake moment": watches for system wake and screen
/// unlock, then presents the pending items in a floating panel — before
/// any other app gets a chance to grab attention.
final class WakeObserver: @unchecked Sendable {
    private let center = NSWorkspace.shared.notificationCenter
    private var cancellables = Set<AnyCancellable>()
    private let panel = WakePanelController()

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

        // Refresh sync whenever new items land from CloudKit.
        NotificationCenter.default.publisher(for: CloudKitStore.itemsChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                self?.refresh(note.object as? [CaptureItem])
            }
            .store(in: &cancellables)
    }

    @objc private func onWake() {
        Task { await trigger() }
    }

    @objc private func onUnlock() {
        Task { await trigger() }
    }

    private func trigger() async {
        let items = (try? await CloudKitStore.shared.fetchItems()) ?? CloudKitStore.shared.items
        await MainActor.run {
            self.refresh(items)
        }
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