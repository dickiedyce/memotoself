import Foundation
import CloudKit

/// What the user captured. Text is always present; a URL and/or attachment
/// may accompany it. Mirrors `CaptureItemRecord` in CloudKit.
public struct CaptureItem: Identifiable, Hashable, Sendable, Codable {
    public enum Delivery: String, Codable, Sendable {
        /// Show only when the Mac wakes.
        case wakeOnly
        /// Show immediately even if the Mac is awake.
        case immediate
        /// Show at a specific date.
        case scheduled
    }

    public var id: String
    public var text: String
    public var url: URL?
    public var delivery: Delivery
    /// Delivery moment for `.scheduled`.
    public var fireDate: Date?
    /// Attachment (file / image / PDF) stored as a CKAsset.
    public var attachmentFileName: String?
    /// URL of the downloaded attachment asset once fetched.
    public var attachmentURL: URL?
    /// When the item was captured on iPhone / Watch.
    public var createdAt: Date
    public var done: Bool

    public init(
        id: String = UUID().uuidString,
        text: String,
        url: URL? = nil,
        delivery: Delivery = .wakeOnly,
        fireDate: Date? = nil,
        attachmentFileName: String? = nil,
        attachmentURL: URL? = nil,
        createdAt: Date = .now,
        done: Bool = false
    ) {
        self.id = id
        self.text = text
        self.url = url
        self.delivery = delivery
        self.fireDate = fireDate
        self.attachmentFileName = attachmentFileName
        self.attachmentURL = attachmentURL
        self.createdAt = createdAt
        self.done = done
    }

    /// Items ready to be shown in the wake panel.
    public static func pending(_ items: [CaptureItem], at date: Date = .now) -> [CaptureItem] {
        items
            .filter { !$0.done }
            .filter { item in
                switch item.delivery {
                case .wakeOnly, .immediate: return true
                case .scheduled: return item.fireDate.map { $0 <= date } ?? true
                }
            }
            .sorted { $0.createdAt < $1.createdAt }
    }

    /// Completed items for the History tab, newest first.
    public static func completed(_ items: [CaptureItem]) -> [CaptureItem] {
        items
            .filter { $0.done }
            .sorted { $0.createdAt > $1.createdAt }
    }
}