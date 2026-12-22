import Foundation

/// One finished set as people read it. Every screen, share card and post goes through this,
/// so sets are ranked and written the same way everywhere: weight first, and × means reps.
struct SetEntry: Sendable, Equatable {
    var weight: Double?
    var reps: Int?
    var mode: BodyweightModifier = .none
    var isWarmup = false
    var isPR = false

    // MARK: - Writing

    /// "35 lbs", "+25 lbs", "40 lbs assist", "Bodyweight", or a dash when it's unknown.
    func weightLabel(unit: String) -> String {
        if mode == .bodyweight { return "Bodyweight" }
        guard let weight, weight > 0 else { return "–" }
        let amount = "\(weight.formatted()) \(unit)"
        switch mode {
        case .weighted: return "+\(amount)"
        case .assisted: return "\(amount) assist"
        case .none, .bodyweight: return amount
        }
    }

    var repsLabel: String { reps.map(String.init) ?? "–" }

    /// "35 lbs × 6", or "12 reps" when there's no weight to show.
    func label(unit: String) -> String {
        let hasWeight = mode != .bodyweight && (weight ?? 0) > 0
        guard let reps else { return hasWeight ? weightLabel(unit: unit) : "–" }
        return hasWeight ? "\(weightLabel(unit: unit)) × \(reps)" : "\(reps) \(reps == 1 ? "rep" : "reps")"
    }

    // MARK: - Ranking

    /// Heaviest wins, then most reps, the same as PRs. Added weight beats bodyweight, which
    /// beats assisted, where less help is better.
    func isBetter(than other: SetEntry) -> Bool {
        let (mine, theirs) = (rank, other.rank)
        if mine.kind != theirs.kind { return mine.kind > theirs.kind }
        if mine.load != theirs.load { return mine.load > theirs.load }
        return (reps ?? 0) > (other.reps ?? 0)
    }

    private var rank: (kind: Int, load: Double) {
        switch mode {
        case .assisted: (0, -(weight ?? 0))
        case .bodyweight: (1, 0)
        case .none, .weighted: (2, weight ?? 0)
        }
    }

    /// The best working set; the first one when several tie.
    static func best(of sets: [SetEntry]) -> SetEntry? {
        sets.filter { !$0.isWarmup }.reduce(nil) { best, set in
            best.map { set.isBetter(than: $0) ? set : $0 } ?? set
        }
    }

    static func workingCount(_ sets: [SetEntry]) -> Int { sets.filter { !$0.isWarmup }.count }

    // MARK: - From a workout

    /// The finished sets of an exercise in the order they were done.
    static func finished(in log: ExerciseLog, prSetIDs: Set<UUID> = []) -> [SetEntry] {
        log.sets
            .filter(\.isCompleted)
            .sorted { $0.setNumber < $1.setNumber }
            .map { set in
                SetEntry(weight: set.weight, reps: set.reps,
                         mode: mode(of: set, isBodyweight: log.exercise?.isBodyweight ?? false),
                         isWarmup: set.isWarmup, isPR: prSetIDs.contains(set.id))
            }
    }

    static func mode(of set: SetLog, isBodyweight: Bool) -> BodyweightModifier {
        guard isBodyweight else { return .none }
        if let chosen = set.bodyweightModifier, chosen != .none { return chosen }
        return (set.weight ?? 0) > 0 ? .weighted : .bodyweight
    }

    // MARK: - In a post

    /// "weight" and "reps" are what every app version reads. "mode" is new in build 16.
    var feedEntry: [String: Any] {
        var entry: [String: Any] = ["weight": weight ?? NSNull(), "reps": reps ?? NSNull()]
        if mode != .none { entry["mode"] = mode.rawValue }
        return entry
    }

    init(weight: Double?, reps: Int?, mode: BodyweightModifier = .none, isWarmup: Bool = false, isPR: Bool = false) {
        self.weight = weight
        self.reps = reps
        self.mode = mode
        self.isWarmup = isWarmup
        self.isPR = isPR
    }

    init(feedEntry entry: [String: Any]) {
        self.init(weight: entry["weight"] as? Double, reps: entry["reps"] as? Int,
                  mode: (entry["mode"] as? String).flatMap(BodyweightModifier.init(rawValue:)) ?? .none)
    }
}
