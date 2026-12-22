import Foundation

/// The main muscle an exercise trains and the ones that help. No main muscle means Full Body.
struct MuscleProfile: Equatable {
    var main: BodyRegion?
    var helpers: [BodyRegion] = []

    /// "Chest, with triceps and shoulders"
    var summary: String {
        let names = helpers.map { $0.rawValue.lowercased() }.formatted(.list(type: .and))
        return (main?.rawValue ?? "Full Body") + (names.isEmpty ? "" : ", with \(names)")
    }

    // MARK: - Saved form

    /// Marks "the user chose no helpers", so it isn't mistaken for an exercise saved before helpers existed.
    static let noHelpers = "none"

    var muscleGroup: MuscleGroup {
        switch main {
        case .chest: .chest
        case .back: .back
        case .shoulders: .shoulders
        case .biceps, .forearms: .biceps // No forearm group; the subgroup tells them apart
        case .triceps: .triceps
        case .core: .core
        case .quads, .glutes, .hamstrings, .calves: .legs
        case nil: .fullBody
        }
    }

    /// Set only where the group alone doesn't say which muscle it is.
    var requiredSubgroup: String? {
        guard let main, [.quads, .glutes, .hamstrings, .calves, .forearms].contains(main) else { return nil }
        return main.rawValue
    }

    var storedHelpers: [String] { helpers.isEmpty ? [Self.noHelpers] : helpers.map(\.key) }

    /// The starting point when all that's known is a muscle group.
    init(group: MuscleGroup) {
        switch group {
        case .chest: main = .chest
        case .back: main = .back
        case .shoulders: main = .shoulders
        case .biceps: main = .biceps
        case .triceps: main = .triceps
        case .core: main = .core
        case .legs: main = .quads
        case .fullBody: main = nil
        }
    }

    init(main: BodyRegion?, helpers: [BodyRegion] = []) {
        self.main = main
        self.helpers = helpers
    }

    // MARK: - From a name

    /// Best guess from an exercise's name, or nil if nothing in it is familiar.
    /// Rules run top to bottom, so specific names sit above the general ones they contain.
    static func guess(from name: String) -> MuscleProfile? {
        let text = name.lowercased().replacingOccurrences(of: "-", with: " ")
        let words = Set(text.split { !$0.isLetter }.map(String.init))
        return rules.first { rule in
            // Short words must match whole, so "row" isn't found in "narrow".
            rule.words.contains { $0.count <= 3 ? words.contains($0) : text.contains($0) }
        }.map { MuscleProfile(main: $0.main, helpers: $0.helpers) }
    }

    private static let rules: [(words: [String], main: BodyRegion, helpers: [BodyRegion])] = [
        // Whole-body lifts
        (["clean and press", "clean and jerk", "clean & "], .shoulders, [.quads, .glutes, .back, .triceps]),
        (["thruster"], .quads, [.shoulders, .glutes, .triceps]),
        (["burpee"], .chest, [.quads, .core, .shoulders]),
        (["get up", "getup"], .shoulders, [.core, .glutes]),
        (["man maker"], .shoulders, [.chest, .back, .quads, .core]),
        (["devil press", "devils press"], .shoulders, [.chest, .glutes, .hamstrings]),
        (["battle rope"], .shoulders, [.core, .forearms]),
        (["farmer", "suitcase carry"], .forearms, [.back, .core]),
        (["sled push"], .quads, [.glutes, .calves]),
        (["sled pull", "sled drag"], .hamstrings, [.back, .glutes]),
        (["swing"], .glutes, [.hamstrings, .back, .core]),
        // Arms, where names borrow from other lifts ("tricep kickback", "wrist curl")
        (["wrist", "forearm curl", "finger curl", "gripper"], .forearms, []),
        (["bench dip"], .triceps, [.shoulders]),
        (["tricep dip", "triceps dip", "close grip bench", "close grip press", "close grip push up", "diamond push", "jm press"],
         .triceps, [.chest, .shoulders]),
        (["tricep", "skull", "pushdown", "push down", "overhead extension", "overhead rope", "french press"], .triceps, []),
        // Legs
        (["calf", "calves"], .calves, []),
        (["glute ham"], .hamstrings, [.glutes]),
        (["leg curl", "hamstring", "nordic"], .hamstrings, []),
        (["romanian", "rdl", "stiff leg", "straight leg deadlift"], .hamstrings, [.glutes, .back]),
        (["sumo deadlift"], .glutes, [.quads, .hamstrings, .back, .forearms]),
        (["hip thrust", "bridge", "pull through"], .glutes, [.hamstrings]),
        (["step up"], .glutes, [.quads]),
        (["glute", "kickback", "kick back", "abduct"], .glutes, []),
        (["copenhagen"], .quads, [.core]),
        (["adduct", "sissy", "leg extension", "quad"], .quads, []),
        (["split squat", "lunge"], .quads, [.glutes, .hamstrings]),
        (["squat", "leg press"], .quads, [.glutes]),
        // Core
        (["crunch", "plank", "sit up", "situp", "v up", "leg raise", "knee raise", "oblique", "twist", "woodchop", "wood chop",
          "wheel", "rollout", "dead bug", "mountain climber", "pallof", "toe touch", "flutter", "dragon flag", "side bend",
          "hollow", "ab", "abs", "core"], .core, []),
        // Biceps
        (["hammer curl", "reverse curl", "zottman"], .biceps, [.forearms]),
        (["curl"], .biceps, []),
        // Shoulders and traps. Traps are drawn as part of the back.
        (["shrug"], .back, [.forearms]),
        (["face pull", "rear delt", "reverse fl", "reverse pec", "pull apart"], .shoulders, [.back]),
        (["upright row"], .shoulders, [.back, .biceps]),
        (["push press"], .shoulders, [.triceps, .quads]),
        (["overhead press", "shoulder press", "military", "arnold", "seated dumbbell press", "handstand", "pike push", "ohp"],
         .shoulders, [.triceps]),
        (["lateral raise", "side raise", "front raise", "lu raise", "delt"], .shoulders, []),
        // Back
        (["straight arm", "pullover"], .back, []),
        (["hyperextension", "back extension"], .back, [.glutes, .hamstrings]),
        (["good morning"], .back, [.hamstrings, .glutes]),
        (["deadlift", "rack pull"], .back, [.hamstrings, .glutes, .forearms]),
        (["snatch"], .back, [.glutes, .shoulders, .hamstrings, .quads]),
        (["power clean", "hang clean", "clean"], .back, [.glutes, .hamstrings, .quads]),
        (["muscle up"], .back, [.biceps, .chest, .triceps]),
        (["pull up", "pullup", "chin up", "chinup"], .back, [.biceps, .forearms]),
        (["pulldown", "pull down"], .back, [.biceps]),
        (["row", "rows"], .back, [.biceps, .shoulders]),
        // Chest
        (["fly", "flye", "flyes", "flies", "pec", "crossover", "svend"], .chest, []),
        (["bench", "chest", "push up", "pushup", "floor press", "landmine press", "incline", "decline", "dip", "dips"],
         .chest, [.triceps, .shoulders]),
    ]
}

extension Exercise {
    /// Which muscles this exercise trains.
    ///
    /// Built-ins come from the curated list in `ExerciseSeeds`. Custom ones use what was picked when they
    /// were made or imported. Older custom ones never recorded helpers, so those are worked out from the name.
    var muscles: MuscleProfile {
        if isBuiltIn {
            var helpers = ExerciseSeeds.supportingMuscles[name] ?? []
            let main = ExerciseSeeds.mainMuscleOverrides[name] ?? groupRegion ?? (helpers.isEmpty ? nil : helpers.removeFirst())
            return MuscleProfile(main: main, helpers: helpers.filter { $0 != main })
        }
        let main = groupRegion
        if !secondaryMuscles.isEmpty {
            return MuscleProfile(main: main, helpers: secondaryMuscles.compactMap(BodyRegion.init(key:)).filter { $0 != main })
        }
        let guess = MuscleProfile.guess(from: name)
        if main == nil { return guess ?? MuscleProfile(main: nil) }
        // The user's own pick of main muscle wins; the guess only fills in helpers when it agrees.
        return MuscleProfile(main: main, helpers: guess?.main == main ? guess?.helpers ?? [] : [])
    }

    /// Saves a choice of muscles on a custom exercise.
    func setMuscles(_ profile: MuscleProfile) {
        if profile.main != groupRegion || muscleGroup != profile.muscleGroup {
            muscleSubgroup = profile.requiredSubgroup
        }
        muscleGroup = profile.muscleGroup
        // Always spelled out for legs and forearms, so the name is never needed to tell which muscle it is.
        muscleSubgroup = profile.requiredSubgroup ?? muscleSubgroup
        secondaryMuscles = profile.storedHelpers
    }

    /// How much one working set counts toward each muscle: 1 for the main one, 0.5 for each helper.
    /// Empty when the exercise can't be placed on the body, e.g. a Full Body exercise with no muscles picked.
    var regionCredits: [(region: BodyRegion, credit: Double)] {
        let profile = muscles
        return (profile.main.map { [($0, 1)] } ?? []) + profile.helpers.map { ($0, 0.5) }
    }

    private var groupRegion: BodyRegion? {
        let subgroup = muscleSubgroup?.lowercased() ?? ""
        if subgroup.hasPrefix("forearm") || (secondaryMuscles.isEmpty && name.localizedCaseInsensitiveContains("wrist curl")) {
            return .forearms
        }
        guard muscleGroup == .legs else { return MuscleProfile(group: muscleGroup).main }
        // Older custom leg exercises often have no subgroup, or a free-form one, so the name is checked too.
        for text in [subgroup, name.lowercased()] where !text.isEmpty {
            func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }
            if has("calf", "calves") { return .calves }
            if has("hamstring") { return .hamstrings }
            if has("quad") { return .quads }
            if let main = MuscleProfile.guess(from: text)?.main, [.quads, .glutes, .hamstrings, .calves].contains(main) {
                return main
            }
        }
        return .quads
    }
}

extension BodyRegion {
    /// Stable name used in saved data and shares, separate from the label people see.
    var key: String { String(describing: self) }

    init?(key: String) {
        guard let match = Self.allCases.first(where: { $0.key == key }) else { return nil }
        self = match
    }
}

/// Muscle info sent along with a custom exercise, so it imports the way its owner set it up.
/// Built-in exercises don't need it: every phone has them under the same names.
struct SharedExerciseInfo: Codable, Sendable, Hashable {
    let name: String
    let group: String        // MuscleGroup.rawValue
    let subgroup: String?
    let secondary: [String]? // BodyRegion keys
    let isBodyweight: Bool?
    let isCompound: Bool?

    /// Nil for built-in exercises.
    init?(custom exercise: Exercise) {
        guard !exercise.isBuiltIn else { return nil }
        let muscles = exercise.muscles
        name = exercise.name
        group = muscles.muscleGroup.rawValue
        subgroup = muscles.requiredSubgroup ?? exercise.muscleSubgroup
        secondary = muscles.storedHelpers
        isBodyweight = exercise.isBodyweight
        isCompound = exercise.isCompound
    }

    /// From one exercise in a feed post. Nil for built-ins and posts from older versions of Grove.
    init?(feedEntry entry: [String: Any], name: String) {
        guard let group = entry["group"] as? String else { return nil }
        self.name = name
        self.group = group
        subgroup = entry["subgroup"] as? String
        secondary = entry["secondary"] as? [String]
        isBodyweight = entry["bodyweight"] as? Bool
        isCompound = entry["compound"] as? Bool
    }

    var feedEntry: [String: Any] {
        var entry: [String: Any] = ["group": group]
        entry["subgroup"] = subgroup
        entry["secondary"] = secondary
        entry["bodyweight"] = isBodyweight
        entry["compound"] = isCompound
        return entry
    }

    /// An unsaved custom exercise as the sender described it, or nil if the muscle group is unknown.
    func makeExercise() -> Exercise? {
        guard let group = MuscleGroup(rawValue: group) else { return nil }
        let exercise = Exercise(
            name: name, muscleGroup: group, muscleSubgroup: subgroup, isBuiltIn: false,
            isCompound: isCompound ?? false, sortPriority: isCompound == true ? 30 : 60, isBodyweight: isBodyweight ?? false
        )
        exercise.secondaryMuscles = secondary ?? []
        return exercise
    }
}
