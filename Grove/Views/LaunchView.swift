import SwiftUI

/// The actual Today landscape stays in place as this light and diffusion fade.
struct LaunchView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.groveTheme) private var theme
    var body: some View {
        if theme == .classic {
            Color.groveBackground.ignoresSafeArea()
                .overlay {
                    StreakPlantView(streak: 3, size: 104, showLabel: false, isAnimated: false)
                }
                .accessibilityHidden(true)
        } else {
            meadow
        }
    }

    private var meadow: some View {
        Image(PaintedField.asset)
            .resizable()
            .blur(radius: 20, opaque: true)
            .overlay(Color.black.opacity(scheme == .dark ? 0.38 : 0))
            .overlay {
                RadialGradient(colors: [.white.opacity(0.36), .clear],
                               center: UnitPoint(x: 0.85, y: 0.27),
                               startRadius: 0, endRadius: 190)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
