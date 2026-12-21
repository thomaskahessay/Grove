import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.groveTheme) private var theme
    var revealing = false
    @Environment(\.modelContext) private var modelContext
    @Environment(WorkoutSessionManager.self) private var sessionManager
    @Query private var users: [User]
    @Query(
        sort: \WorkoutPlan.date,
        order: .reverse
    ) private var workoutPlans: [WorkoutPlan]

    @Query(
        filter: #Predicate<Workout> { workout in
            workout.completedAt != nil
        },
        sort: \Workout.completedAt,
        order: .reverse
    ) private var completedWorkouts: [Workout]

    @Query(sort: \Exercise.name) private var allExercises: [Exercise]
    @Query private var creatineLogs: [CreatineLog]

    @State private var showingWeeklyPlan = false
    @State private var showingWorkoutCreation = false
    @State private var showingCreatineCalendar = false
    @State private var restNudgeDismissed = false

    private var recentWorkouts: [Workout] {
        Array(completedWorkouts.prefix(5))
    }

    private var currentUser: User? { users.first }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 0..<12:
            return "Good morning"
        case 12..<17:
            return "Good afternoon"
        default:
            return "Good evening"
        }
    }

    private var welcomeMessage: String {
        let name = currentUser?.displayName ?? "there"
        let messages = [
            "\(greeting), \(name)!",
            "Welcome back, \(name)!",
            "Ready to train, \(name)?",
            "Let's grow, \(name)!",
            "Hey \(name), let's go!"
        ]
        // Use day of year to rotate messages (consistent per day)
        let dayOfYear = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0
        return messages[dayOfYear % messages.count]
    }

    private var todaysPlan: WorkoutPlan? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return workoutPlans.first { plan in
            calendar.isDate(plan.date, inSameDayAs: today)
        }
    }

    // MARK: - Next Upcoming Workout

    private var nextPlannedWorkout: (name: String, date: Date)? {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date()))!

        let futurePlans = workoutPlans
            .filter { plan in
                let day = calendar.startOfDay(for: plan.date)
                return day >= tomorrow && !plan.isRestDay && plan.template != nil
            }
            .sorted { $0.date < $1.date }

        guard let next = futurePlans.first, let template = next.template else {
            return nil
        }
        return (name: template.name, date: next.date)
    }

    private var tomorrowsPlan: WorkoutPlan? {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date()))!
        return workoutPlans.first { plan in
            calendar.isDate(plan.date, inSameDayAs: tomorrow)
        }
    }

    private var todaysCreatineLog: CreatineLog? {
        let calendar = Calendar.current
        return creatineLogs.first { calendar.isDateInToday($0.date) }
    }

    private var creatineStreak: Int {
        let calendar = Calendar.current
        let sortedLogs = creatineLogs.sorted { $0.date > $1.date }
        var streak = 0
        var checkDate = calendar.startOfDay(for: Date())

        for log in sortedLogs {
            let logDate = calendar.startOfDay(for: log.date)
            if logDate == checkDate {
                streak += 1
                checkDate = calendar.date(byAdding: .day, value: -1, to: checkDate)!
            } else if logDate < checkDate {
                break
            }
        }
        return streak
    }

    private var todaysCompletedWorkout: Workout? {
        let calendar = Calendar.current
        return completedWorkouts.first { workout in
            guard let completedAt = workout.completedAt else { return false }
            return calendar.isDateInToday(completedAt)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let user = currentUser {
                        NavigationLink(destination: StreakDetailView(user: user)) {
                            plantHero(for: user)
                        }
                        .buttonStyle(.plain)
                        .coachMarkAnchor(.streakPlant)
                        .padding(.horizontal, -16)
                    }

                    todaysWorkoutCard
                        .coachMarkAnchor(.todaysWorkout)

                    CalendarStripView()
                        .coachMarkAnchor(.planMyWeek)

                    if currentUser?.trackCreatine == true {
                        CreatinePillView(
                            isLogged: todaysCreatineLog != nil,
                            streak: creatineStreak,
                            onTap: { showingCreatineCalendar = true }
                        )
                        .meadowPanel()
                    }

                    if let user = currentUser {
                        // Rest day nudge
                        if user.consecutiveRestDays >= 3, !restNudgeDismissed {
                            HStack(spacing: 12) {
                                Image(systemName: "sun.max.fill")
                                    .font(.title3)
                                    .foregroundStyle(Color.groveNeutral)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Your plant's ready when you are")
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                        .foregroundStyle(Color.groveInk)
                                    Text("Even a short session today helps it keep growing.")
                                        .font(.caption)
                                        .foregroundStyle(Color.meadowSecondary)
                                }

                                Spacer()

                                Button {
                                    withAnimation { restNudgeDismissed = true }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(14)
                            .meadowPanel(radius: 16)
                            .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }

                    if !recentWorkouts.isEmpty {
                        RecentWorkoutsSection(workouts: recentWorkouts, allWorkouts: completedWorkouts)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, sessionManager.isMinimized ? 96 : 16)
                .opacity(revealing ? 0 : 1)
                .animation(.easeOut(duration: 0.46).delay(0.22), value: revealing)
                .background {
                    if let user = currentUser {
                        MeadowScene(stage: user.landscapeStage, isWilted: user.isStreakWilted,
                                    celebrating: todaysCompletedWorkout != nil)
                    }
                }
            }
            .background(Color.groveCanvas.ignoresSafeArea())
            .environment(\.landscapePalette, theme.palette(for: currentUser?.landscapeStage ?? .seed))
            .toolbarBackground(.hidden, for: .navigationBar)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Plan My Week", systemImage: "calendar") {
                        showingWeeklyPlan = true
                    }
                    .tint(Color.groveInk)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(sessionManager.activeWorkout == nil ? "New Workout" : "Resume Workout",
                           systemImage: sessionManager.activeWorkout == nil ? "plus" : "play.fill",
                           action: newWorkout)
                        .tint(Color.groveInk)
                }
                ToolbarItem(placement: .principal) {
                    Text(welcomeMessage)
                        .font(.headline)
                        .foregroundStyle(Color.groveInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .sheet(isPresented: $showingWorkoutCreation) {
                WorkoutCreationView()
            }
            .sheet(isPresented: $showingWeeklyPlan) {
                WeeklyPlanView()
            }
            .sheet(isPresented: $showingCreatineCalendar) {
                if let user = currentUser {
                    CreatineCalendarSheet(user: user)
                        .presentationDetents([.medium, .large])
                }
            }
            .onAppear {
                // Skip recalculation when a workout was just completed — the streak
                // was already updated by recordWorkout() and the @Query results may
                // not yet include the new workout, which would cause recalculateStreak
                // to temporarily reset the streak to a wrong value.
                if let user = currentUser,
                   sessionManager.completedWorkout == nil && !sessionManager.showingSummary && !sessionManager.showingStreakMoment {
                    StreakManager.recalculateStreak(
                        for: user,
                        workouts: completedWorkouts,
                        plans: workoutPlans
                    )

                    // Auto-extend weekly plans if needed
                    SmartBuilderEngine.extendPlansIfNeeded(
                        user: user,
                        existingPlans: workoutPlans,
                        context: modelContext
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var todaysWorkoutCard: some View {
        if let active = sessionManager.activeWorkout {
            WorkoutLaunchBar(title: "Resume Workout", detail: active.name, start: newWorkout)
        } else if todaysPlan?.isRestDay == true {
            RestDayCard(onTrainAnyway: newWorkout)
                .meadowPanel()
        } else if let completed = todaysPlan?.completedWorkout ?? (todaysPlan == nil ? todaysCompletedWorkout : nil) {
            CompletedTodayCard(
                workout: completed,
                tomorrowsPlan: tomorrowsPlan,
                onPlanTomorrow: { showingWeeklyPlan = true },
                onLogAnother: newWorkout
            )
            .meadowPanel()
        } else if let plan = todaysPlan, let template = plan.template {
            WorkoutLaunchBar(
                title: "Start Workout",
                detail: "\(template.name) · \(template.exerciseIDs.count) \(template.exerciseIDs.count == 1 ? "exercise" : "exercises")",
                start: { startTodaysWorkout(plan: plan) },
                chooseAnother: newWorkout
            )
        } else if let next = nextPlannedWorkout {
            let day = Calendar.current.isDateInTomorrow(next.date)
                ? "tomorrow" : "on " + next.date.formatted(.dateTime.weekday(.wide))
            WorkoutLaunchBar(title: "Start a Workout", detail: "Next up: \(next.name) \(day)", start: newWorkout)
        } else {
            WorkoutLaunchBar(title: "Start a Workout", detail: "Nothing planned today", start: newWorkout)
        }
    }

    private func plantHero(for user: User) -> some View {
        let stage = PlantStage.from(streak: user.currentStreak)

        return VStack(spacing: 3) {
            PlantHero(stage: user.landscapeStage, style: user.plantStyle, wilted: user.isStreakWilted)

            Text(user.isStreakWilted ? "Streak broken" : "\(user.currentStreak)-day streak")
                .font(.title2.weight(.semibold))
                .shadow(color: theme.heroShadow.opacity(0.75), radius: 4, y: 1)

            if !user.isStreakWilted, let next = stage.nextStage,
               let days = stage.daysUntilNext(currentStreak: user.currentStreak) {
                Text("\(days) more \(days == 1 ? "day" : "days") to \(next.displayName)")
                    .font(.subheadline.weight(.medium))
                    .shadow(color: theme.heroShadow, radius: 3, y: 1)
            }
        }
        .foregroundStyle(theme.heroText)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    /// Opens New Workout, unless a workout is already running (then it's brought back).
    private func newWorkout() {
        if sessionManager.activeWorkout != nil {
            sessionManager.expandWorkout()
        } else {
            showingWorkoutCreation = true
        }
    }

    private func startTodaysWorkout(plan: WorkoutPlan) {
        guard let template = plan.template else { return }
        WorkoutSessionManager.createAndStartWorkout(
            from: template,
            allExercises: allExercises,
            context: modelContext,
            sessionManager: sessionManager
        )
    }
}

// MARK: - Today's Workout Card

/// A quiet secondary action on the today card, e.g. "Train anyway".
struct TodayCardLink: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundStyle(Color.groveInk)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Keep the primary action at full width and the alternate workout picker separate.
private struct WorkoutLaunchBar: View {
    @Environment(\.groveTheme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.landscapePalette) private var palette
    let title: String
    let detail: String
    let start: () -> Void
    var chooseAnother: (() -> Void)?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22)
        let opaque = solid || contrast == .increased || theme == .classic
        VStack(spacing: 3) {
            Button(action: start) {
                HStack(spacing: 14) {
                    Image(systemName: "play.fill")
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.headline)
                        Text(detail).font(.subheadline)
                    }
                    .multilineTextAlignment(.leading)
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 64)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(palette.action.opacity(opaque ? 1 : 0.39), in: shape)
            .glassEffect(opaque ? .identity : .clear.interactive(), in: shape)

            if let chooseAnother {
                Button(action: chooseAnother) {
                    Label("Change workout", systemImage: "shuffle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.heroText)
                        .shadow(color: theme.heroShadow.opacity(0.85), radius: 3, y: 1)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(opaque && theme == .meadow ? palette.action : .clear, in: Capsule())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Rest Day Card

struct RestDayCard: View {
    var onTrainAnyway: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                Image(systemName: "moon")
                    .font(.title)
                    .foregroundStyle(Color.groveSky)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Rest Day")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundStyle(Color.groveInk)

                    Text("Recovery is part of the plan")
                        .font(.caption)
                        .foregroundStyle(Color.meadowSecondary)
                }

                Spacer()
            }

            if let onTrainAnyway {
                TodayCardLink(title: "Train anyway", systemImage: "dumbbell", action: onTrainAnyway)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Completed Today Card

struct CompletedTodayCard: View {
    @Environment(\.landscapePalette) private var palette
    let workout: Workout
    let tomorrowsPlan: WorkoutPlan?
    var onPlanTomorrow: (() -> Void)?
    var onLogAnother: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(workout.name)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.groveInk)
                    Text("\(workout.completedExerciseCount) exercises completed")
                        .font(.caption)
                        .foregroundStyle(Color.meadowSecondary)
                }
                Spacer()
            }

            Divider()

            // Up Next section
            upNextSection

            if let onLogAnother {
                TodayCardLink(title: "Log another workout", systemImage: "plus", action: onLogAnother)
            }
        }
        .padding(16)
    }

    @ViewBuilder
    private var upNextSection: some View {
        if let plan = tomorrowsPlan {
            if plan.isRestDay {
                HStack(spacing: 10) {
                    Image(systemName: "moon")
                        .foregroundStyle(Color.groveSky)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Rest Day Tomorrow")
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .foregroundStyle(Color.groveInk)
                        Text("Recovery is part of the plan")
                            .font(.caption)
                            .foregroundStyle(Color.meadowSecondary)
                    }
                    Spacer()
                }
            } else if let template = plan.template {
                HStack(spacing: 10) {
                    Image(systemName: "dumbbell.fill")
                        .foregroundStyle(palette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(template.name)
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .foregroundStyle(Color.groveInk)
                        Text("Tomorrow")
                            .font(.caption)
                            .foregroundStyle(Color.meadowSecondary)
                    }
                    Spacer()
                }
            } else {
                unscheduledTomorrow
            }
        } else {
            unscheduledTomorrow
        }
    }

    private var unscheduledTomorrow: some View {
        HStack(spacing: 10) {
            Image(systemName: "calendar")
                .foregroundStyle(Color.groveNeutral)
            VStack(alignment: .leading, spacing: 2) {
                Text("Tomorrow isn't planned yet")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.groveInk)
            }
            Spacer()
            Button {
                onPlanTomorrow?()
            } label: {
                Text("Plan My Week")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(palette.accent)
            }
        }
    }
}

// MARK: - Recent Workouts Section

struct RecentWorkoutsSection: View {
    @Environment(\.groveTheme) private var theme
    let workouts: [Workout]
    let allWorkouts: [Workout]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(destination: AllWorkoutsView(workouts: allWorkouts)) {
                HStack {
                    Text("Recent Workouts")
                        .font(.headline)
                        .foregroundStyle(theme.heroText)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.heroText)
                }
                .contentShape(Rectangle())
            }
            .shadow(color: theme.heroShadow, radius: 3, y: 1)
            .buttonStyle(.plain)

            VStack(spacing: 0) {
                ForEach(Array(workouts.enumerated()), id: \.element.id) { index, workout in
                    NavigationLink(destination: WorkoutDetailView(workout: workout)) {
                        RecentWorkoutRow(workout: workout)
                    }
                    .buttonStyle(.plain)

                    if index < workouts.count - 1 {
                        Divider()
                            .padding(.leading, 60)
                    }
                }
            }
            .meadowPanel(radius: 18)
        }
    }
}

struct RecentWorkoutRow: View {
    @Environment(\.landscapePalette) private var palette
    let workout: Workout

    private var formattedDate: String {
        guard let completedAt = workout.completedAt else { return "" }

        let calendar = Calendar.current
        if calendar.isDateInToday(completedAt) {
            return "Today"
        } else if calendar.isDateInYesterday(completedAt) {
            return "Yesterday"
        } else {
            let formatter = DateFormatter()
            formatter.dateFormat = "EEE, MMM d"
            return formatter.string(from: completedAt)
        }
    }

    private var formattedDuration: String {
        let minutes = Int(workout.duration / 60)
        return "\(minutes) min"
    }

    var body: some View {
        HStack(spacing: 12) {
            // Category icon
            Image(systemName: workout.templateUsed?.category.icon ?? "dumbbell.fill")
                .font(.title2)
                .foregroundStyle(palette.accent)
                .frame(width: 32)

            // Workout info
            VStack(alignment: .leading, spacing: 2) {
                Text(workout.name)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.groveInk)

                HStack(spacing: 8) {
                    Text(formattedDate)
                    Text("•")
                    Text(formattedDuration)
                    Text("•")
                    Text("^[\(workout.completedExerciseCount) exercise](inflect: true)")
                }
                .font(.caption)
                .foregroundStyle(Color.meadowSecondary)
            }

            Spacer()

            if let rating = workout.feelRating {
                HStack(spacing: 3) {
                    Image(systemName: "leaf.fill")
                    Text("\(rating)")
                        .fontWeight(.semibold)
                }
                .font(.caption)
                .foregroundStyle(palette.accent)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Felt \(FeelRating.label(for: rating))")
            }

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

// MARK: - All Workouts View

struct AllWorkoutsView: View {
    let workouts: [Workout]

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 20) {
                ForEach(groupedWorkouts, id: \.month) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.month)
                            .font(.headline)
                            .foregroundStyle(Color.groveInk)
                            .padding(.horizontal, 4)

                        VStack(spacing: 0) {
                            ForEach(Array(group.workouts.enumerated()), id: \.element.id) { index, workout in
                                NavigationLink(destination: WorkoutDetailView(workout: workout)) {
                                    RecentWorkoutRow(workout: workout)
                                }
                                .buttonStyle(.plain)

                                if index < group.workouts.count - 1 {
                                    Divider()
                                        .padding(.leading, 60)
                                }
                            }
                        }
                        .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 18))
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 32)
        }
        .groveNavigationBackdrop()
        .navigationTitle("All Workouts")
        .navigationBarTitleDisplayMode(.large)
    }

    private struct MonthGroup {
        let month: String
        let workouts: [Workout]
    }

    private var groupedWorkouts: [MonthGroup] {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"

        var groups: [(key: String, workouts: [Workout])] = []
        var currentKey = ""
        var currentWorkouts: [Workout] = []

        for workout in workouts {
            guard let date = workout.completedAt else { continue }
            let key = formatter.string(from: date)
            if key != currentKey {
                if !currentWorkouts.isEmpty {
                    groups.append((key: currentKey, workouts: currentWorkouts))
                }
                currentKey = key
                currentWorkouts = [workout]
            } else {
                currentWorkouts.append(workout)
            }
        }
        if !currentWorkouts.isEmpty {
            groups.append((key: currentKey, workouts: currentWorkouts))
        }

        return groups.map { MonthGroup(month: $0.key, workouts: $0.workouts) }
    }
}


// MARK: - Creatine Pill

struct CreatinePillView: View {
    @Environment(\.landscapePalette) private var palette
    let isLogged: Bool
    let streak: Int
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                Image(systemName: isLogged ? "checkmark.circle.fill" : "drop.fill")
                    .font(.body)
                    .foregroundStyle(isLogged ? palette.accent : palette.accent.opacity(0.8))
                    .contentTransition(.symbolEffect(.replace))

                Text(isLogged ? "Creatine taken" : "Creatine")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundStyle(isLogged ? Color.meadowSecondary : Color.groveInk)

                Spacer()

                if streak > 1 && isLogged {
                    Text("\(streak) days")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(palette.accent)
                        .transition(.scale.combined(with: .opacity))
                }

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.25), value: isLogged)
    }
}

#Preview {
    HomeView()
        .environment(WorkoutSessionManager())
        .modelContainer(.preview)
}
