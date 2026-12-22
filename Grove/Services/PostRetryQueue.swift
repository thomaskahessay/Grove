import CloudKit
import Foundation
import SwiftData

/// A workout that should be on the feed but isn't yet. Saved to UserDefaults so it
/// survives the app being killed mid-upload or restarted after a failure.
struct PendingPost: Codable, Identifiable, Sendable {
    let workoutID: UUID
    /// Shown in the failed state without loading the workout.
    var workoutName: String
    var prExerciseNames: [String]
    /// Sunlight picked on the summary screen; it can only be sent from the posted workout.
    var sunlightTargetID: String?
    var sunlightRecipientID: String?
    var attempts: Int = 0
    var nextAttemptAt: Date = .distantPast
    var lastError: String?
    /// Auto-retry gave up (a permanent error, or too many tries): only Retry sends it.
    var needsManualRetry = false

    var id: UUID { workoutID }
    /// At least one attempt failed, so the user should see it.
    var hasFailed: Bool { attempts > 0 }
}

/// Sunlight picked on the summary screen whose workout is posted but which hasn't reached
/// the friend yet. Saved like `PendingPost`, so it survives the app being closed.
struct PendingSunlight: Codable, Sendable {
    /// The post that earned it.
    let sourcePostID: String
    let targetPostID: String
    let recipientID: String
    var attempts: Int = 0
    var nextAttemptAt: Date = .distantPast
}

/// Uploads posts, and the sunlight sent with them, and retries the ones that fail.
///
/// - Transient failures (network, iCloud busy or not signed in yet) retry with backoff while
///   the app is open, and straight away when the app becomes active or the network returns.
/// - Permanent failures, or `maxAutoAttempts` transient ones, wait for the Retry button on
///   the workout's detail screen or the feed.
/// - Never double-posts: each workout's post has a deterministic record ID, so a retry
///   racing a slow success fails with `serverRecordChanged`, which counts as posted, and
///   only one attempt per workout runs at a time.
/// - Sunlight retries by itself until it arrives, with no Retry button: its workout is
///   already on the feed. Its record ID is deterministic too, so it's never sent twice.
@MainActor @Observable
final class PostRetryQueue {
    private(set) var pending: [UUID: PendingPost] = PostRetryQueue.load()
    /// Workouts uploading right now.
    private(set) var inFlight: Set<UUID> = []
    /// Sunlight waiting to be sent, by the post that earned it.
    private var pendingSunlight: [String: PendingSunlight] = PostRetryQueue.loadSunlight()
    @ObservationIgnored private var sunlightInFlight: Set<String> = []

    @ObservationIgnored weak var service: CloudKitSocialService?
    @ObservationIgnored private var modelContainer: ModelContainer?
    @ObservationIgnored private var wakeTask: Task<Void, Never>?

    private static let storageKey = "grove_pendingPosts"
    private static let sunlightStorageKey = "grove_pendingSunlight"
    private static let maxAutoAttempts = 8

    /// Called once from `GroveApp.init` with the app's container (where the workouts are).
    func configure(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
    }

    /// Posts that have failed at least once, for the feed's banner.
    var failedPosts: [PendingPost] {
        pending.values.filter(\.hasFailed).sorted { $0.workoutName < $1.workoutName }
    }

    func entry(for workoutID: UUID) -> PendingPost? { pending[workoutID] }
    func isPosting(_ workoutID: UUID) -> Bool { inFlight.contains(workoutID) }
    /// This post's sunlight is promised to someone, so it can't be offered again.
    func isSendingSunlight(from postID: String) -> Bool { pendingSunlight[postID] != nil }

    // MARK: - Posting

    /// Queues the workout's post and tries it now. Returns the post's record name once
    /// it's on the feed, or nil if this attempt failed (it stays queued).
    @discardableResult
    func post(
        _ workout: Workout,
        prExerciseNames: Set<String>,
        sunlightTarget: (postID: String, recipientID: String)? = nil
    ) async -> String? {
        var entry = pending[workout.id] ?? PendingPost(
            workoutID: workout.id,
            workoutName: workout.name,
            prExerciseNames: []
        )
        entry.workoutName = workout.name
        entry.prExerciseNames = Array(prExerciseNames)
        if let sunlightTarget {
            entry.sunlightTargetID = sunlightTarget.postID
            entry.sunlightRecipientID = sunlightTarget.recipientID
        }
        entry.needsManualRetry = false
        pending[workout.id] = entry
        // Saved before uploading, so a kill mid-upload still retries on next launch.
        persist()
        return await attempt(workout.id)
    }

    /// The Retry button: tries now, whatever the backoff, and restarts auto-retry.
    func retry(_ workoutID: UUID) {
        guard var entry = pending[workoutID] else { return }
        entry.attempts = 0
        entry.needsManualRetry = false
        pending[workoutID] = entry
        persist()
        Task { await attempt(workoutID) }
    }

    /// Conditions changed (app became active, network returned): retry every post that is
    /// still auto-retrying, and any waiting sunlight, without waiting out the backoff.
    func retryWaiting() {
        for entry in pending.values where !entry.needsManualRetry && !inFlight.contains(entry.workoutID) {
            Task { await attempt(entry.workoutID) }
        }
        for source in pendingSunlight.keys {
            Task { await retrySunlight(from: source) }
        }
    }

    /// Stops tracking a workout that was deleted.
    func forget(_ workoutID: UUID) {
        guard pending.removeValue(forKey: workoutID) != nil else { return }
        persist()
    }

    /// Drops every queued post and sunlight: the account they belong to was deleted.
    func clear() {
        wakeTask?.cancel()
        wakeTask = nil
        pending = [:]
        pendingSunlight = [:]
        persist()
        persistSunlight()
    }

    @discardableResult
    private func attempt(_ workoutID: UUID) async -> String? {
        guard !inFlight.contains(workoutID), let entry = pending[workoutID],
              let service, !service.isDeletingAccount else { return nil }
        guard let context = modelContainer?.mainContext else { return nil }

        let descriptor = FetchDescriptor<Workout>(predicate: #Predicate { $0.id == workoutID })
        guard let fetched = try? context.fetch(descriptor) else { return nil }  // a fetch error isn't "deleted"
        guard let workout = fetched.first, workout.isShared else {
            // Deleted, or unshared: nothing to post.
            forget(workoutID)
            return nil
        }

        inFlight.insert(workoutID)
        defer { inFlight.remove(workoutID) }

        if service.currentUserID == nil,
           let user = try? context.fetch(FetchDescriptor<User>()).first {
            await service.bootstrapIfNeeded(appleUserID: user.appleUserID)
        }

        let result = await service.uploadPost(workout, prExerciseNames: Set(entry.prExerciseNames))
        // Re-read: `post()` may have updated the entry (e.g. new sunlight) meanwhile.
        guard var current = pending[workoutID] else { return nil }

        switch result {
        case .posted(let recordName):
            // Queued before the post is dropped, so a kill in between can't lose it.
            if let targetID = current.sunlightTargetID, let recipientID = current.sunlightRecipientID {
                pendingSunlight[recordName] = PendingSunlight(
                    sourcePostID: recordName, targetPostID: targetID, recipientID: recipientID
                )
                persistSunlight()
            }
            pending[workoutID] = nil
            persist()
            await sendSunlight(from: recordName)
            await service.checkAvailableSunlight()
            if let user = try? context.fetch(FetchDescriptor<User>()).first {
                await service.updateMyStats(user: user)
            }
            await service.fetchFeed()
            scheduleWake()
            return recordName

        case .failed(let failure):
            current.attempts += 1
            current.lastError = failure.message
            if failure.isTransient && current.attempts < Self.maxAutoAttempts {
                current.nextAttemptAt = Date().addingTimeInterval(failure.retryAfter ?? Self.backoff(after: current.attempts))
            } else {
                current.needsManualRetry = true
            }
            pending[workoutID] = current
            persist()
            print("[Grove] Post upload failed (attempt \(current.attempts), transient: \(failure.isTransient)): \(failure.message)")
            scheduleWake()
            return nil
        }
    }

    // MARK: - Sunlight

    /// Tries one waiting sunlight. It stays queued after a temporary failure.
    private func sendSunlight(from source: String) async {
        guard !sunlightInFlight.contains(source), let entry = pendingSunlight[source],
              let service, !service.isDeletingAccount else { return }
        sunlightInFlight.insert(source)
        defer { sunlightInFlight.remove(source) }

        let result = await service.deliverSunlight(
            to: entry.targetPostID, recipientID: entry.recipientID, fromWorkoutRecordName: source
        )
        // Cleared meanwhile: the account was deleted.
        guard var current = pendingSunlight[source] else { return }

        if case .failed(let failure) = result, failure.isTransient {
            current.attempts += 1
            // Never sooner than the backoff: iCloud asks for 3 seconds when signed out, and
            // unlike posts this has no attempt limit.
            let wait = max(failure.retryAfter ?? 0, Self.backoff(after: current.attempts))
            current.nextAttemptAt = Date().addingTimeInterval(wait)
            pendingSunlight[source] = current
            print("[Grove] Sunlight failed (attempt \(current.attempts)), will retry: \(failure.message)")
        } else {
            pendingSunlight[source] = nil
            if case .failed(let failure) = result {
                service.error = "Could not send sunlight: \(failure.message)"
            }
        }
        persistSunlight()
    }

    /// A later try, on its own rather than straight after its post.
    private func retrySunlight(from source: String) async {
        guard let service, !service.isDeletingAccount, !sunlightInFlight.contains(source) else { return }
        if service.currentUserID == nil, let context = modelContainer?.mainContext,
           let user = try? context.fetch(FetchDescriptor<User>()).first {
            await service.bootstrapIfNeeded(appleUserID: user.appleUserID)
        }
        await sendSunlight(from: source)
        await service.checkAvailableSunlight()
        scheduleWake()
    }

    /// 30s, 1m, 2m, 4m … capped at 30 minutes.
    private static func backoff(after attempts: Int) -> TimeInterval {
        min(30 * pow(2, Double(max(attempts - 1, 0))), 30 * 60)
    }

    /// Sleeps until the earliest auto-retry is due, then retries what's due. Only runs
    /// while the app is alive; launches and foregrounds call `retryWaiting()` too.
    private func scheduleWake() {
        wakeTask?.cancel()
        let waiting = pending.values.filter { !$0.needsManualRetry }
        // Not what's sending right now: it schedules its own next try if it fails.
        let waitingSunlight = pendingSunlight.values.filter { !sunlightInFlight.contains($0.sourcePostID) }
        let due = waiting.map(\.nextAttemptAt) + waitingSunlight.map(\.nextAttemptAt)
        guard let next = due.min() else { return }
        wakeTask = Task { [weak self] in
            let delay = max(next.timeIntervalSinceNow, 1)
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            for entry in self.pending.values
            where !entry.needsManualRetry && entry.nextAttemptAt <= Date() && !self.inFlight.contains(entry.workoutID) {
                Task { await self.attempt(entry.workoutID) }
            }
            for entry in self.pendingSunlight.values where entry.nextAttemptAt <= Date() {
                Task { await self.retrySunlight(from: entry.sourcePostID) }
            }
        }
    }

    // MARK: - Storage

    private func persist() {
        let entries = Array(pending.values)
        if entries.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.storageKey)
        } else if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    private static func load() -> [UUID: PendingPost] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let entries = try? JSONDecoder().decode([PendingPost].self, from: data) else { return [:] }
        return Dictionary(entries.map { ($0.workoutID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func persistSunlight() {
        let entries = Array(pendingSunlight.values)
        if entries.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.sunlightStorageKey)
        } else if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.sunlightStorageKey)
        }
    }

    private static func loadSunlight() -> [String: PendingSunlight] {
        guard let data = UserDefaults.standard.data(forKey: sunlightStorageKey),
              let entries = try? JSONDecoder().decode([PendingSunlight].self, from: data) else { return [:] }
        return Dictionary(entries.map { ($0.sourcePostID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Debug

    #if DEBUG
    /// Launch arguments to exercise the failure paths in a simulator:
    /// `-GroveFailPostsTransient` (network failure) or `-GroveFailPostsPermanent`
    /// (CloudKit rejected the request). Throws before anything reaches CloudKit.
    /// `-GroveFakePostSuccess` (in `uploadPost`) reports success without uploading.
    nonisolated static func debugFailureIfRequested() throws {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-GroveFailPostsTransient") {
            throw CKError(.networkFailure)
        }
        if arguments.contains("-GroveFailPostsPermanent") {
            throw CKError(.serverRejectedRequest)
        }
    }

    /// The same for sunlight: `-GroveFailSunlight` (network failure), or
    /// `-GroveFakeSunlightSuccess`, which reports success without sending.
    nonisolated static func debugFakeSunlight() throws -> Bool {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-GroveFailSunlight") { throw CKError(.networkFailure) }
        return arguments.contains("-GroveFakeSunlightSuccess")
    }
    #endif
}
