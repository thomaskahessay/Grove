import SwiftUI
import Charts

extension View {
    func dashboardPanel() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 23))
            .overlay { RoundedRectangle(cornerRadius: 23).strokeBorder(.white.opacity(0.24), lineWidth: 0.75).allowsHitTesting(false) }
    }
}

enum ProgressPage: String, CaseIterable { case overview = "Overview", strength = "Strength", muscles = "Muscles" }

struct TrainingDashboard: View {
    let snapshot: TrainingSnapshot
    let exercises: [Exercise]
    let unit: String
    let detail: (Exercise) -> Void
    let allExercises: () -> Void
    let more: () -> Void
    @Binding var page: ProgressPage
    @AppStorage private var saved: String
    @State private var selectedID: UUID?
    @State private var editing = false
    @State private var showPlan = false
    @State private var weeks = 4

    init(snapshot: TrainingSnapshot, exercises: [Exercise], unit: String, userID: String, page: Binding<ProgressPage>,
         detail: @escaping (Exercise) -> Void, allExercises: @escaping () -> Void, more: @escaping () -> Void) {
        self.snapshot = snapshot
        self.exercises = exercises
        self.unit = unit
        self.detail = detail
        self.allExercises = allExercises
        self.more = more
        _page = page
        _saved = AppStorage(wrappedValue: "", "progress.pins.\(userID)")
    }

    private var pins: [Exercise] {
        let chosen = saved.split(separator: ",").compactMap { key in exercises.first { $0.id.uuidString == key } }
        return chosen.isEmpty ? Array(exercises.prefix(3)) : chosen
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch page {
            case .overview:
                week
                pinnedRows
                coverage
                Button { more() } label: {
                    Label("More trends & records", systemImage: "chart.bar.xaxis").frame(maxWidth: .infinity)
                }.buttonStyle(.bordered)
            case .strength:
                strength
            case .muscles:
                MuscleCoverage(snapshot: snapshot) { showPlan = true }
            }
        }
        .sheet(isPresented: $showPlan) { WeeklyPlanView() }
        .sheet(isPresented: $editing) {
            PinPicker(exercises: exercises, selection: pins.map(\.id)) { ids in
                saved = ids.map(\.uuidString).joined(separator: ",")
                selectedID = ids.first
            }
        }
    }

    private var week: some View {
        let targets = snapshot.scheduledDays
        let completed = snapshot.completedDays
        let done = targets.intersection(completed).count
        let upcoming = snapshot.plans.first {
            $0.status == .planned && !completed.contains(Calendar.current.startOfDay(for: $0.date))
        }
        return Button { showPlan = true } label: {
            VStack(spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("This week").font(.headline)
                        if let upcoming {
                            Text("Next · \(upcoming.template?.name ?? "Workout") · \(upcoming.date.formatted(.dateTime.weekday()))")
                        } else {
                            Text(targets.isEmpty ? "Plan my week" : done == targets.count ? "Plan complete" : "Review plan")
                        }
                    }.font(.caption).multilineTextAlignment(.leading)
                    Spacer()
                    Text(targets.isEmpty ? "\(snapshot.workoutCount) workouts" : "\(done) of \(targets.count)").bold().foregroundStyle(Color.groveAccent)
                    Image(systemName: "chevron.right").font(.caption)
                }
                HStack(spacing: 0) {
                    ForEach(snapshot.days, id: \.self) { day in
                        let plan = snapshot.plans.first { Calendar.current.isDate($0.date, inSameDayAs: day) }
                        let trained = completed.contains(day)
                        VStack(spacing: 4) {
                            Text(day, format: .dateTime.weekday(.narrow)).font(.caption)
                            Image(systemName: trained ? "checkmark" : plan?.isRestDay == true ? "moon" : plan == nil ? "minus" : "dumbbell")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(trained ? Color.groveCanvas : Color.groveAccent)
                                .frame(width: 29, height: 29)
                                .background(trained ? Color.groveAccent : .clear, in: Circle())
                                .overlay { if Calendar.current.isDateInToday(day) { Circle().stroke(Color.groveAccent) } }
                        }.frame(maxWidth: .infinity)
                    }
                }
            }.dashboardPanel()
        }.buttonStyle(.plain)
    }

    private var pinsHeader: some View {
        HStack {
            Text("Pinned lifts").font(.headline)
            if page == .overview { Text("4 weeks").font(.caption).foregroundStyle(Color.groveNeutral) }
            Spacer()
            if !pins.isEmpty { Button("Edit") { editing = true }.font(.subheadline) }
        }
    }

    private var pinnedRows: some View {
        VStack(alignment: .leading, spacing: 9) {
            pinsHeader
            if pins.isEmpty { Text("Finish an exercise to pin it here.").font(.subheadline) }
            ForEach(pins, id: \.id) { exercise in
                let history = snapshot.history(exercise, weeks: 4)
                Divider()
                Button {
                    selectedID = exercise.id
                    weeks = 4
                    page = .strength
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(exercise.name).font(.subheadline.weight(.semibold))
                            Text(history.last?.label(unit) ?? "No sets in 4 weeks").font(.caption).foregroundStyle(Color.groveNeutral)
                        }.multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if let first = history.first, let last = history.last {
                            if history.count > 1 {
                                MiniSparkline(dataPoints: history.map(\.value)).frame(width: 58, height: 25)
                            }
                            Text(last.change(from: first, unit: unit)).font(.caption.bold()).foregroundStyle(Color.groveAccent)
                        }
                        Image(systemName: "chevron.right").font(.caption2)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.dashboardPanel()
    }

    private var coverage: some View {
        Button { page = .muscles } label: {
            VStack(spacing: 8) {
                HStack {
                    Text("Muscle coverage").font(.headline)
                    Spacer()
                    Text("Sets this week").font(.caption)
                    Image(systemName: "chevron.right").font(.caption2)
                }
                HStack(spacing: 14) {
                    MuscleMap(snapshot: snapshot).frame(width: 125, height: 125)
                    VStack(spacing: 6) {
                        ForEach(snapshot.regions.prefix(4)) { region in
                            let sets = snapshot.muscles[region]?.sets ?? 0
                            HStack {
                                Text(region.rawValue)
                                Spacer()
                                Text(sets.setCount).bold()
                            }.font(.caption)
                            SwiftUI.ProgressView(value: sets, total: snapshot.peak).tint(Color.groveAccent)
                        }
                    }
                }
            }.dashboardPanel()
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var strength: some View {
        if let exercise = pins.first(where: { $0.id == selectedID }) ?? pins.first {
            let history = snapshot.history(exercise, weeks: weeks)
            VStack(alignment: .leading, spacing: 14) {
                pinsHeader
                ScrollViewReader { reader in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(pins, id: \.id) { lift in
                                let selected = exercise.id == lift.id
                                Button(lift.name) { selectedID = lift.id }
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 13).padding(.vertical, 10)
                                    .foregroundStyle(selected ? Color.groveCanvas : Color.groveInk)
                                    .background(selected ? Color.groveAccent : Color.groveAccent.opacity(0.09), in: Capsule())
                                    .accessibilityAddTraits(selected ? .isSelected : [])
                                    .id(lift.id)
                            }
                        }
                    }
                    .onChange(of: exercise.id, initial: true) { _, id in
                        reader.scrollTo(id, anchor: .center)
                    }
                }
                Picker("Time range", selection: $weeks) {
                    Text("4 weeks").tag(4)
                    Text("8 weeks").tag(8)
                }.pickerStyle(.segmented)
                if let first = history.first, let last = history.last {
                    Text(last.label(unit)).font(.title.bold())
                    Text(last.change(from: first, unit: unit) + " · \(weeks) weeks").foregroundStyle(Color.groveAccent)
                    if history.count > 1 {
                        Text(last.mode == .assisted ? "Assistance (\(unit))" : last.mode == .bodyweight ? "Max reps" : last.mode == .weighted ? "Added weight (\(unit))" : "Max weight (\(unit))").font(.caption)
                        ExerciseProgressChart(dataPoints: history.map { ProgressDataPoint(date: $0.date, value: $0.value) }, metric: .maxWeight)
                            .frame(height: 155)
                    } else {
                        Text("Your next comparable session will start the trend.").font(.subheadline)
                    }
                } else {
                    Text("No comparable working sets in this period.")
                }
                Button("Full exercise history") { detail(exercise) }
            }.dashboardPanel()
            if !history.isEmpty {
                VStack(spacing: 12) {
                    Text("Recent sessions").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(history.reversed().prefix(4)) { lift in
                        Divider()
                        HStack {
                            Text(lift.date, format: .dateTime.month().day())
                            Spacer()
                            Text(lift.label(unit)).bold()
                        }.font(.subheadline)
                    }
                }.dashboardPanel()
            }
        }
        Button("View all exercises", action: allExercises).buttonStyle(.bordered)
        NavigationLink("Personal records") { PersonalRecordsView() }.buttonStyle(.bordered)
    }
}

private struct PinPicker: View {
    let exercises: [Exercise]
    @State var selection: [UUID]
    let save: ([UUID]) -> Void
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("Choose up to three lifts") {
                    ForEach(exercises.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }, id: \.id) { exercise in
                        let pinned = selection.contains(exercise.id)
                        Button {
                            if pinned { selection.removeAll { $0 == exercise.id } }
                            else { selection.append(exercise.id) }
                        } label: {
                            Label(exercise.name, systemImage: pinned ? "checkmark.circle.fill" : "circle")
                        }.disabled(!pinned && selection.count >= 3)
                    }
                }.listRowBackground(Color.grovePanel)
            }
            .scrollContentBackground(.hidden)
            .groveNavigationBackdrop()
            .searchable(text: $query)
            .navigationTitle("Pinned lifts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(selection); dismiss() }.disabled(selection.isEmpty)
                }
            }
        }
    }
}
