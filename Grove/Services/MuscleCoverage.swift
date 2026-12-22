import Foundation

/// A muscle that can be painted on the body map.
enum BodyRegion: String, CaseIterable, Identifiable {
    case chest = "Chest", back = "Back", shoulders = "Shoulders"
    case biceps = "Biceps", triceps = "Triceps", forearms = "Forearms", core = "Core"
    case quads = "Quads", glutes = "Glutes", hamstrings = "Hamstrings", calves = "Calves"

    var id: Self { self }

    /// "chest is" but "quads are".
    var isPlural: Bool { ![.chest, .back, .core].contains(self) }
}

extension Exercise {
    /// How much one working set counts toward each muscle: 1 for the main one, 0.5 for each helper.
    /// Empty when the exercise can't be placed on the body, e.g. a custom Full Body exercise.
    var regionCredits: [(region: BodyRegion, credit: Double)] {
        // Looked up by name instead of stored, so existing installs need no data migration.
        var helpers = isBuiltIn ? ExerciseSeeds.supportingMuscles[name] ?? [] : []
        let main: BodyRegion
        if let mainRegion {
            main = mainRegion
        } else if !helpers.isEmpty {
            main = helpers.removeFirst()
        } else {
            return []
        }
        return [(main, 1)] + helpers.filter { $0 != main }.map { ($0, 0.5) }
    }

    private var mainRegion: BodyRegion? {
        let subgroup = muscleSubgroup?.lowercased() ?? ""
        if subgroup.hasPrefix("forearm") || name.localizedCaseInsensitiveContains("wrist curl") {
            return .forearms
        }
        switch muscleGroup {
        case .chest: return .chest
        case .back: return .back
        case .shoulders: return .shoulders
        case .biceps: return .biceps
        case .triceps: return .triceps
        case .core: return .core
        case .legs: return Self.legRegion(subgroup: subgroup, name: name.lowercased())
        case .fullBody: return nil
        }
    }

    /// Custom leg exercises often have no subgroup (or a free-form one), so the name is checked too.
    private static func legRegion(subgroup: String, name: String) -> BodyRegion {
        for text in [subgroup, name] {
            func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }
            if has("calf", "calves") { return .calves }
            if has("hamstring", "leg curl", "romanian", "rdl") { return .hamstrings }
            if has("glute", "hip thrust", "kickback", "abductor") { return .glutes }
            if has("quad", "adductor") { return .quads }
        }
        return .quads
    }
}

/// Completed working sets per muscle over the last 7 days. A rolling week, so the map
/// doesn't go bare every Monday.
struct MuscleCoverage {
    struct Muscle {
        var sets = 0.0
        /// Exercises that worked this muscle in the last 7 days, most sets first.
        var exercises: [(name: String, sets: Double)] = []
        /// Most recent workout within `lookbackDays`, including ones older than a week.
        var lastTrained: Date?
    }

    /// Four looks, from bare soil to full leaf.
    enum Growth: Int, CaseIterable {
        case soil, sprouting, growing, thriving

        init(sets: Double) {
            switch sets {
            case ..<0.5: self = .soil
            case ..<5: self = .sprouting
            case ..<10: self = .growing
            default: self = .thriving
            }
        }

        var label: String {
            switch self {
            case .soil: "0"
            case .sprouting: "1–4"
            case .growing: "5–9"
            case .thriving: "10+"
            }
        }
    }

    static let lookbackDays = 60

    private(set) var muscles: [BodyRegion: Muscle] = [:]
    /// Working sets from exercises that can't be placed on the body.
    private(set) var unmappedSets = 0

    init(workouts: [Workout], now: Date = .now) {
        let calendar = Calendar.current
        let weekStart = calendar.date(byAdding: .day, value: -7, to: now) ?? now
        let oldest = calendar.date(byAdding: .day, value: -Self.lookbackDays, to: now) ?? now
        var byExercise: [BodyRegion: [String: Double]] = [:]

        for workout in workouts {
            guard let date = workout.completedAt, date >= oldest else { continue }
            for log in workout.exercises {
                guard let exercise = log.exercise else { continue }
                let count = log.sets.filter { $0.isCompleted && !$0.isWarmup }.count
                guard count > 0 else { continue }

                let credits = exercise.regionCredits
                if credits.isEmpty, date >= weekStart { unmappedSets += count }
                for (region, credit) in credits {
                    var muscle = muscles[region] ?? Muscle()
                    muscle.lastTrained = max(muscle.lastTrained ?? date, date)
                    if date >= weekStart {
                        muscle.sets += Double(count) * credit
                        byExercise[region, default: [:]][exercise.name, default: 0] += Double(count) * credit
                    }
                    muscles[region] = muscle
                }
            }
        }
        for (region, exercises) in byExercise {
            muscles[region]?.exercises = exercises
                .map { (name: $0.key, sets: $0.value) }
                .sorted { $0.sets != $1.sets ? $0.sets > $1.sets : $0.name < $1.name }
        }
    }

    subscript(region: BodyRegion) -> Muscle { muscles[region] ?? Muscle() }

    func growth(_ region: BodyRegion) -> Growth { Growth(sets: self[region].sets) }

    var isResting: Bool { BodyRegion.allCases.allSatisfy { growth($0) == .soil } }

    /// One line on what the map shows.
    var takeaway: String {
        if isResting { return "A quiet week. Your next workout gets things growing." }
        // Forearms rarely get their own work, so they don't count as neglected.
        let bare = BodyRegion.allCases.filter { $0 != .forearms && growth($0) == .soil }
        switch bare.count {
        case 0:
            return "Every major muscle is growing."
        case 1:
            return "Your \(bare[0].rawValue.lowercased()) \(bare[0].isPlural ? "are" : "is") thirsty."
        case 2:
            return "Your \(bare[0].rawValue.lowercased()) and \(bare[1].rawValue.lowercased()) are thirsty."
        default:
            return "\(bare.count) muscles could use some water."
        }
    }
}

extension Double {
    /// "1 set", "4.5 sets". Helpers count half, so totals can end in .5.
    var setsLabel: String {
        "\(formatted(.number.precision(.fractionLength(0...1)))) \(self == 1 ? "set" : "sets")"
    }
}
