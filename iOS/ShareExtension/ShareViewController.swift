import UIKit
import Social
import UniformTypeIdentifiers
import CloudKit

/// Share extension: capture a URL and/or text shared from Safari, Messages,
/// Notes, or any app's share sheet, and push it to the Mac via CloudKit.
///
/// Keep this light — extensions have tight memory limits and a short
/// completion window. We save one `CaptureItem` and finish immediately.
final class ShareViewController: UIViewController {
    private let statusLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.font = .preferredFont(forTextStyle: .body)
        statusLabel.text = "Sending to your Mac…"
        view.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 16),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -16),
        ])

        extractAndSave()
    }

    private func extractAndSave() {
        guard let extensionItem = extensionContext?.inputItems.first as? NSExtensionItem,
              let providers = extensionItem.attachments, !providers.isEmpty else {
            finish(with: "Nothing to share.")
            return
        }

        // Collect a URL first (public.url), falling back to plain text.
        var capturedURL: URL?
        var capturedText: String?
        let group = DispatchGroup()

        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                    if capturedURL == nil, let url = item as? URL {
                        capturedURL = url
                    } else if capturedURL == nil, let data = item as? Data,
                              let str = String(data: data, encoding: .utf8) {
                        capturedURL = URL(string: str)
                    }
                    group.leave()
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                    if capturedText == nil, let text = item as? String {
                        capturedText = text
                    }
                    group.leave()
                }
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            let text = capturedText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let url = capturedURL
            if text.isEmpty && url == nil {
                self.finish(with: "Nothing to share.")
                return
            }
            let display = text.isEmpty ? (url?.host() ?? url?.absoluteString ?? "Shared link") : text
            let item = CaptureItem(text: display, url: url, delivery: .wakeOnly)
            self.save(item)
        }
    }

    private func save(_ item: CaptureItem) {
        Task {
            do {
                try await CloudKitStore.shared.save(item)
                await MainActor.run {
                    self.statusLabel.text = "Sent to your Mac ✓"
                    self.finish(after: 0.6, with: nil)
                }
            } catch {
                await MainActor.run {
                    self.statusLabel.text = "Couldn't send: \(error.localizedDescription)"
                    self.finish(after: 1.2, with: nil)
                }
            }
        }
    }

    private func finish(after delay: TimeInterval = 0, with message: String?) {
        if let message {
            statusLabel.text = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            self.extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
        }
    }
}