import SwiftUI

struct FeedItemCard: View {
    let item: SharedWorkoutItem
    let interactions: InteractionSummary?
    let showSunlight: Bool
    var isOwnPost: Bool = false
    var onUseTemplate: (() -> Void)? = nil
    @Binding var triggerSeedAnimation: Bool
    let onProfileTap: () -> Void
    let onWater: () async -> Bool
    let onSeed: () -> Void
    let onSunlight: () async -> Bool

    @Environment(\.groveTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var seedSequence = 0
    @State private var reaction: InteractionType?

    private var exercises: [SharedExercise] { item.parsedExercises }

    /// Exercises shown on the card; the rest are summarized as "+N more" (tap for detail).
    private static let visibleExerciseCount = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if theme == .meadow {
                Color.clear
                    .frame(height: CardSceneBackgroundView.openSpace)
                    .accessibilityHidden(true)
            }

            // Workout title + category + PR pill
            HStack(spacing: 6) {
                Text(item.workoutName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.groveInk)
                    .lineLimit(2)
                    .layoutPriority(1)

                if let category = item.templateCategory,
                   let tc = TemplateCategory(rawValue: category),
                   category != item.workoutName {
                    Label(category, systemImage: tc.icon)
                        .labelStyle(.titleAndIcon)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.groveAccent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.groveAccent.opacity(0.12))
                        .clipShape(Capsule())
                }

                if item.hasPRs {
                    Label(item.prCount == 1 ? "PR" : "\(item.prCount) PRs", systemImage: "star.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.groveSky)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.groveSky.opacity(0.12))
                        .clipShape(Capsule())
                }
            }

            // One quiet stats line instead of a boxed grid
            if !statsLine.isEmpty {
                Text(statsLine)
                    .font(.subheadline)
                    .foregroundStyle(Color.groveNeutral)
            }

            if theme == .classic {
                classicDetails
            } else {
                workoutDetails
            }

            // Interaction bar — hidden on own posts
            if !isOwnPost {
                if theme == .meadow { Divider() }
                InteractionBar(
                    summary: interactions,
                    showSunlight: showSunlight,
                    reaction: $reaction,
                    onWater: onWater,
                    onSeed: onSeed,
                    onSunlight: onSunlight
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, isOwnPost ? 16 : 6)
        .background {
            if theme == .classic {
                Color.groveCardBackground
            } else {
                CardSceneBackgroundView(interactions: interactions, reaction: $reaction)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(.white.opacity(0.22), lineWidth: 0.75)
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .contextMenu {
            if let onUseTemplate, !exercises.isEmpty {
                Button("Use as template", systemImage: "doc.badge.plus", action: onUseTemplate)
            }
        }
        .onChange(of: triggerSeedAnimation) { _, shouldAnimate in
            if shouldAnimate {
                if theme == .classic { seedSequence += 1 }
                reaction = .seed
                // Reset the trigger so it can fire again
                triggerSeedAnimation = false
            }
        }
    }

    @ViewBuilder private var workoutDetails: some View {
        if !exercises.isEmpty { exerciseList }
        if let reactions = reactionSummary {
            Text(reactions)
                .font(.caption)
                .foregroundStyle(Color.groveNeutral)
                .lineLimit(theme == .classic ? 3 : 2)
        }
    }

    // Keep the ground attached to the details, independent of the action bar.
    private var classicDetails: some View {
        let stacked = typeSize.isAccessibilitySize
        return VStack(alignment: .leading, spacing: 10) {
            workoutDetails
        }
        .padding(.trailing, stacked ? 0 : ClassicFeedGarden.textInset)
        .padding(.bottom, stacked ? 126 : 26)
        .frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
        .background {
            ClassicFeedGarden(interactions: interactions, hasPRs: item.hasPRs,
                              reaction: $reaction, seedSequence: seedSequence)
                .padding(.horizontal, -16)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            HStack(spacing: 10) {
                if !isOwnPost { avatarView }
                VStack(alignment: .leading, spacing: 2) {
                    Text(isOwnPost ? "Your workout" : item.friendName)
                        .font(.headline)
                        .foregroundStyle(Color.groveInk)
                    Text(item.timeAgo)
                        .font(.caption)
                        .foregroundStyle(Color.groveNeutral)
                }
            }
            .contentShape(Rectangle())
            .highPriorityGesture(TapGesture().onEnded { onProfileTap() }, isEnabled: !isOwnPost)

            Spacer()

            // Side actions live here instead of a full-width button.
            if let onUseTemplate, !exercises.isEmpty {
                Menu {
                    Button("Use as template", systemImage: "doc.badge.plus", action: onUseTemplate)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.subheadline)
                        .foregroundStyle(Color.groveNeutral)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .accessibilityLabel("More actions")
            }
        }
    }

    /// e.g. "5 exercises · 15 sets · 52 min".
    private var statsLine: String {
        var parts: [String] = []
        if item.exerciseCount > 0 { parts.append(item.exerciseCount == 1 ? "1 exercise" : "\(item.exerciseCount) exercises") }
        if item.totalSets > 0 { parts.append(item.totalSets == 1 ? "1 set" : "\(item.totalSets) sets") }
        if item.duration > 0 { parts.append(item.durationText) }
        return parts.joined(separator: " · ")
    }

    // MARK: - Reactions

    /// e.g. "Watered by Sam and Alex · Sunlight from Mika · Jo: Strong start".
    private var reactionSummary: String? {
        guard let interactions else { return nil }
        var parts: [String] = []
        let waterers = interactions.waterers.map(\.displayName)
        if !waterers.isEmpty { parts.append("Watered by " + Self.nameList(waterers)) }
        let sunlighters = interactions.sunlighters.map(\.senderName)
        if !sunlighters.isEmpty { parts.append("Sunlight from " + Self.nameList(sunlighters)) }
        if let seed = interactions.seeds.last {
            let extra = interactions.seeds.count > 1 ? " +\(interactions.seeds.count - 1)" : ""
            parts.append("\(Self.firstName(seed.senderName)): \(seed.message)\(extra)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "Sam", "Sam and Alex", "Sam, Alex and 2 others" — "You" listed first.
    static func nameList(_ names: [String]) -> String {
        var unique: [String] = []
        for name in names.map(firstName) where !unique.contains(name) { unique.append(name) }
        if let i = unique.firstIndex(of: "You") { unique.insert(unique.remove(at: i), at: 0) }
        switch unique.count {
        case 0: return ""
        case 1: return unique[0]
        case 2: return "\(unique[0]) and \(unique[1])"
        case 3: return "\(unique[0]), \(unique[1]) and \(unique[2])"
        default: return "\(unique[0]), \(unique[1]) and \(unique.count - 2) others"
        }
    }

    private static func firstName(_ name: String) -> String {
        name.components(separatedBy: " ").first ?? name
    }

    // MARK: - Exercise List

    private var exerciseList: some View {
        // PR exercises first so they're never hidden behind "+N more".
        let ordered = exercises.filter(\.isPR) + exercises.filter { !$0.isPR }
        let shown = ordered.prefix(Self.visibleExerciseCount)
        let hiddenCount = ordered.count - shown.count
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(shown.enumerated()), id: \.offset) { _, exercise in
                exerciseRow(exercise)
            }
            if hiddenCount > 0 {
                Text("+\(hiddenCount) more")
                    .font(.caption2)
                    .foregroundStyle(Color.groveNeutral)
                    .padding(.leading, 20)
            }
        }
    }

    private func exerciseRow(_ exercise: SharedExercise) -> some View {
        let stacked = theme == .classic && typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            Image(systemName: exercise.isPR ? "trophy.fill" : "checkmark.circle.fill")
                .font(.caption2)
                .foregroundStyle(exercise.isPR ? Color.groveSky : Color.groveAccent)
                .frame(width: 14)

            Text(exercise.name)
                .font(.caption)
                .fontWeight(exercise.isPR ? .semibold : .regular)
                .foregroundStyle(Color.groveInk)
                .lineLimit(stacked ? nil : (theme == .classic ? 2 : 1))

            if !stacked { Spacer(minLength: 4) }

            if let summary = exercise.summary {
                Text(summary)
                    .font(.caption2)
                    .foregroundStyle(Color.groveNeutral)
                    .fixedSize()
            } else if exercise.setCount > 0 {
                Text("\(exercise.setCount) sets")
                    .font(.caption2)
                    .foregroundStyle(Color.groveNeutral)
                    .fixedSize()
            }
        }
    }

    // MARK: - Avatar

    private var avatarView: some View {
        Circle()
            .fill(Color.groveAccent.opacity(0.15))
            .frame(width: 44, height: 44)
            .overlay {
                if let data = item.friendProfileImageData,
                   let img = UIImage(data: data) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(Circle())
                } else {
                    Text(initials(for: item.friendName))
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.groveAccent)
                }
            }
    }

    private func initials(for name: String) -> String {
        if name.isEmpty { return "G" }
        let parts = name.split(separator: " ")
        return parts.prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
}


// MARK: - Previews

#Preview("PR + Watered + Sunlit + Seeds") {
    let items = SocialPreviewData.feedItems
    let interactions = SocialPreviewData.interactionsByWorkout
    ScrollView {
        VStack(spacing: 16) {
            // Sarah's Push Day — PR, watered, sunlit, 3 seeds
            FeedItemCard(
                item: items[0],
                interactions: interactions["workout_1"],
                showSunlight: true,
                triggerSeedAnimation: .constant(false),
                onProfileTap: {},
                onWater: { true },
                onSeed: {},
                onSunlight: { true }
            )
            // Alex's Leg Day — 2 PRs, 5 waters, 2 sunlights, 4 seeds
            FeedItemCard(
                item: items[2],
                interactions: interactions["workout_3"],
                showSunlight: false,
                triggerSeedAnimation: .constant(false),
                onProfileTap: {},
                onWater: { true },
                onSeed: {},
                onSunlight: { true }
            )
        }
        .padding()
    }
    .background { GroveBackdrop() }
}

#Preview("Lightly Interacted") {
    let items = SocialPreviewData.feedItems
    let interactions = SocialPreviewData.interactionsByWorkout
    ScrollView {
        VStack(spacing: 16) {
            // Mike's Pull Day — 2 waters, 1 seed, no sunlight
            FeedItemCard(
                item: items[1],
                interactions: interactions["workout_2"],
                showSunlight: true,
                triggerSeedAnimation: .constant(false),
                onProfileTap: {},
                onWater: { true },
                onSeed: {},
                onSunlight: { true }
            )
            // Jordan's Upper Body — 1 water only
            FeedItemCard(
                item: items[3],
                interactions: interactions["workout_4"],
                showSunlight: false,
                triggerSeedAnimation: .constant(false),
                onProfileTap: {},
                onWater: { true },
                onSeed: {},
                onSunlight: { true }
            )
        }
        .padding()
    }
    .background { GroveBackdrop() }
}

#Preview("No Interactions") {
    let items = SocialPreviewData.feedItems
    ScrollView {
        FeedItemCard(
            item: items[5],
            interactions: .empty(for: "workout_6"),
            showSunlight: true,
            triggerSeedAnimation: .constant(false),
            onProfileTap: {},
            onWater: { true },
            onSeed: {},
            onSunlight: { true }
        )
        .padding()
    }
    .background { GroveBackdrop() }
}
