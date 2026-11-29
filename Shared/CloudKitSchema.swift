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
        CaptureItem(
            id: record.recordID.recordName,
            text: record[fText] as? String ?? "",
            url: (record[fURL] as? String).flatMap(URL.init(string:)),
            delivery: (record[fDelivery] as? String).flatMap(CaptureItem.Delivery.init(rawValue:)) ?? .wakeOnly,
            fireDate: record[fFireDate] as? Date,
            attachmentFileName: record[fAttachmentName] as? String,
            attachmentURL: (record[fAttachment] as? CKAsset)?.fileURL,
            createdAt: record[fCreatedAt] as? Date ?? record.creationDate ?? .now,
            done: (record[fDone] as? Int) ?? 0 != 0
        )
    }
}