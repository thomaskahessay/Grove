import SwiftUI
import SwiftData

struct AddExerciseView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var users: [User]
    @Query private var existingExercises: [Exercise]

    /// Called with the newly created exercise just before the sheet dismisses.
    var onCreated: ((Exercise) -> Void)?

    @State private var name: String
    @State private var muscles: MuscleProfile
    /// Until the user picks muscles themselves, they follow the name being typed.
    @State private var hasPickedMuscles = false
    private let fallbackMuscles: MuscleProfile
    @State private var muscleSubgroup = ""
    @State private var isBodyweight = false
    @State private var isCompound = false

    init(
        prefillName: String = "",
        initialMuscleGroup: MuscleGroup = .chest,
        onCreated: ((Exercise) -> Void)? = nil
    ) {
        _name = State(initialValue: prefillName)
        fallbackMuscles = MuscleProfile(group: initialMuscleGroup)
        _muscles = State(initialValue: MuscleProfile.guess(from: prefillName) ?? MuscleProfile(group: initialMuscleGroup))
        self.onCreated = onCreated
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespaces)
    }

    private var isDuplicate: Bool {
        existingExercises.contains { $0.name.caseInsensitiveCompare(trimmedName) == .orderedSame }
    }

    private var isValid: Bool {
        !trimmedName.isEmpty && !isDuplicate
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Exercise name", text: $name)
                        .onChange(of: name) { _, new in
                            if !hasPickedMuscles { muscles = MuscleProfile.guess(from: new) ?? fallbackMuscles }
                        }

                    Toggle("Bodyweight exercise", isOn: $isBodyweight)

                    Toggle("Compound lift", isOn: $isCompound)
                } header: {
                    Text("Exercise Details")
                } footer: {
                    if isDuplicate {
                        Text("An exercise named \"\(trimmedName)\" already exists.")
                            .foregroundStyle(Color.groveMutedRust)
                    } else {
                        Text("Bodyweight exercises track reps only by default, with options for weighted or assisted variants. Compound lifts are placed first when Grove builds a workout.")
                    }
                }

                MusclePickerSection(muscles: Binding(get: { muscles }, set: { new in
                    // The picker can write its current value back; only a change is a choice.
                    guard new != muscles else { return }
                    hasPickedMuscles = true
                    muscles = new
                }))

                // Leg and forearm exercises already say which muscle they're for.
                if muscles.main != nil, muscles.requiredSubgroup == nil {
                    Section {
                        TextField("Area (optional)", text: $muscleSubgroup)
                    } footer: {
                        Text("For example Upper Chest, Long Head or Obliques.")
                    }
                }
            }
            .navigationTitle("Add Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        addExercise()
                    }
                    .fontWeight(.semibold)
                    .disabled(!isValid)
                }
            }
        }
    }

    private func addExercise() {
        let subgroup = muscleSubgroup.trimmingCharacters(in: .whitespaces)
        let exercise = Exercise(
            name: trimmedName,
            muscleGroup: muscles.muscleGroup,
            muscleSubgroup: muscles.requiredSubgroup ?? (subgroup.isEmpty || muscles.main == nil ? nil : subgroup),
            isBuiltIn: false,
            isCompound: isCompound,
            sortPriority: isCompound ? 30 : 60,
            isBodyweight: isBodyweight
        )
        exercise.secondaryMuscles = muscles.storedHelpers
        exercise.createdBy = users.first
        modelContext.insert(exercise)
        onCreated?(exercise)
        dismiss()
    }
}

#Preview {
    AddExerciseView()
        .modelContainer(for: [Exercise.self, User.self])
}
