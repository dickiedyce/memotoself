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

        // Collect a file attachment (PDF, file), a URL, and/or plain text.
        var capturedFile: URL?
        var capturedFileName: String?
        var capturedURL: URL?
        var capturedText: String?
        let group = DispatchGroup()

        for provider in providers {
            // Pick the most specific file-ish type the provider offers, so we
            // get a real filename (via loadFileRepresentation) instead of
            // raw bytes that we have to guess a name for.
            let fileTypes = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
            let bestFileType = fileTypes
                .filter { $0.conforms(to: .data) && !$0.conforms(to: .url) && !$0.conforms(to: .text) }
                .sorted { a, b in
                    // Prefer more specific types (image, pdf, movie…) over generic data.
                    let rank: (UTType) -> Int = { t in
                        if t.conforms(to: .pdf) { return 0 }
                        if t.conforms(to: .image) { return 1 }
                        if t.conforms(to: .movie) || t.conforms(to: .audio) { return 2 }
                        if t.conforms(to: .text) || t.conforms(to: .json) || t.conforms(to: .xml) { return 3 }
                        return 4
                    }
                    return rank(a) < rank(b)
                }.first

            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                // 1) A real file URL — the source keeps its filename.
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    if capturedFile == nil {
                        if let src = item as? URL {
                            capturedFile = self.copyToTemp(src)
                            capturedFileName = src.lastPathComponent
                        } else if let data = item as? Data,
                                  let str = String(data: data, encoding: .utf8),
                                  let src = URL(string: str) {
                            capturedFile = self.copyToTemp(src)
                            capturedFileName = src.lastPathComponent
                        } else if let array = item as? [Any],
                                  let urlString = array.first as? String,
                                  let src = URL(string: urlString),
                                  src.isFileURL {
                            // Some share sources hand back [url, title, metadata]
                            // instead of a bare URL. Only treat as a file if the
                            // URL is a real file path, not a web URL.
                            capturedFile = self.copyToTemp(src)
                            capturedFileName = src.lastPathComponent
                        }
                    }
                    group.leave()
                }
            } else if let fileType = bestFileType {
                // 2) A file-ish attachment. Prefer loadFileRepresentation,
                //    which gives us the real filename + extension.
                group.enter()
                let suggested = provider.suggestedName
                provider.loadFileRepresentation(forTypeIdentifier: fileType.identifier) { src, _ in
                    if capturedFile == nil {
                        if let src {
                            // loadFileRepresentation gives a temp file; copy it
                            // to our sandbox, preserving the real name if we can.
                            capturedFile = self.copyToTemp(src, preferredName: suggested ?? src.lastPathComponent)
                            capturedFileName = suggested ?? src.lastPathComponent
                        }
                    }
                    group.leave()
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.data.identifier)
                        || provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier)
                        || provider.hasItemConformingToTypeIdentifier(UTType.item.identifier) {
                // 3) Fallback: raw data (e.g. a PDF shared from Mail/Files as NSData).
                group.enter()
                let typeID = provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier)
                    ? UTType.pdf.identifier : UTType.data.identifier
                provider.loadItem(forTypeIdentifier: typeID, options: nil) { item, _ in
                    if capturedFile == nil {
                        var data: Data?
                        if let d = item as? Data { data = d }
                        else if let s = item as? NSData { data = s as Data }
                        else if let url = item as? URL { // sometimes a file URL
                            if url.isFileURL {
                                capturedFile = self.copyToTemp(url)
                                capturedFileName = url.lastPathComponent
                            } else if capturedURL == nil {
                                capturedURL = url
                            }
                        } else if let array = item as? [Any],
                                  let urlString = array.first as? String,
                                  let url = URL(string: urlString) {
                            // [url, title, metadata] tuple. Treat as a link,
                            // not as file data — or the plist serialization
                            // gets saved as a bogus .bin attachment.
                            if url.isFileURL {
                                capturedFile = self.copyToTemp(url)
                                capturedFileName = url.lastPathComponent
                            } else if capturedURL == nil {
                                capturedURL = url
                            }
                        }
                        if let data, capturedFile == nil {
                            let name = provider.suggestedName ?? self.guessFileName(for: typeID, data: data)
                            capturedFile = self.writeDataToTemp(data, name: name)
                            capturedFileName = name
                        }
                    }
                    group.leave()
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                    if capturedURL == nil {
                        if let url = item as? URL {
                            capturedURL = url
                        } else if let data = item as? Data,
                                  let str = String(data: data, encoding: .utf8) {
                            capturedURL = URL(string: str)
                        } else if let array = item as? [Any],
                                  let urlString = array.first as? String,
                                  let url = URL(string: urlString) {
                            capturedURL = url
                        }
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
            let file = capturedFile
            if text.isEmpty && url == nil && file == nil {
                self.finish(with: "Nothing to share.")
                return
            }
            let display: String
            if !text.isEmpty {
                display = text
            } else if let fileName = capturedFileName {
                display = fileName
            } else {
                display = url?.host() ?? url?.absoluteString ?? "Shared item"
            }
            let item = CaptureItem(
                text: display,
                url: url,
                delivery: .wakeOnly,
                attachmentFileName: capturedFileName,
                attachmentURL: file
            )
            self.save(item)
        }
    }

    // MARK: - File helpers

    /// Copy a source file URL into our sandbox temp dir so it survives the
    /// share sheet's lifetime and can be uploaded as a CKAsset.
    private func copyToTemp(_ src: URL, preferredName: String? = nil) -> URL? {
        let base = preferredName ?? src.lastPathComponent
        let dst = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "-" + base)
        do {
            try FileManager.default.copyItem(at: src, to: dst)
            return dst
        } catch {
            return src
        }
    }

    private func writeDataToTemp(_ data: Data, name: String) -> URL? {
        let dst = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "-" + name)
        do {
            try data.write(to: dst)
            return dst
        } catch {
            return nil
        }
    }

    private func guessFileName(for typeID: String, data: Data) -> String {
        if typeID == UTType.pdf.identifier || (data.starts(with: [0x25, 0x50, 0x44, 0x46])) {
            return "document.pdf"
        }
        if typeID == UTType.image.identifier { return "image.png" }
        return "attachment.bin"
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