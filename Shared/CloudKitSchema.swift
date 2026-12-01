import Foundation
import CloudKit

/// CloudKit mapping for `CaptureItem`.
///
/// Everything lives in the *private* database of the user's own iCloud
/// account — there is no third-party server and, crucially, no sign-in UI.
/// The system CloudKit identity is whatever Apple ID the device is already
/// using, which is what makes the "re-authenticate every launch" problem
/// structurally impossible in this app.
public enum CaptureItemRecord {
    public static let recordType = "CaptureItem"
    public static let zoneName = "MemoToSelfZone"

    /// Created lazily so this file never touches CloudKit at load time
    /// (misconfigured entitlements would otherwise crash at startup).
    public static let zone = CKRecordZone(
        zoneID: CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
    )

    // Fields
    public static let fText = "text"
    public static let fURL = "url"
    public static let fDelivery = "delivery"
    public static let fFireDate = "fireDate"
    public static let fCreatedAt = "createdAt"
    public static let fDone = "done"
    public static let fAttachment = "attachment"
    public static let fAttachmentName = "attachmentName"

    public static func record(from item: CaptureItem, assetURL: URL? = nil) -> CKRecord {
        let recordID = CKRecord.ID(recordName: item.id, zoneID: zone.zoneID)
        let record = CKRecord(recordType: recordType, recordID: recordID)
        apply(item, to: record, assetURL: assetURL)
        return record
    }

    public static func apply(_ item: CaptureItem, to record: CKRecord, assetURL: URL? = nil) {
        record[fText] = item.text as CKRecordValue
        record[fURL] = item.url?.absoluteString as CKRecordValue?
        record[fDelivery] = item.delivery.rawValue as CKRecordValue
        record[fFireDate] = item.fireDate as CKRecordValue?
        record[fCreatedAt] = item.createdAt as CKRecordValue
        record[fDone] = (item.done ? 1 : 0) as CKRecordValue
        record[fAttachmentName] = item.attachmentFileName as CKRecordValue?
        if let assetURL {
            record[fAttachment] = CKAsset(fileURL: assetURL)
        }
    }

    public static func item(from record: CKRecord) -> CaptureItem {
        let name = record[fAttachmentName] as? String
        // A fetched CKAsset's fileURL points at a temp file CloudKit owns and
        // will delete. Copy it to a stable local file so it can be opened later.
        var localURL = (record[fAttachment] as? CKAsset).flatMap {
            materialize(asset: $0, preferredName: name, recordName: record.recordID.recordName)
        }
        // Some older captures saved an NSItemProvider "[url, title, metadata]"
        // plist tuple as the attachment instead of a real file or link. Decode
        // it here so those records surface as a normal link, not a .bin.
        var url = (record[fURL] as? String).flatMap(URL.init(string:))
        if let decoded = decodeProviderTuple(at: localURL) {
            if url == nil { url = decoded }
            // Drop the bogus attachment so the UI shows a link, not a .bin.
            if let stale = localURL { try? FileManager.default.removeItem(at: stale) }
            localURL = nil
        }
        // Prefer the real filename the sender captured; fall back to the
        // materialized file's name so the UI never shows "attachment-UUID.ext".
        let displayName = name?.isEmpty == false ? name : localURL?.lastPathComponent
        // The stored text is often a placeholder ("attachment.bin", "Shared
        // item") or a bare filename. When we have a real URL but the text is a
        // placeholder, show the URL instead so the list reads as a link.
        var displayText = record[fText] as? String ?? ""
        if let url, isPlaceholderText(displayText) {
            displayText = url.absoluteString
        }
        return CaptureItem(
            id: record.recordID.recordName,
            text: displayText,
            url: url,
            delivery: (record[fDelivery] as? String).flatMap(CaptureItem.Delivery.init(rawValue:)) ?? .wakeOnly,
            fireDate: record[fFireDate] as? Date,
            attachmentFileName: localURL == nil ? nil : displayName,
            attachmentURL: localURL,
            createdAt: record[fCreatedAt] as? Date ?? record.creationDate ?? .now,
            done: (record[fDone] as? Int) ?? 0 != 0
        )
    }

    /// True when the stored text is an auto-generated placeholder rather than
    /// something the user actually typed.
    private static func isPlaceholderText(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if t.isEmpty { return true }
        if t == "shared item" { return true }
        // A guessed/placeholder filename ("attachment.bin", "document.pdf",
        // "image.png") rather than real user text.
        let placeholderNames = ["attachment.bin", "document.pdf", "image.png", "attachment"]
        if placeholderNames.contains(t) { return true }
        return false
    }

    /// If the file at `url` is an NSItemProvider "[url, title, metadata]" plist
    /// tuple saved as an attachment, return the embedded web URL.
    private static func decodeProviderTuple(at url: URL?) -> URL? {
        guard let url,
              let data = try? Data(contentsOf: url),
              let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let array = obj as? [Any],
              let first = array.first else { return nil }
        if let str = first as? String, let embedded = URL(string: str), !embedded.isFileURL {
            return embedded
        }
        return nil
    }

    /// Copy a downloaded CKAsset from CloudKit's temp location to a stable file
    /// under Application Support, preserving the filename/extension so the file
    /// opens with the right app (e.g. PDFs open in Preview).
    ///
    /// The destination filename is deterministic (derived from `recordName`),
    /// so re-materializing the same record on every fetch is idempotent — it
    /// does not create a new duplicate copy each time.
    private static func materialize(asset: CKAsset, preferredName: String?, recordName: String) -> URL? {
        guard let src = asset.fileURL else { return nil }
        let fm = FileManager.default
        guard let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return src
        }
        let folder = dir.appendingPathComponent("MemoToSelf/Attachments", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)

        // Use the record ID as a stable, unique key. Keep the original
        // filename's extension so the file opens with the right app.
        let base = "attachment-\(recordName)"
        var ext = (preferredName as NSString?)?.pathExtension ?? ""
        if ext.isEmpty {
            ext = (src.lastPathComponent as NSString).pathExtension
        }
        let dest = folder.appendingPathComponent(ext.isEmpty ? base : "\(base).\(ext)")

        // Idempotent: if we already materialized this record, reuse it.
        if fm.fileExists(atPath: dest.path) {
            return dest
        }
        if (try? fm.copyItem(at: src, to: dest)) != nil { return dest }
        return src
    }
}