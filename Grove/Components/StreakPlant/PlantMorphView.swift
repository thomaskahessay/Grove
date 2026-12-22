import SwiftUI

/// A plant part-way between two stages, from parts drawn to images beforehand. iOS can move
/// and fade finished images smoothly on any phone, where redrawing two detailed plants every
/// frame falls behind.
struct PlantMorphView: View {
    let old: PlantStage
    let new: PlantStage
    let species: PlantSpecies
    let images: Images
    /// 0 is the old stage, 1 the new one.
    let progress: CGFloat
    /// Off fades between the stages without moving anything (Reduce Motion).
    var moves = true
    /// 1 shows the plant as a pale shape: a stage still to come.
    var paleness: CGFloat = 0

    struct Images {
        let oldPlant, newPlant, oldSurroundings, newSurroundings: UIImage
    }

    var body: some View {
        let pose = GrovePlantRenderer.pose(for: .init(from: old, progress: progress, moves: moves), to: new, species: species)
        ZStack {
            Image(uiImage: images.oldSurroundings)
            if new == .groveTree {
                // The only stage with different surroundings: a wider bed and a glow.
                Image(uiImage: images.newSurroundings).opacity(progress)
            }
            ZStack {
                plant(images.oldPlant, pose.old)
                plant(images.newPlant, pose.new)
            }
            .compositingGroup()
            .saturation(1 - paleness)
            .opacity(1 - 0.65 * paleness)
        }
    }

    private func plant(_ image: UIImage, _ pose: GrovePlantRenderer.GrowthPose.Plant) -> some View {
        Image(uiImage: image)
            .scaleEffect(pose.scale, anchor: GrovePlantRenderer.GrowthPose.anchor)
            .opacity(pose.opacity)
    }

    @MainActor
    static func image(of part: GrovePlantRenderer.Part, _ stage: PlantStage, style: PlantStyle, isWilted: Bool = false,
                      size: CGFloat, scale: CGFloat, elapsed: TimeInterval = 0, sway: CGFloat = 0, showsGround: Bool = true) -> UIImage? {
        let renderer = ImageRenderer(content: Canvas { context, canvasSize in
            GrovePlantRenderer.draw(part, context: &context, size: canvasSize, stage: stage, style: style, isWilted: isWilted,
                                    elapsed: elapsed, sway: sway, showsGround: showsGround)
        }.frame(width: size, height: size))
        renderer.scale = scale
        // Finishes the drawing now, rather than when it's first shown.
        return renderer.uiImage?.preparingForDisplay()
    }
}
