import SwiftUI
import SwiftData
import UIKit
import BackgroundTasks
import WidgetKit
import CloudKit
import UserNotifications

class AppDelegate: NSObject, UIApplicationDelegate {
    // Set by GroveApp.init() immediately after these are constructed. AppDelegate is
    // instantiated by UIKit before GroveApp.init() runs, so these can't be passed in
    // as constructor params — this static handoff is the simplest safe alternative.
    static var modelContainer: ModelContainer?
    static var socialService: CloudKitSocialService?

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        return .portrait
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = NotificationService.shared
        application.registerForRemoteNotifications()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        // No-op: CKQuerySubscription push delivery doesn't require us to hand the
        // device token to CloudKit ourselves; this callback just needs to exist.
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("[Grove] Remote notification registration failed: \(error)")
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        guard let notification = CKNotification(fromRemoteNotificationDictionary: userInfo) as? CKQueryNotification,
              let container = Self.modelContainer,
              let socialService = Self.socialService else {
            completionHandler(.noData)
            return
        }
        Task {
            let result = await PushNotificationHandler.handle(
                notification: notification,
                modelContainer: container,
                socialService: socialService
            )
            completionHandler(result)
        }
    }
}

@main
struct GroveApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    let dataStore: DataStore
    let socialService: CloudKitSocialService

    init() {
        #if DEBUG
        // `-GrovePreviewSocial`: fill the social tab with SocialPreviewData so its layout can
        // be checked in a simulator without iCloud. Never compiled into release builds.
        socialService = ProcessInfo.processInfo.arguments.contains("-GrovePreviewSocial")
            ? SocialPreviewData.socialService
            : CloudKitSocialService()
        #else
        socialService = CloudKitSocialService()
        #endif
        AppDelegate.socialService = socialService

        let socialService = socialService
        dataStore = DataStore { container in
            AppDelegate.modelContainer = container
            socialService.postQueue.configure(modelContainer: container)
            Self.prepare(container)
        }
    }

    /// Seeds and migrations, run each time the database opens.
    private static func prepare(_ modelContainer: ModelContainer) {
        // Seed built-in exercises on first launch
        let context = ModelContext(modelContainer)
        ExerciseSeeds.seedExercises(context: context)

        // Migrate existing templates to 3 default sets
        let templates = (try? context.fetch(FetchDescriptor<WorkoutTemplate>())) ?? []
        for template in templates where template.defaultSets != 3 {
            template.defaultSets = 3
        }
        do {
            try context.save()
        } catch {
            print("[Grove] ERROR: Failed to save template migration: \(error)")
        }

        // Fix existing PR reps (one-time migration for records with wrong rep counts)
        PRDetectionService.fixExistingPRReps(context: context)
    }

    @State private var workoutSessionManager = WorkoutSessionManager()
    @State private var pendingTemplate: SharedTemplate?
    @Environment(\.scenePhase) private var scenePhase

    nonisolated private static let feedCheckTaskID = "com.grove.feedCheck"

    @ViewBuilder
    private var rootView: some View {
        #if DEBUG
        // `-GrovePlantGallery`: review every plant stage and species.
        // `-GroveBodyMapGallery`: review the muscle card with sample weeks.
        // `-GroveSetTableGallery`: review how sets are shown.
        if ProcessInfo.processInfo.arguments.contains("-GrovePlantGallery") {
            PlantGalleryView()
        } else if ProcessInfo.processInfo.arguments.contains("-GroveBodyMapGallery") {
            BodyMapGalleryView()
        } else if ProcessInfo.processInfo.arguments.contains("-GroveSetTableGallery") {
            SetTableGalleryView()
        } else {
            mainContent
        }
        #else
        mainContent
        #endif
    }

    private var mainContent: some View {
        ContentView()
            .environment(workoutSessionManager)
            .environment(socialService)
    }

    var body: some Scene {
        WindowGroup {
            if let container = dataStore.container {
                rootView
                    .onOpenURL { url in
                        if let template = SharedTemplate.from(url: url) {
                            pendingTemplate = template
                        }
                    }
                    .sheet(item: $pendingTemplate) { template in
                        TemplateImportSheet(sharedTemplate: template)
                    }
                    .modelContainer(container)
            } else if let failure = dataStore.failure {
                DataStoreErrorView(failure: failure, onRetry: dataStore.open)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .background:
                WidgetCenter.shared.reloadAllTimelines()
                if workoutSessionManager.hasActiveWorkout {
                    Task { @MainActor in
                        await NotificationService.shared.checkAuthorizationStatus()
                        NotificationService.shared.scheduleAbandonedWorkoutReminder()
                    }
                }
            case .active:
                // It may have failed only because the phone was still locked.
                dataStore.open()
                guard dataStore.container != nil else { return }
                Task { @MainActor in
                    NotificationService.shared.cancelAbandonedWorkoutReminder()
                    // Everyone in the grove first (someone may have joined, or changed
                    // their streak), since the feed only asks for posts from known people.
                    // Then new posts (for the Grove tab's badge) and their interactions.
                    await socialService.fetchFriends()
                    // Posts that failed earlier (also after a restart) get another try.
                    socialService.postQueue.retryWaiting()
                    await socialService.fetchFeed()
                    await socialService.checkAvailableSunlight()
                }
            default:
                break
            }
        }
        // Retired: friend-activity notifications are now visible CloudKit pushes.
        // Kept registered as a no-op so refresh requests already queued by older
        // builds still find a handler. Nothing submits new requests anymore.
        .backgroundTask(.appRefresh(Self.feedCheckTaskID)) {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.feedCheckTaskID)
        }
    }
}
