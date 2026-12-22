import SwiftUI
import SwiftData

/// What a workout post includes, shown on a sample of the real feed card.
struct SharingSettingsView: View {
    @Bindable var user: User
    @Environment(CloudKitSocialService.self) private var socialService
    @State private var programWasShared: Bool?

    var body: some View {
        List {
            Section {
                FeedItemCard(
                    item: .settingsSample(for: user),
                    interactions: nil,
                    showSunlight: false,
                    triggerSeedAnimation: .constant(false),
                    onProfileTap: {},
                    onWater: {},
                    onSeed: {},
                    onSunlight: {}
                )
                .allowsHitTesting(false)
                // Lists widen the gap between a label's icon and title; the feed doesn't.
                .labelReservedIconWidth(12)
                .labelIconToTitleSpacing(4)
                .accessibilityElement(children: .combine)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } header: {
                Text("What friends will see")
            }

            Section {
                Toggle("Workout name", isOn: $user.shareWorkoutName)
                Toggle("Duration", isOn: $user.shareDuration)
                Toggle("Exercises", isOn: $user.shareExercises)
                Toggle("Weights", isOn: Binding(
                    get: { user.shareExercises && user.shareWeights },
                    set: { user.shareWeights = $0 }
                ))
                .disabled(!user.shareExercises)
                Toggle("Personal records", isOn: $user.sharePRs)
            } header: {
                Text("Include in posts")
            } footer: {
                Text(user.shareExercises
                     ? "You can still change this for each workout before you post."
                     : "Turn on Exercises to share weights. You can still change this for each workout before you post.")
            }
            .listRowBackground(Color.groveCardBackground)

            Section {
                Toggle("Post workouts by default", isOn: $user.autoShareWorkouts)
            } footer: {
                Text("Turns on \u{201C}Post to feed\u{201D} for you when you finish. It also remembers your last choice.")
            }
            .listRowBackground(Color.groveCardBackground)

            Section {
                Toggle("Show my program", isOn: $user.shareProgram)
            } footer: {
                Text("Friends can see your plan and training days per week on your profile.")
            }
            .listRowBackground(Color.groveCardBackground)
        }
        .tint(Color.groveSage)
        .animation(.easeInOut(duration: 0.25), value: user.shareExercises)
        .scrollContentBackground(.hidden)
        .background(Color.groveBackground)
        .navigationTitle("Sharing")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if programWasShared == nil { programWasShared = user.shareProgram }
        }
        .onDisappear {
            // Update the profile friends see now instead of at the next launch.
            guard let programWasShared, programWasShared != user.shareProgram else { return }
            self.programWasShared = user.shareProgram
            Task { await socialService.ensureUserProfile(user: user) }
        }
    }
}

extension SharedWorkoutItem {
    /// A made-up push day holding only the fields this person's choices would send
    /// (the same rules as the post upload in `CloudKitSocialService`).
    static func settingsSample(for user: User) -> SharedWorkoutItem {
        let lifts: [(name: String, weight: Double, isPR: Bool)] = user.preferredUnits == .metric
            ? [("Barbell Bench Press", 60, true), ("Overhead Press", 35, false)]
            : [("Barbell Bench Press", 135, true), ("Overhead Press", 75, false)]

        var json: String?
        if user.shareExercises {
            let entries = lifts.map { lift -> [String: Any] in
                var entry: [String: Any] = ["name": lift.name]
                if user.shareWeights {
                    entry["sets"] = Array(repeating: ["weight": lift.weight, "reps": 8] as [String: Any], count: 3)
                    entry[SharedExercise.unitKey] = SharedExercise.unitLabel(for: user.preferredUnits)
                } else {
                    entry["setCount"] = 3
                }
                if user.sharePRs { entry["isPR"] = lift.isPR }
                return entry
            }
            json = (try? JSONSerialization.data(withJSONObject: entries)).flatMap { String(data: $0, encoding: .utf8) }
        }

        // Posts compare equal by id, so each set of choices needs its own or the card won't redraw.
        let choices = [user.shareWorkoutName, user.shareDuration, user.shareExercises, user.shareWeights, user.sharePRs]
        return SharedWorkoutItem(
            id: "settings-sample-" + choices.map { $0 ? "1" : "0" }.joined(),
            userID: user.appleUserID,
            friendName: user.displayName ?? "Athlete",
            friendProfileImageData: user.profileImageData,
            workoutName: user.shareWorkoutName ? "Push" : "Workout",
            templateCategory: TemplateCategory.push.rawValue,
            duration: user.shareDuration ? 52 * 60 : 0,
            exerciseCount: user.shareExercises ? lifts.count : 0,
            totalSets: lifts.count * 3,
            completedAt: Date(),
            exercisesJSON: json,
            prCount: user.sharePRs ? 1 : 0,
            prExerciseNames: user.sharePRs ? ["Barbell Bench Press"] : []
        )
    }
}
