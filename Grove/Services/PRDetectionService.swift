import Foundation
import SwiftData

/// Detects and records personal records after workout completion.
/// A PR is the highest weight ever lifted for an exercise, or more reps at that weight.
struct PRDetectionService {

    /// Result of PR detection for a single exercise
    struct PRResult {
        let exercise: Exercise
        let newPR: PersonalRecord

        var hasPR: Bool { true }
    }

    /// Checks a completed workout for new PRs and saves them.
    /// First workout for an exercise establishes a baseline (not flagged as PR).
    /// Subsequent workouts that beat the baseline are flagged as new PRs.
    static func detectAndSavePRs(
        for workout: Workout,
        user: User,
        context: ModelContext
    ) -> [PRResult] {
        var results: [PRResult] = []

        for exerciseLog in workout.exercises {
            guard let exercise = exerciseLog.exercise,
                  exerciseLog.status == .completed else { continue }

            for (type, set) in bestSets(in: exerciseLog.sets, isBodyweight: exercise.isBodyweight) {
                let currentPR = getCurrentPR(for: exercise, context: context, type: type)
                guard beats(set, record: currentPR, type: type), let reps = set.reps else { continue }

                let pr = PersonalRecord(
                    exercise: exercise,
                    weight: type == .maxReps ? 0 : (set.weight ?? 0),
                    reps: reps,
                    achievedAt: workout.completedAt ?? Date(),
                    setLogID: set.id
                )
                if type == .maxReps {
                    pr.type = .maxReps
                    pr.value = Double(reps)
                }
                pr.user = user
                context.insert(pr)

                if currentPR != nil {
                    results.append(PRResult(exercise: exercise, newPR: pr))
                }
            }
        }

        do {
            try context.save()
        } catch {
            print("[Grove] ERROR: Failed to save PRs: \(error)")
        }
        return results
    }

    // MARK: - The PR rule

    /// The best finished working set of each kind that can hold a record: heaviest weight, then
    /// most reps at it. Bodyweight exercises keep separate records for reps without added
    /// weight and for added weight; assisted sets never count. On a tie the earlier set wins.
    static func bestSets(in sets: [SetLog], isBodyweight: Bool) -> [(type: PRType, set: SetLog)] {
        let finished = sets
            .filter { $0.isCompleted && !$0.isWarmup && $0.reps != nil }
            .sorted { $0.setNumber < $1.setNumber }

        func heaviest(_ sets: [SetLog]) -> SetLog? {
            sets.filter { $0.weight != nil }
                .max { ($0.weight ?? 0, $0.reps ?? 0) < ($1.weight ?? 0, $1.reps ?? 0) }
        }

        guard isBodyweight else {
            return heaviest(finished).map { [(.maxWeight, $0)] } ?? []
        }
        let mostReps = finished
            .filter { $0.bodyweightModifier == .bodyweight }
            .max { ($0.reps ?? 0) < ($1.reps ?? 0) }
        let weighted = heaviest(finished.filter { $0.bodyweightModifier == .weighted })
        return [mostReps.map { (.maxReps, $0) }, weighted.map { (.maxWeight, $0) }].compactMap { $0 }
    }

    /// The record to beat. Several can share a weight, so reps break the tie.
    static func bestRecord(in records: [PersonalRecord], type: PRType) -> PersonalRecord? {
        records.filter { $0.type == type }.max { ($0.value, $0.reps) < ($1.value, $1.reps) }
    }

    /// Whether the set beats the record, or sets the first one when there's none yet.
    private static func beats(_ set: SetLog, record: PersonalRecord?, type: PRType) -> Bool {
        let reps = set.reps ?? 0
        if type == .maxReps { return reps > (record?.reps ?? 0) }
        return (set.weight ?? 0, reps) > (record?.value ?? 0, record?.reps ?? 0)
    }

    // MARK: - During a workout

    /// A set that's a PR so far in the workout in progress. Nothing is saved until the
    /// workout ends, when `detectAndSavePRs` applies the same rule.
    struct LivePR {
        let set: SetLog
        let type: PRType
        let previous: PersonalRecord

        /// How far past the old record it went, e.g. "+5 lbs over your best".
        func gain(unit: String) -> String {
            let reps = (set.reps ?? 0) - previous.reps
            let repsText = "+\(reps) \(reps == 1 ? "rep" : "reps")"
            if type == .maxReps { return "\(repsText) over your best" }

            let weight = set.weight ?? 0
            if weight > previous.value { return "+\(format(weight - previous.value)) \(unit) over your best" }
            return "\(repsText) at \(format(weight)) \(unit)"
        }

        private func format(_ weight: Double) -> String {
            weight == floor(weight) ? "\(Int(weight))" : String(format: "%.1f", weight)
        }
    }

    /// The PRs among an exercise's sets so far: at most one per kind of record, and none
    /// without an earlier record to beat.
    static func livePRs(in sets: [SetLog], isBodyweight: Bool, records: [PersonalRecord]) -> [LivePR] {
        bestSets(in: sets, isBodyweight: isBodyweight).compactMap { type, set in
            guard let previous = bestRecord(in: records, type: type),
                  beats(set, record: previous, type: type) else { return nil }
            return LivePR(set: set, type: type, previous: previous)
        }
    }

    /// Gets the current PR of the given type for an exercise
    private static func getCurrentPR(for exercise: Exercise, context: ModelContext, type: PRType) -> PersonalRecord? {
        let exerciseID = exercise.id

        // Fetch all PRs for this exercise, filter to requested type in memory
        let descriptor = FetchDescriptor<PersonalRecord>(
            predicate: #Predicate<PersonalRecord> { pr in
                pr.exercise?.id == exerciseID
            }
        )
        return bestRecord(in: (try? context.fetch(descriptor)) ?? [], type: type)
    }

    /// One-time migration: fixes reps on existing PRs that may have stored the wrong set's reps.
    /// For each PR, finds all completed sets in the linked workout for the same exercise at the PR weight,
    /// and updates reps to the maximum.
    static func fixExistingPRReps(context: ModelContext) {
        let descriptor = FetchDescriptor<PersonalRecord>()
        guard let allPRs = try? context.fetch(descriptor) else { return }

        for pr in allPRs where pr.type == .maxWeight {
            guard let setLogID = pr.setLogID,
                  let exercise = pr.exercise else { continue }

            // Find the SetLog this PR references
            let setDescriptor = FetchDescriptor<SetLog>()
            guard let allSets = try? context.fetch(setDescriptor),
                  let linkedSet = allSets.first(where: { $0.id == setLogID }),
                  let exerciseLog = linkedSet.exerciseLog,
                  exerciseLog.exercise?.id == exercise.id else { continue }

            // Find the best reps at this weight across all completed sets in the same exercise log
            let bestReps = exerciseLog.sets
                .filter { $0.isCompleted && $0.weight == pr.weight }
                .compactMap { $0.reps }
                .max() ?? pr.reps

            if bestReps > pr.reps {
                pr.reps = bestReps
                // Update setLogID to point to the set with the best reps
                if let bestSet = exerciseLog.sets.first(where: { $0.isCompleted && $0.weight == pr.weight && $0.reps == bestReps }) {
                    pr.setLogID = bestSet.id
                }
            }
        }

        do {
            try context.save()
        } catch {
            print("[Grove] ERROR: Failed to save PR reps fix: \(error)")
        }
    }

    // MARK: - New PR vs. baseline

    /// The records that beat an earlier record, i.e. real PRs. The first record per
    /// exercise and type is the baseline set by the first workout, and is left out.
    /// Only `.maxWeight` and `.maxReps` count; legacy `.estimatedOneRM` records are ignored.
    /// This is the single definition of "is this a PR?" for every screen.
    static func newPRRecords(from records: [PersonalRecord]) -> [PersonalRecord] {
        var byKey: [String: [PersonalRecord]] = [:]
        for record in records where record.type == .maxWeight || record.type == .maxReps {
            guard let exerciseID = record.exercise?.id else { continue }
            byKey["\(exerciseID)-\(record.type.rawValue)", default: []].append(record)
        }
        return byKey.values.flatMap { group in
            group.sorted { $0.achievedAt < $1.achievedAt }.dropFirst()
        }
    }

    /// Real PRs (not baselines) set during the given workout.
    static func newPRs(in workout: Workout, context: ModelContext) -> [PersonalRecord] {
        let setIDs = Set(workout.exercises.flatMap { $0.sets.map(\.id) })
        guard !setIDs.isEmpty, let allPRs = try? context.fetch(FetchDescriptor<PersonalRecord>()) else { return [] }
        return newPRRecords(from: allPRs).filter { pr in
            pr.setLogID.map(setIDs.contains) ?? false
        }
    }

    /// Gets all PRs for a user, optionally filtered by exercise
    static func getPRs(
        for user: User,
        exercise: Exercise? = nil,
        context: ModelContext
    ) -> [PersonalRecord] {
        var descriptor: FetchDescriptor<PersonalRecord>

        if let exercise = exercise {
            let exerciseID = exercise.id
            descriptor = FetchDescriptor<PersonalRecord>(
                predicate: #Predicate<PersonalRecord> { pr in
                    pr.exercise?.id == exerciseID
                },
                sortBy: [SortDescriptor(\.achievedAt, order: .reverse)]
            )
        } else {
            descriptor = FetchDescriptor<PersonalRecord>(
                sortBy: [SortDescriptor(\.achievedAt, order: .reverse)]
            )
        }

        return ((try? context.fetch(descriptor)) ?? []).filter { $0.type == .maxWeight || $0.type == .maxReps }
    }
}
