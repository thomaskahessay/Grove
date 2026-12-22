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
                    rhythmCard(samples.rhythm, samples.feel, streak: 9, creatine: .init(logged: 15, daysSoFar: 21))
                    section(samples.everything, [])
                    section(samples.resting, [])
                    rhythmCard(samples.newcomer, FeelStats(workouts: []), streak: 1, creatine: nil)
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

    private func rhythmCard(_ rhythm: TrainingRhythm, _ feel: FeelStats, streak: Int, creatine: RhythmCard.Creatine?) -> some View {
        RhythmCard(rhythm: rhythm, plantStyle: .default, currentStreak: streak, longestStreak: 23,
                   feel: feel, creatine: creatine, openCreatine: {})
    }

    @MainActor
    private struct Samples {
        // Kept alive because the lifts hold on to its exercises.
        private let container: ModelContainer
        let lifts: [LiftProgress]
        let rhythm: TrainingRhythm
        let newcomer: TrainingRhythm
        let feel: FeelStats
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
            // Fixed to a Wednesday, so the weeks come out the same whenever this runs.
            let calendar = Calendar.current
            let monday = calendar.dateInterval(of: .weekOfYear, for: .now).map { calendar.startOfDay(for: $0.start) } ?? .now
            let weekStart = calendar.nextDate(after: monday.addingTimeInterval(-1), matching: .init(weekday: 2), matchingPolicy: .nextTime) ?? monday
            let wednesday = calendar.date(byAdding: .hour, value: 60, to: weekStart) ?? .now
            func trained(_ perWeek: [Int]) -> [Workout] {
                perWeek.enumerated().flatMap { index, count in
                    (0..<count).map { day in
                        let session = Workout(name: "Sample")
                        context.insert(session)
                        let weeksAgo = perWeek.count - 1 - index
                        session.completedAt = calendar.date(byAdding: .hour, value: 9 + 24 * (day - 7 * weeksAgo), to: weekStart)
                        session.feelRating = 3 + (index + day) % 3
                        return session
                    }
                }
            }
            func plan(daysAgo: Int, done: Bool) -> WorkoutPlan {
                let plan = WorkoutPlan(date: calendar.startOfDay(for: calendar.date(byAdding: .day, value: -daysAgo, to: wednesday) ?? .now))
                context.insert(plan)
                plan.completedWorkout = done ? legs : nil
                return plan
            }
            let steady = trained([1, 3, 0, 4, 2, 3, 3, 1])
            // Today's unfinished plan and one older than four weeks must not count.
            let plans = [plan(daysAgo: 0, done: false), plan(daysAgo: 2, done: true), plan(daysAgo: 5, done: false),
                         plan(daysAgo: 7, done: true), plan(daysAgo: 40, done: true)]
            let steadyRhythm = TrainingRhythm(workouts: steady, plans: plans, goal: 3, now: wednesday)
            let firstWeek = TrainingRhythm(workouts: trained([2]), plans: [], goal: 3, now: wednesday)
            feel = FeelStats(workouts: steady)
            assert(steadyRhythm.weeks.map(\.workouts) == [1, 3, 0, 4, 2, 3, 3, 1])
            assert(steadyRhythm.takeaway == "You reached your goal in 4 of the last 7 weeks.")
            assert(steadyRhythm.plannedWorkouts == 3 && steadyRhythm.completedPlans == 2)
            assert(firstWeek.weeks.filter(\.hasStarted).count == 1)
            assert(firstWeek.takeaway == "1 more workout this week and your plant blooms.")
            rhythm = steadyRhythm
            newcomer = firstWeek

            func lift(_ name: String) -> LiftProgress { lifts.first { $0.exercise.name == name }! }
            assert(lifts.first?.exercise.name == "Barbell Bench Press" && lift("Barbell Bench Press").isNewPR)
            assert(lift("Barbell Bench Press").trend.map(\.weight) == [70, 80, 80, 85, 90, 95, 100])
            assert(lift("Barbell Bench Press").trendLabel(unit: "lbs") == "+30 lbs in 8 weeks")
            assert(!lift("Overhead Press").isNewPR, "A first session is a baseline")
            assert(lift("Chest Dips").best.weight == 30, "Less assistance is better")
            assert(lift("Chest Dips").trendLabel(unit: "lbs") == "20 lbs less assist in 8 weeks")

            Self.checkPRs(context: context)

            func headline(_ workouts: [Workout] = [], lifts: [LiftProgress] = [], records: [PersonalRecord] = [],
                          plans: [WorkoutPlan] = [], streak: Int = 0, now: Date = .now) -> String? {
                ProgressInsightsEngine.headline(lifts: lifts, records: records, workouts: workouts, plans: plans,
                                                currentStreak: streak, longestStreak: streak, unit: "lbs", now: now)
            }
            assert(headline(lifts: lifts, streak: 9) == "New PR on Barbell Bench Press: 100 lbs × 8.")
            assert(headline(streak: 9) == "9 days is your longest streak yet.")
            assert(headline(streak: 1) == nil, "Day one isn't a record worth announcing")
            // 5 working sets this week against 4 the week before, then the other way round.
            func squats(_ sets: Int, weeksAgo: Int) -> Workout {
                let session = workout(daysAgo: 0, [("Barbell Squat", sets)])
                session.completedAt = calendar.date(byAdding: .day, value: -7 * weeksAgo, to: weekStart.addingTimeInterval(36_000))
                return session
            }
            assert(headline([squats(5, weeksAgo: 0), squats(4, weeksAgo: 1)], now: wednesday) == "You've lifted 25% more than last week.")
            assert(headline([squats(4, weeksAgo: 0), squats(5, weeksAgo: 1)], now: wednesday) == nil)
            let oldRecord = record("Leg Curl", 100, daysAgo: 75)
            let legLifts = LiftProgress.all(workouts: [legs], records: [oldRecord])
            assert(headline(lifts: legLifts, records: [oldRecord])?.hasPrefix("No PR on Leg Curl in 75 days.") == true)
            assert(headline(plans: plans, now: wednesday) == "1 workout left in this week's plan.")
            assert(headline(plans: [plans[1]], now: wednesday) == "You finished this week's plan.")

            Self.checkMuscles(all: all, context: context)
            Self.checkStrength(all: all)
            Self.checkWeekOrder(schema: schema)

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

        /// The badge during a workout and the PRs saved at the end must always agree.
        private static func checkPRs(context: ModelContext) {
            typealias Entry = (weight: Double?, reps: Int, mode: BodyweightModifier)
            let user = User(appleUserID: "gallery")
            context.insert(user)

            /// Checks live PRs for `sets` (positions, 0-based) and returns what each line says.
            func live(_ sets: [Entry], records: [Entry] = [], bodyweight: Bool = false,
                      edit: ([SetLog]) -> Void = { _ in }) -> [Int: String] {
                let exercise = Exercise(name: "PR Check", muscleGroup: .chest, isBuiltIn: false)
                exercise.isBodyweight = bodyweight
                context.insert(exercise)
                let saved = records.map { entry in
                    let record = PersonalRecord(exercise: exercise, weight: entry.weight ?? 0, reps: entry.reps, achievedAt: .distantPast)
                    if entry.mode == .bodyweight { record.type = .maxReps; record.value = Double(entry.reps) }
                    context.insert(record)
                    return record
                }
                let workout = Workout(name: "PR Check")
                context.insert(workout)
                let log = ExerciseLog(exercise: exercise, orderIndex: 0)
                context.insert(log)
                log.workout = workout
                log.status = .completed
                let logged = sets.enumerated().map { index, entry in
                    let set = SetLog(setNumber: index + 1, weight: entry.weight, reps: entry.reps, bodyweightModifier: entry.mode)
                    context.insert(set)
                    set.isCompleted = true
                    set.exerciseLog = log
                    return set
                }
                edit(logged)
                let found = PRDetectionService.livePRs(in: log.sets, isBodyweight: bodyweight, records: saved)
                let final = PRDetectionService.detectAndSavePRs(for: workout, user: user, context: context)
                assert(Set(found.map(\.set.id)) == Set(final.compactMap(\.newPR.setLogID)), "Badge and summary disagree")
                return Dictionary(uniqueKeysWithValues: found.map { ($0.set.setNumber - 1, $0.gain(unit: "lbs")) })
            }
            func lift(_ weight: Double, _ reps: Int) -> Entry { (weight, reps, .none) }
            func body(_ reps: Int) -> Entry { (nil, reps, .bodyweight) }
            func added(_ weight: Double, _ reps: Int) -> Entry { (weight, reps, .weighted) }

            assert(live([lift(190, 3)], records: [lift(185, 5)]) == [0: "+5 lbs over your best"], "Heavier for fewer reps")
            assert(live([lift(187.5, 5)], records: [lift(185, 5)]) == [0: "+2.5 lbs over your best"])
            assert(live([lift(185, 6)], records: [lift(185, 5)]) == [0: "+1 rep at 185 lbs"])
            assert(live([lift(185, 5), lift(180, 12)], records: [lift(185, 5)]).isEmpty, "Matching isn't beating")
            assert(live([lift(500, 5)]).isEmpty, "A first time is a baseline")
            assert(live([lift(190, 5), lift(195, 3), lift(190, 8)], records: [lift(185, 5)]) == [1: "+10 lbs over your best"], "Only the best set")
            assert(live([lift(190, 5), lift(190, 5)], records: [lift(185, 5)]) == [0: "+5 lbs over your best"], "First of a tie")
            // Two records share a weight: the one with more reps is the one to beat, in either order.
            assert(live([lift(100, 6)], records: [lift(100, 5), lift(100, 8)]).isEmpty)
            assert(live([lift(100, 6)], records: [lift(100, 8), lift(100, 5)]).isEmpty)
            assert(live([lift(190, 5), lift(195, 5)], records: [lift(185, 5)]) { $0[1].isCompleted = false } == [0: "+5 lbs over your best"], "Unchecking moves it back")
            assert(live([lift(300, 5)], records: [lift(185, 5)]) { $0[0].isWarmup = true }.isEmpty)
            assert(live([lift(300, 5)], records: [lift(185, 5)]) { $0[0].reps = nil }.isEmpty)
            assert(live([body(12), added(30, 5)], records: [body(10), added(25, 5)], bodyweight: true)
                   == [0: "+2 reps over your best", 1: "+5 lbs over your best"], "Separate records")
            assert(live([(20, 30, .assisted)], records: [body(10), added(25, 5)], bodyweight: true).isEmpty)
        }

        /// Rearranging the week, then saving Edit full plan without changes, must keep every workout
        /// on its day with its own exercises.
        private static func checkWeekOrder(schema: Schema) {
            func check(_ split: SplitType, _ slots: [Int], order: [Int], mode: PlanSetupMode = .generate, custom: [CustomDayConfig] = []) {
                let container = try! ModelContainer(for: schema, configurations: [
                    ModelConfiguration("WeekOrder-\(UUID())", schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
                ])
                let context = ModelContext(container)
                ExerciseSeeds.seedExercises(context: context)
                let all = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
                let user = User(appleUserID: "week")
                context.insert(user)

                func week() -> [WorkoutTemplate] {
                    let saved = (try? context.fetch(FetchDescriptor<WorkoutTemplate>())) ?? []
                    return user.weeklyTemplateIDs.compactMap { id in saved.first { $0.id == id } }
                }
                func contents() -> [String] { week().map { "\($0.name) \($0.exerciseIDs)" } }
                /// Every plan from today on follows the saved week, once per day.
                func plansFollowWeek() -> Bool {
                    let calendar = Calendar.current
                    let plans = ((try? context.fetch(FetchDescriptor<WorkoutPlan>())) ?? []).filter { !$0.isDeleted }
                    let expected = Dictionary(uniqueKeysWithValues: zip(user.preferredTrainingSlots, week().map(\.id)))
                    return Set(plans.map(\.date)).count == plans.count && !plans.isEmpty && plans.allSatisfy {
                        $0.template?.id == expected[(calendar.component(.weekday, from: $0.date) + 5) % 7]
                    }
                }

                let state = SmartBuilderState()
                state.setupMode = .generate
                state.daysPerWeek = slots.count
                state.trainingDaySlots = slots
                state.selectedSplit = split
                state.customDayConfigs = custom
                state.dayExerciseSelections = SmartBuilderEngine.generateDefaults(state: state, allExercises: all)
                // Twins like Upper A and Upper B start out identical, so make every day distinct.
                for day in slots.indices { state.dayExerciseSelections[day]?.append(all[day]) }
                SmartBuilderEngine.createPlan(state: state, user: user, context: context)

                let before = contents()
                SmartBuilderEngine.updateTrainingDays(slots, order: order, user: user, context: context)
                let moved = contents()
                assert(moved == order.map { before[$0] } && moved != before, "\(split) didn't move")
                assert(plansFollowWeek(), "\(split) plans don't match the week")

                let edit = SmartBuilderState(from: user)
                edit.setupMode = mode
                if mode == .ownRoutine {
                    edit.prepareDayNames(existingNames: week().map(\.name))
                    let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
                    for (day, template) in week().enumerated() {
                        edit.dayExerciseSelections[day] = template.exerciseIDs.compactMap { byID[$0] }
                    }
                    edit.finalizeOwnRoutine()
                } else {
                    edit.dayExerciseSelections = SmartBuilderEngine.generateDefaultsForEdit(state: edit, allExercises: all, existingTemplates: week())
                }
                SmartBuilderEngine.updatePlan(state: edit, user: user, context: context)
                assert(contents() == moved, "\(split) \(mode) edit: \(contents()) vs \(moved)")
                assert(plansFollowWeek(), "\(split) \(mode) plans don't match after editing")
            }
            check(.pushPullLegs, [0, 2, 4], order: [2, 1, 0])
            check(.pushPullLegs, [0, 2, 4], order: [1, 2, 0], mode: .ownRoutine)
            check(.upperLower, [0, 1, 3, 4], order: [2, 1, 0, 3])
            check(.upperLower, [0, 1, 3, 4], order: [3, 0, 1, 2])
            check(.pushPullLegs, [0, 1, 2, 3, 4, 5], order: [5, 4, 3, 2, 1, 0])
            check(.custom, [1, 3, 5], order: [2, 0, 1], custom: [
                .init(name: "Chest Day", muscleGroups: [.chest]), .init(name: "Back Day", muscleGroups: [.back]),
                .init(name: "Leg Day", muscleGroups: [.legs])
            ])
            print("WEEK-CHECKS-DONE")
        }

        /// Each history is (days ago, weight, reps), oldest first.
        private static func checkStrength(all: [Exercise]) {
            typealias Entry = (daysAgo: Int, weight: Double, reps: Int)
            func sessions(_ entries: [Entry], _ mode: BodyweightModifier = .none) -> [LiftProgress.Session] {
                entries.map { .init(date: Calendar.current.date(byAdding: .day, value: -$0.daysAgo, to: .now)!,
                                    weight: $0.weight, reps: $0.reps, mode: mode) }
            }
            /// The gain's label, "weaker", or nil.
            func trend(_ entries: [Entry], _ mode: BodyweightModifier = .none) -> String? {
                switch StrengthTrend(sessions: sessions(entries, mode)) {
                case .stronger(let gain): gain.label(unit: "lbs")
                case .weaker: "weaker"
                case nil: nil
                }
            }
            /// Weekly sessions ending yesterday.
            func weekly(_ sets: [(Double, Int)]) -> [Entry] {
                sets.enumerated().map { (1 + 7 * (sets.count - 1 - $0.offset), $0.element.0, $0.element.1) }
            }

            assert(trend(weekly([(135, 5), (135, 5), (140, 5), (145, 5), (145, 5), (145, 5)])) == "went from 135 lbs × 5 to 145 lbs × 5 in 5 weeks")
            assert(trend(weekly([(135, 5), (135, 5), (135, 6), (135, 8), (135, 8), (135, 8)])) == "went from 135 lbs × 5 to 135 lbs × 8 in 5 weeks", "Reps count")
            assert(trend(weekly([(135, 5), (135, 5), (135, 5), (135, 5), (135, 5), (185, 5)])) == nil, "One great day")
            assert(trend(weekly([(135, 5), (135, 5), (140, 5), (150, 5), (150, 5), (95, 5)])) == "went from 135 lbs × 5 to 150 lbs × 5 in 4 weeks", "One bad day")
            assert(trend(weekly([(95, 5), (150, 5), (150, 5), (150, 5), (150, 5), (150, 5)])) == nil, "A weak first day")
            assert(trend(weekly([(135, 5), (135, 5), (150, 5), (150, 5)])) == nil, "Too few sessions")
            assert(trend([(12, 135, 5), (10, 135, 5), (8, 150, 5), (5, 150, 5), (1, 150, 5)]) == nil, "Too short")
            assert(trend([(55, 135, 5), (50, 135, 5), (45, 150, 5), (30, 150, 5), (25, 150, 5)]) == nil, "Dropped lift")
            assert(trend(weekly([(135, 5), (135, 5), (135, 5), (135, 5), (135, 5), (135, 5)])) == nil, "No change")
            assert(trend(weekly([(135, 10), (135, 10), (140, 5), (145, 4), (145, 4), (145, 4)])) == nil, "Heavier, but far fewer reps")
            assert(trend(weekly([(100, 5), (100, 5), (80, 15), (80, 15), (80, 15), (80, 15)])) == nil, "Lighter for more reps")
            assert(trend(weekly([(150, 5), (150, 5), (140, 5), (130, 5), (130, 5), (130, 5)])) == "weaker")
            assert(trend(weekly([(60, 5), (60, 5), (60, 5), (135, 5), (135, 5), (135, 5)])) == nil, "Switched from kg to lbs")
            assert(trend(weekly([(0, 8), (0, 8), (0, 10), (0, 12), (0, 12), (0, 12)]), .bodyweight) == "went from 8 reps to 12 reps in 5 weeks")
            assert(trend(weekly([(50, 8), (50, 8), (40, 8), (30, 8), (30, 8), (30, 8)]), .assisted) == "went from 50 lbs assist × 8 to 30 lbs assist × 8 in 5 weeks")
            assert(trend(weekly([(10, 10), (10, 10), (15, 4), (15, 4), (15, 4), (15, 4)]), .weighted) == nil)

            func lift(_ name: String, _ entries: [Entry]) -> LiftProgress {
                let trend = sessions(entries)
                return LiftProgress(exercise: all.first { $0.name == name }!, workoutCount: trend.count, lastDone: trend.last!.date,
                                    best: trend.last!, trend: trend, isNewPR: false)
            }
            let up = weekly([(100, 8), (100, 8), (110, 8), (120, 8), (120, 8), (120, 8)])
            let down = weekly([(120, 8), (120, 8), (110, 8), (100, 8), (100, 8), (100, 8)])
            let bench = lift("Barbell Bench Press", up)
            let strength = MuscleStrength(lifts: [bench, lift("Barbell Squat", up), lift("Barbell Row", up)])
            assert(strength.summary == "Getting stronger lately: chest, back and quads")
            assert(strength[.triceps] == nil, "Helpers get no credit")
            assert(MuscleStrength(lifts: [bench, lift("Incline Dumbbell Press", down)]).summary == nil, "Mixed signals")
            assert(MuscleStrength(lifts: [bench, lift("Incline Dumbbell Press", up)])[.chest]?.otherLifts == 1)
            assert(MuscleStrength(lifts: []).summary == nil)
            print("STRENGTH-CHECKS-DONE")
        }

        private static func checkMuscles(all: [Exercise], context: ModelContext) {
            // Every built-in has a main muscle, and helper lists never point at a misspelled exercise.
            let names = Set(all.map(\.name))
            assert(all.allSatisfy { $0.muscles.main != nil })
            assert(Set(ExerciseSeeds.supportingMuscles.keys).union(ExerciseSeeds.mainMuscleOverrides.keys).isSubset(of: names))
            assert(all.allSatisfy { e in Set(e.regionCredits.map(\.region)).count == e.regionCredits.count })
            // The name guesser is graded against the hand-checked list.
            for exercise in all where exercise.name != "Landmine Press" {
                let guess = MuscleProfile.guess(from: exercise.name)
                if guess?.main != exercise.muscles.main {
                    print("MUSCLE-MAIN \(exercise.name): \(guess?.summary ?? "nil") vs \(exercise.muscles.summary)")
                } else if Set(guess?.helpers ?? []) != Set(exercise.muscles.helpers) {
                    print("MUSCLE-HELP \(exercise.name): \(guess?.summary ?? "nil") vs \(exercise.muscles.summary)")
                }
            }

            func custom(_ name: String, _ group: MuscleGroup, _ subgroup: String? = nil) -> Exercise {
                Exercise(name: name, muscleGroup: group, muscleSubgroup: subgroup, isBuiltIn: false)
            }
            // Saved before helpers existed: worked out from the name, but never against the chosen group.
            assert(custom("Smith Incline Bench", .chest).muscles == .init(main: .chest, helpers: [.triceps, .shoulders]))
            assert(custom("Trap Bar Deadlift", .fullBody).muscles.main == .back)
            assert(custom("Cable Row", .biceps).muscles == .init(main: .biceps))
            assert(custom("Narrow Stance Thing", .fullBody).regionCredits.isEmpty)
            assert(custom("Machine Thing", .legs, "Glutes").muscles.main == .glutes)
            // "No helpers" and Full Body picks stick.
            let picked = custom("Bench Variation", .chest)
            picked.setMuscles(.init(main: .chest))
            assert(picked.muscles == .init(main: .chest))
            for region in BodyRegion.allCases {
                picked.setMuscles(.init(main: region, helpers: [region == .core ? .back : .core]))
                assert(picked.muscles == .init(main: region, helpers: [region == .core ? .back : .core]))
            }
            picked.setMuscles(.init(main: nil, helpers: [.core, .back]))
            assert(picked.regionCredits.map(\.credit) == [0.5, 0.5])

            // Round trip through a shared link: the sender's setup wins over the name, built-ins stay local.
            let mine = custom("Garage Special", .legs)
            mine.isBodyweight = true
            mine.setMuscles(.init(main: .glutes, helpers: [.core]))
            let shared = SharedTemplate(name: "T", category: "Legs", exerciseNames: ["Barbell Squat", "Garage Special", "Cable Leg Curl X", "Mystery"],
                                        defaultSets: 3, defaultReps: 10, sharedBy: nil,
                                        exerciseDetails: [all[0], mine].compactMap(SharedExerciseInfo.init(custom:)))
            assert(shared.exerciseDetails?.count == 1)
            let received = SharedTemplate.from(url: shared.toURL()!)!
            func resolve(_ choices: [String: MuscleProfile] = [:]) -> [Exercise] {
                ExerciseResolver.resolve(names: received.exerciseNames, allExercises: all, context: context, createMissing: true,
                                         details: received.exerciseDetails ?? [], choices: choices).compactMap(\.exercise)
            }
            let imported = resolve()
            assert(imported.map(\.muscles.main) == [.quads, .glutes, .hamstrings, nil])
            assert(imported[0].isBuiltIn && imported[1].muscles.helpers == [.core] && imported[1].isBodyweight)
            assert(resolve(["mystery": .init(main: .calves)])[3].muscles.main == .calves)
            // Same trip through a feed post, plus a post from an older version with names only.
            let entry = SharedExerciseInfo(custom: mine)!.feedEntry
            assert(JSONSerialization.isValidJSONObject(entry))
            assert(SharedExerciseInfo(feedEntry: entry, name: mine.name) == SharedExerciseInfo(custom: mine))
            assert(SharedExerciseInfo(feedEntry: ["name": "Old"], name: "Old") == nil)
            print("MUSCLE-CHECKS-DONE")
        }
    }
}
#endif
