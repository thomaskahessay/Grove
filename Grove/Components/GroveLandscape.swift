import SwiftUI
import simd

extension Color {
    static let meadowSecondary = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.8)
            : UIColor(white: 0.1, alpha: 0.78)
    })

    static let groveRustText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.71, blue: 0.55, alpha: 1)
            : UIColor(red: 0.52, green: 0.22, blue: 0.13, alpha: 1)
    })
    static let groveCanvas = LandscapePalette.pasture.canvas
    static let groveInk = LandscapePalette.pasture.text
    static let groveNeutral = LandscapePalette.pasture.neutral
    static let groveSky = LandscapePalette.pasture.secondary
    static let groveFill = LandscapePalette.pasture.fill
    static let grovePanel = LandscapePalette.pasture.panel
    static let groveAccent = LandscapePalette.pasture.accent
}

/// The same horizon, out of focus, under data and workout screens.
struct GroveBackdrop: View {
    var showsHorizon = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var solid

    var body: some View {
        ZStack {
            Color.groveCanvas
            if !solid {
                Image("SunlitOak")
                    .resizable()
                    .blur(radius: 40, opaque: true)
                    .saturation(0.65)
                    .opacity(scheme == .dark ? 0.22 : 0.36)
                if showsHorizon {
                    // Carry the field colour under the streak without stretching the photograph.
                    LinearGradient(stops: [.init(color: .clear, location: 0.25),
                                           .init(color: LandscapePalette.pasture.foliage, location: 0.43),
                                           .init(color: .clear, location: 0.72)],
                                   startPoint: .top, endPoint: .bottom)
                        .opacity(0.78)
                }
                if scheme == .dark {
                    LinearGradient(colors: [LandscapePalette.pasture.action.mix(with: .black, by: 0.48),
                                            LandscapePalette.pasture.action.mix(with: .black, by: 0.69)],
                                   startPoint: .top, endPoint: .bottom)
                        .opacity(0.76)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Keep the lawn visible through panels while softening detail behind text.
private struct MeadowPanel: ViewModifier {
    let radius: CGFloat
    @Environment(\.landscapePalette) private var palette
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        content.background {
            if reduceTransparency || contrast == .increased {
                shape.fill(Color.groveCanvas)
            } else if scheme == .dark {
                shape.fill(.ultraThinMaterial).opacity(0.38)
                shape.fill(LinearGradient(colors: [.white.opacity(0.09), .white.opacity(0.035)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.75)
            } else {
                shape.fill(.ultraThinMaterial).opacity(0.32)
                shape.fill(LinearGradient(colors: [palette.mist.opacity(0.53), palette.mist.opacity(0.39)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                shape.strokeBorder(.white.opacity(0.42), lineWidth: 0.75)
            }
        }
    }
}

extension View {
    func groveNavigationBackdrop(showsHorizon: Bool = false) -> some View {
        background { GroveBackdrop(showsHorizon: showsHorizon) }
            .toolbarBackground(.hidden, for: .navigationBar)
            .scrollEdgeEffectStyle(.soft, for: .top)
    }

    func meadowPanel(radius: CGFloat = 22) -> some View {
        modifier(MeadowPanel(radius: radius))
    }
}

/// Anchored to the top of the same scroll content as the tree. Size the
/// texture from width so opening the month grid doesn't move the horizon.
struct MeadowScene: View {
    let stage: PlantStage
    let isWilted: Bool
    var locked = false
    var celebrating = false
    static let heroRatio: CGFloat = 1.27

    var body: some View {
        ZStack(alignment: .top) {
            MeadowLawn()
            GroveLandscape(stage: stage, isWilted: isWilted, celebrating: celebrating,
                           extendsIntoMeadow: true, locked: locked)
                .aspectRatio(Self.heroRatio, contentMode: .fit)
                .id(stage.rawValue)
                .transition(.opacity)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

}

/// Shared by Today and the social feed, with a stable scale as more posts load.
struct MeadowLawn: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            // Keep a fixed photo scale as the month grid or workout list grows.
            // Mirror adjacent strips so even very tall content has no hard seam.
            let depth = max(1, width * 3.5)
            let count = Int(ceil((proxy.size.height + 400) / depth))
            VStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { index in
                    Image("MeadowGrass")
                        .resizable()
                        .scaledToFill()
                        .frame(width: width, height: depth, alignment: .top)
                        .clipped()
                        .scaleEffect(x: 1, y: index.isMultiple(of: 2) ? 1 : -1)
                }
            }
            .transaction { $0.animation = nil }
            .saturation(0.72)
            .colorMultiply(scheme == .dark ? Color(hex: "62897D") : Color(hex: "BCEDD2"))
            .overlay(Color.black.opacity(0.22))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct MeadowSky: View {
    let stage: PlantStage

    var body: some View {
        // Use the oak sky only over the brighter upper part of each photo.
        // A luminance mask keeps foliage and fine stems in the foreground.
        LinearGradient(stops: [
            .init(color: LandscapePalette.pasture.sky, location: 0),
            .init(color: LandscapePalette.pasture.sky.mix(with: .white, by: 0.46), location: 0.32),
            .init(color: .clear, location: 0.55)
        ], startPoint: .top, endPoint: .bottom)
        .mask {
            Image(stage.landscapeAsset).resizable()
                .saturation(0).brightness(-0.10).contrast(6)
                .luminanceToAlpha()
        }
        .opacity(0.94)
    }
}

struct GroveLandscape: View {
    let stage: PlantStage
    let isWilted: Bool
    let celebrating: Bool
    var extendsIntoMeadow = false
    var locked = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var visible = false
    @State private var start = Date.now

    var body: some View {
        let dark = scheme == .dark
        GeometryReader { proxy in
            Image(locked ? "Pasture" : stage.landscapeAsset)
                .resizable()
                .scaledToFill()
                .overlay {
                    if stage != .tree && !locked {
                        MeadowSky(stage: stage)
                    }
                }
                .overlay {
                    if !locked && visible && phase == .active && !reduceMotion && !lowPower && !isWilted {
                        MeadowBreeze(stage: stage, start: start, celebrating: celebrating)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .offset(y: stage == .tree && !locked ? proxy.size.width * 0.075 : 0)
                .clipped()
                .overlay {
                    if locked {
                        GroveSpecimen(stage: stage)
                            .colorMultiply(Color(hex: "151F22"))
                            .padding(.top, proxy.size.height * 0.13)
                            .padding(.bottom, proxy.size.height * 0.18)
                    }
                }
        }
        .saturation(isWilted ? 0.28 : (locked ? 0.5 : (dark ? 0.89 : 1.08)))
        .overlay {
            if dark {
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.52), location: 0),
                    .init(color: .black.opacity(0.11), location: 0.37),
                    .init(color: .black.opacity(0.26), location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
            if !locked {
                RadialGradient(stops: [
                    .init(color: .white.opacity(stage == .tree ? 0.28 : 0.98), location: 0),
                    .init(color: .white.opacity(stage == .tree ? 0.22 : 0.90), location: 0.038),
                    .init(color: Color(red: 1, green: 0.92, blue: 0.72).opacity(0.44), location: 0.12),
                    .init(color: Color(red: 1, green: 0.94, blue: 0.81).opacity(0.15), location: 0.49),
                    .init(color: .clear, location: 1)
                ], center: UnitPoint(x: 0.85, y: stage == .tree ? 0.45 : 0.23),
                   startRadius: 1, endRadius: celebrating ? 195 : 116)
                .blendMode(.screen)
            }
        }
        .overlay {
            if extendsIntoMeadow {
                LinearGradient(stops: [.init(color: .clear, location: 0.76),
                                       .init(color: .black.opacity(0.32), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .compositingGroup()
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: 0),
                                   .init(color: .black, location: 0.13),
                                   .init(color: .black, location: 0.84),
                                   .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .background(alignment: .top) {
            if extendsIntoMeadow {
                // Extend the sky through the navigation bar and scroll bounce.
                Rectangle()
                    .fill(LandscapePalette.pasture.sky)
                    .colorMultiply(dark ? Color(hex: "677C80") : .white)
                    .frame(height: 500)
                    .offset(y: -425)
            }
        }
        .onAppear {
            start = .now
            visible = true
        }
        .onDisappear { visible = false }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .accessibilityHidden(true)
    }
}

/// Anchor articulated outer shoots in the canopy. The photograph supplies the
/// permanent trunk, inner limbs, and horizon, which never move with the wind.
private struct MeadowBreeze: View {
    let stage: PlantStage
    let start: Date
    let celebrating: Bool
    @State private var leaves: [Leaf] = []
    @Environment(\.colorScheme) private var scheme

    private struct Leaf {
        let x: Double
        let y: Double
        let color: Color
        let branch: Bool
    }

    private func foliage() -> [Leaf] {
        guard stage != .seed, let photo = UIImage(named: stage.landscapeAsset)?.cgImage else { return [] }
        let width = 96, height = 48
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        return pixels.withUnsafeMutableBytes { bytes -> [Leaf] in
            guard let ctx = CGContext(data: bytes.baseAddress, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
            ctx.draw(photo, in: CGRect(x: 0, y: 0, width: width, height: height))
            var result: [Leaf] = []
            for y in 4..<31 {
                for x in 18..<78 where (x * 7 + y * 13) % 3 == 0 {
                    let i = (y * width + x) * 4
                    let r = Double(bytes[i]), g = Double(bytes[i + 1]), b = Double(bytes[i + 2])
                    guard g > b + 18, g >= r * 0.94 else { continue }
                    // Choose clusters along the silhouette, with sky above and
                    // a solid base below. Never grow branches on the sky or grass.
                    let above = i - width * 4
                    let edge = stage >= .bush && bytes[above + 2] > 125 && y < 28
                    result.append(Leaf(x: (Double(x) + 0.5) / 96, y: (Double(y) + 0.5) / 48,
                                       color: Color(red: r / 255, green: g / 255, blue: b / 255), branch: edge))
                }
            }
            return result
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24)) { frame in
            let t = frame.date.timeIntervalSince(start)
            let gust = celebrating ? exp(-pow(t - 1.5, 2)) : 0
            Canvas { context, size in
                let wind = 1.3 + 2.8 * gust + 0.6 * sin(t * 0.83)
                let daylight = scheme == .light
                let light = 0.5 + 0.5 * sin(t * 0.31)
                let glow = CGPoint(x: size.width * (0.35 + 0.16 * sin(t * 0.12)), y: size.height * 0.38)
                context.fill(Path(CGRect(origin: .zero, size: size)),
                             with: .radialGradient(Gradient(colors: [
                                Color.white.opacity(0.065 * light), .clear
                             ]), center: glow, startRadius: 0, endRadius: size.width * 0.42))
                for leaf in leaves {
                    let phase = t * 2 - leaf.x * 12 + leaf.y * 4
                    if leaf.branch {
                        drawBranch(&context, leaf: leaf, size: size, time: t, wind: wind)
                        continue
                    }
                    let bend = wind * sin(phase)
                    let x = size.width * leaf.x + bend
                    let y = size.height * leaf.y + 0.6 * cos(phase * 1.8)
                    let rect = CGRect(x: x - 2, y: y - 1, width: 4, height: 2 + sin(phase * 3))
                    context.fill(Path(ellipseIn: rect), with: .color(leaf.color.opacity(0.65)))
                }
                // Airborne seeds in daylight, faint fireflies in the evening.
                for index in 0..<14 {
                    let seed = Double(index)
                    let depth = 0.4 + (seed * 0.37).truncatingRemainder(dividingBy: 0.6)
                    let cycle = (seed * 0.71 + t * depth * 0.035).truncatingRemainder(dividingBy: 1)
                    let x = size.width * cycle
                    let y = size.height * (0.68 + 0.12 * sin(seed * 11 + t * 0.33)) + 5 * sin(t + seed)
                    let pulse = pow(0.5 + 0.5 * sin(seed * 9 + t * 1.6), 3)
                    let mote = CGRect(x: x, y: y, width: depth * 2.5, height: depth * 2.5)
                    let color = daylight ? Color.white : Color.yellow.mix(with: .white, by: 0.62)
                    context.fill(Path(ellipseIn: mote), with: .color(color.opacity(0.8 * pulse)))
                }
                var grass = Path()
                for i in 0..<100 {
                    let x = Double(i) * size.width / 100
                    let y = size.height * (0.9 + 0.045 * sin(Double(i) * 7.1))
                    let bend = wind * sin(2 * t - x / 23)
                    grass.move(to: CGPoint(x: x, y: y))
                    grass.addQuadCurve(to: CGPoint(x: x + bend, y: y - 8 - 4 * cos(x)),
                                       control: CGPoint(x: x, y: y - 5))
                }
                context.stroke(grass, with: .color(.yellow.opacity(daylight ? 0.20 : 0.08)), lineWidth: 0.6)
                if gust > 0.01 {
                    context.fill(Path(CGRect(origin: .zero, size: size)),
                                 with: .radialGradient(Gradient(colors: [.orange.opacity((daylight ? 0.22 : 0.09) * gust), .clear]),
                                                       center: CGPoint(x: size.width * 0.24, y: 0),
                                                       startRadius: 0, endRadius: size.width * 0.8))
                }
            }
        }
        .task(id: stage) { leaves = foliage() }
    }
}

// Each segment inherits its parent's orientation. Forks bend progressively
// more than the woody base and leaves turn edge-on as they twist.
extension MeadowBreeze {
    private func drawBranch(_ context: inout GraphicsContext, leaf: Leaf,
                            size: CGSize, time: Double, wind: Double) {
        let seed = leaf.x * 217 + leaf.y * 631
        let wave = time * 1.7 - leaf.x * 10 + leaf.y * 3
        let span = min(6, size.height * 0.013) * (1 + 0.25 * cos(seed))
        let z = SIMD3<Double>(0, 0, 1)
        let x = SIMD3<Double>(1, 0, 0)
        let base = SIMD3<Double>(leaf.x * size.width, leaf.y * size.height + span, 0)
        let lean = sin(seed) * 0.8 + wind * 0.075 * sin(wave)
        let root = simd_quatd(angle: lean, axis: z)
        let fork = base + root.act(SIMD3(0, -span, 0))
        var wood = Path()
        wood.move(to: CGPoint(x: base.x, y: base.y))
        wood.addLine(to: CGPoint(x: fork.x, y: fork.y))
        for side in [-1.0, 1.0] {
            let bend = side * 0.63 + wind * 0.12 * sin(wave - 0.35 + side * 0.2)
            let limb = root * simd_quatd(angle: bend, axis: z)
            let joint = fork + limb.act(SIMD3(0, -span * 0.8, 0))
            let twist = sin(seed + side + time * 2.4) * 0.9
            let tip = limb * simd_quatd(angle: twist, axis: x)
                * simd_quatd(angle: 0.2 * wind * sin(wave - 0.6), axis: z)
            let end = joint + tip.act(SIMD3(0, -span * 0.7, 0))
            wood.move(to: CGPoint(x: fork.x, y: fork.y))
            wood.addLine(to: CGPoint(x: joint.x, y: joint.y))
            wood.addLine(to: CGPoint(x: end.x, y: end.y))
            for point in [joint, end] {
                var blade = context
                blade.translateBy(x: point.x, y: point.y)
                blade.rotate(by: .radians(lean + bend))
                let radius = span * 0.48
                let width = radius * (0.8 + 0.6 * cos(twist))
                let shape = CGRect(x: -width / 2, y: -radius, width: width, height: radius * 2)
                blade.fill(Path(ellipseIn: shape), with: .color(leaf.color.opacity(0.87)))
            }
        }
        context.stroke(wood, with: .color(leaf.color.opacity(0.8)), lineWidth: 0.6)
    }
}
