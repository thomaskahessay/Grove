import SwiftUI
import Charts

/// The body map with the lifts behind it. Picking a muscle filters the list below.
struct GrowthSection: View {
    let coverage: MuscleCoverage
    let lifts: [LiftProgress]
    let unit: String
    let openLift: (Exercise) -> Void
    let showAllLifts: () -> Void
    @State private var selection: BodyRegion?

    var body: some View {
        MuscleGrowthCard(coverage: coverage, strength: MuscleStrength(lifts: lifts), unit: unit, selection: $selection)
        LiftsCard(lifts: lifts, unit: unit, selection: $selection, openLift: openLift, showAllLifts: showAllLifts)
    }
}

/// Records and trends in one list.
struct LiftsCard: View {
    let lifts: [LiftProgress]
    let unit: String
    @Binding var selection: BodyRegion?
    let openLift: (Exercise) -> Void
    let showAllLifts: () -> Void

    private static let visibleCount = 5

    /// Lifts aimed at the chosen muscle first, then the ones where it only helps.
    private var filtered: [LiftProgress] {
        guard let selection else { return lifts }
        return lifts.filter { $0.isMain(selection) } + lifts.filter { !$0.isMain(selection) && $0.works(selection) }
    }

    var body: some View {
        let rows = filtered
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.bottom, 8)

            if rows.isEmpty {
                Text(emptyMessage)
                    .font(.subheadline)
                    .foregroundStyle(Color.groveTextSecondary)
                    .padding(.vertical, 8)
            }

            ForEach(rows.prefix(Self.visibleCount)) { lift in
                Divider()
                Button {
                    openLift(lift.exercise)
                } label: {
                    LiftRow(lift: lift, unit: unit, isHelper: selection.map { !lift.isMain($0) } ?? false)
                }
                .buttonStyle(.plain)
            }

            if !lifts.isEmpty {
                Divider()
                HStack {
                    if lifts.count > Self.visibleCount {
                        Button("All \(lifts.count) lifts", action: showAllLifts)
                    }
                    Spacer()
                    NavigationLink("Personal records") { PersonalRecordsView() }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.groveSage)
                .buttonStyle(.plain)
                .padding(.top, 14)
            }
        }
        .padding(16)
        .background(Color.groveCardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.07), radius: 10, y: 3)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(selection.map { "Lifts for \($0.rawValue)" } ?? "Your Lifts")
                .font(.headline)
                .foregroundStyle(Color.groveText)
            Spacer()
            if selection != nil {
                Button("Show all") { withAnimation(.snappy) { selection = nil } }
                    .font(.subheadline)
                    .foregroundStyle(Color.groveSage)
                    .buttonStyle(.plain)
            } else {
                Text("Last \(LiftProgress.trendWeeks) weeks")
                    .font(.caption)
                    .foregroundStyle(Color.groveTextSecondary)
            }
        }
    }

    private var emptyMessage: String {
        guard let selection else { return "Finish a workout to start tracking your lifts." }
        return "No lifts for \(selection.rawValue.lowercased()) yet."
    }
}

private struct LiftRow: View {
    let lift: LiftProgress
    let unit: String
    let isHelper: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { title.lineLimit(1); tag }
                    VStack(alignment: .leading, spacing: 3) { title; tag }
                }
                Text("Best \(lift.best.label(unit: unit))")
                    .foregroundStyle(Color.groveText)
                Text(lift.trendLabel(unit: unit))
                    .foregroundStyle(Color.groveTextSecondary)
            }
            .font(.caption)

            Spacer(minLength: 0)

            LiftSparkline(scores: lift.trend.map(\.score))
                .frame(width: 60, height: 26)
                .accessibilityHidden(true)

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        Text(lift.exercise.name)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.groveText)
    }

    @ViewBuilder
    private var tag: some View {
        if lift.isNewPR {
            label("New PR", color: .groveText, background: .groveTerracotta.opacity(0.28))
        } else if isHelper {
            label("Helps", color: .groveTextSecondary, background: .groveWarmSand.opacity(0.3))
        }
    }

    private func label(_ text: String, color: Color, background: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(background, in: Capsule())
            .fixedSize()
    }
}

private struct LiftSparkline: View {
    let scores: [Double]

    var body: some View {
        if scores.count >= 2, let low = scores.min(), let high = scores.max() {
            // Scaled to the lift's own range: from zero, 150 → 155 would look flat.
            let margin = max((high - low) * 0.15, 0.5)
            Chart(Array(scores.enumerated()), id: \.offset) { index, score in
                LineMark(x: .value("Session", index), y: .value("Best", score))
                    .foregroundStyle(Color.groveSage)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            .chartYScale(domain: (low - margin)...(high + margin))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
        } else {
            Color.clear
        }
    }
}
