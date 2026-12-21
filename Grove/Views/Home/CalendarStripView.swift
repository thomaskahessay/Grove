import SwiftUI
import SwiftData

struct CalendarStripView: View {
    @Environment(\.groveTheme) private var theme
    @Environment(\.landscapePalette) private var palette
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Query private var workoutPlans: [WorkoutPlan]

    @State private var weekOffset: Int = 0
    @State private var selectedDayForPlan: IdentifiableDate?
    @State private var selectedWorkoutForDetail: Workout?
    @State private var showMonthView: Bool = false
    @State private var monthOffset: Int = 0

    private let calendar = Calendar.current

    private var weekStartDate: Date {
        let today = calendar.startOfDay(for: Date())
        let weekday = calendar.component(.weekday, from: today)
        let daysFromMonday = (weekday + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -daysFromMonday, to: today)!
        return calendar.date(byAdding: .weekOfYear, value: weekOffset, to: monday)!
    }

    private var weekDates: [Date] {
        (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: weekStartDate)
        }
    }

    private var weekLabel: String {
        if weekOffset == 0 {
            return "This Week"
        } else if weekOffset == 1 {
            return "Next Week"
        } else if weekOffset == -1 {
            return "Last Week"
        } else {
            let formatter = DateFormatter()
            formatter.dateFormat = "MMM d"
            let start = weekDates.first ?? Date()
            let end = weekDates.last ?? Date()
            return "\(formatter.string(from: start)) – \(formatter.string(from: end))"
        }
    }

    // MARK: - Month Computed Properties

    private var currentMonthFirstDay: Date {
        let today = calendar.startOfDay(for: Date())
        let components = calendar.dateComponents([.year, .month], from: today)
        let firstOfCurrentMonth = calendar.date(from: components)!
        return calendar.date(byAdding: .month, value: monthOffset, to: firstOfCurrentMonth)!
    }

    private var monthLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: currentMonthFirstDay)
    }

    // MARK: - Helpers

    private func plan(for date: Date) -> WorkoutPlan? {
        workoutPlans.first { plan in
            calendar.isDate(plan.date, inSameDayAs: date)
        }
    }

    private func handleDayTap(_ date: Date) {
        let dayPlan = plan(for: date)
        let today = calendar.startOfDay(for: Date())
        let isPast = date < today

        if isPast {
            // Past days: only allow viewing completed workouts, no planning
            if let completedWorkout = dayPlan?.completedWorkout {
                selectedWorkoutForDetail = completedWorkout
            }
        } else {
            guard dayPlan?.status != .completed else { return }
            selectedDayForPlan = IdentifiableDate(date: date)
        }
    }

    // MARK: - Sync Methods

    private func syncMonthFromWeek() {
        let midWeek = calendar.date(byAdding: .day, value: 3, to: weekStartDate)!
        let today = calendar.startOfDay(for: Date())
        let currentMonthComponents = calendar.dateComponents([.year, .month], from: today)
        let targetMonthComponents = calendar.dateComponents([.year, .month], from: midWeek)

        let currentFirst = calendar.date(from: currentMonthComponents)!
        let targetFirst = calendar.date(from: targetMonthComponents)!

        monthOffset = calendar.dateComponents([.month], from: currentFirst, to: targetFirst).month ?? 0
    }

    private func syncWeekFromMonth() {
        let today = calendar.startOfDay(for: Date())
        let todayComponents = calendar.dateComponents([.year, .month], from: today)
        let monthComponents = calendar.dateComponents([.year, .month], from: currentMonthFirstDay)

        if todayComponents.year == monthComponents.year && todayComponents.month == monthComponents.month {
            weekOffset = 0
        } else {
            let weekday = calendar.component(.weekday, from: currentMonthFirstDay)
            let daysFromMonday = (weekday + 5) % 7
            let firstMonday = calendar.date(byAdding: .day, value: -daysFromMonday, to: currentMonthFirstDay)!

            let todayWeekday = calendar.component(.weekday, from: today)
            let todayDaysFromMonday = (todayWeekday + 5) % 7
            let currentMonday = calendar.date(byAdding: .day, value: -todayDaysFromMonday, to: today)!

            weekOffset = calendar.dateComponents([.weekOfYear], from: currentMonday, to: firstMonday).weekOfYear ?? 0
        }
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Navigator header
            HStack {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if showMonthView {
                            monthOffset -= 1
                        } else {
                            weekOffset -= 1
                        }
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.groveInk)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(showMonthView ? "Previous month" : "Previous week")

                Spacer()

                Button {
                    if showMonthView {
                        syncWeekFromMonth()
                    } else {
                        syncMonthFromWeek()
                    }
                    withAnimation(.easeInOut(duration: 0.3)) {
                        showMonthView.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(showMonthView ? monthLabel : weekLabel)
                            .contentTransition(.numericText())
                        Image(systemName: showMonthView ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.groveInk)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityHint(showMonthView ? "Show week" : "Show month")

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if showMonthView {
                            monthOffset += 1
                        } else {
                            weekOffset += 1
                        }
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.groveInk)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(showMonthView ? "Next month" : "Next week")
            }

            // Calendar content
            if showMonthView {
                MonthCalendarGridView(
                    monthFirstDay: currentMonthFirstDay,
                    plans: workoutPlans,
                    onDayTap: handleDayTap
                )
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 30, coordinateSpace: .local)
                        .onEnded { value in
                            if value.translation.width < -30 {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    monthOffset += 1
                                }
                            } else if value.translation.width > 30 {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    monthOffset -= 1
                                }
                            }
                        }
                )
            } else {
                HStack(spacing: 0) {
                    ForEach(weekDates, id: \.self) { date in
                        CalendarDayCell(
                            date: date,
                            isToday: calendar.isDateInToday(date),
                            plan: plan(for: date)
                        )
                        .onTapGesture {
                            handleDayTap(date)
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 30, coordinateSpace: .local)
                        .onEnded { value in
                            if value.translation.width < -30 {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    weekOffset += 1
                                }
                            } else if value.translation.width > 30 {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    weekOffset -= 1
                                }
                            }
                        }
                )
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 10)
        .background {
            if theme == .classic {
                RoundedRectangle(cornerRadius: 22).fill(Color.groveCardBackground)
            } else if scheme == .light && !reduceTransparency && contrast == .standard {
                RoundedRectangle(cornerRadius: 26).fill(palette.mist.opacity(0.58))
            }
        }
        .glassEffect(theme == .classic ? .identity : (!reduceTransparency && contrast == .standard ? .clear : .regular),
                     in: RoundedRectangle(cornerRadius: 26))
        .sheet(item: $selectedDayForPlan) { identifiableDate in
            DayPlanSheet(
                date: identifiableDate.date,
                existingPlan: plan(for: identifiableDate.date)
            )
        }
        .navigationDestination(item: $selectedWorkoutForDetail) { workout in
            WorkoutDetailView(workout: workout)
        }
    }
}

// MARK: - Month Calendar Grid View

private struct MonthCalendarGridView: View {
    let monthFirstDay: Date
    let plans: [WorkoutPlan]
    let onDayTap: (Date) -> Void

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
    private let dayHeaders = [
        (id: "mon", label: "M"),
        (id: "tue", label: "T"),
        (id: "wed", label: "W"),
        (id: "thu", label: "T"),
        (id: "fri", label: "F"),
        (id: "sat", label: "S"),
        (id: "sun", label: "S")
    ]

    private var gridDates: [Date?] {
        let range = calendar.range(of: .day, in: .month, for: monthFirstDay)!
        let daysInMonth = range.count

        let firstWeekday = calendar.component(.weekday, from: monthFirstDay)
        let leadingEmpty = (firstWeekday + 5) % 7 // days before Monday

        var dates: [Date?] = Array(repeating: nil, count: leadingEmpty)

        for day in 0..<daysInMonth {
            if let date = calendar.date(byAdding: .day, value: day, to: monthFirstDay) {
                dates.append(date)
            }
        }

        // Pad to complete the last row
        let remainder = dates.count % 7
        if remainder > 0 {
            dates.append(contentsOf: Array(repeating: nil as Date?, count: 7 - remainder))
        }

        return dates
    }

    private func plan(for date: Date) -> WorkoutPlan? {
        plans.first { plan in
            calendar.isDate(plan.date, inSameDayAs: date)
        }
    }

    var body: some View {
        VStack(spacing: 4) {
            // Day-of-week header
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(dayHeaders, id: \.id) { day in
                    Text(day.label)
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            // Date grid
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(gridDates.enumerated()), id: \.offset) { _, date in
                    if let date {
                        MonthDayCell(
                            date: date,
                            isToday: calendar.isDateInToday(date),
                            plan: plan(for: date)
                        )
                        .onTapGesture {
                            onDayTap(date)
                        }
                    } else {
                        Color.clear
                            .frame(height: 48)
                    }
                }
            }
        }
    }
}

/// Shared by the week, month and Progress so recovery days stay quiet in every view.
struct RestDayIndicator: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "moon")
            .font(.system(size: size * 0.65, weight: .semibold))
            .foregroundStyle(Color.groveSky)
            .frame(width: size, height: size)
            .background(Color.groveSky.opacity(0.09), in: Circle())
            .accessibilityLabel("Rest day")
    }
}

private struct CalendarStatus: View {
    @Environment(\.landscapePalette) private var palette
    let plan: WorkoutPlan?
    let size: CGFloat

    var body: some View {
        Group {
            if let plan {
                if plan.isRestDay {
                    RestDayIndicator(size: size)
                } else {
                    let missed = plan.status == .incomplete
                    let icon = categoryIconName(for: plan.template?.category) ?? "dumbbell.fill"
                    let color = plan.status == .completed ? palette.action : Color.groveSky.opacity(0.6)
                    Circle()
                        .fill(missed ? Color.groveMutedRust : color)
                        .overlay {
                            Image(systemName: missed ? "exclamationmark" : icon)
                                .font(.system(size: size * 0.56, weight: .bold))
                                .foregroundStyle(.white)
                        }
                }
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
    }

    private func categoryIconName(for category: TemplateCategory?) -> String? {
        guard let category else { return nil }
        switch category {
        case .push: return "arrow.up.circle"
        case .pull: return "arrow.down.circle"
        case .legs: return "figure.run"
        case .upper: return "figure.arms.open"
        case .lower: return "figure.walk"
        case .fullBody: return "figure.mixed.cardio"
        case .chestTriceps: return "arrowtriangle.down.fill"
        case .backBiceps: return "dumbbell.fill"
        case .shoulders: return "figure.boxing"
        case .custom: return "slider.horizontal.3"
        }
    }

}

private struct TodayRing: View {
    @Environment(\.landscapePalette) private var palette
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Circle()
            .fill(palette.accent.opacity(0.12))
            .overlay {
                Circle().strokeBorder(palette.accent.opacity(contrast == .increased ? 1 : 0.70), lineWidth: 1.4)
            }
    }
}

// MARK: - Month Day Cell

private struct MonthDayCell: View {
    let date: Date
    let isToday: Bool
    let plan: WorkoutPlan?

    var body: some View {
        let isPast = date < Calendar.current.startOfDay(for: Date())
        VStack(spacing: 3) {
            Text(date, format: .dateTime.day())
                .font(.system(.caption, design: .rounded))
                .fontWeight(isToday ? .bold : .medium)
                .foregroundStyle(isPast ? .secondary : Color.groveInk)
                .frame(width: 30, height: 30)
                .background { if isToday { TodayRing() } }

            CalendarStatus(plan: plan, size: 14)
        }
        .frame(height: 48)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Calendar Day Cell

struct CalendarDayCell: View {
    let date: Date
    let isToday: Bool
    let plan: WorkoutPlan?

    var body: some View {
        VStack(spacing: 2) {
            Text(date, format: .dateTime.weekday(.narrow))
                .font(.caption.weight(.medium))

            Text(date, format: .dateTime.day())
                .font(.body.weight(isToday ? .bold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: 32, height: 32)
                .background { if isToday { TodayRing() } }

            CalendarStatus(plan: plan, size: 16)
        }
        .foregroundStyle(Color.groveInk)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).month().day()))
        .accessibilityValue(plan?.isRestDay == true ? "Rest day" : plan?.template?.name ?? "")
        .accessibilityAddTraits(.isButton)
    }
}

#Preview {
    NavigationStack {
        CalendarStripView()
            .padding()
    }
    .modelContainer(for: [WorkoutPlan.self, WorkoutTemplate.self], inMemory: true)
}
