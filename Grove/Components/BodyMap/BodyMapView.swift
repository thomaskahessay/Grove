import SwiftUI

/// A body, front and back. Each muscle greens up from bare soil to
/// full leaf as it's trained.
struct BodyMapView: View {
    let coverage: MuscleCoverage
    @Binding var selection: BodyRegion?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            let scale = geo.size.width / BodyFigure.size.width
            Canvas { context, _ in
                context.scaleBy(x: scale, y: scale)
                let painter = BodyFigurePainter(coverage: coverage, selection: selection,
                                                palette: .init(dark: colorScheme == .dark))
                for side in BodyFigure.Side.allCases {
                    painter.draw(side, in: context)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { location in
                let point = CGPoint(x: location.x / scale, y: location.y / scale)
                let tapped = BodyFigure.region(at: point)
                withAnimation(.snappy) { selection = tapped == selection ? nil : tapped }
            }
        }
        .aspectRatio(BodyFigure.size.width / BodyFigure.size.height, contentMode: .fit)
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Body map")
        .accessibilityChildren {
            ForEach(BodyRegion.allCases) { region in
                Button("\(region.rawValue), \(coverage[region].sets.setsLabel)") { selection = region }
                    .accessibilityAddTraits(selection == region ? .isSelected : [])
            }
        }
    }
}

/// The figure's shapes, in a 320 × 201 space holding both figures. Drawing and tapping share them.
///
/// Each shape is a smooth curve through a few points on the figure's right half, mirrored
/// around `centerX`. To reshape a muscle, move its points.
enum BodyFigure {
    enum Side: CaseIterable {
        case front, back

        var originX: CGFloat { self == .front ? 0 : 160 }
        var muscles: [BodyRegion: [Path]] { self == .front ? BodyFigure.frontMuscles : BodyFigure.backMuscles }
    }

    private typealias Points = [(CGFloat, CGFloat)]

    static let size = CGSize(width: 320, height: 201)
    static let centerX: CGFloat = 80

    /// Neck to feet, like a dress form: no head, so the muscles are the focus.
    static let body: Path = {
        let left = bodyPoints.dropFirst().dropLast().reversed().map { (centerX * 2 - $0.0, $0.1) }
        return curve(bodyPoints + left)
    }()

    private static let frontMuscles = mirrored(frontPoints)
    private static let backMuscles = mirrored(backPoints)

    /// The muscle under a tap, or the closest one within a finger's reach.
    static func region(at point: CGPoint) -> BodyRegion? {
        let side: Side = point.x < size.width / 2 ? .front : .back
        let local = CGPoint(x: point.x - side.originX, y: point.y)
        // allCases keeps the order stable where two muscles are equally close.
        let candidates = BodyRegion.allCases.flatMap { region in
            (side.muscles[region] ?? []).map { (region: region, path: $0) }
        }
        if let hit = candidates.first(where: { $0.path.contains(local) }) { return hit.region }
        let nearest = candidates
            .map { (region: $0.region, distance: distance(from: local, to: $0.path.boundingRect)) }
            .min { $0.distance < $1.distance }
        guard let nearest, nearest.distance < 10 else { return nil }
        return nearest.region
    }

    private static func distance(from p: CGPoint, to r: CGRect) -> CGFloat {
        hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
    }

    private static func mirrored(_ shapes: [BodyRegion: [Points]]) -> [BodyRegion: [Path]] {
        shapes.mapValues { patches in
            patches.flatMap { points in [curve(points), curve(points.map { (centerX * 2 - $0.0, $0.1) })] }
        }
    }

    /// A closed Catmull-Rom curve through the points.
    private static func curve(_ points: Points) -> Path {
        let p = points.map { CGPoint(x: $0.0, y: $0.1) }
        let n = p.count
        var path = Path()
        path.move(to: p[0])
        for i in 0..<n {
            let before = p[(i + n - 1) % n], from = p[i], to = p[(i + 1) % n], after = p[(i + 2) % n]
            path.addCurve(
                to: to,
                control1: CGPoint(x: from.x + (to.x - before.x) / 6, y: from.y + (to.y - before.y) / 6),
                control2: CGPoint(x: to.x - (after.x - from.x) / 6, y: to.y - (after.y - from.y) / 6)
            )
        }
        path.closeSubpath()
        return path
    }

    // MARK: - Points

    /// Right half of the outline: neck, arm, side, leg, back up to the crotch.
    private static let bodyPoints: Points = [
        (80, 4), (86, 6), (88.5, 13), (98, 18.5), (110, 22), (119, 31), (122.5, 46), (128, 60),
        (133.5, 75), (137, 90), (142, 99), (141.5, 109), (135, 112), (130, 105), (127.5, 92), (119, 77),
        (112, 62), (107.5, 50), (105, 62), (101.5, 75), (103.5, 89), (108.5, 103), (109.5, 120), (106, 139),
        (108.5, 155), (105, 172), (102.5, 183), (107, 189), (106, 195), (97, 197), (89, 195), (88, 186),
        (90, 172), (88, 156), (90, 140), (86, 123), (82, 110), (80, 107)
    ]

    private static let frontPoints: [BodyRegion: [Points]] = [
        .shoulders: [
            [(104, 23), (112, 24), (118, 32), (120, 45), (115, 47), (110, 38), (106, 30)]
        ],
        .chest: [
            [(82, 27), (92, 24), (102, 26), (108, 37), (104, 46), (93, 50), (82, 46)]
        ],
        .biceps: [
            [(112, 49), (119, 49), (124, 60), (124, 68), (117, 65), (112, 57)]
        ],
        .forearms: [
            [(118.5, 70), (126.5, 70), (132, 80), (134.5, 91), (129.5, 91), (122.5, 80)]
        ],
        .core: [
            [(82, 52), (91, 53), (91, 61), (82, 61)],
            [(82, 64), (91, 64), (91, 72), (82, 72)],
            [(82, 75), (91, 75), (90, 87), (82, 95)],
            [(95, 53), (103, 49), (103, 61), (99, 74), (101, 85), (95, 88), (94, 71)]
        ],
        .quads: [
            [(95, 96), (103, 98), (107, 111), (107, 125), (103, 136), (98, 129), (95, 113)],
            [(85, 109), (91, 100), (93, 115), (96, 129), (95, 137), (90, 129)]
        ],
        .calves: [
            [(99, 144), (104.5, 146), (106.5, 156), (102, 172), (98.5, 159)],
            [(91.5, 147), (95.5, 145), (95, 159), (92.5, 169), (90, 156)]
        ]
    ]

    private static let backPoints: [BodyRegion: [Points]] = [
        .back: [
            [(81.5, 12), (87, 14), (99, 22), (94, 35), (81.5, 56)],
            [(96, 37), (106, 42), (104, 60), (99, 73), (90, 80), (81.5, 86), (81.5, 63), (88, 52)]
        ],
        .shoulders: [
            [(104, 23), (112, 24), (118, 32), (120, 45), (115, 47), (109, 39), (100, 33)]
        ],
        .triceps: [
            [(112, 49), (119, 49), (124, 60), (124, 68), (117, 65), (112, 57)]
        ],
        .forearms: [
            [(118.5, 70), (126.5, 70), (132, 80), (134.5, 91), (129.5, 91), (122.5, 80)]
        ],
        .glutes: [
            [(82, 92), (91, 88), (101, 91), (107, 101), (103, 111), (91, 113), (82, 108)]
        ],
        .hamstrings: [
            [(86, 115), (94.5, 117), (96, 129), (95, 140), (92, 137), (88.5, 126)],
            [(98, 117), (106.5, 113), (107, 124), (104, 138), (99, 140), (98.5, 129)]
        ],
        .calves: [
            [(91.5, 144), (97, 145), (97.5, 159), (94, 170), (90, 156)],
            [(99.5, 145), (104.5, 145), (107, 156), (103, 169), (99.8, 160)]
        ]
    ]
}

/// Colours for the figure, tuned separately for light and dark.
struct BodyMapPalette {
    let body: Color, shade: Color, soil: Color
    private let greens: [Color]

    init(dark: Bool) {
        body = Color(hex: dark ? "4A4139" : "EDE3D2")
        shade = Color(hex: dark ? "3B332C" : "E2D6C2")
        soil = Color(hex: dark ? "6B5D4E" : "D9CBB3")
        // Growth gets darker on cream and brighter on charcoal, so more always stands out more.
        greens = (dark ? ["66785A", "87A878", "B4D69F"] : ["C3D6B0", "98BA87", "5F8A53"]).map { Color(hex: $0) }
    }

    func fill(_ growth: MuscleCoverage.Growth) -> Color {
        growth == .soil ? soil : greens[growth.rawValue - 1]
    }
}

private struct BodyFigurePainter {
    let coverage: MuscleCoverage
    let selection: BodyRegion?
    let palette: BodyMapPalette

    func draw(_ side: BodyFigure.Side, in base: GraphicsContext) {
        var g = base
        g.translateBy(x: side.originX, y: 0)
        fillShaded(BodyFigure.body, in: g)
        for (region, patches) in side.muscles {
            let fill = GraphicsContext.Shading.color(palette.fill(coverage.growth(region)))
            for patch in patches {
                g.fill(patch, with: fill)
                if region == selection {
                    g.stroke(patch, with: .color(.groveTerracotta), style: .init(lineWidth: 2, lineJoin: .round))
                }
            }
        }
    }

    /// Light from the top left, like the streak plant: a soft shade along the right edges.
    private func fillShaded(_ path: Path, in g: GraphicsContext) {
        g.fill(path, with: .color(palette.shade))
        var lit = g
        lit.clip(to: path)
        lit.fill(path.offsetBy(dx: -2.6, dy: -1.2), with: .color(palette.body))
    }
}
