import SwiftUI
import SwiftData

#if DEBUG
/// Debug-only review screen: the muscle card with sample, all-trained and resting weeks,
/// counted from real models in a throwaway store. Launch with `-GroveBodyMapGallery`.
struct BodyMapGalleryView: View {
    @State private var samples = Samples()

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                MuscleGrowthCard(coverage: samples.typical, selection: .shoulders)
                MuscleGrowthCard(coverage: samples.everything)
                MuscleGrowthCard(coverage: samples.resting, selection: .chest)
            }
            .padding(.horizontal)
            .padding(.vertical, 60)
        }
        .background(Color.groveBackground)
        .ignoresSafeArea()
    }

    @MainActor
    private struct Samples {
        let typical: MuscleCoverage
        let everything: MuscleCoverage
        let resting: MuscleCoverage

        init() {
            let schema = Schema([User.self, Exercise.self, Workout.self, ExerciseLog.self, SetLog.self, WorkoutTemplate.self,
                                 WorkoutPlan.self, Achievement.self, PersonalRecord.self, CreatineLog.self])
            let container = try! ModelContainer(for: schema, configurations: [
                ModelConfiguration("BodyMapGallery", schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            ])
            let context = ModelContext(container)
            ExerciseSeeds.seedExercises(context: context)
            let all = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []

            func workout(daysAgo: Int, _ sets: [(String, Int)]) -> Workout {
                let workout = Workout(name: "Sample")
                context.insert(workout)
                workout.completedAt = Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now)
                for (index, entry) in sets.enumerated() {
                    guard let exercise = all.first(where: { $0.name == entry.0 }) else {
                        assertionFailure("Unknown exercise \(entry.0)")
                        continue
                    }
                    let log = ExerciseLog(exercise: exercise, orderIndex: index)
                    context.insert(log)
                    log.workout = workout
                    log.status = .completed
                    // One warmup and one unfinished set per exercise, which must not count.
                    for number in 0..<(entry.1 + 2) {
                        let set = SetLog(setNumber: number + 1, weight: 100, reps: 8)
                        context.insert(set)
                        set.isWarmup = number == 0
                        set.isCompleted = number <= entry.1
                        set.exerciseLog = log
                    }
                }
                return workout
            }

            let push = workout(daysAgo: 1, [("Barbell Bench Press", 8), ("Incline Dumbbell Press", 4), ("Overhead Press", 3)])
            let pull = workout(daysAgo: 3, [("Barbell Row", 8), ("Lat Pulldown", 6)])
            let legs = workout(daysAgo: 12, [("Barbell Squat", 5), ("Leg Curl", 4), ("Calf Raises", 4)])
            typical = MuscleCoverage(workouts: [push, pull, legs])
            everything = MuscleCoverage(workouts: [push, pull,
                workout(daysAgo: 0, [("Barbell Squat", 10), ("Leg Curl", 6), ("Calf Raises", 4), ("Plank", 5), ("Hip Thrust", 6)])])
            resting = MuscleCoverage(workouts: [legs])

            // Hand-counted totals for the sample weeks.
            assert(typical[.chest].sets == 12)
            assert(typical[.triceps].sets == 7.5)
            assert(typical[.shoulders].sets == 13)
            assert(typical[.back].sets == 14)
            assert(typical[.biceps].sets == 7)
            assert(typical[.quads].sets == 0 && typical[.quads].lastTrained != nil)
            assert(everything[.glutes].sets == 11 && everything[.hamstrings].sets == 9)
            assert(resting.isResting)
        }
    }
}
#endif
