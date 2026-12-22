import Foundation
import SwiftData

struct ExerciseSeeds {

    struct SeedExercise {
        let name: String
        let group: MuscleGroup
        let subgroup: String?
        let isCompound: Bool
        let sortPriority: Int
        let isBodyweight: Bool

        init(name: String, group: MuscleGroup, subgroup: String?, isCompound: Bool, sortPriority: Int, isBodyweight: Bool = false) {
            self.name = name
            self.group = group
            self.subgroup = subgroup
            self.isCompound = isCompound
            self.sortPriority = sortPriority
            self.isBodyweight = isBodyweight
        }
    }

    static let builtInExercises: [SeedExercise] = [
        // MARK: - Chest (~18)
        SeedExercise(name: "Barbell Bench Press", group: .chest, subgroup: "Middle", isCompound: true, sortPriority: 10),
        SeedExercise(name: "Incline Barbell Press", group: .chest, subgroup: "Upper", isCompound: true, sortPriority: 12),
        SeedExercise(name: "Decline Barbell Press", group: .chest, subgroup: "Lower", isCompound: true, sortPriority: 14),
        SeedExercise(name: "Dumbbell Bench Press", group: .chest, subgroup: "Middle", isCompound: true, sortPriority: 20),
        SeedExercise(name: "Incline Dumbbell Press", group: .chest, subgroup: "Upper", isCompound: true, sortPriority: 22),
        SeedExercise(name: "Decline Dumbbell Press", group: .chest, subgroup: "Lower", isCompound: true, sortPriority: 24),
        SeedExercise(name: "Dumbbell Flyes", group: .chest, subgroup: "Inner", isCompound: false, sortPriority: 60),
        SeedExercise(name: "Incline Dumbbell Flyes", group: .chest, subgroup: "Upper", isCompound: false, sortPriority: 62),
        SeedExercise(name: "Cable Flyes", group: .chest, subgroup: "Inner", isCompound: false, sortPriority: 64),
        SeedExercise(name: "Cable Crossover", group: .chest, subgroup: "Inner", isCompound: false, sortPriority: 65),
        SeedExercise(name: "Low Cable Crossover", group: .chest, subgroup: "Upper", isCompound: false, sortPriority: 66),
        SeedExercise(name: "Push-Ups", group: .chest, subgroup: "Middle", isCompound: true, sortPriority: 30, isBodyweight: true),
        SeedExercise(name: "Wide Grip Push-Ups", group: .chest, subgroup: "Outer", isCompound: true, sortPriority: 32, isBodyweight: true),
        SeedExercise(name: "Chest Dips", group: .chest, subgroup: "Lower", isCompound: true, sortPriority: 25, isBodyweight: true),
        SeedExercise(name: "Machine Chest Press", group: .chest, subgroup: "Middle", isCompound: true, sortPriority: 35),
        SeedExercise(name: "Pec Deck", group: .chest, subgroup: "Inner", isCompound: false, sortPriority: 70),
        SeedExercise(name: "Landmine Press", group: .chest, subgroup: "Upper", isCompound: true, sortPriority: 28),
        SeedExercise(name: "Svend Press", group: .chest, subgroup: "Inner", isCompound: false, sortPriority: 72),
        SeedExercise(name: "Floor Press", group: .chest, subgroup: "Middle", isCompound: true, sortPriority: 26),

        // MARK: - Back (~22+)
        SeedExercise(name: "Deadlift", group: .back, subgroup: "Lower Back", isCompound: true, sortPriority: 10),
        SeedExercise(name: "Barbell Row", group: .back, subgroup: "Upper Back", isCompound: true, sortPriority: 12),
        SeedExercise(name: "Pendlay Row", group: .back, subgroup: "Upper Back", isCompound: true, sortPriority: 14),
        SeedExercise(name: "Dumbbell Row", group: .back, subgroup: "Lats", isCompound: true, sortPriority: 20),
        SeedExercise(name: "Kroc Row", group: .back, subgroup: "Lats", isCompound: true, sortPriority: 22),
        SeedExercise(name: "Pull-Ups", group: .back, subgroup: "Lats", isCompound: true, sortPriority: 15, isBodyweight: true),
        SeedExercise(name: "Chin-Ups", group: .back, subgroup: "Lats", isCompound: true, sortPriority: 16, isBodyweight: true),
        SeedExercise(name: "Wide Grip Pull-Ups", group: .back, subgroup: "Lats", isCompound: true, sortPriority: 17, isBodyweight: true),
        SeedExercise(name: "Neutral Grip Pull-Ups", group: .back, subgroup: "Lats", isCompound: true, sortPriority: 18, isBodyweight: true),
        SeedExercise(name: "Lat Pulldown", group: .back, subgroup: "Lats", isCompound: true, sortPriority: 25),
        SeedExercise(name: "Close Grip Lat Pulldown", group: .back, subgroup: "Lats", isCompound: true, sortPriority: 26),
        SeedExercise(name: "Seated Cable Row", group: .back, subgroup: "Upper Back", isCompound: true, sortPriority: 28),
        SeedExercise(name: "Single Arm Cable Row", group: .back, subgroup: "Lats", isCompound: false, sortPriority: 50),
        SeedExercise(name: "T-Bar Row", group: .back, subgroup: "Upper Back", isCompound: true, sortPriority: 19),
        SeedExercise(name: "Face Pulls", group: .back, subgroup: "Upper Back", isCompound: false, sortPriority: 55),
        SeedExercise(name: "Hyperextensions", group: .back, subgroup: "Lower Back", isCompound: false, sortPriority: 60),
        SeedExercise(name: "Back Extensions", group: .back, subgroup: "Lower Back", isCompound: false, sortPriority: 62),
        SeedExercise(name: "Reverse Hyperextension", group: .back, subgroup: "Lower Back", isCompound: false, sortPriority: 64),
        SeedExercise(name: "Good Mornings", group: .back, subgroup: "Lower Back", isCompound: true, sortPriority: 30),
        SeedExercise(name: "Straight Arm Pulldown", group: .back, subgroup: "Lats", isCompound: false, sortPriority: 56),
        SeedExercise(name: "Meadows Row", group: .back, subgroup: "Lats", isCompound: true, sortPriority: 24),
        SeedExercise(name: "Chest Supported Row", group: .back, subgroup: "Upper Back", isCompound: true, sortPriority: 23),
        SeedExercise(name: "Inverted Row", group: .back, subgroup: "Upper Back", isCompound: true, sortPriority: 32, isBodyweight: true),
        SeedExercise(name: "Rack Pulls", group: .back, subgroup: "Lower Back", isCompound: true, sortPriority: 13),
        SeedExercise(name: "Snatch Grip Deadlift", group: .back, subgroup: "Upper Back", isCompound: true, sortPriority: 11),
        SeedExercise(name: "Seal Row", group: .back, subgroup: "Upper Back", isCompound: true, sortPriority: 21),

        // MARK: - Shoulders (~18)
        SeedExercise(name: "Overhead Press", group: .shoulders, subgroup: "Front Delts", isCompound: true, sortPriority: 10),
        SeedExercise(name: "Dumbbell Shoulder Press", group: .shoulders, subgroup: "Front Delts", isCompound: true, sortPriority: 12),
        SeedExercise(name: "Arnold Press", group: .shoulders, subgroup: "Front Delts", isCompound: true, sortPriority: 14),
        SeedExercise(name: "Seated Dumbbell Press", group: .shoulders, subgroup: "Front Delts", isCompound: true, sortPriority: 13),
        SeedExercise(name: "Push Press", group: .shoulders, subgroup: "Front Delts", isCompound: true, sortPriority: 11),
        SeedExercise(name: "Lateral Raises", group: .shoulders, subgroup: "Side Delts", isCompound: false, sortPriority: 50),
        SeedExercise(name: "Front Raises", group: .shoulders, subgroup: "Front Delts", isCompound: false, sortPriority: 55),
        SeedExercise(name: "Rear Delt Flyes", group: .shoulders, subgroup: "Rear Delts", isCompound: false, sortPriority: 52),
        SeedExercise(name: "Upright Row", group: .shoulders, subgroup: "Side Delts", isCompound: true, sortPriority: 25),
        SeedExercise(name: "Shrugs", group: .shoulders, subgroup: "Traps", isCompound: false, sortPriority: 60),
        SeedExercise(name: "Dumbbell Shrugs", group: .shoulders, subgroup: "Traps", isCompound: false, sortPriority: 62),
        SeedExercise(name: "Cable Lateral Raise", group: .shoulders, subgroup: "Side Delts", isCompound: false, sortPriority: 51),
        SeedExercise(name: "Machine Shoulder Press", group: .shoulders, subgroup: "Front Delts", isCompound: true, sortPriority: 30),
        SeedExercise(name: "Reverse Pec Deck", group: .shoulders, subgroup: "Rear Delts", isCompound: false, sortPriority: 54),
        SeedExercise(name: "Lu Raises", group: .shoulders, subgroup: "Front Delts", isCompound: false, sortPriority: 56),
        SeedExercise(name: "Cable Face Pull", group: .shoulders, subgroup: "Rear Delts", isCompound: false, sortPriority: 53),
        SeedExercise(name: "Plate Front Raise", group: .shoulders, subgroup: "Front Delts", isCompound: false, sortPriority: 57),
        SeedExercise(name: "Band Pull Apart", group: .shoulders, subgroup: "Rear Delts", isCompound: false, sortPriority: 58),

        // MARK: - Biceps (~14)
        SeedExercise(name: "Barbell Curl", group: .biceps, subgroup: "Both Heads", isCompound: false, sortPriority: 50),
        SeedExercise(name: "Dumbbell Curl", group: .biceps, subgroup: "Both Heads", isCompound: false, sortPriority: 52),
        SeedExercise(name: "Hammer Curl", group: .biceps, subgroup: "Long Head", isCompound: false, sortPriority: 54),
        SeedExercise(name: "Preacher Curl", group: .biceps, subgroup: "Short Head", isCompound: false, sortPriority: 56),
        SeedExercise(name: "Incline Dumbbell Curl", group: .biceps, subgroup: "Long Head", isCompound: false, sortPriority: 58),
        SeedExercise(name: "Cable Curl", group: .biceps, subgroup: "Both Heads", isCompound: false, sortPriority: 60),
        SeedExercise(name: "Concentration Curl", group: .biceps, subgroup: "Short Head", isCompound: false, sortPriority: 62),
        SeedExercise(name: "EZ Bar Curl", group: .biceps, subgroup: "Both Heads", isCompound: false, sortPriority: 51),
        SeedExercise(name: "Spider Curl", group: .biceps, subgroup: "Short Head", isCompound: false, sortPriority: 64),
        SeedExercise(name: "Reverse Curl", group: .biceps, subgroup: "Brachialis", isCompound: false, sortPriority: 66),
        SeedExercise(name: "Zottman Curl", group: .biceps, subgroup: "Both Heads", isCompound: false, sortPriority: 55),
        SeedExercise(name: "Bayesian Curl", group: .biceps, subgroup: "Long Head", isCompound: false, sortPriority: 68),
        SeedExercise(name: "Cable Hammer Curl", group: .biceps, subgroup: "Long Head", isCompound: false, sortPriority: 61),
        SeedExercise(name: "Machine Curl", group: .biceps, subgroup: "Both Heads", isCompound: false, sortPriority: 70),

        // MARK: - Triceps (~14)
        SeedExercise(name: "Tricep Pushdown", group: .triceps, subgroup: "Lateral Head", isCompound: false, sortPriority: 50),
        SeedExercise(name: "Rope Pushdown", group: .triceps, subgroup: "Lateral Head", isCompound: false, sortPriority: 52),
        SeedExercise(name: "Overhead Tricep Extension", group: .triceps, subgroup: "Long Head", isCompound: false, sortPriority: 54),
        SeedExercise(name: "Skull Crushers", group: .triceps, subgroup: "All Heads", isCompound: false, sortPriority: 51),
        SeedExercise(name: "Close Grip Bench Press", group: .triceps, subgroup: "All Heads", isCompound: true, sortPriority: 10),
        SeedExercise(name: "Tricep Dips", group: .triceps, subgroup: "All Heads", isCompound: true, sortPriority: 15, isBodyweight: true),
        SeedExercise(name: "Diamond Push-Ups", group: .triceps, subgroup: "All Heads", isCompound: true, sortPriority: 20, isBodyweight: true),
        SeedExercise(name: "Cable Overhead Extension", group: .triceps, subgroup: "Long Head", isCompound: false, sortPriority: 56),
        SeedExercise(name: "Tricep Kickbacks", group: .triceps, subgroup: "Lateral Head", isCompound: false, sortPriority: 65),
        SeedExercise(name: "JM Press", group: .triceps, subgroup: "All Heads", isCompound: true, sortPriority: 18),
        SeedExercise(name: "Dumbbell Skull Crushers", group: .triceps, subgroup: "All Heads", isCompound: false, sortPriority: 53),
        SeedExercise(name: "Single Arm Pushdown", group: .triceps, subgroup: "Lateral Head", isCompound: false, sortPriority: 60),
        SeedExercise(name: "Bench Dips", group: .triceps, subgroup: "All Heads", isCompound: true, sortPriority: 25, isBodyweight: true),
        SeedExercise(name: "Overhead Rope Extension", group: .triceps, subgroup: "Long Head", isCompound: false, sortPriority: 55),

        // MARK: - Legs (~35)
        SeedExercise(name: "Barbell Squat", group: .legs, subgroup: "Quads", isCompound: true, sortPriority: 10),
        SeedExercise(name: "Front Squat", group: .legs, subgroup: "Quads", isCompound: true, sortPriority: 11),
        SeedExercise(name: "Leg Press", group: .legs, subgroup: "Quads", isCompound: true, sortPriority: 20),
        SeedExercise(name: "Hack Squat", group: .legs, subgroup: "Quads", isCompound: true, sortPriority: 22),
        SeedExercise(name: "Goblet Squat", group: .legs, subgroup: "Quads", isCompound: true, sortPriority: 25),
        SeedExercise(name: "Bulgarian Split Squat", group: .legs, subgroup: "Quads", isCompound: true, sortPriority: 18),
        SeedExercise(name: "Lunges", group: .legs, subgroup: "Quads", isCompound: true, sortPriority: 24),
        SeedExercise(name: "Walking Lunges", group: .legs, subgroup: "Quads", isCompound: true, sortPriority: 26),
        SeedExercise(name: "Reverse Lunges", group: .legs, subgroup: "Quads", isCompound: true, sortPriority: 27),
        SeedExercise(name: "Leg Extension", group: .legs, subgroup: "Quads", isCompound: false, sortPriority: 50),
        SeedExercise(name: "Sissy Squat", group: .legs, subgroup: "Quads", isCompound: false, sortPriority: 55, isBodyweight: true),
        SeedExercise(name: "Pistol Squat", group: .legs, subgroup: "Quads", isCompound: true, sortPriority: 28, isBodyweight: true),
        SeedExercise(name: "Smith Machine Squat", group: .legs, subgroup: "Quads", isCompound: true, sortPriority: 23),
        SeedExercise(name: "Belt Squat", group: .legs, subgroup: "Quads", isCompound: true, sortPriority: 21),
        SeedExercise(name: "Romanian Deadlift", group: .legs, subgroup: "Hamstrings", isCompound: true, sortPriority: 12),
        SeedExercise(name: "Stiff Leg Deadlift", group: .legs, subgroup: "Hamstrings", isCompound: true, sortPriority: 14),
        SeedExercise(name: "Single Leg Romanian Deadlift", group: .legs, subgroup: "Hamstrings", isCompound: true, sortPriority: 19),
        SeedExercise(name: "Leg Curl", group: .legs, subgroup: "Hamstrings", isCompound: false, sortPriority: 52),
        SeedExercise(name: "Seated Leg Curl", group: .legs, subgroup: "Hamstrings", isCompound: false, sortPriority: 53),
        SeedExercise(name: "Nordic Hamstring Curl", group: .legs, subgroup: "Hamstrings", isCompound: false, sortPriority: 54, isBodyweight: true),
        SeedExercise(name: "Glute Ham Raise", group: .legs, subgroup: "Hamstrings", isCompound: true, sortPriority: 30, isBodyweight: true),
        SeedExercise(name: "Hip Thrust", group: .legs, subgroup: "Glutes", isCompound: true, sortPriority: 15),
        SeedExercise(name: "Barbell Hip Thrust", group: .legs, subgroup: "Glutes", isCompound: true, sortPriority: 13),
        SeedExercise(name: "Glute Bridge", group: .legs, subgroup: "Glutes", isCompound: false, sortPriority: 56, isBodyweight: true),
        SeedExercise(name: "Cable Kickback", group: .legs, subgroup: "Glutes", isCompound: false, sortPriority: 65),
        SeedExercise(name: "Cable Pull Through", group: .legs, subgroup: "Glutes", isCompound: false, sortPriority: 60),
        SeedExercise(name: "Step Ups", group: .legs, subgroup: "Glutes", isCompound: true, sortPriority: 29, isBodyweight: true),
        SeedExercise(name: "Sumo Deadlift", group: .legs, subgroup: "Glutes", isCompound: true, sortPriority: 16),
        SeedExercise(name: "Kickbacks (Machine)", group: .legs, subgroup: "Glutes", isCompound: false, sortPriority: 66),
        SeedExercise(name: "Calf Raises", group: .legs, subgroup: "Calves", isCompound: false, sortPriority: 70),
        SeedExercise(name: "Seated Calf Raise", group: .legs, subgroup: "Calves", isCompound: false, sortPriority: 72),
        SeedExercise(name: "Donkey Calf Raise", group: .legs, subgroup: "Calves", isCompound: false, sortPriority: 74),
        SeedExercise(name: "Single Leg Calf Raise", group: .legs, subgroup: "Calves", isCompound: false, sortPriority: 76, isBodyweight: true),
        SeedExercise(name: "Adductor Machine", group: .legs, subgroup: "Adductors", isCompound: false, sortPriority: 80),
        SeedExercise(name: "Abductor Machine", group: .legs, subgroup: "Abductors", isCompound: false, sortPriority: 82),
        SeedExercise(name: "Copenhagen Plank", group: .legs, subgroup: "Adductors", isCompound: false, sortPriority: 84, isBodyweight: true),
        SeedExercise(name: "Box Squat", group: .legs, subgroup: "Quads", isCompound: true, sortPriority: 17),

        // MARK: - Core (~18)
        SeedExercise(name: "Crunches", group: .core, subgroup: "Upper Abs", isCompound: false, sortPriority: 50, isBodyweight: true),
        SeedExercise(name: "Sit-Ups", group: .core, subgroup: "Upper Abs", isCompound: false, sortPriority: 52, isBodyweight: true),
        SeedExercise(name: "Leg Raises", group: .core, subgroup: "Lower Abs", isCompound: false, sortPriority: 54, isBodyweight: true),
        SeedExercise(name: "Hanging Leg Raise", group: .core, subgroup: "Lower Abs", isCompound: false, sortPriority: 51, isBodyweight: true),
        SeedExercise(name: "Hanging Knee Raise", group: .core, subgroup: "Lower Abs", isCompound: false, sortPriority: 53, isBodyweight: true),
        SeedExercise(name: "Plank", group: .core, subgroup: "All", isCompound: false, sortPriority: 55, isBodyweight: true),
        SeedExercise(name: "Side Plank", group: .core, subgroup: "Obliques", isCompound: false, sortPriority: 58, isBodyweight: true),
        SeedExercise(name: "Russian Twist", group: .core, subgroup: "Obliques", isCompound: false, sortPriority: 60, isBodyweight: true),
        SeedExercise(name: "Cable Woodchop", group: .core, subgroup: "Obliques", isCompound: false, sortPriority: 56),
        SeedExercise(name: "Ab Wheel Rollout", group: .core, subgroup: "All", isCompound: false, sortPriority: 50, isBodyweight: true),
        SeedExercise(name: "Dead Bug", group: .core, subgroup: "All", isCompound: false, sortPriority: 57, isBodyweight: true),
        SeedExercise(name: "Mountain Climbers", group: .core, subgroup: "All", isCompound: false, sortPriority: 62, isBodyweight: true),
        SeedExercise(name: "Bicycle Crunches", group: .core, subgroup: "Obliques", isCompound: false, sortPriority: 59, isBodyweight: true),
        SeedExercise(name: "Cable Crunch", group: .core, subgroup: "Upper Abs", isCompound: false, sortPriority: 55),
        SeedExercise(name: "Pallof Press", group: .core, subgroup: "All", isCompound: false, sortPriority: 52),
        SeedExercise(name: "Decline Sit-Ups", group: .core, subgroup: "Upper Abs", isCompound: false, sortPriority: 56, isBodyweight: true),
        SeedExercise(name: "Dragon Flag", group: .core, subgroup: "All", isCompound: false, sortPriority: 51, isBodyweight: true),
        SeedExercise(name: "Toe Touches", group: .core, subgroup: "Upper Abs", isCompound: false, sortPriority: 64, isBodyweight: true),
        SeedExercise(name: "Flutter Kicks", group: .core, subgroup: "Lower Abs", isCompound: false, sortPriority: 63, isBodyweight: true),
        SeedExercise(name: "V-Ups", group: .core, subgroup: "All", isCompound: false, sortPriority: 54, isBodyweight: true),
        SeedExercise(name: "Machine Crunch", group: .core, subgroup: "Upper Abs", isCompound: false, sortPriority: 51),

        // MARK: - Full Body (~14)
        SeedExercise(name: "Clean and Press", group: .fullBody, subgroup: nil, isCompound: true, sortPriority: 10),
        SeedExercise(name: "Thrusters", group: .fullBody, subgroup: nil, isCompound: true, sortPriority: 12),
        SeedExercise(name: "Burpees", group: .fullBody, subgroup: nil, isCompound: true, sortPriority: 30, isBodyweight: true),
        SeedExercise(name: "Kettlebell Swing", group: .fullBody, subgroup: nil, isCompound: true, sortPriority: 15),
        SeedExercise(name: "Turkish Get Up", group: .fullBody, subgroup: nil, isCompound: true, sortPriority: 20),
        SeedExercise(name: "Man Makers", group: .fullBody, subgroup: nil, isCompound: true, sortPriority: 25),
        SeedExercise(name: "Battle Ropes", group: .fullBody, subgroup: nil, isCompound: true, sortPriority: 35),
        SeedExercise(name: "Farmer's Walk", group: .fullBody, subgroup: nil, isCompound: true, sortPriority: 18),
        SeedExercise(name: "Power Clean", group: .fullBody, subgroup: nil, isCompound: true, sortPriority: 11),
        SeedExercise(name: "Hang Clean", group: .fullBody, subgroup: nil, isCompound: true, sortPriority: 13),
        SeedExercise(name: "Snatch", group: .fullBody, subgroup: nil, isCompound: true, sortPriority: 14),
        SeedExercise(name: "Devil Press", group: .fullBody, subgroup: nil, isCompound: true, sortPriority: 28),
        SeedExercise(name: "Sled Push", group: .fullBody, subgroup: nil, isCompound: true, sortPriority: 22),
        SeedExercise(name: "Sled Pull", group: .fullBody, subgroup: nil, isCompound: true, sortPriority: 24),
    ]

    /// Built-ins whose main muscle isn't the one their library group suggests. Traps are drawn as part of the back.
    static let mainMuscleOverrides: [String: BodyRegion] = [
        "Shrugs": .back, "Dumbbell Shrugs": .back, // Traps, listed under Shoulders
        "Face Pulls": .shoulders,                  // Rear delts, like Cable Face Pull
    ]

    /// Supporting muscles for built-in exercises, credited at half a set on the body map.
    /// Full Body entries list every region worked; the first one counts as the primary.
    static let supportingMuscles: [String: [BodyRegion]] = {
        let press: [BodyRegion] = [.triceps, .shoulders]
        let row: [BodyRegion] = [.biceps, .shoulders]
        let pullUp: [BodyRegion] = [.biceps, .forearms]
        let squat: [BodyRegion] = [.glutes]
        let lunge: [BodyRegion] = [.glutes, .hamstrings]
        let hinge: [BodyRegion] = [.glutes, .back]
        let overhead: [BodyRegion] = [.triceps]
        let tricepPress: [BodyRegion] = [.chest, .shoulders]
        let clean: [BodyRegion] = [.back, .glutes, .hamstrings, .quads]

        var map: [String: [BodyRegion]] = [:]
        func tag(_ names: [String], _ regions: [BodyRegion]) {
            for name in names { map[name] = regions }
        }

        // Chest
        tag(["Barbell Bench Press", "Incline Barbell Press", "Decline Barbell Press",
             "Dumbbell Bench Press", "Incline Dumbbell Press", "Decline Dumbbell Press",
             "Push-Ups", "Wide Grip Push-Ups", "Chest Dips", "Machine Chest Press", "Floor Press"], press)
        tag(["Landmine Press"], [.shoulders, .triceps])

        // Back
        tag(["Deadlift"], [.hamstrings, .glutes, .forearms])
        tag(["Snatch Grip Deadlift"], [.hamstrings, .glutes, .forearms])
        tag(["Rack Pulls"], [.hamstrings, .glutes, .forearms])
        tag(["Hyperextensions", "Back Extensions", "Reverse Hyperextension"], [.glutes, .hamstrings])
        tag(["Shrugs", "Dumbbell Shrugs"], [.forearms])
        tag(["Good Mornings"], [.hamstrings, .glutes])
        tag(["Barbell Row", "Pendlay Row", "Dumbbell Row", "Seated Cable Row", "Single Arm Cable Row", "T-Bar Row",
             "Meadows Row", "Chest Supported Row", "Inverted Row", "Seal Row"], row)
        tag(["Kroc Row"], [.biceps, .shoulders, .forearms])
        tag(["Pull-Ups", "Chin-Ups", "Wide Grip Pull-Ups", "Neutral Grip Pull-Ups"], pullUp)
        tag(["Lat Pulldown", "Close Grip Lat Pulldown"], [.biceps])

        // Shoulders
        tag(["Overhead Press", "Dumbbell Shoulder Press", "Arnold Press",
             "Seated Dumbbell Press", "Machine Shoulder Press"], overhead)
        tag(["Push Press"], [.triceps, .quads])
        tag(["Upright Row"], [.back, .biceps])
        tag(["Face Pulls", "Cable Face Pull", "Rear Delt Flyes", "Reverse Pec Deck", "Band Pull Apart"], [.back])

        // Biceps
        tag(["Hammer Curl", "Cable Hammer Curl", "Reverse Curl", "Zottman Curl"], [.forearms])

        // Triceps
        tag(["Close Grip Bench Press", "Tricep Dips", "Diamond Push-Ups"], tricepPress)
        tag(["JM Press"], [.chest])
        tag(["Bench Dips"], [.shoulders])

        // Legs
        tag(["Barbell Squat", "Box Squat", "Smith Machine Squat", "Belt Squat", "Hack Squat",
             "Leg Press", "Goblet Squat", "Pistol Squat"], squat)
        tag(["Front Squat"], [.glutes, .core])
        tag(["Bulgarian Split Squat", "Lunges", "Walking Lunges", "Reverse Lunges"], lunge)
        tag(["Romanian Deadlift", "Stiff Leg Deadlift", "Single Leg Romanian Deadlift"], hinge)
        tag(["Glute Ham Raise"], [.glutes])
        tag(["Hip Thrust", "Barbell Hip Thrust", "Glute Bridge", "Cable Pull Through"], [.hamstrings])
        tag(["Copenhagen Plank"], [.core])
        tag(["Step Ups"], [.quads])
        tag(["Sumo Deadlift"], [.quads, .hamstrings, .back, .forearms])

        // Full Body (first region is the primary)
        tag(["Clean and Press"], [.shoulders, .quads, .glutes, .back, .triceps])
        tag(["Thrusters"], [.quads, .shoulders, .glutes, .triceps])
        tag(["Burpees"], [.chest, .quads, .core, .shoulders])
        tag(["Kettlebell Swing"], [.glutes, .hamstrings, .back, .core])
        tag(["Turkish Get Up"], [.shoulders, .core, .glutes])
        tag(["Man Makers"], [.shoulders, .chest, .back, .quads, .core])
        tag(["Battle Ropes"], [.shoulders, .core, .forearms])
        tag(["Farmer's Walk"], [.forearms, .back, .core])
        tag(["Power Clean", "Hang Clean"], clean)
        tag(["Snatch"], [.back, .glutes, .shoulders, .hamstrings, .quads])
        tag(["Devil Press"], [.shoulders, .chest, .glutes, .hamstrings])
        tag(["Sled Push"], [.quads, .glutes, .calves])
        tag(["Sled Pull"], [.hamstrings, .back, .glutes])
        return map
    }()

    /// Seeds the database with built-in exercises, adding any new ones that don't already exist
    static func seedExercises(context: ModelContext) {
        let descriptor = FetchDescriptor<Exercise>(
            predicate: #Predicate { $0.isBuiltIn == true }
        )

        let existingExercises = (try? context.fetch(descriptor)) ?? []
        let existingNames = Set(existingExercises.map { $0.name })

        // Update compound/sortPriority/isBodyweight on existing exercises
        let seedLookup = Dictionary(uniqueKeysWithValues: builtInExercises.map { ($0.name, $0) })
        for exercise in existingExercises {
            if let seed = seedLookup[exercise.name] {
                if exercise.sortPriority == 50 && seed.sortPriority != 50 {
                    exercise.isCompound = seed.isCompound
                    exercise.sortPriority = seed.sortPriority
                }
                // Migrate isBodyweight flag to existing exercises
                if seed.isBodyweight && !exercise.isBodyweight {
                    exercise.isBodyweight = true
                }
            }
        }

        var added = 0
        for exerciseData in builtInExercises {
            guard !existingNames.contains(exerciseData.name) else { continue }
            let exercise = Exercise(
                name: exerciseData.name,
                muscleGroup: exerciseData.group,
                muscleSubgroup: exerciseData.subgroup,
                isBuiltIn: true,
                isCompound: exerciseData.isCompound,
                sortPriority: exerciseData.sortPriority,
                isBodyweight: exerciseData.isBodyweight
            )
            context.insert(exercise)
            added += 1
        }

        if added > 0 || !existingExercises.isEmpty {
            try? context.save()
        }
    }

    /// Returns exercises filtered by muscle group
    static func exercises(for muscleGroup: MuscleGroup) -> [SeedExercise] {
        builtInExercises.filter { $0.group == muscleGroup }
    }

    /// Returns a random selection of exercises for a given muscle group
    static func randomExercises(for muscleGroup: MuscleGroup, count: Int = 5) -> [SeedExercise] {
        Array(exercises(for: muscleGroup).shuffled().prefix(count))
    }
}
