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
    /// CloudKit container identifier, read at runtime from the app's embedded
    /// entitlements (`com.apple.developer.icloud-container-identifiers`). The
    /// entitlement is always present and correct in a properly signed build, so
    /// this works on every platform without hard-coding an account-specific
    /// identifier. Falls back to the build-setting-derived Info.plist key, then
    /// to a placeholder.
    public static let containerIdentifier: String = {
        if let containers = CloudKitStore.embeddedEntitlements()["com.apple.developer.icloud-container-identifiers"] as? [String],
           let id = containers.first, !id.isEmpty {
            return id
        }
        if let id = Bundle.main.object(forInfoDictionaryKey: "MemoToSelfContainerId") as? String,
           !id.isEmpty, !id.contains("$(") {
            return id
        }
        return "iCloud.com.example.memotoself"
    }()

    /// The app's embedded entitlements dict, or an empty dict.
    static func embeddedEntitlements() -> [String: Any] {
        #if os(macOS)
        var dynamicCode: SecCode?
        guard SecCodeCopySelf([], &dynamicCode) == errSecSuccess, let dynamicCode else {
            return [:]
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(dynamicCode, [], &staticCode) == errSecSuccess, let staticCode else {
            return [:]
        }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: 0), &info) == errSecSuccess,
              let info = info as? [String: Any] else {
            return [:]
        }
        return info[kSecCodeInfoEntitlementsDict as String] as? [String: Any] ?? [:]
        #else
        // On iOS/watchOS the entitlement is embedded in the provisioning
        // profile. Read it from the embedded.mobileprovision's plist.
        return entitlementsFromProvisioningProfile() ?? [:]
        #endif
    }

    #if !os(macOS)
    private static func entitlementsFromProvisioningProfile() -> [String: Any]? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") else {
            return nil
        }
        guard let data = try? Data(contentsOf: url) else { return nil }
        // The .mobileprovision is a CMS-wrapped plist; extract the XML plist
        // between the "<?xml" and "</plist>" markers.
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else {
            return nil
        }
        let plistData = data[start.lowerBound..<end.upperBound]
        guard let dict = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
            return nil
        }
        return dict["Entitlements"] as? [String: Any]
    }
    #endif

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
        if let missing = Self.missingCloudKitEntitlement() {
            setupError = "This build is missing the iCloud (CloudKit) entitlement (\(missing)). In Xcode, select the app target → Signing & Capabilities → + iCloud → tick CloudKit, then rebuild. (No sign-in required — ever.)"
            return
        }
        container = CKContainer(identifier: Self.containerIdentifier)
        database = container?.privateCloudDatabase
    }

    /// Returns nil when CloudKit is properly entitled; otherwise the reason.
    ///
    /// `SecCode` signature introspection is macOS-only. On iOS/watchOS the
    /// CloudKit entitlement is enforced at install time (App Store / TestFlight
    /// or an Xcode-signed build), so we optimistically proceed — a missing
    /// entitlement there surfaces as a CloudKit error, not a crash.
    private static func missingCloudKitEntitlement() -> String? {
        #if os(macOS)
        var dynamicCode: SecCode?
        guard SecCodeCopySelf([], &dynamicCode) == errSecSuccess, let dynamicCode else {
            return "SecCodeCopySelf failed"
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(dynamicCode, [], &staticCode) == errSecSuccess, let staticCode else {
            return "SecCodeCopyStaticCode failed"
        }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: 0), &info) == errSecSuccess,
              let info = info as? [String: Any] else {
            return "SecCodeCopySigningInformation failed"
        }
        let entitlements = info[kSecCodeInfoEntitlementsDict as String] as? [String: Any] ?? [:]
        let services = entitlements["com.apple.developer.icloud-services"] as? [String]
        if services?.contains("CloudKit") == true { return nil }
        return "com.apple.developer.icloud-services missing (found: \(services ?? []))"
        #else
        return nil // can't introspect signature on iOS/watchOS; assume entitled
        #endif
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

    /// Fetch every record in the zone using `CKFetchRecordZoneChangesOperation`.
    /// This is the correct CloudKit pattern for "all records in my private zone"
    /// and, unlike `CKQuery`, requires **no** fields to be marked queryable in
    /// the schema — so it works immediately after the record type is created.
    public func fetchItems() async throws -> [CaptureItem] {
        guard let database else {
            throw StoreError.unavailable(setupError ?? "CloudKit is not available.")
        }
        try await ensureZone()
        let zoneID = CaptureItemRecord.zone.zoneID

        let fetched: [CaptureItem] = try await withCheckedThrowingContinuation { continuation in
            var all: [CaptureItem] = []
            var resumed = false
            func finishOnce(_ result: Result<[CaptureItem], Error>) {
                guard !resumed else { return }
                resumed = true
                continuation.resume(with: result)
            }

            let config = CKFetchRecordZoneChangesOperation.ZoneConfiguration()
            config.previousServerChangeToken = nil // full fetch; fine for small zones

            let op = CKFetchRecordZoneChangesOperation(
                recordZoneIDs: [zoneID],
                configurationsByRecordZoneID: [zoneID: config]
            )
            op.recordWasChangedBlock = { _, result in
                if case .success(let record) = result {
                    if record.recordType == CaptureItemRecord.recordType {
                        all.append(CaptureItemRecord.item(from: record))
                    }
                }
            }
            op.recordZoneChangeTokensUpdatedBlock = { _, _, _ in }
            op.recordZoneFetchCompletionBlock = { _, _, _, _, error in
                if let error {
                    finishOnce(.failure(error))
                }
            }
            op.fetchRecordZoneChangesCompletionBlock = { error in
                if let error {
                    finishOnce(.failure(error))
                } else {
                    finishOnce(.success(all))
                }
            }
            database.add(op)
        }

        let snapshot = fetched.sorted { $0.createdAt < $1.createdAt }
        await updateCache { _ in snapshot }
        return snapshot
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
// MARK: - Self test hook
extension CloudKitStore {
    /// Called from main() when launched with -memotoself-selftest.
    public static func runSelfTestIfRequested() {
        guard CommandLine.arguments.contains("-memotoself-selftest") else { return }
        print("[selftest] starting")
        Task {
            let container = CKContainer(identifier: containerIdentifier)
            let state = await shared.accountState()
            print("[selftest] account:", state.explanation)
            guard state.isReady else {
                print("[selftest] FAIL: account not ready")
                Foundation.exit(2)
            }
            let probe = CaptureItem(text: "memotoself selftest \(Date())", delivery: .immediate)
            do {
                try await shared.save(probe)
                print("[selftest] save: ok")
            } catch {
                print("[selftest] FAIL save:", error.localizedDescription)
                Foundation.exit(3)
            }
            do {
                let items = try await shared.fetchItems()
                let found = items.contains { $0.id == probe.id }
                print("[selftest] fetch:", found ? "ok (item round-tripped)" : "FAIL (item missing)")
                try? await shared.delete(id: probe.id)
                Foundation.exit(found ? 0 : 4)
            } catch {
                print("[selftest] FAIL fetch:", error.localizedDescription)
                Foundation.exit(5)
            }
        }
    }
}
