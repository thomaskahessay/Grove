import SwiftUI
import SwiftData
import Charts

struct ProgressView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(
        filter: #Predicate<Workout> { $0.completedAt != nil },
        sort: \Workout.completedAt,
        order: .reverse
    ) private var completedWorkouts: [Workout]
    @Query private var users: [User]
    @Query(sort: \PersonalRecord.achievedAt, order: .reverse) private var allRecords: [PersonalRecord]
    @Query(sort: \WorkoutPlan.date) private var allPlans: [WorkoutPlan]
    @Query private var creatineLogs: [CreatineLog]

    @Query private var catalog: [Exercise]
    @State private var page = ProgressPage.overview
    @State private var moreTrends = false
    @State private var showingExercisePicker = false
    @State private var unlockedBanner: [AchievementType] = []
    @State private var searchText = ""
    @State private var selectedExerciseForDetail: Exercise?
    @State private var achievementProgress: [AchievementService.AchievementProgress] = []
    @State private var showingCreatineCalendar = false

    private var currentUser: User? { users.first }

    private var unitLabel: String {
        currentUser?.preferredUnits == .metric ? "kg" : "lbs"
    }

    // MARK: - Computed Data

    /// Current max-weight PR per exercise, sorted by most recently achieved
    private var currentPRs: [PersonalRecord] {
        let maxWeightRecords = allRecords.filter { $0.type == .maxWeight }
        var bestByExercise: [UUID: PersonalRecord] = [:]
        for record in maxWeightRecords {
            guard let exerciseID = record.exercise?.id else { continue }
            if let existing = bestByExercise[exerciseID] {
                if record.value > existing.value || (record.value == existing.value && record.reps > existing.reps) {
                    bestByExercise[exerciseID] = record
                }
            } else {
                bestByExercise[exerciseID] = record
            }
        }
        return bestByExercise.values.sorted {
            if $0.achievedAt != $1.achievedAt { return $0.achievedAt > $1.achievedAt }
            return ($0.exercise?.name ?? "") < ($1.exercise?.name ?? "")
        }
    }

    private var exercisesWithHistory: [(exercise: Exercise, count: Int)] {
        var exerciseUsage: [UUID: (exercise: Exercise, count: Int)] = [:]
        for workout in completedWorkouts {
            for log in workout.exercises where log.exercise != nil && log.status == .completed {
                let exercise = log.exercise!
                if let existing = exerciseUsage[exercise.id] {
                    exerciseUsage[exercise.id] = (exercise, existing.count + 1)
                } else {
                    exerciseUsage[exercise.id] = (exercise, 1)
                }
            }
        }
        return exerciseUsage.values.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            return $0.exercise.name < $1.exercise.name
        }
    }

    // MARK: - Body

    var body: some View {
        screen
            // Achievements earned outside a workout (creatine, custom exercise, posting…)
            .achievementUnlockBanner($unlockedBanner)
    }

    private var screen: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if completedWorkouts.isEmpty {
                        emptyStateView
                    } else {
                        Picker("Progress", selection: $page) {
                            ForEach(ProgressPage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented)
                        TrainingDashboard(
                            snapshot: TrainingSnapshot(workouts: completedWorkouts, plans: allPlans, exercises: catalog),
                            exercises: exercisesWithHistory.map(\.exercise), unit: unitLabel,
                            userID: currentUser?.appleUserID ?? "local", page: $page,
                            detail: { selectedExerciseForDetail = $0 },
                            allExercises: { showingExercisePicker = true },
                            more: { moreTrends = true }
                        )
                    }

                    Spacer(minLength: 32)
                }
                .padding(.horizontal)
                .padding(.top, 8)
            }
            .groveNavigationBackdrop()
            .navigationTitle("Progress")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if !completedWorkouts.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("More trends", systemImage: "chart.bar.xaxis") { moreTrends = true }
                    }
                }
            }
            .navigationDestination(isPresented: $moreTrends) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        weeklySummaryCard
                        muscleBalanceCard
                        prShowcase
                        exerciseProgressSection
                        consistencySection
                        let feelStats = FeelStats(workouts: completedWorkouts)
                        if feelStats.hasEnoughData {
                            FeelTrendCard(stats: feelStats)
                        }
                        if currentUser?.trackCreatine == true {
                            creatineConsistencyCard
                                .onTapGesture { showingCreatineCalendar = true }
                        }
                        programSection
                        insightsCard
                        achievementsSection
                    }.padding()
                }
                .groveNavigationBackdrop()
                .navigationTitle("More trends")
                .navigationBarTitleDisplayMode(.inline)
            }
            .navigationDestination(item: $selectedExerciseForDetail) { exercise in
                ExerciseProgressDetailView(initialExercise: exercise)
            }
            .sheet(isPresented: $showingExercisePicker) {
                ExercisePickerSheet(
                    exercises: exercisesWithHistory,
                    selectedExercise: Binding(
                        get: { selectedExerciseForDetail },
                        set: { newVal in
                            selectedExerciseForDetail = newVal
                        }
                    ),
                    searchText: $searchText
                )
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showingCreatineCalendar) {
                if let user = currentUser {
                    CreatineCalendarSheet(user: user)
                        .presentationDetents([.medium, .large])
                }
            }
            .onAppear { loadAchievements() }
            .onChange(of: currentUser?.achievements.count) { _, _ in loadAchievements() }
        }
    }

    private func totalVolume(for workouts: [Workout]) -> Double {
        var volume: Double = 0
        for workout in workouts {
            for log in workout.exercises where log.status == .completed {
                for set in log.sets where set.isCompleted && !set.isWarmup && set.bodyweightModifier != .assisted {
                    volume += (set.weight ?? 0) * Double(set.reps ?? 0)
                }
            }
        }
        return volume
    }

    // MARK: - Section 1: Weekly Summary

    private var weeklySummaryCard: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let weekday = calendar.component(.weekday, from: today)
        let daysBack = weekday == 1 ? 6 : weekday - 2
        let monday = calendar.date(byAdding: .day, value: -daysBack, to: today)!
        let sunday = calendar.date(byAdding: .day, value: 6, to: monday)!

        let weekWorkouts = completedWorkouts.filter { workout in
            guard let date = workout.completedAt else { return false }
            return date >= monday && date < calendar.date(byAdding: .day, value: 1, to: sunday)!
        }

        let weekPlans = allPlans.filter { $0.date >= monday && $0.date <= sunday }
        let plannedCount = weekPlans.filter { !$0.isRestDay }.count
        let completedCount = weekWorkouts.count

        let weekVolume: Double = totalVolume(for: weekWorkouts)

        let duration = weekWorkouts.reduce(0.0) { $0 + $1.duration }
        let minutes = Int(duration / 60)
        let time = minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes) min"
        let avgMinutes = completedCount == 0 ? 0 : minutes / completedCount

        // Last week volume for trend badge
        let lastMonday = calendar.date(byAdding: .day, value: -7, to: monday)!
        let lastWeekCutoff = calendar.date(byAdding: .day, value: -7, to: Date())!
        let lastWeekWorkouts = completedWorkouts.filter { workout in
            guard let date = workout.completedAt else { return false }
            return date >= lastMonday && date <= lastWeekCutoff
        }
        let lastWeekVolume: Double = totalVolume(for: lastWeekWorkouts)
        let volumeTrendIcon: String = {
            guard lastWeekVolume > 0, weekVolume > 0 else { return "" }
            let change = ((weekVolume - lastWeekVolume) / lastWeekVolume) * 100
            if change > 5 { return "arrow.up.right" }
            else if change < -5 { return "arrow.down.right" }
            else { return "arrow.right" }
        }()
        let volumeTrendColor: Color = {
            guard lastWeekVolume > 0, weekVolume > 0 else { return .secondary }
            let change = ((weekVolume - lastWeekVolume) / lastWeekVolume) * 100
            if change > 5 { return Color.groveAccent }
            else if change < -5 { return Color.groveMutedRust }
            else { return .secondary }
        }()

        return VStack(spacing: 12) {
            HStack {
                Text("This Week")
                    .font(.headline)
                    .foregroundStyle(Color.groveInk)

                Spacer()

                if avgMinutes > 0 {
                    Text("Avg \(avgMinutes) min")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(weekRangeString(monday: monday, sunday: sunday))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 6) {
                weeklyMetric("Workouts", value: plannedCount > 0 ? "\(completedCount)/\(plannedCount)" : "\(completedCount)")
                weeklyMetric("Time", value: time)
                weeklyMetric("Volume", value: "\(weekVolume.formatted(.number.precision(.fractionLength(0)))) \(unitLabel)",
                             trend: volumeTrendIcon, trendColor: volumeTrendColor)
            }

            // Day indicators
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { dayOffset in
                    let day = calendar.date(byAdding: .day, value: dayOffset, to: monday)!
                    let dayLabel = dayAbbreviation(for: dayOffset)
                    let isToday = calendar.isDate(day, inSameDayAs: today)
                    let plan = weekPlans.first { calendar.isDate($0.date, inSameDayAs: day) }
                    let hasWorkout = weekWorkouts.contains { workout in
                        guard let date = workout.completedAt else { return false }
                        return calendar.isDate(date, inSameDayAs: day)
                    }
                    let isPast = day < today
                    let isRest = plan?.isRestDay == true

                    VStack(spacing: 6) {
                        Text(dayLabel)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)

                        ZStack {
                            if hasWorkout {
                                Circle()
                                    .fill(Color.groveFill)
                                    .frame(width: 22, height: 22)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                            } else if isRest {
                                RestDayIndicator(size: 22)
                            } else if plan != nil && !isPast {
                                Circle()
                                    .strokeBorder(Color.groveAccent, lineWidth: 2)
                                    .frame(width: 22, height: 22)
                            } else if plan != nil && isPast {
                                Circle()
                                    .strokeBorder(Color.groveMutedRust.opacity(0.6), lineWidth: 2)
                                    .frame(width: 22, height: 22)
                            } else {
                                Circle()
                                    .fill(Color.groveNeutral.opacity(0.2))
                                    .frame(width: 22, height: 22)
                            }
                        }

                        if isToday {
                            Circle()
                                .fill(Color.groveFill)
                                .frame(width: 4, height: 4)
                        } else {
                            Spacer().frame(height: 4)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(16)
        .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 16))
    }

    private func weeklyMetric(_ label: String, value: String, trend: String = "", trendColor: Color = .secondary) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 2) {
                Text(value)
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.groveAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                if !trend.isEmpty {
                    Image(systemName: trend)
                        .font(.caption2)
                        .foregroundStyle(trendColor)
                }
            }
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Section 1b: Sets per Muscle

    /// Completed working sets per muscle group over the last 7 days.
    private var weeklySetsByMuscle: [(group: MuscleGroup, sets: Int)] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        var counts: [MuscleGroup: Int] = [:]
        for workout in completedWorkouts {
            guard let date = workout.completedAt, date >= cutoff else { continue }
            for log in workout.exercises {
                guard let group = log.exercise?.muscleGroup else { continue }
                counts[group, default: 0] += log.sets.filter { $0.isCompleted && !$0.isWarmup }.count
            }
        }
        // Full Body only shows when it was trained; every other group shows so gaps stand out
        return MuscleGroup.allCases
            .filter { $0 != .fullBody || counts[$0, default: 0] > 0 }
            .map { (group: $0, sets: counts[$0, default: 0]) }
            .sorted { $0.sets != $1.sets ? $0.sets > $1.sets : $0.group.rawValue < $1.group.rawValue }
    }

    private var muscleBalanceCard: some View {
        let labelWidth: CGFloat = 70
        let countWidth: CGFloat = 24
        let gap: CGFloat = 10
        let rows = weeklySetsByMuscle
        let maxSets = max(rows.map(\.sets).max() ?? 0, Self.weeklySetTarget.upperBound)
        let untrained = rows.filter { $0.sets == 0 }.map(\.group.rawValue)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Sets per Muscle")
                    .font(.headline)
                    .foregroundStyle(Color.groveInk)
                Spacer()
                Text("Last 7 days")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                ForEach(rows, id: \.group) { row in
                    HStack(spacing: gap) {
                        Text(row.group.rawValue)
                            .font(.caption)
                            .foregroundStyle(Color.groveInk)
                            .frame(width: labelWidth, alignment: .leading)

                        GeometryReader { geo in
                            let unit = geo.size.width / CGFloat(maxSets)
                            Capsule()
                                .fill(muscleBarColor(sets: row.sets))
                                .frame(width: CGFloat(row.sets) * unit, height: 10)
                                .frame(maxHeight: .infinity)
                        }
                        .frame(height: 24)

                        Text("\(row.sets)")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .foregroundStyle(row.sets == 0 ? .secondary : Color.groveInk)
                            .frame(width: countWidth, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(row.group.rawValue), \(Double(row.sets).setsLabel)")
                }
            }
            .background {
                // One continuous band, aligned with the bars between label and count columns.
                GeometryReader { proxy in
                    let unit = proxy.size.width / CGFloat(maxSets)
                    let target = Self.weeklySetTarget
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.groveAccent.opacity(0.16))
                        .frame(width: CGFloat(target.upperBound - target.lowerBound) * unit)
                        .offset(x: CGFloat(target.lowerBound) * unit)
                }
                .padding(.leading, labelWidth + gap)
                .padding(.trailing, countWidth + gap)
            }

            Group {
                if !untrained.isEmpty {
                    Text("Not trained in the last 7 days: \(untrained.joined(separator: ", ")).")
                } else {
                    Text("Every muscle group got work in the last 7 days.")
                }
            }
            .font(.caption)
            .foregroundStyle(Color.groveNeutral)

            Text("The shaded band is \(Self.weeklySetTarget.lowerBound)–\(Self.weeklySetTarget.upperBound) sets, a common weekly range for building muscle.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 16))
    }

    private static let weeklySetTarget = 10...20

    private func muscleBarColor(sets: Int) -> Color {
        if sets >= Self.weeklySetTarget.lowerBound { return Color.groveAccent }
        return Color.groveSky.opacity(0.8)
    }

    // MARK: - Section 2: Personal Records

    private var prShowcase: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink {
                PersonalRecordsView()
            } label: {
                HStack {
                    Text("Personal Records")
                        .font(.headline)
                        .foregroundStyle(Color.groveInk)
                    Spacer()
                    Text("See All")
                        .font(.subheadline)
                        .foregroundStyle(Color.groveAccent)
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(Color.groveAccent)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if currentPRs.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "trophy")
                        .font(.title3)
                        .foregroundStyle(Color.groveNeutral)
                    Text("Complete workouts to start tracking PRs")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(currentPRs.prefix(8)), id: \.id) { record in
                            Button {
                                if let exercise = record.exercise {
                                    selectedExerciseForDetail = exercise
                                }
                            } label: {
                                PRCard(record: record, unitLabel: unitLabel, isNew: isRecentPR(record))
                            }
                            .buttonStyle(.plain)
                            .containerRelativeFrame(.horizontal)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
            }
        }
        .padding(16)
        .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Section 3: Exercise Progress

    private var exerciseProgressSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Exercise Progress")
                .font(.headline)
                .foregroundStyle(Color.groveInk)

            VStack(spacing: 0) {
                let topExercises = Array(exercisesWithHistory.prefix(5))
                ForEach(Array(topExercises.enumerated()), id: \.element.exercise.id) { index, item in
                    Button {
                        selectedExerciseForDetail = item.exercise
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.exercise.name)
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundStyle(Color.groveInk)

                                Text("\(item.count) workouts")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            // Mini sparkline
                            MiniSparkline(dataPoints: sparklineData(for: item.exercise))
                                .frame(width: 96, height: 26)

                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < topExercises.count - 1 {
                        Divider()
                    }
                }
            }

            if exercisesWithHistory.count > 5 {
                Button {
                    showingExercisePicker = true
                } label: {
                    HStack {
                        Image(systemName: "list.bullet")
                            .font(.subheadline)
                        Text("View All Exercises")
                            .font(.subheadline)
                            .fontWeight(.medium)
                    }
                    .foregroundStyle(Color.groveAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Section 4: Consistency

    private var consistencySection: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())

        // Adherence over last 4 weeks
        let fourWeeksAgo = calendar.date(byAdding: .day, value: -28, to: today)!
        let recentPlans = allPlans.filter { !$0.isRestDay && $0.date >= fourWeeksAgo && $0.date <= today }
        let completedPlanCount = recentPlans.filter { $0.completedWorkout != nil }.count
        let adherencePercent = recentPlans.isEmpty ? 0 : Int(Double(completedPlanCount) / Double(recentPlans.count) * 100)

        // Weekly workout counts (last 8 weeks)
        let weeklyData = weeklyWorkoutCounts(weeksBack: 8)

        return VStack(alignment: .leading, spacing: 12) {
            Text("Consistency")
                .font(.headline)
                .foregroundStyle(Color.groveInk)

            VStack(spacing: 16) {
                // Adherence
                if !recentPlans.isEmpty {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Plan Adherence")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text("\(adherencePercent)%")
                                .font(.title)
                                .fontWeight(.bold)
                                .foregroundStyle(adherencePercent >= 75 ? Color.groveAccent : Color.groveSky)
                        }

                        Spacer()

                        // Progress ring
                        ZStack {
                            Circle()
                                .stroke(Color.groveNeutral.opacity(0.3), lineWidth: 6)
                            Circle()
                                .trim(from: 0, to: Double(adherencePercent) / 100)
                                .stroke(
                                    adherencePercent >= 75 ? Color.groveAccent : Color.groveSky,
                                    style: StrokeStyle(lineWidth: 6, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                        }
                        .frame(width: 50, height: 50)
                    }
                    .padding(.horizontal, 16)

                    Divider().padding(.horizontal, 16)
                }

                // Weekly frequency chart
                if !weeklyData.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Workouts per Week")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 16)

                        Chart {
                            ForEach(weeklyData) { week in
                                BarMark(
                                    x: .value("Week", week.label),
                                    y: .value("Count", week.count)
                                )
                                .foregroundStyle(Color.groveAccent.gradient)
                                .cornerRadius(4)
                            }

                            if let goal = currentUser?.preferredDaysPerWeek, goal > 0 {
                                RuleMark(y: .value("Goal", goal))
                                    .foregroundStyle(Color.groveSky.opacity(0.6))
                                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                                    .annotation(position: .top, alignment: .trailing) {
                                        Text("Goal")
                                            .font(.system(size: 9))
                                            .foregroundStyle(Color.groveSky)
                                    }
                            }
                        }
                        .chartYAxis {
                            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                                    .foregroundStyle(Color.groveNeutral.opacity(0.3))
                                // Hierarchical .secondary renders invisible on y-axis labels here; use an explicit color.
                                AxisValueLabel()
                                    .foregroundStyle(Color.groveNeutral)
                            }
                        }
                        .chartXAxis {
                            AxisMarks { _ in
                                AxisValueLabel()
                                    .foregroundStyle(Color.groveNeutral)
                            }
                        }
                        .frame(height: 120)
                        .padding(.horizontal, 16)
                    }
                }

                // Streak row
                if let user = currentUser {
                    HStack(spacing: 24) {
                        HStack(spacing: 6) {
                            Image(systemName: "flame.fill")
                                .foregroundStyle(Color.groveSky)
                            Text("\(user.currentStreak)")
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.groveInk)
                            Text("current")
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline)

                        HStack(spacing: 6) {
                            Image(systemName: "trophy.fill")
                                .foregroundStyle(Color.groveNeutral)
                            Text("\(user.longestStreak)")
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.groveInk)
                            Text("longest")
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline)

                        Spacer()
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 16)
            .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    // MARK: - Creatine Consistency

    private var creatineConsistencyCard: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: today))!
        let daysInMonth = calendar.range(of: .day, in: .month, for: today)!.count
        let dayOfMonth = calendar.component(.day, from: today)

        let logsThisMonth = creatineLogs.filter {
            calendar.startOfDay(for: $0.date) >= startOfMonth
        }
        let loggedCount = logsThisMonth.count
        let progress = Double(loggedCount) / Double(dayOfMonth)

        let monthFormatter: DateFormatter = {
            let f = DateFormatter()
            f.dateFormat = "MMMM"
            return f
        }()
        let monthName = monthFormatter.string(from: today)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "drop.fill")
                    .foregroundStyle(Color.groveAccent)
                Text("Creatine")
                    .font(.headline)
                    .foregroundStyle(Color.groveInk)
                Spacer()
                Text("\(loggedCount)/\(daysInMonth) in \(monthName)")
                    .font(.caption)
                    .foregroundStyle(Color.groveNeutral)
            }

            // Progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.groveAccent.opacity(0.15))
                        .frame(height: 8)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.groveFill)
                        .frame(width: geo.size.width * min(progress, 1.0), height: 8)
                }
            }
            .frame(height: 8)

            // Weekly dots for current month
            let weeks = creatineWeeklyDots(calendar: calendar, today: today, startOfMonth: startOfMonth, dayOfMonth: dayOfMonth)
            HStack(spacing: 3) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, logged in
                    Circle()
                        .fill(logged ? Color.groveAccent : Color.groveAccent.opacity(0.15))
                        .frame(width: 6, height: 6)
                }
            }
        }
        .padding(16)
        .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 16))
    }

    private func creatineWeeklyDots(calendar: Calendar, today: Date, startOfMonth: Date, dayOfMonth: Int) -> [Bool] {
        let logDates = Set(creatineLogs.map { calendar.startOfDay(for: $0.date) })
        return (0..<dayOfMonth).map { offset in
            let day = calendar.date(byAdding: .day, value: offset, to: startOfMonth)!
            return logDates.contains(day)
        }
    }

    // MARK: - Section 5: Your Program

    private var programSection: some View {
        Group {
            if let user = currentUser {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Your Program")
                        .font(.headline)
                        .foregroundStyle(Color.groveInk)

                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(user.preferredSplit.rawValue)
                                    .font(.title3)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(Color.groveInk)

                                Text("\(user.preferredDaysPerWeek) days/week · \(user.preferredRepRange.rawValue)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }

                        // Weekday indicators
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { dayIndex in
                                let isTraining = user.preferredTrainingSlots.contains(dayIndex)

                                VStack(spacing: 4) {
                                    Text(dayAbbreviation(for: dayIndex))
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.secondary)

                                    Circle()
                                        .fill(isTraining ? Color.groveFill : Color.groveNeutral.opacity(0.3))
                                        .frame(width: 24, height: 24)
                                        .overlay {
                                            if isTraining {
                                                Image(systemName: "dumbbell.fill")
                                                    .font(.system(size: 9))
                                                    .foregroundStyle(.white)
                                            }
                                        }
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }

                        // Template names per training day
                        if !user.weeklyTemplateIDs.isEmpty {
                            let templates = resolveTemplates(user: user)
                            if !templates.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    ForEach(templates, id: \.day) { item in
                                        HStack(spacing: 8) {
                                            Text(item.day)
                                                .font(.caption)
                                                .fontWeight(.medium)
                                                .foregroundStyle(Color.groveAccent)
                                                .frame(width: 32, alignment: .leading)
                                            Text(item.name)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }

    // MARK: - Section 6: Insights

    private var insightsCard: some View {
        Group {
            if let user = currentUser {
                let insights = ProgressInsightsEngine.generateInsights(
                    user: user,
                    completedWorkouts: completedWorkouts,
                    plans: allPlans
                )

                if !insights.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Insights")
                            .font(.headline)
                            .foregroundStyle(Color.groveInk)

                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(insights) { insight in
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: insight.icon)
                                        .font(.subheadline)
                                        .foregroundStyle(insightColor(insight.color))
                                        .frame(width: 20)

                                    Text(insight.message)
                                        .font(.subheadline)
                                        .foregroundStyle(Color.groveInk)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
        }
    }

    // MARK: - Section 7: Achievements

    private var achievementsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink {
                AchievementsGalleryView()
            } label: {
                HStack {
                    Text("Achievements")
                        .font(.headline)
                        .foregroundStyle(Color.groveInk)
                    Spacer()
                    Text("See All")
                        .font(.subheadline)
                        .foregroundStyle(Color.groveAccent)
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(Color.groveAccent)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(spacing: 14) {
                // Summary count
                let unlocked = achievementProgress.filter { $0.isUnlocked }.count
                let total = AchievementType.allCases.count

                HStack {
                    Text("\(unlocked) / \(total) earned")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundStyle(Color.groveInk)

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)

                // Achievement icons grid
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 8) {
                    ForEach(AchievementType.allCases, id: \.self) { type in
                        let progress = achievementProgress.first { $0.type == type }
                        let isUnlocked = progress?.isUnlocked == true

                        ZStack {
                            Circle()
                                .fill(isUnlocked ? Color.groveFill : Color.groveNeutral.opacity(0.2))
                                .frame(width: 32, height: 32)

                            Image(systemName: type.icon)
                                .font(.system(size: 13))
                                .foregroundStyle(isUnlocked ? .white : .secondary.opacity(0.5))
                        }
                    }
                }
                .padding(.horizontal, 12)

                // Next up card
                if let nextUp = achievementProgress.filter({ !$0.isUnlocked && $0.progressFraction > 0 })
                    .sorted(by: { $0.progressFraction > $1.progressFraction }).first {
                    Divider().padding(.horizontal, 16)

                    HStack(spacing: 12) {
                        Image(systemName: nextUp.type.icon)
                            .font(.subheadline)
                            .foregroundStyle(Color.groveSky)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Next: \(nextUp.type.rawValue)")
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundStyle(Color.groveInk)

                            SwiftUI.ProgressView(value: nextUp.progressFraction)
                                .tint(Color.groveAccent)
                        }

                        Text("\(nextUp.currentValue)/\(nextUp.targetValue)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 14)
            .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.system(size: 48))
                .foregroundStyle(Color.groveNeutral)

            Text("No workout data yet")
                .font(.headline)
                .foregroundStyle(Color.groveInk)

            Text("Complete some workouts to see your progress here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 64)
        .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Helpers

    private func loadAchievements() {
        if let user = currentUser {
            let newlyUnlocked = AchievementService.checkAndAwardAchievements(for: user, context: modelContext)
            if !newlyUnlocked.isEmpty { unlockedBanner = newlyUnlocked.map(\.type) }
            achievementProgress = AchievementService.getProgress(for: user, context: modelContext)
        }
    }

    private func isRecentPR(_ record: PersonalRecord) -> Bool {
        let oneWeekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        return record.achievedAt >= oneWeekAgo
    }

    private func dayAbbreviation(for index: Int) -> String {
        ["M", "T", "W", "T", "F", "S", "S"][index]
    }

    private func weekRangeString(monday: Date, sunday: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return "\(formatter.string(from: monday)) – \(formatter.string(from: sunday))"
    }

    private func sparklineData(for exercise: Exercise) -> [Double] {
        var points: [Double] = []
        for workout in completedWorkouts {
            guard let log = workout.exercises.first(where: {
                $0.exercise?.id == exercise.id && $0.status == .completed
            }) else { continue }

            let maxWeight = log.sets.filter { $0.isCompleted && !$0.isWarmup && $0.bodyweightModifier != .assisted }
                .compactMap { $0.weight }.max() ?? 0
            if maxWeight > 0 { points.append(maxWeight) }
            if points.count >= 6 { break }
        }
        return points.reversed()
    }

    private func insightColor(_ name: String) -> Color {
        switch name {
        case "sage": return Color.groveAccent
        case "terracotta": return Color.groveSky
        case "rust": return Color.groveMutedRust
        default: return Color.groveAccent
        }
    }

    struct WeekData: Identifiable {
        let id = UUID()
        let label: String
        let count: Int
    }

    private func weeklyWorkoutCounts(weeksBack: Int) -> [WeekData] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let weekday = calendar.component(.weekday, from: today)
        let daysBack = weekday == 1 ? 6 : weekday - 2
        let currentMonday = calendar.date(byAdding: .day, value: -daysBack, to: today)!

        var data: [WeekData] = []
        for i in stride(from: weeksBack - 1, through: 0, by: -1) {
            let weekStart = calendar.date(byAdding: .day, value: -7 * i, to: currentMonday)!
            let weekEnd = calendar.date(byAdding: .day, value: 7, to: weekStart)!

            let count = completedWorkouts.filter { workout in
                guard let date = workout.completedAt else { return false }
                return date >= weekStart && date < weekEnd
            }.count

            let label: String
            if i == 0 {
                label = "This"
            } else if i == 1 {
                label = "Last"
            } else {
                let formatter = DateFormatter()
                formatter.dateFormat = "M/d"
                label = formatter.string(from: weekStart)
            }

            data.append(WeekData(label: label, count: count))
        }
        return data
    }

    struct TemplateDay: Hashable {
        let day: String
        let name: String
    }

    private func resolveTemplates(user: User) -> [TemplateDay] {
        let allTemplates = user.customTemplates
        var result: [TemplateDay] = []
        let days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

        for (idx, slot) in user.preferredTrainingSlots.enumerated() {
            guard slot >= 0 && slot < 7 else { continue }
            let dayName = days[slot]

            if idx < user.weeklyTemplateIDs.count {
                let templateID = user.weeklyTemplateIDs[idx]
                if let template = allTemplates.first(where: { $0.id == templateID }) {
                    result.append(TemplateDay(day: dayName, name: template.name))
                }
            }
        }
        return result
    }
}

// MARK: - PR Card

private struct PRCard: View {
    let record: PersonalRecord
    let unitLabel: String
    let isNew: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "trophy.fill")
                .foregroundStyle(Color.groveSky)
            VStack(alignment: .leading, spacing: 3) {
                Text(record.exercise?.name ?? "Unknown")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.groveInk)
                HStack(spacing: 6) {
                    if isNew {
                        Text("New")
                            .foregroundStyle(Color.groveAccent)
                    }
                    Text(record.achievedAt.formatted(.dateTime.month(.abbreviated).day()))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 2)
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(record.weight.formatted()) \(unitLabel)")
                    .font(.headline)
                    .foregroundStyle(Color.groveInk)
                Text("\(record.reps) reps")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Mini Sparkline

struct MiniSparkline: View {
    let dataPoints: [Double]

    var body: some View {
        if dataPoints.count >= 2 {
            Chart(Array(dataPoints.enumerated()), id: \.offset) { index, value in
                LineMark(
                    x: .value("Index", index),
                    y: .value("Value", value)
                )
                .foregroundStyle(Color.groveAccent)
                .symbol(.circle)
                .symbolSize(16)
                .interpolationMethod(.monotone)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
        } else {
            Rectangle()
                .fill(Color.clear)
        }
    }
}

// MARK: - Supporting Types (kept from original)

enum ProgressMetric: String, CaseIterable {
    case maxWeight = "Max"
    case bestSet = "Best"
    case totalVolume = "Volume"

    var shortName: String { rawValue }

    var fullName: String {
        switch self {
        case .maxWeight: return "Max Weight"
        case .bestSet: return "Best Set (Weight × Reps)"
        case .totalVolume: return "Total Volume"
        }
    }

    func fullName(isBodyweight: Bool) -> String {
        guard isBodyweight else { return fullName }
        switch self {
        case .maxWeight: return "Max Reps"
        case .bestSet: return "Total Reps"
        case .totalVolume: return "Total Reps"
        }
    }

    func shortName(isBodyweight: Bool) -> String {
        guard isBodyweight else { return shortName }
        switch self {
        case .maxWeight: return "Reps"
        case .bestSet: return "Total"
        case .totalVolume: return "Volume"
        }
    }

    var unit: String { "lbs" }
}

enum TimeRange: String, CaseIterable {
    case oneMonth = "1M"
    case threeMonths = "3M"
    case sixMonths = "6M"
    case allTime = "All"

    var label: String { rawValue }

    var fullLabel: String {
        switch self {
        case .oneMonth: return "1 Month"
        case .threeMonths: return "3 Months"
        case .sixMonths: return "6 Months"
        case .allTime: return "All Time"
        }
    }

    var cutoffDate: Date {
        let calendar = Calendar.current
        switch self {
        case .oneMonth:
            return calendar.date(byAdding: .month, value: -1, to: Date()) ?? Date()
        case .threeMonths:
            return calendar.date(byAdding: .month, value: -3, to: Date()) ?? Date()
        case .sixMonths:
            return calendar.date(byAdding: .month, value: -6, to: Date()) ?? Date()
        case .allTime:
            return Date.distantPast
        }
    }
}

struct ProgressDataPoint: Identifiable {
    let id = UUID()
    let date: Date
    let value: Double
}

// MARK: - Floating Stat

struct FloatingStat: View {
    let value: String
    let label: String
    let color: Color

    var body: some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(color)

            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Exercise Picker Sheet

struct ExercisePickerSheet: View {
    let exercises: [(exercise: Exercise, count: Int)]
    @Binding var selectedExercise: Exercise?
    @Binding var searchText: String
    @Environment(\.dismiss) private var dismiss

    private var filteredExercises: [(exercise: Exercise, count: Int)] {
        if searchText.isEmpty {
            return exercises
        }
        return exercises.filter {
            $0.exercise.name.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(filteredExercises, id: \.exercise.id) { item in
                    Button {
                        selectedExercise = item.exercise
                        searchText = ""
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.exercise.name)
                                    .font(.body)
                                    .foregroundStyle(Color.groveInk)

                                Text("\(item.count) workouts")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if selectedExercise?.id == item.exercise.id {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.groveAccent)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(
                        selectedExercise?.id == item.exercise.id
                            ? Color.groveAccent.opacity(0.1)
                            : Color.clear
                    )
                }
            }
            .listStyle(.plain)
            .searchable(text: $searchText, prompt: "Search exercises")
            .scrollContentBackground(.hidden)
            .groveNavigationBackdrop()
            .navigationTitle("Select Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        searchText = ""
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - Chart View

struct ExerciseProgressChart: View {
    let dataPoints: [ProgressDataPoint]
    let metric: ProgressMetric

    @State private var selectedPoint: ProgressDataPoint?

    var body: some View {
        Chart(dataPoints) { point in
            AreaMark(
                x: .value("Date", point.date),
                y: .value(metric.shortName, point.value)
            )
            .foregroundStyle(
                LinearGradient(
                    colors: [Color.groveAccent.opacity(0.25), Color.groveAccent.opacity(0.02)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .interpolationMethod(.catmullRom)

            LineMark(
                x: .value("Date", point.date),
                y: .value(metric.shortName, point.value)
            )
            .foregroundStyle(Color.groveAccent)
            .lineStyle(StrokeStyle(lineWidth: 2.5))
            .interpolationMethod(.catmullRom)

            PointMark(
                x: .value("Date", point.date),
                y: .value(metric.shortName, point.value)
            )
            .foregroundStyle(selectedPoint?.id == point.id ? Color.groveSky : Color.groveAccent)
            .symbolSize(selectedPoint?.id == point.id ? 60 : 20)

            if let selected = selectedPoint, selected.id == point.id {
                RuleMark(x: .value("Date", point.date))
                    .foregroundStyle(Color.groveAccent.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color.groveNeutral.opacity(0.5))
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .foregroundStyle(Color.groveNeutral)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color.groveNeutral.opacity(0.5))
                // Hierarchical .secondary renders invisible on y-axis labels here; use an explicit color.
                AxisValueLabel()
                    .foregroundStyle(Color.groveNeutral)
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle()
                    .fill(Color.clear)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let x = value.location.x
                                if let date: Date = proxy.value(atX: x) {
                                    selectedPoint = closestPoint(to: date)
                                }
                            }
                            .onEnded { _ in
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        selectedPoint = nil
                                    }
                                }
                            }
                    )
            }
        }
        .chartBackground { proxy in
            if let selected = selectedPoint {
                GeometryReader { geometry in
                    if let x = proxy.position(forX: selected.date),
                       let y = proxy.position(forY: selected.value) {
                        TooltipView(date: selected.date, value: selected.value, metric: metric)
                            .position(
                                x: min(max(x, 50), geometry.size.width - 50),
                                y: max(y - 45, 30)
                            )
                    }
                }
            }
        }
    }

    private func closestPoint(to date: Date) -> ProgressDataPoint? {
        dataPoints.min(by: { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) })
    }
}

// MARK: - Tooltip View

struct TooltipView: View {
    let date: Date
    let value: Double
    let metric: ProgressMetric

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }

    private var formattedValue: String {
        if value >= 1000 {
            return String(format: "%.1fk", value / 1000)
        } else if value == floor(value) {
            return String(format: "%.0f", value)
        } else {
            return String(format: "%.1f", value)
        }
    }

    var body: some View {
        VStack(spacing: 2) {
            Text(formattedValue)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(Color.groveInk)

            Text(formattedDate)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.07), radius: 10, y: 3)
    }
}

// MARK: - Preview

#Preview {
    ProgressView()
        .modelContainer(.preview)
}
