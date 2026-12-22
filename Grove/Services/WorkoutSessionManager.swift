import SwiftUI
import SwiftData
import WidgetKit

@MainActor
@Observable
class WorkoutSessionManager {
    var activeWorkout: Workout?
    var isMinimized: Bool = false
    var isFullScreenPresented: Bool = false

    // Summary state
    var completedWorkout: Workout?
    var showingSummary: Bool = false
    var newPRs: [PRDetectionService.PRResult] = []
    var newAchievements: [AchievementService.AchievementResult] = []

    // HealthKit connect state
    var showingHealthKitConnect: Bool = false
    var pendingHealthKitWorkout: Workout?

    // Streak moment state
    var showingStreakMoment: Bool = false
    var streakMomentData: StreakMomentData?

    // Streak & plan linking
    var user: User?
    var onWorkoutCompleted: ((Workout) -> Void)?

    // Rest timer — tracked as a wall-clock end date so it stays accurate while the
    // app is backgrounded or the workout is minimized.
    private(set) var restTimerEndDate: Date?
    private(set) var restTimerSetID: UUID?
    private(set) var restTimerTotalSeconds: Int = 0
    private var restTimerExerciseLogID: UUID?
    private var restTimerTask: Task<Void, Never>?

    var hasActiveWorkout: Bool {
        activeWorkout != nil && activeWorkout?.completedAt == nil
    }

    var workoutProgress: String {
        guard let workout = activeWorkout else { return "" }
        let completed = workout.exercises.filter { $0.status == .completed }.count
        let total = workout.exercises.count
        return "\(completed)/\(total) exercises"
    }

    var workoutProgressFraction: Double {
        guard let workout = activeWorkout, workout.exercises.count > 0 else { return 0 }
        let completed = workout.exercises.filter { $0.status == .completed || $0.status == .skipped }.count
        return Double(completed) / Double(workout.exercises.count)
    }

    func startWorkout(_ workout: Workout) {
        activeWorkout = workout
        isMinimized = false
        isFullScreenPresented = true
    }

    /// Checks for an incomplete workout (no completedAt) and resumes it as minimized.
    /// Only resumes workouts started within the last 24 hours; older ones are cleaned up.
    func resumeIncompleteWorkout(context: ModelContext) {
        guard activeWorkout == nil else { return }
        let descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate<Workout> { $0.completedAt == nil },
            sortBy: [SortDescriptor(\Workout.startedAt, order: .reverse)]
        )
        guard let incompleteWorkouts = try? context.fetch(descriptor) else { return }

        let cutoff = Date().addingTimeInterval(-24 * 60 * 60)

        // Separate fresh from stale before any deletion to avoid accessing deleted objects
        let freshWorkouts = incompleteWorkouts.filter { $0.startedAt >= cutoff }
        let staleWorkouts = incompleteWorkouts.filter { $0.startedAt < cutoff }

        // Clean up old abandoned workouts
        for workout in staleWorkouts {
            for exerciseLog in workout.exercises {
                for setLog in exerciseLog.sets {
                    context.delete(setLog)
                }
                context.delete(exerciseLog)
            }
            context.delete(workout)
        }
        do {
            try context.save()
        } catch {
            print("[Grove] ERROR: Failed to save after cleaning up stale workouts: \(error)")
        }

        // Resume the most recent fresh workout if it has exercises
        guard let recent = freshWorkouts.first,
              !recent.exercises.isEmpty else { return }
        activeWorkout = recent
        isMinimized = true
        isFullScreenPresented = false
    }

    func minimizeWorkout() {
        isMinimized = true
        isFullScreenPresented = false
    }

    func expandWorkout() {
        isMinimized = false
        isFullScreenPresented = true
    }

    // MARK: - Rest Timer

    var isRestTimerRunning: Bool { restTimerEndDate != nil }

    func restTimerRemaining(at date: Date = Date()) -> Int {
        guard let end = restTimerEndDate else { return 0 }
        return max(0, Int(end.timeIntervalSince(date).rounded(.up)))
    }

    func startRestTimer(afterSetID setID: UUID, seconds: Int, exerciseLogID: UUID) {
        restTimerSetID = setID
        restTimerTotalSeconds = seconds
        restTimerExerciseLogID = exerciseLogID
        setRestTimerEnd(Date().addingTimeInterval(TimeInterval(seconds)))
    }

    func adjustRestTimer(by delta: Int) {
        guard let end = restTimerEndDate else { return }
        let newEnd = max(Date(), end.addingTimeInterval(TimeInterval(delta)))
        restTimerTotalSeconds = max(0, restTimerTotalSeconds + delta)
        setRestTimerEnd(newEnd)
    }

    func cancelRestTimer() {
        restTimerTask?.cancel()
        restTimerTask = nil
        restTimerEndDate = nil
        restTimerSetID = nil
        restTimerExerciseLogID = nil
        NotificationService.shared.cancelRestTimerNotification()
    }

    /// Rewords the pending alert when the plan changes mid-rest, e.g. adding a set
    /// after what was the last one.
    func refreshRestTimerNotification() {
        guard let end = restTimerEndDate else { return }
        NotificationService.shared.scheduleRestTimerNotification(at: end, body: restCompleteMessage)
    }

    /// Reads the set state rather than `ExerciseLog.status`, which only updates after
    /// the timer starts.
    private var restCompleteMessage: String {
        let exercises = activeWorkout?.exercises ?? []
        let resting = exercises.first { $0.id == restTimerExerciseLogID }

        if let resting, resting.status != .skipped {
            let name = resting.exercise?.name ?? "this exercise"
            let setsLeft = resting.sets.filter { !$0.isCompleted }.count
            if setsLeft == 1 { return "Last set of \(name)." }
            if setsLeft > 1 { return "Time for your next set of \(name)." }
        }

        // Wraps around to exercises passed over earlier in the workout
        let unfinished = exercises
            .filter { $0.status != .skipped && $0.sets.contains { !$0.isCompleted } }
            .sorted { $0.orderIndex < $1.orderIndex }
        let restingIndex = resting?.orderIndex ?? -1
        guard let next = unfinished.first(where: { $0.orderIndex > restingIndex }) ?? unfinished.first else {
            return "That was your last set. Finish up and save your workout."
        }
        return "Up next: \(next.exercise?.name ?? "your next exercise")."
    }

    private func setRestTimerEnd(_ end: Date) {
        restTimerEndDate = end
        NotificationService.shared.scheduleRestTimerNotification(at: end, body: restCompleteMessage)

        restTimerTask?.cancel()
        restTimerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self, self.restTimerEndDate == end else { return }
            // If the app was suspended past the end, the notification already alerted the user.
            if Date().timeIntervalSince(end) < 2 {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            withAnimation(.easeInOut(duration: 0.3)) {
                self.cancelRestTimer()
            }
        }
    }

    func endWorkout(context: ModelContext? = nil) {
        cancelRestTimer()
        activeWorkout?.completedAt = Date()

        // Link workout to user (needed for achievement/PR tracking via user.workouts)
        if activeWorkout?.user == nil {
            activeWorkout?.user = user
        }

        // Mark any in-progress exercises as completed
        if let exercises = activeWorkout?.exercises {
            for exercise in exercises {
                if exercise.status == .inProgress {
                    exercise.status = .completed
                }
            }
        }

        // Capture pre-workout stage before updating streak
        let preWorkoutStage = user.map { PlantStage.from(streak: $0.currentStreak) }

        // Persist immediately so recalculateStreak sees the new workout in its fetch
        if let context = context {
            do {
                try context.save()
            } catch {
                print("[Grove] ERROR: Failed to save workout completion: \(error)")
            }
        }

        if let user = user, let context = context {
            let allWorkouts = (try? context.fetch(FetchDescriptor<Workout>())) ?? []
            let completedWorkouts = allWorkouts.filter { $0.completedAt != nil }
            let allPlans = (try? context.fetch(FetchDescriptor<WorkoutPlan>())) ?? []
            StreakManager.recalculateStreak(for: user, workouts: completedWorkouts, plans: allPlans)
            if user.currentStreak > 0 {
                user.isStreakWilted = false
            }

            // Persist streak before PR/achievement detection so it's not lost if app exits
            do {
                try context.save()
            } catch {
                print("[Grove] ERROR: Failed to save streak update: \(error)")
            }
        }

        let postWorkoutStage = user.map { PlantStage.from(streak: $0.currentStreak) }

        // Build streak moment data
        if let pre = preWorkoutStage, let post = postWorkoutStage, let user = user {
            let isStageUp = post.rawValue > pre.rawValue
            streakMomentData = StreakMomentData(
                streak: user.currentStreak,
                isStageUp: isStageUp,
                previousStage: pre,
                currentStage: post,
                isWilted: false,
                style: user.plantStyle
            )
        }

        // Detect PRs
        if let workout = activeWorkout, let user = user, let context = context {
            newPRs = PRDetectionService.detectAndSavePRs(for: workout, user: user, context: context)
        } else {
            newPRs = []
        }

        // Detect achievements
        if let user = user, let context = context {
            newAchievements = AchievementService.checkAndAwardAchievements(
                for: user, context: context, newPRs: newPRs
            )
        } else {
            newAchievements = []
        }

        // Store completed workout for summary
        completedWorkout = activeWorkout

        // Notify callback for plan linking
        if let workout = activeWorkout {
            onWorkoutCompleted?(workout)
        }

        activeWorkout = nil
        isMinimized = false
        isFullScreenPresented = false

        // Refresh widgets with updated streak/plan data
        WidgetCenter.shared.reloadAllTimelines()

        // Cancel abandoned workout notification since workout is now complete
        NotificationService.shared.cancelAbandonedWorkoutReminder()

        // Delay presentation until fullScreenCover dismissal completes.
        // SwiftUI crashes if a sheet is presented while a fullScreenCover is being dismissed.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            if HealthKitManager.shared.isAuthorized,
               let workout = self.completedWorkout,
               let endDate = workout.completedAt {
                // Check for matches before showing the sheet to avoid blank flash
                Task {
                    let matches = await HealthKitManager.shared.findOverlappingWorkouts(
                        workoutStart: workout.startedAt,
                        workoutEnd: endDate
                    )
                    if matches.isEmpty {
                        self.showingSummary = true
                    } else {
                        self.pendingHealthKitWorkout = workout
                        self.showingHealthKitConnect = true
                    }
                }
            } else {
                self.showingSummary = true
            }
        }
    }

    func finishHealthKitConnect() {
        showingHealthKitConnect = false
        pendingHealthKitWorkout = nil

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            self.showingSummary = true
        }
    }

    func dismissSummary() {
        showingSummary = false
        completedWorkout = nil
        newAchievements = []

        // Chain streak moment after summary dismisses
        if streakMomentData != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.showingStreakMoment = true
            }
        }
    }

    func dismissStreakMoment() {
        showingStreakMoment = false
        streakMomentData = nil

        // Update last seen plant stage
        if let user = user {
            user.lastSeenPlantStage = PlantStage.from(streak: user.currentStreak).rawValue
        }
    }

    // MARK: - Shared Workout Creation

    /// Creates and starts a workout from a template, with auto-fill from last session.
    /// Used by FAB menu, HomeView today card, and QuickStartSection template buttons.
    static func createAndStartWorkout(
        from template: WorkoutTemplate,
        allExercises: [Exercise],
        context: ModelContext,
        sessionManager: WorkoutSessionManager
    ) {
        let exercises = template.exerciseIDs.compactMap { id in
            allExercises.first { $0.id == id }
        }
        guard !exercises.isEmpty else { return }

        let workout = buildWorkout(
            name: template.name,
            template: template,
            exercises: exercises,
            defaultSets: template.defaultSets,
            defaultReps: template.defaultReps,
            context: context
        )

        template.usageCount += 1
        template.lastUsedDate = Date()

        do {
            try context.save()
        } catch {
            print("[Grove] ERROR: Failed to save new workout: \(error)")
        }

        sessionManager.startWorkout(workout)
    }

    /// Starts a new workout with the same exercises, in the same order, as a past one.
    /// Skipped exercises are left out; sets and weights auto-fill from each exercise's latest session.
    static func repeatWorkout(
        _ past: Workout,
        context: ModelContext,
        sessionManager: WorkoutSessionManager
    ) {
        let pastLogs = past.exercises
            .filter { $0.status != .skipped }
            .sorted { $0.orderIndex < $1.orderIndex }
        let exercises = pastLogs.compactMap(\.exercise)
        guard !exercises.isEmpty else { return }

        let workout = buildWorkout(
            name: past.name,
            template: past.templateUsed,
            exercises: exercises,
            defaultSets: past.templateUsed?.defaultSets ?? 3,
            defaultReps: pastLogs.first?.targetReps ?? past.templateUsed?.defaultReps ?? 10,
            context: context
        )

        do {
            try context.save()
        } catch {
            print("[Grove] ERROR: Failed to save repeated workout: \(error)")
        }

        sessionManager.startWorkout(workout)
    }

    /// A completed set from a past session.
    typealias LoggedSet = (weight: Double?, reps: Int?, modifier: BodyweightModifier, isWarmup: Bool)

    /// Inserts a new workout with exercise and set logs pre-filled from each exercise's last
    /// session, plus progression nudges or a plateau deload suggestion. Does not save.
    static func buildWorkout(
        name: String,
        template: WorkoutTemplate?,
        exercises: [Exercise],
        defaultSets: Int,
        defaultReps: Int,
        context: ModelContext
    ) -> Workout {
        let workout = Workout(name: name, templateUsed: template)
        context.insert(workout)

        for (index, exercise) in exercises.enumerated() {
            let exerciseLog = ExerciseLog(
                exercise: exercise,
                orderIndex: index,
                targetReps: defaultReps
            )
            exerciseLog.workout = workout
            context.insert(exerciseLog)
            prefillSets(of: exerciseLog, for: exercise, defaultSets: defaultSets, context: context)
        }

        return workout
    }

    /// Fills an empty exercise log with sets from the exercise's last session, plus its
    /// progression nudges or plateau deload suggestion. Does not save.
    static func prefillSets(
        of exerciseLog: ExerciseLog,
        for exercise: Exercise,
        defaultSets: Int,
        context: ModelContext
    ) {
        let history = getExerciseHistory(exercise, context: context, sessionCount: 2)
        let lastSets = history.first ?? []
        let numberOfSets = lastSets.isEmpty ? defaultSets : lastSets.count
        let workingHistory = history.map { session in session.filter { !$0.isWarmup } }

        exerciseLog.targetSets = lastSets.isEmpty ? defaultSets : workingHistory[0].count
        // A plateau replaces the usual "add weight" nudge with a lighter-week suggestion
        exerciseLog.deloadSuggestedWeight = stallDeloadWeight(for: exercise, context: context)

        let isBodyweight = exercise.isBodyweight
        let isMetric = usesMetric(context: context)
        var workingSetPosition = 0
        for setNumber in 1...numberOfSets {
            let lastSetData = lastSets.indices.contains(setNumber - 1) ? lastSets[setNumber - 1] : nil
            // For bodyweight exercises: use last session's modifier if available, otherwise default to .bodyweight
            let modifier: BodyweightModifier = {
                if !isBodyweight { return .none }
                if let lastMod = lastSetData?.modifier, lastMod != .none { return lastMod }
                return .bodyweight
            }()
            let setLog = SetLog(
                setNumber: setNumber,
                weight: modifier == .bodyweight ? nil : lastSetData?.weight,
                reps: lastSetData?.reps,
                bodyweightModifier: modifier
            )
            setLog.lastSessionWeight = lastSetData?.weight
            setLog.lastSessionReps = lastSetData?.reps
            setLog.isWarmup = lastSetData?.isWarmup ?? false
            if !setLog.isWarmup {
                if exerciseLog.deloadSuggestedWeight == nil {
                    let nudge = computeNudge(
                        forSetPosition: workingSetPosition,
                        history: workingHistory,
                        increment: weightIncrement(isCompound: exercise.isCompound, isMetric: isMetric)
                    )
                    setLog.suggestedWeight = nudge.weight
                    setLog.suggestedReps = nudge.reps
                }
                workingSetPosition += 1
            }
            setLog.exerciseLog = exerciseLog
            exerciseLog.sets.append(setLog)
            context.insert(setLog)
        }
    }

    // MARK: - Plateau Detection

    /// How far back the three sessions compared for a plateau may reach.
    private static let plateauWindowDays = 42

    /// Returns a ~90% "lighter week" weight when an exercise's best working set hasn't
    /// improved across its last three sessions, or nil if it's still progressing.
    static func stallDeloadWeight(for exercise: Exercise, context: ModelContext) -> Double? {
        guard !exercise.isBodyweight else { return nil }

        // Only recent sessions count: coming back weaker after a break isn't a plateau
        let windowStart = Calendar.current.date(byAdding: .day, value: -plateauWindowDays, to: .now) ?? .distantPast
        let recentLogs = completedLogs(for: exercise, context: context)
            .prefix(3)
            .filter { ($0.workout?.completedAt ?? .distantPast) >= windowStart }
        let bests = recentLogs.map(bestWorkingSet(in:))
        guard bests.count == 3,
              let recent = bests[0], let middle = bests[1], let oldest = bests[2] else { return nil }

        // Progress is a heavier top set or a better estimated 1RM. Weight alone matters
        // because adding weight usually costs reps, which Epley scores as a regression.
        let baseline = estimatedOneRM(oldest)
        let progressed = [recent, middle].contains {
            $0.weight > oldest.weight || estimatedOneRM($0) > baseline
        }
        guard !progressed else { return nil }

        // A lighter session in the window means they already deloaded (or had an off
        // day); give them a full run back at working weight before flagging again
        guard recent.weight >= oldest.weight * 0.95,
              middle.weight >= oldest.weight * 0.95 else { return nil }

        let increment = weightIncrement(isCompound: exercise.isCompound, isMetric: usesMetric(context: context))
        let deload = (recent.weight * 0.9 / increment).rounded() * increment
        return deload > 0 && deload < recent.weight ? deload : nil
    }

    /// Smallest sensible jump for nudges and deload rounding, in the user's units.
    private static func weightIncrement(isCompound: Bool, isMetric: Bool) -> Double {
        if isMetric { return isCompound ? 2.5 : 1.25 }
        return isCompound ? 5.0 : 2.5
    }

    private static func usesMetric(context: ModelContext) -> Bool {
        (try? context.fetch(FetchDescriptor<User>()))?.first?.preferredUnits == .metric
    }

    /// Heaviest completed working set (ties broken by reps).
    private static func bestWorkingSet(in log: ExerciseLog) -> (weight: Double, reps: Int)? {
        log.sets
            .filter { $0.isCompleted && !$0.isWarmup && $0.bodyweightModifier != .assisted }
            .compactMap { set -> (weight: Double, reps: Int)? in
                guard let weight = set.weight, weight > 0, let reps = set.reps, reps > 0 else { return nil }
                return (weight, reps)
            }
            .max { $0.weight != $1.weight ? $0.weight < $1.weight : $0.reps < $1.reps }
    }

    /// Epley estimate — only used to compare sessions, never stored or shown.
    private static func estimatedOneRM(_ set: (weight: Double, reps: Int)) -> Double {
        set.weight * (1 + Double(set.reps) / 30)
    }

    /// Gets the most recent completed sets for an exercise from prior workouts.
    static func getLastSetsForExercise(_ exercise: Exercise, context: ModelContext) -> [LoggedSet] {
        let history = getExerciseHistory(exercise, context: context, sessionCount: 1)
        return history.first ?? []
    }

    /// Gets completed sets from the last N sessions for an exercise, most recent first.
    private static func getExerciseHistory(
        _ exercise: Exercise,
        context: ModelContext,
        sessionCount: Int = 2
    ) -> [[LoggedSet]] {
        completedLogs(for: exercise, context: context).prefix(sessionCount).map { log in
            log.sets
                .filter { $0.isCompleted }
                .sorted { $0.setNumber < $1.setNumber }
                .map { (weight: $0.weight, reps: $0.reps, modifier: $0.bodyweightModifier ?? .none, isWarmup: $0.isWarmup) }
        }
    }

    /// Logs for an exercise from completed workouts, most recent first.
    private static func completedLogs(for exercise: Exercise, context: ModelContext) -> [ExerciseLog] {
        let exerciseID = exercise.id
        let descriptor = FetchDescriptor<ExerciseLog>(
            predicate: #Predicate<ExerciseLog> { log in
                log.exercise?.id == exerciseID
            }
        )

        guard let logs = try? context.fetch(descriptor) else { return [] }

        // Sort in memory — SortDescriptor through optional relationships
        // (\.workout?.completedAt) crashes SwiftData's schema validation.
        return logs
            .filter { $0.workout?.completedAt != nil }
            .sorted { ($0.workout?.completedAt ?? .distantPast) > ($1.workout?.completedAt ?? .distantPast) }
    }

    /// Computes a progressive nudge suggestion for a specific set position.
    /// Returns a suggested weight increase (for weighted exercises) or rep increase (for bodyweight).
    private static func computeNudge(
        forSetPosition index: Int,
        history: [[LoggedSet]],
        increment: Double
    ) -> (weight: Double?, reps: Int?) {
        guard history.count >= 2 else { return (nil, nil) }

        let session1 = history[0] // most recent
        let session2 = history[1] // second most recent

        guard index < session1.count, index < session2.count else { return (nil, nil) }

        let set1 = session1[index]
        let set2 = session2[index]

        let weight1 = set1.weight
        let weight2 = set2.weight
        let reps1 = set1.reps
        let reps2 = set2.reps

        let isBodyweight1 = weight1 == nil || weight1 == 0
        let isBodyweight2 = weight2 == nil || weight2 == 0

        if isBodyweight1 && isBodyweight2 {
            // Bodyweight exercise: nudge +1 rep if reps were consistent
            if let r1 = reps1, let r2 = reps2, r1 == r2 {
                return (nil, r1 + 1)
            }
        } else if let w1 = weight1, let w2 = weight2, w1 > 0, w2 > 0, w1 == w2 {
            // Weighted exercise: nudge weight up if both sessions used the same weight
            if reps1 != nil && reps2 != nil {
                return (w1 + increment, nil)
            }
        }

        return (nil, nil)
    }

    /// Lets go of every model object before the account and its workouts are deleted.
    func resetForDeletedAccount() {
        cancelRestTimer()
        NotificationService.shared.cancelAbandonedWorkoutReminder()
        activeWorkout = nil
        isMinimized = false
        isFullScreenPresented = false
        completedWorkout = nil
        showingSummary = false
        newPRs = []
        newAchievements = []
        pendingHealthKitWorkout = nil
        showingHealthKitConnect = false
        streakMomentData = nil
        showingStreakMoment = false
        user = nil
    }

    func discardWorkout(context: ModelContext) {
        guard let workout = activeWorkout else { return }
        cancelRestTimer()

        // Dismiss the UI first so SwiftUI stops reading from the model objects.
        // Deleting data while the fullScreenCover is still presented causes a
        // fault crash (detached backing data) during the dismiss animation.
        activeWorkout = nil
        isMinimized = false
        isFullScreenPresented = false

        // Cancel abandoned workout notification since workout is discarded
        NotificationService.shared.cancelAbandonedWorkoutReminder()

        // Delete the data after the dismiss animation completes
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            for exerciseLog in workout.exercises {
                for setLog in exerciseLog.sets {
                    context.delete(setLog)
                }
                context.delete(exerciseLog)
            }
            context.delete(workout)

            do {
                try context.save()
            } catch {
                print("[Grove] ERROR: Failed to save workout discard: \(error)")
            }
        }
    }
}
