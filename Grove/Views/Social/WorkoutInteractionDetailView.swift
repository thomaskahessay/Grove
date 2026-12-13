import SwiftUI
import SwiftData

struct WorkoutInteractionDetailView: View {
    let item: SharedWorkoutItem

    @Environment(CloudKitSocialService.self) private var socialService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var users: [User]
    @State private var detailedInteractions: InteractionSummary?
    @State private var reaction: InteractionType?
    @State private var isLoading = true
    @State private var selectedSeedItem: SharedWorkoutItem?

    private var currentUser: User? { users.first }
    private var myName: String { currentUser?.displayName ?? "You" }
    private var myProfileImageData: Data? { currentUser?.profileImageData }
    private var exercises: [SharedExercise] { item.parsedExercises }
    private var isOwnPost: Bool { item.userID == socialService.currentUserID }

    private var heroInteractions: InteractionSummary? {
        detailedInteractions ?? socialService.interactionsByWorkout[item.id]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroSection

                // Exercises
                if !exercises.isEmpty {
                    exerciseSection
                }

                // Garden section (interactions)
                gardenSection
            }
            .padding(.bottom, 32)
        }
        .groveNavigationBackdrop()
        .navigationTitle(item.workoutName)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let interactions = await socialService.fetchDetailedInteractions(for: item.id) {
                detailedInteractions = patchMyProfile(in: interactions)
            } else if let cached = socialService.interactionsByWorkout[item.id] {
                detailedInteractions = patchMyProfile(in: cached)
            }
            isLoading = false
        }
        .sheet(item: $selectedSeedItem) { seedItem in
            SeedPickerSheet(item: seedItem) { message, isCustom in
                Task {
                    if await socialService.sendSeed(
                        to: seedItem.id, recipientID: seedItem.userID, message: message, isCustom: isCustom
                    ), let seed = socialService.interactionsByWorkout[seedItem.id]?.seeds.last {
                        var summary = detailedInteractions ?? .empty(for: seedItem.id)
                        summary.seeds.append(seed)
                        detailedInteractions = patchMyProfile(in: summary)
                        reaction = .seed
                    }
                }
            }
            .presentationDetents([.medium])
        }

    }

    // MARK: - Hero

    private var heroSection: some View {
        VStack(spacing: 0) {
            headerSection.padding(14)
            Color.clear.frame(height: CardSceneBackgroundView.openSpace)
            statsSection
            if !isOwnPost && !isLoading {
                Divider().padding(.horizontal)
                gardenActions.padding(.vertical, 4)
            }
        }
        .background {
            CardSceneBackgroundView(interactions: heroInteractions, reaction: $reaction)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.groveSky.opacity(0.4), Color.groveSky.opacity(0.15)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.5
                )
                .opacity(item.hasPRs ? 1 : 0)
        )
        .waterShimmer(active: !reduceMotion && heroInteractions?.isWaterShimmerActive == true)
        .sunlightGlow(active: !reduceMotion && heroInteractions?.isSunlightGlowActive == true)
        .shadow(
            color: item.hasPRs ? Color.groveSky.opacity(0.15) : .black.opacity(0.05),
            radius: item.hasPRs ? 10 : 6,
            y: 2
        )
        .padding(.horizontal)
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                avatarView(size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.friendName)
                        .font(.headline)
                        .foregroundStyle(Color.groveInk)
                    Text(formattedDate)
                        .font(.caption)
                        .foregroundStyle(Color.groveNeutral)
                }
                Spacer()
            }
        }
    }

    // MARK: - Stats

    private var statsSection: some View {
        HStack(spacing: 0) {
            if item.exerciseCount > 0 {
                statColumn(value: "\(item.exerciseCount)", label: "Exercises")
            }
            if item.totalSets > 0 {
                statColumn(value: "\(item.totalSets)", label: "Sets")
            }
            if item.duration > 0 {
                statColumn(value: item.durationText, label: "Duration")
            }
            if item.prCount > 0 {
                statColumn(value: "\(item.prCount)", label: item.prCount == 1 ? "PR" : "PRs")
            }
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
    }

    private func statColumn(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.subheadline)
                .fontWeight(.bold)
                .foregroundStyle(Color.groveInk)
            Text(label)
                .font(.caption2)
                .foregroundStyle(Color.groveNeutral)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Exercises

    private var exerciseSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Exercises", systemImage: "dumbbell.fill")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(Color.groveInk)

            ForEach(Array(exercises.enumerated()), id: \.offset) { _, exercise in
                HStack(spacing: 8) {
                    Image(systemName: exercise.isPR ? "star.fill" : "checkmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(exercise.isPR ? Color.groveSky : Color.groveAccent)
                        .frame(width: 14)

                    Text(exercise.name)
                        .font(.subheadline)
                        .foregroundStyle(Color.groveInk)

                    if exercise.isPR {
                        Text("PR")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.groveFill)
                            .clipShape(Capsule())
                    }

                    Spacer()

                    if let summary = exercise.summary {
                        Text(summary)
                            .font(.caption)
                            .foregroundStyle(Color.groveNeutral)
                    } else if exercise.setCount > 0 {
                        Text("\(exercise.setCount) sets")
                            .font(.caption)
                            .foregroundStyle(Color.groveNeutral)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(14)
        .background(Color.grovePanel)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
    }

    // MARK: - Garden Section

    private var gardenSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Label("Garden", systemImage: "leaf.fill")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.groveAccent)

                // Interaction counts
                if let interactions = detailedInteractions {
                    let waterCount = interactions.waterCount
                    let seedCount = interactions.seeds.count
                    let sunlightCount = interactions.sunlightCount
                    if waterCount > 0 || seedCount > 0 || sunlightCount > 0 {
                        HStack(spacing: 10) {
                            if waterCount > 0 {
                                interactionCount(icon: "drop.fill", count: waterCount, color: .groveSky)
                            }
                            if sunlightCount > 0 {
                                interactionCount(icon: "sun.max.fill", count: sunlightCount, color: .orange)
                            }
                            if seedCount > 0 {
                                interactionCount(icon: "leaf.fill", count: seedCount, color: .groveAccent)
                            }
                        }
                    }
                }

                Spacer()
            }

            if isLoading {
                SwiftUI.ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding()
            } else if let interactions = detailedInteractions {
                // Waterers
                if !interactions.waterers.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 4) {
                            Image(systemName: "drop.fill")
                                .font(.caption)
                                .foregroundStyle(Color.groveSky)
                            Text("Watered by")
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundStyle(Color.groveNeutral)
                        }
                        HStack(spacing: -6) {
                            ForEach(Array(interactions.waterers.prefix(6).enumerated()), id: \.offset) { _, waterer in
                                if waterer.userID != socialService.currentUserID {
                                    NavigationLink(value: waterer.userID) {
                                        miniAvatar(name: waterer.displayName, imageData: waterer.profileImageData)
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    miniAvatar(name: waterer.displayName, imageData: waterer.profileImageData)
                                }
                            }
                            if interactions.waterers.count > 6 {
                                Text("+\(interactions.waterers.count - 6)")
                                    .font(.caption2)
                                    .foregroundStyle(Color.groveNeutral)
                                    .padding(.leading, 10)
                            }
                        }
                    }
                }

                // Sunlighters
                if !interactions.sunlighters.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 4) {
                            Image(systemName: "sun.max.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                            Text("Sunlight from")
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundStyle(Color.groveNeutral)
                        }
                        ForEach(Array(interactions.sunlighters.enumerated()), id: \.offset) { _, sunlighter in
                            if sunlighter.senderID != socialService.currentUserID {
                                NavigationLink(value: sunlighter.senderID) {
                                    sunlighterRow(sunlighter)
                                }
                                .buttonStyle(.plain)
                            } else {
                                sunlighterRow(sunlighter)
                            }
                        }
                    }
                }

                // Seeds
                if !interactions.seeds.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 4) {
                            Image(systemName: "leaf.fill")
                                .font(.caption)
                                .foregroundStyle(Color.groveAccent)
                            Text("Seeds")
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundStyle(Color.groveNeutral)
                        }
                        ForEach(interactions.seeds) { seed in
                            if seed.senderID != socialService.currentUserID {
                                NavigationLink(value: seed.senderID) {
                                    seedRow(seed)
                                }
                                .buttonStyle(.plain)
                            } else {
                                seedRow(seed)
                            }
                        }
                    }
                }

                // Empty garden
                if interactions.waterers.isEmpty && interactions.sunlighters.isEmpty && interactions.seeds.isEmpty {
                    Text("No interactions yet. Be the first!")
                        .font(.caption)
                        .foregroundStyle(Color.groveNeutral)
                        .frame(maxWidth: .infinity)
                        .padding()
                }

            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.grovePanel)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
    }

    // MARK: - Profile Patching

    /// Replace "You" placeholders from the server with the real user profile data
    private func patchMyProfile(in summary: InteractionSummary) -> InteractionSummary {
        guard let myID = socialService.currentUserID else { return summary }
        var patched = summary

        patched.waterers = summary.waterers.map { info in
            guard info.userID == myID else { return info }
            return InteractorInfo(userID: myID, displayName: myName, profileImageData: myProfileImageData)
        }

        patched.sunlighters = summary.sunlighters.map { info in
            guard info.senderID == myID else { return info }
            return SunlightInfo(senderID: myID, senderName: myName, senderProfileImageData: myProfileImageData, earnedFromWorkoutName: info.earnedFromWorkoutName)
        }

        patched.seeds = summary.seeds.map { seed in
            guard seed.senderID == myID else { return seed }
            return SeedMessage(id: seed.id, senderID: myID, senderName: myName, senderProfileImageData: myProfileImageData, message: seed.message, isCustom: seed.isCustom, createdAt: seed.createdAt)
        }

        return patched
    }

    // MARK: - Garden Actions

    private func recordWater() {
        var summary = detailedInteractions ?? .empty(for: item.id)
        summary.waterCount += 1
        summary.iWatered = true
        summary.latestWaterDate = Date()
        summary.waterers.append(InteractorInfo(userID: socialService.currentUserID ?? "", displayName: myName, profileImageData: myProfileImageData))
        detailedInteractions = summary
    }

    private func recordSunlight() {
        var summary = detailedInteractions ?? .empty(for: item.id)
        summary.sunlightCount += 1
        summary.iSunlit = true
        summary.latestSunlightDate = Date()
        summary.sunlighters.append(SunlightInfo(senderID: socialService.currentUserID ?? "", senderName: myName, senderProfileImageData: myProfileImageData, earnedFromWorkoutName: nil))
        detailedInteractions = summary
    }

    private var gardenActions: some View {
        InteractionBar(
            summary: heroInteractions,
            showSunlight: socialService.availableSunlightCount > 0,
            reaction: $reaction,
            onWater: {
                guard await socialService.sendWater(to: item.id, recipientID: item.userID) else { return false }
                recordWater()
                return true
            },
            onSeed: { selectedSeedItem = item },
            onSunlight: {
                guard let source = await socialService.myLatestSharedWorkoutRecordName(),
                      await socialService.sendSunlight(
                        to: item.id, recipientID: item.userID, fromWorkoutRecordName: source
                      ) else { return false }
                recordSunlight()
                return true
            }
        )
    }

    // MARK: - Helpers

    private func sunlighterRow(_ sunlighter: SunlightInfo) -> some View {
        HStack(spacing: 6) {
            miniAvatar(name: sunlighter.senderName, imageData: sunlighter.senderProfileImageData)
            Text(sunlighter.senderName)
                .font(.caption)
                .foregroundStyle(Color.groveInk)
            if let workoutName = sunlighter.earnedFromWorkoutName {
                Text("after \(workoutName)")
                    .font(.caption2)
                    .foregroundStyle(Color.groveNeutral)
            }
        }
    }

    private func seedRow(_ seed: SeedMessage) -> some View {
        HStack(alignment: .top, spacing: 8) {
            miniAvatar(name: seed.senderName, imageData: seed.senderProfileImageData)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(seed.senderName)
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundStyle(Color.groveInk)
                    Text(seed.timeAgo)
                        .font(.caption2)
                        .foregroundStyle(Color.groveNeutral)
                }
                Text(seed.message)
                    .font(.caption)
                    .foregroundStyle(Color.groveInk)
            }
        }
    }

    private func interactionCount(icon: String, count: Int, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 10))
                .foregroundStyle(color.opacity(0.7))
            Text("\(count)")
                .font(.caption2)
                .fontWeight(.medium)
                .foregroundStyle(Color.groveNeutral)
        }
    }

    private func avatarView(size: CGFloat) -> some View {
        Circle()
            .fill(Color.groveAccent.opacity(0.15))
            .frame(width: size, height: size)
            .overlay {
                if let data = item.friendProfileImageData,
                   let img = UIImage(data: data) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .clipShape(Circle())
                } else {
                    Text(initials(for: item.friendName))
                        .font(size > 30 ? .caption : .system(size: 8))
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.groveAccent)
                }
            }
    }

    private func miniAvatar(name: String, imageData: Data?) -> some View {
        Circle()
            .fill(Color.groveAccent.opacity(0.15))
            .frame(width: 24, height: 24)
            .overlay {
                if let data = imageData,
                   let img = UIImage(data: data) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .clipShape(Circle())
                } else {
                    Text(initials(for: name))
                        .font(.system(size: 8))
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

    private var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, MMMM d, yyyy"
        return formatter.string(from: item.completedAt)
    }
}

#Preview("PR Workout — Full Garden") {
    NavigationStack {
        WorkoutInteractionDetailView(item: SocialPreviewData.feedItems[2])
    }
    .environment(SocialPreviewData.socialService)
    .modelContainer(for: User.self, inMemory: true)
}

#Preview("Regular Workout — Light Garden") {
    NavigationStack {
        WorkoutInteractionDetailView(item: SocialPreviewData.feedItems[1])
    }
    .environment(SocialPreviewData.socialService)
    .modelContainer(for: User.self, inMemory: true)
}

#Preview("No Interactions") {
    NavigationStack {
        WorkoutInteractionDetailView(item: SocialPreviewData.feedItems[5])
    }
    .environment(SocialPreviewData.socialService)
    .modelContainer(for: User.self, inMemory: true)
}
