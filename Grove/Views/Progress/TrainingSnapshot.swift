import Foundation

/// Each completed working set counts fully toward its primary region and half toward each supporting one.
enum TrainingRegion: String, CaseIterable, Identifiable {
    case chest = "Chest", back = "Back", shoulders = "Shoulders", biceps = "Biceps"
    case triceps = "Triceps", core = "Core", quads = "Quads", glutes = "Glutes"
    case hamstrings = "Hamstrings", calves = "Calves", forearms = "Forearms"
    case otherLegs = "Other legs", fullBody = "Full body"
    var id: Self { self }

    init(_ exercise: Exercise) {
        let sub = exercise.muscleSubgroup?.lowercased() ?? ""
        if sub.hasPrefix("forearm") || exercise.name.localizedCaseInsensitiveContains("wrist curl") {
            self = .forearms
            return
        }
        switch exercise.muscleGroup {
        case .legs:
            switch sub {
            case "quads", "quadriceps": self = .quads
            case "glutes": self = .glutes
            case "hamstrings": self = .hamstrings
            case "calves": self = .calves
            default: self = .otherLegs
            }
        case .chest: self = .chest
        case .back: self = .back
        case .shoulders: self = .shoulders
        case .biceps: self = .biceps
        case .triceps: self = .triceps
        case .core: self = .core
        case .fullBody: self = .fullBody
        }
    }

    /// Stable name saved in `Exercise.secondaryMuscles`, independent of the display label.
    var storageKey: String { String(describing: self) }

    init?(storageKey: String) {
        guard let match = Self.allCases.first(where: { $0.storageKey == storageKey }) else { return nil }
        self = match
    }
}

extension Exercise {
    /// How much one working set counts toward each region: 1 for the primary, 0.5 for each supporting muscle.
    /// Full Body exercises use their first listed region as the primary.
    var regionCredits: [(region: TrainingRegion, credit: Double)] {
        var supporting = secondaryMuscles.compactMap(TrainingRegion.init(storageKey:))
        var primary = TrainingRegion(self)
        if primary == .fullBody, !supporting.isEmpty {
            primary = supporting.removeFirst()
        }
        var seen: Set<TrainingRegion> = [primary]
        var credits: [(region: TrainingRegion, credit: Double)] = [(primary, 1)]
        for region in supporting where seen.insert(region).inserted {
            credits.append((region, 0.5))
        }
        return credits
    }
}

struct TrainingSnapshot {
    struct Muscle {
        var sets = 0.0
        var previous = 0.0
        var last: Date?
        var exercises: [String: Double] = [:]
        var next: WorkoutPlan?
        /// True when `next` only works this muscle as a supporting one (no upcoming plan targets it directly).
        var nextIsSupporting = false
    }

    struct Lift: Identifiable {
        let id: UUID
        let date: Date
        let weight: Double
        let reps: Int
        let mode: BodyweightModifier

        var value: Double { mode == .bodyweight ? Double(reps) : weight }
        func label(_ unit: String) -> String {
            if mode == .bodyweight { return "\(reps) reps" }
            let prefix = mode == .assisted ? "Assisted " : mode == .weighted ? "+" : ""
            return "\(prefix)\(weight.formatted()) \(unit) × \(reps)"
        }
        func change(from first: Lift, unit: String) -> String {
            guard id != first.id else { return "Baseline" }
            let delta = value - first.value
            if delta != 0 && mode != .bodyweight {
                return (delta > 0 ? "+" : "") + delta.formatted() + " " + unit + (mode == .assisted ? " assist" : "")
            }
            let gain = reps - first.reps
            return gain == 0 ? "Even" : "\(gain > 0 ? "+" : "")\(gain) \(abs(gain) == 1 ? "rep" : "reps")"
        }
    }

    let days: [Date]
    let plans: [WorkoutPlan]
    var muscles: [TrainingRegion: Muscle] = [:]
    var sessions: [UUID: [Lift]] = [:]
    var trainedDays: Set<Date> = []
    var workoutCount = 0
    let now: Date
    var scheduledDays: Set<Date> {
        Set(plans.filter { !$0.isRestDay }.map { Calendar.current.startOfDay(for: $0.date) })
    }
    var completedDays: Set<Date> {
        trainedDays.union(plans.filter { $0.status == .completed }.map { Calendar.current.startOfDay(for: $0.date) })
    }
    var peak: Double { max(1, muscles.values.map(\.sets).max() ?? 0) }
    var regions: [TrainingRegion] {
        TrainingRegion.allCases.filter {
            ($0 != .otherLegs && $0 != .fullBody) || muscles[$0] != nil
        }.sorted { (muscles[$0]?.sets ?? 0) > (muscles[$1]?.sets ?? 0) }
    }

    init(workouts: [Workout], plans allPlans: [WorkoutPlan], exercises: [Exercise], now: Date = .now) {
        self.now = now
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let start = cal.date(byAdding: .day, value: -((cal.component(.weekday, from: today) + 5) % 7), to: today)!
        days = (0..<7).map { cal.date(byAdding: .day, value: $0, to: start)! }
        let end = cal.date(byAdding: .day, value: 7, to: start)!
        let previous = cal.date(byAdding: .day, value: -7, to: start)!
        let previousEnd = cal.date(byAdding: .day, value: -7, to: now)!
        plans = allPlans.filter { $0.date >= start && $0.date < end }
        let cutoff = cal.date(byAdding: .day, value: -55, to: today)!
        for workout in workouts {
            guard let date = workout.completedAt, date <= now else { continue }
            if date >= start {
                trainedDays.insert(cal.startOfDay(for: date))
                workoutCount += 1
            }
            for log in workout.exercises where log.status == .completed {
                guard let exercise = log.exercise else { continue }
                let sets = log.sets.filter { $0.isCompleted && !$0.isWarmup }
                guard !sets.isEmpty else { continue }
                for (region, credit) in exercise.regionCredits {
                    let count = Double(sets.count) * credit
                    var m = muscles[region] ?? Muscle()
                    m.last = max(m.last ?? date, date)
                    if date >= start {
                        m.sets += count
                        m.exercises[exercise.name, default: 0] += count
                    } else if date >= previous && date <= previousEnd {
                        m.previous += count
                    }
                    muscles[region] = m
                }
                guard date >= cutoff else { continue }
                for set in sets {
                    guard let reps = set.reps, reps > 0 else { continue }
                    let mode = set.bodyweightModifier ?? (exercise.isBodyweight ? .bodyweight : .none)
                    guard mode == .bodyweight || (set.weight ?? 0) > 0 else { continue }
                    sessions[exercise.id, default: []].append(Lift(id: workout.id, date: date,
                        weight: set.weight ?? 0, reps: reps, mode: mode))
                }
            }
        }
        let byID = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Earliest upcoming plan that targets each muscle directly; a supporting-only match is the fallback.
        let upcoming = allPlans
            .filter { $0.status == .planned && !trainedDays.contains(cal.startOfDay(for: $0.date)) }
            .sorted { $0.date < $1.date }
        for plan in upcoming {
            for id in plan.template?.exerciseIDs ?? [] {
                guard let ex = byID[id] else { continue }
                for (region, credit) in ex.regionCredits {
                    var m = muscles[region] ?? Muscle()
                    let isMain = credit >= 1
                    if m.next == nil || (isMain && m.nextIsSupporting) {
                        m.next = plan
                        m.nextIsSupporting = !isMain
                        muscles[region] = m
                    }
                }
            }
        }
    }

    /// Compare like-for-like sets. Less assistance wins, then more reps at the same load.
    func history(_ exercise: Exercise, weeks: Int) -> [Lift] {
        let cal = Calendar.current
        let cutoff = cal.date(byAdding: .day, value: 1 - weeks * 7, to: cal.startOfDay(for: now))!
        let rows = (sessions[exercise.id] ?? []).filter { $0.date >= cutoff }
        guard let latest = rows.max(by: { $0.date < $1.date }) else { return [] }
        let comparable = rows.filter { $0.mode == latest.mode }
        return Dictionary(grouping: comparable, by: \.id).values.compactMap { sets in
            sets.max { a, b in
                if a.value == b.value { return a.reps < b.reps }
                return a.mode == .assisted ? a.value > b.value : a.value < b.value
            }
        }.sorted { $0.date < $1.date }
    }
}

extension Double {
    /// Set counts can include half sets from supporting muscles: "4", "4.5".
    var setCount: String { formatted(.number.precision(.fractionLength(0...1))) }
    /// "1 set", "0.5 sets", "4 sets".
    var setsLabel: String { "\(setCount) \(self == 1 ? "set" : "sets")" }
}
