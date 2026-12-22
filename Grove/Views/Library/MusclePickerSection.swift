import SwiftUI
import SwiftData

/// Form section for choosing an exercise's main muscle and the ones that help.
struct MusclePickerSection: View {
    @Binding var muscles: MuscleProfile

    private var mainBinding: Binding<BodyRegion?> {
        Binding(get: { muscles.main }, set: { new in
            muscles.main = new
            muscles.helpers.removeAll { $0 == new }
        })
    }

    var body: some View {
        Section {
            Picker("Main muscle", selection: mainBinding) {
                ForEach(BodyRegion.allCases) { Text($0.rawValue).tag(BodyRegion?.some($0)) }
                Text("Full Body").tag(BodyRegion?.none)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(muscles.main == nil ? "Works" : "Also works")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                    ForEach(BodyRegion.allCases.filter { $0 != muscles.main }) { chip($0) }
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Muscles")
        } footer: {
            Text(muscles.main == nil
                 ? "Each set counts as half a set for every muscle you pick."
                 : "Each set counts fully for the main muscle and half for the others.")
        }
    }

    private func chip(_ region: BodyRegion) -> some View {
        let isOn = muscles.helpers.contains(region)
        return Button {
            if isOn { muscles.helpers.removeAll { $0 == region } } else { muscles.helpers.append(region) }
        } label: {
            Text(region.rawValue)
                .font(.subheadline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(isOn ? .white : Color.groveText)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(isOn ? Color.groveSage : Color.groveWarmSand.opacity(0.35), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Changes the muscles of a custom exercise. Past workouts are recounted, since nothing is stored per set.
struct EditMusclesView: View {
    let exercise: Exercise
    @State private var muscles: MuscleProfile
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    init(exercise: Exercise) {
        self.exercise = exercise
        _muscles = State(initialValue: exercise.muscles)
    }

    var body: some View {
        NavigationStack {
            Form { MusclePickerSection(muscles: $muscles) }
                .navigationTitle(exercise.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            exercise.setMuscles(muscles)
                            try? modelContext.save()
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}
