import SwiftUI

/// Depth layers of rain. The nearest beads refract an inverted crop of the meadow.
struct WaterTapAnimation: View {
    let onComplete: () -> Void

    @Environment(\.groveTheme) private var theme

    var body: some View {
        GardenEffect(duration: 2.3, onComplete: onComplete) { context, size, phase in
            let photo = theme == .meadow ? context.resolve(Image(PaintedField.asset)) : nil
            context.opacity = min(1, min(phase * 7, (1 - phase) * 6))
            let bounds = CGRect(origin: .zero, size: size)
            context.fill(Path(bounds), with: .color(.black.opacity(0.09)))
            for i in 0..<105 {
                let depth = CGFloat((i * 79) % 101) / 101
                let speed = 2.8 + depth * 2.9
                let t = (phase * speed + CGFloat(i) * 0.618).truncatingRemainder(dividingBy: 1)
                let x = size.width * (CGFloat((i * 43) % 107) / 107 + 0.045 - 0.09 * t)
                let y = size.height * (t * 1.24 - 0.12)
                let head = CGPoint(x: x, y: y)
                let tail = CGPoint(x: x + 2, y: y - 8 - depth * 19)
                var streak = Path()
                streak.move(to: tail)
                streak.addLine(to: head)
                context.stroke(streak, with: .linearGradient(
                    Gradient(colors: [.clear, .white.opacity(0.16 + depth * 0.38)]),
                    startPoint: tail, endPoint: head), lineWidth: 0.35 + depth * 0.9)
            }

            for i in 0..<15 {
                let offset = CGFloat((i * 17) % 23) / 23
                let t = max(0, phase - offset * 0.5)
                let r = (1.8 + offset * 3.6) * min(1, t * 20)
                guard r > 0 else { continue }
                let x = size.width * (0.05 + CGFloat((i * 7) % 15) * 0.064)
                let y = size.height * (offset * 0.6 + t * t * 0.62)
                let bead = Path(ellipseIn: CGRect(x: x - r, y: y - r * 1.22, width: 2 * r, height: 2.44 * r))
                var lens = context
                lens.clip(to: bead)
                lens.translateBy(x: x, y: y)
                lens.scaleBy(x: -1, y: -1)
                lens.opacity *= 0.76
                if let photo {
                    lens.draw(photo, in: CGRect(x: -4 * r, y: -3 * r, width: 8 * r, height: 6 * r))
                } else {
                    context.fill(bead, with: .color(.cyan.opacity(0.48)))
                }
                context.fill(bead, with: .radialGradient(
                    Gradient(colors: [.white, .white.opacity(0.14), .clear, .black.opacity(0.3)]),
                    center: CGPoint(x: x + r * 0.28, y: y - r * 0.61), startRadius: 0.1, endRadius: r * 1.5))
            }
        }
    }
}
