import SwiftUI
import UniformTypeIdentifiers

/// Exercises in the user's order. Long-press a row and drag it to move it; the other rows make room as it passes.
/// VoiceOver users get "Move up" / "Move down" actions on each row instead.
struct ReorderableExerciseList: View {
    @Binding var exercises: [Exercise]
    var dividerInset: CGFloat = 56

    @State private var draggingID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(exercises.enumerated()), id: \.element.id) { index, exercise in
                SelectedExerciseRow(
                    exercise: exercise,
                    index: index + 1,
                    onRemove: {
                        withAnimation {
                            exercises.removeAll { $0.id == exercise.id }
                        }
                    },
                    onMoveUp: index > 0 ? {
                        withAnimation { exercises.swapAt(index, index - 1) }
                    } : nil,
                    onMoveDown: index < exercises.count - 1 ? {
                        withAnimation { exercises.swapAt(index, index + 1) }
                    } : nil
                )
                // Gives the lifted drag preview a solid background instead of a see-through row.
                .background(Color.grovePanel)
                .contentShape(.dragPreview, RoundedRectangle(cornerRadius: 12))
                .onDrag {
                    draggingID = exercise.id
                    return NSItemProvider(object: exercise.id.uuidString as NSString)
                }
                .onDrop(of: [.text], delegate: SelectedExerciseDropDelegate(
                    targetID: exercise.id,
                    exercises: $exercises,
                    draggingID: $draggingID
                ))

                if index < exercises.count - 1 {
                    Divider()
                        .padding(.leading, dividerInset)
                }
            }
        }
        .background(Color.grovePanel)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .sensoryFeedback(.selection, trigger: exercises.map(\.id))
    }
}

/// Moves the dragged exercise into the hovered row's slot as soon as the drag enters it.
private struct SelectedExerciseDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var exercises: [Exercise]
    @Binding var draggingID: UUID?

    func dropEntered(info: DropInfo) {
        guard let draggingID, draggingID != targetID,
              let from = exercises.firstIndex(where: { $0.id == draggingID }),
              let to = exercises.firstIndex(where: { $0.id == targetID }) else { return }
        withAnimation(.snappy) {
            exercises.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingID = nil
        return true
    }
}
