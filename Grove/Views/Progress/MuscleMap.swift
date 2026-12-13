import SwiftUI

/// Coordinates in the 1254 pt source artwork. The same paths drive colour and hit testing.
private struct MuscleShape: Shape {
    let region: TrainingRegion

    func path(in rect: CGRect) -> Path {
        var path = Path()
        func patch(_ coordinates: [CGFloat], mirror: CGFloat? = nil) {
            for axis in [nil, mirror].prefix(mirror == nil ? 1 : 2) {
                for i in stride(from: 0, to: coordinates.count, by: 2) {
                    let x = axis.map { 2 * $0 - coordinates[i] } ?? coordinates[i]
                    let p = CGPoint(x: x, y: coordinates[i + 1])
                    if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                path.closeSubpath()
            }
        }
        switch region {
        case .chest:
            patch([200,277,253,209,322,222,391,209,444,277,402,332,366,338,322,324,278,338,241,332])
        case .shoulders:
            patch([132,233,190,195,253,209,200,277,144,332], mirror: 322)
            patch([738,225,806,190,872,218,810,269,748,333], mirror: 933)
        case .biceps:
            patch([144,332,200,277,207,345,157,426,112,401], mirror: 322)
        case .triceps:
            patch([748,333,810,269,818,348,767,427,715,401], mirror: 933)
        case .core:
            patch([207,301,241,332,278,338,322,324,366,338,402,332,437,301,410,488,345,542,299,542,234,488])
        case .back:
            patch([818,192,888,152,978,152,1048,192,994,218,1056,269,1027,474,933,514,839,474,810,269,872,218])
        case .forearms:
            patch([112,401,157,426,109,568,49,551], mirror: 322)
            patch([715,401,767,427,713,570,665,547], mirror: 933)
        case .quads:
            patch([177,662,238,516,318,616,283,833,202,817], mirror: 322)
        case .glutes:
            patch([814,532,863,485,933,514,1003,485,1052,532,1040,659,933,614,826,659])
        case .hamstrings:
            patch([826,659,933,614,889,859,808,829,785,653,812,580], mirror: 933)
        case .calves:
            patch([169,859,212,810,283,833,243,1095,195,1108], mirror: 322)
            patch([777,868,808,829,889,859,843,1108,794,1090], mirror: 933)
        case .otherLegs, .fullBody: break
        }
        return path.applying(.init(scaleX: rect.width / 1254, y: rect.height / 1254))
    }
}

struct MuscleMap: View {
    let snapshot: TrainingSnapshot
    var select: ((TrainingRegion) -> Void)?
    private var illustration: some View {
        Image("MuscleAtlas").resizable().scaledToFit()
    }
    var body: some View {
        illustration
            .saturation(0)
            .brightness(0.12)
            .overlay {
                ZStack {
                    ForEach(TrainingRegion.allCases) { region in
                        let count = snapshot.muscles[region]?.sets ?? 0
                        let level = count / snapshot.peak
                        let shape = MuscleShape(region: region)
                        shape.fill(Color(red: 0.04, green: 0.49, blue: 0.23)
                            .opacity(count == 0 ? 0 : 0.15 + 0.85 * level))
                            .contentShape(shape)
                            .onTapGesture { select?(region) }
                    }
                }
                .mask { illustration }
                .blendMode(.multiply)
            }
            .compositingGroup()
            .aspectRatio(1, contentMode: .fit)
            .allowsHitTesting(select != nil)
            .accessibilityHidden(true) // The labelled buttons below provide the same actions.
    }
}

struct MuscleCoverage: View {
    let snapshot: TrainingSnapshot
    let plan: () -> Void
    @State private var selected: TrainingRegion?
    @State private var openPlan = false
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Two columns break names like "Shoulders" mid-word at accessibility sizes, so use one full-width column there.
    private var groupColumns: [GridItem] {
        typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 135))]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Sets this week").font(.headline)
                Spacer()
                Text(snapshot.days.first!.formatted(.dateTime.month().day()) + " – " +
                     snapshot.days.last!.formatted(.dateTime.month().day())).font(.caption)
            }
            Text("Tap a muscle on either figure.").font(.subheadline)
            MuscleMap(snapshot: snapshot) { selected = $0 }
                .frame(maxHeight: 365)
            HStack {
                Text("0 sets")
                Capsule().fill(LinearGradient(colors: [.gray.opacity(0.45), .mint.opacity(0.4), Color(red: 0.04, green: 0.49, blue: 0.23)], startPoint: .leading, endPoint: .trailing)).frame(height: 7)
                Text(snapshot.peak.setsLabel)
            }.font(.caption)
        }.dashboardPanel()
        VStack(alignment: .leading, spacing: 12) {
            Text("Muscle groups").font(.headline)
            LazyVGrid(columns: groupColumns, spacing: 8) {
                ForEach(snapshot.regions) { region in
                    Button {
                        selected = region
                    } label: {
                        HStack {
                            Text(region.rawValue).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 8)
                            Text((snapshot.muscles[region]?.sets ?? 0).setCount).bold()
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .background(Color.groveAccent.opacity(0.09), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("Each completed working set counts as 1 for its main muscle and ½ for each supporting muscle. Warmups are excluded.").font(.caption).foregroundStyle(Color.groveNeutral)
        }.dashboardPanel()
        .sheet(item: $selected, onDismiss: {
            if openPlan { openPlan = false; plan() }
        }) { region in
            let stats = snapshot.muscles[region] ?? TrainingSnapshot.Muscle()
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(stats.sets.setsLabel).font(.largeTitle.bold())
                        Text("This week · \(stats.previous.setCount) by this time last week").foregroundStyle(Color.groveNeutral)
                        Divider()
                        if let last = stats.last {
                            Text("Last trained \(last.formatted(.relative(presentation: .named)))").foregroundStyle(Color.groveAccent)
                        }
                        if stats.sets == 0 { Text("No working sets logged this week.") }
                        ForEach(stats.exercises.keys.sorted(), id: \.self) { name in
                            HStack {
                                Text(name)
                                Spacer()
                                Text((stats.exercises[name] ?? 0).setsLabel).bold()
                            }
                        }
                        if let next = stats.next {
                            Divider()
                            let name = next.template?.name ?? "Workout"
                            let day = next.date.formatted(date: .abbreviated, time: .omitted)
                            let comingUp = Text("Coming up · \(name) · \(day)")
                            Group {
                                if stats.nextIsSupporting {
                                    ViewThatFits(in: .horizontal) {
                                        HStack(spacing: 8) { comingUp; SupportingChip() }
                                        VStack(alignment: .leading, spacing: 6) { comingUp; SupportingChip() }
                                    }
                                } else {
                                    comingUp
                                }
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Coming up, \(name), \(day)\(stats.nextIsSupporting ? ", supporting muscle" : "")")
                        }
                        Button("View weekly plan") {
                            openPlan = true
                            selected = nil
                        }.buttonStyle(PrimaryButtonStyle())
                    }.padding()
                }
                .groveNavigationBackdrop()
                .navigationTitle(region.rawValue)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { selected = nil } }
            }.presentationDetents([.medium, .large])
        }
    }
}

/// Marks a planned workout that only trains this muscle as a supporting muscle.
private struct SupportingChip: View {
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let increased = contrast == .increased
        Text("Supporting")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.groveAccent)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color.groveAccent.opacity(increased ? 0.16 : 0.12), in: Capsule())
            .overlay {
                if increased { Capsule().strokeBorder(Color.groveAccent, lineWidth: 1) }
            }
            .fixedSize()
    }
}
