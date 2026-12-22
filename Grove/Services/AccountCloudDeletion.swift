import CloudKit
import Foundation

/// Removes one user's records from Grove's public CloudKit database.
///
/// The public database only lets a record's *creator* (the iCloud account that saved it)
/// delete it, so what can go is what this iCloud account made:
/// - its `UserProfile` and `SharedWorkout` posts
/// - `Interaction` records it sent (water, sunlight, seeds, test alerts)
/// - `FriendLink` records it created
/// - its push subscriptions
///
/// Reactions friends left on this user's posts, and friend links a friend created, belong
/// to those friends and stay. They only hold this user's ID, and nothing in the app shows
/// them once the profile and posts are gone.
///
/// Everything is looked up before anything is deleted, so being offline changes nothing.
/// The profile goes last: until every other record is gone the account still exists, and
/// running it again picks up whatever is left.
enum AccountCloudDeletion {
    struct Progress: Sendable, Equatable {
        enum Phase: Sendable { case finding, deleting, finishing }
        var phase: Phase
        var completed = 0
        var total = 0
    }

    enum Failure: Error, Equatable {
        case noAccount
        case accountUnavailable
        case offline
        /// `deleted` records are gone; `remaining` aren't (nil when that isn't known).
        case incomplete(deleted: Int, remaining: Int?, reason: String)
        /// Everything this iCloud account made (except the profile) is gone, but these
        /// records of the user's were saved from a different iCloud account.
        case otherAccount(remaining: Int)
        /// Posting or syncing was still running and didn't stop in time.
        case busy

        var message: String {
            switch self {
            case .noAccount:
                return "This phone isn't signed in to iCloud, so Grove can't remove your profile and posts. Sign in from the Settings app, then try again. Nothing has been deleted."
            case .accountUnavailable:
                return "iCloud isn't available on this phone right now, so Grove can't remove your profile and posts. Nothing has been deleted."
            case .offline:
                return "Grove couldn't reach iCloud to remove your profile and posts. Check your connection and try again. Nothing has been deleted."
            case .incomplete(let deleted, let remaining, let reason):
                let gone = deleted == 0
                    ? "Nothing has been deleted yet."
                    : "\(Self.items(deleted)) removed from iCloud so far."
                let left = remaining.map { " \(Self.items($0)) left." } ?? ""
                return "\(gone)\(left) \(reason) Your account and workouts are still on this phone. Try again to finish."
            case .otherAccount(let remaining):
                return "\(Self.items(remaining)) in iCloud came from a different iCloud account, and only that account can delete them. Sign in to it in the Settings app, then try again. Your account and workouts are still on this phone."
            case .busy:
                return "Grove is still syncing with iCloud. Wait a moment, then try again. Nothing has been deleted."
            }
        }

        private static func items(_ count: Int) -> String {
            count == 1 ? "1 item" : "\(count) items"
        }
    }

    /// A record found in CloudKit: just its ID and who created it.
    struct StoredRecord: Sendable {
        let id: CKRecord.ID
        /// Nil when CloudKit didn't say; the server still enforces ownership on delete.
        let creator: String?
    }

    /// The CloudKit calls deletion needs, so its failure paths can run against a fake.
    protocol Store: Sendable {
        associatedtype Cursor: Sendable
        func accountStatus() async throws -> CKAccountStatus
        func currentUserRecordName() async throws -> String
        /// Records that exist among `ids`.
        func records(withIDs ids: [CKRecord.ID]) async throws -> [StoredRecord]
        /// One page of the `type` records whose `field` equals `value`.
        func page(type: String, field: String, value: String, after cursor: Cursor?) async throws -> ([StoredRecord], Cursor?)
        /// Deletes each record on its own (not atomically) and returns the ones that failed.
        func delete(_ ids: [CKRecord.ID]) async throws -> [CKRecord.ID: any Error]
        func deletePushSubscriptions() async throws
    }

    /// CloudKit accepts at most 400 records per request; smaller batches move the bar.
    static let batchSize = 100
    private static let maxAttempts = 3
    /// Longest server-requested wait worth sitting through behind a progress sheet.
    private static let maxRetryWait: TimeInterval = 15

    /// Deletes the user's records, throwing `Failure` if any are left.
    /// - Parameter postIDs: posts this device knows about, in case a recent one isn't in
    ///   CloudKit's query index yet.
    static func run<S: Store>(
        store: S,
        appleUserID: String,
        postIDs: [String],
        onProgress: @MainActor (Progress) -> Void
    ) async throws {
        await onProgress(Progress(phase: .finding))

        // Look everything up first. Nothing has been deleted if any of this throws.
        var records: [CKRecord.ID] = []
        var profile: CKRecord.ID?
        var foreignCount = 0
        do {
            switch try await store.accountStatus() {
            case .available: break
            case .noAccount: throw Failure.noAccount
            default: throw Failure.accountUnavailable
            }
            let me = try await retrying { try await store.currentUserRecordName() }
            // Records this account created come back with a placeholder, not its real name.
            func isMine(_ record: StoredRecord) -> Bool {
                guard let creator = record.creator else { return true }
                return creator == CKCurrentUserDefaultName || creator == me
            }

            var seen: Set<CKRecord.ID> = []
            func add(_ found: [StoredRecord], othersMayOwn: Bool = false) {
                for record in found where seen.insert(record.id).inserted {
                    if isMine(record) {
                        records.append(record.id)
                    } else if !othersMayOwn {
                        foreignCount += 1
                    }
                }
            }

            add(try await all(store, "Interaction", "senderID", appleUserID))
            // Either friend may have created the link; the other one's isn't ours to delete.
            add(try await all(store, "FriendLink", "userID1", appleUserID), othersMayOwn: true)
            add(try await all(store, "FriendLink", "userID2", appleUserID), othersMayOwn: true)
            add(try await all(store, "SharedWorkout", "userID", appleUserID))
            for batch in batches(postIDs.map { CKRecord.ID(recordName: $0) }) {
                add(try await retrying { try await store.records(withIDs: batch) })
            }

            let profileID = CKRecord.ID(recordName: appleUserID)
            if let found = try await retrying({ try await store.records(withIDs: [profileID]) }).first {
                if isMine(found) { profile = found.id } else { foreignCount += 1 }
            }
        } catch let failure as Failure {
            throw failure
        } catch {
            throw startFailure(for: error)
        }

        let total = records.count + (profile == nil ? 0 : 1)
        var deleted = 0
        var failed = 0
        var firstError: (any Error)?

        func incomplete(_ error: any Error) -> Failure {
            .incomplete(deleted: deleted, remaining: total - deleted + foreignCount, reason: reason(for: error))
        }

        await onProgress(Progress(phase: .deleting, completed: 0, total: total))
        for batch in batches(records) {
            do {
                let failures = try await deleteBatch(batch, from: store)
                deleted += batch.count - failures.count
                failed += failures.count
                firstError = firstError ?? failures.values.first
            } catch {
                throw incomplete(error)
            }
            await onProgress(Progress(phase: .deleting, completed: deleted, total: total))
        }
        if failed > 0, let firstError { throw incomplete(firstError) }
        if foreignCount > 0 { throw Failure.otherAccount(remaining: foreignCount) }

        await onProgress(Progress(phase: .finishing, completed: deleted, total: total))
        do {
            try await retrying { try await store.deletePushSubscriptions() }
            if let profile, let error = try await deleteBatch([profile], from: store)[profile] {
                throw error
            }
        } catch {
            throw incomplete(error)
        }
    }

    // MARK: - Helpers

    /// Every match, following cursors to the end.
    private static func all<S: Store>(_ store: S, _ type: String, _ field: String, _ value: String) async throws -> [StoredRecord] {
        var found: [StoredRecord] = []
        var cursor: S.Cursor?
        repeat {
            let after = cursor
            let (page, next) = try await retrying {
                try await store.page(type: type, field: field, value: value, after: after)
            }
            found += page
            cursor = next
        } while cursor != nil
        return found
    }

    /// Deletes a batch, splitting it if CloudKit says it's too big. A record that's
    /// already gone counts as deleted.
    private static func deleteBatch<S: Store>(_ ids: [CKRecord.ID], from store: S) async throws -> [CKRecord.ID: any Error] {
        do {
            return try await retrying { try await store.delete(ids) }
                .filter { ($0.value as? CKError)?.code != .unknownItem }
        } catch let error as CKError where error.code == .limitExceeded && ids.count > 1 {
            let half = ids.count / 2
            let first = try await deleteBatch(Array(ids[..<half]), from: store)
            let second = try await deleteBatch(Array(ids[half...]), from: store)
            return first.merging(second) { current, _ in current }
        }
    }

    /// Waits out short "iCloud is busy" answers; anything else is thrown straight away.
    private static func retrying<T>(_ work: () async throws -> T) async throws -> T {
        var attempt = 1
        while true {
            do {
                return try await work()
            } catch let error as CKError where attempt < maxAttempts && isBusy(error) {
                let wait = error.retryAfterSeconds ?? Double(attempt)
                guard wait <= maxRetryWait else { throw error }
                attempt += 1
                try await Task.sleep(for: .seconds(wait))
            }
        }
    }

    private static func isBusy(_ error: CKError) -> Bool {
        [.requestRateLimited, .zoneBusy, .serviceUnavailable].contains(error.code)
    }

    private static func isOffline(_ error: any Error) -> Bool {
        if error is URLError { return true }
        return [.networkUnavailable, .networkFailure].contains((error as? CKError)?.code)
    }

    /// An error from before anything was deleted.
    private static func startFailure(for error: any Error) -> Failure {
        if isOffline(error) { return .offline }
        switch (error as? CKError)?.code {
        case .notAuthenticated: return .noAccount
        case .accountTemporarilyUnavailable: return .accountUnavailable
        default: return .incomplete(deleted: 0, remaining: nil, reason: reason(for: error))
        }
    }

    private static func reason(for error: any Error) -> String {
        if isOffline(error) { return "The connection to iCloud was lost." }
        guard let error = error as? CKError else { return "iCloud reported a problem." }
        if isBusy(error) { return "iCloud is busy right now." }
        switch error.code {
        case .notAuthenticated, .accountTemporarilyUnavailable: return "iCloud signed out on this phone."
        case .permissionFailure: return "iCloud didn't allow it."
        default: return "iCloud reported a problem (code \(error.code.rawValue))."
        }
    }

    private static func batches(_ ids: [CKRecord.ID]) -> [[CKRecord.ID]] {
        stride(from: 0, to: ids.count, by: batchSize).map {
            Array(ids[$0..<min($0 + batchSize, ids.count)])
        }
    }
}

// MARK: - CloudKit

struct CloudKitAccountStore: AccountCloudDeletion.Store {
    let container: CKContainer
    private var database: CKDatabase { container.publicCloudDatabase }

    /// Someone is watching a progress bar, so fail instead of waiting for a connection.
    private static var configuration: CKOperation.Configuration {
        let configuration = CKOperation.Configuration()
        configuration.qualityOfService = .userInitiated
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        return configuration
    }

    func accountStatus() async throws -> CKAccountStatus {
        try await container.accountStatus()
    }

    func currentUserRecordName() async throws -> String {
        try await container.configuredWith(configuration: Self.configuration) { container in
            try await container.userRecordID().recordName
        }
    }

    func records(withIDs ids: [CKRecord.ID]) async throws -> [AccountCloudDeletion.StoredRecord] {
        try await database.configuredWith(configuration: Self.configuration) { database in
            var found: [AccountCloudDeletion.StoredRecord] = []
            for (id, result) in try await database.records(for: ids, desiredKeys: []) {
                do {
                    found.append(.init(id: id, creator: try result.get().creatorUserRecordID?.recordName))
                } catch let error as CKError where error.code == .unknownItem {
                    continue
                }
            }
            return found
        }
    }

    func page(
        type: String, field: String, value: String, after cursor: CKQueryOperation.Cursor?
    ) async throws -> ([AccountCloudDeletion.StoredRecord], CKQueryOperation.Cursor?) {
        try await database.configuredWith(configuration: Self.configuration) { database in
            do {
                let page: (matchResults: [(CKRecord.ID, Result<CKRecord, any Error>)], queryCursor: CKQueryOperation.Cursor?)
                if let cursor {
                    page = try await database.records(continuingMatchFrom: cursor, desiredKeys: [])
                } else {
                    let query = CKQuery(recordType: type, predicate: NSPredicate(format: "%K == %@", field, value))
                    page = try await database.records(matching: query, desiredKeys: [])
                }
                let found = page.matchResults.map { id, result in
                    AccountCloudDeletion.StoredRecord(id: id, creator: (try? result.get())?.creatorUserRecordID?.recordName)
                }
                return (found, page.queryCursor)
            } catch let error as CKError where error.code == .unknownItem {
                // This record type was never saved in this environment.
                return ([], nil)
            }
        }
    }

    func delete(_ ids: [CKRecord.ID]) async throws -> [CKRecord.ID: any Error] {
        try await database.configuredWith(configuration: Self.configuration) { database in
            let (_, results) = try await database.modifyRecords(saving: [], deleting: ids, atomically: false)
            var failures: [CKRecord.ID: any Error] = [:]
            for id in ids {
                switch results[id] {
                case .success: break
                case .failure(let error): failures[id] = error
                case nil: failures[id] = CKError(.internalError)
                }
            }
            return failures
        }
    }

    func deletePushSubscriptions() async throws {
        try await database.configuredWith(configuration: Self.configuration) { database in
            try await CloudKitSubscriptionManager.deleteAll(database: database)
        }
    }
}
