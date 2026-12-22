import Foundation

/// Picks the one thing most worth saying at the top of Progress: good news first,
/// then a nudge for a stalled lift, then what's left in this week's plan.
struct ProgressInsightsEngine {
    static func headline(
        lifts: [LiftProgress],
        records: [PersonalRecord],
        workouts: [Workout],
        plans: [WorkoutPlan],
        currentStreak: Int,
        longestStreak: Int,
        unit: String,
        now: Date = .now
    ) -> String? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int, from date: Date) -> Date {
            calendar.date(byAdding: .day, value: offset, to: date) ?? date
        }
        let monday = day(-((calendar.component(.weekday, from: today) + 5) % 7), from: today)

        // Lifts already ignore first sessions, which are a baseline rather than a PR.
        let newPRs = lifts.filter(\.isNewPR)
        if newPRs.count > 1 { return "\(newPRs.count) new PRs in the last 7 days." }
        if let lift = newPRs.first { return "New PR on \(lift.exercise.name): \(lift.best.label(unit: unit))." }

        if currentStreak >= 3, currentStreak >= longestStreak {
            return "\(currentStreak) days is your longest streak yet."
        }

        // Only good news: a week in progress always starts out behind the last one.
        let thisWeek = volume(of: workouts, from: monday, to: day(7, from: monday))
        let lastWeek = volume(of: workouts, from: day(-7, from: monday), to: monday)
        if lastWeek > 0, thisWeek > lastWeek * 1.05 {
            return "You've lifted \(Int((thisWeek / lastWeek - 1) * 100))% more than last week."
        }

        if let stalled = stalledLift(lifts: lifts, records: records, today: today, monthAgo: day(-30, from: today), twoMonthsAgo: day(-60, from: today)) {
            return "No PR on \(stalled.name) in \(stalled.days) days. A lighter week or a variation can help."
        }

        let planned = plans.filter { !$0.isRestDay && $0.date >= monday && $0.date < day(7, from: monday) }
        let left = planned.filter { $0.date >= today && $0.completedWorkout == nil }.count
        if left > 0 { return "\(left) \(left == 1 ? "workout" : "workouts") left in this week's plan." }
        if !planned.isEmpty, planned.allSatisfy({ $0.completedWorkout != nil }) { return "You finished this week's plan." }
        return nil
    }

    /// The lift that has gone longest without a PR, if it's still being trained and nothing else is improving.
    private static func stalledLift(
        lifts: [LiftProgress], records: [PersonalRecord], today: Date, monthAgo: Date, twoMonthsAgo: Date
    ) -> (name: String, days: Int)? {
        let weightRecords = records.filter { $0.type == .maxWeight }
        guard weightRecords.allSatisfy({ $0.achievedAt < monthAgo }) else { return nil }
        // A dropped exercise isn't stalling, so only lifts done in the last month count.
        let latest = lifts.filter { $0.lastDone >= monthAgo }.compactMap { lift -> (name: String, date: Date)? in
            weightRecords.filter { $0.exercise?.id == lift.id }.map(\.achievedAt).max().map { (lift.exercise.name, $0) }
        }
        guard let oldest = latest.filter({ $0.date < twoMonthsAgo }).min(by: { $0.date < $1.date }) else { return nil }
        let calendar = Calendar.current
        // Whole calendar days, so an evening PR doesn't come out a day short.
        return (oldest.name, calendar.dateComponents([.day], from: calendar.startOfDay(for: oldest.date), to: today).day ?? 0)
    }

    private static func volume(of workouts: [Workout], from start: Date, to end: Date) -> Double {
        workouts
            .filter { ($0.completedAt ?? .distantPast) >= start && ($0.completedAt ?? .distantPast) < end }
            .flatMap(\.exercises).filter { $0.status == .completed }
            .flatMap(\.sets).filter { $0.isCompleted && !$0.isWarmup && $0.bodyweightModifier != .assisted }
            .reduce(0) { $0 + ($1.weight ?? 0) * Double($1.reps ?? 0) }
    }
}
