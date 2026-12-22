import Foundation
import SwiftData

struct ExerciseResolver {

    struct ResolvedExercise {
        let name: String
        let exercise: Exercise?
        let wasCreated: Bool
        /// The muscles a missing exercise would be created with.
        var suggestedMuscles = MuscleProfile(main: nil)
    }

    /// Resolves exercise names to local Exercise objects via case-insensitive name matching.
    /// Built-in exercises (~180) are seeded identically on all devices by name, so they always match.
    /// A missing exercise takes its muscles from the user's pick in `choices` (keyed by lowercased name),
    /// then the sender's `details`, then its name. If none of those help it's left as Full Body.
    static func resolve(
        names: [String],
        allExercises: [Exercise],
        context: ModelContext,
        createMissing: Bool = false,
        details: [SharedExerciseInfo] = [],
        choices: [String: MuscleProfile] = [:]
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
        var created: [String: Exercise] = [:]

        return names.map { name in
            let key = name.lowercased()
            if let match = lookup[key] ?? created[key] {
                return ResolvedExercise(name: name, exercise: match, wasCreated: false)
            }

            let exercise = detailLookup[key]?.makeExercise() ?? Exercise(name: name, muscleGroup: .fullBody, isBuiltIn: false)
            let muscles = choices[key] ?? exercise.muscles
            guard createMissing else {
                return ResolvedExercise(name: name, exercise: nil, wasCreated: false, suggestedMuscles: muscles)
            }
            // Nothing known about it: leave it unset rather than recording "no muscles" as a choice.
            if muscles != MuscleProfile(main: nil) { exercise.setMuscles(muscles) }
            context.insert(exercise)
            created[key] = exercise
            return ResolvedExercise(name: name, exercise: exercise, wasCreated: true, suggestedMuscles: muscles)
        }
    }
}
