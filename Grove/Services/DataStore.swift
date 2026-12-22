import SwiftData
import UIKit

/// Opens the database that holds everything on this phone.
///
/// If it can't be opened, `container` stays nil and the app shows `DataStoreErrorView`.
/// Never fall back to an empty or in-memory store: the app would look brand new, lose
/// whatever is logged, and tempt people to delete it, which erases the real data.
@MainActor @Observable
final class DataStore {
    private(set) var container: ModelContainer?
    private(set) var failure: Failure?

    struct Failure {
        let error: Error
        /// There was already a database here, so there may be workouts to protect.
        let hadData: Bool
        /// For whoever is helping: versions and the error, nothing the user entered.
        let details: String
    }

    @ObservationIgnored private let onOpen: (ModelContainer) -> Void
    /// Checked before the first try, because a failed open can leave a new file behind.
    @ObservationIgnored private var hadData: Bool?

    init(onOpen: @escaping (ModelContainer) -> Void) {
        self.onOpen = onOpen
        open()
    }

    /// Safe to call again after a failure, and does nothing once open. A failure can be
    /// temporary: the file is locked if a push starts the app before the phone's first unlock.
    func open() {
        guard container == nil else { return }
        let schema = Schema([
            User.self,
            Exercise.self,
            Workout.self,
            ExerciseLog.self,
            SetLog.self,
            WorkoutTemplate.self,
            WorkoutPlan.self,
            Achievement.self,
            PersonalRecord.self,
            CreatineLog.self
        ])
        let configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        let hadData = hadData ?? FileManager.default.fileExists(atPath: configuration.url.path)
        self.hadData = hadData

        do {
            #if DEBUG
            // `-GroveFailStore`: see the error screen without damaging any data.
            if ProcessInfo.processInfo.arguments.contains("-GroveFailStore") { throw CocoaError(.fileReadNoPermission) }
            #endif
            let opened = try ModelContainer(for: schema, configurations: [configuration])
            // Opening can succeed on a file that can't be read, and a failed query looks
            // like "no user yet" to the rest of the app.
            _ = try ModelContext(opened).fetchCount(FetchDescriptor<User>())
            onOpen(opened)
            container = opened
            failure = nil
        } catch {
            print("[Grove] ERROR: Couldn't open the database: \(error)")
            failure = Failure(error: error, hadData: hadData, details: Self.details(for: error, at: configuration.url))
        }
    }

    private static func details(for error: Error, at url: URL) -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int
        let free = (try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage

        var lines = [
            "Grove \(version) (\(build)) couldn't open its data",
            "iOS \(UIDevice.current.systemVersion), \(Date.now.formatted(.iso8601))",
            "File: \(size.map { "\($0) bytes" } ?? "missing or locked")",
            "Free space: \(free.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "unknown")",
            "Error: \(error)",
        ]
        var next: NSError? = error as NSError
        while let current = next, lines.count < 10 {
            lines.append("\(current.domain) \(current.code): \(current.localizedDescription)")
            next = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return lines.joined(separator: "\n")
    }
}
