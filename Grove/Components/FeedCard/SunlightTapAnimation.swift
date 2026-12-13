import SwiftUI

/// A moving sun break with a bright core, diffuse light and a faint lens reflection.
struct SunlightTapAnimation: View {
    let onComplete: () -> Void

    var body: some View {
        GardenEffect(duration: 2.8, onComplete: onComplete) { context, size, phase in
            let x = size.width * (0.74 + 0.11 * phase)
            let y = size.height * (0.30 - 0.11 * phase)
            let source = CGPoint(x: x, y: y)
            let frame = Path(CGRect(origin: .zero, size: size))
            let intensity = pow(sin(Double(phase) * Double.pi), 1.45)
            context.opacity = intensity
            let gold = Color(red: 1, green: 0.84, blue: 0.54)
            context.fill(frame, with: .radialGradient(Gradient(stops: [
                .init(color: .white, location: 0),
                .init(color: .white.opacity(0.98), location: 0.028),
                .init(color: gold.opacity(0.61), location: 0.09),
                .init(color: gold.opacity(0.19), location: 0.34),
                .init(color: .clear, location: 1)
            ]), center: source, startRadius: 0, endRadius: size.width * 0.79))
            var rays = context
            rays.addFilter(.blur(radius: 4))
            for i in 0..<16 {
                let angle = CGFloat(i) * 0.39 + phase * 0.13
                let length = size.width * (0.24 + 0.36 * abs(sin(angle * 3)))
                let tip = CGPoint(x: x + cos(angle) * length, y: y + sin(angle) * length)
                var beam = Path()
                beam.move(to: source)
                beam.addLine(to: tip)
                rays.stroke(beam, with: .linearGradient(
                    Gradient(colors: [.white.opacity(0.63), .clear]), startPoint: source, endPoint: tip),
                    lineWidth: i.isMultiple(of: 2) ? 8 : 3)
            }
            for (distance, radius) in [(1.25, 9.0), (1.5, 4.0), (1.94, 21.0)] {
                let center = CGPoint(x: x + (size.width / 2 - x) * distance,
                                     y: y + (size.height / 2 - y) * distance)
                context.fill(frame, with: .radialGradient(Gradient(colors: [
                    .mint.opacity(0.04), .mint.opacity(0.13), .clear
                ]), center: center, startRadius: 0, endRadius: radius))
            }
        }
        .blendMode(.screen)
    }
}
