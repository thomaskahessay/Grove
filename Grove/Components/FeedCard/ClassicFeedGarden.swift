import SwiftUI

/// The original Grove plant shares a single ground line with the grass and tap effects.
struct ClassicFeedGarden: View {
    static let textInset: CGFloat = 102
    private static let rootInset: CGFloat = 65
    private static let groundInset: CGFloat = 15
    private static let plantSize: CGFloat = 164

    let interactions: InteractionSummary?
    let hasPRs: Bool
    @Binding var reaction: InteractionType?
    let seedSequence: Int

    @Environment(\.groveAudienceSize) private var audience
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var visible = false

    var body: some View {
        let growth = CardGrowthState(from: interactions, audience: audience)
        let paused = reduceMotion || lowPower || !visible || phase != .active
        ZStack(alignment: .bottomTrailing) {
            TimelineView(.animation(minimumInterval: 1.0 / 15, paused: paused)) { clock in
                let time = paused ? 0 : clock.date.timeIntervalSinceReferenceDate
                Canvas { context, size in
                    let root = CGPoint(x: size.width - Self.rootInset, y: size.height - Self.groundInset)
                    let wind = paused ? 0 : sin(time * 1.25) + 0.35 * sin(time * 2.4)
                    drawLight(&context, size: size, root: root, growth: growth, wind: wind)
                    drawGround(&context, size: size, root: root, growth: growth, wind: wind)

                    // GrovePlantRenderer places its ground at 86% of the square.
                    let side = Self.plantSize
                    context.translateBy(x: root.x - side / 2, y: root.y - side * 0.86)
                    GrovePlantRenderer.draw(context: &context, size: CGSize(width: side, height: side),
                                            stage: growth.meadowStage, style: .default, isWilted: false,
                                            elapsed: time, sway: wind * 1.4, showsGround: false,
                                            trainedToday: growth.bloomProgress > 0)
                }
            }
            if !reduceMotion {
                feedback
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
        .onDisappear { visible = false }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    @ViewBuilder private var feedback: some View {
        let width = Self.rootInset * 2
        let height: CGFloat = 132
        switch reaction {
        case .water:
            GardenEffect(duration: 1.9, onComplete: { reaction = nil }) { context, size, phase in
                let fade = min(1, min(phase * 8, (1 - phase) * 6))
                context.opacity = fade
                for i in 0..<22 {
                    let depth = CGFloat((i * 7) % 17) / 17
                    let t = (phase * (2.1 + depth) + CGFloat(i) * 0.618).truncatingRemainder(dividingBy: 1)
                    let x = size.width * (0.15 + CGFloat((i * 37) % 101) / 130 - t * 0.08)
                    let y = size.height * t * t
                    let r = (1.3 + depth * 1.7) * min(1, t * 5)
                    let drop = CGRect(x: x - r, y: y - 3 * r, width: 2 * r, height: 3 * r)
                    context.fill(Path(ellipseIn: drop), with: .linearGradient(
                        Gradient(colors: [.white, .cyan, .blue.opacity(0.7)]),
                        startPoint: drop.origin, endPoint: CGPoint(x: x, y: y)))
                }
            }
            .frame(width: width, height: height)
            .offset(y: -Self.groundInset)
        case .seed:
            GardenEffect(duration: 1.65, onComplete: { reaction = nil }) { context, size, phase in
                let fall = min(1, phase / 0.46)
                let bounce = min(1, max(0, (phase - 0.46) / 0.22))
                let settle = max(0, (phase - 0.68) / 0.32)
                let x = size.width * 0.5 - 35 + 16 * fall
                let y = size.height * fall * fall - 52 * bounce * (1 - bounce) + 12 * settle
                context.opacity = min(1, phase * 10) * (1 - settle)
                context.translateBy(x: x, y: y)
                context.rotate(by: .degrees(145 * (1 - fall) - 24 * bounce))
                // Use the Classic oak's own acorn, centred on its seed-stage fruit.
                let side: CGFloat = 320
                context.translateBy(x: -side / 2, y: -side * 0.83)
                GrovePlantRenderer.draw(context: &context, size: CGSize(width: side, height: side),
                                        stage: .seed, style: .default, isWilted: false,
                                        elapsed: 0, sway: 0, showsGround: false)
            }
            .id(seedSequence)
            .frame(width: width, height: height)
            .offset(y: -Self.groundInset - 7)
        case .sunlight:
            SunlightTapAnimation { reaction = nil }
                .frame(width: width, height: height)
                .mask {
                    LinearGradient(colors: [.clear, .black, .black, .black, .clear],
                                   startPoint: .top, endPoint: .bottom)
                        .mask(LinearGradient(colors: [.clear, .black, .black, .black],
                                             startPoint: .leading, endPoint: .trailing))
                }
                .offset(y: -Self.groundInset)
        case nil:
            EmptyView()
        }
    }

    private func drawLight(_ context: inout GraphicsContext, size: CGSize, root: CGPoint,
                           growth: CardGrowthState, wind: CGFloat) {
        guard hasPRs || growth.bloomProgress > 0 else { return }
        let gold = Color(red: 1, green: 0.78, blue: 0.35)
        let center = CGPoint(x: root.x, y: root.y - 54)
        let strength = (hasPRs ? 0.13 : 0) + growth.bloomProgress * 0.09
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
            Gradient(colors: [gold.opacity(strength), .clear]), center: center, startRadius: 0, endRadius: 118))
        guard growth.bloomProgress > 0 else { return }
        let source = CGPoint(x: size.width + 5, y: root.y - 141)
        for i in 0..<3 {
            let x = root.x - 34 + CGFloat(i) * 30 + wind * 3
            var ray = Path()
            ray.move(to: source)
            ray.addLine(to: CGPoint(x: x - 9, y: root.y))
            ray.addLine(to: CGPoint(x: x + 9, y: root.y))
            ray.closeSubpath()
            context.fill(ray, with: .linearGradient(Gradient(colors: [
                .clear, gold.opacity(0.22 * growth.bloomProgress), .clear
            ]), startPoint: source, endPoint: CGPoint(x: x, y: root.y)))
        }
    }

    private func drawGround(_ context: inout GraphicsContext, size: CGSize, root: CGPoint,
                            growth: CardGrowthState, wind: CGFloat) {
        let sage = Color.groveSage
        let soil = Color.groveWarmSand.mix(with: Color.groveCharcoal, by: growth.soilMoisture * 0.48)
        func surface(_ x: CGFloat) -> CGFloat {
            let distance = (x - root.x) / 55
            return root.y + 5 * (1 - exp(-distance * distance)) + 2 * sin(distance * 2.4)
        }
        var bank = Path()
        bank.move(to: CGPoint(x: 0, y: size.height))
        for x in stride(from: CGFloat.zero, through: size.width + 4, by: 4) {
            bank.addLine(to: CGPoint(x: x, y: surface(x)))
        }
        bank.addLine(to: CGPoint(x: size.width, y: size.height))
        bank.closeSubpath()
        context.fill(bank, with: .linearGradient(Gradient(colors: [
            sage.opacity(0.38 + growth.soilMoisture * 0.22), .clear
        ]), startPoint: root, endPoint: CGPoint(x: root.x, y: size.height)))
        var earth = context
        earth.clip(to: bank)
        earth.translateBy(x: root.x, y: root.y)
        earth.scaleBy(x: 1, y: 0.24)
        earth.fill(Path(ellipseIn: CGRect(x: -60, y: -60, width: 120, height: 120)),
                   with: .radialGradient(Gradient(colors: [soil.opacity(0.88), .clear]),
                                         center: .zero, startRadius: 4, endRadius: 60))
        // Stable positions keep existing tufts in place when more people water the post.
        for i in 0..<(7 + growth.grassDensity) {
            let x = size.width * CGFloat((i * 37 + 9) % 101) / 101
            let y = surface(x) + 1
            for blade in -2...2 {
                let bend = CGFloat(blade) * 2.7 + wind * sin(x) * 1.2
                let height = CGFloat(4 + (i * 13 + blade + 2) % 6)
                var leaf = Path()
                leaf.move(to: CGPoint(x: x, y: y))
                leaf.addQuadCurve(to: CGPoint(x: x + bend, y: y - height),
                                  control: CGPoint(x: x + bend * 0.2, y: y - height * 0.75))
                leaf.addLine(to: CGPoint(x: x + (blade == 0 ? 1.5 : CGFloat(blade)), y: y))
                context.fill(leaf, with: .color(sage.opacity(0.78)))
            }
        }
    }
}
