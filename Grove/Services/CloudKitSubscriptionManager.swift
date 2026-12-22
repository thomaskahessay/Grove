import CloudKit

/// Reconciles the CKQuerySubscriptions that back Grove's social push notifications
/// against what actually exists on the CloudKit server.
///
/// - Friend activity, seeds and sunlight are *visible* pushes: APNs shows them directly, so they
///   arrive promptly even when the app is suspended or force-quit. There is one
///   subscription per friend so the predicate only matches friends, and the friend's
///   display name is baked into the alert title (records don't carry sender names).
///   The body comes from `Localizable.strings` with record fields as format args.
/// - The interaction subscription stays *silent* (`shouldSendContentAvailable`) — it
///   only wakes the app so `PushNotificationHandler` can check connection milestones,
///   which are computed locally and can't be expressed as a server-side alert.
///
/// - The self-test subscription is visible and only matches `Interaction` records of type
///   `pushTest` addressed to this user, so Notification Settings can send a real push
///   through the same CloudKit → APNs path (see `CloudKitSocialService.sendTestPush`).
///
/// Visible pushes bypass the app, so quiet hours can't apply to them; the per-type
/// toggles are honored by creating/deleting the matching subscriptions.
@MainActor
enum CloudKitSubscriptionManager {
    struct Friend: Hashable {
        let id: String
        let name: String
    }

    struct Configuration: Hashable {
        let myAppleUserID: String
        let friends: [Friend]
        let friendActivityEnabled: Bool
        let seedsEnabled: Bool
        let sunlightEnabled: Bool

        /// Stable fingerprint of everything that affects the desired subscription set.
        var signature: String {
            let friendPart = friends
                .sorted { $0.id < $1.id }
                .map { "\($0.id)=\($0.name)" }
                .joined(separator: ";")
            return "v5|\(myAppleUserID)|fa:\(friendActivityEnabled)|seed:\(seedsEnabled)|sun:\(sunlightEnabled)|\(friendPart)"
        }
    }

    nonisolated static let interactionSubscriptionID = "grove.sub.interaction.v1"
    nonisolated static let selfTestSubscriptionID = "grove.sub.selftest.v1"
    /// `Interaction.type` of test records. Not an `InteractionType`, so every reader of
    /// interactions ignores it.
    static let testInteractionType = "pushTest"
    nonisolated private static let friendWorkoutPrefix = "grove.sub.friendWorkout.v2."
    nonisolated private static let seedPrefix = "grove.sub.seed.v2."
    nonisolated private static let sunlightPrefix = "grove.sub.sunlight.v1."
    /// `Interaction` field carried in seed and sunlight pushes so a tap can open the post directly.
    nonisolated private static let workoutRecordNameKey = "workoutRecordName"
    private static let ownedPrefix = "grove.sub."

    private static let friendWorkoutAlertKey = "GROVE_PUSH_FRIEND_WORKOUT"
    private static let seedAlertKey = "GROVE_PUSH_SEED"
    private static let sunlightAlertKey = "GROVE_PUSH_SUNLIGHT"
    private static let testAlertKey = "GROVE_PUSH_TEST"

    private static let verifiedSignatureKey = "grove_ckSubscriptionSignature"
    private static let verifiedAtKey = "grove_ckSubscriptionVerifiedAt"
    private static let lastErrorKey = "grove_ckSubscriptionLastError"
    private static let lastErrorAtKey = "grove_ckSubscriptionLastErrorAt"
    /// How long a successful server check is trusted before re-fetching. The server is
    /// the source of truth — a local "done" flag alone can't detect subscriptions that
    /// were never created in this CloudKit environment (e.g. dev build → TestFlight).
    private static let reverifyInterval: TimeInterval = 24 * 60 * 60

    /// Brings the server's subscriptions in line with `configuration`. Cheap no-op when
    /// nothing changed and the server was verified recently, unless `force` is set.
    static func sync(_ configuration: Configuration, database: CKDatabase, force: Bool = false) async {
        let defaults = UserDefaults.standard
        let signature = configuration.signature
        if !force,
           defaults.string(forKey: verifiedSignatureKey) == signature,
           let verifiedAt = defaults.object(forKey: verifiedAtKey) as? Date,
           Date().timeIntervalSince(verifiedAt) < reverifyInterval {
            return
        }

        do {
            let desired = makeSubscriptions(for: configuration)
            let existing = try await database.allSubscriptions()
            let existingByID = Dictionary(existing.map { ($0.subscriptionID, $0) }, uniquingKeysWith: { first, _ in first })

            let toSave = desired.filter { subscription in
                guard let current = existingByID[subscription.subscriptionID] else { return true }
                return !matches(current, subscription)
            }
            let desiredIDs = Set(desired.map(\.subscriptionID))
            let toDelete = existing
                .map(\.subscriptionID)
                .filter { $0.hasPrefix(ownedPrefix) && !desiredIDs.contains($0) }

            if !toSave.isEmpty || !toDelete.isEmpty {
                let (saveResults, deleteResults) = try await database.modifySubscriptions(saving: toSave, deleting: toDelete)
                var failure: String?
                for (id, result) in saveResults {
                    if case .failure(let error) = result {
                        print("[Grove] Failed to save subscription \(id): \(error)")
                        failure = failure ?? "Couldn't create an alert subscription: \(describe(error))"
                    }
                }
                for (id, result) in deleteResults {
                    if case .failure(let error) = result,
                       (error as? CKError)?.code != .unknownItem {
                        print("[Grove] Failed to delete subscription \(id): \(error)")
                        failure = failure ?? "Couldn't remove an old alert subscription: \(describe(error))"
                    }
                }
                // Leave the signature unset so the next sync retries the whole diff.
                if let failure {
                    recordError(failure)
                    return
                }
            }

            defaults.set(signature, forKey: verifiedSignatureKey)
            defaults.set(Date(), forKey: verifiedAtKey)
            recordError(nil)
        } catch {
            print("[Grove] CKSubscription sync failed: \(error)")
            recordError("Couldn't reach iCloud alert subscriptions: \(describe(error))")
        }
    }

    /// Removes all of Grove's subscriptions for this iCloud account, so a deleted account
    /// stops getting friends' alerts. Throws if any couldn't be removed.
    static func deleteAll(database: CKDatabase) async throws {
        let ids = try await database.allSubscriptions()
            .map(\.subscriptionID)
            .filter { $0.hasPrefix(ownedPrefix) }
        guard !ids.isEmpty else { return }
        let (_, results) = try await database.modifySubscriptions(saving: [], deleting: ids)
        for case .failure(let error) in results.values where (error as? CKError)?.code != .unknownItem {
            throw error
        }
    }

    /// Forgets the last verified sync, so the next one checks the server again.
    static func forgetSyncState() {
        UserDefaults.standard.removeObject(forKey: verifiedSignatureKey)
        UserDefaults.standard.removeObject(forKey: verifiedAtKey)
        recordError(nil)
    }

    // MARK: - Tap Routing

    /// Where a tapped push from one of Grove's subscriptions should go. Friend-workout,
    /// seed and sunlight subscriptions are per friend, so the friend's ID is the subscription ID's suffix.
    nonisolated static func route(
        subscriptionID: String,
        recordName: String,
        recordFields: [String: Any]
    ) -> NotificationRoute? {
        if subscriptionID.hasPrefix(friendWorkoutPrefix) {
            // The record that fired is the friend's new post.
            let friendID = String(subscriptionID.dropFirst(friendWorkoutPrefix.count))
            return .post(recordName: recordName, authorID: friendID)
        }
        if let prefix = [seedPrefix, sunlightPrefix].first(where: subscriptionID.hasPrefix) {
            let friendID = String(subscriptionID.dropFirst(prefix.count))
            // Seeds and sunlight are left on your own posts. Pushes from subscriptions created before
            // the field was added to the payload don't carry it: look the seed up instead.
            if let postName = recordFields[workoutRecordNameKey] as? String, !postName.isEmpty {
                return .post(recordName: postName, authorID: nil)
            }
            return .interaction(recordName: recordName, senderID: friendID)
        }
        if subscriptionID == interactionSubscriptionID {
            // Silent today, so never tapped; if it ever carries an alert, open the post.
            if let postName = recordFields[workoutRecordNameKey] as? String, !postName.isEmpty {
                return .post(recordName: postName, authorID: nil)
            }
            return .interaction(recordName: recordName, senderID: nil)
        }
        // The self-test alert (sent from Notification Settings) just opens the app.
        return nil
    }

    // MARK: - Diagnostics

    /// The most recent sync failure on this device, kept so Notification Settings can show
    /// it (TestFlight builds have no visible console). Cleared by the next successful sync.
    static var lastSyncError: (message: String, date: Date)? {
        let defaults = UserDefaults.standard
        guard let message = defaults.string(forKey: lastErrorKey),
              let date = defaults.object(forKey: lastErrorAtKey) as? Date else { return nil }
        return (message, date)
    }

    private static func recordError(_ message: String?) {
        let defaults = UserDefaults.standard
        if let message {
            defaults.set(message, forKey: lastErrorKey)
            defaults.set(Date(), forKey: lastErrorAtKey)
        } else {
            defaults.removeObject(forKey: lastErrorKey)
            defaults.removeObject(forKey: lastErrorAtKey)
        }
    }

    /// What actually exists on the server for this user, compared to `configuration`.
    struct ServerStatus: Sendable {
        /// Friends who should have a workout alert subscription (empty when the toggle is off).
        let expectedFriendIDs: Set<String>
        /// Of those, the ones whose subscription exists with the current alert payload.
        let activeFriendIDs: Set<String>
        let selfTestActive: Bool
    }

    /// Reads the server's subscriptions. Throws when CloudKit can't be reached, so callers
    /// can show the real error rather than "0 active".
    static func serverStatus(for configuration: Configuration, database: CKDatabase) async throws -> ServerStatus {
        let existing = try await database.allSubscriptions()
        let existingByID = Dictionary(existing.map { ($0.subscriptionID, $0) }, uniquingKeysWith: { first, _ in first })
        let desired = makeSubscriptions(for: configuration)

        func isActive(_ subscription: CKSubscription) -> Bool {
            guard let current = existingByID[subscription.subscriptionID] else { return false }
            return matches(current, subscription)
        }

        var expected: Set<String> = []
        var active: Set<String> = []
        var selfTestActive = false
        for subscription in desired {
            let id = subscription.subscriptionID
            if id.hasPrefix(friendWorkoutPrefix) {
                let friendID = String(id.dropFirst(friendWorkoutPrefix.count))
                expected.insert(friendID)
                if isActive(subscription) { active.insert(friendID) }
            } else if id == selfTestSubscriptionID {
                selfTestActive = isActive(subscription)
            }
        }
        return ServerStatus(expectedFriendIDs: expected, activeFriendIDs: active, selfTestActive: selfTestActive)
    }

    /// A short, human-readable CloudKit error for the settings screen.
    static func describe(_ error: Error) -> String {
        guard let ckError = error as? CKError else { return error.localizedDescription }
        switch ckError.code {
        case .notAuthenticated: return "not signed in to iCloud on this phone"
        case .networkUnavailable, .networkFailure: return "no network connection"
        case .permissionFailure: return "iCloud denied permission (\(ckError.localizedDescription))"
        case .quotaExceeded: return "iCloud quota exceeded"
        case .requestRateLimited, .serviceUnavailable, .zoneBusy: return "iCloud is busy, try again shortly"
        case .invalidArguments, .serverRejectedRequest:
            return "iCloud rejected the request, likely a Production schema issue (\(ckError.localizedDescription))"
        default: return "\(ckError.localizedDescription) (code \(ckError.code.rawValue))"
        }
    }

    // MARK: - Desired Subscriptions

    private static func makeSubscriptions(for configuration: Configuration) -> [CKQuerySubscription] {
        var subscriptions = [
            makeInteractionSubscription(recipientID: configuration.myAppleUserID),
            makeSelfTestSubscription(recipientID: configuration.myAppleUserID),
        ]

        for friend in configuration.friends {
            if configuration.friendActivityEnabled {
                subscriptions.append(makeFriendWorkoutSubscription(friend: friend))
            }
            if configuration.seedsEnabled {
                subscriptions.append(makeSeedSubscription(friend: friend, recipientID: configuration.myAppleUserID))
            }
            if configuration.sunlightEnabled {
                subscriptions.append(makeSunlightSubscription(friend: friend, recipientID: configuration.myAppleUserID))
            }
        }
        return subscriptions
    }

    private static func makeInteractionSubscription(recipientID: String) -> CKQuerySubscription {
        let predicate = NSPredicate(format: "recipientID == %@", recipientID)
        let subscription = CKQuerySubscription(
            recordType: "Interaction",
            predicate: predicate,
            subscriptionID: interactionSubscriptionID,
            options: [.firesOnRecordCreation]
        )
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true
        // No desiredKeys: PushNotificationHandler only checks which subscription fired.
        // Asking for six fields made CloudKit reject it ("notification additional fields
        // limit exceeded").
        subscription.notificationInfo = info
        return subscription
    }

    /// Visible push for test records sent from Notification Settings. `message` carries the
    /// sender's name, so a test from a friend says who sent it.
    private static func makeSelfTestSubscription(recipientID: String) -> CKQuerySubscription {
        let predicate = NSPredicate(
            format: "recipientID == %@ AND type == %@",
            recipientID, testInteractionType
        )
        let subscription = CKQuerySubscription(
            recordType: "Interaction",
            predicate: predicate,
            subscriptionID: selfTestSubscriptionID,
            options: [.firesOnRecordCreation]
        )
        let info = CKSubscription.NotificationInfo()
        info.title = "Grove test alert"
        info.alertLocalizationKey = testAlertKey
        info.alertLocalizationArgs = ["message"]
        info.soundName = "default"
        subscription.notificationInfo = info
        return subscription
    }

    private static func makeFriendWorkoutSubscription(friend: Friend) -> CKQuerySubscription {
        let predicate = NSPredicate(format: "userID == %@", friend.id)
        let subscription = CKQuerySubscription(
            recordType: "SharedWorkout",
            predicate: predicate,
            subscriptionID: friendWorkoutPrefix + friend.id,
            options: [.firesOnRecordCreation]
        )
        let info = CKSubscription.NotificationInfo()
        info.title = friend.name
        info.alertLocalizationKey = friendWorkoutAlertKey
        info.alertLocalizationArgs = ["workoutName"]
        info.soundName = "default"
        subscription.notificationInfo = info
        return subscription
    }

    private static func makeSeedSubscription(friend: Friend, recipientID: String) -> CKQuerySubscription {
        makeInteractionAlert(
            type: .seed, idPrefix: seedPrefix, alertKey: seedAlertKey, alertArgs: ["message"],
            friend: friend, recipientID: recipientID
        )
    }

    private static func makeSunlightSubscription(friend: Friend, recipientID: String) -> CKQuerySubscription {
        makeInteractionAlert(
            type: .sunlight, idPrefix: sunlightPrefix, alertKey: sunlightAlertKey, alertArgs: nil,
            friend: friend, recipientID: recipientID
        )
    }

    /// A visible push for one kind of interaction from one friend.
    private static func makeInteractionAlert(
        type: InteractionType, idPrefix: String, alertKey: String, alertArgs: [String]?,
        friend: Friend, recipientID: String
    ) -> CKQuerySubscription {
        let predicate = NSPredicate(
            format: "recipientID == %@ AND senderID == %@ AND type == %@",
            recipientID, friend.id, type.rawValue
        )
        let subscription = CKQuerySubscription(
            recordType: "Interaction",
            predicate: predicate,
            subscriptionID: idPrefix + friend.id,
            options: [.firesOnRecordCreation]
        )
        let info = CKSubscription.NotificationInfo()
        info.title = friend.name
        info.alertLocalizationKey = alertKey
        info.alertLocalizationArgs = alertArgs
        info.soundName = "default"
        // Lets a tap open the post it was left on without a CloudKit fetch.
        info.desiredKeys = [workoutRecordNameKey]
        subscription.notificationInfo = info
        return subscription
    }

    /// Whether a server subscription already matches the desired one. Subscription IDs
    /// encode the record type and friend, so comparing the alert payload is enough to
    /// catch renamed friends and silent → visible migrations.
    private static func matches(_ current: CKSubscription, _ desired: CKSubscription) -> Bool {
        let a = current.notificationInfo
        let b = desired.notificationInfo
        return a?.title == b?.title
            && a?.alertLocalizationKey == b?.alertLocalizationKey
            && (a?.alertLocalizationArgs ?? []) == (b?.alertLocalizationArgs ?? [])
            && a?.soundName == b?.soundName
            && a?.shouldSendContentAvailable == b?.shouldSendContentAvailable
            && (a?.desiredKeys ?? []) == (b?.desiredKeys ?? [])
    }
}
