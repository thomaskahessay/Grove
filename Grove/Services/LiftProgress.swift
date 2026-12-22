import Foundation

/// One exercise's record and recent trend, for the Your Lifts list on Progress.
struct LiftProgress: Identifiable {
    /// The best working set of one workout.
    struct Session {
        let date: Date
        let weight: Double
        let reps: Int
        let mode: BodyweightModifier

        /// Higher is always better: less assistance counts as more.
        var score: Double {
            switch mode {
            case .bodyweight: Double(reps)
            case .assisted: -weight
            case .none, .weighted: weight
            }
        }

        func isBetter(than other: Session) -> Bool {
            score != other.score ? score > other.score : reps > other.reps
        }

        func label(unit: String) -> String {
            let repsText = "\(reps) \(reps == 1 ? "rep" : "reps")"
            switch mode {
            case .bodyweight: return repsText
            case .assisted: return "\(weight.formatted()) \(unit) assist × \(reps)"
            case .weighted: return "+\(weight.formatted()) \(unit) × \(reps)"
            case .none: return "\(weight.formatted()) \(unit) × \(reps)"
            }
        }
    }

    static let trendWeeks = 8

    let exercise: Exercise
    let workoutCount: Int
    let lastDone: Date
    /// The all-time best, matching the Personal Records screen.
    let best: Session
    /// Best set per workout over the last `trendWeeks`, oldest first. Only sets done the same
    /// way as the latest one (e.g. weighted vs. unweighted pull-ups), so they can be compared.
    let trend: [Session]
    /// Beat an earlier record in the last 7 days. A first session is a baseline, not a PR.
    let isNewPR: Bool

    var id: UUID { exercise.id }

    func works(_ region: BodyRegion) -> Bool { exercise.regionCredits.contains { $0.region == region } }
    func isMain(_ region: BodyRegion) -> Bool { exercise.regionCredits.first?.region == region }

    /// "+10 lbs in 8 weeks", "Even over 8 weeks", or when the lift was last done.
    func trendLabel(unit: String) -> String {
        guard let first = trend.first, let last = trend.last, trend.count > 1 else {
            return "Last done \(lastDone.formatted(.dateTime.month(.abbreviated).day()))"
        }
        let gain = last.score - first.score
        let change: String
        if gain != 0 {
            let amount = abs(gain).formatted()
            switch last.mode {
            case .bodyweight: change = "\(gain > 0 ? "+" : "−")\(amount) \(abs(gain) == 1 ? "rep" : "reps")"
            case .assisted: change = "\(amount) \(unit) \(gain > 0 ? "less" : "more") assist"
            case .none, .weighted: change = "\(gain > 0 ? "+" : "−")\(amount) \(unit)"
            }
        } else if last.reps != first.reps {
            let reps = last.reps - first.reps
            change = "\(reps > 0 ? "+" : "−")\(abs(reps)) \(abs(reps) == 1 ? "rep" : "reps")"
        } else {
            return "Even over \(Self.trendWeeks) weeks"
        }
        return "\(change) in \(Self.trendWeeks) weeks"
    }

    /// Every lift with a completed working set: new PRs first, then the ones trained most lately.
    static func all(workouts: [Workout], records: [PersonalRecord], now: Date = .now) -> [LiftProgress] {
        var exercises: [UUID: Exercise] = [:]
        var sessions: [UUID: [[Session]]] = [:]

        for workout in workouts {
            guard let date = workout.completedAt else { continue }
            for log in workout.exercises where log.status == .completed {
                guard let exercise = log.exercise else { continue }
                let sets = log.sets.compactMap { session(from: $0, exercise: exercise, date: date) }
                guard !sets.isEmpty else { continue }
                exercises[exercise.id] = exercise
                sessions[exercise.id, default: []].append(sets)
            }
        }

        let recordsByExercise = Dictionary(grouping: records.filter { $0.exercise != nil }) { $0.exercise!.id }
        let calendar = Calendar.current
        let trendStart = calendar.date(byAdding: .weekOfYear, value: -trendWeeks, to: now) ?? now
        let weekStart = calendar.date(byAdding: .day, value: -7, to: now) ?? now

        let lifts = exercises.values.compactMap { exercise -> LiftProgress? in
            let history = (sessions[exercise.id] ?? []).sorted { $0[0].date < $1[0].date }
            guard let latest = history.last.flatMap(bestSet) else { return nil }

            let comparable = history.compactMap { sets in bestSet(sets.filter { $0.mode == latest.mode }) }
            guard let bestLogged = bestSet(comparable) else { return nil }

            let type: PRType = latest.mode == .bodyweight ? .maxReps : .maxWeight
            let matching = latest.mode == .assisted
                ? [] // Assisted sets never set records
                : (recordsByExercise[exercise.id] ?? []).filter { $0.type == type }.sorted { $0.achievedAt < $1.achievedAt }
            let record = matching
                .map { Session(date: $0.achievedAt, weight: $0.weight, reps: $0.reps, mode: latest.mode) }
                .reduce(nil as Session?) { best, next in best.map { next.isBetter(than: $0) ? next : $0 } ?? next }

            return LiftProgress(
                exercise: exercise,
                workoutCount: history.count,
                lastDone: latest.date,
                best: record ?? bestLogged,
                trend: comparable.filter { $0.date >= trendStart },
                isNewPR: matching.count > 1 && (matching.last?.achievedAt ?? .distantPast) >= weekStart
            )
        }
        return lifts.sorted {
            if $0.isNewPR != $1.isNewPR { return $0.isNewPR }
            if $0.trend.count != $1.trend.count { return $0.trend.count > $1.trend.count }
            if $0.lastDone != $1.lastDone { return $0.lastDone > $1.lastDone }
            return $0.exercise.name < $1.exercise.name
        }
    }

    private static func bestSet(_ sets: [Session]) -> Session? {
        guard var best = sets.first else { return nil }
        for set in sets.dropFirst() where set.isBetter(than: best) { best = set }
        return best
    }

    private static func session(from set: SetLog, exercise: Exercise, date: Date) -> Session? {
        guard set.isCompleted, !set.isWarmup, let reps = set.reps, reps > 0 else { return nil }
        let weight = set.weight ?? 0
        let mode: BodyweightModifier
        if exercise.isBodyweight {
            mode = set.bodyweightModifier.flatMap { $0 == .none ? nil : $0 } ?? (weight > 0 ? .weighted : .bodyweight)
        } else {
            mode = .none
        }
        guard mode == .bodyweight || weight > 0 else { return nil }
        return Session(date: date, weight: weight, reps: reps, mode: mode)
    }
}
