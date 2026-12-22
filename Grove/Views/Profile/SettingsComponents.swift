import SwiftUI

extension Color {
    static func groveAdaptive(light: String, dark: String) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
    }
}

// MARK: - Row label

/// A setting's title beside a small tinted icon, with an optional line below it.
struct SettingsLabel: View {
    enum Tint {
        case sage, clay, sand

        var fill: Color {
            switch self {
            case .sage: .groveAdaptive(light: "D3E0CB", dark: "3B4A36")
            case .clay: .groveAdaptive(light: "F0D5C9", dark: "543A30")
            case .sand: .groveAdaptive(light: "EBE0CC", dark: "4A4235")
            }
        }

        var symbol: Color {
            switch self {
            case .sage: .groveAdaptive(light: "4A6B3D", dark: "B9D3AD")
            case .clay: .groveAdaptive(light: "8F4A31", dark: "EBB49E")
            case .sand: .groveAdaptive(light: "6E5A36", dark: "E0CDA6")
            }
        }
    }

    let title: String
    var detail: String?
    let icon: String
    let tint: Tint

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint.symbol)
                .frame(width: 32, height: 32)
                .background(tint.fill, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(Color.groveText)
                if let detail {
                    Text(detail)
                        .accessibilityLabel(detail.replacingOccurrences(of: "\n", with: ", "))
                        .font(.caption)
                        .foregroundStyle(Color.groveTextSecondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Scenery

/// A gentle rise of ground, higher on the right.
struct SettingsHill: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.55))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.12),
            control1: CGPoint(x: rect.width * 0.35, y: rect.minY + rect.height * 0.1),
            control2: CGPoint(x: rect.width * 0.7, y: rect.minY - rect.height * 0.05)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Sky, hill and the person's own plant. The plant dozes under a moon while it's resting.
struct SettingsGardenScene: View {
    let user: User

    private static let hillHeight: CGFloat = 40

    private var stage: PlantStage {
        user.isStreakWilted
            ? (PlantStage(rawValue: user.wiltedAtStage) ?? .seed)
            : PlantStage.from(streak: user.currentStreak)
    }

    /// Early plants only fill the bottom of their canvas, so they're drawn larger.
    private var plantSize: CGFloat {
        switch stage {
        case .seed, .sprout, .seedling: 250
        case .youngPlant, .bush, .floweringBush: 160
        default: 136
        }
    }

    private var sky: Color {
        user.streakPaused
            ? .groveAdaptive(light: "E6DDD0", dark: "26262B")
            : .groveAdaptive(light: "DDE8D6", dark: "283028")
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            sky

            SettingsHill()
                .fill(Color.groveAdaptive(light: "A3BE96", dark: "465A3F"))
                .frame(height: Self.hillHeight)

            // The renderer's ground line sits at 86% of its canvas.
            StreakPlantView(
                streak: user.currentStreak,
                isWilted: user.isStreakWilted,
                wiltedAtStage: stage,
                style: user.plantStyle,
                size: plantSize,
                showLabel: false,
                showsGround: false,
                isAnimated: false
            )
            .offset(y: plantSize * 0.14 - Self.hillHeight * 0.7)
            .frame(width: 110, height: 1, alignment: .bottom)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 6)
        }
        .overlay(alignment: .topTrailing) {
            if user.streakPaused {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.groveAdaptive(light: "8A7550", dark: "E0CDA6"))
                    .padding(12)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Theme tile

/// A tiny landscape showing what a theme looks like.
struct ThemeTile: View {
    let mode: AppearanceMode
    let isSelected: Bool

    private var title: String {
        switch mode {
        case .system: "Auto"
        case .light: "Day"
        case .dark: "Night"
        }
    }

    private var spokenTitle: String {
        switch mode {
        case .system: "Auto, matches your phone"
        case .light: "Day, always light"
        case .dark: "Night, always dark"
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            scene
                .frame(height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(isSelected ? Color.groveAdaptive(light: "5F8550", dark: "A9CB9A") : .clear, lineWidth: 3)
                }
            HStack(spacing: 4) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.bold))
                }
                Text(title)
                    .font(.subheadline)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundStyle(isSelected ? Color.groveText : Color.groveTextSecondary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenTitle)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var scene: some View {
        HStack(spacing: 0) {
            if mode != .dark { half(night: false) }
            if mode != .light { half(night: true) }
        }
        .overlay(alignment: .bottom) {
            SettingsHill()
                .fill(Color(hex: mode == .dark ? "56724B" : "87A878"))
                .frame(height: 24)
        }
    }

    private func half(night: Bool) -> some View {
        Color(hex: night ? "34302E" : "F6E7CB")
            .overlay {
                Image(systemName: night ? "moon.fill" : "sun.max.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(Color(hex: night ? "E9DEC9" : "DD9F55"))
                    .offset(y: -10)
            }
    }
}
