import SwiftUI
import SwiftData

struct PersonalRecordsView: View {
    @Query(sort: \PersonalRecord.achievedAt, order: .reverse) private var allRecords: [PersonalRecord]
    @Query private var users: [User]

    private var currentUser: User? { users.first }

    private var unitLabel: String {
        currentUser?.preferredUnits == .metric ? "kg" : "lbs"
    }

    /// Current best PR per exercise (maxWeight or maxReps), sorted by most recently achieved
    private var currentPRs: [PersonalRecord] {
        let relevantRecords = allRecords.filter { $0.type == .maxWeight || $0.type == .maxReps }

        // Group by exercise + type so we keep both maxWeight and maxReps PRs separately
        var bestByKey: [String: PersonalRecord] = [:]
        for record in relevantRecords {
            guard let exerciseID = record.exercise?.id else { continue }
            let key = "\(exerciseID)-\(record.type.rawValue)"
            if let existing = bestByKey[key] {
                if record.value > existing.value || (record.value == existing.value && record.reps > existing.reps) {
                    bestByKey[key] = record
                }
            } else {
                bestByKey[key] = record
            }
        }

        return bestByKey.values.sorted {
            if $0.achievedAt != $1.achievedAt { return $0.achievedAt > $1.achievedAt }
            return ($0.exercise?.name ?? "") < ($1.exercise?.name ?? "")
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                summaryHeader

                if currentPRs.isEmpty {
                    emptyState
                } else {
                    ForEach(currentPRs, id: \.id) { record in
                        PRGalleryRow(record: record, unitLabel: unitLabel)
                    }
                }
            }
            .padding()
        }
        .groveNavigationBackdrop()
        .navigationTitle("Personal Records")
    }

    private var summaryHeader: some View {
        VStack(spacing: 8) {
            Text("\(currentPRs.count)")
                .font(.largeTitle)
                .fontWeight(.bold)
                .foregroundStyle(Color.groveSky)

            Text(currentPRs.count == 1 ? "Exercise" : "Exercises")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "trophy")
                .font(.largeTitle)
                .foregroundStyle(Color.groveNeutral)

            Text("No personal records yet")
                .font(.headline)
                .foregroundStyle(Color.groveInk)

            Text("Complete workouts to start tracking your max weight per exercise.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 40)
        .padding(.horizontal, 24)
    }
}

// MARK: - PR Gallery Row

private struct PRGalleryRow: View {
    let record: PersonalRecord
    let unitLabel: String

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "trophy.fill")
                .font(.title2)
                .foregroundStyle(Color.groveSky)
                .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 4) {
                Text(record.exercise?.name ?? "Unknown Exercise")
                    .font(.body)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.groveInk)

                Text(record.achievedAt.formatted(.dateTime.month().day().year()))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                if record.type == .maxReps {
                    Text("^[\(record.reps) rep](inflect: true)")
                        .font(.title3)
                        .fontWeight(.bold)
                        .foregroundStyle(Color.groveSky)

                    Text("Bodyweight")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(record.weight.formatted()) \(unitLabel)")
                        .font(.title3)
                        .fontWeight(.bold)
                        .foregroundStyle(Color.groveSky)

                    Text("^[\(record.reps) rep](inflect: true)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding()
        .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.07), radius: 10, y: 3)
    }
}

#Preview {
    NavigationStack {
        PersonalRecordsView()
    }
    .modelContainer(.preview)
}
