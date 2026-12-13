import Foundation

/// Muscle info for one shared exercise, so a friend's custom exercises import with the right muscles.
struct SharedExerciseInfo: Codable, Sendable, Hashable {
    let name: String
    let group: String          // MuscleGroup.rawValue
    let subgroup: String?
    let secondary: [String]?   // TrainingRegion storage keys

    var muscleGroup: MuscleGroup? { MuscleGroup(rawValue: group) }

    init(name: String, group: String, subgroup: String?, secondary: [String]?) {
        self.name = name
        self.group = group
        self.subgroup = subgroup
        self.secondary = secondary
    }

    init(exercise: Exercise) {
        self.init(
            name: exercise.name,
            group: exercise.muscleGroup.rawValue,
            subgroup: exercise.muscleSubgroup,
            secondary: exercise.secondaryMuscles.isEmpty ? nil : exercise.secondaryMuscles
        )
    }

    /// Reads the optional muscle keys of a feed post's exercise entry; nil for posts from older app versions.
    init?(feedEntry entry: [String: Any], name: String) {
        guard let group = entry["group"] as? String else { return nil }
        self.init(
            name: name,
            group: group,
            subgroup: entry["subgroup"] as? String,
            secondary: entry["secondary"] as? [String]
        )
    }
}

struct SharedTemplate: Codable, Identifiable, Sendable {
    var id: UUID

    let name: String
    let category: String           // TemplateCategory.rawValue
    let exerciseNames: [String]    // ordered, matched by name on import
    let defaultSets: Int
    let defaultReps: Int
    let sharedBy: String?          // attribution ("Sarah"), nil for direct shares
    let exerciseDetails: [SharedExerciseInfo]?  // nil in shares from older app versions

    enum CodingKeys: String, CodingKey {
        case name, category, exerciseNames, defaultSets, defaultReps, sharedBy, exerciseDetails
    }

    init(name: String, category: String, exerciseNames: [String], defaultSets: Int, defaultReps: Int, sharedBy: String?,
         exerciseDetails: [SharedExerciseInfo]? = nil) {
        self.id = UUID()
        self.name = name
        self.category = category
        self.exerciseNames = exerciseNames
        self.defaultSets = defaultSets
        self.defaultReps = defaultReps
        self.sharedBy = sharedBy
        self.exerciseDetails = exerciseDetails
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = UUID()
        self.name = try container.decode(String.self, forKey: .name)
        self.category = try container.decode(String.self, forKey: .category)
        self.exerciseNames = try container.decode([String].self, forKey: .exerciseNames)
        self.defaultSets = try container.decode(Int.self, forKey: .defaultSets)
        self.defaultReps = try container.decode(Int.self, forKey: .defaultReps)
        self.sharedBy = try container.decodeIfPresent(String.self, forKey: .sharedBy)
        self.exerciseDetails = try container.decodeIfPresent([SharedExerciseInfo].self, forKey: .exerciseDetails)
    }

    // MARK: - URL Encoding / Decoding

    func toURL() -> URL? {
        guard let data = try? JSONEncoder().encode(self),
              let base64 = data.base64EncodedString()
                .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        return URL(string: "grove://template?data=\(base64)")
    }

    static func from(url: URL) -> SharedTemplate? {
        guard url.scheme == "grove", url.host == "template",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let base64 = components.queryItems?.first(where: { $0.name == "data" })?.value,
              let data = Data(base64Encoded: base64) else { return nil }
        return try? JSONDecoder().decode(SharedTemplate.self, from: data)
    }

    // MARK: - From Feed Item

    static func from(feedItem: SharedWorkoutItem) -> SharedTemplate {
        let exercises = feedItem.parsedExercises
        let category = feedItem.templateCategory ?? inferCategory(from: exercises.map(\.name))
        return SharedTemplate(
            name: feedItem.workoutName,
            category: category,
            exerciseNames: exercises.map(\.name),
            defaultSets: 3,
            defaultReps: 10,
            sharedBy: feedItem.friendName,
            exerciseDetails: exercises.compactMap(\.info)
        )
    }

    // MARK: - Category Inference

    static func inferCategory(from exerciseNames: [String]) -> String {
        let seedLookup = Dictionary(
            ExerciseSeeds.builtInExercises.map { ($0.name.lowercased(), $0.group) },
            uniquingKeysWith: { first, _ in first }
        )

        let groups = exerciseNames.compactMap { seedLookup[$0.lowercased()] }
        guard !groups.isEmpty else { return TemplateCategory.custom.rawValue }

        let groupSet = Set(groups)

        // Match against known category muscle group patterns (order matters — more specific first)
        let patterns: [(TemplateCategory, Set<MuscleGroup>)] = [
            (.legs, [.legs]),
            (.legs, [.legs, .core]),
            (.shoulders, [.shoulders]),
            (.chestTriceps, [.chest, .triceps]),
            (.backBiceps, [.back, .biceps]),
            (.push, [.chest, .shoulders, .triceps]),
            (.pull, [.back, .biceps]),
            (.lower, [.legs, .core]),
            (.upper, [.chest, .back, .shoulders, .biceps, .triceps]),
        ]

        for (category, muscles) in patterns {
            if groupSet.isSubset(of: muscles) {
                return category.rawValue
            }
        }

        return TemplateCategory.custom.rawValue
    }
}
