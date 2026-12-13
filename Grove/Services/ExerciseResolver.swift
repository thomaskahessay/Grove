import Foundation
import SwiftData

struct ExerciseResolver {

    struct ResolvedExercise {
        let name: String
        let exercise: Exercise?
        let wasCreated: Bool
        /// For an exercise not on this device: the group it would be created with.
        var suggestedGroup: MuscleGroup? = nil
    }

    /// Resolves exercise names to local Exercise objects via case-insensitive name matching.
    /// Built-in exercises (~180) are seeded identically on all devices by name, so they always match.
    /// Missing ones are created (when asked) with, in order of preference: the user's pick in `groupOverrides`,
    /// the sender's muscle info in `details`, a guess from the name, and Full Body as a last resort.
    static func resolve(
        names: [String],
        allExercises: [Exercise],
        context: ModelContext,
        createMissing: Bool = false,
        details: [SharedExerciseInfo] = [],
        groupOverrides: [String: MuscleGroup] = [:]
    ) -> [ResolvedExercise] {
        // Build case-insensitive lookup from existing exercises
        let lookup = Dictionary(
            allExercises.map { ($0.name.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let detailLookup = Dictionary(
            details.map { ($0.name.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )

        return names.map { name in
            let key = name.lowercased()
            if let match = lookup[key] {
                return ResolvedExercise(name: name, exercise: match, wasCreated: false)
            }

            let detail = detailLookup[key]
            let guess = guessMuscles(for: name)
            let suggested = detail?.muscleGroup ?? guess?.group ?? .fullBody
            let group = groupOverrides[key] ?? suggested

            guard createMissing else {
                return ResolvedExercise(name: name, exercise: nil, wasCreated: false, suggestedGroup: suggested)
            }

            // Only keep the sender's subgroup/supporting muscles when they describe the chosen group.
            let subgroup: String?
            var secondary: [String] = []
            if let detail, detail.muscleGroup == group {
                subgroup = detail.subgroup
                secondary = detail.secondary ?? []
            } else if let guess, guess.group == group {
                subgroup = guess.subgroup
            } else {
                subgroup = nil
            }

            let exercise = Exercise(
                name: name,
                muscleGroup: group,
                muscleSubgroup: subgroup,
                isBuiltIn: false
            )
            exercise.secondaryMuscles = secondary
            context.insert(exercise)
            return ResolvedExercise(name: name, exercise: exercise, wasCreated: true, suggestedGroup: suggested)
        }
    }

    /// Best guess at an exercise's muscles from its name, e.g. "Cable Leg Curl" → Legs / Hamstrings.
    /// Leg terms are checked first so "leg curl" and "leg extension" don't land on biceps or triceps.
    static func guessMuscles(for name: String) -> (group: MuscleGroup, subgroup: String?)? {
        let n = name.lowercased()
        func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }

        if has("tricep") { return (.triceps, nil) }  // before glutes, so "Tricep Kickback" isn't a glute move
        if has("calf", "calves") { return (.legs, "Calves") }
        if has("hamstring", "leg curl", "romanian", "rdl", "nordic") { return (.legs, "Hamstrings") }
        if has("glute", "hip thrust", "kickback", "bridge") { return (.legs, "Glutes") }
        if has("adductor") { return (.legs, "Adductors") }
        if has("abductor") { return (.legs, "Abductors") }
        if has("squat", "lunge", "leg press", "leg extension", "step up", "step-up", "quad") { return (.legs, "Quads") }
        if has("crunch", "plank", "sit-up", "sit up", "situp", "ab ", "abs", "core", "oblique", "leg raise", "knee raise", "twist") {
            return (.core, nil)
        }
        if has("pushdown", "push down", "skull", "overhead extension", "french press") {
            return (.triceps, nil)
        }
        if has("curl") { return (.biceps, nil) }
        if has("shrug") { return (.shoulders, "Traps") }
        if has("lateral raise", "side raise") { return (.shoulders, "Side Delts") }
        if has("rear delt", "rear ", "reverse fly", "reverse pec", "face pull") { return (.shoulders, "Rear Delts") }
        if has("shoulder", "overhead press", "military", "arnold", "front raise", "delt") { return (.shoulders, "Front Delts") }
        if has("pulldown", "pull-down", "pull-up", "pull up", "pullup", "chin", "lat ") { return (.back, "Lats") }
        if has("row", "deadlift", "back extension", "hyperextension") { return (.back, nil) }
        if has("bench", "chest", "fly", "flye", "pec", "push-up", "push up", "pushup", "dip") { return (.chest, nil) }
        if has("clean", "snatch", "thruster", "burpee", "swing", "carry", "sled") { return (.fullBody, nil) }
        return nil
    }
}
