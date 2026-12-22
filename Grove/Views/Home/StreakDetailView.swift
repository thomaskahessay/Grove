import SwiftUI

/// Your plant: swipe across it to see where it's been and what it grows into.
struct StreakDetailView: View {
    let user: User

    @State private var selection: PlantStage

    init(user: User) {
        self.user = user
        _selection = State(initialValue: Self.today(for: user))
    }

    /// Today's stage. A wilted plant stays at the stage it had reached.
    private static func today(for user: User) -> PlantStage {
        user.isStreakWilted
            ? PlantStage(rawValue: user.wiltedAtStage) ?? .seed
            : PlantStage.from(streak: user.currentStreak)
    }

    private var today: PlantStage { Self.today(for: user) }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                heading

                PlantTimelineView(today: today, isWilted: user.isStreakWilted, style: user.plantStyle, selection: $selection)

                Button("Back to today") { selection = today }
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.groveSage)
                    .opacity(selection == today ? 0 : 1)
                    .disabled(selection == today)
                    .accessibilityHidden(selection == today)
                    .animation(.easeInOut(duration: 0.2), value: selection)

                whatsNext

                if user.longestStreak > 0 {
                    Text(user.currentStreak == user.longestStreak ? "This is your longest streak" : "Longest streak: \(user.longestStreak) \(user.longestStreak == 1 ? "day" : "days")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 16)
        }
        .background(Color.groveBackground)
        .navigationTitle("Your Plant")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var heading: some View {
        VStack(spacing: 4) {
            Text(selection.displayName)
                .font(.title)
                .fontWeight(.bold)
                .foregroundStyle(Color.groveText)

            Group {
                if selection != today {
                    Text("Day \(selection.minStreak)").foregroundStyle(.secondary)
                } else if user.isStreakWilted {
                    Text("Streak broken").foregroundStyle(Color.groveMutedRust)
                } else {
                    Text("\(user.currentStreak)-day streak").foregroundStyle(Color.groveSage)
                }
            }
            .font(.headline)
        }
        .contentTransition(.opacity)
        .animation(.easeInOut(duration: 0.2), value: selection)
    }

    private var whatsNext: some View {
        VStack(spacing: 12) {
            Text(user.isStreakWilted ? "Your next workout starts a new sprout" : PlantStage.whatsNext(currentStreak: user.currentStreak))
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundStyle(Color.groveText)
                .multilineTextAlignment(.center)

            if !user.isStreakWilted, today.nextStage != nil {
                SwiftUI.ProgressView(value: today.progressToNext(currentStreak: user.currentStreak))
                    .tint(Color.groveSage)
                    .accessibilityHidden(true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Color.groveCardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
    }
}
