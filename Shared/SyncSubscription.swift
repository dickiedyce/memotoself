import Foundation
import CloudKit

/// Global change subscription so the Mac learns about new items within
/// seconds of them being saved from the iPhone or Watch.
///
/// Registered by the macOS app at launch. Requires
/// "Background Modes → Remote notifications" (and the usual CloudKit
/// capability) on the app target.
public enum SyncSubscription {
    public static let subscriptionID = "memotoself-changes"

    public static func register(in database: CKDatabase?) async {
        guard let database else { return }
        let subscription = CKDatabaseSubscription(subscriptionID: subscriptionID)
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true // silent wake-up, no banner
        subscription.notificationInfo = info

        do {
            _ = try await database.save(subscription)
        } catch let error as CKError where error.code == .serverRejectedRequest {
            // Already registered — fine.
        } catch {
            // Non-fatal: the app still refreshes on wake and on demand.
            print("memotoself: subscription registration failed: \(error)")
        }
    }
}