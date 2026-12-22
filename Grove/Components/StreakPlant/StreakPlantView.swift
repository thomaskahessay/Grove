import SwiftUI

struct StreakPlantView: View {
    let streak: Int
    var isWilted: Bool = false
    var wiltedAtStage: PlantStage = .seed
    /// Species, blossom colour and per-person variation. Defaults to a cream Oak.
    var style: PlantStyle = .default
    var size: CGFloat = 200
    var showLabel: Bool = true
    /// Grows from this earlier stage when it appears.
    var growsFrom: PlantStage?
    var onGrown: () -> Void = {}
    var animateCelebration: Bool = false
    /// Off in scenes that draw their own ground, like the grove strip.
    var showsGround: Bool = true
    /// Adds a warm glow and fresh blossoms (the grove strip's "trained today" signal).
    var trainedToday: Bool = false
    /// Off for decorative uses (e.g. a page background) so it doesn't redraw every frame.
    var isAnimated: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = Date.now
    @State private var growthStart: Date?
    @State private var hasGrown = false
    @State private var growthImages: GrowthImages?
    @Environment(\.displayScale) private var displayScale
    @State private var celebrationScale: CGFloat = 1.0

    private var stage: PlantStage {
        isWilted ? wiltedAtStage : PlantStage.from(streak: streak)
    }

    /// Each part drawn once, before growing. iOS can move and fade finished images smoothly on
    /// any phone, where redrawing two detailed plants every frame falls behind.
    private struct GrowthImages {
        let oldPlant, newPlant, oldSurroundings, newSurroundings: UIImage
    }

    /// Long enough for the sheet to finish sliding up first.
    private static let growthDelay: TimeInterval = 0.6
    private var growthDuration: TimeInterval { reduceMotion ? 0.8 : 2.0 }

    private func growing(from old: PlantStage, _ images: GrowthImages, at date: Date) -> some View {
        let elapsed = growthStart.map { date.timeIntervalSince($0) } ?? 0
        let progress = min(max(elapsed / growthDuration, 0), 1)
        let pose = GrovePlantRenderer.pose(for: .init(from: old, progress: progress, moves: !reduceMotion),
                                           to: stage, species: style.species)
        return ZStack {
            Image(uiImage: images.oldSurroundings)
            if stage == .groveTree {
                // The only stage with different surroundings: a wider bed and a glow.
                Image(uiImage: images.newSurroundings).opacity(progress)
            }
            ForEach([(images.oldPlant, pose.old), (images.newPlant, pose.new)], id: \.0) { image, plant in
                Image(uiImage: image)
                    .scaleEffect(plant.scale, anchor: GrovePlantRenderer.GrowthPose.anchor)
                    .opacity(plant.opacity)
            }
        }
    }

    private func grow(from old: PlantStage) async {
        // Drawing the images can take a moment, so do it once the sheet is still.
        try? await Task.sleep(for: .seconds(Self.growthDelay))
        guard !Task.isCancelled else { return }
        // The new plant is caught mid-sway where the live one will take over.
        let end = Date.now.addingTimeInterval(growthDuration)
        if let oldPlant = image(of: .plant, old, at: appeared), let newPlant = image(of: .plant, stage, at: end),
           let oldSurroundings = image(of: .surroundings, old, at: appeared),
           let newSurroundings = image(of: .surroundings, stage, at: end) {
            growthImages = GrowthImages(oldPlant: oldPlant, newPlant: newPlant,
                                        oldSurroundings: oldSurroundings, newSurroundings: newSurroundings)
        }
        growthStart = .now

        // Announced as it reaches full height, just before it settles.
        try? await Task.sleep(for: .seconds(growthDuration * 0.85))
        guard !Task.isCancelled else { return }
        onGrown()
        try? await Task.sleep(for: .seconds(growthDuration * 0.15))
        hasGrown = true
        growthImages = nil
    }

    private func image(of part: GrovePlantRenderer.Part, _ stage: PlantStage, at date: Date) -> UIImage? {
        let time = date.timeIntervalSinceReferenceDate
        let renderer = ImageRenderer(content: Canvas { context, canvasSize in
            GrovePlantRenderer.draw(part, context: &context, size: canvasSize, stage: stage, style: style,
                                    elapsed: time, sway: sway(at: time), showsGround: showsGround)
        }.frame(width: size, height: size))
        renderer.scale = displayScale
        // Finishes the drawing now, rather than when it's first shown.
        return renderer.uiImage?.preparingForDisplay()
    }

    private func plant(_ stage: PlantStage, elapsed: TimeInterval) -> some View {
        Canvas { context, canvasSize in
            GrovePlantRenderer.draw(
                context: &context,
                size: canvasSize,
                stage: stage,
                style: style,
                isWilted: isWilted,
                elapsed: elapsed,
                sway: sway(at: elapsed),
                showsGround: showsGround,
                trainedToday: trainedToday
            )
        }
        .frame(width: size, height: size)
        .drawingGroup()
    }

    private func sway(at time: TimeInterval) -> CGFloat {
        let primaryDrift = sin(time * 0.5)
        let secondaryGust = sin(time * 1.1 + 0.9) * 0.42
        let leafRustle = sin(time * 2.4 + 1.8) * 0.16
        return CGFloat(primaryDrift + secondaryGust + leafRustle) * size * 0.009
    }

    var body: some View {
        VStack(spacing: 12) {
            Group {
                if let growsFrom, !hasGrown {
                    if let growthImages {
                        TimelineView(.animation) { growing(from: growsFrom, growthImages, at: $0.date) }
                    } else {
                        plant(growsFrom, elapsed: appeared.timeIntervalSinceReferenceDate)
                    }
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isAnimated)) { timeline in
                        plant(stage, elapsed: timeline.date.timeIntervalSinceReferenceDate)
                    }
                }
            }
            .frame(width: size, height: size)
            .scaleEffect(celebrationScale)

            if showLabel {
                if isWilted {
                    Text("Streak broken")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundStyle(Color.groveMutedRust)
                } else {
                    Text("\(streak)-day streak")
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundStyle(Color.groveSage)
                }
            }
        }
        .onAppear {
            if animateCelebration, !reduceMotion {
                withAnimation(.easeInOut(duration: 0.6).repeatCount(2, autoreverses: true)) {
                    celebrationScale = 1.05
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    celebrationScale = 1.0
                }
            }
        }
        .task {
            if let growsFrom, growthStart == nil { await grow(from: growsFrom) }
        }
    }
}

#Preview("All Stages") {
    ScrollView {
        VStack(spacing: 32) {
            ForEach(PlantStage.allCases, id: \.self) { stage in
                VStack(spacing: 8) {
                    Text(stage.displayName)
                        .font(.headline)
                        .foregroundStyle(Color.groveSage)
                    Text("Day \(stage.minStreak)\(stage.nextStage.map { "–\($0.minStreak - 1)" } ?? "+")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    StreakPlantView(streak: stage.minStreak, size: 220, showLabel: false)
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color.groveBackground)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }

            // Wilted variant
            VStack(spacing: 8) {
                Text("Wilted (Seedling)")
                    .font(.headline)
                    .foregroundStyle(Color.groveMutedRust)
                Text("Streak broken")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                StreakPlantView(streak: 0, isWilted: true, wiltedAtStage: .seedling, size: 220, showLabel: false)
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(Color.groveBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .padding()
    }
    .background(Color(.systemGroupedBackground))
}

#Preview("Seed") {
    StreakPlantView(streak: 0, size: 250)
}

#Preview("Sprout") {
    StreakPlantView(streak: 1, size: 250)
}

#Preview("Seedling") {
    StreakPlantView(streak: 5, size: 250)
}

#Preview("Young Plant") {
    StreakPlantView(streak: 10, size: 250)
}

#Preview("Bush") {
    StreakPlantView(streak: 14, size: 250)
}

#Preview("Flowering Bush") {
    StreakPlantView(streak: 21, size: 250)
}

#Preview("Sapling") {
    StreakPlantView(streak: 30, size: 280)
}

#Preview("Young Tree") {
    StreakPlantView(streak: 45, size: 300)
}

#Preview("Tree") {
    StreakPlantView(streak: 60, size: 300)
}

#Preview("Grove Tree") {
    StreakPlantView(streak: 100, size: 320)
}

#Preview("Wilted") {
    StreakPlantView(streak: 0, isWilted: true, wiltedAtStage: .seedling, size: 250)
}
