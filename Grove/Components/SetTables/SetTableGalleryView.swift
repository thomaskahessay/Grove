import SwiftUI
import SwiftData

#if DEBUG
/// Debug-only review screen: both set layouts with ordinary and awkward workouts, from real
/// models in a throwaway store. Launch with `-GroveSetTableGallery`, then optionally
/// `share`, `full` or `summary` to show one part.
struct SetTableGalleryView: View {
    @State private var sample = Sample()
    @Environment(\.colorScheme) private var colorScheme

    private var part: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-GroveSetTableGallery"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                switch part {
                case "share": shareCard(detailed: false)
                case "full": shareCard(detailed: true)
                case "summary":
                    ForEach(sample.logs, id: \.id) { log in
                        ExerciseSummaryRow(exerciseLog: log, unitLabel: "lbs",
                                           prSetID: log.sets.first { sample.prSetIDs.contains($0.id) }?.id)
                    }
                default:
                    box("New post") { SetSummaryTable(rows: sample.posted.map(SetSummaryTable.Row.init)) }
                    box("Weights hidden") { SetSummaryTable(rows: sample.hidden.map(SetSummaryTable.Row.init)) }
                    box("Post from build 15") { SetSummaryTable(rows: sample.old.map(SetSummaryTable.Row.init)) }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 60)
        }
        .background(Color.groveBackground)
        .ignoresSafeArea()
    }

    private func shareCard(detailed: Bool) -> some View {
        WorkoutShareCardView(workout: sample.workout, prCount: 1, prSetIDs: sample.prSetIDs, unitLabel: "lbs",
                             colorScheme: colorScheme, detailed: detailed)
    }

    private func box(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
        .padding(14)
        .background(Color.groveCardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @MainActor
    private struct Sample {
        private let container: ModelContainer
        let workout: Workout
        let logs: [ExerciseLog]
        let prSetIDs: Set<UUID>
        let posted: [SharedExercise]
        let hidden: [SharedExercise]
        let old: [SharedExercise]

        init() {
            let schema = Schema([User.self, Exercise.self, Workout.self, ExerciseLog.self, SetLog.self, WorkoutTemplate.self,
                                 WorkoutPlan.self, Achievement.self, PersonalRecord.self, CreatineLog.self])
            container = try! ModelContainer(for: schema, configurations: [
                ModelConfiguration("SetTableGallery", schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            ])
            let context = container.mainContext
            let workout = Workout(name: "Push")
            context.insert(workout)
            workout.completedAt = .now

            /// Adds a warmup first and an unfinished set last, and saves the sets out of order.
            func add(_ name: String, _ sets: [(Double?, Int?, BodyweightModifier?)], isBodyweight: Bool = false,
                     skipped: Bool = false, warmup: Bool = true) -> ExerciseLog {
                let exercise = Exercise(name: name, muscleGroup: .chest, isBuiltIn: true, isBodyweight: isBodyweight)
                context.insert(exercise)
                let log = ExerciseLog(exercise: exercise, orderIndex: workout.exercises.count)
                context.insert(log)
                log.workout = workout
                log.status = skipped ? .skipped : .completed
                guard !skipped else { return log }
                var all: [(set: SetLog, done: Bool, warmup: Bool)] = []
                if warmup { all.append((SetLog(setNumber: 1, weight: 15, reps: 12), true, true)) }
                for set in sets {
                    all.append((SetLog(setNumber: all.count + 1, weight: set.0, reps: set.1, bodyweightModifier: set.2), true, false))
                }
                all.append((SetLog(setNumber: all.count + 1, weight: 999, reps: 99), false, false))
                for entry in all.reversed() {
                    context.insert(entry.set)
                    entry.set.isCompleted = entry.done
                    entry.set.isWarmup = entry.warmup
                    entry.set.exerciseLog = log
                }
                return log
            }

            let same = add("Barbell Bench Press", [(35, 6, nil), (35, 6, nil), (35, 6, nil)])
            let drop = add("Lateral Raise", [(10, 8, nil), (10, 8, nil), (10, 6, nil)])
            let climb = add("Single-Arm Incline Dumbbell Bench Press", [(22.5, 10, nil), (27.5, 8, nil), (32.5, 8, nil), (32.5, 6, nil)])
            let pull = add("Pull-Up", [(nil, 9, .bodyweight), (nil, 12, .bodyweight), (nil, 1, .bodyweight)], isBodyweight: true, warmup: false)
            let dips = add("Dips", [(nil, 15, .bodyweight), (25, 8, .weighted)], isBodyweight: true, warmup: false)
            let assisted = add("Assisted Dip", [(60, 10, .assisted), (40, 8, .assisted)], isBodyweight: true, warmup: false)
            let skipped = add("Cable Fly", [], skipped: true)
            logs = [same, drop, climb, pull, dips, assisted, skipped]
            try! context.save()
            self.workout = workout
            prSetIDs = Set(climb.sets.filter { $0.weight == 32.5 && $0.reps == 8 }.map(\.id))

            /// Through real JSON, the way a post travels.
            func travel(_ entries: [[String: Any]]) -> [SharedExercise] {
                let data = try! JSONSerialization.data(withJSONObject: entries)
                return (try! JSONSerialization.jsonObject(with: data) as! [[String: Any]]).map(SharedExercise.init(feedEntry:))
            }
            let finished = logs.dropLast()
            posted = travel(finished.map { SharedExercise.feedEntry(for: $0, shareWeights: true, units: .imperial, isPR: $0 === climb) })
            hidden = travel(finished.map { SharedExercise.feedEntry(for: $0, shareWeights: false, units: .imperial, isPR: nil) })
            old = travel([
                ["name": "Barbell Row", "isPR": true, "sets": [["weight": 95, "reps": 8], ["weight": 115.0, "reps": 5], ["weight": 115.0, "reps": 6], ["weight": 115.0, "reps": NSNull()]]],
                ["name": "Push-Up", "sets": [["weight": NSNull(), "reps": 20], ["weight": NSNull(), "reps": 15]]],
                ["name": "Plank", "sets": [["weight": NSNull(), "reps": NSNull()]]],
                ["name": "Leg Press", "setCount": 4],
                ["name": "Curl", "sets": [[String: Any]]()]
            ])

            func expect<T: Equatable>(_ value: T, _ wanted: T, _ what: String) {
                if value != wanted { print("SET-CHECK-FAILED \(what): got \(value), wanted \(wanted)") }
            }
            expect(posted.map(\.best), ["35 lbs × 6", "10 lbs × 8", "32.5 lbs × 8", "12 reps", "+25 lbs × 8", "40 lbs assist × 8"], "posted best")
            expect(posted.map(\.setCount), [3, 3, 4, 3, 2, 2], "posted counts")
            expect(posted[1].sets.map(\.reps), [8, 8, 6], "posted order")
            expect(posted[2].sets.map(\.isPR), [false, false, true, false], "posted PR")
            expect(finished.map { SetSummaryTable.Row($0, unit: "lbs", prSetIDs: prSetIDs).best }, posted.map(\.best), "own matches posted")
            expect(finished.map { SetEntry.finished(in: $0).filter { !$0.isWarmup } } , posted.map { $0.sets.map { var s = $0; s.isPR = false; return s } }, "sets survive posting")
            expect(hidden.map(\.setCount), [3, 3, 4, 3, 2, 2], "hidden counts")
            expect(hidden.map(\.best), Array(repeating: nil, count: 6), "hidden best")
            expect(old.map(\.best), ["115 lbs × 6", "20 reps", nil, nil, nil], "old best")
            expect(old.map(\.setCount), [3, 2, 1, 4, 0], "old counts")
            expect(old[0].sets.map(\.isPR), [false, false, true], "old PR")
            print("SET-CHECKS-DONE")
        }
    }
}
#endif
