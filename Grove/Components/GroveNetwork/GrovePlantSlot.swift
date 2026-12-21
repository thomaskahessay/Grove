import SwiftUI

/// How recently someone trained, shown on their plant in the grove strip.
enum GroveActivity {
    case today   // bloom: trained today
    case recent  // trained in the last few days
    case quiet   // nothing for 4+ days (or nothing loaded): drooping and faded

    static func from(lastWorkout: Date?, now: Date = Date()) -> GroveActivity {
        guard let lastWorkout else { return .quiet }
        let calendar = Calendar.current
        if calendar.isDateInToday(lastWorkout) { return .today }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: lastWorkout), to: calendar.startOfDay(for: now)).day ?? 99
        return days >= 4 ? .quiet : .recent
    }
}

struct GrovePlantSlot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    let streak: Int
    let isWilted: Bool
    let wiltedAtStage: PlantStage
    var style: PlantStyle = .default
    let plantSize: CGFloat
    let label: String
    /// This week's workouts against their goal, as dots under the name.
    var week: GroveWeekProgress?
    let isUser: Bool
    var activity: GroveActivity = .recent
    let onTap: () -> Void

    /// Where the plant's base sits in its frame (the renderer's ground line).
    static let baseFraction: CGFloat = 0.86

    @Environment(\.groveTheme) private var theme

    var body: some View {
        // The slot's frame is just the plant, so the layout can stand its base on the
        // strip's ground line; the name hangs below in the soil.
        let stage = isWilted ? wiltedAtStage : PlantStage.from(streak: streak)
        let height = plantSize * (0.42 + Double(stage.rawValue) * 0.046)
        Group {
            if theme == .classic {
                StreakPlantView(streak: streak, isWilted: isWilted, wiltedAtStage: wiltedAtStage,
                                style: style, size: plantSize, showLabel: false, showsGround: false,
                                trainedToday: activity == .today, isAnimated: !reduceMotion)
            } else {
                ZStack(alignment: .bottom) {
                    Ellipse()
                        .fill(.black.opacity(0.32))
                        .frame(width: height * 0.7, height: 7)
                        .blur(radius: 3)
                    GroveSpecimen(stage: stage)
                        .frame(width: plantSize, height: height)
                        .scaleEffect(x: style.seed.isMultiple(of: 2) ? 1 : -1, y: 1)
                        .saturation(isWilted ? 0.1 : 1)
                        .brightness(scheme == .dark ? -0.16 : 0)
                        .shadow(color: activity == .today ? .yellow.opacity(0.65) : .clear, radius: 6)
                }
                .frame(width: plantSize, height: plantSize, alignment: .bottom)
                .offset(y: -plantSize * (1 - Self.baseFraction))
            }
        }
        // Quiet plants fade (the plant's own art handles wilting).
        .saturation(activity == .quiet ? 0.35 : 1)
        .opacity(activity == .quiet ? 0.85 : 1)
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
    }

    private var accessibilityText: String {
        var text = label
        if activity == .today { text += ", trained today" } else if activity == .quiet { text += ", quiet lately" }
        if let week {
            let days = week.trained == 1 ? "1 workout" : "\(week.trained) workouts"
            text += ", \(days) this week"
            if let target = week.target {
                text += " of \(target)"
                if week.trained > target { text += ", \(week.trained - target) extra" }
            }
        }
        return text
    }
}
