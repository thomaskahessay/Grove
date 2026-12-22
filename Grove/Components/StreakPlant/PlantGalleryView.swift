import SwiftUI

#if DEBUG
/// Debug-only review screen: every stage for every species, plus wilted and small sizes.
/// Launch with `-GrovePlantGallery`.
struct PlantGalleryView: View {
    // Launch arguments (e.g. `-GrovePlantGallery cherry pink wilted`) preselect the controls.
    @State private var species: PlantSpecies = ProcessInfo.processInfo.arguments.compactMap(PlantSpecies.init(rawValue:)).first ?? .oak
    @State private var blossom: BlossomColor = ProcessInfo.processInfo.arguments.compactMap(BlossomColor.init(rawValue:)).first ?? .cream
    @State private var wilted = ProcessInfo.processInfo.arguments.contains("wilted")

    @State private var showsMoment = false

    var body: some View {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("growth") {
            growthFilmstrip(from: arguments.compactMap(Int.init).first ?? 0)
        } else if let index = arguments.firstIndex(of: "moment") {
            moment(stage: arguments.dropFirst(index + 1).first.flatMap(Int.init).flatMap(PlantStage.init(rawValue:)) ?? .sapling)
        } else if let index = arguments.firstIndex(of: "page") {
            NavigationStack { page(streak: arguments.dropFirst(index + 1).first.flatMap(Int.init) ?? 5) }
        } else {
            gallery
        }
    }

    /// `-GrovePlantGallery page 16 [wilted]`: the plant page at that streak.
    private func page(streak: Int) -> some View {
        let user = User(appleUserID: "gallery")
        user.longestStreak = max(streak, 12)
        user.currentStreak = wilted ? 0 : streak
        user.isStreakWilted = wilted
        user.wiltedAtStage = PlantStage.from(streak: streak).rawValue
        return StreakDetailView(user: user)
    }

    /// `-GrovePlantGallery moment 6`: the finish screen growing into that stage, opened as a
    /// sheet over a plain screen like the app does.
    private func moment(stage: PlantStage) -> some View {
        Button("Finish workout") { showsMoment = true }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.groveBackground)
            .sheet(isPresented: $showsMoment) {
                StreakMomentView(data: StreakMomentData(
                    streak: stage.minStreak, isStageUp: stage != .seed, previousStage: PlantStage(rawValue: stage.rawValue - 1) ?? .seed,
                    currentStage: stage, isWilted: false, style: PlantStyle(species: species, blossom: blossom, seed: 2)
                )) { showsMoment = false }
            }
    }

    /// `-GrovePlantGallery growth 3`: stages from Young Plant growing into the next, frame by
    /// frame. Three at a time, because the simulator's graphics driver crashes on many more.
    private func growthFilmstrip(from first: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(PlantStage.allCases.dropLast().dropFirst(first).prefix(3), id: \.self) { stage in
                HStack(spacing: 0) {
                    ForEach([0, 0.35, 0.45, 0.55, 0.8, 1], id: \.self) { progress in
                        Canvas { context, size in
                            // Drawn at full detail, then shrunk to fit.
                            context.scaleBy(x: size.width / 250, y: size.width / 250)
                            GrovePlantRenderer.draw(
                                context: &context, size: CGSize(width: 250, height: 250), stage: stage.nextStage ?? stage,
                                style: PlantStyle(species: species, blossom: blossom, seed: 2), isWilted: false, elapsed: 0, sway: 0,
                                growth: .init(from: stage, progress: progress)
                            )
                        }
                        .aspectRatio(1, contentMode: .fit)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.groveBackground)
    }

    private var gallery: some View {
        ScrollView {
            VStack(spacing: 16) {
                if ProcessInfo.processInfo.arguments.contains("settings") {
                    settingsHeaders
                }
                Picker("Species", selection: $species) {
                    ForEach(PlantSpecies.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
                HStack {
                    ForEach(BlossomColor.allCases) { color in
                        Circle().fill(color.petal).frame(width: 26, height: 26)
                            .overlay(Circle().stroke(Color.primary, lineWidth: blossom == color ? 2 : 0))
                            .onTapGesture { blossom = color }
                    }
                    Spacer()
                    Toggle("Wilted", isOn: $wilted).fixedSize()
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(PlantStage.allCases, id: \.self) { stage in
                        VStack(spacing: 2) {
                            StreakPlantView(streak: wilted ? 0 : stage.minStreak, isWilted: wilted, wiltedAtStage: stage,
                                            style: PlantStyle(species: species, blossom: blossom, seed: 2), size: 170, showLabel: false)
                            Text(stage.displayName).font(.caption2)
                        }
                    }
                }
                Text("Small sizes (feed grove strip)").font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    ForEach(PlantStage.allCases, id: \.self) { stage in
                        StreakPlantView(streak: stage.minStreak, style: PlantStyle(species: species, blossom: blossom, seed: 2), size: 36, showLabel: false)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 50)
        }
        .background(Color.groveBackground)
    }

    /// `-GrovePlantGallery settings`: every stage in the Settings header.
    private var settingsHeaders: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            ForEach(PlantStage.allCases, id: \.self) { stage in
                SettingsGardenScene(user: {
                    let user = User(appleUserID: "gallery")
                    user.currentStreak = stage.minStreak
                    return user
                }())
                .frame(height: 148)
                .clipShape(RoundedRectangle(cornerRadius: 26))
            }
        }
    }
}
#endif
