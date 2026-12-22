import Foundation
import CloudKit
import SwiftUI
import SwiftData
import Network
import CryptoKit

// MARK: - Value Types

struct CKFriendProfile: Identifiable, Sendable {
    let id: String // appleUserID
    let displayName: String
    let profileImageData: Data?
    let inviteCode: String?
    let workoutCount: Int
    let currentStreak: Int
    let memberSince: Date
    let recordID: CKRecord.ID

    // Program info (nil when friend hasn't shared)
    let splitName: String?
    let daysPerWeek: Int?
    let repRange: String?
    let sessionMinutes: Int?

    var hasProgram: Bool { splitName != nil }

    var initials: String {
        if displayName.isEmpty { return "G" }
        let parts = displayName.split(separator: " ")
        return parts.prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
}

struct SharedExercise: Sendable {
    let name: String
    let setCount: Int
    let summary: String? // e.g. "3×10 @ 135 lbs" when weights are shared
    let isPR: Bool
    /// Set only for a friend's custom exercises.
    var info: SharedExerciseInfo? = nil
}

extension SharedExercise {
    /// Key for the poster's unit in an `exercisesJSON` entry. Posts from before build 16
    /// don't have it, and those builds ignore it.
    static let unitKey = "unit"

    static func unitLabel(for units: UnitSystem?) -> String {
        units == .metric ? "kg" : "lbs"
    }
}

struct SharedWorkoutItem: Identifiable, Sendable, Hashable {
    static func == (lhs: SharedWorkoutItem, rhs: SharedWorkoutItem) -> Bool {
        lhs.id == rhs.id
    }
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    let id: String // CKRecord name
    let userID: String
    let friendName: String
    let friendProfileImageData: Data?
    let workoutName: String
    let templateCategory: String?  // TemplateCategory.rawValue, e.g. "Push", "Pull", "Legs"
    let duration: TimeInterval
    let exerciseCount: Int
    let totalSets: Int
    let completedAt: Date
    let exercisesJSON: String?
    let prCount: Int
    let prExerciseNames: [String]

    var hasPRs: Bool { prCount > 0 }

    var timeAgo: String {
        let interval = Date().timeIntervalSince(completedAt)
        let minutes = Int(interval / 60)
        let hours = Int(interval / 3600)
        let days = Int(interval / 86400)

        if minutes < 1 { return "Just now" }
        if minutes < 60 { return "\(minutes)m ago" }
        if hours < 24 { return "\(hours)h ago" }
        if days == 1 { return "Yesterday" }
        return "\(days)d ago"
    }

    var durationText: String {
        let totalSeconds = Int(duration)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes) min"
    }

    var parsedExercises: [SharedExercise] {
        guard let json = exercisesJSON,
              let data = json.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }

        return array.map { entry in
            let name = entry["name"] as? String ?? "Exercise"
            var setCount = entry["setCount"] as? Int ?? 0
            var summary: String?

            if let sets = entry["sets"] as? [[String: Any]] {
                setCount = sets.count
                // The poster's unit, not the viewer's: weights are never converted.
                let unit = entry[SharedExercise.unitKey] as? String ?? SharedExercise.unitLabel(for: nil)
                summary = buildSetSummary(sets, unit: unit)
            }

            let isPR = entry["isPR"] as? Bool ?? false
            return SharedExercise(name: name, setCount: setCount, summary: summary, isPR: isPR,
                                  info: SharedExerciseInfo(feedEntry: entry, name: name))
        }
    }

    private func buildSetSummary(_ sets: [[String: Any]], unit: String) -> String? {
        guard !sets.isEmpty else { return nil }

        let weights = sets.compactMap { $0["weight"] as? Double }
        let reps = sets.compactMap { $0["reps"] as? Int }

        guard weights.count == sets.count, reps.count == sets.count else { return nil }

        let allSameWeight = Set(weights).count == 1
        let allSameReps = Set(reps).count == 1

        func format(_ weight: Double) -> String {
            weight == floor(weight) ? "\(Int(weight))" : String(format: "%.1f", weight)
        }

        if allSameWeight && allSameReps {
            return "\(sets.count)×\(reps[0]) @ \(format(weights[0])) \(unit)"
        } else if allSameWeight {
            return "\(format(weights[0])) \(unit) · \(reps.map(String.init).joined(separator: ","))"
        } else {
            guard let minW = weights.min(), let maxW = weights.max() else { return nil }
            return "\(sets.count) sets · \(format(minW))-\(format(maxW)) \(unit)"
        }
    }
}

struct FriendProfileData: Sendable {
    let profile: CKFriendProfile
    let recentWorkouts: [SharedWorkoutItem]
    let interactionBreakdown: InteractionBreakdown?
    let recentPRExerciseNames: [String]  // unique exercise names with PRs from recent workouts
    let commonExerciseCount: Int         // exercises in common with viewer
}

// MARK: - CloudKit Social Service

@MainActor
@Observable
class CloudKitSocialService {
    // State
    var friends: [CKFriendProfile] = []
    var friendsLoaded: Bool = false
    var feedItems: [SharedWorkoutItem] = []
    /// Start of the oldest feed window loaded so far. The feed loads in 14-day windows.
    var feedLoadedSince: Date?
    /// Whether any visible post exists before `feedLoadedSince` ("Show older").
    var feedHasOlderPosts = false
    var isLoadingOlderFeed = false
    /// Users whose posts you've hidden. Local to this device; they still see you.
    var hiddenUserIDs: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "grove_hiddenUserIDs") ?? []) {
        didSet { UserDefaults.standard.set(Array(hiddenUserIDs), forKey: "grove_hiddenUserIDs") }
    }
    /// Display names for hidden users, so Settings can list them for unhiding.
    var hiddenUserNames: [String: String] = (UserDefaults.standard.dictionary(forKey: "grove_hiddenUserNames") as? [String: String]) ?? [:] {
        didSet { UserDefaults.standard.set(hiddenUserNames, forKey: "grove_hiddenUserNames") }
    }
    /// True when the grove is everyone with a profile; false when it fell back to friend links.
    var groveIsEveryone = false
    var mySharedWorkouts: [SharedWorkoutItem] = []
    var myInviteCode: String? = UserDefaults.standard.string(forKey: "grove_myInviteCode") {
        didSet { UserDefaults.standard.set(myInviteCode, forKey: "grove_myInviteCode") }
    }
    var isLoading: Bool = false
    var error: String?
    /// True once NWPathMonitor reports no usable network path. Starts optimistic
    /// so the UI does not flash an offline state before the first path update arrives.
    var isOffline: Bool = false {
        didSet {
            // The network came back: retry posts that failed while it was gone.
            if oldValue && !isOffline { postQueue.retryWaiting() }
        }
    }

    // Interaction state
    var interactionsByWorkout: [String: InteractionSummary] = [:]
    var rootConnections: [RootConnection] = []
    var availableSunlightCount: Int = 0
    private var usedSunlightSources: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "grove_usedSunlightSources") ?? []) {
        didSet { UserDefaults.standard.set(Array(usedSunlightSources), forKey: "grove_usedSunlightSources") }
    }

    /// The current user's Apple User ID (for checking if a post is your own)
    var currentUserID: String? { myAppleUserID }

    // Private
    private let container = CKContainer(identifier: "iCloud.icloud.thomaskahessay.Grove")
    private var publicDB: CKDatabase { container.publicCloudDatabase }
    private var myUserRecordID: CKRecord.ID?
    private var myAppleUserID: String?
    private var myDisplayName: String?
    private var myProfileImageData: Data?
    private let pathMonitor = NWPathMonitor()

    private struct PushPreferences {
        let friendActivity: Bool
        let seeds: Bool
        let sunlight: Bool
    }
    private var pushPreferences: PushPreferences?
    private var friendsListIsComplete = false
    private var subscriptionSyncTask: Task<Void, Never>?

    /// True while Delete Account runs. Everything that saves to CloudKit checks it (see
    /// `beginWrite`), so a sync or queued post can't recreate what's being deleted.
    /// Stays true until this phone's data is erased too.
    private(set) var isDeletingAccount = false
    /// The account's iCloud records are gone and this phone's data is next. `ContentView`
    /// swaps the whole app for `AccountErasureView`, because screens still showing a
    /// deleted model crash. Saved, so a launch after being killed here finishes the job.
    private(set) var needsLocalErasure = false {
        didSet { UserDefaults.standard.set(needsLocalErasure, forKey: Self.needsLocalErasureKey) }
    }
    private static let needsLocalErasureKey = "grove_needsLocalErasure"
    private var writesInProgress = 0

    init() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let offline = path.status != .satisfied
            Task { @MainActor in
                self?.isOffline = offline
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "com.grove.networkMonitor"))
        if UserDefaults.standard.bool(forKey: Self.needsLocalErasureKey) {
            isDeletingAccount = true
            needsLocalErasure = true
        }
        postQueue.service = self
    }

    deinit {
        pathMonitor.cancel()
    }

    // Record type constants
    private enum RecordType {
        static let userProfile = "UserProfile"
        static let friendLink = "FriendLink"
        static let sharedWorkout = "SharedWorkout"
        static let interaction = "Interaction"
    }

    // MARK: - iCloud Availability

    /// Debug-only: the service was filled from `SocialPreviewData` (launch argument
    /// `-GrovePreviewSocial`) so the social UI can be checked without iCloud. All
    /// CloudKit fetches become no-ops so the fake data isn't replaced or cleared.
    var isPreviewMode = false

    /// Posts waiting to upload or retry. Owned here so every view that has the social
    /// service can show and retry them.
    let postQueue = PostRetryQueue()

    var iCloudAvailable: Bool {
        isPreviewMode || FileManager.default.ubiquityIdentityToken != nil
    }

    // MARK: - Bootstrap (for background tasks)

    func bootstrapIfNeeded(appleUserID: String) async {
        if isDeletingAccount { return }
        if myAppleUserID == nil {
            myAppleUserID = appleUserID
            myUserRecordID = CKRecord.ID(recordName: appleUserID)
        }
        if friends.isEmpty {
            await fetchFriends()
        }
    }

    /// Full social preload/refresh chain used on launch and for manual retry.
    func refreshAll(user: User) async {
        if isPreviewMode { return }
        await ensureUserProfile(user: user)
        await fetchFriends()
        await fetchFeed()
        await fetchRootConnections()
        await checkAvailableSunlight()
    }

    // MARK: - Account Deletion

    /// Marks a CloudKit save as running; false when the account is being deleted and
    /// nothing new may be saved. Pair with `endWrite()`.
    private func beginWrite() -> Bool {
        guard !isDeletingAccount else { return false }
        writesInProgress += 1
        return true
    }

    private func endWrite() {
        writesInProgress -= 1
    }

    /// Deletes everything of the user's in CloudKit, then hands over to `AccountErasureView`
    /// (through `needsLocalErasure`) for the data on this phone. If CloudKit deletion fails,
    /// throws `AccountCloudDeletion.Failure` and leaves the local account, queued posts and
    /// caches alone.
    func deleteAccount(
        appleUserID: String,
        sharedWorkoutIDs: [UUID],
        onProgress: @MainActor (AccountCloudDeletion.Progress) -> Void
    ) async throws {
        guard !isDeletingAccount else { throw AccountCloudDeletion.Failure.busy }
        isDeletingAccount = true

        onProgress(.init(phase: .finding))
        do {
            try await waitForWrites()
            try await deleteCloudRecords(
                appleUserID: appleUserID,
                postIDs: sharedWorkoutIDs.map(Self.postRecordName(for:)),
                onProgress: onProgress
            )
        } catch {
            isDeletingAccount = false
            // Some posts or alert subscriptions may be gone: show what's left, and let
            // the next sync put the subscriptions back while the account still exists.
            CloudKitSubscriptionManager.forgetSyncState()
            Task {
                await fetchFriends()
                await fetchFeed()
            }
            throw error
        }

        needsLocalErasure = true
    }

    /// Call once this phone's data is erased: clears what's cached about the user and lets
    /// the app run again, back at onboarding.
    func finishAccountDeletion() {
        resetForDeletedAccount()
        needsLocalErasure = false
        isDeletingAccount = false
    }

    /// Lets saves that started before deletion finish, so none lands after it.
    private func waitForWrites() async throws {
        let deadline = Date().addingTimeInterval(15)
        while writesInProgress > 0 {
            guard Date() < deadline else {
                throw isOffline ? AccountCloudDeletion.Failure.offline : .busy
            }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    private func deleteCloudRecords(
        appleUserID: String,
        postIDs: [String],
        onProgress: @MainActor (AccountCloudDeletion.Progress) -> Void
    ) async throws {
        #if DEBUG
        if let fake = FakeAccountStore.shared {
            await fake.seed(appleUserID: appleUserID)
            try await AccountCloudDeletion.run(store: fake, appleUserID: appleUserID, postIDs: postIDs, onProgress: onProgress)
            return
        }
        #endif
        // Preview data has no real account behind it.
        if isPreviewMode { throw AccountCloudDeletion.Failure.accountUnavailable }
        if isOffline { throw AccountCloudDeletion.Failure.offline }
        try await AccountCloudDeletion.run(
            store: CloudKitAccountStore(container: container),
            appleUserID: appleUserID, postIDs: postIDs, onProgress: onProgress
        )
    }

    /// Forgets everything about the deleted user, in memory and in UserDefaults, so a new
    /// account on this phone starts clean.
    private func resetForDeletedAccount() {
        postQueue.clear()
        myAppleUserID = nil
        myUserRecordID = nil
        myDisplayName = nil
        myProfileImageData = nil
        pushPreferences = nil
        friendsListIsComplete = false
        friends = []
        friendsLoaded = false
        groveIsEveryone = false
        feedItems = []
        feedLoadedSince = nil
        feedHasOlderPosts = false
        mySharedWorkouts = []
        myInviteCode = nil
        interactionsByWorkout = [:]
        rootConnections = []
        availableSunlightCount = 0
        usedSunlightSources = []
        hiddenUserIDs = []
        hiddenUserNames = [:]
        error = nil
        UserDefaults.standard.removeObject(forKey: Self.profileImageUploadKey)
        UserDefaults.standard.removeObject(forKey: AchievementService.hasPostedWorkoutKey)
        CloudKitSubscriptionManager.forgetSyncState()
        ProfileImageCache.removeAll()
    }

    // MARK: - User Profile

    func ensureUserProfile(user: User) async {
        guard beginWrite() else { return }
        defer { endWrite() }
        let appleUserID = user.appleUserID
        // Photos saved by older builds were rendered at screen scale (up to 1536px).
        if let data = user.profileImageData, let smaller = ProfilePhoto.downscaledIfOversized(data) {
            user.profileImageData = smaller
        }
        self.myAppleUserID = appleUserID
        self.myDisplayName = user.displayName
        self.myProfileImageData = user.profileImageData
        updatePushPreferences(from: user)

        let recordID = CKRecord.ID(recordName: appleUserID)
        self.myUserRecordID = recordID
        var imageUpload: ProfileImageUpload?

        do {
            let record: CKRecord
            if let existing = try await fetchProfileRecord(recordID) {
                // Read invite code immediately — before save which can fail
                if let code = existing["inviteCode"] as? String, !code.isEmpty {
                    self.myInviteCode = code
                    user.inviteCode = code
                }
                record = existing
            } else {
                record = CKRecord(recordType: RecordType.userProfile, recordID: recordID)
                record["appleUserID"] = appleUserID as CKRecordValue
                record["memberSince"] = user.createdAt as CKRecordValue
            }

            Self.setIfChanged(record, "displayName", user.displayName ?? "Athlete")
            Self.setIfChanged(record, "workoutCount", Int64(Self.completedWorkoutCount(for: user)))
            Self.setIfChanged(record, "currentStreak", Int64(user.currentStreak))
            Self.writeProgramFields(to: record, user: user)
            imageUpload = prepareProfileImage(user.profileImageData, on: record)

            // Skip no-op saves: every save bumps modificationDate, which invalidates
            // friends' cached copy of this profile's photo.
            guard !record.changedKeys().isEmpty else { return }

            let saved = try await saveProfileRecord(record)
            if let marker = imageUpload?.marker(for: saved) {
                UserDefaults.standard.set(marker, forKey: Self.profileImageUploadKey)
            }
        } catch {
            self.error = "Could not sync profile: \(error.localizedDescription)"
        }

        if let tempURL = imageUpload?.tempURL {
            try? FileManager.default.removeItem(at: tempURL)
        }
    }

    // MARK: - Invite Code

    func generateInviteCode(user: User? = nil) async {
        guard beginWrite() else { return }
        defer { endWrite() }
        // Ensure profile exists first if not yet set up
        if myAppleUserID == nil || myUserRecordID == nil, let user {
            await ensureUserProfile(user: user)
        }

        guard let myAppleUserID, let myUserRecordID else {
            self.error = "Not signed in to iCloud"
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            var code: String
            var attempts = 0

            // Generate unique code with collision check (skip if schema not ready)
            repeat {
                code = InviteCodeGenerator.generate()
                do {
                    let pred = NSPredicate(format: "inviteCode == %@", code)
                    let query = CKQuery(recordType: RecordType.userProfile, predicate: pred)
                    let (results, _) = try await publicDB.records(matching: query, resultsLimit: 1)
                    if results.isEmpty { break }
                } catch {
                    // Field doesn't exist yet in schema — no collision possible
                    break
                }
                attempts += 1
            } while attempts < 3

            // Save to user profile — fetch existing or create new
            let record: CKRecord
            if let existing = try await fetchProfileRecord(myUserRecordID) {
                record = existing
            } else {
                record = CKRecord(recordType: RecordType.userProfile, recordID: myUserRecordID)
                record["appleUserID"] = myAppleUserID as CKRecordValue
                record["displayName"] = "Athlete" as CKRecordValue
                record["memberSince"] = Date() as CKRecordValue
                record["workoutCount"] = Int64(0) as CKRecordValue
                record["currentStreak"] = Int64(0) as CKRecordValue
            }
            record["inviteCode"] = code as CKRecordValue
            _ = try await saveProfileRecord(record)

            self.myInviteCode = code
            self.error = nil
        } catch {
            self.error = "Could not generate invite code: \(error.localizedDescription)"
        }
    }

    // MARK: - Friend Lookup & Management

    func lookupInviteCode(_ code: String) async -> CKFriendProfile? {
        let normalized = InviteCodeGenerator.normalize(code)

        do {
            let pred = NSPredicate(format: "inviteCode == %@", normalized)
            let query = CKQuery(recordType: RecordType.userProfile, predicate: pred)
            let (results, _) = try await publicDB.records(matching: query, resultsLimit: 1)

            guard let (_, result) = results.first,
                  let record = try? result.get() else { return nil }

            // Don't let users add themselves
            let foundUserID = record["appleUserID"] as? String ?? ""
            if foundUserID == myAppleUserID { return nil }

            return profileFromRecord(record)
        } catch {
            self.error = "Lookup failed: \(error.localizedDescription)"
            return nil
        }
    }

    func addFriend(theirUserID: String) async -> Bool {
        guard beginWrite() else { return false }
        defer { endWrite() }
        guard let myAppleUserID else { return false }

        // Canonical ordering to prevent duplicates
        let id1 = min(myAppleUserID, theirUserID)
        let id2 = max(myAppleUserID, theirUserID)

        do {
            // Check if already friends
            let pred = NSPredicate(format: "userID1 == %@ AND userID2 == %@", id1, id2)
            let query = CKQuery(recordType: RecordType.friendLink, predicate: pred)
            let (existing, _) = try await publicDB.records(matching: query, resultsLimit: 1)
            if !existing.isEmpty { return true } // Already friends

            // Create link
            let record = CKRecord(recordType: RecordType.friendLink)
            record["userID1"] = id1 as CKRecordValue
            record["userID2"] = id2 as CKRecordValue
            record["createdAt"] = Date() as CKRecordValue
            try await publicDB.save(record)

            // Refresh friends list
            await fetchFriends()
            return true
        } catch {
            self.error = "Could not add friend: \(error.localizedDescription)"
            return false
        }
    }

    func removeFriend(theirUserID: String) async -> Bool {
        guard beginWrite() else { return false }
        defer { endWrite() }
        guard let myAppleUserID else { return false }

        let id1 = min(myAppleUserID, theirUserID)
        let id2 = max(myAppleUserID, theirUserID)

        do {
            let pred = NSPredicate(format: "userID1 == %@ AND userID2 == %@", id1, id2)
            let query = CKQuery(recordType: RecordType.friendLink, predicate: pred)
            let (results, _) = try await publicDB.records(matching: query, resultsLimit: 1)

            if let (recordID, _) = results.first {
                try await publicDB.deleteRecord(withID: recordID)
            }

            // Remove from local state
            friends.removeAll { $0.id == theirUserID }
            feedItems.removeAll { $0.userID == theirUserID }
            Task { await syncPushSubscriptions() }
            return true
        } catch {
            self.error = "Could not remove friend: \(error.localizedDescription)"
            return false
        }
    }

    // MARK: - Fetch Friends

    func fetchFriends() async {
        if isPreviewMode { return }
        guard let myAppleUserID else { return }

        // Any failure means the list may be incomplete, which must not be pushed into the
        // per-friend push subscriptions (it would delete subscriptions for real friends).
        var fetchComplete = true
        // Whether `friendIDs` is the full membership (so missing friends can be dropped).
        var membershipKnown = true
        var friendIDs: Set<String> = []
        var profileRecords: [CKRecord] = []

        if let everyone = try? await fetchAllProfileRecords() {
            // Everyone with a Grove profile is in your grove: no invite codes needed.
            profileRecords = everyone.filter {
                let id = $0.recordID.recordName
                return id != myAppleUserID && !hiddenUserIDs.contains(id)
            }
            friendIDs = Set(profileRecords.map(\.recordID.recordName))
            groveIsEveryone = true
        } else {
            // Fallback: friend links. Used if the all-profiles query fails (offline, or the
            // appleUserID index missing), so the grove is never emptier than it was with
            // invite codes.
            groveIsEveryone = false
            let pred1 = NSPredicate(format: "userID1 == %@", myAppleUserID)
            let pred2 = NSPredicate(format: "userID2 == %@", myAppleUserID)
            let query1 = CKQuery(recordType: RecordType.friendLink, predicate: pred1)
            let query2 = CKQuery(recordType: RecordType.friendLink, predicate: pred2)

            let results1: [(CKRecord.ID, Result<CKRecord, Error>)]
            let results2: [(CKRecord.ID, Result<CKRecord, Error>)]
            do {
                results1 = try await publicDB.records(matching: query1).matchResults
            } catch {
                results1 = []
                fetchComplete = false
                membershipKnown = false
            }
            do {
                results2 = try await publicDB.records(matching: query2).matchResults
            } catch {
                results2 = []
                fetchComplete = false
                membershipKnown = false
            }

            for (_, result) in results1 {
                if let record = try? result.get(), let id = record["userID2"] as? String {
                    friendIDs.insert(id)
                }
            }
            for (_, result) in results2 {
                if let record = try? result.get(), let id = record["userID1"] as? String {
                    friendIDs.insert(id)
                }
            }
            friendIDs.subtract(hiddenUserIDs)

            // Batch fetch friend profiles without photos
            let recordIDs = friendIDs.map { CKRecord.ID(recordName: $0) }
            if !recordIDs.isEmpty {
                do {
                    let results = try await publicDB.records(for: recordIDs, desiredKeys: Self.profileKeysWithoutImage)
                    for recordID in recordIDs {
                        if let record = try? results[recordID]?.get() {
                            profileRecords.append(record)
                        } else {
                            fetchComplete = false
                        }
                    }
                } catch {
                    fetchComplete = false
                }
            }
        }

        let images = await profileImages(for: profileRecords)
        // The account was deleted while this loaded: don't fill the cleared list again.
        guard self.myAppleUserID == myAppleUserID else { return }
        let profiles = profileRecords.map { profileFromRecord($0, imageData: images[$0.recordID.recordName]) }

        // Keep previously loaded friends whose profile couldn't be fetched this time,
        // rather than dropping them (and their avatars) from the UI on a flaky network.
        let fetchedIDs = Set(profiles.map(\.id))
        let retained = friends.filter { friend in
            !fetchedIDs.contains(friend.id)
                && !hiddenUserIDs.contains(friend.id)
                && (!membershipKnown || friendIDs.contains(friend.id))
        }
        self.friends = (profiles + retained).sorted { $0.displayName < $1.displayName }
        self.friendsLoaded = true
        self.error = nil

        friendsListIsComplete = fetchComplete
        if fetchComplete {
            Task { await syncPushSubscriptions() }
        }
    }

    /// Every UserProfile record (without photos), following query cursors to the end.
    /// Filters on `appleUserID`, which every profile sets and which already has a queryable
    /// index in Production. (A match-all predicate would need a new `recordName` index.)
    /// Throws if the query fails; the caller then falls back to friend links.
    private func fetchAllProfileRecords() async throws -> [CKRecord] {
        let predicate = NSPredicate(format: "appleUserID != %@", "")
        let query = CKQuery(recordType: RecordType.userProfile, predicate: predicate)
        var records: [CKRecord] = []
        var (results, cursor) = try await publicDB.records(
            matching: query, desiredKeys: Self.profileKeysWithoutImage, resultsLimit: CKQueryOperation.maximumResults
        )
        records += results.compactMap { try? $0.1.get() }
        while let next = cursor {
            (results, cursor) = try await publicDB.records(
                continuingMatchFrom: next, desiredKeys: Self.profileKeysWithoutImage, resultsLimit: CKQueryOperation.maximumResults
            )
            records += results.compactMap { try? $0.1.get() }
        }
        return records
    }

    // MARK: - Hiding

    /// Hide someone's posts on this device. They stay in CloudKit and still see you.
    func hideUser(_ userID: String, name: String) {
        hiddenUserIDs.insert(userID)
        hiddenUserNames[userID] = name
        friends.removeAll { $0.id == userID }
        feedItems.removeAll { $0.userID == userID }
        Task { await syncPushSubscriptions() }
    }

    func unhideUser(_ userID: String) async {
        hiddenUserIDs.remove(userID)
        hiddenUserNames[userID] = nil
        await fetchFriends()
        await fetchFeed()
    }

    /// Photo data keyed by record name, served from `ProfileImageCache` when the profile
    /// is unchanged and batch-downloaded otherwise. A failed download falls back to
    /// nothing; the next refresh retries since the cache wasn't updated.
    private func profileImages(for records: [CKRecord]) async -> [String: Data] {
        var images: [String: Data] = [:]
        var missing: [CKRecord.ID: Date] = [:]

        for record in records {
            let id = record.recordID.recordName
            guard let modified = record.modificationDate else { continue }
            if let cached = ProfileImageCache.image(for: id, modifiedAt: modified) {
                images[id] = cached
            } else {
                missing[record.recordID] = modified
            }
        }

        guard !missing.isEmpty,
              let results = try? await publicDB.records(for: Array(missing.keys), desiredKeys: ["profileImage"]) else {
            return images
        }

        for (recordID, modified) in missing {
            guard let record = try? results[recordID]?.get() else { continue }
            var data: Data?
            if let asset = record["profileImage"] as? CKAsset, let url = asset.fileURL {
                data = try? Data(contentsOf: url)
            }
            ProfileImageCache.store(data, for: recordID.recordName, modifiedAt: modified)
            images[recordID.recordName] = data
        }
        return images
    }

    // MARK: - Push Subscriptions

    /// Updates the notification toggles that decide which push subscriptions exist, then
    /// syncs. Call after changing `notifyFriendActivity`, `notifySeedReceived`
    /// or `notifySunlightReceived`.
    func updatePushPreferences(from user: User) {
        pushPreferences = PushPreferences(
            friendActivity: user.notifyFriendActivity,
            seeds: user.notifySeedReceived,
            sunlight: user.notifySunlightReceived
        )
        Task { await syncPushSubscriptions() }
    }

    /// Reconciles server-side push subscriptions with the current friends list and
    /// toggles. Waits until both are known — preferences come from the foreground `User`
    /// and the friends list must have loaded completely — so a background push launch
    /// or a failed fetch never deletes subscriptions for real friends. Serialized so
    /// overlapping callers don't race each other's diffs.
    private func syncPushSubscriptions(force: Bool = false) async {
        let previous = subscriptionSyncTask
        let task = Task {
            await previous?.value
            guard beginWrite() else { return }
            defer { endWrite() }
            guard let configuration = subscriptionConfiguration() else { return }
            await CloudKitSubscriptionManager.sync(configuration, database: publicDB, force: force)
        }
        subscriptionSyncTask = task
        await task.value
    }

    /// The desired subscription set, or nil until the user, toggles and a complete
    /// friends list are all known.
    private func subscriptionConfiguration() -> CloudKitSubscriptionManager.Configuration? {
        guard let myAppleUserID, let pushPreferences, friendsListIsComplete else { return nil }
        return CloudKitSubscriptionManager.Configuration(
            myAppleUserID: myAppleUserID,
            friends: friends.map { .init(id: $0.id, name: $0.displayName) },
            friendActivityEnabled: pushPreferences.friendActivity,
            seedsEnabled: pushPreferences.seeds,
            sunlightEnabled: pushPreferences.sunlight
        )
    }

    // MARK: - Push Diagnostics

    struct PushDiagnostics: Sendable {
        enum Subscriptions: Sendable {
            case friendActivityOff
            /// Can't be checked yet; the message says why.
            case notReady(String)
            case checked(active: Int, expected: Int, missingNames: [String], selfTestActive: Bool)
            case failed(String)
        }

        let isDevelopmentBuild: Bool
        let iCloudStatus: String
        let iCloudReady: Bool
        let isRegisteredForPush: Bool
        let subscriptions: Subscriptions
        let lastSyncError: String?
    }

    /// Re-syncs the push subscriptions (bypassing the 24h cache) and reports what the
    /// server actually has, so a missing friend workout alert can be traced to a cause.
    func pushDiagnostics() async -> PushDiagnostics {
        #if DEBUG
        let isDevelopmentBuild = true
        #else
        let isDevelopmentBuild = false
        #endif

        let iCloudStatus: String
        let iCloudReady: Bool
        do {
            switch try await container.accountStatus() {
            case .available: (iCloudStatus, iCloudReady) = ("Signed in", true)
            case .noAccount: (iCloudStatus, iCloudReady) = ("Not signed in", false)
            case .restricted: (iCloudStatus, iCloudReady) = ("Restricted", false)
            case .temporarilyUnavailable: (iCloudStatus, iCloudReady) = ("Temporarily unavailable", false)
            case .couldNotDetermine: (iCloudStatus, iCloudReady) = ("Unknown", false)
            @unknown default: (iCloudStatus, iCloudReady) = ("Unknown", false)
            }
        } catch {
            (iCloudStatus, iCloudReady) = (CloudKitSubscriptionManager.describe(error), false)
        }

        let subscriptions: PushDiagnostics.Subscriptions
        if isPreviewMode {
            subscriptions = .notReady("Preview data, no iCloud")
        } else if myAppleUserID == nil {
            subscriptions = .notReady("Your Grove profile hasn't synced yet")
        } else if pushPreferences?.friendActivity == false {
            subscriptions = .friendActivityOff
        } else {
            if !friendsListIsComplete { await fetchFriends() }
            await syncPushSubscriptions(force: true)
            if let configuration = subscriptionConfiguration() {
                do {
                    let status = try await CloudKitSubscriptionManager.serverStatus(for: configuration, database: publicDB)
                    let missing = friends
                        .filter { status.expectedFriendIDs.contains($0.id) && !status.activeFriendIDs.contains($0.id) }
                        .map(\.displayName)
                    subscriptions = .checked(
                        active: status.activeFriendIDs.count,
                        expected: status.expectedFriendIDs.count,
                        missingNames: missing,
                        selfTestActive: status.selfTestActive
                    )
                } catch {
                    subscriptions = .failed(CloudKitSubscriptionManager.describe(error))
                }
            } else {
                subscriptions = .notReady("Your friends list couldn't load completely")
            }
        }

        return PushDiagnostics(
            isDevelopmentBuild: isDevelopmentBuild,
            iCloudStatus: iCloudStatus,
            iCloudReady: iCloudReady,
            isRegisteredForPush: UIApplication.shared.isRegisteredForRemoteNotifications,
            subscriptions: subscriptions,
            lastSyncError: CloudKitSubscriptionManager.lastSyncError?.message
        )
    }

    /// Saves a test record that the recipient's self-test subscription turns into a visible
    /// push, through the same CloudKit → APNs path as friend workout alerts. The record is
    /// deleted a minute later (readers ignore its type meanwhile). Returns an error message,
    /// or nil once iCloud accepted the record.
    func sendTestPush(to recipientID: String) async -> String? {
        guard beginWrite() else { return "Your account is being deleted" }
        defer { endWrite() }
        guard let myAppleUserID else { return "Your Grove profile hasn't synced yet" }

        let record = CKRecord(recordType: RecordType.interaction)
        record["type"] = CloudKitSubscriptionManager.testInteractionType as CKRecordValue
        record["senderID"] = myAppleUserID as CKRecordValue
        record["recipientID"] = recipientID as CKRecordValue
        record["message"] = (myDisplayName ?? "Someone") as CKRecordValue
        record["createdAt"] = Date() as CKRecordValue

        do {
            let saved = try await publicDB.save(record)
            let database = publicDB
            Task {
                try? await Task.sleep(for: .seconds(60))
                _ = try? await database.deleteRecord(withID: saved.recordID)
            }
            return nil
        } catch {
            return CloudKitSubscriptionManager.describe(error)
        }
    }

    // MARK: - Social Feed

    /// The feed loads in windows of this many days, so "everything from the last 2 weeks"
    /// is literally true rather than depending on how many people posted.
    static let feedWindowDays = 14

    /// Reloads the newest window (the last 14 days, from the start of that day).
    func fetchFeed() async {
        if isPreviewMode { return }
        guard myAppleUserID != nil else {
            feedItems = []
            return
        }

        // Allow feed to load even with no friends (user can still see own posts)
        isLoading = true
        defer { isLoading = false }

        let since = Calendar.current.date(
            byAdding: .day, value: -Self.feedWindowDays, to: Calendar.current.startOfDay(for: Date())
        ) ?? Date()

        // May fail if SharedWorkout record type doesn't exist yet, on a flaky network, or
        // when a pull-to-refresh is cancelled. Keep what's already on screen instead of
        // blanking the feed; the next refresh will try again.
        let items: [SharedWorkoutItem]
        do {
            items = try await fetchFeedItems(from: since, to: nil)
        } catch {
            // Offline already has its own state; don't add a banner on every app open.
            if !feedItems.isEmpty && !isOffline && !(error is CancellationError) && (error as? CKError)?.code != .operationCancelled {
                self.error = "Could not refresh feed: \(error.localizedDescription)"
            }
            return
        }

        // The account was deleted while this loaded.
        guard myAppleUserID != nil else { return }
        self.feedItems = items
        self.feedLoadedSince = since
        self.error = nil
        self.feedHasOlderPosts = await hasFeedPosts(before: since)

        // Batch fetch interactions for the loaded feed
        await fetchInteractionsForFeed()
    }

    /// Loads the 14-day window before the oldest one loaded ("Show older").
    func loadOlderFeed() async {
        guard !isPreviewMode, let loadedSince = feedLoadedSince, !isLoadingOlderFeed else { return }
        isLoadingOlderFeed = true
        defer { isLoadingOlderFeed = false }

        let from = Calendar.current.date(byAdding: .day, value: -Self.feedWindowDays, to: loadedSince) ?? loadedSince
        guard let older = try? await fetchFeedItems(from: from, to: loadedSince) else {
            self.error = "Could not load older posts. Try again."
            return
        }
        let known = Set(feedItems.map(\.id))
        feedItems += older.filter { !known.contains($0.id) }
        feedLoadedSince = from
        feedHasOlderPosts = await hasFeedPosts(before: from)
        await fetchInteractions(for: older.map(\.id))
    }

    /// Posts from you and your grove with `from <= completedAt < to`, newest first,
    /// following query cursors so a busy window is never cut short.
    private func fetchFeedItems(from: Date, to: Date?) async throws -> [SharedWorkoutItem] {
        guard let myAppleUserID else { return [] }
        let query = CKQuery(recordType: RecordType.sharedWorkout, predicate: feedPredicate(from: from, to: to))
        query.sortDescriptors = [NSSortDescriptor(key: "completedAt", ascending: false)]

        var records: [CKRecord] = []
        var (results, cursor) = try await publicDB.records(matching: query, resultsLimit: CKQueryOperation.maximumResults)
        records += results.compactMap { try? $0.1.get() }
        while let next = cursor {
            (results, cursor) = try await publicDB.records(continuingMatchFrom: next, resultsLimit: CKQueryOperation.maximumResults)
            records += results.compactMap { try? $0.1.get() }
        }

        let friendLookup = Dictionary(uniqueKeysWithValues: friends.map { ($0.id, $0) })
        return records.map { record in
            let userID = record["userID"] as? String ?? ""
            let isOwnPost = userID == myAppleUserID
            let friend = friendLookup[userID]
            return SharedWorkoutItem(
                id: record.recordID.recordName,
                userID: userID,
                friendName: isOwnPost ? "You" : (friend?.displayName ?? "Friend"),
                friendProfileImageData: isOwnPost ? myProfileImageData : friend?.profileImageData,
                workoutName: record["workoutName"] as? String ?? "Workout",
                templateCategory: record["templateCategory"] as? String,
                duration: record["duration"] as? TimeInterval ?? 0,
                exerciseCount: Int(record["exerciseCount"] as? Int64 ?? 0),
                totalSets: Int(record["totalSets"] as? Int64 ?? 0),
                completedAt: record["completedAt"] as? Date ?? Date(),
                exercisesJSON: record["exercisesJSON"] as? String,
                prCount: Int(record["prCount"] as? Int64 ?? 0),
                prExerciseNames: Self.parsePRExerciseNames(record["prExerciseNamesJSON"] as? String)
            )
        }
    }

    /// Whether any post from you or your grove exists before `date`.
    private func hasFeedPosts(before date: Date) async -> Bool {
        guard let myAppleUserID else { return false }
        let ids = friends.map(\.id) + [myAppleUserID]
        let pred = NSPredicate(format: "userID IN %@ AND completedAt < %@", ids, date as NSDate)
        let query = CKQuery(recordType: RecordType.sharedWorkout, predicate: pred)
        guard let (results, _) = try? await publicDB.records(matching: query, desiredKeys: [], resultsLimit: 1) else {
            return false
        }
        return !results.isEmpty
    }

    private func feedPredicate(from: Date, to: Date?) -> NSPredicate {
        let ids = friends.map(\.id) + [myAppleUserID].compactMap { $0 }
        if let to {
            return NSPredicate(format: "userID IN %@ AND completedAt >= %@ AND completedAt < %@", ids, from as NSDate, to as NSDate)
        }
        return NSPredicate(format: "userID IN %@ AND completedAt >= %@", ids, from as NSDate)
    }

    /// Fetch the current user's own shared workouts, newest first. The profile shows a few;
    /// its "See all" page asks for many more.
    func fetchMySharedWorkouts(limit: Int = 20) async {
        guard let myAppleUserID else { return }

        let pred = NSPredicate(format: "userID == %@", myAppleUserID)
        let query = CKQuery(recordType: RecordType.sharedWorkout, predicate: pred)
        query.sortDescriptors = [NSSortDescriptor(key: "completedAt", ascending: false)]

        guard let (results, _) = try? await publicDB.records(matching: query, resultsLimit: limit) else {
            mySharedWorkouts = []
            return
        }

        var items: [SharedWorkoutItem] = []
        for (_, result) in results {
            if let record = try? result.get() {
                items.append(SharedWorkoutItem(
                    id: record.recordID.recordName,
                    userID: myAppleUserID,
                    friendName: "You",
                    friendProfileImageData: nil,
                    workoutName: record["workoutName"] as? String ?? "Workout",
                    templateCategory: record["templateCategory"] as? String,
                    duration: record["duration"] as? TimeInterval ?? 0,
                    exerciseCount: Int(record["exerciseCount"] as? Int64 ?? 0),
                    totalSets: Int(record["totalSets"] as? Int64 ?? 0),
                    completedAt: record["completedAt"] as? Date ?? Date(),
                    exercisesJSON: record["exercisesJSON"] as? String,
                    prCount: Int(record["prCount"] as? Int64 ?? 0),
                    prExerciseNames: Self.parsePRExerciseNames(record["prExerciseNamesJSON"] as? String)
                ))
            }
        }

        // Posts from before this flag existed still count for Socializer.
        if !items.isEmpty { UserDefaults.standard.set(true, forKey: AchievementService.hasPostedWorkoutKey) }
        mySharedWorkouts = items

        // Fetch interactions for these workouts too
        let workoutIDs = items.map { $0.id }
        guard !workoutIDs.isEmpty else { return }

        let interPred = NSPredicate(format: "workoutRecordName IN %@", workoutIDs)
        let interQuery = CKQuery(recordType: RecordType.interaction, predicate: interPred)
        guard let (interResults, _) = try? await publicDB.records(matching: interQuery, resultsLimit: 200) else { return }

        // Build fresh summaries to avoid duplicating counts on repeated calls
        var freshSummaries: [String: InteractionSummary] = [:]
        for id in workoutIDs {
            freshSummaries[id] = .empty(for: id)
        }

        // Interaction records don't carry sender names or photos — resolve from friends.
        let friendLookup = Dictionary(uniqueKeysWithValues: friends.map { ($0.id, $0) })

        for (_, interResult) in interResults {
            guard let record = try? interResult.get() else { continue }
            let workoutRecordName = record["workoutRecordName"] as? String ?? ""
            let type = record["type"] as? String ?? ""
            let senderID = record["senderID"] as? String ?? ""
            let senderName = senderID == myAppleUserID ? "You" : (friendLookup[senderID]?.displayName ?? "Friend")
            let senderImage = senderID == myAppleUserID ? myProfileImageData : friendLookup[senderID]?.profileImageData
            let createdAt = record["createdAt"] as? Date

            guard var summary = freshSummaries[workoutRecordName] else { continue }

            switch type {
            case "water":
                summary.waterCount += 1
                summary.waterers.append(InteractorInfo(userID: senderID, displayName: senderName, profileImageData: senderImage))
                if senderID == myAppleUserID { summary.iWatered = true }
                if let createdAt, createdAt > (summary.latestWaterDate ?? .distantPast) {
                    summary.latestWaterDate = createdAt
                }
            case "sunlight":
                summary.sunlightCount += 1
                summary.sunlighters.append(SunlightInfo(senderID: senderID, senderName: senderName, senderProfileImageData: senderImage, earnedFromWorkoutName: nil))
                if senderID == myAppleUserID { summary.iSunlit = true }
                if let createdAt, createdAt > (summary.latestSunlightDate ?? .distantPast) {
                    summary.latestSunlightDate = createdAt
                }
            case "seed":
                let message = record["message"] as? String ?? ""
                let isCustom = (record["isCustomMessage"] as? Int64 ?? 0) == 1
                summary.seeds.append(SeedMessage(
                    id: record.recordID.recordName,
                    senderID: senderID,
                    senderName: senderName,
                    senderProfileImageData: senderImage,
                    message: message,
                    isCustom: isCustom,
                    createdAt: createdAt ?? Date()
                ))
            default: break
            }

            freshSummaries[workoutRecordName] = summary
        }

        // Replace (not merge) entries for these workouts
        for (key, summary) in freshSummaries {
            interactionsByWorkout[key] = summary
        }
    }

    // MARK: - Share Workout

    /// The post's record name for a workout. Deterministic, so a retry that races a slow
    /// success (or follows a lost response) can't create a second post: CloudKit refuses
    /// to create a record whose ID already exists.
    nonisolated static func postRecordName(for workoutID: UUID) -> String {
        "post-\(workoutID.uuidString)"
    }

    enum PostUploadResult: Sendable {
        case posted(recordName: String)
        case failed(PostUploadFailure)
    }

    struct PostUploadFailure: Error, Sendable {
        let message: String
        /// Worth retrying on its own (network, iCloud busy, not signed in yet).
        let isTransient: Bool
        /// CloudKit's requested wait, when it gave one.
        let retryAfter: TimeInterval?
    }

    /// Uploads the workout to the feed. Use `postQueue.post(...)`, which retries failures;
    /// this is its single attempt.
    func uploadPost(_ workout: Workout, prExerciseNames: Set<String>) async -> PostUploadResult {
        guard beginWrite() else {
            return .failed(PostUploadFailure(message: "Your account is being deleted.", isTransient: true, retryAfter: nil))
        }
        defer { endWrite() }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-GroveFakePostSuccess") {
            return .posted(recordName: Self.postRecordName(for: workout.id))
        }
        #endif
        guard let myAppleUserID else {
            return .failed(PostUploadFailure(message: "Grove hasn't connected to iCloud yet.", isTransient: true, retryAfter: nil))
        }
        let recordID = CKRecord.ID(recordName: Self.postRecordName(for: workout.id))

        do {
            #if DEBUG
            try PostRetryQueue.debugFailureIfRequested()
            #endif
            let record = CKRecord(recordType: RecordType.sharedWorkout, recordID: recordID)
            record["userID"] = myAppleUserID as CKRecordValue
            record["workoutName"] = (workout.shareWorkoutName ? workout.name : "Workout") as CKRecordValue
            record["duration"] = (workout.shareDuration ? workout.duration : 0) as CKRecordValue
            record["exerciseCount"] = Int64(workout.shareExercises ? workout.completedExerciseCount : 0) as CKRecordValue
            record["totalSets"] = Int64(workout.exercises.reduce(0) { $0 + $1.sets.filter { $0.isCompleted }.count }) as CKRecordValue
            record["completedAt"] = (workout.completedAt ?? Date()) as CKRecordValue
            record["shareExercises"] = Int64(workout.shareExercises ? 1 : 0) as CKRecordValue
            record["shareWeights"] = Int64(workout.shareWeights ? 1 : 0) as CKRecordValue
            if let category = workout.templateUsed?.category.rawValue {
                record["templateCategory"] = category as CKRecordValue
            }

            // PR data
            let sharePRs = workout.sharePRs && !prExerciseNames.isEmpty
            record["prCount"] = Int64(sharePRs ? prExerciseNames.count : 0) as CKRecordValue
            if sharePRs {
                let namesArray = Array(prExerciseNames)
                if let jsonData = try? JSONSerialization.data(withJSONObject: namesArray),
                   let jsonString = String(data: jsonData, encoding: .utf8) {
                    record["prExerciseNamesJSON"] = jsonString as CKRecordValue
                }
            }

            // Build exercises JSON if sharing exercises
            if workout.shareExercises {
                let exerciseData = workout.exercises
                    .filter { $0.status == .completed }
                    .map { log -> [String: Any] in
                        var entry: [String: Any] = ["name": log.exercise?.name ?? "Exercise"]
                        // Lets friends import a custom exercise with the right muscles.
                        if let info = log.exercise.flatMap(SharedExerciseInfo.init(custom:)) {
                            entry.merge(info.feedEntry) { current, _ in current }
                        }
                        if workout.shareWeights {
                            entry["sets"] = log.sets.map { ["weight": $0.weight as Any, "reps": $0.reps as Any] }
                            entry[SharedExercise.unitKey] = SharedExercise.unitLabel(for: workout.user?.preferredUnits)
                        } else {
                            entry["setCount"] = log.sets.count
                        }
                        if sharePRs {
                            entry["isPR"] = prExerciseNames.contains(log.exercise?.name ?? "")
                        }
                        return entry
                    }
                if let jsonData = try? JSONSerialization.data(withJSONObject: exerciseData),
                   let jsonString = String(data: jsonData, encoding: .utf8) {
                    record["exercisesJSON"] = jsonString as CKRecordValue
                }
            }

            let saved = try await publicDB.save(record)
            // Socializer counts real posts, not the pre-upload `isShared` flag.
            UserDefaults.standard.set(true, forKey: AchievementService.hasPostedWorkoutKey)
            return .posted(recordName: saved.recordID.recordName)
        } catch let ckError as CKError where ckError.code == .serverRecordChanged {
            // The post already exists: an earlier attempt succeeded after all.
            UserDefaults.standard.set(true, forKey: AchievementService.hasPostedWorkoutKey)
            return .posted(recordName: recordID.recordName)
        } catch {
            return .failed(Self.uploadFailure(for: error))
        }
    }

    private static func uploadFailure(for error: Error) -> PostUploadFailure {
        guard let ckError = error as? CKError else {
            // URL/network errors and anything unexpected: worth another try.
            return PostUploadFailure(message: error.localizedDescription, isTransient: true, retryAfter: nil)
        }
        let transient: Bool
        switch ckError.code {
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited,
             .zoneBusy, .serverResponseLost, .notAuthenticated, .accountTemporarilyUnavailable,
             .operationCancelled, .internalError:
            transient = true
        default:
            transient = false
        }
        let message: String
        if ckError.code == .notAuthenticated {
            message = "Sign in to iCloud on this phone to post."
        } else {
            let detail = CloudKitSubscriptionManager.describe(ckError)
            let capitalized = detail.hasPrefix("iCloud") ? detail : detail.prefix(1).uppercased() + String(detail.dropFirst())
            message = capitalized.hasSuffix(".") || capitalized.hasSuffix(")") ? capitalized : capitalized + "."
        }
        return PostUploadFailure(message: message, isTransient: transient, retryAfter: ckError.retryAfterSeconds)
    }

    /// One post per friend to offer sunlight on: each friend's most recent post, friends who
    /// trained today first, then everyone else by recency. Own posts are excluded; friends
    /// with no posts in the loaded feed can't receive sunlight (it attaches to a post).
    var sunlightCandidates: [SharedWorkoutItem] {
        var latestByFriend: [String: SharedWorkoutItem] = [:]
        for item in feedItems where item.userID != myAppleUserID {
            if let existing = latestByFriend[item.userID], existing.completedAt >= item.completedAt { continue }
            latestByFriend[item.userID] = item
        }
        return latestByFriend.values.sorted { $0.completedAt > $1.completedAt }
    }

    // MARK: - Update Stats

    func updateMyStats(user: User) async {
        guard beginWrite() else { return }
        defer { endWrite() }
        guard let myUserRecordID else { return }

        // Keep cached profile data fresh
        self.myDisplayName = user.displayName
        self.myProfileImageData = user.profileImageData

        do {
            guard let record = try await fetchProfileRecord(myUserRecordID) else { return }
            Self.setIfChanged(record, "workoutCount", Int64(Self.completedWorkoutCount(for: user)))
            Self.setIfChanged(record, "currentStreak", Int64(user.currentStreak))
            Self.setIfChanged(record, "displayName", user.displayName ?? "Athlete")
            guard !record.changedKeys().isEmpty else { return }
            _ = try await saveProfileRecord(record)
        } catch {
            // Non-critical — stats will sync on next profile ensure
        }
    }

    // MARK: - Friend Profile

    func fetchFriendProfile(userID: String) async -> FriendProfileData? {
        do {
            // Fetch profile
            let recordID = CKRecord.ID(recordName: userID)
            let profileRecord = try await publicDB.record(for: recordID)
            let profile = profileFromRecord(profileRecord)

            // Fetch their shared workouts
            let pred = NSPredicate(format: "userID == %@", userID)
            let query = CKQuery(recordType: RecordType.sharedWorkout, predicate: pred)
            query.sortDescriptors = [NSSortDescriptor(key: "completedAt", ascending: false)]

            let (results, _) = try await publicDB.records(matching: query, resultsLimit: 20)

            var workouts: [SharedWorkoutItem] = []
            for (_, result) in results {
                if let record = try? result.get() {
                    workouts.append(SharedWorkoutItem(
                        id: record.recordID.recordName,
                        userID: userID,
                        friendName: profile.displayName,
                        friendProfileImageData: profile.profileImageData,
                        workoutName: record["workoutName"] as? String ?? "Workout",
                        templateCategory: record["templateCategory"] as? String,
                        duration: record["duration"] as? TimeInterval ?? 0,
                        exerciseCount: Int(record["exerciseCount"] as? Int64 ?? 0),
                        totalSets: Int(record["totalSets"] as? Int64 ?? 0),
                        completedAt: record["completedAt"] as? Date ?? Date(),
                        exercisesJSON: record["exercisesJSON"] as? String,
                        prCount: Int(record["prCount"] as? Int64 ?? 0),
                        prExerciseNames: Self.parsePRExerciseNames(record["prExerciseNamesJSON"] as? String)
                    ))
                }
            }

            // Fetch interaction breakdown with this friend
            let breakdown = await fetchInteractionBreakdown(with: userID)

            // Collect unique PR exercise names from their recent workouts
            var prNames: [String] = []
            var seenPR: Set<String> = []
            for workout in workouts {
                for name in workout.prExerciseNames where seenPR.insert(name).inserted {
                    prNames.append(name)
                }
            }

            // Ensure viewer's shared workouts are loaded for common exercise comparison
            if mySharedWorkouts.isEmpty {
                await fetchMySharedWorkouts()
            }

            // Compute common exercises between viewer's and friend's shared workouts
            let friendExerciseNames = Self.extractExerciseNames(from: workouts)
            let myExerciseNames = Self.extractExerciseNames(from: mySharedWorkouts)
            let commonCount = friendExerciseNames.intersection(myExerciseNames).count

            return FriendProfileData(
                profile: profile,
                recentWorkouts: workouts,
                interactionBreakdown: breakdown,
                recentPRExerciseNames: prNames,
                commonExerciseCount: commonCount
            )
        } catch {
            self.error = "Could not load profile: \(error.localizedDescription)"
            return nil
        }
    }

    private static func extractExerciseNames(from workouts: [SharedWorkoutItem]) -> Set<String> {
        var names: Set<String> = []
        for workout in workouts {
            for exercise in workout.parsedExercises {
                names.insert(exercise.name)
            }
        }
        return names
    }

    // MARK: - Interactions

    /// Batch fetch all interactions for currently visible feed items
    func fetchInteractionsForFeed() async {
        if isPreviewMode { return }
        guard let myAppleUserID else { return }
        let workoutIDs = feedItems.map { $0.id }
        guard !workoutIDs.isEmpty else { return }

        let pred = NSPredicate(format: "workoutRecordName IN %@", workoutIDs)
        let query = CKQuery(recordType: RecordType.interaction, predicate: pred)

        guard let (results, _) = try? await publicDB.records(matching: query, resultsLimit: 500) else { return }

        // Build friend lookup for names/images
        let friendLookup = Dictionary(uniqueKeysWithValues: friends.map { ($0.id, $0) })

        // Group interactions by workout
        var grouped: [String: InteractionSummary] = [:]
        for workoutID in workoutIDs {
            grouped[workoutID] = .empty(for: workoutID)
        }

        for (_, result) in results {
            guard let record = try? result.get() else { continue }
            let workoutID = record["workoutRecordName"] as? String ?? ""
            let typeStr = record["type"] as? String ?? ""
            let senderID = record["senderID"] as? String ?? ""
            let createdAt = record["createdAt"] as? Date ?? Date()

            guard var summary = grouped[workoutID] else { continue }

            let senderName = senderID == myAppleUserID ? "You" : (friendLookup[senderID]?.displayName ?? "Friend")
            let senderImage = senderID == myAppleUserID ? myProfileImageData : friendLookup[senderID]?.profileImageData

            switch typeStr {
            case "water":
                summary.waterCount += 1
                summary.waterers.append(InteractorInfo(userID: senderID, displayName: senderName, profileImageData: senderImage))
                if senderID == myAppleUserID { summary.iWatered = true }
                if createdAt > (summary.latestWaterDate ?? .distantPast) {
                    summary.latestWaterDate = createdAt
                }

            case "sunlight":
                summary.sunlightCount += 1
                summary.sunlighters.append(SunlightInfo(
                    senderID: senderID,
                    senderName: senderName,
                    senderProfileImageData: senderImage,
                    earnedFromWorkoutName: nil
                ))
                if senderID == myAppleUserID { summary.iSunlit = true }
                if createdAt > (summary.latestSunlightDate ?? .distantPast) {
                    summary.latestSunlightDate = createdAt
                }

            case "seed":
                let message = record["message"] as? String ?? ""
                let isCustom = (record["isCustomMessage"] as? Int64 ?? 0) == 1
                summary.seeds.append(SeedMessage(
                    id: record.recordID.recordName,
                    senderID: senderID,
                    senderName: senderName,
                    senderProfileImageData: senderImage,
                    message: message,
                    isCustom: isCustom,
                    createdAt: createdAt
                ))

            default:
                break
            }

            grouped[workoutID] = summary
        }

        // Sort seeds by date
        for (key, var summary) in grouped {
            summary.seeds.sort { $0.createdAt < $1.createdAt }
            grouped[key] = summary
        }

        self.interactionsByWorkout = grouped
    }

    /// Batch fetch interactions for specific workout IDs and merge into interactionsByWorkout
    func fetchInteractions(for workoutIDs: [String]) async {
        guard let myAppleUserID, !workoutIDs.isEmpty else { return }

        let pred = NSPredicate(format: "workoutRecordName IN %@", workoutIDs)
        let query = CKQuery(recordType: RecordType.interaction, predicate: pred)

        guard let (results, _) = try? await publicDB.records(matching: query, resultsLimit: 500) else { return }

        let friendLookup = Dictionary(uniqueKeysWithValues: friends.map { ($0.id, $0) })

        var grouped: [String: InteractionSummary] = [:]
        for workoutID in workoutIDs {
            grouped[workoutID] = .empty(for: workoutID)
        }

        for (_, result) in results {
            guard let record = try? result.get() else { continue }
            let workoutID = record["workoutRecordName"] as? String ?? ""
            let typeStr = record["type"] as? String ?? ""
            let senderID = record["senderID"] as? String ?? ""
            let createdAt = record["createdAt"] as? Date ?? Date()

            guard var summary = grouped[workoutID] else { continue }

            let senderName = senderID == myAppleUserID ? "You" : (friendLookup[senderID]?.displayName ?? "Friend")
            let senderImage = senderID == myAppleUserID ? myProfileImageData : friendLookup[senderID]?.profileImageData

            switch typeStr {
            case "water":
                summary.waterCount += 1
                summary.waterers.append(InteractorInfo(userID: senderID, displayName: senderName, profileImageData: senderImage))
                if senderID == myAppleUserID { summary.iWatered = true }
                if createdAt > (summary.latestWaterDate ?? .distantPast) {
                    summary.latestWaterDate = createdAt
                }
            case "sunlight":
                summary.sunlightCount += 1
                summary.sunlighters.append(SunlightInfo(
                    senderID: senderID,
                    senderName: senderName,
                    senderProfileImageData: senderImage,
                    earnedFromWorkoutName: nil
                ))
                if senderID == myAppleUserID { summary.iSunlit = true }
                if createdAt > (summary.latestSunlightDate ?? .distantPast) {
                    summary.latestSunlightDate = createdAt
                }
            case "seed":
                let message = record["message"] as? String ?? ""
                let isCustom = (record["isCustomMessage"] as? Int64 ?? 0) == 1
                summary.seeds.append(SeedMessage(
                    id: record.recordID.recordName,
                    senderID: senderID,
                    senderName: senderName,
                    senderProfileImageData: senderImage,
                    message: message,
                    isCustom: isCustom,
                    createdAt: createdAt
                ))
            default:
                break
            }

            grouped[workoutID] = summary
        }

        for (key, var summary) in grouped {
            summary.seeds.sort { $0.createdAt < $1.createdAt }
            self.interactionsByWorkout[key] = summary
        }
    }

    /// Fetch detailed interactions for a single workout post
    func fetchDetailedInteractions(for workoutRecordName: String) async -> InteractionSummary? {
        guard let myAppleUserID else { return nil }

        let pred = NSPredicate(format: "workoutRecordName == %@", workoutRecordName)
        let query = CKQuery(recordType: RecordType.interaction, predicate: pred)

        guard let (results, _) = try? await publicDB.records(matching: query, resultsLimit: 200) else { return nil }

        let friendLookup = Dictionary(uniqueKeysWithValues: friends.map { ($0.id, $0) })
        var summary = InteractionSummary.empty(for: workoutRecordName)

        // Collect sunlight sender workout record names to resolve display names
        var sunlightWorkoutRecordNames = Set<String>()
        for (_, result) in results {
            guard let record = try? result.get(),
                  record["type"] as? String == "sunlight",
                  let senderWorkoutRN = record["senderWorkoutRecordName"] as? String else { continue }
            sunlightWorkoutRecordNames.insert(senderWorkoutRN)
        }

        // Batch-fetch workout names for sunlight sources
        var workoutNameLookup = [String: String]()
        for recordName in sunlightWorkoutRecordNames {
            let recordID = CKRecord.ID(recordName: recordName)
            if let workoutRecord = try? await publicDB.record(for: recordID) {
                workoutNameLookup[recordName] = workoutRecord["workoutName"] as? String
            }
        }

        for (_, result) in results {
            guard let record = try? result.get() else { continue }
            let typeStr = record["type"] as? String ?? ""
            let senderID = record["senderID"] as? String ?? ""
            let createdAt = record["createdAt"] as? Date ?? Date()

            let senderName = senderID == myAppleUserID ? "You" : (friendLookup[senderID]?.displayName ?? "Friend")
            let senderImage = senderID == myAppleUserID ? myProfileImageData : friendLookup[senderID]?.profileImageData

            switch typeStr {
            case "water":
                summary.waterCount += 1
                summary.waterers.append(InteractorInfo(userID: senderID, displayName: senderName, profileImageData: senderImage))
                if senderID == myAppleUserID { summary.iWatered = true }
                if createdAt > (summary.latestWaterDate ?? .distantPast) {
                    summary.latestWaterDate = createdAt
                }
            case "sunlight":
                summary.sunlightCount += 1
                let senderWorkoutRN = record["senderWorkoutRecordName"] as? String
                let resolvedName = senderWorkoutRN.flatMap { workoutNameLookup[$0] }
                summary.sunlighters.append(SunlightInfo(
                    senderID: senderID,
                    senderName: senderName,
                    senderProfileImageData: senderImage,
                    earnedFromWorkoutName: resolvedName
                ))
                if senderID == myAppleUserID { summary.iSunlit = true }
                if createdAt > (summary.latestSunlightDate ?? .distantPast) {
                    summary.latestSunlightDate = createdAt
                }
            case "seed":
                let message = record["message"] as? String ?? ""
                let isCustom = (record["isCustomMessage"] as? Int64 ?? 0) == 1
                summary.seeds.append(SeedMessage(
                    id: record.recordID.recordName,
                    senderID: senderID,
                    senderName: senderName,
                    senderProfileImageData: senderImage,
                    message: message,
                    isCustom: isCustom,
                    createdAt: createdAt
                ))
            default:
                break
            }
        }

        summary.seeds.sort { $0.createdAt < $1.createdAt }
        return summary
    }

    /// Send a water interaction (one per sender per workout)
    func sendWater(to workoutRecordName: String, recipientID: String) async -> Bool {
        guard beginWrite() else { return false }
        defer { endWrite() }
        guard let myAppleUserID else { return false }

        // Check if already watered
        do {
            let pred = NSPredicate(format: "type == %@ AND senderID == %@ AND workoutRecordName == %@",
                                   "water", myAppleUserID, workoutRecordName)
            let query = CKQuery(recordType: RecordType.interaction, predicate: pred)
            let (existing, _) = try await publicDB.records(matching: query, resultsLimit: 1)
            if !existing.isEmpty { return false } // Already watered
        } catch {
            // Schema may not exist yet — proceed
        }

        // Optimistic local update
        var summary = interactionsByWorkout[workoutRecordName] ?? .empty(for: workoutRecordName)
        summary.waterCount += 1
        summary.iWatered = true
        summary.latestWaterDate = Date()
        summary.waterers.append(InteractorInfo(userID: myAppleUserID, displayName: "You", profileImageData: myProfileImageData))
        interactionsByWorkout[workoutRecordName] = summary

        do {
            let record = CKRecord(recordType: RecordType.interaction)
            record["type"] = "water" as CKRecordValue
            record["senderID"] = myAppleUserID as CKRecordValue
            record["recipientID"] = recipientID as CKRecordValue
            record["workoutRecordName"] = workoutRecordName as CKRecordValue
            record["createdAt"] = Date() as CKRecordValue
            try await publicDB.save(record)
            return true
        } catch {
            // Revert optimistic update
            summary.waterCount -= 1
            summary.iWatered = false
            summary.waterers.removeAll { $0.userID == myAppleUserID }
            interactionsByWorkout[workoutRecordName] = summary
            self.error = "Could not send water: \(error.localizedDescription)"
            return false
        }
    }

    /// Send sunlight (requires an earned workout)
    func sendSunlight(to workoutRecordName: String, recipientID: String, fromWorkoutRecordName: String) async -> Bool {
        // Check local set first (prevents rapid-tap duplicates)
        guard !usedSunlightSources.contains(fromWorkoutRecordName) else { return false }
        switch await deliverSunlight(to: workoutRecordName, recipientID: recipientID, fromWorkoutRecordName: fromWorkoutRecordName) {
        case .sent: return true
        case .alreadySunlit: return false
        case .failed(let failure):
            self.error = "Could not send sunlight: \(failure.message)"
            return false
        }
    }

    enum SunlightResult: Sendable {
        case sent
        /// This user already gave that post sunlight, so there's nothing to send.
        case alreadySunlit
        case failed(PostUploadFailure)
    }

    /// One attempt at sending sunlight. Safe to repeat: the record's ID comes from the
    /// workout that earned it, so CloudKit refuses a second one. That's also why this doesn't
    /// check `usedSunlightSources`, which is set before the save and so can't tell a sunlight
    /// that arrived from one the app was closed in the middle of sending.
    func deliverSunlight(to workoutRecordName: String, recipientID: String, fromWorkoutRecordName: String) async -> SunlightResult {
        guard beginWrite() else {
            return .failed(PostUploadFailure(message: "Your account is being deleted.", isTransient: true, retryAfter: nil))
        }
        defer { endWrite() }
        guard let myAppleUserID else {
            return .failed(PostUploadFailure(message: "Your Grove profile hasn't synced yet.", isTransient: true, retryAfter: nil))
        }
        // One sunlight per post from each person, matching the feed's sunlight button.
        guard interactionsByWorkout[workoutRecordName]?.iSunlit != true else { return .alreadySunlit }

        // Mark as used immediately to block concurrent sends
        usedSunlightSources.insert(fromWorkoutRecordName)

        // Optimistic local update
        var summary = interactionsByWorkout[workoutRecordName] ?? .empty(for: workoutRecordName)
        summary.sunlightCount += 1
        summary.iSunlit = true
        summary.latestSunlightDate = Date()
        summary.sunlighters.append(SunlightInfo(senderID: myAppleUserID, senderName: "You", senderProfileImageData: myProfileImageData, earnedFromWorkoutName: nil))
        interactionsByWorkout[workoutRecordName] = summary
        availableSunlightCount = max(0, availableSunlightCount - 1)

        do {
            #if DEBUG
            if try PostRetryQueue.debugFakeSunlight() { return .sent }
            #endif
            let recordID = CKRecord.ID(recordName: "sunlight-\(fromWorkoutRecordName)")
            let record = CKRecord(recordType: RecordType.interaction, recordID: recordID)
            record["type"] = "sunlight" as CKRecordValue
            record["senderID"] = myAppleUserID as CKRecordValue
            record["recipientID"] = recipientID as CKRecordValue
            record["workoutRecordName"] = workoutRecordName as CKRecordValue
            record["senderWorkoutRecordName"] = fromWorkoutRecordName as CKRecordValue
            record["createdAt"] = Date() as CKRecordValue
            try await publicDB.save(record)
            return .sent
        } catch {
            // This workout's sunlight already exists: usually an earlier attempt that did
            // arrive, otherwise it went to a different post.
            let isSpent = (error as? CKError)?.code == .serverRecordChanged
            if isSpent {
                let sentTo = (error as? CKError)?.serverRecord?["workoutRecordName"] as? String
                if sentTo == nil || sentTo == workoutRecordName { return .sent }
            }
            // Revert optimistic update
            if !isSpent { usedSunlightSources.remove(fromWorkoutRecordName) }
            summary.sunlightCount -= 1
            summary.iSunlit = false
            summary.sunlighters.removeAll { $0.senderID == myAppleUserID }
            interactionsByWorkout[workoutRecordName] = summary
            if isSpent {
                return .failed(PostUploadFailure(message: "This workout's sunlight was already sent.", isTransient: false, retryAfter: nil))
            }
            availableSunlightCount += 1
            return .failed(Self.uploadFailure(for: error))
        }
    }

    /// Send a seed message
    func sendSeed(to workoutRecordName: String, recipientID: String, message: String, isCustom: Bool) async -> Bool {
        guard beginWrite() else { return false }
        defer { endWrite() }
        guard let myAppleUserID else { return false }

        let trimmed = String(message.prefix(60))

        do {
            let record = CKRecord(recordType: RecordType.interaction)
            record["type"] = "seed" as CKRecordValue
            record["senderID"] = myAppleUserID as CKRecordValue
            record["recipientID"] = recipientID as CKRecordValue
            record["workoutRecordName"] = workoutRecordName as CKRecordValue
            record["message"] = trimmed as CKRecordValue
            record["isCustomMessage"] = Int64(isCustom ? 1 : 0) as CKRecordValue
            record["createdAt"] = Date() as CKRecordValue
            try await publicDB.save(record)

            // Update local state
            var summary = interactionsByWorkout[workoutRecordName] ?? .empty(for: workoutRecordName)
            summary.seeds.append(SeedMessage(
                id: record.recordID.recordName,
                senderID: myAppleUserID,
                senderName: "You",
                senderProfileImageData: myProfileImageData,
                message: trimmed,
                isCustom: isCustom,
                createdAt: Date()
            ))
            interactionsByWorkout[workoutRecordName] = summary
            return true
        } catch {
            self.error = "Could not plant seed: \(error.localizedDescription)"
            return false
        }
    }

    /// Check how many sunlights the user has available (only from today's completed workouts)
    func checkAvailableSunlight() async {
        if isPreviewMode { return }
        guard let myAppleUserID else { return }

        // Fetch only today's shared workouts
        let startOfToday = Calendar.current.startOfDay(for: Date())
        let myWorkoutsPred = NSPredicate(format: "userID == %@ AND completedAt >= %@", myAppleUserID, startOfToday as NSDate)
        let myWorkoutsQuery = CKQuery(recordType: RecordType.sharedWorkout, predicate: myWorkoutsPred)
        guard let (myWorkouts, _) = try? await publicDB.records(matching: myWorkoutsQuery, resultsLimit: 50) else {
            availableSunlightCount = 0
            return
        }

        let myWorkoutRecordNames = myWorkouts.compactMap { (_, result) -> String? in
            guard let record = try? result.get() else { return nil }
            return record.recordID.recordName
        }

        guard !myWorkoutRecordNames.isEmpty else {
            availableSunlightCount = 0
            return
        }

        // Fetch sunlight interactions sent by me
        let sunlightPred = NSPredicate(format: "type == %@ AND senderID == %@", "sunlight", myAppleUserID)
        let sunlightQuery = CKQuery(recordType: RecordType.interaction, predicate: sunlightPred)
        let usedWorkoutNames: Set<String>
        if let (sunlightResults, _) = try? await publicDB.records(matching: sunlightQuery, resultsLimit: 200) {
            usedWorkoutNames = Set(sunlightResults.compactMap { (_, result) -> String? in
                guard let record = try? result.get() else { return nil }
                return record["senderWorkoutRecordName"] as? String
            })
        } else {
            usedWorkoutNames = []
        }

        // Available = my shared workouts minus those already used as sunlight source, or
        // whose sunlight is still on its way to someone
        usedSunlightSources = usedWorkoutNames
        availableSunlightCount = myWorkoutRecordNames.filter {
            !usedWorkoutNames.contains($0) && !postQueue.isSendingSunlight(from: $0)
        }.count
    }

    /// Get the record name of the user's most recent unused shared workout from today (for sunlight sending)
    func myLatestSharedWorkoutRecordName() async -> String? {
        guard let myAppleUserID else { return nil }

        let startOfToday = Calendar.current.startOfDay(for: Date())
        let pred = NSPredicate(format: "userID == %@ AND completedAt >= %@", myAppleUserID, startOfToday as NSDate)
        let query = CKQuery(recordType: RecordType.sharedWorkout, predicate: pred)
        query.sortDescriptors = [NSSortDescriptor(key: "completedAt", ascending: false)]

        guard let (results, _) = try? await publicDB.records(matching: query, resultsLimit: 50) else { return nil }

        for (_, result) in results {
            guard let record = try? result.get() else { continue }
            let name = record.recordID.recordName
            if !usedSunlightSources.contains(name) && !postQueue.isSendingSunlight(from: name) {
                return name
            }
        }
        return nil
    }

    // MARK: - Root Connections

    /// Compute root connection scores from all interactions involving the current user
    func fetchRootConnections() async {
        if isPreviewMode { return }
        guard let myAppleUserID else { return }

        // Fetch interactions where I'm the sender
        let sentPred = NSPredicate(format: "senderID == %@", myAppleUserID)
        let sentQuery = CKQuery(recordType: RecordType.interaction, predicate: sentPred)
        let sentResults = (try? await publicDB.records(matching: sentQuery, resultsLimit: 500))?.0 ?? []

        // Fetch interactions where I'm the recipient
        let receivedPred = NSPredicate(format: "recipientID == %@", myAppleUserID)
        let receivedQuery = CKQuery(recordType: RecordType.interaction, predicate: receivedPred)
        let receivedResults = (try? await publicDB.records(matching: receivedQuery, resultsLimit: 500))?.0 ?? []

        let friendLookup = Dictionary(uniqueKeysWithValues: friends.map { ($0.id, $0) })

        // Aggregate scores per friend
        var scores: [String: Int] = [:]
        for (_, result) in sentResults {
            guard let record = try? result.get() else { continue }
            let recipientID = record["recipientID"] as? String ?? ""
            let typeStr = record["type"] as? String ?? ""
            if let type = InteractionType(rawValue: typeStr) {
                scores[recipientID, default: 0] += type.connectionWeight
            }
        }
        for (_, result) in receivedResults {
            guard let record = try? result.get() else { continue }
            let senderID = record["senderID"] as? String ?? ""
            let typeStr = record["type"] as? String ?? ""
            if let type = InteractionType(rawValue: typeStr) {
                scores[senderID, default: 0] += type.connectionWeight
            }
        }

        // Build root connections (only for friends)
        var connections: [RootConnection] = []
        for (friendID, score) in scores {
            guard let friend = friendLookup[friendID] else { continue }
            connections.append(RootConnection(
                friendID: friendID,
                friendName: friend.displayName,
                friendProfileImageData: friend.profileImageData,
                score: score
            ))
        }

        self.rootConnections = connections.sorted { $0.score > $1.score }
    }

    /// Fetch interaction breakdown between current user and a specific friend
    func fetchInteractionBreakdown(with friendID: String) async -> InteractionBreakdown? {
        guard let myAppleUserID else { return nil }

        let friend = friends.first { $0.id == friendID }

        // Sent to friend
        let sentPred = NSPredicate(format: "senderID == %@ AND recipientID == %@", myAppleUserID, friendID)
        let sentQuery = CKQuery(recordType: RecordType.interaction, predicate: sentPred)
        let sentResults = (try? await publicDB.records(matching: sentQuery, resultsLimit: 200))?.0 ?? []

        // Received from friend
        let receivedPred = NSPredicate(format: "senderID == %@ AND recipientID == %@", friendID, myAppleUserID)
        let receivedQuery = CKQuery(recordType: RecordType.interaction, predicate: receivedPred)
        let receivedResults = (try? await publicDB.records(matching: receivedQuery, resultsLimit: 200))?.0 ?? []

        var breakdown = InteractionBreakdown(
            friendID: friendID,
            friendName: friend?.displayName ?? "Friend",
            friendProfileImageData: friend?.profileImageData
        )

        for (_, result) in sentResults {
            guard let record = try? result.get() else { continue }
            switch record["type"] as? String {
            case "water": breakdown.watersSent += 1
            case "seed": breakdown.seedsSent += 1
            case "sunlight": breakdown.sunlightsSent += 1
            default: break
            }
        }

        for (_, result) in receivedResults {
            guard let record = try? result.get() else { continue }
            switch record["type"] as? String {
            case "water": breakdown.watersReceived += 1
            case "seed": breakdown.seedsReceived += 1
            case "sunlight": breakdown.sunlightsReceived += 1
            default: break
            }
        }

        return breakdown
    }

    /// Recomputes root connections, diffs against the persisted last-notified levels
    /// on `user`, schedules a milestone notification for each newly-crossed threshold,
    /// then persists the new levels. Callable from both the foreground launch path and
    /// the push handler — since the diff is against persisted state saved immediately
    /// after scheduling, whichever caller runs first prevents the other from re-notifying.
    func checkAndNotifyMilestones(user: User, context: ModelContext) async {
        await fetchRootConnections()
        // The account may have been deleted while that loaded.
        guard user.modelContext != nil, !user.isDeleted else { return }

        var updatedLevels = user.lastNotifiedRootLevels
        var didChange = false

        for connection in rootConnections {
            let previousLevel = user.lastNotifiedRootLevels[connection.friendID].flatMap(RootLevel.init(rawValue:))

            if let previousLevel,
               let currentIdx = RootLevel.allCases.firstIndex(of: connection.level),
               let prevIdx = RootLevel.allCases.firstIndex(of: previousLevel),
               currentIdx > prevIdx {
                await NotificationService.shared.checkAuthorizationStatus()
                NotificationService.shared.scheduleConnectionMilestone(
                    friendID: connection.friendID,
                    friendName: connection.friendName, level: connection.level, user: user
                )
            }

            if updatedLevels[connection.friendID] != connection.level.rawValue {
                updatedLevels[connection.friendID] = connection.level.rawValue
                didChange = true
            }
        }

        if didChange {
            user.lastNotifiedRootLevels = updatedLevels
            try? context.save()
        }
    }

    // MARK: - Notification Targets

    /// The post a tapped notification points at: from the loaded feed when it's there,
    /// otherwise fetched from CloudKit (an older post, or a cold launch before the feed
    /// loaded). The author's name comes from the grove, or from their profile record when
    /// the grove hasn't loaded yet. Nil when the post can't be fetched (deleted, offline).
    func sharedWorkoutItem(recordName: String, myUserID: String?) async -> SharedWorkoutItem? {
        if let item = feedItems.first(where: { $0.id == recordName })
            ?? mySharedWorkouts.first(where: { $0.id == recordName }) {
            return item
        }
        if isPreviewMode { return nil }
        guard let record = try? await publicDB.record(for: CKRecord.ID(recordName: recordName)),
              record.recordType == RecordType.sharedWorkout else { return nil }

        let userID = record["userID"] as? String ?? ""
        let me = myAppleUserID ?? myUserID
        var name = "Friend"
        var image: Data?
        if userID == me {
            name = "You"
            image = myProfileImageData
        } else if let friend = friends.first(where: { $0.id == userID }) {
            name = friend.displayName
            image = friend.profileImageData
        } else if !userID.isEmpty,
                  let profileRecord = try? await fetchProfileRecord(CKRecord.ID(recordName: userID)) {
            let profile = profileFromRecord(profileRecord)
            name = profile.displayName
            image = profile.profileImageData
        }

        // Interactions for the hero/garden; the detail screen also fetches its own.
        if interactionsByWorkout[recordName] == nil {
            await fetchInteractions(for: [recordName])
        }

        return SharedWorkoutItem(
            id: recordName,
            userID: userID,
            friendName: name,
            friendProfileImageData: image,
            workoutName: record["workoutName"] as? String ?? "Workout",
            templateCategory: record["templateCategory"] as? String,
            duration: record["duration"] as? TimeInterval ?? 0,
            exerciseCount: Int(record["exerciseCount"] as? Int64 ?? 0),
            totalSets: Int(record["totalSets"] as? Int64 ?? 0),
            completedAt: record["completedAt"] as? Date ?? Date(),
            exercisesJSON: record["exercisesJSON"] as? String,
            prCount: Int(record["prCount"] as? Int64 ?? 0),
            prExerciseNames: Self.parsePRExerciseNames(record["prExerciseNamesJSON"] as? String)
        )
    }

    /// The post an `Interaction` record (water/seed/sunlight) was left on.
    func postRecordName(forInteraction recordName: String) async -> String? {
        guard !isPreviewMode,
              let record = try? await publicDB.record(for: CKRecord.ID(recordName: recordName)),
              let postName = record["workoutRecordName"] as? String,
              !postName.isEmpty else { return nil }
        return postName
    }

    /// Fetches a single CloudKit record by ID — used by the push handler to resolve
    /// fields that were truncated/omitted from a notification's `desiredKeys` payload.
    func fetchRecord(_ recordID: CKRecord.ID) async -> CKRecord? {
        try? await publicDB.record(for: recordID)
    }

    // MARK: - Debug

    #if DEBUG
    func addTestFriend() async {
        guard let myAppleUserID else { return }

        let testID = "debug_friend_\(UUID().uuidString.prefix(8))"
        let names = ["Alex", "Jordan", "Sam", "Riley", "Morgan"]
        let name = names.randomElement()!

        do {
            // Create a fake user profile
            let profileID = CKRecord.ID(recordName: testID)
            let profile = CKRecord(recordType: RecordType.userProfile, recordID: profileID)
            profile["appleUserID"] = testID as CKRecordValue
            profile["displayName"] = name as CKRecordValue
            profile["workoutCount"] = Int64.random(in: 5...50) as CKRecordValue
            profile["currentStreak"] = Int64.random(in: 0...14) as CKRecordValue
            profile["memberSince"] = Calendar.current.date(byAdding: .month, value: -Int.random(in: 1...6), to: Date())! as CKRecordValue
            profile["inviteCode"] = "" as CKRecordValue
            try await publicDB.save(profile)

            // Create friend link
            let id1 = min(myAppleUserID, testID)
            let id2 = max(myAppleUserID, testID)
            let link = CKRecord(recordType: RecordType.friendLink)
            link["userID1"] = id1 as CKRecordValue
            link["userID2"] = id2 as CKRecordValue
            link["createdAt"] = Date() as CKRecordValue
            try await publicDB.save(link)

            // Create a couple shared workouts with exercise data
            let workoutData: [(name: String, category: String, exercises: [String])] = [
                ("Push Day", "Push", ["Barbell Bench Press", "Incline Dumbbell Press", "Cable Crossover", "Tricep Pushdown", "Overhead Tricep Extension"]),
                ("Pull Day", "Pull", ["Barbell Row", "Pull-Ups", "Seated Cable Row", "Face Pulls", "Barbell Curl"]),
                ("Leg Day", "Legs", ["Barbell Squat", "Romanian Deadlift", "Leg Press", "Leg Curl", "Calf Raises"]),
                ("Shoulders", "Shoulders", ["Overhead Press", "Lateral Raises", "Front Raises", "Rear Delt Flyes"]),
                ("Full Body", "Full Body", ["Deadlift", "Barbell Bench Press", "Barbell Row", "Barbell Squat", "Pull-Ups", "Tricep Dips"])
            ]
            for i in 0..<2 {
                let picked = workoutData.randomElement()!
                let workout = CKRecord(recordType: RecordType.sharedWorkout)
                workout["userID"] = testID as CKRecordValue
                workout["workoutName"] = picked.name as CKRecordValue
                workout["templateCategory"] = picked.category as CKRecordValue
                workout["duration"] = Double.random(in: 1800...4200) as CKRecordValue
                let exCount = Int.random(in: 4...6)
                workout["exerciseCount"] = Int64(exCount) as CKRecordValue
                workout["totalSets"] = Int64(exCount * 3) as CKRecordValue
                workout["completedAt"] = Calendar.current.date(byAdding: .hour, value: -(i * Int.random(in: 2...24)), to: Date())! as CKRecordValue
                workout["shareExercises"] = Int64(1) as CKRecordValue
                workout["shareWeights"] = Int64(1) as CKRecordValue

                // Build exercises JSON with weights
                let selectedExercises = Array(picked.exercises.prefix(exCount))
                // Randomly mark some exercises as PRs (first workout gets PRs, second doesn't)
                let hasPRs = i == 0 && Bool.random()
                var prNames: [String] = []
                if hasPRs {
                    let prCount = Int.random(in: 1...min(2, selectedExercises.count))
                    prNames = Array(selectedExercises.shuffled().prefix(prCount))
                }
                let exerciseData: [[String: Any]] = selectedExercises.map { name in
                    let weight = Double(Int.random(in: 6...30) * 5) // 30-150 lbs
                    let reps = Int.random(in: 6...12)
                    var entry: [String: Any] = [
                        "name": name,
                        "sets": (0..<3).map { _ in ["weight": weight, "reps": reps] }
                    ]
                    if prNames.contains(name) {
                        entry["isPR"] = true
                    }
                    return entry
                }
                if !prNames.isEmpty {
                    workout["prCount"] = Int64(prNames.count) as CKRecordValue
                    if let prJSON = try? JSONSerialization.data(withJSONObject: prNames),
                       let prString = String(data: prJSON, encoding: .utf8) {
                        workout["prExerciseNamesJSON"] = prString as CKRecordValue
                    }
                }
                if let jsonData = try? JSONSerialization.data(withJSONObject: exerciseData),
                   let jsonString = String(data: jsonData, encoding: .utf8) {
                    workout["exercisesJSON"] = jsonString as CKRecordValue
                }

                try await publicDB.save(workout)
            }

            // Refresh
            await fetchFriends()
            await fetchFeed()
            self.error = nil
        } catch {
            self.error = "Could not create test friend: \(error.localizedDescription)"
        }
    }
    func removeAllTestData() async {
        guard let myAppleUserID else { return }

        isLoading = true
        defer { isLoading = false }

        do {
            // Find all friend links involving this user
            let pred1 = NSPredicate(format: "userID1 == %@", myAppleUserID)
            let pred2 = NSPredicate(format: "userID2 == %@", myAppleUserID)
            let q1 = CKQuery(recordType: RecordType.friendLink, predicate: pred1)
            let q2 = CKQuery(recordType: RecordType.friendLink, predicate: pred2)

            let (links1, _) = (try? await publicDB.records(matching: q1)) ?? ([], nil)
            let (links2, _) = (try? await publicDB.records(matching: q2)) ?? ([], nil)

            // Collect debug friend IDs and delete links
            var debugFriendIDs: Set<String> = []
            for (recordID, result) in links1 + links2 {
                if let record = try? result.get() {
                    let id1 = record["userID1"] as? String ?? ""
                    let id2 = record["userID2"] as? String ?? ""
                    let friendID = (id1 == myAppleUserID) ? id2 : id1
                    if friendID.hasPrefix("debug_friend_") {
                        debugFriendIDs.insert(friendID)
                        _ = try? await publicDB.deleteRecord(withID: recordID)
                    }
                }
            }

            // Delete debug friend profiles, their shared workouts, and interactions
            for friendID in debugFriendIDs {
                // Delete profile
                let profileID = CKRecord.ID(recordName: friendID)
                _ = try? await publicDB.deleteRecord(withID: profileID)

                // Delete their shared workouts
                let wPred = NSPredicate(format: "userID == %@", friendID)
                let wQuery = CKQuery(recordType: RecordType.sharedWorkout, predicate: wPred)
                if let (workouts, _) = try? await publicDB.records(matching: wQuery) {
                    for (wRecordID, _) in workouts {
                        _ = try? await publicDB.deleteRecord(withID: wRecordID)
                    }
                }

                // Delete interactions involving this debug friend
                let iPred1 = NSPredicate(format: "senderID == %@", friendID)
                let iQuery1 = CKQuery(recordType: RecordType.interaction, predicate: iPred1)
                if let (interactions, _) = try? await publicDB.records(matching: iQuery1) {
                    for (iRecordID, _) in interactions {
                        _ = try? await publicDB.deleteRecord(withID: iRecordID)
                    }
                }
                let iPred2 = NSPredicate(format: "recipientID == %@", friendID)
                let iQuery2 = CKQuery(recordType: RecordType.interaction, predicate: iPred2)
                if let (interactions, _) = try? await publicDB.records(matching: iQuery2) {
                    for (iRecordID, _) in interactions {
                        _ = try? await publicDB.deleteRecord(withID: iRecordID)
                    }
                }
            }

            // Refresh
            await fetchFriends()
            await fetchFeed()
            self.error = nil
        }
    }
    #endif

    // MARK: - Helpers

    static func parsePRExerciseNames(_ json: String?) -> [String] {
        guard let json, let data = json.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: data) as? [String] else {
            return []
        }
        return array
    }

    // MARK: - Program Sync Helpers

    private static func writeProgramFields(to record: CKRecord, user: User) {
        let share = user.shareProgram
        setIfChanged(record, "splitName", share ? user.preferredSplit.rawValue : nil)
        setIfChanged(record, "daysPerWeek", share ? Int64(user.preferredDaysPerWeek) : nil)
        setIfChanged(record, "repRange", share ? user.preferredRepRange.rawValue : nil)
        setIfChanged(record, "sessionMinutes", share ? Int64(user.preferredWorkoutMinutes) : nil)
    }

    // MARK: - Profile Record Helpers

    /// UserProfile fields other than `profileImage`, so fetching a profile for its
    /// metadata doesn't also download the photo asset.
    private static let profileKeysWithoutImage: [CKRecord.FieldKey] = [
        "appleUserID", "displayName", "inviteCode", "workoutCount", "currentStreak",
        "memberSince", "splitName", "daysPerWeek", "repRange", "sessionMinutes"
    ]

    /// Fetches a UserProfile without its photo. Returns nil only when the record doesn't
    /// exist; network and other errors throw, so callers never mistake an outage for
    /// "no profile yet" and try to create a duplicate.
    private func fetchProfileRecord(_ recordID: CKRecord.ID) async throws -> CKRecord? {
        let results = try await publicDB.records(for: [recordID], desiredKeys: Self.profileKeysWithoutImage)
        guard let result = results[recordID] else { return nil }
        do {
            return try result.get()
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    /// Saves only the keys changed on `record`, ignoring the server change tag. A
    /// profile is only written by its owner, so per-field last-writer-wins is correct,
    /// and it stops overlapping saves (launch sync + photo change + stats update) from
    /// failing with serverRecordChanged.
    private func saveProfileRecord(_ record: CKRecord) async throws -> CKRecord {
        let (saveResults, _) = try await publicDB.modifyRecords(
            saving: [record], deleting: [], savePolicy: .changedKeys, atomically: false
        )
        guard let result = saveResults[record.recordID] else { throw CKError(.internalError) }
        return try result.get()
    }

    /// Only assigns when the value differs, so unchanged fields don't count as changed
    /// keys and an unchanged profile isn't re-saved.
    private static func setIfChanged<T: CKRecordValueProtocol & Equatable>(_ record: CKRecord, _ key: CKRecord.FieldKey, _ value: T?) {
        if record[key] as? T != value {
            record[key] = value
        }
    }

    private static func completedWorkoutCount(for user: User) -> Int {
        user.workouts.filter { $0.completedAt != nil }.count
    }

    private static let profileImageUploadKey = "grove_profileImageUpload"

    /// A photo change staged on a profile record, plus what to remember once it saves.
    private struct ProfileImageUpload {
        let imageHash: String
        let tempURL: URL?

        /// Identifies "this photo is on this record". Includes the record's creation
        /// date so a different CloudKit environment (dev build → TestFlight) or a
        /// recreated record gets a fresh upload instead of trusting a stale marker.
        func marker(for record: CKRecord) -> String? {
            guard let created = record.creationDate else { return nil }
            return "\(record.recordID.recordName)|\(created.timeIntervalSince1970)|\(imageHash)"
        }
    }

    /// Stages the photo on `record` only if it differs from what this device last
    /// uploaded there — otherwise every launch re-uploaded the same asset.
    private func prepareProfileImage(_ imageData: Data?, on record: CKRecord) -> ProfileImageUpload {
        let hash = imageData.map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() } ?? "none"
        var upload = ProfileImageUpload(imageHash: hash, tempURL: nil)

        let stored = UserDefaults.standard.string(forKey: Self.profileImageUploadKey)
        if let current = upload.marker(for: record), current == stored {
            return upload
        }

        if let imageData {
            // Unique name so overlapping saves never share (or delete) each other's file.
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("profile_\(UUID().uuidString).jpg")
            do {
                try imageData.write(to: tempURL)
                record["profileImage"] = CKAsset(fileURL: tempURL)
                upload = ProfileImageUpload(imageHash: hash, tempURL: tempURL)
            } catch {
                // Leave the photo out of this save; the marker won't match next time.
                return ProfileImageUpload(imageHash: "unwritten", tempURL: nil)
            }
        } else if record.creationDate != nil {
            record["profileImage"] = nil
        }
        return upload
    }

    /// Builds a profile from a UserProfile record. Pass `imageData` when the photo was
    /// resolved separately (records fetched without `profileImage`).
    private func profileFromRecord(_ record: CKRecord, imageData providedImage: Data? = nil) -> CKFriendProfile {
        var imageData = providedImage
        if imageData == nil,
           let asset = record["profileImage"] as? CKAsset,
           let url = asset.fileURL {
            imageData = try? Data(contentsOf: url)
        }

        return CKFriendProfile(
            id: record["appleUserID"] as? String ?? record.recordID.recordName,
            displayName: record["displayName"] as? String ?? "Athlete",
            profileImageData: imageData,
            inviteCode: record["inviteCode"] as? String,
            workoutCount: Int(record["workoutCount"] as? Int64 ?? 0),
            currentStreak: Int(record["currentStreak"] as? Int64 ?? 0),
            memberSince: record["memberSince"] as? Date ?? Date(),
            recordID: record.recordID,
            splitName: record["splitName"] as? String,
            daysPerWeek: (record["daysPerWeek"] as? Int64).map { Int($0) },
            repRange: record["repRange"] as? String,
            sessionMinutes: (record["sessionMinutes"] as? Int64).map { Int($0) }
        )
    }
}
