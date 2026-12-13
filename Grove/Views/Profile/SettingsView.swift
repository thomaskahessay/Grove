import SwiftUI
import SwiftData
import PhotosUI

struct SettingsView: View {
    @Query private var users: [User]
    @Environment(\.modelContext) private var modelContext
    @Environment(CloudKitSocialService.self) private var socialService
    @Environment(CoachMarkManager.self) private var coachMarkManager
    @Environment(WorkoutSessionManager.self) private var sessionManager
    @AppStorage("appearanceMode") private var appearanceMode: String = AppearanceMode.system.rawValue
    @AppStorage(WorkoutSessionManager.restTimerEnabledKey) private var restTimerEnabled = true

    @State private var photoItem: PhotosPickerItem? = nil
    @State private var cameraImage: UIImage? = nil
    @State private var showingPhotoPicker = false
    @State private var showingCamera = false
    @State private var showingDeleteConfirm = false
    @State private var showingSignOutConfirm = false
    @State private var isConnectingHealthKit = false
    @State private var showingPlanEditor = false
    @State private var showingTrainingDaysEditor = false

    private var user: User? { users.first }

    private var selectedMode: AppearanceMode {
        AppearanceMode(rawValue: appearanceMode) ?? .system
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    var body: some View {
        List {
            Group {
                profilePhotoSection
                accountSection
                preferencesSection
                trainingPlanSection
                sharingSection
                if !socialService.hiddenUserNames.isEmpty {
                    hiddenPeopleSection
                }
                linksSection
                appearanceSection
                dataSection
                appInfoSection
            }
            .listRowBackground(Color.grovePanel)
        }
        .scrollContentBackground(.hidden)
        .groveNavigationBackdrop()
        .tint(.groveAccent)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .photosPicker(isPresented: $showingPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, newItem in
            Task {
                if let data = try? await newItem?.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    user?.profileImageData = ProfilePhoto.jpegData(from: image)
                    if let user = user {
                        await socialService.ensureUserProfile(user: user)
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPickerView(selectedImage: $cameraImage, onDismiss: { showingCamera = false })
                .ignoresSafeArea()
        }
        .onChange(of: cameraImage) { _, newImage in
            if let image = newImage {
                user?.profileImageData = ProfilePhoto.jpegData(from: image)
                cameraImage = nil
                if let user = user {
                    Task {
                        await socialService.ensureUserProfile(user: user)
                    }
                }
            }
        }
        .alert("Sign Out?", isPresented: $showingSignOutConfirm) {
            Button("Sign Out", role: .destructive) {
                if let user = user {
                    user.appleUserID = "signed-out-\(UUID().uuidString)"
                    user.onboardingCompletedAt = nil
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll be signed out and returned to the sign-in screen. Your data will be kept and linked when you sign back in.")
        }
        .alert("Delete Account?", isPresented: $showingDeleteConfirm) {
            Button("Delete", role: .destructive) {
                if let user = user {
                    modelContext.delete(user)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will permanently delete your account, workouts, and all data. This cannot be undone.")
        }
        .sheet(isPresented: $showingPlanEditor) {
            if let user = user {
                NavigationStack {
                    SmartBuilderView(
                        user: user,
                        isEditMode: true,
                        onComplete: { showingPlanEditor = false }
                    )
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showingPlanEditor = false }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingTrainingDaysEditor) {
            if let user = user {
                NavigationStack {
                    TrainingDaysView(user: user, onComplete: { showingTrainingDaysEditor = false })
                }
            }
        }
    }

    // MARK: - Profile Photo

    private var profilePhotoSection: some View {
        Section {
            if let user = user {
                HStack(spacing: 16) {
                    Menu {
                        Button {
                            showingPhotoPicker = true
                        } label: {
                            Label("Choose from Library", systemImage: "photo.on.rectangle")
                        }
                        Button {
                            showingCamera = true
                        } label: {
                            Label("Take Photo", systemImage: "camera")
                        }
                    } label: {
                        ZStack(alignment: .bottomTrailing) {
                            Circle()
                                .fill(Color.groveAccent.opacity(0.15))
                                .frame(width: 72, height: 72)
                                .overlay {
                                    if let data = user.profileImageData, let img = UIImage(data: data) {
                                        Image(uiImage: img)
                                            .resizable()
                                            .scaledToFill()
                                            .clipShape(Circle())
                                    } else {
                                        Text(initials(for: user))
                                            .font(.title2)
                                            .fontWeight(.semibold)
                                            .foregroundStyle(Color.groveAccent)
                                    }
                                }

                            Circle()
                                .fill(Color.groveFill)
                                .frame(width: 22, height: 22)
                                .overlay {
                                    Image(systemName: "camera.fill")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.white)
                                }
                                .offset(x: 2, y: 2)
                        }
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Profile Photo")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text("Tap to change")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: - Account

    private var accountSection: some View {
        Section("Account") {
            if let user = user {
                HStack {
                    Text("Name")
                    Spacer()
                    TextField("Your name", text: Binding(
                        get: { user.displayName ?? "" },
                        set: { user.displayName = $0.isEmpty ? nil : $0 }
                    ))
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Preferences

    private var preferencesSection: some View {
        Section {
            if let user = user {
                Picker("Weight Units", selection: Binding(
                    get: { user.preferredUnits },
                    set: { user.preferredUnits = $0 }
                )) {
                    Text("lbs (Imperial)").tag(UnitSystem.imperial)
                    Text("kg (Metric)").tag(UnitSystem.metric)
                }

                Toggle("Track Creatine", isOn: Binding(
                    get: { user.trackCreatine },
                    set: { user.trackCreatine = $0 }
                ))

                Toggle("Pause Streak", isOn: Binding(
                    get: { user.streakPaused },
                    set: { user.streakPaused = $0 }
                ))
            }

            Toggle("Rest Timer", isOn: $restTimerEnabled)
                .onChange(of: restTimerEnabled) { _, enabled in
                    // Stop a countdown that's already running mid-workout.
                    if !enabled { sessionManager.cancelRestTimer() }
                }
        } header: {
            Text("Preferences")
        } footer: {
            Text("When Rest Timer is off, completing a set won't start a countdown or send a rest-over alert.")
        }
    }

    // MARK: - Training Plan

    private var trainingPlanSection: some View {
        Section("Training Plan") {
            Button {
                showingPlanEditor = true
            } label: {
                HStack {
                    Label("Edit Training Plan", systemImage: "calendar.badge.plus")
                        .foregroundStyle(Color.groveInk)
                    Spacer()
                    if let user = user {
                        Text("\(user.preferredDaysPerWeek) days/week")
                            .font(.caption)
                            .foregroundStyle(Color.groveInk.opacity(0.78))
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }

            Button {
                showingTrainingDaysEditor = true
            } label: {
                HStack {
                    Label("Training Days", systemImage: "calendar")
                        .foregroundStyle(Color.groveInk)
                    Spacer()
                    if let user = user {
                        Text(trainingDaysSummary(for: user))
                            .font(.caption)
                            .foregroundStyle(Color.groveInk.opacity(0.78))
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
        }
    }

    private func trainingDaysSummary(for user: User) -> String {
        let abbreviations = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        return user.preferredTrainingSlots.sorted()
            .filter { abbreviations.indices.contains($0) }
            .map { abbreviations[$0] }
            .joined(separator: ", ")
    }

    // MARK: - Sharing Defaults

    private var sharingSection: some View {
        Section {
            if let user = user {
                Toggle("Auto-Share Workouts", isOn: Binding(
                    get: { user.autoShareWorkouts },
                    set: { user.autoShareWorkouts = $0 }
                ))
                Toggle("Share Workout Name", isOn: Binding(
                    get: { user.shareWorkoutName },
                    set: { user.shareWorkoutName = $0 }
                ))
                Toggle("Share Duration", isOn: Binding(
                    get: { user.shareDuration },
                    set: { user.shareDuration = $0 }
                ))
                Toggle("Share Exercises", isOn: Binding(
                    get: { user.shareExercises },
                    set: { user.shareExercises = $0 }
                ))
                Toggle("Share Weights", isOn: Binding(
                    get: { user.shareWeights },
                    set: { user.shareWeights = $0 }
                ))
                Toggle("Share Personal Records", isOn: Binding(
                    get: { user.sharePRs },
                    set: { user.sharePRs = $0 }
                ))
                Toggle("Share Training Program", isOn: Binding(
                    get: { user.shareProgram },
                    set: { user.shareProgram = $0 }
                ))
            }
        } header: {
            Text("Sharing Defaults")
        } footer: {
            Text(user?.autoShareWorkouts == true
                 ? "Workouts are automatically shared when completed using your defaults below. Training program visibility is controlled separately."
                 : "These defaults apply when sharing workouts to the social feed. Training program visibility is controlled separately.")
        }
    }

    // MARK: - Hidden People

    private var hiddenPeopleSection: some View {
        Section {
            ForEach(socialService.hiddenUserNames.sorted { $0.value < $1.value }, id: \.key) { id, name in
                HStack {
                    Text(name)
                    Spacer()
                    Button("Show") {
                        Task { await socialService.unhideUser(id) }
                    }
                    .foregroundStyle(Color.groveAccent)
                }
            }
        } header: {
            Text("Hidden from your grove")
        } footer: {
            Text("Hiding only affects this phone. They aren't told and can still see your posts.")
        }
    }

    // MARK: - Links

    private var linksSection: some View {
        Section {
            Button {
                if HealthKitManager.shared.isAuthorized {
                    if let url = URL(string: "x-apple-health://") {
                        UIApplication.shared.open(url)
                    }
                } else {
                    isConnectingHealthKit = true
                    Task {
                        _ = await HealthKitManager.shared.requestAuthorization()
                        isConnectingHealthKit = false
                    }
                }
            } label: {
                HStack {
                    Label("Apple Health", systemImage: "heart.text.square.fill")
                        .foregroundStyle(Color.groveInk)
                    Spacer()
                    if isConnectingHealthKit {
                        ProgressView()
                    } else {
                        Text(healthKitStatusLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            NavigationLink {
                NotificationSettingsView()
            } label: {
                Label("Notifications", systemImage: "bell.fill")
            }

            NavigationLink {
                AchievementsGalleryView()
            } label: {
                Label("Achievements", systemImage: "trophy.fill")
            }

            Button {
                coachMarkManager.replay()
            } label: {
                Label {
                    Text("Show App Tour")
                        .foregroundStyle(Color.groveInk)
                } icon: {
                    Image(systemName: "questionmark.circle.fill")
                        .foregroundStyle(Color.groveAccent)
                }
            }
        }
    }

    private var healthKitStatusLabel: String {
        if !HealthKitManager.shared.isAvailable {
            return "Not Available"
        } else if HealthKitManager.shared.isAuthorized {
            return "Connected"
        } else {
            return "Not Connected"
        }
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        Section("Appearance") {
            ForEach(AppearanceMode.allCases, id: \.self) { mode in
                Button {
                    appearanceMode = mode.rawValue
                } label: {
                    HStack {
                        Image(systemName: mode.icon)
                            .foregroundStyle(mode == selectedMode ? Color.groveAccent : .secondary)
                            .frame(width: 24)

                        Text(mode.rawValue)
                            .foregroundStyle(Color.groveInk)

                        Spacer()

                        if mode == selectedMode {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.groveAccent)
                                .fontWeight(.semibold)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Data

    private var dataSection: some View {
        Section("Data") {
            HStack {
                Label("Export History", systemImage: "square.and.arrow.up")
                Spacer()
                Text("Coming soon")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.secondary)

            Button {
                showingSignOutConfirm = true
            } label: {
                Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
            }

            Button(role: .destructive) {
                showingDeleteConfirm = true
            } label: {
                Label("Delete Account", systemImage: "trash.fill")
            }
        }
    }

    // MARK: - App Info

    private var appInfoSection: some View {
        Section {
            Text("Grove v\(appVersion)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    // MARK: - Helpers

    private func initials(for user: User) -> String {
        let name = user.displayName ?? ""
        if name.isEmpty { return "G" }
        let parts = name.split(separator: " ")
        return parts.prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
}

#Preview {
    NavigationStack {
        SettingsView()
    }
    .environment(CoachMarkManager())
    .environment(WorkoutSessionManager())
    .modelContainer(.preview)
}
