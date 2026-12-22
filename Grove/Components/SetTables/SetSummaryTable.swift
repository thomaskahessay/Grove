import SwiftUI

/// One line per exercise with its number of sets and best set, each in its own column.
/// For places people skim: the feed and the small share card.
struct SetSummaryTable: View {
    struct Row {
        let name: String
        let setCount: Int
        /// Nil when the weights weren't shared.
        let best: String?
        var isPR = false
        var isSkipped = false
    }

    let rows: [Row]
    @Environment(\.dynamicTypeSize) private var typeSize

    private var showsBest: Bool { rows.contains { $0.best != nil } }

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(rows.indices, id: \.self) { stacked(rows[$0]) }
            }
        } else {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 5) {
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Text("Sets").gridColumnAlignment(.trailing)
                    if showsBest { Text("Best set").gridColumnAlignment(.trailing) }
                }
                .font(.caption2)
                .foregroundStyle(Color.groveTextSecondary)
                .accessibilityHidden(true)

                ForEach(rows.indices, id: \.self) { index in
                    let row = rows[index]
                    GridRow(alignment: .firstTextBaseline) {
                        name(row)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityLabel(spoken(row))
                        Text(count(row))
                            .accessibilityHidden(true)
                        if showsBest {
                            Text(best(row))
                                .fixedSize()
                                .accessibilityHidden(true)
                        }
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(row.isSkipped ? Color.groveTextSecondary : Color.groveText)
                }
            }
        }
    }

    private func name(_ row: Row) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: row.isSkipped ? "forward.fill" : row.isPR ? "star.fill" : "checkmark.circle.fill")
                .font(.caption2)
                .foregroundStyle(row.isSkipped ? Color.groveMutedRust : row.isPR ? Color.groveTerracotta : Color.groveSage)
                .frame(minWidth: 17)
            Text(row.name)
                .fontWeight(row.isPR ? .semibold : .regular)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
        }
    }

    /// At the largest text sizes columns don't fit, so the same labels go under the name.
    private func stacked(_ row: Row) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            name(row).foregroundStyle(Color.groveText)
            Text("Sets: \(count(row))")
            if showsBest { Text("Best set: \(best(row))") }
        }
        .font(.caption)
        .foregroundStyle(Color.groveTextSecondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(row))
    }

    private func count(_ row: Row) -> String { row.setCount > 0 ? "\(row.setCount)" : "–" }
    private func best(_ row: Row) -> String { row.isSkipped ? "Skipped" : row.best ?? "–" }

    private func spoken(_ row: Row) -> String {
        if row.isSkipped { return "\(row.name), skipped" }
        var parts = [row.name]
        if row.isPR { parts.append("new PR") }
        if row.setCount > 0 { parts.append(row.setCount == 1 ? "1 set" : "\(row.setCount) sets") }
        if let best = row.best { parts.append("best set \(best)") }
        return parts.joined(separator: ", ")
    }
}

extension SetSummaryTable.Row {
    init(_ log: ExerciseLog, unit: String, prSetIDs: Set<UUID>) {
        let sets = SetEntry.finished(in: log, prSetIDs: prSetIDs)
        self.init(name: log.exercise?.name ?? "Unknown", setCount: SetEntry.workingCount(sets),
                  best: SetEntry.best(of: sets)?.label(unit: unit),
                  isPR: sets.contains(where: \.isPR), isSkipped: log.status == .skipped)
    }

    init(_ exercise: SharedExercise) {
        self.init(name: exercise.name, setCount: exercise.setCount, best: exercise.best, isPR: exercise.isPR)
    }
}
