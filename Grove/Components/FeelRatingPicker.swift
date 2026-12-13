import SwiftUI

/// Labels for the 1–5 workout feel rating stored in `Workout.feelRating`.
enum FeelRating {
    static let range = 1...5

    static func label(for rating: Int) -> String {
        switch rating {
        case 1: "Rough"
        case 2: "Meh"
        case 3: "Solid"
        case 4: "Strong"
        case 5: "Crushed it"
        default: ""
        }
    }
}

/// Optional five-leaf rating for how a workout felt.
/// Tapping the selected leaf again clears the rating.
struct FeelRatingPicker: View {
    @Binding var rating: Int?
    var leafSize: CGFloat = 30

    @State private var bounceCount = 0

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 14) {
                ForEach(FeelRating.range, id: \.self) { value in
                    leafButton(value)
                }
            }

            Text(rating.map(FeelRating.label(for:)) ?? "Tap a leaf to rate")
                .font(.subheadline)
                .fontWeight(rating == nil ? .regular : .semibold)
                .foregroundStyle(rating == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color.groveAccent))
                .contentTransition(.opacity)
                .animation(.easeInOut(duration: 0.2), value: rating)
        }
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: rating)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("How it felt")
        .accessibilityValue(rating.map { "\($0) of 5, \(FeelRating.label(for: $0))" } ?? "Not rated")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: rating = min((rating ?? 0) + 1, FeelRating.range.upperBound)
            case .decrement: rating = (rating ?? 1) > 1 ? (rating ?? 1) - 1 : nil
            @unknown default: break
            }
        }
    }

    private func leafButton(_ value: Int) -> some View {
        let filled = value <= (rating ?? 0)
        return Button {
            withAnimation(.spring(duration: 0.3)) {
                rating = (rating == value) ? nil : value
            }
            bounceCount += 1
        } label: {
            Image(systemName: filled ? "leaf.fill" : "leaf")
                .font(.system(size: leafSize))
                .foregroundStyle(filled ? Color.groveAccent : Color.groveAccent.opacity(0.35))
                .symbolEffect(.bounce, value: value == rating ? bounceCount : 0)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    @Previewable @State var rating: Int? = 3
    FeelRatingPicker(rating: $rating)
        .padding()
        .background { GroveBackdrop() }
}
