import SwiftUI

/// Pixel bounds of the individual paintings, with transparent margins trimmed.
/// The two sheets keep the later, more intricate canopies at higher resolution.
extension PlantStage {
    private var paintingBounds: CGRect {
        switch self {
        case .seed:          CGRect(x: 106, y: 166, width: 350, height: 246)
        case .sprout:        CGRect(x: 584, y: 59, width: 347, height: 360)
        case .seedling:      CGRect(x: 1116, y: 65, width: 314, height: 346)
        case .youngPlant:    CGRect(x: 94, y: 533, width: 356, height: 425)
        case .bush:          CGRect(x: 539, y: 551, width: 429, height: 404)
        case .floweringBush: CGRect(x: 1047, y: 546, width: 438, height: 411)
        case .sapling:       CGRect(x: 160, y: 72, width: 315, height: 435)
        case .youngTree:     CGRect(x: 690, y: 31, width: 501, height: 491)
        case .tree:          CGRect(x: 26, y: 588, width: 568, height: 548)
        case .groveTree:     CGRect(x: 637, y: 566, width: 604, height: 577)
        }
    }

    private static let paintings: [PlantStage: UIImage] = {
        var results = [PlantStage: UIImage]()
        for stage in allCases {
            let sheet = stage < .sapling ? "MeadowSprouts" : "MeadowOaks"
            if let crop = UIImage(named: sheet)?.cgImage?.cropping(to: stage.paintingBounds) {
                results[stage] = UIImage(cgImage: crop)
            }
        }
        return results
    }()

    var painting: UIImage { Self.paintings[self] ?? UIImage() }

    /// Keep the roots on one baseline as the plant grows. Even the last
    /// canopy leaves room for sky on either side.
    func frame(in size: CGSize, compact: Bool) -> CGRect {
        let heights: [CGFloat] = [0.24, 0.36, 0.42, 0.49, 0.52, 0.55, 0.62, 0.67, 0.73, 0.78]
        let fraction = compact ? min(0.61, heights[rawValue] + 0.12) : heights[rawValue]
        let ratio = paintingBounds.width / paintingBounds.height
        let height = min(size.height * fraction, size.width * 0.78 / ratio)
        let width = height * ratio
        return CGRect(x: (size.width - width) / 2, y: size.height * (compact ? 0.81 : 0.865) - height,
                      width: width, height: height)
    }
}

struct GroveSpecimen: View {
    let stage: PlantStage

    var body: some View {
        Image(uiImage: stage.painting).resizable().scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}

/// The same field and paintings serve the hero, thumbnails, and social gardens.
/// The grass layer starts below the horizon for long scrolling surfaces.
struct PaintedField: View {
    nonisolated static let asset = "PaintedMeadow"
    static let grass = UIImage(named: asset)?.cgImage?
        .cropping(to: CGRect(x: 0, y: 770, width: 1024, height: 766))
        .map { UIImage(cgImage: $0) } ?? UIImage()

    var body: some View {
        GeometryReader { proxy in
            Image(Self.asset).resizable()
                .frame(width: proxy.size.width, height: proxy.size.height * 1.77)
        }
        .clipped()
    }
}

struct PaintedGarden: View {
    let stage: PlantStage
    var compact = true
    var locked = false

    var body: some View {
        GeometryReader { proxy in
            let rect = stage.frame(in: proxy.size, compact: compact)
            PaintedField()
            Ellipse()
                .fill(Color(red: 0.06, green: 0.20, blue: 0.09).opacity(0.46))
                .frame(width: rect.width * 0.94, height: rect.height * 0.11)
                .blur(radius: rect.height * 0.025)
                .position(x: rect.midX - rect.width * 0.19, y: rect.maxY - rect.height * 0.015)
            GroveSpecimen(stage: stage)
                .colorMultiply(locked ? Color(hex: "172B26") : .white)
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
                .id(stage)
                .transition(.opacity)
        }
        .clipped()
    }
}
