import SwiftUI

struct StreakDetailView: View {
    @Environment(\.groveTheme) private var theme
    let user: User

    @State private var previewStage: PlantStage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var stage: PlantStage { user.landscapeStage }

    private var palette: LandscapePalette {
        theme == .classic ? .classic : (locked ? .pasture : .meadow(displayedStage))
    }

    private var displayedStage: PlantStage {
        previewStage ?? stage
    }

    // A streak reset changes the live tree, but doesn't hide past milestones.
    private var unlockedStage: PlantStage {
        max(stage, PlantStage.from(streak: max(user.longestStreak, user.previousStreak)))
    }

    private var locked: Bool { displayedStage > unlockedStage }

    private func selectStage(_ selection: PlantStage) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
            previewStage = selection == stage ? nil : selection
        }
    }

    private var progressTarget: PlantStage? {
        locked ? displayedStage : stage.nextStage
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                PlantHero(stage: displayedStage, style: user.plantStyle,
                          wilted: previewStage == nil && user.isStreakWilted,
                          locked: locked, size: 222, meadowInset: 26)
                    .accessibilityHidden(true)

                VStack(spacing: 5) {
                    Text(displayedStage.displayName)
                        .font(.title2.bold())
                    Group {
                        if locked {
                            Label("Unlocks at a \(displayedStage.minStreak)-day streak", systemImage: "lock.fill")
                        } else if previewStage != nil {
                            Label("Reached on day \(displayedStage.minStreak)", systemImage: "checkmark.circle.fill")
                        } else if user.isStreakWilted {
                            Text("Streak broken")
                        } else {
                            Text("\(user.currentStreak)-day streak")
                        }
                    }
                    .font(.subheadline.weight(.medium))
                }
                .foregroundStyle(theme.heroText)
                .shadow(color: theme.heroShadow.opacity(0.9), radius: 3, y: 1)
                .accessibilityElement(children: .combine)

                VStack(spacing: 8) {
                    HStack {
                        Text("Evolution").font(.headline)
                        Spacer()
                        Button("Current stage") { selectStage(stage) }
                            .foregroundStyle(palette.accent)
                            .font(.subheadline.weight(.medium))
                            .disabled(previewStage == nil)
                            .opacity(previewStage == nil ? 0 : 1)
                    }
                    .padding(.horizontal)
                    EvolutionTimelineView(currentStage: stage, unlockedStage: unlockedStage,
                                          selectedStage: displayedStage, onStageTapped: selectStage)
                    if !user.isStreakWilted, let target = progressTarget {
                        let days = max(0, target.minStreak - user.currentStreak)
                        VStack(alignment: .leading, spacing: 8) {
                            SwiftUI.ProgressView(value: Double(user.currentStreak), total: Double(target.minStreak))
                                .tint(palette.accent)
                            Text("\(days) more \(days == 1 ? "day" : "days") to \(target.displayName)")
                                .font(.caption)
                                .foregroundStyle(Color.groveInk)
                        }
                        .padding(.horizontal)
                    }
                }
                .padding(.vertical, 16)
                .meadowPanel()
                .padding(.horizontal)

                // Stats row
                HStack(spacing: 0) {
                    StatItem(label: "Current", value: "\(user.currentStreak)")
                    Divider().frame(height: 40)
                    StatItem(label: "Longest", value: "\(user.longestStreak)")
                    Divider().frame(height: 40)
                    StatItem(label: "Previous", value: "\(user.previousStreak)")
                }
                .padding(16)
                .meadowPanel()
                .padding(.horizontal)
            }
            .padding(.bottom, 20)
            .background {
                MeadowScene(stage: displayedStage, isWilted: previewStage == nil && user.isStreakWilted,
                            locked: locked, celebrating: previewStage != nil && !locked)
            }
        }
        .background(Color.groveCanvas.ignoresSafeArea())
        .environment(\.landscapePalette, palette)
        .toolbarBackground(.hidden, for: .navigationBar)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle("Your Grove")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Stat Item

private struct StatItem: View {
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title2)
                .fontWeight(.bold)
                .foregroundStyle(Color.groveInk)
            Text(label)
                .font(.caption)
                .foregroundStyle(Color.meadowSecondary)
        }
        .frame(maxWidth: .infinity)
    }
}
