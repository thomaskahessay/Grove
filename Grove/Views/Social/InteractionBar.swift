import SwiftUI

struct InteractionBar: View {
    let summary: InteractionSummary?
    let showSunlight: Bool
    @Binding var reaction: InteractionType?
    let onWater: () async -> Bool
    let onSeed: () -> Void
    let onSunlight: () async -> Bool

    @State private var pending: InteractionType?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            action(.water, title: "Water", sent: "Watered", icon: "drop",
                   complete: summary?.iWatered == true, perform: onWater)
            Button(action: onSeed) {
                label("Seed", icon: "leaf", complete: false)
            }
            .accessibilityHint("Send an encouraging message to grow this garden")
            if showSunlight || summary?.iSunlit == true || pending == .sunlight {
                action(.sunlight, title: "Sunlight", sent: "Sunlit", icon: "sun.max",
                       complete: summary?.iSunlit == true, perform: onSunlight)
            }
        }
        .buttonStyle(.plain)
    }

    private func action(_ kind: InteractionType, title: String, sent: String, icon: String,
                        complete: Bool, perform: @escaping () async -> Bool) -> some View {
        Button {
            guard pending == nil, !complete else { return }
            pending = kind
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Task {
                defer { pending = nil }
                if await perform() { reaction = kind }
            }
        } label: {
            if pending == kind {
                SwiftUI.ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityLabel("Sending \(title)")
            } else {
                label(complete ? sent : title, icon: icon, complete: complete)
            }
        }
        .disabled(complete || pending != nil)
    }

    private func label(_ title: String, icon: String, complete: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: complete ? icon + ".fill" : icon)
                .foregroundStyle(icon == "sun.max" ? Color.orange : Color.groveAccent)
            Text(title)
                .foregroundStyle(complete ? Color.groveNeutral : Color.groveInk)
        }
        .font(.subheadline.weight(.medium))
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }
}
