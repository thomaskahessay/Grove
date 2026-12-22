import SwiftUI
import SwiftData

#if DEBUG
/// Debug-only review screen: the muscle and lifts cards with sample, all-trained and resting
/// weeks, counted from real models in a throwaway store. Launch with `-GroveBodyMapGallery`.
struct BodyMapGalleryView: View {
    @State private var samples = Samples()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    section(samples.typical, samples.lifts)
                    section(samples.everything, [])
                    section(samples.resting, [])
                }
                .padding(.horizontal)
                .padding(.vertical, 60)
            }
            .background(Color.groveBackground)
            .ignoresSafeArea()
        }
    }

    private func section(_ coverage: MuscleCoverage, _ lifts: [LiftProgress]) -> some View {
        GrowthSection(coverage: coverage, lifts: lifts, unit: "lbs", openLift: { _ in }, showAllLifts: {})
    }

    @MainActor
    private struct Samples {
        // Kept alive because the lifts hold on to its exercises.
        private let container: ModelContainer
        let lifts: [LiftProgress]
        let typical: MuscleCoverage
        let everything: MuscleCoverage
        let resting: MuscleCoverage

        init() {
            let schema = Schema([User.self, Exercise.self, Workout.self, ExerciseLog.self, SetLog.self, WorkoutTemplate.self,
                                 WorkoutPlan.self, Achievement.self, PersonalRecord.self, CreatineLog.self])
            container = try! ModelContainer(for: schema, configurations: [
                ModelConfiguration("BodyMapGallery", schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            ])
            let context = ModelContext(container)
            ExerciseSeeds.seedExercises(context: context)
            let all = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []

            func workout(daysAgo: Int, _ sets: [(String, Int)], weight: Double = 100, mode: BodyweightModifier? = nil) -> Workout {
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
                        let set = SetLog(setNumber: number + 1, weight: weight, reps: 8, bodyweightModifier: mode)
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

            func record(_ name: String, _ weight: Double, daysAgo: Int) -> PersonalRecord {
                let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
                let record = PersonalRecord(exercise: all.first { $0.name == name }!, weight: weight, reps: 8, achievedAt: date)
                context.insert(record)
                return record
            }

            // Bench climbs to a PR over eight sessions, the first outside the trend. Dips lose assistance.
            let bench = [(70, 60.0), (45, 70), (38, 80), (31, 80), (24, 85), (17, 90), (10, 95)]
                .map { workout(daysAgo: $0.0, [("Barbell Bench Press", 3)], weight: $0.1) }
            let dips = [(20, 50.0), (5, 30)].map { workout(daysAgo: $0.0, [("Chest Dips", 3)], weight: $0.1, mode: .assisted) }
            lifts = LiftProgress.all(
                workouts: [push, pull, legs] + bench + dips,
                records: [record("Barbell Bench Press", 60, daysAgo: 70), record("Barbell Bench Press", 100, daysAgo: 1),
                          record("Overhead Press", 100, daysAgo: 1), record("Barbell Squat", 100, daysAgo: 12)]
            )
            func lift(_ name: String) -> LiftProgress { lifts.first { $0.exercise.name == name }! }
            assert(lifts.first?.exercise.name == "Barbell Bench Press" && lift("Barbell Bench Press").isNewPR)
            assert(lift("Barbell Bench Press").trend.map(\.weight) == [70, 80, 80, 85, 90, 95, 100])
            assert(lift("Barbell Bench Press").trendLabel(unit: "lbs") == "+30 lbs in 8 weeks")
            assert(!lift("Overhead Press").isNewPR, "A first session is a baseline")
            assert(lift("Chest Dips").best.weight == 30, "Less assistance is better")
            assert(lift("Chest Dips").trendLabel(unit: "lbs") == "20 lbs less assist in 8 weeks")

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
