import SwiftUI

enum GroveTheme: String, CaseIterable {
    case classic = "Classic"
    case meadow = "Meadow"

    static let storageKey = "groveTheme"

    @MainActor func palette(for stage: PlantStage) -> LandscapePalette {
        self == .classic ? .classic : .meadow(stage)
    }

    var heroText: Color { self == .classic ? .groveText : .white }
    var heroShadow: Color { self == .classic ? .clear : .black }
}

// Bridge the SwiftUI preference to adaptive UIColors, including controls and
// presented sheets. Switching designs doesn't recreate the navigation stack.
private struct ThemeKey: UITraitDefinition, UITraitBridgedEnvironmentKey {
    // UIKit may resolve a sheet's colours before it receives the SwiftUI trait.
    // Distinguish that missing value from an explicit Classic selection.
    static let defaultValue: GroveTheme? = nil
    static let affectsColorAppearance = true
    static func read(from traits: UITraitCollection) -> GroveTheme? { traits[Self.self] }
    static func write(to traits: inout any UIMutableTraits, value: GroveTheme?) {
        traits[Self.self] = value
    }
}

// Keep SwiftUI's selection independent of UIKit's presentation traits.
// A new sheet can supply the default trait even when its presenter uses Meadow.
private struct ThemeSelectionKey: EnvironmentKey {
    static let defaultValue = GroveTheme.classic
}

extension EnvironmentValues {
    var groveTheme: GroveTheme {
        get { self[ThemeSelectionKey.self] }
        set {
            self[ThemeSelectionKey.self] = newValue
            self[ThemeKey.self] = newValue
        }
    }
}

extension Color {
    static func themed(_ role: KeyPath<LandscapePalette, Color>) -> Color {
        let classic = UIColor(LandscapePalette.classic[keyPath: role])
        let meadow = UIColor(LandscapePalette.pasture[keyPath: role])
        return Color(uiColor: UIColor { traits in
            let theme = traits[ThemeKey.self]
                ?? UserDefaults.standard.string(forKey: GroveTheme.storageKey).flatMap(GroveTheme.init(rawValue:))
            let color = theme == .meadow ? meadow : classic
            return color.resolvedColor(with: traits)
        })
    }
}

/// The painted hero is part of the scroll background. Classic draws its
/// illustration inline so small stages don't reserve an entire landscape.
struct PlantHero: View {
    @Environment(\.groveTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let stage: PlantStage
    let style: PlantStyle
    let wilted: Bool
    var locked = false
    var size: CGFloat = 174
    var meadowInset: CGFloat = 12

    var body: some View {
        if theme == .classic {
            StreakPlantView(streak: stage.minStreak, isWilted: wilted, wiltedAtStage: stage,
                            style: style, size: size, showLabel: false,
                            isAnimated: !reduceMotion && !locked)
                .frame(height: size * (stage == .seed ? 0.52 : stage <= .seedling ? 0.77 : 1), alignment: .bottom)
                .clipped()
                .saturation(locked ? 0 : 1)
                .opacity(locked ? 0.38 : 1)
                .id(stage)
                .padding(.top, 8)
        } else {
            Color.clear.aspectRatio(MeadowScene.heroRatio, contentMode: .fit)
                .padding(.bottom, -meadowInset)
        }
    }
}
