import SwiftUI

struct CardSceneBackgroundView: View {
    let interactions: InteractionSummary?
    @Binding var reaction: InteractionType?
    @Environment(\.groveAudienceSize) private var audienceSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let openSpace: CGFloat = 138
    var compact = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let dark = scheme == .dark
        let height: CGFloat = compact ? 136 : Self.openSpace + 100
        let growth = CardGrowthState(from: interactions, audience: audienceSize)
        GeometryReader { proxy in
            let total = max(proxy.size.height, height)
            let start = height * 0.72 / total
            let end = height * 0.96 / total
            ZStack(alignment: .top) {
                Image("MeadowGrass")
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: total)
                    .clipped()
                    .saturation(0.75)
                CardSceneRenderer(growth: growth)
                    .frame(height: height)
                    .overlay { feedback(stage: growth.meadowStage) }
                    .mask {
                        // Let grass meet grass below the roots, keeping the sky intact.
                        LinearGradient(stops: [
                            .init(color: .black, location: 0.82),
                            .init(color: .clear, location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                    }
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .opacity(opaque ? 0 : 0.28)
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .clear, location: start),
                            .init(color: .black, location: end)
                        ], startPoint: .top, endPoint: .bottom)
                    }
                let tint = dark ? Color.groveCanvas : LandscapePalette.pasture.mist
                LinearGradient(stops: [
                    .init(color: tint.opacity(compact ? 0 : (dark ? 0.76 : 0.62)), location: 0),
                    .init(color: .clear, location: height * 0.38 / total),
                    .init(color: .clear, location: start),
                    .init(color: tint.opacity(opaque ? 1 : (dark ? 0.65 : 0.73)), location: end),
                    .init(color: tint.opacity(opaque ? 1 : (dark ? 0.70 : 0.78)), location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
        }
        .clipped()
        .allowsHitTesting(false)
    }

    @ViewBuilder private func feedback(stage: PlantStage) -> some View {
        if !reduceMotion {
            switch reaction {
            case .water: WaterTapAnimation(stage: stage) { reaction = nil }
            case .seed: SeedTapAnimation { reaction = nil }
            case .sunlight: SunlightTapAnimation { reaction = nil }
            case nil: EmptyView()
            }
        }
    }
}

extension EnvironmentValues {
    /// Number of other people who could react to a post, set in ContentView.
    @Entry var groveAudienceSize: Int = 2
}

/// Only run a drawing clock for the short-lived reaction, never for idle cards.
struct GardenEffect: View {
    let duration: Double
    let onComplete: () -> Void
    let draw: (inout GraphicsContext, CGSize, CGFloat) -> Void
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            Canvas { context, size in
                let phase = min(1, max(0, timeline.date.timeIntervalSince(start) / duration))
                draw(&context, size, phase)
            }
        }
        .task {
            do { try await Task.sleep(for: .seconds(duration)) }
            catch { return }
            onComplete()
        }
        .accessibilityHidden(true)
    }
}
