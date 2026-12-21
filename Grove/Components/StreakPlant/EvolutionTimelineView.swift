import SwiftUI

struct EvolutionTimelineView: View {
    @Environment(\.groveTheme) private var theme
    @Environment(\.landscapePalette) private var palette
    let currentStage: PlantStage
    let unlockedStage: PlantStage
    let selectedStage: PlantStage
    let onStageTapped: (PlantStage) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(PlantStage.allCases, id: \.rawValue) { stage in
                        stageButton(stage).id(stage.rawValue)
                    }
                }
                .padding(.horizontal)
            }
            .onChange(of: selectedStage, initial: true) { old, new in
                withAnimation(reduceMotion || old == new ? nil : .easeInOut(duration: 0.28)) {
                    reader.scrollTo(new.rawValue, anchor: .center)
                }
            }
        }
    }

    private func stageButton(_ stage: PlantStage) -> some View {
        let locked = stage > unlockedStage
        let selected = stage == selectedStage
        let current = stage == currentStage
        return Button {
            onStageTapped(stage)
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    if theme == .classic {
                        Color.groveBackground
                        StreakPlantView(streak: stage.minStreak, size: 68, showLabel: false, isAnimated: false)
                            .saturation(locked ? 0 : 1)
                            .opacity(locked ? 0.38 : 1)
                    } else if locked {
                        Color(hex: "B4BFB3")
                        GroveSpecimen(stage: stage)
                            .colorMultiply(.black)
                            .opacity(0.76)
                            .padding(9)
                    } else {
                        PaintedGarden(stage: stage, compact: false)
                    }
                }
                .frame(width: 100, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(alignment: .topTrailing) {
                    if locked || current {
                        Image(systemName: locked ? "lock.fill" : "checkmark")
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(.black.opacity(0.76), in: Circle())
                            .padding(5)
                    }
                }
                .padding(3)
                .overlay {
                    RoundedRectangle(cornerRadius: 17)
                        .strokeBorder(selected ? palette.accent : .clear, lineWidth: 2)
                }
                Text(stage.displayName)
                    .font(.caption.weight(selected ? .bold : .medium))
                    .foregroundStyle(Color.groveInk)
                Text("Day \(stage.minStreak)")
                    .font(.caption2)
                    .foregroundStyle(Color.meadowSecondary)
            }
            .multilineTextAlignment(.center)
            .frame(width: 106)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stage.displayName), day \(stage.minStreak)")
        .accessibilityValue(locked ? "Locked" : (current ? "Current stage" : "Unlocked"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
