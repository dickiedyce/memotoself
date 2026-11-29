import Foundation
import CloudKit
import Security

/// Thin wrapper over the CloudKit private database.
///
/// Design goals:
/// * **No authentication UI, ever.** `CKContainer.accountStatus` is consulted
///   only to surface a helpful status; we never ask the user to sign in —
///   the system Apple ID is the identity.
/// * Push-driven sync: the Mac registers for remote notifications and updates
///   the moment an item arrives from iPhone / Watch.
public final class CloudKitStore: @unchecked Sendable {
    /// Shared instance, created *lazily* so that a missing CloudKit
    /// entitlement degrades to an error in the UI instead of a startup crash.
    private static let _shared = CloudKitStore()
    public static var shared: CloudKitStore { _shared }

    public static let accountStatusChanged = Notification.Name("MemoToSelf.accountStatusChanged")
    public static let itemsChanged = Notification.Name("MemoToSelf.itemsChanged")

    /// CloudKit container. Must be enabled (iCloud → CloudKit) on every target.
    /// Change this to your own identifier if you rename the bundle IDs.
    public static let containerIdentifier = "iCloud.com.tinyarmies.memotoself"

    /// Set if CloudKit could not be initialized (e.g. missing entitlement).
    /// When non-nil, all operations no-op and the UI shows a helpful message.
    public private(set) var setupError: String?

    private var container: CKContainer?
    private var database: CKDatabase?
    private let privateQueue = DispatchQueue(label: "memotoself.cloudkit")
    private var cache: [CaptureItem] = []
    private var zoneCreated = false

    /// Exposed for subscription registration at app launch.
    /// (Nil when CloudKit is not available on this build.)
    public var privateDBForSubscription: CKDatabase? { database }

    private init() {
        // CKContainer(identifier:) traps when the process lacks the
        // com.apple.developer.icloud-services (CloudKit) entitlement, so
        // verify first and degrade gracefully.
        guard hasCloudKitEntitlement else {
            setupError = "This build is missing the iCloud (CloudKit) entitlement. In Xcode, select the app target → Signing & Capabilities → + iCloud → tick CloudKit, then rebuild. (No sign-in required — ever.)"
            return
        }
        container = CKContainer(identifier: Self.containerIdentifier)
        database = container?.privateCloudDatabase
    }

    private var hasCloudKitEntitlement: Bool {
        guard
            let entitlements = Bundle.main.object(forInfoDictionaryKey: "Entitlements") as? [String: Any]
        else {
            // For local/dev builds the entitlement is embedded in the code
            // signature, not Info.plist. Ask SecCode instead.
            return codeSignatureHasCloudKit
        }
        let services = entitlements["com.apple.developer.icloud-services"] as? [String]
        return services?.contains("CloudKit") == true
    }

    private var codeSignatureHasCloudKit: Bool {
        var dynamicCode: SecCode?
        guard SecCodeCopySelf([], &dynamicCode) == errSecSuccess, let dynamicCode else {
            return false
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(dynamicCode, [], &staticCode) == errSecSuccess, let staticCode else {
            return false
        }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSRequirementInformation), &info) == errSecSuccess,
              let info = info as? [String: Any] else { return false }
        let entitlements = info["entitlements"] as? [String: Any] ?? [:]
        let services = entitlements["com.apple.developer.icloud-services"] as? [String]
        return services?.contains("CloudKit") == true
    }

    // MARK: - Account

    public enum AccountState: Sendable, Equatable {
        case available
        case noAccount
        case restricted
        case couldNotDetermine
        case misconfigured(String)

        public var isReady: Bool { self == .available }

        public var explanation: String {
            switch self {
            case .available:
                return "Connected to iCloud."
            case .noAccount:
                return "No iCloud account is signed in on this device. Sign in to iCloud in System Settings → Apple Account. The app will never ask you to sign in itself."
            case .restricted:
                return "iCloud is restricted on this device (Screen Time / device management)."
            case .couldNotDetermine:
                return "Could not determine iCloud status. Check your network connection."
            case .misconfigured(let message):
                return message
            }
        }
    }

    public func accountState() async -> AccountState {
        if let setupError {
            return .misconfigured(setupError)
        }
        guard let container else { return .couldNotDetermine }
        do {
            switch try await container.accountStatus() {
            case .available: return .available
            case .noAccount: return .noAccount
            case .restricted: return .restricted
            case .couldNotDetermine: return .couldNotDetermine
            @unknown default: return .couldNotDetermine
            }
        } catch {
            return .couldNotDetermine
        }
    }

    // MARK: - Zone

    /// Creates the custom record zone exactly once per device.
    private func ensureZone() async throws {
        guard let database else {
            throw StoreError.unavailable(setupError ?? "CloudKit is not available.")
        }
        guard !zoneCreated else { return }
        do {
            _ = try await database.modifyRecordZones(saving: [CaptureItemRecord.zone], deleting: [])
            zoneCreated = true
        } catch let error as CKError where error.code == .serverRecordChanged || error.code == .zoneNotFound {
            // Zone already exists / race — retry once against the server truth.
            _ = try await database.modifyRecordZones(saving: [CaptureItemRecord.zone], deleting: [])
            zoneCreated = true
        } catch let error as CKError where error.code == .partialFailure {
            // Individual zone errors: treat "zone exists" as success.
            zoneCreated = true
        }
    }

    public enum StoreError: Error {
        case unavailable(String)
    }

    // MARK: - Write

    public func save(_ item: CaptureItem) async throws {
        guard let database else {
            throw StoreError.unavailable(setupError ?? "CloudKit is not available.")
        }
        try await ensureZone()
        let record = CaptureItemRecord.record(from: item, assetURL: item.attachmentURL)
        _ = try await database.save(record)
        await updateCache { items in
            items.removeAll { $0.id == item.id }
            items.append(item)
        }
    }

    public func markDone(id: String) async throws {
        guard let database else {
            throw StoreError.unavailable(setupError ?? "CloudKit is not available.")
        }
        let recordID = CKRecord.ID(recordName: id, zoneID: CaptureItemRecord.zone.zoneID)
        let record = try await database.record(for: recordID)
        record[CaptureItemRecord.fDone] = 1 as CKRecordValue
        _ = try await database.save(record)
        await updateCache { items in
            if let idx = items.firstIndex(where: { $0.id == id }) {
                items[idx].done = true
            }
        }
    }

    public func delete(id: String) async throws {
        guard let database else {
            throw StoreError.unavailable(setupError ?? "CloudKit is not available.")
        }
        let recordID = CKRecord.ID(recordName: id, zoneID: CaptureItemRecord.zone.zoneID)
        _ = try await database.deleteRecord(withID: recordID)
        await updateCache { items in
            items.removeAll { $0.id == id }
        }
    }

    // MARK: - Read

    public func fetchItems() async throws -> [CaptureItem] {
        guard let database else {
            throw StoreError.unavailable(setupError ?? "CloudKit is not available.")
        }
        try await ensureZone()
        let zoneID = CaptureItemRecord.zone.zoneID
        var all: [CaptureItem] = []
        var cursor: CKQueryOperation.Cursor?

        let predicate = NSPredicate(value: true)
        let query = CKQuery(recordType: CaptureItemRecord.recordType, predicate: predicate)
        query.sortDescriptors = [NSSortDescriptor(key: CaptureItemRecord.fCreatedAt, ascending: true)]

        repeat {
            let (results, next): ([(CKRecord.ID, Result<CKRecord, Error>)], CKQueryOperation.Cursor?)
            if let cursor {
                (results, next) = try await database.records(continuingMatchFrom: cursor)
            } else {
                (results, next) = try await database.records(matching: query, inZoneWith: zoneID, desiredKeys: nil, resultsLimit: 100)
            }
            for case .success(let record) in results.map({ $0.1 }) {
                all.append(CaptureItemRecord.item(from: record))
            }
            cursor = next
        } while cursor != nil

        let snapshot = all
        await updateCache { _ in snapshot }
        return all
    }

    /// Items currently known to this device (in-memory cache).
    public var items: [CaptureItem] {
        privateQueue.sync { cache }
    }

    // MARK: - Remote notifications (Mac pull-from-phone)

    /// Call from `application(_:didReceiveRemoteNotification:)`.
    /// `fetchCompletionHandler` is invoked once the refresh is done.
    public func handleRemoteNotification(completion: @escaping @Sendable (Bool) -> Void) {
        Task {
            do {
                _ = try await fetchItems()
                completion(true)
            } catch {
                completion(false)
            }
        }
    }

    // MARK: - Cache

    private func updateCache(_ mutate: @escaping @Sendable (inout [CaptureItem]) -> Void) async {
        let snapshot: [CaptureItem] = privateQueue.sync {
            mutate(&cache)
            return cache
        }
        NotificationCenter.default.post(name: Self.itemsChanged, object: snapshot)
    }
}