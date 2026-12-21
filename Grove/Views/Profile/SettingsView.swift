import SwiftUI
import SwiftData
import PhotosUI

struct SettingsView: View {
    @Query private var users: [User]
    @Environment(\.modelContext) private var modelContext
    @Environment(CloudKitSocialService.self) private var socialService
    @Environment(CoachMarkManager.self) private var coachMarkManager
    @Environment(WorkoutSessionManager.self) private var sessionManager
    @AppStorage(GroveTheme.storageKey) private var theme = GroveTheme.classic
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

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var editingName: Bool

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let user { profileCard(user) }
                appearanceSection
                settingsCards {
                    preferencesSection
                    trainingPlanSection
                    sharingSection
                    if !socialService.hiddenUserNames.isEmpty {
                        hiddenPeopleSection
                    }
                    linksSection
                    dataSection
                }
                Text("Grove v\(appVersion)")
                    .font(.caption)
                    .foregroundStyle(Color.meadowSecondary)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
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

    // Preserve native control and section semantics while using the same panels as Profile.
    private func settingsCards<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ForEach(sections: content()) { section in
            VStack(alignment: .leading, spacing: 9) {
                section.header
                    .font(.headline)
                    .foregroundStyle(Color.groveInk)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(section.content) { row in
                        if row.id != section.content.first?.id { Divider() }
                        row.frame(maxWidth: .infinity, alignment: .leading)
                            .frame(minHeight: 48)
                            .padding(.vertical, 2)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 3)
                .meadowPanel(radius: 18)
                section.footer
                    .font(.caption)
                    .foregroundStyle(Color.meadowSecondary)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func profileCard(_ user: User) -> some View {
        HStack(spacing: 16) {
            Menu {
                Button("Choose from Library", systemImage: "photo.on.rectangle") {
                    showingPhotoPicker = true
                }
                Button("Take Photo", systemImage: "camera") { showingCamera = true }
            } label: {
                Circle()
                    .fill(Color.groveAccent.opacity(0.16))
                    .frame(width: 64, height: 64)
                    .overlay {
                        if let data = user.profileImageData, let image = UIImage(data: data) {
                            Image(uiImage: image).resizable().scaledToFill().clipShape(Circle())
                        } else {
                            Text(initials(for: user)).font(.title2.weight(.semibold))
                                .foregroundStyle(Color.groveInk)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "camera.fill")
                            .font(.caption2).foregroundStyle(.white)
                            .frame(width: 23, height: 23)
                            .background(Color.groveFill, in: Circle())
                    }
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityLabel("Change profile photo")

            VStack(alignment: .leading, spacing: 3) {
                Text("Display name").font(.subheadline).foregroundStyle(Color.groveNeutral)
                TextField("Your name", text: Binding(
                    get: { user.displayName ?? "" },
                    set: { user.displayName = $0.isEmpty ? nil : $0 }
                ))
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.groveInk)
                .focused($editingName)
                .submitLabel(.done)
                .accessibilityLabel("Display name")
            }
            Button { editingName.toggle() } label: {
                Image(systemName: editingName ? "checkmark" : "pencil")
                    .font(.body.weight(.medium))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(editingName ? "Finish editing" : "Edit display name")
        }
        .padding(.vertical, 14)
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .meadowPanel(radius: 20)
    }

    // MARK: - Preferences

    private var preferencesSection: some View {
        Section {
            if let user = user {
                LabeledContent("Weight Units") {
                    Picker("Weight Units", selection: Binding(
                        get: { user.preferredUnits },
                        set: { user.preferredUnits = $0 }
                    )) {
                        Text("lbs (Imperial)").tag(UnitSystem.imperial)
                        Text("kg (Metric)").tag(UnitSystem.metric)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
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
            Text("Turn off Rest Timer to skip the countdown and alert after each set.")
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
                .settingsRowTarget()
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
                .settingsRowTarget()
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
        Section("More") {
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
                        SwiftUI.ProgressView()
                    } else {
                        Text(healthKitStatusLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .settingsRowTarget()
            }
            .disabled(isConnectingHealthKit)

            NavigationLink {
                NotificationSettingsView()
            } label: {
                HStack {
                    Label("Notifications", systemImage: "bell.fill")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                .foregroundStyle(Color.groveInk)
                .settingsRowTarget()
            }

            NavigationLink {
                AchievementsGalleryView()
            } label: {
                HStack {
                    Label("Achievements", systemImage: "trophy.fill")
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                .foregroundStyle(Color.groveInk)
                .settingsRowTarget()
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
                .settingsRowTarget()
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
        VStack(alignment: .leading, spacing: 9) {
            Text("Appearance").font(.headline).foregroundStyle(Color.groveInk)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 14) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    ForEach(GroveTheme.allCases, id: \.self) { option in
                        themePreview(option)
                    }
                }
                Divider()
                Picker("Color mode", selection: $appearanceMode) {
                    ForEach(AppearanceMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(14)
            .meadowPanel(radius: 20)
        }
    }

    private func themePreview(_ option: GroveTheme) -> some View {
        let selected = option == theme
        let shape = RoundedRectangle(cornerRadius: 14)
        return Button { theme = option } label: {
            VStack(spacing: 7) {
                Color.clear
                    .frame(height: 86)
                    .overlay {
                        if option == .classic {
                            Color.groveBackground
                            StreakPlantView(streak: PlantStage.tree.minStreak, size: 86,
                                            showLabel: false, isAnimated: false)
                        } else {
                            PaintedGarden(stage: .tree, compact: false)
                                .brightness(scheme == .dark ? -0.18 : 0)
                        }
                    }
                    .clipShape(shape)
                    .overlay {
                        shape.strokeBorder(selected ? Color.groveAccent : Color.groveNeutral.opacity(0.18),
                                           lineWidth: selected ? 2.5 : 0.75)
                    }
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(LandscapePalette.pasture.action, in: Circle())
                                .padding(6)
                        }
                    }
                Text(option.rawValue)
                    .font(.subheadline.weight(selected ? .semibold : .regular))
                    .foregroundStyle(Color.groveInk)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(option.rawValue)
        .accessibilityValue(option == .classic ? "Illustrated trees" : "Painted landscapes")
        .accessibilityAddTraits(selected ? .isSelected : [])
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
                    .settingsRowTarget()
            }

            Button(role: .destructive) {
                showingDeleteConfirm = true
            } label: {
                Label("Delete Account", systemImage: "trash.fill")
                    .settingsRowTarget()
            }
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

private extension View {
    func settingsRowTarget() -> some View {
        frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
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
