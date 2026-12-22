import SwiftUI

/// Sets per muscle, shown as growth on Grove's body map. Tap a muscle for what worked it.
struct MuscleGrowthCard: View {
    let coverage: MuscleCoverage
    @State private var selection: BodyRegion?

    init(coverage: MuscleCoverage, selection: BodyRegion? = nil) {
        self.coverage = coverage
        _selection = State(initialValue: selection)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Muscle Growth")
                        .font(.headline)
                        .foregroundStyle(Color.groveText)
                    Spacer()
                    Text("Last 7 days")
                        .font(.caption)
                        .foregroundStyle(Color.groveTextSecondary)
                }
                Text(coverage.takeaway)
                    .font(.subheadline)
                    .foregroundStyle(Color.groveTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            BodyMapView(coverage: coverage, selection: $selection)
                .frame(maxWidth: 400)
                .frame(maxWidth: .infinity)

            BodyMapLegend()
                .frame(maxWidth: .infinity)

            detail
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.groveBackground, in: RoundedRectangle(cornerRadius: 12))

            Text(footnote)
                .font(.caption2)
                .foregroundStyle(Color.groveTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(Color.groveCardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.07), radius: 10, y: 3)
    }

    @ViewBuilder
    private var detail: some View {
        if let selection {
            let muscle = coverage[selection]
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(selection.rawValue)
                    Spacer()
                    Text(muscle.sets.setsLabel).monospacedDigit()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.groveText)

                ForEach(muscle.exercises.prefix(4), id: \.name) { exercise in
                    HStack(alignment: .firstTextBaseline) {
                        Text(exercise.name)
                        Spacer()
                        Text(exercise.sets.setsLabel).monospacedDigit()
                    }
                }
                if muscle.exercises.count > 4 {
                    Text("and \(muscle.exercises.count - 4) more")
                }
                Text(lastTrainedLabel(muscle.lastTrained))
            }
            .font(.caption)
            .foregroundStyle(Color.groveTextSecondary)
            .accessibilityElement(children: .combine)
        } else {
            Label("Tap a muscle to see what worked it", systemImage: "hand.tap")
                .font(.caption)
                .foregroundStyle(Color.groveTextSecondary)
        }
    }

    private func lastTrainedLabel(_ date: Date?) -> String {
        guard let date else { return "Not trained in the last \(MuscleCoverage.lookbackDays) days" }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: .now)).day ?? 0
        switch days {
        case ...0: return "Last trained today"
        case 1: return "Last trained yesterday"
        default: return "Last trained \(days) days ago"
        }
    }

    private var footnote: String {
        var text = "A set counts fully for its main muscle and half for helpers. 10 or more a week is a common target for building muscle."
        if coverage.unmappedSets > 0 {
            text += " \(Double(coverage.unmappedSets).setsLabel) of full body work \(coverage.unmappedSets == 1 ? "isn't" : "aren't") on the map."
        }
        return text
    }
}

private struct BodyMapLegend: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BodyMapPalette(dark: colorScheme == .dark)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { items(palette) }
            VStack(alignment: .leading, spacing: 6) { items(palette) }
        }
        .font(.caption)
        .foregroundStyle(Color.groveTextSecondary)
        .accessibilityHidden(true)
    }

    private func items(_ palette: BodyMapPalette) -> some View {
        ForEach(MuscleCoverage.Growth.allCases, id: \.self) { growth in
            HStack(spacing: 5) {
                Circle().fill(palette.fill(growth)).frame(width: 10, height: 10)
                Text(growth == .thriving ? "\(growth.label) sets" : growth.label)
            }
            .fixedSize()
        }
    }
}
