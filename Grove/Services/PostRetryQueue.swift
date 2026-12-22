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

/// Uploads posts and retries the ones that fail.
///
/// - Transient failures (network, iCloud busy or not signed in yet) retry with backoff while
///   the app is open, and straight away when the app becomes active or the network returns.
/// - Permanent failures, or `maxAutoAttempts` transient ones, wait for the Retry button on
///   the workout's detail screen or the feed.
/// - Never double-posts: each workout's post has a deterministic record ID, so a retry
///   racing a slow success fails with `serverRecordChanged`, which counts as posted, and
///   only one attempt per workout runs at a time.
@MainActor @Observable
final class PostRetryQueue {
    private(set) var pending: [UUID: PendingPost] = PostRetryQueue.load()
    /// Workouts uploading right now.
    private(set) var inFlight: Set<UUID> = []

    @ObservationIgnored weak var service: CloudKitSocialService?
    @ObservationIgnored private var modelContainer: ModelContainer?
    @ObservationIgnored private var wakeTask: Task<Void, Never>?

    private static let storageKey = "grove_pendingPosts"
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
    /// still auto-retrying, without waiting out its backoff.
    func retryWaiting() {
        for entry in pending.values where !entry.needsManualRetry && !inFlight.contains(entry.workoutID) {
            Task { await attempt(entry.workoutID) }
        }
    }

    /// Stops tracking a workout that was deleted.
    func forget(_ workoutID: UUID) {
        guard pending.removeValue(forKey: workoutID) != nil else { return }
        persist()
    }

    /// Drops every queued post: the account they belong to was deleted.
    func clear() {
        wakeTask?.cancel()
        wakeTask = nil
        pending = [:]
        persist()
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
            pending[workoutID] = nil
            persist()
            if let targetID = current.sunlightTargetID, let recipientID = current.sunlightRecipientID {
                _ = await service.sendSunlight(to: targetID, recipientID: recipientID, fromWorkoutRecordName: recordName)
            }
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

    /// 30s, 1m, 2m, 4m … capped at 30 minutes.
    private static func backoff(after attempts: Int) -> TimeInterval {
        min(30 * pow(2, Double(max(attempts - 1, 0))), 30 * 60)
    }

    /// Sleeps until the earliest auto-retry is due, then retries what's due. Only runs
    /// while the app is alive; launches and foregrounds call `retryWaiting()` too.
    private func scheduleWake() {
        wakeTask?.cancel()
        let waiting = pending.values.filter { !$0.needsManualRetry }
        guard let next = waiting.map(\.nextAttemptAt).min() else { return }
        wakeTask = Task { [weak self] in
            let delay = max(next.timeIntervalSinceNow, 1)
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            for entry in self.pending.values
            where !entry.needsManualRetry && entry.nextAttemptAt <= Date() && !self.inFlight.contains(entry.workoutID) {
                Task { await self.attempt(entry.workoutID) }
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
    #endif
}
