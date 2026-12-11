import SwiftUI
import Charts

/// Rolling summary of `Workout.feelRating`: recent average, change vs. the period before,
/// and a weekly average chart. Unrated workouts are ignored, never counted as zero.
struct FeelStats {
    struct Week: Identifiable {
        let id: Date          // week start (Monday)
        let label: String
        let average: Double?  // nil when no rated workouts that week
        let ratedCount: Int
    }

    /// Ratings needed overall before the card appears.
    static let minimumRatings = 3

    let totalRated: Int
    let recentAverage: Double?      // last 30 days
    let previousAverage: Double?    // the 30 days before that
    let weeks: [Week]
    let ratedInWindow: Int          // rated workouts within the chart window
    let completedInWindow: Int      // all completed workouts within the chart window

    init(workouts: [Workout], weeksBack: Int = 8, now: Date = Date(), calendar: Calendar = .current) {
        let completed = workouts.filter { $0.completedAt != nil }
        let rated = completed.compactMap { w -> (date: Date, rating: Int)? in
            guard let date = w.completedAt, let rating = w.feelRating else { return nil }
            return (date, rating)
        }
        totalRated = rated.count

        func average(_ items: [(date: Date, rating: Int)]) -> Double? {
            items.isEmpty ? nil : Double(items.map(\.rating).reduce(0, +)) / Double(items.count)
        }

        let today = calendar.startOfDay(for: now)
        let thirtyAgo = calendar.date(byAdding: .day, value: -30, to: today)!
        let sixtyAgo = calendar.date(byAdding: .day, value: -60, to: today)!
        recentAverage = average(rated.filter { $0.date >= thirtyAgo })
        previousAverage = average(rated.filter { $0.date >= sixtyAgo && $0.date < thirtyAgo })

        // Monday-based weeks, matching the Consistency chart.
        let weekday = calendar.component(.weekday, from: today)
        let daysBack = weekday == 1 ? 6 : weekday - 2
        let currentMonday = calendar.date(byAdding: .day, value: -daysBack, to: today)!
        let formatter = DateFormatter()
        formatter.dateFormat = "M/d"

        var weeks: [Week] = []
        for i in stride(from: weeksBack - 1, through: 0, by: -1) {
            let start = calendar.date(byAdding: .day, value: -7 * i, to: currentMonday)!
            let end = calendar.date(byAdding: .day, value: 7, to: start)!
            let inWeek = rated.filter { $0.date >= start && $0.date < end }
            let label = i == 0 ? "This" : i == 1 ? "Last" : formatter.string(from: start)
            weeks.append(Week(id: start, label: label, average: average(inWeek), ratedCount: inWeek.count))
        }
        self.weeks = weeks

        let windowStart = weeks.first?.id ?? currentMonday
        ratedInWindow = rated.filter { $0.date >= windowStart }.count
        completedInWindow = completed.filter { ($0.completedAt ?? .distantPast) >= windowStart }.count
    }

    var hasEnoughData: Bool { totalRated >= Self.minimumRatings }

    /// Recent average minus the previous period's, when both exist.
    var change: Double? {
        guard let recentAverage, let previousAverage else { return nil }
        return recentAverage - previousAverage
    }
}

struct FeelTrendCard: View {
    let stats: FeelStats

    private var chartWeeks: [FeelStats.Week] { stats.weeks.filter { $0.average != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("How You've Been Feeling")
                .font(.headline)
                .foregroundStyle(Color.groveText)

            VStack(alignment: .leading, spacing: 16) {
                headline
                    .padding(.horizontal, 16)

                if chartWeeks.count >= 2 {
                    chart
                        .padding(.horizontal, 16)
                }

                Text("\(stats.ratedInWindow) of \(stats.completedInWindow) workouts rated in the last \(stats.weeks.count) weeks")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            }
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.07), radius: 10, y: 3)
        }
    }

    // MARK: - Headline

    @ViewBuilder
    private var headline: some View {
        if let average = stats.recentAverage {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Last 30 days")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(average, format: .number.precision(.fractionLength(1)))
                            .font(.title)
                            .fontWeight(.bold)
                            .foregroundStyle(Color.groveText)
                        Text(FeelRating.label(for: Int(average.rounded())))
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.groveSage)
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 6) {
                    leafMeter(average)
                    if let change = stats.change {
                        changeLabel(change)
                    }
                }
            }
        } else {
            Text("No rated workouts in the last 30 days")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    /// Five leaves filled to the nearest half.
    private func leafMeter(_ average: Double) -> some View {
        HStack(spacing: 3) {
            ForEach(FeelRating.range, id: \.self) { value in
                let fill = min(max(average - Double(value - 1), 0), 1)
                Image(systemName: "leaf.fill")
                    .font(.footnote)
                    .foregroundStyle(Color.groveSage.opacity(0.25))
                    .overlay(alignment: .leading) {
                        Image(systemName: "leaf.fill")
                            .font(.footnote)
                            .foregroundStyle(Color.groveSage)
                            .mask(alignment: .leading) {
                                GeometryReader { geo in
                                    Rectangle().frame(width: geo.size.width * (fill * 2).rounded() / 2)
                                }
                            }
                    }
            }
        }
        .accessibilityHidden(true)
    }

    private func changeLabel(_ change: Double) -> some View {
        let steady = abs(change) < 0.25
        let up = change > 0
        let icon = steady ? "equal" : (up ? "arrow.up.right" : "arrow.down.right")
        let text = steady ? "Steady" : String(format: "%@%.1f vs prior 30d", up ? "+" : "−", abs(change))
        let color: Color = steady ? .secondary : (up ? .groveSage : .groveMutedRust)
        return Label(text, systemImage: icon)
            .font(.caption)
            .fontWeight(.medium)
            .foregroundStyle(color)
    }

    // MARK: - Chart

    private var chart: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Weekly Average")
                .font(.caption)
                .foregroundStyle(.secondary)

            Chart {
                ForEach([1, 3, 5], id: \.self) { level in
                    RuleMark(y: .value("Level", level))
                        .foregroundStyle(Color.groveWarmSand.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 0.5))
                        .annotation(position: .top, alignment: .leading, spacing: 1) {
                            Text(FeelRating.label(for: level))
                                .font(.system(size: 9))
                                .foregroundStyle(Color.groveText.opacity(0.45))
                        }
                }

                ForEach(chartWeeks) { week in
                    if let average = week.average {
                        AreaMark(
                            x: .value("Week", week.label),
                            yStart: .value("Base", 1),
                            yEnd: .value("Feel", average)
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color.groveSage.opacity(0.25), Color.groveSage.opacity(0.02)],
                                startPoint: .top, endPoint: .bottom
                            )
                        )
                        .interpolationMethod(.monotone)

                        LineMark(
                            x: .value("Week", week.label),
                            y: .value("Feel", average)
                        )
                        .foregroundStyle(Color.groveSage)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .interpolationMethod(.monotone)

                        PointMark(
                            x: .value("Week", week.label),
                            y: .value("Feel", average)
                        )
                        .foregroundStyle(Color.groveSage)
                        .symbolSize(30)
                        .accessibilityLabel(week.label)
                        .accessibilityValue(String(format: "%.1f, %d rated", average, week.ratedCount))
                    }
                }
            }
            .chartYScale(domain: 1...5)
            // Every week keeps its slot so gaps between rated weeks stay to scale.
            .chartXScale(domain: stats.weeks.map(\.label))
            // Axis value labels don't render reliably here, so label the gridlines with annotations.
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel()
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 120)
        }
    }
}
