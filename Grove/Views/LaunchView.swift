import SwiftUI

/// The actual Today landscape stays in place as this light and diffusion fade.
struct LaunchView: View {
    var body: some View {
        Image("LaunchMeadow")
            .resizable()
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
