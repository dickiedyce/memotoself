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
        // The NSItemProvider completion handlers below run on arbitrary
        // background queues, so the shared results live in a lock-protected box
        // (Sendable) instead of captured `var`s — that removes the Swift 6
        // sendability warnings and closes the real data race where concurrent
        // callbacks mutate shared state.
        let captured = CaptureResults()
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
                    captured.withFileIfUnset { set in
                        if let src = item as? URL {
                            set(self.copyToTemp(src), src.lastPathComponent)
                        } else if let data = item as? Data,
                                  let str = String(data: data, encoding: .utf8),
                                  let src = URL(string: str) {
                            set(self.copyToTemp(src), src.lastPathComponent)
                        } else if let array = item as? [Any],
                                  let urlString = array.first as? String,
                                  let src = URL(string: urlString),
                                  src.isFileURL {
                            // Some share sources hand back [url, title, metadata]
                            // instead of a bare URL. Only treat as a file if the
                            // URL is a real file path, not a web URL.
                            set(self.copyToTemp(src), src.lastPathComponent)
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
                    captured.withFileIfUnset { set in
                        if let src {
                            // loadFileRepresentation gives a temp file; copy it
                            // to our sandbox, preserving the real name if we can.
                            set(self.copyToTemp(src, preferredName: suggested ?? src.lastPathComponent),
                                suggested ?? src.lastPathComponent)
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
                // Hoist out of the @Sendable completion closure: NSItemProvider
                // is non-Sendable and must not be captured there.
                let suggestedName = provider.suggestedName
                provider.loadItem(forTypeIdentifier: typeID, options: nil) { item, _ in
                    captured.withFileIfUnset { setFile in
                        var data: Data?
                        if let d = item as? Data { data = d }
                        else if let s = item as? NSData { data = s as Data }
                        else if let url = item as? URL { // sometimes a file URL
                            if url.isFileURL {
                                setFile(self.copyToTemp(url), url.lastPathComponent)
                            } else {
                                captured.setURLIfUnset(url)
                            }
                        } else if let array = item as? [Any],
                                  let urlString = array.first as? String,
                                  let url = URL(string: urlString) {
                            // [url, title, metadata] tuple. Treat as a link,
                            // not as file data — or the plist serialization
                            // gets saved as a bogus .bin attachment.
                            if url.isFileURL {
                                setFile(self.copyToTemp(url), url.lastPathComponent)
                            } else {
                                captured.setURLIfUnset(url)
                            }
                        }
                        if let data, !captured.hasFile {
                            let name = suggestedName ?? self.guessFileName(for: typeID, data: data)
                            setFile(self.writeDataToTemp(data, name: name), name)
                        }
                    }
                    group.leave()
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                    if let url = item as? URL {
                        captured.setURLIfUnset(url)
                    } else if let data = item as? Data,
                              let str = String(data: data, encoding: .utf8),
                              let url = URL(string: str) {
                        captured.setURLIfUnset(url)
                    } else if let array = item as? [Any],
                              let urlString = array.first as? String,
                              let url = URL(string: urlString) {
                        captured.setURLIfUnset(url)
                    }
                    group.leave()
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                    if let text = item as? String {
                        captured.setTextIfUnset(text)
                    }
                    group.leave()
                }
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            let (file, fileName) = captured.fileResult
            let url = captured.url
            let text = captured.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if text.isEmpty && url == nil && file == nil {
                self.finish(with: "Nothing to share.")
                return
            }
            let display: String
            if !text.isEmpty {
                display = text
            } else if let fileName {
                display = fileName
            } else {
                display = url?.host() ?? url?.absoluteString ?? "Shared item"
            }
            let item = CaptureItem(
                text: display,
                url: url,
                delivery: .wakeOnly,
                attachmentFileName: fileName,
                attachmentURL: file
            )
            self.save(item)
        }
    }

    // MARK: - File helpers
    // `nonisolated` because these run inside NSItemProvider completion handlers
    // on background queues and touch no UI state — only FileManager / Data.

    /// Copy a source file URL into our sandbox temp dir so it survives the
    /// share sheet's lifetime and can be uploaded as a CKAsset.
    nonisolated private func copyToTemp(_ src: URL, preferredName: String? = nil) -> URL? {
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

    nonisolated private func writeDataToTemp(_ data: Data, name: String) -> URL? {
        let dst = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "-" + name)
        do {
            try data.write(to: dst)
            return dst
        } catch {
            return nil
        }
    }

    nonisolated private func guessFileName(for typeID: String, data: Data) -> String {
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

/// Thread-safe accumulator for the values extracted from the share sheet's
/// NSItemProvider completion handlers. Those handlers run on arbitrary
/// background queues and can fire concurrently, so all shared mutation goes
/// through a lock — this keeps the code Swift 6–clean and race-free.
private final class CaptureResults: @unchecked Sendable {
    private let lock = NSLock()
    private var _file: URL?
    private var _fileName: String?
    private var _url: URL?
    private var _text: String?

    /// True once a file attachment has been captured.
    var hasFile: Bool {
        lock.lock(); defer { lock.unlock() }
        return _file != nil
    }

    /// The captured file and its name, if any.
    var fileResult: (URL?, String?) {
        lock.lock(); defer { lock.unlock() }
        return (_file, _fileName)
    }

    var url: URL? {
        lock.lock(); defer { lock.unlock() }
        return _url
    }

    var text: String? {
        lock.lock(); defer { lock.unlock() }
        return _text
    }

    /// Run `body` with a setter that stores the first file result and ignores
    /// later ones (first writer wins, matching the old `if capturedFile == nil`
    /// behaviour). The check-and-set is atomic under the lock.
    func withFileIfUnset(_ body: (_ set: (URL?, String?) -> Void) -> Void) {
        let set: (URL?, String?) -> Void = { file, name in
            self.lock.lock()
            if self._file == nil {
                self._file = file
                self._fileName = name
            }
            self.lock.unlock()
        }
        body(set)
    }

    func setURLIfUnset(_ url: URL?) {
        lock.lock()
        if _url == nil { _url = url }
        lock.unlock()
    }

    func setTextIfUnset(_ text: String?) {
        lock.lock()
        if _text == nil { _text = text }
        lock.unlock()
    }
}