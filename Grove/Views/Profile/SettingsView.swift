import SwiftUI
import SwiftData
import PhotosUI

struct SettingsView: View {
    @Query private var users: [User]
    @Query private var templates: [WorkoutTemplate]
    @Environment(CloudKitSocialService.self) private var socialService
    @AppStorage("appearanceMode") private var appearanceMode: String = AppearanceMode.system.rawValue

    @State private var photoItem: PhotosPickerItem? = nil
    @State private var cameraImage: UIImage? = nil
    @State private var showingPhotoPicker = false
    @State private var showingCamera = false
    @State private var showingNameEditor = false
    @State private var editedName = ""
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
            if let user {
                profileSection(user)
                trainingSection(user)
                themeSection
                groveSection(user)
                versionFooter
            }
        }
        .tint(Color.groveSage)
        .scrollContentBackground(.hidden)
        .background(Color.groveBackground)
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
        .alert("Your name", isPresented: $showingNameEditor) {
            TextField("Name", text: $editedName)
                .textInputAutocapitalization(.words)
            Button("Save") { saveName() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This is what friends see in the grove.")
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

    // MARK: - Profile

    private func profileSection(_ user: User) -> some View {
        Section {
            HStack(spacing: 14) {
                photoMenu(user)

                Button {
                    editedName = user.displayName ?? ""
                    showingNameEditor = true
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(user.displayName ?? "Add your name")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Color.groveText)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                        HStack(spacing: 4) {
                            Image(systemName: "pencil")
                                .accessibilityHidden(true)
                            Text("Edit name")
                        }
                        .font(.caption)
                        .foregroundStyle(Color.groveAdaptive(light: "57504A", dark: "CFC8C0"))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)
            }
            .padding(.leading, 16)
            .padding(.trailing, 112)
            .padding(.top, 18)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity, minHeight: 148, alignment: .leading)
            .background { SettingsGardenScene(user: user) }
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    private func photoMenu(_ user: User) -> some View {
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
            Circle()
                .fill(Color.groveCardBackground)
                .frame(width: 68, height: 68)
                .overlay {
                    if let data = user.profileImageData, let img = UIImage(data: data) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 62, height: 62)
                            .clipShape(Circle())
                    } else {
                        Text(initials(for: user))
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(Color.groveAdaptive(light: "4A6B3D", dark: "B9D3AD"))
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Color(hex: "5F8550"), in: Circle())
                        .offset(x: 2, y: 2)
                }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel("Change profile photo")
    }

    private func saveName() {
        guard let user else { return }
        let name = editedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != user.displayName else { return }
        user.displayName = name
        Task { await socialService.ensureUserProfile(user: user) }
    }

    // MARK: - Training

    private func trainingSection(_ user: User) -> some View {
        Section("Training") {
            Menu {
                Button("Rearrange my week", systemImage: "calendar") {
                    showingTrainingDaysEditor = true
                }
                Button("Edit full plan", systemImage: "slider.horizontal.3") {
                    showingPlanEditor = true
                }
            } label: {
                HStack {
                    SettingsLabel(title: "Plan", detail: planSummary(for: user), icon: "calendar", tint: .sage)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption)
                        .foregroundStyle(Color.groveTextSecondary)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)

            HStack {
                SettingsLabel(title: "Weights", icon: "dumbbell.fill", tint: .sand)
                Spacer()
                Picker("Weight units", selection: Binding(
                    get: { user.preferredUnits },
                    set: { user.preferredUnits = $0 }
                )) {
                    Text("lbs").tag(UnitSystem.imperial)
                    Text("kg").tag(UnitSystem.metric)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 112)
            }

            Toggle(isOn: Binding(
                get: { user.streakPaused },
                set: { resting in withAnimation(.easeInOut(duration: 0.4)) { user.streakPaused = resting } }
            )) {
                SettingsLabel(
                    title: "Rest my plant",
                    detail: user.streakPaused ? "Your streak is paused" : "Pauses your streak",
                    icon: "moon.zzz.fill",
                    tint: .clay
                )
            }

            Toggle(isOn: Binding(
                get: { user.trackCreatine },
                set: { user.trackCreatine = $0 }
            )) {
                SettingsLabel(title: "Track creatine", icon: "drop.fill", tint: .sand)
            }
        }
        .listRowBackground(Color.groveCardBackground)
    }

    /// The split's name, then each day with its workout: "Mon Push · Wed Pull · Fri Legs".
    private func planSummary(for user: User) -> String {
        let weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        let days = user.preferredTrainingSlots.sorted()
            .filter { weekdays.indices.contains($0) }
            .map { weekdays[$0] }
        let title = user.preferredSplit.rawValue

        let names = Dictionary(templates.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let workouts = user.weeklyTemplateIDs.compactMap { names[$0] }
        guard !days.isEmpty, workouts.count == days.count else {
            return days.isEmpty ? title : "\(title)\n\(days.joined(separator: ", "))"
        }
        // Keeps each day on the same line as its workout.
        let schedule = zip(days, workouts)
            .map { "\($0) \($1)".replacingOccurrences(of: " ", with: "\u{00A0}") }
            .joined(separator: " \u{00B7} ")
        // For someone's own routine the workouts say it all.
        let ownRoutine = UserDefaults.standard.string(forKey: PlanSetupMode.defaultsKey) == PlanSetupMode.ownRoutine.rawValue
        return ownRoutine || user.preferredSplit == .custom ? schedule : "\(title)\n\(schedule)"
    }

    // MARK: - Theme

    private var themeSection: some View {
        Section("Look") {
            HStack(spacing: 10) {
                ForEach(AppearanceMode.allCases, id: \.self) { mode in
                    Button {
                        appearanceMode = mode.rawValue
                    } label: {
                        ThemeTile(mode: mode, isSelected: mode == selectedMode)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
            .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
            .listRowBackground(Color.groveCardBackground)
        }
    }

    // MARK: - Grove

    private func groveSection(_ user: User) -> some View {
        Section("Grove") {
            NavigationLink {
                SharingSettingsView(user: user)
            } label: {
                SettingsLabel(
                    title: "Sharing",
                    detail: user.autoShareWorkouts ? "Posts workouts by default" : "Posts only when you choose",
                    icon: "person.2.fill",
                    tint: .sage
                )
            }

            NavigationLink {
                NotificationSettingsView()
            } label: {
                SettingsLabel(title: "Notifications", icon: "bell.fill", tint: .clay)
            }

            healthRow

            NavigationLink {
                AccountHelpView(user: user)
            } label: {
                SettingsLabel(title: "Account and help", icon: "person.fill", tint: .sand)
            }
        }
        .listRowBackground(Color.groveCardBackground)
    }

    private var healthRow: some View {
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
                SettingsLabel(title: "Apple Health", detail: healthKitStatusLabel, icon: "heart.fill", tint: .clay)
                Spacer()
                if isConnectingHealthKit {
                    ProgressView()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var healthKitStatusLabel: String {
        if !HealthKitManager.shared.isAvailable {
            return "Not available"
        } else if HealthKitManager.shared.isAuthorized {
            return "Connected"
        } else {
            return "Not connected"
        }
    }

    private var versionFooter: some View {
        Section {
            Text("Grove \(appVersion)")
                .font(.caption)
                .foregroundStyle(Color.groveTextSecondary)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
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
    .modelContainer(.preview)
}
