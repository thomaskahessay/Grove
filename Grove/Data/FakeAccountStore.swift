#if DEBUG
import CloudKit
import Foundation

/// An in-memory stand-in for the public database, for checking account deletion without
/// touching real CloudKit data. Launch with `-GroveFakeAccountDeletion <scenario>`.
actor FakeAccountStore: AccountCloudDeletion.Store {
    enum Scenario: String, CaseIterable {
        case success, offline, noAccount
        /// The connection drops partway through, then works on the next try.
        case partial
        /// Some deletes are refused, then work on the next try.
        case rejected
        /// Some of the user's records were saved from another iCloud account.
        case otherAccount
    }

    struct Entry {
        let type: String
        let fields: [String: String]
        let creator: String
    }

    static let shared: FakeAccountStore? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-GroveFakeAccountDeletion") else { return nil }
        let name = arguments.indices.contains(index + 1) ? arguments[index + 1] : ""
        return FakeAccountStore(scenario: Scenario(rawValue: name) ?? .success, delay: .milliseconds(400))
    }()

    private(set) var entries: [CKRecord.ID: Entry] = [:]
    private(set) var hasSubscriptions = true
    private(set) var pagesServed = 0
    private let scenario: Scenario
    private let delay: Duration
    private let pageSize = 40
    private var deleteCalls = 0
    private var didFail = false
    private var userID: String?

    init(scenario: Scenario, delay: Duration = .zero) {
        self.scenario = scenario
        self.delay = delay
    }

    /// Fills the store with a user's records (several pages of posts and reactions) and
    /// with records friends own that must survive.
    func seed(appleUserID me: String) {
        guard userID == nil else { return }
        userID = me
        let mine = CKCurrentUserDefaultName
        func add(_ name: String, _ type: String, _ fields: [String: String], by creator: String) {
            entries[CKRecord.ID(recordName: name)] = Entry(type: type, fields: fields, creator: creator)
        }
        add(me, "UserProfile", ["appleUserID": me], by: mine)
        add("friend", "UserProfile", ["appleUserID": "friend"], by: "_friend")
        for i in 0..<130 { add("post\(i)", "SharedWorkout", ["userID": me], by: mine) }
        for i in 0..<95 { add("sent\(i)", "Interaction", ["senderID": me, "recipientID": "friend"], by: mine) }
        for i in 0..<30 { add("received\(i)", "Interaction", ["senderID": "friend", "recipientID": me], by: "_friend") }
        add("friendPost", "SharedWorkout", ["userID": "friend"], by: "_friend")
        add("linkMine", "FriendLink", ["userID1": "friend", "userID2": me], by: mine)
        add("linkTheirs", "FriendLink", ["userID1": me, "userID2": "zoe"], by: "_zoe")
        if scenario == .otherAccount {
            for i in 0..<3 { add("oldPost\(i)", "SharedWorkout", ["userID": me], by: "_myOldAccount") }
        }
    }

    func accountStatus() async throws -> CKAccountStatus {
        try? await Task.sleep(for: delay)
        return scenario == .noAccount ? .noAccount : .available
    }

    func currentUserRecordName() async throws -> String {
        if scenario == .offline { throw CKError(.networkUnavailable) }
        return "_me"
    }

    func records(withIDs ids: [CKRecord.ID]) async throws -> [AccountCloudDeletion.StoredRecord] {
        ids.compactMap { id in entries[id].map { .init(id: id, creator: $0.creator) } }
    }

    func page(type: String, field: String, value: String, after cursor: Int?) async throws -> ([AccountCloudDeletion.StoredRecord], Int?) {
        pagesServed += 1
        let matches = entries
            .filter { $0.value.type == type && $0.value.fields[field] == value }
            .sorted { $0.key.recordName < $1.key.recordName }
        let start = cursor ?? 0
        let end = min(start + pageSize, matches.count)
        let page = matches[min(start, end)..<end].map {
            AccountCloudDeletion.StoredRecord(id: $0.key, creator: $0.value.creator)
        }
        return (page, end < matches.count ? end : nil)
    }

    func delete(_ ids: [CKRecord.ID]) async throws -> [CKRecord.ID: any Error] {
        try? await Task.sleep(for: delay)
        deleteCalls += 1
        if scenario == .partial, deleteCalls == 2 { throw CKError(.networkFailure) }

        var failures: [CKRecord.ID: any Error] = [:]
        let rejecting = scenario == .rejected && !didFail
        for (index, id) in ids.enumerated() {
            guard let entry = entries[id] else {
                failures[id] = CKError(.unknownItem)
                continue
            }
            // Like the server: only the creator may delete.
            if entry.creator != CKCurrentUserDefaultName || (rejecting && index < 5) {
                failures[id] = CKError(.permissionFailure)
            } else {
                entries[id] = nil
            }
        }
        didFail = didFail || rejecting
        return failures
    }

    func deletePushSubscriptions() async throws {
        hasSubscriptions = false
    }
}
#endif
