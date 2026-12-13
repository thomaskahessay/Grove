import SwiftUI

extension CardGrowthState {
    // Social growth has its own scale, independent of the owner's streak.
    var meadowStage: PlantStage {
        if bloomProgress > 0 { return .floweringBush }
        switch plantStage {
        case 3.5...: return .bush
        case 2.5...: return .youngPlant
        case 1.5...: return .seedling
        case 1...: return .sprout
        default: return .seed
        }
    }
}

/// Keep scrolling inexpensive. Only the meadow receiving a reaction needs to animate.
struct CardSceneRenderer: View {
    let growth: CardGrowthState
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let stage = growth.meadowStage
        let dark = scheme == .dark
        GeometryReader { proxy in
            ZStack {
                Image(stage.landscapeAsset)
                    .resizable()
                    .scaledToFill()
                    .overlay { MeadowSky(stage: stage) }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .id(stage.rawValue)
                    .transition(.opacity)
                    .scaleEffect(1 + 0.017 * growth.plantStage)
                    .saturation(0.96 + 0.16 * growth.lushness)
                LinearGradient(
                    colors: [.clear, .clear, .green.opacity(Double(growth.grassDensity) * 0.035),
                             .black.opacity(0.28 * growth.soilMoisture)],
                    startPoint: .top, endPoint: .bottom
                ).blendMode(.multiply)
                Color(red: 0.04, green: 0.13, blue: 0.17).opacity(dark ? 0.32 : 0)
                RadialGradient(
                    stops: [
                        .init(color: .white, location: 0),
                        .init(color: .yellow.opacity(0.36), location: 0.26),
                        .init(color: .clear, location: 1)
                    ],
                    center: UnitPoint(x: 0.82, y: 0.16), startRadius: 0,
                    endRadius: proxy.size.width * 0.67
                )
                .opacity(0.20 + 0.12 * growth.lushness + 0.53 * growth.bloomProgress)
                .blendMode(.screen)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.72), value: growth)
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Workout garden, \(stage.displayName)")
    }
}
