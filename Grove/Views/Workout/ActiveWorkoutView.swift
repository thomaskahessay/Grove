import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct ActiveWorkoutView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(WorkoutSessionManager.self) private var sessionManager

    @Bindable var workout: Workout

    @State private var currentExerciseIndex = 0
    @State private var showingCardView = false
    @State private var showingAddExercise = false
    @State private var replacingExerciseLog: ExerciseLog?
    @State private var exerciseNameVisible = true
    @State private var keyboardVisible = false
    @State private var dragOffset: CGFloat = 0

    /// True once the workout is deleted (discard) while SwiftUI is still tearing this view down.
    private var isWorkoutGone: Bool {
        workout.isDeleted || workout.modelContext == nil
    }

    private var exercises: [ExerciseLog] {
        // Deleted logs crash SwiftData if their attributes are read, so expose none
        guard !isWorkoutGone else { return [] }
        return workout.exercises.sorted { $0.orderIndex < $1.orderIndex }
    }

    /// Non-skipped exercises shown in full-screen swipe view
    private var activeExercises: [ExerciseLog] {
        exercises.filter { $0.status != .skipped }
    }

    private var currentExercise: ExerciseLog? {
        guard currentExerciseIndex < activeExercises.count else { return nil }
        return activeExercises[currentExerciseIndex]
    }

    private var progress: String {
        "\(currentExerciseIndex + 1)/\(activeExercises.count)"
    }

    /// Changes whenever what comes after the current rest could change
    private var remainingSetIDs: [UUID] {
        activeExercises.flatMap { log in log.sets.filter { !$0.isCompleted }.map(\.id) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.groveBackground
                    .ignoresSafeArea()

                // Discarding deletes the workout while the dismissing cover can still re-render
                // this view; reading the deleted logs' attributes then crashes SwiftData.
                if isWorkoutGone {
                    EmptyView()
                } else if showingCardView {
                    cardView
                } else {
                    fullScreenView
                }

            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("Save Workout", systemImage: "checkmark.circle") {
                            endWorkout()
                        }
                        Button("Discard Workout", systemImage: "trash", role: .destructive) {
                            discardWorkout()
                        }
                    } label: {
                        Text("End")
                            .foregroundStyle(Color.groveMutedRust)
                    }
                }

                ToolbarItem(placement: .principal) {
                    Text(isWorkoutGone ? ""
                         : !exerciseNameVisible && !showingCardView
                         ? (currentExercise?.exercise?.name ?? workout.name)
                         : workout.name)
                        .font(.headline)
                        .foregroundStyle(Color.groveText)
                        .animation(.easeInOut(duration: 0.2), value: exerciseNameVisible)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 16) {
                        Button {
                            showingCardView.toggle()
                        } label: {
                            Image(systemName: showingCardView ? "rectangle.expand.vertical" : "list.bullet")
                        }
                        .tint(Color.groveSage)

                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                sessionManager.minimizeWorkout()
                            }
                        } label: {
                            Image(systemName: "chevron.down.circle")
                        }
                        .tint(Color.groveSage)
                    }
                }
            }
            .sheet(isPresented: $showingAddExercise) {
                AddExerciseToWorkoutView(workout: workout)
            }
            .sheet(item: $replacingExerciseLog) { exerciseLog in
                ReplaceExerciseView(workout: workout, exerciseLog: exerciseLog)
            }
            .offset(y: dragOffset)
            .gesture(
                DragGesture(minimumDistance: 20)
                    .onChanged { value in
                        let dy = value.translation.height
                        let dx = value.translation.width
                        guard dy > abs(dx) else { return }
                        dragOffset = dy * 0.6
                    }
                    .onEnded { value in
                        let velocity = value.predictedEndTranslation.height
                        if value.translation.height > 80 || velocity > 300 {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
                                sessionManager.minimizeWorkout()
                            }
                            dragOffset = 0
                        } else {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) {
                                dragOffset = 0
                            }
                        }
                    }
            )
            .onAppear {
                // Resume at the first incomplete exercise, or last exercise if all done
                if let resumeIndex = activeExercises.firstIndex(where: { $0.status != .completed }) {
                    currentExerciseIndex = resumeIndex
                } else if !activeExercises.isEmpty {
                    currentExerciseIndex = activeExercises.count - 1
                }
            }
            // Keep the screen on between sets; minimizing or ending the workout restores auto-lock
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            .onChange(of: currentExerciseIndex) {
                exerciseNameVisible = true
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
            .onChange(of: remainingSetIDs) {
                sessionManager.refreshRestTimerNotification()
            }
        }
    }

    // MARK: - Full Screen View

    private var fullScreenView: some View {
        VStack(spacing: 0) {
            if activeExercises.isEmpty {
                // All exercises skipped
                Spacer()
                VStack(spacing: 16) {
                    Image(systemName: "forward.circle")
                        .font(.system(size: 48))
                        .foregroundStyle(Color.groveWarmSand)
                    Text("All exercises skipped")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 16) {
                        Button("View All") {
                            showingCardView = true
                        }
                        .buttonStyle(.secondary)
                        Button("End Workout") {
                            endWorkout()
                        }
                        .buttonStyle(.primary)
                    }
                }
                Spacer()
            } else {
                // Progress indicator
                HStack {
                    Text(progress)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        showingAddExercise = true
                    } label: {
                        // "Exercise", not "Add": this screen also has "Add Set".
                        Label("Exercise", systemImage: "plus")
                            .font(.subheadline)
                    }
                    .tint(Color.groveSage)
                    .accessibilityLabel("Add exercise")
                }
                .padding(.horizontal)
                .padding(.top, 8)

                // Exercise content with swipe (disabled when keyboard is showing)
                TabView(selection: $currentExerciseIndex) {
                    ForEach(Array(activeExercises.enumerated()), id: \.element.id) { index, exerciseLog in
                        ExerciseFullScreenCard(
                            exerciseLog: exerciseLog,
                            onStartTimer: { setID in startRestTimer(afterSetID: setID, for: exerciseLog) },
                            restTimerAfterSetID: sessionManager.restTimerSetID,
                            restTimerEndDate: sessionManager.restTimerEndDate,
                            restTimerTotalSeconds: sessionManager.restTimerTotalSeconds,
                            onAdjustTimer: { delta in sessionManager.adjustRestTimer(by: delta) },
                            onSkipTimer: { dismissRestTimer() },
                            onSkip: { skipExercise(exerciseLog) },
                            onReplace: { requestReplace(exerciseLog) },
                            onRemove: { removeExercise(exerciseLog) },
                            onNameVisibilityChanged: index == currentExerciseIndex ? { visible in
                                exerciseNameVisible = visible
                            } : nil
                        )
                        .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                // Navigation buttons (hidden when keyboard is showing)
                if !keyboardVisible {
                    navigationButtons
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: keyboardVisible)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
    }

    private var isLastExercise: Bool {
        currentExerciseIndex >= activeExercises.count - 1
    }

    private var lastExerciseCompleted: Bool {
        guard let lastExercise = activeExercises.last else { return false }
        return lastExercise.sets.allSatisfy { $0.isCompleted } && !lastExercise.sets.isEmpty
    }

    private var navigationButtons: some View {
        HStack(spacing: 20) {
            Button {
                withAnimation {
                    if currentExerciseIndex > 0 {
                        currentExerciseIndex -= 1
                    }
                }
            } label: {
                HStack {
                    Image(systemName: "chevron.left")
                    Text("Previous")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.secondary)
            .disabled(currentExerciseIndex == 0)

            if isLastExercise {
                Button {
                    endWorkout()
                } label: {
                    HStack {
                        Text("Done")
                        Image(systemName: "checkmark.circle.fill")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.primary)
                .disabled(!lastExerciseCompleted)
            } else {
                Button {
                    withAnimation {
                        currentExerciseIndex += 1
                    }
                } label: {
                    HStack {
                        Text("Next")
                        Image(systemName: "chevron.right")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.primary)
            }
        }
        .padding()
        .background(Color.groveBackground)
    }

    // MARK: - Card View

    @State private var draggingExerciseID: UUID?

    private var cardView: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(Array(exercises.enumerated()), id: \.element.id) { index, exerciseLog in
                    ExerciseCardRowDraggable(
                        exerciseLog: exerciseLog,
                        isActive: currentExercise?.id == exerciseLog.id,
                        isDragging: draggingExerciseID == exerciseLog.id,
                        onTap: {
                            // If skipped, unskip first so it reappears in full-screen
                            if exerciseLog.status == .skipped {
                                exerciseLog.status = .planned
                            }
                            // Find the index in activeExercises after potential unskip
                            if let activeIndex = activeExercises.firstIndex(where: { $0.id == exerciseLog.id }) {
                                currentExerciseIndex = activeIndex
                            }
                            showingCardView = false
                        }
                    )
                    .onDrag {
                        draggingExerciseID = exerciseLog.id
                        return NSItemProvider(object: exerciseLog.id.uuidString as NSString)
                    }
                    .onDrop(of: [.text], delegate: ExerciseDropDelegate(
                        exerciseLog: exerciseLog,
                        exercises: exercises,
                        draggingExerciseID: $draggingExerciseID,
                        currentExerciseIndex: $currentExerciseIndex
                    ))
                }

                // Add exercise button
                Button {
                    showingAddExercise = true
                } label: {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                        Text("Add Exercise")
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.groveCardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.groveSage)
            }
            .padding()
        }
        .onDrop(of: [.text], isTargeted: nil) { _ in
            // Reset dragging state when dropped anywhere
            DispatchQueue.main.async {
                draggingExerciseID = nil
            }
            return true
        }
    }

    // MARK: - Rest Timer

    private func startRestTimer(afterSetID: UUID, for exerciseLog: ExerciseLog) {
        withAnimation(.easeInOut(duration: 0.3)) {
            sessionManager.startRestTimer(
                afterSetID: afterSetID,
                seconds: exerciseLog.exercise?.effectiveRestSeconds ?? 90,
                exerciseLogID: exerciseLog.id
            )
        }
    }

    private func dismissRestTimer() {
        withAnimation(.easeInOut(duration: 0.3)) {
            sessionManager.cancelRestTimer()
        }
    }

    // MARK: - Actions

    private func endWorkout() {
        sessionManager.endWorkout(context: modelContext)
    }

    private func discardWorkout() {
        sessionManager.discardWorkout(context: modelContext)
    }

    private func skipExercise(_ exerciseLog: ExerciseLog) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            exerciseLog.status = .skipped
            // Clamp index to stay within the now-smaller activeExercises list
            if currentExerciseIndex >= activeExercises.count {
                currentExerciseIndex = max(0, activeExercises.count - 1)
            }
        }
    }

    private func removeExercise(_ exerciseLog: ExerciseLog) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            // Delete sets first
            for set in exerciseLog.sets {
                modelContext.delete(set)
            }
            workout.exercises.removeAll { $0.id == exerciseLog.id }
            modelContext.delete(exerciseLog)

            // Reindex remaining exercises
            for (i, ex) in exercises.enumerated() {
                ex.orderIndex = i
            }

            // Clamp index
            if currentExerciseIndex >= activeExercises.count {
                currentExerciseIndex = max(0, activeExercises.count - 1)
            }
        }
    }

    private func requestReplace(_ exerciseLog: ExerciseLog) {
        replacingExerciseLog = exerciseLog
    }
}

// MARK: - Exercise Full Screen Card

struct ExerciseFullScreenCard: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var users: [User]
    private var unitLabel: String { users.first?.preferredUnits == .metric ? "kg" : "lbs" }
    @Bindable var exerciseLog: ExerciseLog
    let onStartTimer: (UUID) -> Void
    var restTimerAfterSetID: UUID? = nil
    var restTimerEndDate: Date? = nil
    var restTimerTotalSeconds: Int = 0
    var onAdjustTimer: ((Int) -> Void)? = nil
    var onSkipTimer: (() -> Void)? = nil
    var onSkip: (() -> Void)? = nil
    var onReplace: (() -> Void)? = nil
    var onRemove: (() -> Void)? = nil
    var onNameVisibilityChanged: ((Bool) -> Void)? = nil

    @State private var focusedSetID: UUID?
    /// Saved records for this exercise, from before this workout.
    @State private var records: [PersonalRecord] = []
    @State private var bodyweightMode: BodyweightModifier = .bodyweight
    @State private var previousNotes: [ExerciseNoteEntry] = []
    @State private var lastSessionSets: [WorkoutSessionManager.LoggedSet] = []
    @State private var showingNotesHistory = false
    @State private var deletedSet: DeletedSetSnapshot?

    private var isBodyweightExercise: Bool {
        exerciseLog.exercise?.isBodyweight ?? false
    }

    private var livePRs: [PRDetectionService.LivePR] {
        PRDetectionService.livePRs(in: exerciseLog.sets, isBodyweight: isBodyweightExercise, records: records)
    }

    /// The number to beat: the record, or the set that just beat it.
    private func recordText(_ livePRs: [PRDetectionService.LivePR]) -> String? {
        func text(for type: PRType) -> String? {
            let live = livePRs.first { $0.type == type }?.set
            let saved = PRDetectionService.bestRecord(in: records, type: type)
            guard let reps = live?.reps ?? saved?.reps else { return nil }
            if type == .maxReps { return "PR: \(reps) reps" }
            let weight = live?.weight ?? saved?.weight ?? 0
            let weightText = weight == floor(weight) ? "\(Int(weight))" : String(format: "%.1f", weight)
            return "PR: \(weightText) \(unitLabel) x \(reps)"
        }
        guard isBodyweightExercise else { return text(for: .maxWeight) }
        // Reps and added weight are separate records; show the one these sets are chasing.
        return (bodyweightMode == .weighted ? text(for: .maxWeight) : nil) ?? text(for: .maxReps)
    }

    /// Stores an empty note as nil so it doesn't count as a note in history.
    private var noteBinding: Binding<String> {
        Binding(
            get: { exerciseLog.notes ?? "" },
            set: { exerciseLog.notes = $0.isEmpty ? nil : $0 }
        )
    }

    /// Non-empty notes from completed workouts for this exercise, newest first.
    private func loadPreviousNotes() {
        guard let exerciseID = exerciseLog.exercise?.id else {
            previousNotes = []
            return
        }
        let currentLogID = exerciseLog.id
        let descriptor = FetchDescriptor<ExerciseLog>(
            predicate: #Predicate<ExerciseLog> { $0.exercise?.id == exerciseID }
        )
        let logs = (try? modelContext.fetch(descriptor)) ?? []
        previousNotes = logs
            .compactMap { log -> ExerciseNoteEntry? in
                guard log.id != currentLogID,
                      let date = log.workout?.completedAt,
                      let text = log.notes, !text.isEmpty else { return nil }
                return ExerciseNoteEntry(id: log.id, text: text, date: date)
            }
            .sorted { $0.date > $1.date }
    }

    private func deletePreviousNote(_ entry: ExerciseNoteEntry) {
        let logID = entry.id
        let descriptor = FetchDescriptor<ExerciseLog>(
            predicate: #Predicate<ExerciseLog> { $0.id == logID }
        )
        guard let log = try? modelContext.fetch(descriptor).first else { return }
        log.notes = nil
        try? modelContext.save()
        previousNotes.removeAll { $0.id == logID }
    }

    private var sortedSets: [SetLog] {
        exerciseLog.sets.sorted { $0.setNumber < $1.setNumber }
    }

    private var firstSet: SetLog? {
        sortedSets.first
    }

    private var workingSets: [SetLog] {
        sortedSets.filter { !$0.isWarmup }
    }

    /// The set from last session to compare against: the nth working set matches the nth
    /// working set and warmups match warmups, so adding sets or marking warmups can't misalign them.
    private func lastSessionSet(for setLog: SetLog) -> WorkoutSessionManager.LoggedSet? {
        let sameRoleSets = sortedSets.filter { $0.isWarmup == setLog.isWarmup }
        let sameRoleLastSets = lastSessionSets.filter { $0.isWarmup == setLog.isWarmup }
        guard let position = sameRoleSets.firstIndex(where: { $0.id == setLog.id }),
              sameRoleLastSets.indices.contains(position) else { return nil }
        return sameRoleLastSets[position]
    }

    var body: some View {
        let livePRs = livePRs
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 24) {
                    // Exercise header
                    VStack(spacing: 8) {
                        Text(exerciseLog.exercise?.name ?? "Exercise")
                            .font(.title)
                            .fontWeight(.bold)
                            .foregroundStyle(Color.groveText)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 48) // Clear the actions menu
                            .onScrollVisibilityChange { visible in
                                onNameVisibilityChanged?(visible)
                            }

                        Text(exerciseLog.exercise?.muscleGroup.rawValue ?? "")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        if let recordText = recordText(livePRs) {
                            HStack(spacing: 4) {
                                Image(systemName: "trophy.fill")
                                Text(recordText)
                                    .fontWeight(.medium)
                                    .contentTransition(.numericText())
                            }
                            .font(.caption)
                            .foregroundStyle(Color.groveTerracotta)
                            .animation(.snappy, value: recordText)
                        }

                        // Set progress bar (excludes warmup sets)
                        HStack(spacing: 8) {
                            let completed = workingSets.filter(\.isCompleted).count
                            let total = workingSets.count
                            let warmupCount = sortedSets.filter { $0.isWarmup }.count

                            GeometryReader { geo in
                                Capsule()
                                    .fill(Color.groveWarmSand.opacity(0.3))
                                    .overlay(alignment: .leading) {
                                        Capsule()
                                            .fill(Color.groveSage)
                                            .frame(width: total > 0 ? geo.size.width * CGFloat(completed) / CGFloat(total) : 0)
                                            .animation(.easeInOut(duration: 0.3), value: completed)
                                    }
                            }
                            .frame(width: 120, height: 6)

                            Text(warmupCount > 0
                                 ? "\(completed)/\(total) (+\(warmupCount)W)"
                                 : "\(completed)/\(total)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .topTrailing) {
                        exerciseActionsMenu
                            .padding(.trailing)
                    }
                    .padding(.top, 20)

                    if let deloadWeight = exerciseLog.deloadSuggestedWeight,
                       !sortedSets.contains(where: { $0.isCompleted && !$0.isWarmup }) {
                        PlateauBannerView(
                            deloadWeight: deloadWeight,
                            unitLabel: unitLabel,
                            onAccept: { applyDeload(deloadWeight) },
                            onDismiss: {
                                withAnimation { exerciseLog.deloadSuggestedWeight = nil }
                            }
                        )
                        .padding(.horizontal)
                        .transition(.opacity)
                    }

                    // Note from the last workout with this exercise
                    if let latest = previousNotes.first {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label("Last time · \(latest.date.formatted(.dateTime.month(.abbreviated).day()))",
                                      systemImage: "note.text")
                                    .font(.caption)
                                    .fontWeight(.medium)
                                    .foregroundStyle(Color.groveTerracotta)
                                Spacer()
                                Button {
                                    showingNotesHistory = true
                                } label: {
                                    HStack(spacing: 2) {
                                        Text(previousNotes.count > 1 ? "+\(previousNotes.count - 1) more" : "View")
                                        Image(systemName: "chevron.right")
                                    }
                                    .font(.caption)
                                    .foregroundStyle(Color.groveSage)
                                }
                                .buttonStyle(.plain)
                            }
                            Text(latest.text)
                                .font(.subheadline)
                                .foregroundStyle(Color.groveText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color.groveWarmSand.opacity(0.25))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .padding(.horizontal)
                    }

                    // Bodyweight mode picker
                    if isBodyweightExercise {
                        Picker("Mode", selection: $bodyweightMode) {
                            Text("Bodyweight").tag(BodyweightModifier.bodyweight)
                            Text("Weighted").tag(BodyweightModifier.weighted)
                            Text("Assisted").tag(BodyweightModifier.assisted)
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)
                        .onChange(of: bodyweightMode) { _, newMode in
                            // Update all incomplete sets to the new mode
                            for set in sortedSets where !set.isCompleted {
                                set.bodyweightModifier = newMode
                                if newMode == .bodyweight {
                                    set.weight = nil
                                }
                            }
                        }
                    }

                    // Sets
                    VStack(spacing: 12) {
                        ForEach(Array(sortedSets.enumerated()), id: \.element.id) { index, setLog in
                            SetRowView(
                                setLog: setLog,
                                setNumber: workingSetNumber(for: index),
                                unitLabel: unitLabel,
                                onComplete: { setID in onStartTimer(setID) },
                                onUncomplete: { setID in
                                    if restTimerAfterSetID == setID {
                                        onSkipTimer?()
                                    }
                                },
                                onRemove: sortedSets.count > 1 ? {
                                    removeSet(setLog)
                                } : nil,
                                onWeightChanged: (setLog.id == workingSets.first?.id && !exerciseLog.hasLastSessionData) ? { newWeight in
                                    autofillWeight(newWeight)
                                } : nil,
                                onRepsChanged: (setLog.id == workingSets.first?.id && !exerciseLog.hasLastSessionData) ? { newReps in
                                    autofillReps(newReps)
                                } : nil,
                                onSetStatusChanged: {
                                    updateExerciseStatus()
                                    // Read again: the set was only just checked off.
                                    if setLog.isCompleted, self.livePRs.contains(where: { $0.set.id == setLog.id }) {
                                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                                    }
                                },
                                onWarmupToggled: {
                                    moveWarmupsToTop()
                                },
                                onFocused: {
                                    focusedSetID = setLog.id
                                },
                                lastSessionWeight: lastSessionSet(for: setLog)?.weight,
                                lastSessionReps: lastSessionSet(for: setLog)?.reps,
                                isBodyweightExercise: isBodyweightExercise,
                                suggestedWeight: setLog.isWarmup ? nil : setLog.suggestedWeight,
                                suggestedReps: setLog.isWarmup ? nil : setLog.suggestedReps,
                                prGain: livePRs.first { $0.set.id == setLog.id }?.gain(unit: unitLabel)
                            )
                            .id(setLog.id)

                            // Inline rest timer appears after the set that triggered it
                            if restTimerAfterSetID == setLog.id, let restTimerEndDate {
                                RestTimerRowView(
                                    endDate: restTimerEndDate,
                                    totalSeconds: restTimerTotalSeconds,
                                    defaultSeconds: exerciseLog.exercise?.effectiveRestSeconds ?? 90,
                                    onAdjust: { delta in onAdjustTimer?(delta) },
                                    onSetDefault: { seconds in
                                        // Save for this exercise and restart the current rest with it
                                        exerciseLog.exercise?.restSeconds = seconds
                                        onStartTimer(setLog.id)
                                    },
                                    onSkip: { onSkipTimer?() }
                                )
                                .transition(.asymmetric(
                                    insertion: .move(edge: .top).combined(with: .opacity),
                                    removal: .opacity
                                ))
                                .id("timer-\(setLog.id)")
                            }
                        }

                        // Add set button
                        Button {
                            addSet()
                        } label: {
                            HStack {
                                Image(systemName: "plus")
                                Text("Add Set")
                            }
                            .font(.subheadline)
                            .foregroundStyle(Color.groveSage)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity)
                            .background(Color.groveCardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal)

                    // Note for this workout
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Note", systemImage: "note.text")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("Add a note for this exercise", text: noteBinding, axis: .vertical)
                            .lineLimit(1...5)
                            .font(.subheadline)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.groveCardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal)

                }
                .padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: focusedSetID) { _, newID in
                if let newID {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(newID, anchor: .center)
                    }
                }
            }
            .onChange(of: restTimerAfterSetID) { _, newID in
                if let newID {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        proxy.scrollTo("timer-\(newID)", anchor: .center)
                    }
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let deletedSet {
                UndoToastView(message: deletedSet.isWarmup ? "Warmup deleted" : "Set \(deletedSet.workingSetNumber) deleted") {
                    restoreDeletedSet()
                }
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: deletedSet.id) {
                    try? await Task.sleep(for: .seconds(6))
                    guard !Task.isCancelled else { return }
                    withAnimation { self.deletedSet = nil }
                }
            }
        }
        .sheet(isPresented: $showingNotesHistory) {
            ExerciseNotesHistorySheet(
                exerciseName: exerciseLog.exercise?.name ?? "Exercise",
                notes: previousNotes,
                onDelete: deletePreviousNote
            )
        }
        .task(id: exerciseLog.exercise?.id) {
            loadPreviousNotes()
            guard let exercise = exerciseLog.exercise else {
                lastSessionSets = []
                return
            }
            lastSessionSets = WorkoutSessionManager.getLastSetsForExercise(exercise, context: modelContext)
            let exerciseID = exercise.id
            let descriptor = FetchDescriptor<PersonalRecord>(
                predicate: #Predicate<PersonalRecord> { $0.exercise?.id == exerciseID }
            )
            records = (try? modelContext.fetch(descriptor)) ?? []

            // Initialize bodyweight mode from existing sets
            if isBodyweightExercise {
                if let existingMode = sortedSets.first(where: { $0.bodyweightModifier != nil && $0.bodyweightModifier != BodyweightModifier.none })?.bodyweightModifier {
                    bodyweightMode = existingMode
                }
            }
        }
    }

    /// Returns the working set number for the set at the given index in sortedSets.
    /// Warmup sets don't get a number (SetRowView shows "W" instead).
    /// Working sets are numbered sequentially (1, 2, 3...) skipping warmups.
    private func workingSetNumber(for index: Int) -> Int {
        let nonWarmupBefore = sortedSets.prefix(index).filter { !$0.isWarmup }.count
        return nonWarmupBefore + 1
    }

    /// Keeps warmups above working sets, here and when they carry into the next session.
    private func moveWarmupsToTop() {
        let warmups = sortedSets.filter { $0.isWarmup }
        for (index, set) in (warmups + workingSets).enumerated() {
            set.setNumber = index + 1
        }
    }

    private func addSet() {
        let newSetNumber = exerciseLog.sets.count + 1
        let lastSet = sortedSets.last { !$0.isWarmup } ?? sortedSets.last
        let modifier = isBodyweightExercise ? bodyweightMode : .none
        let newSet = SetLog(
            setNumber: newSetNumber,
            weight: modifier == .bodyweight ? nil : lastSet?.weight,
            reps: lastSet?.reps,
            bodyweightModifier: modifier
        )
        newSet.exerciseLog = exerciseLog
        exerciseLog.sets.append(newSet)
        modelContext.insert(newSet)
    }

    private var exerciseActionsMenu: some View {
        Menu {
            Button {
                if let onSkip {
                    onSkip()
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        exerciseLog.status = .skipped
                    }
                }
            } label: {
                Label("Skip Exercise", systemImage: "forward.fill")
            }

            Button {
                onReplace?()
            } label: {
                Label("Replace Exercise", systemImage: "arrow.triangle.2.circlepath")
            }

            Button(role: .destructive) {
                onRemove?()
            } label: {
                Label("Remove Exercise", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.headline)
                .foregroundStyle(Color.groveTextSecondary)
                .frame(width: 36, height: 36)
                .background(Color.groveWarmSand.opacity(0.2))
                .clipShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel("Exercise options")
    }

    /// Fills incomplete working sets with the lighter-week weight and drops the "add weight" nudges.
    private func applyDeload(_ weight: Double) {
        withAnimation {
            for set in sortedSets where !set.isCompleted && !set.isWarmup {
                set.weight = weight
                set.suggestedWeight = nil
                set.suggestedReps = nil
            }
            exerciseLog.deloadSuggestedWeight = nil
        }
    }

    private func removeSet(_ setLog: SetLog) {
        withAnimation {
            deletedSet = DeletedSetSnapshot(setLog)
            exerciseLog.sets.removeAll { $0.id == setLog.id }
            modelContext.delete(setLog)

            // Renumber remaining sets
            for (index, set) in exerciseLog.sets.sorted(by: { $0.setNumber < $1.setNumber }).enumerated() {
                set.setNumber = index + 1
            }
        }
    }

    private func restoreDeletedSet() {
        guard let snapshot = deletedSet else { return }
        withAnimation {
            // Shift later sets down to reopen the deleted set's slot
            for set in exerciseLog.sets where set.setNumber >= snapshot.setNumber {
                set.setNumber += 1
            }
            let restored = snapshot.makeSetLog()
            restored.exerciseLog = exerciseLog
            exerciseLog.sets.append(restored)
            modelContext.insert(restored)
            deletedSet = nil
        }
    }

    private func autofillWeight(_ newWeight: Double?) {
        // Fill subsequent incomplete working sets with the first working set's weight
        for set in workingSets.dropFirst() where !set.isCompleted {
            set.weight = newWeight
        }
    }

    private func autofillReps(_ newReps: Int?) {
        // Fill subsequent incomplete working sets with the first working set's reps
        for set in workingSets.dropFirst() where !set.isCompleted {
            set.reps = newReps
        }
    }

    private func updateExerciseStatus() {
        let allSetsCompleted = exerciseLog.sets.allSatisfy { $0.isCompleted }
        let anyWorkingSetsCompleted = exerciseLog.sets.contains { $0.isCompleted && !$0.isWarmup }
        let anyCompleted = exerciseLog.sets.contains { $0.isCompleted }

        if allSetsCompleted && !exerciseLog.sets.isEmpty {
            exerciseLog.status = .completed
        } else if anyWorkingSetsCompleted || anyCompleted {
            exerciseLog.status = .inProgress
        } else {
            exerciseLog.status = .planned
        }
    }

}

// MARK: - Exercise Notes History

struct ExerciseNoteEntry: Identifiable {
    let id: UUID
    let text: String
    let date: Date
}

struct ExerciseNotesHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    let exerciseName: String
    let notes: [ExerciseNoteEntry]
    let onDelete: (ExerciseNoteEntry) -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach(notes) { note in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(note.date.formatted(.dateTime.month(.wide).day().year()))
                            .font(.caption)
                            .fontWeight(.medium)
                            .foregroundStyle(Color.groveTerracotta)
                        Text(note.text)
                            .font(.subheadline)
                            .foregroundStyle(Color.groveText)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.groveCardBackground)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            onDelete(note)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.groveBackground)
            .onChange(of: notes.isEmpty) { _, isEmpty in
                if isEmpty { dismiss() }
            }
            .navigationTitle(exerciseName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Set Row View

struct SetRowView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var setLog: SetLog
    let setNumber: Int
    let unitLabel: String
    let onComplete: (UUID) -> Void
    let onUncomplete: ((UUID) -> Void)?
    let onRemove: (() -> Void)?
    var onWeightChanged: ((Double?) -> Void)? = nil
    var onRepsChanged: ((Int?) -> Void)? = nil
    var onSetStatusChanged: (() -> Void)? = nil
    var onWarmupToggled: (() -> Void)? = nil
    var onFocused: (() -> Void)? = nil
    var lastSessionWeight: Double? = nil
    var lastSessionReps: Int? = nil
    var isBodyweightExercise: Bool = false
    var suggestedWeight: Double? = nil
    var suggestedReps: Int? = nil
    /// How far this set beat the old record, while it's the exercise's PR.
    var prGain: String? = nil

    /// Terracotta for a PR, like the header's record and the summary.
    private var completedColor: Color { prGain == nil ? .groveSage : .groveTerracotta }

    @State private var weightText: String = ""
    @State private var repsText: String = ""
    @FocusState private var weightFocused: Bool
    @FocusState private var repsFocused: Bool

    private var isEditing: Bool {
        weightFocused || repsFocused
    }

    private var showBodyweightOnly: Bool {
        isBodyweightExercise && setLog.bodyweightModifier == .bodyweight
    }

    private var weightLabel: String {
        switch setLog.bodyweightModifier {
        case .weighted: return "+Weight"
        case .assisted: return "Assist"
        default: return "Weight"
        }
    }

    private var valuesChangedFromLastSession: Bool {
        guard lastSessionWeight != nil || lastSessionReps != nil else { return false }
        return setLog.weight != lastSessionWeight || setLog.reps != lastSessionReps
    }

    private var deltaWeight: Double {
        guard let current = setLog.weight, let last = lastSessionWeight else { return 0 }
        return current - last
    }

    private var deltaReps: Int {
        guard let current = setLog.reps, let last = lastSessionReps else { return 0 }
        return current - last
    }

    private var overallImproved: Bool {
        deltaWeight > 0 || (deltaWeight == 0 && deltaReps > 0)
    }

    private var lastSessionHint: String {
        var parts: [String] = []
        if !showBodyweightOnly, let w = lastSessionWeight {
            let weightStr = w.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(w)) : String(format: "%.1f", w)
            parts.append("\(weightStr) \(unitLabel)")
        }
        if let r = lastSessionReps {
            parts.append("\(r) reps")
        }
        return "Last: " + parts.joined(separator: " x ")
    }

    private var hasNudge: Bool {
        suggestedWeight != nil || suggestedReps != nil
    }

    private var nudgeHint: String {
        if let w = suggestedWeight {
            let weightStr = w.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(w)) : String(format: "%.1f", w)
            return "Try \(weightStr)?"
        } else if let r = suggestedReps {
            return "Try \(r)?"
        }
        return ""
    }

    var body: some View {
        VStack(spacing: 2) {
        HStack(spacing: 12) {
            // Set number / warmup badge
            if setLog.isWarmup {
                Text("W")
                    .font(.headline)
                    .foregroundStyle(setLog.isCompleted ? Color.groveWarmSand : .secondary.opacity(0.6))
                    .frame(width: 24)
            } else {
                Text("\(setNumber)")
                    .font(.headline)
                    .foregroundStyle(setLog.isCompleted ? completedColor : .secondary)
                    .frame(width: 24)
            }

            // Weight input — hidden for pure bodyweight sets
            if !showBodyweightOnly {
                VStack(spacing: 4) {
                    Text(weightLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 4) {
                        if weightFocused {
                            Button {
                                decrementWeight()
                            } label: {
                                Text("-5")
                                    .font(.caption2)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(Color.groveText)
                            }
                            .buttonStyle(.plain)
                            .transition(.opacity.combined(with: .scale(scale: 0.5)))
                        }

                        TextField("–", text: $weightText)
                            .font(.headline)
                            .multilineTextAlignment(.center)
                            .keyboardType(.decimalPad)
                            .focused($weightFocused)
                            .onSubmit { syncWeightFromText() }
                            .onChange(of: weightText) { _, newValue in
                                // Only allow whole numbers or .5 increments
                                if let dotIndex = newValue.firstIndex(of: ".") {
                                    let decimals = newValue[newValue.index(after: dotIndex)...]
                                    if decimals.count > 1 {
                                        weightText = String(newValue.prefix(through: newValue.index(dotIndex, offsetBy: 1)))
                                    } else if decimals.count == 1 {
                                        if decimals == "0" {
                                            // Strip ".0" — show as whole number
                                            weightText = String(newValue.prefix(upTo: dotIndex))
                                        } else if decimals != "5" {
                                            // Only .5 allowed as decimal
                                            weightText = String(newValue.prefix(upTo: dotIndex))
                                        }
                                    }
                                }
                            }
                            .onChange(of: weightFocused) { _, focused in
                                if focused { onFocused?() }
                                else { syncWeightFromText() }
                            }

                        if weightFocused {
                            Button {
                                incrementWeight()
                            } label: {
                                Text("+5")
                                    .font(.caption2)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(Color.groveText)
                            }
                            .buttonStyle(.plain)
                            .transition(.opacity.combined(with: .scale(scale: 0.5)))
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(height: 34)
                    .background(Color.groveWarmSand.opacity(weightFocused ? 0.25 : 0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(weightFocused ? Color.groveSage.opacity(0.5) : Color.groveWarmSand.opacity(0.4), lineWidth: 1)
                    )
                }
                .frame(maxWidth: .infinity)
            }

            // Reps input
            VStack(spacing: 4) {
                Text("Reps")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                HStack(spacing: 4) {
                    if repsFocused {
                        Button {
                            decrementReps()
                        } label: {
                            Text("-1")
                                .font(.caption2)
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.groveText)
                        }
                        .buttonStyle(.plain)
                        .transition(.opacity.combined(with: .scale(scale: 0.5)))
                    }

                    TextField("–", text: $repsText)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .keyboardType(.numberPad)
                        .focused($repsFocused)
                        .onSubmit { syncRepsFromText() }
                        .onChange(of: repsFocused) { _, focused in
                            if focused { onFocused?() }
                            else { syncRepsFromText() }
                        }

                    if repsFocused {
                        Button {
                            incrementReps()
                        } label: {
                            Text("+1")
                                .font(.caption2)
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.groveText)
                        }
                        .buttonStyle(.plain)
                        .transition(.opacity.combined(with: .scale(scale: 0.5)))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(height: 34)
                .background(Color.groveWarmSand.opacity(repsFocused ? 0.25 : 0.15))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(repsFocused ? Color.groveSage.opacity(0.5) : Color.groveWarmSand.opacity(0.4), lineWidth: 1)
                )
            }
            .frame(maxWidth: .infinity)

            // Complete checkbox
            Button {
                toggleComplete()
            } label: {
                Image(systemName: setLog.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(setLog.isCompleted ? completedColor : .secondary)
            }
            .buttonStyle(.plain)

        }

        if let prGain {
            // Replaces the last-session comparison: going heavier for fewer reps is a PR,
            // and "-2 reps" would say otherwise.
            HStack(spacing: 4) {
                Spacer().frame(width: 36)
                Image(systemName: "trophy.fill")
                    .transition(.scale(scale: 0.1).combined(with: .opacity))
                Text("New PR · \(prGain)")
                    .fontWeight(.semibold)
                Spacer()
            }
            .font(.caption)
            .foregroundStyle(Color.groveTerracotta)
            .padding(.top, 2)
            .accessibilityElement(children: .combine)
            .transition(.scale(scale: 0.8, anchor: .leading).combined(with: .opacity))
        } else if setLog.isCompleted, lastSessionWeight != nil || lastSessionReps != nil {
            // Session-over-session comparison badge
            HStack(spacing: 4) {
                Spacer().frame(width: 36)
                let weightDelta = deltaWeight
                let repsDelta = deltaReps
                let hasChange = weightDelta != 0 || repsDelta != 0

                if hasChange {
                    Image(systemName: overallImproved ? "arrow.up.right" : "arrow.down.right")
                        .font(.caption2)
                        .foregroundStyle(overallImproved ? Color.groveSage : Color.groveMutedRust)

                    if weightDelta != 0 {
                        let sign = weightDelta > 0 ? "+" : ""
                        let weightStr = weightDelta.truncatingRemainder(dividingBy: 1) == 0
                            ? "\(sign)\(Int(weightDelta))"
                            : "\(sign)\(String(format: "%.1f", weightDelta))"
                        Text("\(weightStr) \(unitLabel)")
                            .font(.caption2)
                            .fontWeight(.medium)
                            .foregroundStyle(weightDelta > 0 ? Color.groveSage : Color.groveMutedRust)
                    }

                    if weightDelta != 0 && repsDelta != 0 {
                        Text("·")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    if repsDelta != 0 {
                        let sign = repsDelta > 0 ? "+" : ""
                        Text("\(sign)\(repsDelta) reps")
                            .font(.caption2)
                            .fontWeight(.medium)
                            .foregroundStyle(repsDelta > 0 ? Color.groveSage : Color.groveMutedRust)
                    }
                } else {
                    Image(systemName: "equal")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("Matched last session")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        } else if valuesChangedFromLastSession || hasNudge {
            HStack {
                Spacer().frame(width: 36)
                if valuesChangedFromLastSession {
                    Text(lastSessionHint)
                        .font(.caption2)
                        .foregroundStyle(.secondary.opacity(0.7))
                }
                if hasNudge {
                    HStack(spacing: 0) {
                        if valuesChangedFromLastSession {
                            Text(" — ")
                                .font(.caption2)
                                .foregroundStyle(.secondary.opacity(0.7))
                        }
                        Text(nudgeHint)
                            .font(.caption2)
                            .foregroundStyle(Color.groveSage)
                    }
                }
                Spacer()
            }
        }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            setLog.isWarmup
                ? Color.groveWarmSand.opacity(setLog.isCompleted ? 0.15 : 0.08)
                : (setLog.isCompleted ? completedColor.opacity(prGain == nil ? 0.1 : 0.14) : Color.groveCardBackground)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            setLog.isWarmup
                ? RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.groveWarmSand.opacity(0.3), lineWidth: 1)
                : nil
        )
        .overlay {
            if prGain != nil {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.groveTerracotta.opacity(0.6), lineWidth: 1)
            }
        }
        .contextMenu {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    setLog.isWarmup.toggle()
                    onWarmupToggled?()
                }
            } label: {
                Label(
                    setLog.isWarmup ? "Mark as Working Set" : "Mark as Warmup",
                    systemImage: setLog.isWarmup ? "flame.fill" : "flame"
                )
            }

            if let onRemove {
                Button(role: .destructive, action: onRemove) {
                    Label("Delete Set", systemImage: "trash")
                }
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: setLog.isWarmup)
        .animation(.spring(duration: 0.45, bounce: 0.45), value: prGain)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: weightFocused)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: repsFocused)
        .onAppear {
            syncTextFromSetLog()
        }
        .onChange(of: setLog.weight) { _, _ in
            if !weightFocused { syncTextFromSetLog() }
        }
        .onChange(of: setLog.reps) { _, _ in
            if !repsFocused { syncTextFromSetLog() }
        }
        .onChange(of: scenePhase) { _, newPhase in
            // Fields keep focus when the app leaves the foreground, so nothing else commits them
            if newPhase != .active, isEditing {
                commitFocusedField()
                try? modelContext.save()
            }
        }
    }

    /// Only the focused field can be ahead of the model; the other's text may be stale.
    private func commitFocusedField() {
        if weightFocused { syncWeightFromText() }
        if repsFocused { syncRepsFromText() }
    }

    private func syncTextFromSetLog() {
        if let weight = setLog.weight {
            // Show decimal only if needed (e.g., 135 vs 137.5)
            if weight.truncatingRemainder(dividingBy: 1) == 0 {
                weightText = String(Int(weight))
            } else {
                weightText = String(format: "%.1f", weight)
            }
        } else {
            weightText = ""
        }
        repsText = setLog.reps.map { String($0) } ?? ""
    }

    private func syncWeightFromText() {
        if let value = Double(weightText) {
            setLog.weight = value
            onWeightChanged?(value)
        } else if weightText.isEmpty {
            setLog.weight = nil
            onWeightChanged?(nil)
        }
    }

    private func syncRepsFromText() {
        if let value = Int(repsText) {
            setLog.reps = value
            onRepsChanged?(value)
        } else if repsText.isEmpty {
            setLog.reps = nil
            onRepsChanged?(nil)
        }
    }

    private func incrementWeight() {
        syncWeightFromText()
        let current = setLog.weight ?? 0
        let newWeight = current + 5
        setLog.weight = newWeight
        syncTextFromSetLog()
        onWeightChanged?(newWeight)
    }

    private func decrementWeight() {
        syncWeightFromText()
        let current = setLog.weight ?? 0
        let newWeight = max(0, current - 5)
        setLog.weight = newWeight
        syncTextFromSetLog()
        onWeightChanged?(newWeight)
    }

    private func incrementReps() {
        syncRepsFromText()
        let current = setLog.reps ?? 0
        let newReps = current + 1
        setLog.reps = newReps
        syncTextFromSetLog()
        onRepsChanged?(newReps)
    }

    private func decrementReps() {
        syncRepsFromText()
        let current = setLog.reps ?? 0
        let newReps = max(0, current - 1)
        setLog.reps = newReps
        syncTextFromSetLog()
        onRepsChanged?(newReps)
    }

    private func toggleComplete() {
        commitFocusedField()
        setLog.isCompleted.toggle()
        if setLog.isCompleted {
            setLog.completedAt = Date()
            onComplete(setLog.id)
        } else {
            setLog.completedAt = nil
            onUncomplete?(setLog.id)
        }
        onSetStatusChanged?()
        // Autosave can lag by several seconds; a logged set shouldn't depend on it
        try? modelContext.save()
    }
}

// MARK: - Deleted Set Undo

/// Values of a deleted set, kept briefly so the delete can be undone.
struct DeletedSetSnapshot {
    let id = UUID()
    let setNumber: Int
    let workingSetNumber: Int
    let weight: Double?
    let reps: Int?
    let isCompleted: Bool
    let isWarmup: Bool
    let completedAt: Date?
    let lastSessionWeight: Double?
    let lastSessionReps: Int?
    let bodyweightModifier: BodyweightModifier?
    let suggestedWeight: Double?
    let suggestedReps: Int?

    init(_ set: SetLog) {
        setNumber = set.setNumber
        workingSetNumber = set.workingSetNumber
        weight = set.weight
        reps = set.reps
        isCompleted = set.isCompleted
        isWarmup = set.isWarmup
        completedAt = set.completedAt
        lastSessionWeight = set.lastSessionWeight
        lastSessionReps = set.lastSessionReps
        bodyweightModifier = set.bodyweightModifier
        suggestedWeight = set.suggestedWeight
        suggestedReps = set.suggestedReps
    }

    func makeSetLog() -> SetLog {
        let set = SetLog(setNumber: setNumber, weight: weight, reps: reps, bodyweightModifier: bodyweightModifier)
        set.isCompleted = isCompleted
        set.isWarmup = isWarmup
        set.completedAt = completedAt
        set.lastSessionWeight = lastSessionWeight
        set.lastSessionReps = lastSessionReps
        set.suggestedWeight = suggestedWeight
        set.suggestedReps = suggestedReps
        return set
    }
}

struct UndoToastView: View {
    let message: String
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Color.groveText)
            Button("Undo", action: onUndo)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(Color.groveSage)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: Capsule())
        .shadow(color: .black.opacity(0.1), radius: 8, y: 4)
    }
}

// MARK: - Plateau Banner

/// Suggests a lighter week when an exercise's best set hasn't improved in three sessions.
struct PlateauBannerView: View {
    let deloadWeight: Double
    let unitLabel: String
    let onAccept: () -> Void
    let onDismiss: () -> Void

    private var weightString: String {
        deloadWeight.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(deloadWeight))
            : deloadWeight.formatted(.number.precision(.fractionLength(0...2)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Plateau — no progress in 3 sessions", systemImage: "chart.line.flattrend.xyaxis")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(Color.groveTerracotta)

            Text("A lighter week at about 90% lets you recover and often breaks the stall.")
                .font(.caption)
                .foregroundStyle(Color.groveTextSecondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Button(action: onAccept) {
                    Text("Use \(weightString) \(unitLabel)")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.groveSage)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button("Not now", action: onDismiss)
                    .font(.subheadline)
                    .foregroundStyle(Color.groveTextSecondary)
                    .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.groveTerracotta.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.groveTerracotta.opacity(0.25), lineWidth: 1)
        )
    }
}

// MARK: - Rest Timer Row (inline)

struct RestTimerRowView: View {
    let endDate: Date
    let totalSeconds: Int
    let defaultSeconds: Int
    let onAdjust: (Int) -> Void
    let onSetDefault: (Int) -> Void
    let onSkip: () -> Void

    private static let presetSeconds = [60, 90, 120, 180, 240, 300]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = max(0, Int(endDate.timeIntervalSince(context.date).rounded(.up)))
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    durationMenu

                    Text(formatTime(remaining))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.groveText)
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .lineLimit(1)
                        .fixedSize()
                        .frame(minWidth: 60, alignment: .leading)

                    Spacer()

                    adjustButton("-30s", delta: -30)
                    adjustButton("+30s", delta: 30)

                    Button { onSkip() } label: {
                        Text("Skip")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.groveMutedRust)
                    }
                    .buttonStyle(.plain)
                }

                // Remaining rest
                GeometryReader { geo in
                    Capsule()
                        .fill(Color.groveSage)
                        .frame(width: geo.size.width * fraction(remaining))
                        .animation(.linear(duration: 1), value: remaining)
                }
                .frame(height: 3)
                .background(Color.groveSage.opacity(0.15))
                .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.groveSage.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.groveSage.opacity(0.3), lineWidth: 1)
        )
    }

    /// Picks the default rest for this exercise; remembered for future sets and workouts.
    private var durationMenu: some View {
        Menu {
            Section("Rest for this exercise") {
                ForEach(Self.presetSeconds, id: \.self) { seconds in
                    Button {
                        onSetDefault(seconds)
                    } label: {
                        if seconds == defaultSeconds {
                            Label(formatTime(seconds), systemImage: "checkmark")
                        } else {
                            Text(formatTime(seconds))
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "timer")
                .font(.headline)
                .foregroundStyle(Color.groveSage)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel("Rest duration, \(formatTime(defaultSeconds))")
    }

    private func adjustButton(_ title: String, delta: Int) -> some View {
        Button { onAdjust(delta) } label: {
            Text(title)
                .font(.caption)
                .fontWeight(.semibold)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.groveWarmSand.opacity(0.2))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.groveText)
    }

    private func fraction(_ remaining: Int) -> CGFloat {
        guard totalSeconds > 0 else { return 0 }
        return min(1, CGFloat(remaining) / CGFloat(totalSeconds))
    }

    private func formatTime(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

// MARK: - Exercise Card Row (for card view)

struct ExerciseCardRow: View {
    let exerciseLog: ExerciseLog
    let isActive: Bool
    let onTap: () -> Void

    private var completedSets: Int {
        exerciseLog.sets.filter { $0.isCompleted }.count
    }

    private var statusIcon: String {
        switch exerciseLog.status {
        case .completed: return "checkmark.circle.fill"
        case .skipped: return "forward.circle.fill"
        case .inProgress: return "circle.lefthalf.filled"
        default: return "circle"
        }
    }

    private var statusColor: Color {
        switch exerciseLog.status {
        case .completed: return .groveSage
        case .skipped: return .secondary
        case .inProgress: return .groveTerracotta
        default: return .secondary
        }
    }

    var showDragHandle: Bool = true

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                if showDragHandle {
                    Image(systemName: "line.3.horizontal")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Image(systemName: statusIcon)
                    .font(.title2)
                    .foregroundStyle(statusColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(exerciseLog.exercise?.name ?? "Exercise")
                        .font(.body)
                        .fontWeight(.medium)
                        .foregroundStyle(exerciseLog.status == .skipped ? .secondary : Color.groveText)
                        .strikethrough(exerciseLog.status == .skipped)

                    Text("\(completedSets)/\(exerciseLog.sets.count) sets")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if isActive {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(Color.groveSage)
                }
            }
            .padding()
            .background(isActive ? Color.groveSage.opacity(0.1) : Color.groveCardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isActive ? Color.groveSage : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Draggable Exercise Card Row

struct ExerciseCardRowDraggable: View {
    let exerciseLog: ExerciseLog
    let isActive: Bool
    let isDragging: Bool
    let onTap: () -> Void

    private var completedSets: Int {
        exerciseLog.sets.filter { $0.isCompleted }.count
    }

    private var statusIcon: String {
        switch exerciseLog.status {
        case .completed: return "checkmark.circle.fill"
        case .skipped: return "forward.circle.fill"
        case .inProgress: return "circle.lefthalf.filled"
        default: return "circle"
        }
    }

    private var statusColor: Color {
        switch exerciseLog.status {
        case .completed: return .groveSage
        case .skipped: return .secondary
        case .inProgress: return .groveTerracotta
        default: return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            // Drag handle on the left
            Image(systemName: "line.3.horizontal")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            // Exercise info
            VStack(alignment: .leading, spacing: 2) {
                Text(exerciseLog.exercise?.name ?? "Exercise")
                    .font(.body)
                    .fontWeight(.medium)
                    .foregroundStyle(exerciseLog.status == .skipped ? .secondary : Color.groveText)
                    .strikethrough(exerciseLog.status == .skipped)

                Text("\(completedSets)/\(exerciseLog.sets.count) sets")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // Status icon on the right
            Image(systemName: statusIcon)
                .font(.title2)
                .foregroundStyle(statusColor)
        }
        .padding()
        .background(isActive ? Color.groveSage.opacity(0.1) : Color.groveCardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isActive ? Color.groveSage : Color.clear, lineWidth: 2)
        )
        .opacity(isDragging ? 0.5 : 1.0)
        .contentShape(Rectangle())
        .onTapGesture {
            onTap()
        }
    }
}

// MARK: - Exercise Drop Delegate

struct ExerciseDropDelegate: DropDelegate {
    let exerciseLog: ExerciseLog
    let exercises: [ExerciseLog]
    @Binding var draggingExerciseID: UUID?
    @Binding var currentExerciseIndex: Int

    func performDrop(info: DropInfo) -> Bool {
        DispatchQueue.main.async {
            draggingExerciseID = nil
        }
        return true
    }

    func dropEntered(info: DropInfo) {
        guard let draggingID = draggingExerciseID,
              draggingID != exerciseLog.id,
              let sourceIndex = exercises.firstIndex(where: { $0.id == draggingID }),
              let destIndex = exercises.firstIndex(where: { $0.id == exerciseLog.id }) else {
            return
        }

        withAnimation(.easeInOut(duration: 0.2)) {
            // Swap the orderIndex values
            let sourceExercise = exercises[sourceIndex]
            let destExercise = exercises[destIndex]

            let tempIndex = sourceExercise.orderIndex
            sourceExercise.orderIndex = destExercise.orderIndex
            destExercise.orderIndex = tempIndex

            // Update currentExerciseIndex if needed
            if currentExerciseIndex == sourceIndex {
                currentExerciseIndex = destIndex
            } else if currentExerciseIndex == destIndex {
                currentExerciseIndex = sourceIndex
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        // Don't reset here as user might be moving to another card
    }
}


// MARK: - Add Exercise to Workout View

struct AddExerciseToWorkoutView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Exercise.name) private var allExercises: [Exercise]

    let workout: Workout

    @State private var searchText = ""
    @State private var showingCreateExercise = false

    private var existingExerciseIDs: Set<UUID> {
        Set(workout.exercises.compactMap { $0.exercise?.id })
    }

    private var filteredExercises: [Exercise] {
        if searchText.isEmpty {
            return allExercises
        }
        return allExercises.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationStack {
            List(filteredExercises) { exercise in
                let alreadyAdded = existingExerciseIDs.contains(exercise.id)
                Button {
                    addExercise(exercise)
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(exercise.name)
                                .foregroundStyle(alreadyAdded ? .secondary : Color.groveText)
                            Text(exercise.muscleGroup.rawValue)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: alreadyAdded ? "checkmark.circle.fill" : "plus.circle")
                            .foregroundStyle(alreadyAdded ? .secondary : Color.groveSage)
                    }
                }
                .disabled(alreadyAdded)
            }
            .searchable(text: $searchText, prompt: "Search exercises")
            .navigationTitle("Add Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingCreateExercise = true
                    } label: {
                        Label("New Exercise", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingCreateExercise) {
                AddExerciseView(prefillName: searchText) { exercise in
                    addExercise(exercise)
                }
            }
            .overlay {
                if filteredExercises.isEmpty && !searchText.isEmpty {
                    ContentUnavailableView {
                        Label("No Results for \"\(searchText)\"", systemImage: "magnifyingglass")
                    } description: {
                        Text("Check the spelling or create it as a new exercise.")
                    } actions: {
                        Button("Create \"\(searchText)\"") {
                            showingCreateExercise = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.groveSage)
                    }
                }
            }
        }
    }

    private func addExercise(_ exercise: Exercise) {
        let exerciseLog = ExerciseLog(
            exercise: exercise,
            orderIndex: workout.exercises.count,
            targetReps: 10
        )
        exerciseLog.workout = workout
        modelContext.insert(exerciseLog)

        WorkoutSessionManager.prefillSets(
            of: exerciseLog,
            for: exercise,
            defaultSets: 3,
            context: modelContext
        )

        dismiss()
    }
}

// MARK: - Replace Exercise View

struct ReplaceExerciseView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Exercise.name) private var allExercises: [Exercise]

    let workout: Workout
    let exerciseLog: ExerciseLog

    @State private var searchText = ""
    @State private var showingCreateExercise = false

    private var filteredExercises: [Exercise] {
        let workoutExerciseIDs = Set(workout.exercises.compactMap { $0.exercise?.id })
        let available = allExercises.filter { !workoutExerciseIDs.contains($0.id) }
        if searchText.isEmpty { return available }
        return available.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            List(filteredExercises) { exercise in
                Button {
                    replaceWith(exercise)
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(exercise.name)
                                .foregroundStyle(Color.groveText)
                            Text(exercise.muscleGroup.rawValue)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .foregroundStyle(Color.groveSage)
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search exercises")
            .navigationTitle("Replace Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingCreateExercise = true
                    } label: {
                        Label("New Exercise", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingCreateExercise) {
                AddExerciseView(
                    prefillName: searchText,
                    initialMuscleGroup: exerciseLog.exercise?.muscleGroup ?? .chest
                ) { exercise in
                    replaceWith(exercise)
                }
            }
            .overlay {
                if filteredExercises.isEmpty && !searchText.isEmpty {
                    ContentUnavailableView {
                        Label("No Results for \"\(searchText)\"", systemImage: "magnifyingglass")
                    } description: {
                        Text("Check the spelling or create it as a new exercise.")
                    } actions: {
                        Button("Create \"\(searchText)\"") {
                            showingCreateExercise = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.groveSage)
                    }
                }
            }
        }
    }

    private func replaceWith(_ newExercise: Exercise) {
        // Delete old sets
        for set in exerciseLog.sets {
            modelContext.delete(set)
        }
        exerciseLog.sets.removeAll()

        // Swap the exercise
        exerciseLog.exercise = newExercise
        exerciseLog.status = .planned
        // Written about the old exercise; would otherwise land in the new one's history
        exerciseLog.notes = nil

        // Auto-fill from last completed session, including the new exercise's plateau state
        WorkoutSessionManager.prefillSets(
            of: exerciseLog,
            for: newExercise,
            defaultSets: 3,
            context: modelContext
        )

        dismiss()
    }
}

#Preview {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try! ModelContainer(
        for: Workout.self, ExerciseLog.self, SetLog.self, Exercise.self,
        configurations: config
    )

    let workout = Workout(name: "Push Day")
    container.mainContext.insert(workout)

    let exercise = Exercise(name: "Bench Press", muscleGroup: .chest, muscleSubgroup: "Middle")
    container.mainContext.insert(exercise)

    let exerciseLog = ExerciseLog(exercise: exercise, orderIndex: 0, targetSets: 3, targetReps: 10)
    exerciseLog.workout = workout
    container.mainContext.insert(exerciseLog)

    for i in 1...3 {
        let setLog = SetLog(setNumber: i, weight: 135, reps: 8)
        setLog.exerciseLog = exerciseLog
        container.mainContext.insert(setLog)
    }

    return ActiveWorkoutView(workout: workout)
        .environment(WorkoutSessionManager())
        .modelContainer(container)
}
