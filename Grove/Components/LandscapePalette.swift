import SwiftUI

extension User {
    var landscapeStage: PlantStage {
        isStreakWilted ? PlantStage(rawValue: wiltedAtStage) ?? .seed : .from(streak: currentStreak)
    }
}

/// Sample the painted field and foliage once per visited stage, outside the animation loop.
struct LandscapePalette {
    let sky: Color
    let foliage: Color
    let action: Color
    let accent: Color
    let panel: Color
    let mist: Color
    let canvas: Color
    let secondary: Color
    let neutral: Color
    let fill: Color
    let text: Color

    static let classic = LandscapePalette()

    private init() {
        sky = .groveWarmSand
        foliage = .groveSage
        action = .groveSage
        accent = .groveSage
        panel = .groveCardBackground
        mist = .groveCream
        canvas = .groveBackground
        secondary = .groveTerracotta
        neutral = .groveTextSecondary
        fill = .groveSage
        text = .groveText
    }

    static let pasture = LandscapePalette(stage: .tree)
    @MainActor private static var cache: [PlantStage: LandscapePalette] = [:]

    @MainActor static func meadow(_ stage: PlantStage) -> LandscapePalette {
        if stage == .tree { return pasture }
        if let palette = cache[stage] { return palette }
        let palette = LandscapePalette(stage: stage)
        cache[stage] = palette
        return palette
    }

    private init(stage: PlantStage) {
        let sample = Self.sample(stage)
        let skyColor = sample?.sky ?? .systemGray5
        let leaf = sample?.leaf ?? UIColor(Color.groveSage)
        sky = Color(uiColor: skyColor)
        foliage = Color(uiColor: leaf)
        // Bound the brightness of text and buttons independently of photo exposure.
        var hue: CGFloat = 0
        leaf.getHue(&hue, saturation: nil, brightness: nil, alpha: nil)
        // Keep yellow-green grasses within the evergreen range for controls.
        hue = min(0.44, max(0.36, hue * 0.35 + 0.30))
        let ink = UIColor(hue: hue, saturation: 0.71, brightness: 0.32, alpha: 1)
        let glow = UIColor(hue: hue, saturation: 0.28, brightness: 0.95, alpha: 1)
        action = Color(uiColor: ink)
        accent = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? glow : ink })
        let frost = Color(uiColor: glow).mix(with: .white, by: 0.76)
        mist = frost
        let light = UIColor(frost)
        let dark = UIColor(Color(uiColor: leaf).mix(with: .black, by: 0.73))
        func adaptive(_ day: UIColor, _ night: UIColor) -> Color {
            Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? night : day })
        }
        // Use the field for primary actions and the sky for the second chart series.
        // Filled controls carry white labels in both appearances.
        var skyHue: CGFloat = 0
        skyColor.getHue(&skyHue, saturation: nil, brightness: nil, alpha: nil)
        func tone(_ h: CGFloat, _ saturation: CGFloat, _ brightness: CGFloat) -> UIColor {
            UIColor(hue: h, saturation: saturation, brightness: brightness, alpha: 1)
        }
        canvas = adaptive(light, tone(hue, 0.18, 0.10))
        text = adaptive(tone(hue, 0.20, 0.13), tone(skyHue, 0.025, 0.98))
        secondary = adaptive(tone(hue, 0.53, 0.39), tone(min(0.60, max(0.55, skyHue)), 0.29, 0.98))
        neutral = adaptive(tone(hue, 0.22, 0.34), tone(skyHue, 0.13, 0.84))
        fill = adaptive(tone(hue, 0.55, 0.36), tone(hue, 0.52, 0.43))
        panel = Color(uiColor: UIColor { traits in
            let night = traits.userInterfaceStyle == .dark
            let solid = traits.accessibilityContrast == .high
            if solid { return night ? dark : light }
            return (night ? skyColor : light).withAlphaComponent(night ? 0.14 : 0.46)
        })
    }

    private static func sample(_ stage: PlantStage) -> (sky: UIColor, leaf: UIColor)? {
        let width = 48, height = 32
        guard let image = UIImage(named: PaintedField.asset)?.cgImage,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        if let plant = stage.painting.cgImage {
            context.draw(plant, in: CGRect(x: 10, y: 5, width: 28, height: 23))
        }
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        var sky = SIMD3<Double>.zero, leaf = SIMD3<Double>.zero
        var total = 0.0
        for i in 0..<(width * height) {
            let p = pixels.advanced(by: i * 4)
            let rgb = SIMD3(Double(p[0]), Double(p[1]), Double(p[2])) / 255
            if i < width * 2 { sky += rgb }
            // Prefer green foliage over clouds, bark and soil.
            let green = max(0, rgb.y - max(rgb.x, rgb.z))
            let weight = green * green
            leaf += rgb * weight
            total += weight
        }
        func color(_ rgb: SIMD3<Double>) -> UIColor {
            UIColor(red: rgb.x, green: rgb.y, blue: rgb.z, alpha: 1)
        }
        return (color(sky / Double(width * 2)), total > 0 ? color(leaf / total) : UIColor(Color.groveSage))
    }
}

extension EnvironmentValues {
    @Entry var landscapePalette = LandscapePalette.classic
}
