import SwiftUI

/// Consistency at a glance: a plant per week, then plan, streak, workout feel and creatine.
struct RhythmCard: View {
    /// Creatine days logged this month, for people who track it.
    struct Creatine {
        let logged: Int
        let daysSoFar: Int
    }

    let rhythm: TrainingRhythm
    let plantStyle: PlantStyle
    let currentStreak: Int
    let longestStreak: Int
    let feel: FeelStats
    let creatine: Creatine?
    let openCreatine: () -> Void

    @State private var showingFeel = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            weekPlants
                .padding(.top, 14)
                .padding(.bottom, 14)

            if rhythm.plannedWorkouts > 0 {
                row("Plan followed", detail: "Last 4 weeks",
                    value: "\(rhythm.completedPlans) of \(rhythm.plannedWorkouts)")
            }
            row("Streak", detail: "Longest \(days(longestStreak))", value: days(currentStreak))
            if feel.hasEnoughData {
                Button { showingFeel = true } label: { feelRow }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows your weekly trend")
            }
            if let creatine {
                Button(action: openCreatine) {
                    row("Creatine", detail: "This month", value: "\(creatine.logged) of \(days(creatine.daysSoFar))", opens: true)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the calendar")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 4)
        .background(Color.groveCardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.07), radius: 10, y: 3)
        .sheet(isPresented: $showingFeel) { FeelTrendSheet(stats: feel) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("Your Rhythm")
                    .font(.headline)
                    .foregroundStyle(Color.groveText)
                Spacer()
                Text("Goal \(rhythm.goal) a week")
                    .font(.caption)
                    .foregroundStyle(Color.groveTextSecondary)
            }
            Text(rhythm.takeaway)
                .font(.subheadline)
                .foregroundStyle(Color.groveTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Weeks

    private static let weekLabel: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "M/d"
        return formatter
    }()

    private var weekPlants: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(rhythm.weeks) { week in
                VStack(spacing: 3) {
                    StreakPlantView(streak: rhythm.stage(for: week).minStreak, style: plantStyle,
                                    size: 37, showLabel: false, isAnimated: false)
                        .opacity(week.hasStarted ? 1 : 0.35)
                    Text(week.hasStarted ? "\(week.workouts)" : "–")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(rhythm.metGoal(week) ? Color.groveText : Color.groveTextSecondary)
                    Text(week.isCurrent ? "Now" : Self.weekLabel.string(from: week.id))
                        .font(.caption2)
                        .foregroundStyle(Color.groveTextSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(week.isCurrent ? "This week" : "Week of \(week.id.formatted(.dateTime.month().day()))")
                .accessibilityValue(accessibilityValue(week))
            }
        }
        // Eight columns can't fit accessibility text sizes; VoiceOver reads each week in full.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func accessibilityValue(_ week: TrainingRhythm.Week) -> String {
        guard week.hasStarted else { return "Before your first workout" }
        let count = "\(week.workouts) \(week.workouts == 1 ? "workout" : "workouts")"
        return rhythm.metGoal(week) ? "\(count), goal reached" : count
    }

    // MARK: - Rows

    private func row(_ title: String, detail: String, value: String, opens: Bool = false) -> some View {
        rowLayout(title, detail: detail, opens: opens) {
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.groveText)
        }
    }

    private var feelRow: some View {
        rowLayout("Workout feel", detail: feelDetail, opens: true) {
            if let average = feel.recentAverage {
                let label = Text(FeelRating.label(for: Int(average.rounded())))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.groveText)
                if typeSize.isAccessibilitySize {
                    label
                } else {
                    HStack(spacing: 8) {
                        LeafMeter(average: average)
                        label
                    }
                    .fixedSize()
                }
            }
        }
    }

    private var feelDetail: String {
        guard feel.recentAverage != nil else { return "None rated in 30 days" }
        guard let change = feel.change else { return "Last 30 days" }
        if abs(change) < 0.25 { return "Steady month to month" }
        return change > 0 ? "Up from last month" : "Down from last month"
    }

    private func rowLayout(_ title: String, detail: String, opens: Bool, @ViewBuilder value: () -> some View) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                // Side by side normally; stacked when large text would squeeze the title.
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.subheadline)
                            .foregroundStyle(Color.groveText)
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(Color.groveTextSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    value()
                        .layoutPriority(1)
                }
                if opens {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 11)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func days(_ count: Int) -> String { "\(count) \(count == 1 ? "day" : "days")" }
}

/// Five leaves filled to the nearest half.
struct LeafMeter: View {
    let average: Double

    var body: some View {
        HStack(spacing: 3) {
            ForEach(FeelRating.range, id: \.self) { value in
                let fill = min(max(average - Double(value - 1), 0), 1)
                Image(systemName: "leaf.fill")
                    .foregroundStyle(Color.groveSage.opacity(0.25))
                    .overlay(alignment: .leading) {
                        Image(systemName: "leaf.fill")
                            .foregroundStyle(Color.groveSage)
                            .mask(alignment: .leading) {
                                GeometryReader { geo in
                                    Rectangle().frame(width: geo.size.width * (fill * 2).rounded() / 2)
                                }
                            }
                    }
            }
        }
        .font(.footnote)
        .accessibilityHidden(true)
    }
}

/// The full workout feel trend, opened from Your Rhythm.
private struct FeelTrendSheet: View {
    let stats: FeelStats
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                FeelTrendCard(stats: stats)
                    .padding()
            }
            .background(Color.groveBackground)
            .navigationTitle("Workout Feel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
