import SwiftUI

/// Your plant, which grows and shrinks through its stages as you swipe across it.
///
/// A real scroll view of empty pages does the swiping, so flicks, snapping and iOS's
/// swipe-back all behave as usual. The plant just follows how far it has scrolled.
struct PlantTimelineView: View {
    /// Where the plant is today. A wilted plant rests at the stage it had reached.
    let today: PlantStage
    let isWilted: Bool
    let style: PlantStyle
    @Binding var selection: PlantStage

    private static let size: CGFloat = 280
    private static let lastStage = CGFloat(PlantStage.allCases.count - 1)

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// In stages: 2.5 is halfway from Seedling to Young Plant.
    @State private var position: CGFloat
    @State private var isMoving = false
    /// The last stage the scroll view reported, to tell swipes from taps.
    @State private var swipedTo: PlantStage
    @State private var scroll = ScrollPosition(idType: PlantStage.self)
    @State private var plants: [PlantStage: UIImage] = [:]
    @State private var surroundings: [PlantStage: UIImage] = [:]

    init(today: PlantStage, isWilted: Bool, style: PlantStyle, selection: Binding<PlantStage>) {
        self.today = today
        self.isWilted = isWilted
        self.style = style
        _selection = selection
        _position = State(initialValue: CGFloat(today.rawValue))
        _swipedTo = State(initialValue: selection.wrappedValue)
    }

    var body: some View {
        VStack(spacing: 8) {
            // Side by side in a stack: as an overlay on the plant, the scroll view would be rebuilt,
            // and the swipe dropped, whenever the plant switches between live and moving.
            ZStack {
                plant
                pages
            }
            .frame(height: Self.size)
            dots
        }
        .task { await drawImages() }
        .sensoryFeedback(.selection, trigger: selection)
        .onChange(of: selection) { _, stage in
            // Changed by a dot, "Back to today" or VoiceOver, even while a swipe is still settling.
            guard stage != swipedTo else { return }
            swipedTo = stage
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.6)) { scroll.scrollTo(id: stage) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Plant stage")
        .accessibilityValue(accessibilityValue)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: selection = selection.nextStage ?? selection
            case .decrement: selection = PlantStage(rawValue: selection.rawValue - 1) ?? selection
            @unknown default: break
            }
        }
    }

    private var nearestStage: PlantStage {
        PlantStage(rawValue: Int(position.rounded())) ?? today
    }

    private var accessibilityValue: String {
        if selection == today { return isWilted ? "\(selection.displayName), streak broken" : "\(selection.displayName), today" }
        return "\(selection.displayName), day \(selection.minStreak)"
    }

    // MARK: - Plant

    /// Early stages are small, so they're shown closer up and the view pulls back as they grow.
    private static func zoom(at position: CGFloat) -> CGFloat {
        1.35 - 0.35 * min(position / 6, 1)
    }

    /// Stages still to come are pale. After a broken streak, that's every stage but today's.
    private func paleness(_ stage: PlantStage) -> CGFloat {
        isWilted ? (stage == today ? 0 : 1) : (stage > today ? 1 : 0)
    }

    @ViewBuilder
    private var plant: some View {
        let zoom = Self.zoom(at: position)
        let old = PlantStage(rawValue: Int(min(position, Self.lastStage - 1))) ?? .seed
        let new = old.nextStage ?? old
        let isResting = !isMoving && paleness(nearestStage) == 0
        if !isResting, let images = images(old, new) {
            let progress = position - CGFloat(old.rawValue)
            PlantMorphView(old: old, new: new, species: style.species, images: images, progress: progress, moves: !reduceMotion,
                           paleness: paleness(old) + (paleness(new) - paleness(old)) * progress)
                .frame(width: Self.size, height: Self.size)
                .scaleEffect(zoom, anchor: GrovePlantRenderer.GrowthPose.anchor)
        } else {
            // Alive and swaying at rest. Pale stages stay still.
            StreakPlantView(streak: nearestStage.minStreak, isWilted: isWilted && nearestStage == today, wiltedAtStage: today,
                            style: style, size: Self.size * zoom, showLabel: false)
                .frame(width: Self.size, height: Self.size, alignment: .bottom)
                // Keeps the soil at one height whatever the zoom.
                .offset(y: Self.size * (zoom - 1) * (1 - GrovePlantRenderer.GrowthPose.anchor.y))
        }
    }

    private func images(_ old: PlantStage, _ new: PlantStage) -> PlantMorphView.Images? {
        guard let oldPlant = plants[old], let newPlant = plants[new],
              let ground = surroundings[.seed], let groveGround = surroundings[.groveTree] else { return nil }
        return .init(oldPlant: oldPlant, newPlant: newPlant, oldSurroundings: ground, newSurroundings: groveGround)
    }

    /// Nearest stages first, with a breather between each so the page stays responsive.
    private func drawImages() async {
        for stage in [PlantStage.seed, .groveTree] where surroundings[stage] == nil {
            surroundings[stage] = PlantMorphView.image(of: .surroundings, stage, style: style, size: Self.size, scale: displayScale * Self.zoom(at: 0))
        }
        for stage in PlantStage.allCases.sorted(by: { abs($0.rawValue - today.rawValue) < abs($1.rawValue - today.rawValue) })
        where plants[stage] == nil {
            plants[stage] = PlantMorphView.image(of: .plant, stage, style: style, isWilted: isWilted && stage == today,
                                                 size: Self.size, scale: displayScale * Self.zoom(at: CGFloat(stage.rawValue)))
            try? await Task.sleep(for: .milliseconds(30))
            if Task.isCancelled { return }
        }
    }

    // MARK: - Swiping

    private func follow() {
        swipedTo = nearestStage
        selection = nearestStage
    }

    private var pages: some View {
        GeometryReader { geometry in
            // Two pages across, so one stage is a comfortable half-screen swipe.
            let page = geometry.size.width / 2
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(PlantStage.allCases, id: \.self) { _ in
                        Color.clear.frame(width: page).contentShape(Rectangle())
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, page / 2, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition($scroll, anchor: .center)
            .onScrollGeometryChange(for: CGFloat.self) {
                ($0.contentOffset.x + $0.contentInsets.leading) / page
            } action: { _, offset in
                position = min(max(offset, 0), Self.lastStage)
                if isMoving { follow() }
            }
            .onScrollPhaseChange { _, phase in
                isMoving = phase != .idle
                if phase == .idle { follow() }
            }
            .onAppear { scroll.scrollTo(id: selection) }
        }
    }

    private var dots: some View {
        HStack(spacing: 0) {
            ForEach(PlantStage.allCases, id: \.self) { stage in
                Capsule()
                    .fill(paleness(stage) == 0 && !isWilted ? Color.groveSage : Color.secondary.opacity(0.35))
                    .frame(width: stage == selection ? 20 : 8, height: 8)
                    .overlay {
                        if stage == today {
                            Capsule().stroke(isWilted ? Color.groveMutedRust : Color.groveSage, lineWidth: 1.5).padding(-3)
                        }
                    }
                    .frame(width: 28, height: 36)
                    .contentShape(Rectangle())
                    .onTapGesture { selection = stage }
            }
        }
        .animation(.smooth(duration: 0.25), value: selection)
    }
}

#Preview {
    @Previewable @State var selection = PlantStage.seedling
    PlantTimelineView(today: .seedling, isWilted: false, style: .default, selection: $selection)
}
