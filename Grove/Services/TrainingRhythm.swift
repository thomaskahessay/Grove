import Foundation

/// How regularly someone trains: workouts per week against their goal, and how much of the plan got done.
struct TrainingRhythm {
    struct Week: Identifiable {
        let id: Date // Monday
        let workouts: Int
        let isCurrent: Bool
        /// False for weeks before the first logged workout, which shouldn't count as missed.
        let hasStarted: Bool
    }

    static let weekCount = 8
    static let planDays = 28

    /// Oldest first, ending with the current week.
    let weeks: [Week]
    let goal: Int
    let plannedWorkouts: Int
    let completedPlans: Int

    init(workouts: [Workout], plans: [WorkoutPlan], goal: Int, now: Date = .now) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let sinceMonday = (calendar.component(.weekday, from: today) + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -sinceMonday, to: today) ?? today
        let dates = workouts.compactMap(\.completedAt)
        let first = dates.min()

        self.goal = max(goal, 1)
        weeks = (0..<Self.weekCount).reversed().map { offset in
            let start = calendar.date(byAdding: .day, value: -7 * offset, to: monday) ?? monday
            let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
            return Week(
                id: start,
                workouts: dates.filter { $0 >= start && $0 < end }.count,
                isCurrent: offset == 0,
                hasStarted: first.map { $0 < end } ?? false
            )
        }

        // Today's workout only counts once it's done, so the number doesn't dip every morning.
        let planStart = calendar.date(byAdding: .day, value: -Self.planDays, to: today) ?? today
        let due = plans.filter {
            !$0.isRestDay && $0.date >= planStart
                && ($0.date < today || (calendar.isDate($0.date, inSameDayAs: today) && $0.completedWorkout != nil))
        }
        plannedWorkouts = due.count
        completedPlans = due.filter { $0.completedWorkout != nil }.count
    }

    func metGoal(_ week: Week) -> Bool { week.workouts >= goal }

    /// A seed for no workouts, growing toward a bush in flower at the goal.
    func stage(for week: Week) -> PlantStage {
        guard week.workouts > 0 else { return .seed }
        if metGoal(week) { return .floweringBush }
        return Double(week.workouts) / Double(goal) < 0.5 ? .sprout : .youngPlant
    }

    var takeaway: String {
        // The current week only joins in once it's met; until then it's still in progress.
        let counted = weeks.filter { $0.hasStarted && (!$0.isCurrent || metGoal($0)) }
        let met = counted.filter(metGoal).count
        if counted.count > 1, met > 0 {
            if met == counted.count { return "You've reached your goal \(met) weeks in a row." }
            return "You reached your goal in \(met) of the last \(counted.count) weeks."
        }
        guard let current = weeks.last else { return "" }
        if metGoal(current) { return "You reached your goal this week." }
        let left = goal - current.workouts
        return "\(left) more \(left == 1 ? "workout" : "workouts") this week and your plant blooms."
    }
}
