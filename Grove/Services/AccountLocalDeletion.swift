import SwiftData

/// Deletes everything the user made on this phone.
///
/// Deleting the `User` alone isn't enough: templates and workouts in progress aren't linked
/// to it, so its cascade rules leave them behind for the next account.
@MainActor
enum AccountLocalDeletion {
    static func run(context: ModelContext) throws {
        do {
            try deleteAll(User.self, in: context)
            try deleteAll(Workout.self, in: context)
            try deleteAll(ExerciseLog.self, in: context)
            try deleteAll(SetLog.self, in: context)
            try deleteAll(WorkoutPlan.self, in: context)
            try deleteAll(WorkoutTemplate.self, in: context)
            try deleteAll(PersonalRecord.self, in: context)
            try deleteAll(Achievement.self, in: context)
            try deleteAll(CreatineLog.self, in: context)
            // The built-in library ships with the app; only what the user changed goes.
            for exercise in try context.fetch(FetchDescriptor<Exercise>()) {
                if exercise.isBuiltIn {
                    exercise.removalCount = 0
                    exercise.restSeconds = nil
                } else {
                    context.delete(exercise)
                }
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private static func deleteAll<T: PersistentModel>(_ type: T.Type, in context: ModelContext) throws {
        for model in try context.fetch(FetchDescriptor<T>()) where !model.isDeleted {
            context.delete(model)
        }
    }
}
