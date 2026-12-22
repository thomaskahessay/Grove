import SwiftUI

/// Every set of one exercise, a row each. For places people read closely: a finished
/// workout, the full share card and a friend's workout.
struct SetDetailTable: View {
    let sets: [SetEntry]
    let unit: String
    // Minimum widths keep the columns in line from one exercise to the next.
    @ScaledMetric(relativeTo: .caption) private var setWidth = 50
    @ScaledMetric(relativeTo: .caption) private var weightWidth = 92

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 5) {
            GridRow {
                Text("Set").frame(minWidth: setWidth, alignment: .leading)
                Text("Weight").frame(minWidth: weightWidth, alignment: .leading)
                Text("Reps").gridColumnAlignment(.trailing)
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
            }
            .font(.caption2)
            .foregroundStyle(Color.groveTextSecondary)
            .accessibilityHidden(true)

            ForEach(sets.indices, id: \.self) { index in
                let set = sets[index]
                GridRow {
                    Text(title(at: index))
                        .foregroundStyle(Color.groveTextSecondary)
                        .accessibilityLabel(spoken(at: index))
                    Text(set.weightLabel(unit: unit))
                        .fontWeight(set.isWarmup ? .regular : .medium)
                        .accessibilityHidden(true)
                    Text(set.repsLabel)
                        .fontWeight(set.isWarmup ? .regular : .medium)
                        .accessibilityHidden(true)
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.groveTerracotta)
                        .opacity(set.isPR ? 1 : 0)
                        .accessibilityHidden(true)
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(set.isWarmup ? Color.groveTextSecondary : Color.groveText)
            }
        }
    }

    /// Warmups aren't numbered, so the numbers match the workout screen.
    private func title(at index: Int) -> String {
        sets[index].isWarmup ? "Warmup" : "\(SetEntry.workingCount(Array(sets[...index])))"
    }

    private func spoken(at index: Int) -> String {
        let set = sets[index]
        return "\(set.isWarmup ? "Warmup" : "Set \(title(at: index))"), \(set.label(unit: unit))\(set.isPR ? ", new PR" : "")"
    }
}
