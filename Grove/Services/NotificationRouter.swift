import CloudKit
import Foundation

/// Where a tapped notification should take the user.
enum NotificationRoute: Equatable, Sendable {
    /// A post in the feed, by its `SharedWorkout` record name.
    case post(recordName: String, authorID: String?)
    /// An `Interaction` record (e.g. a seed) whose post is unknown: resolve its
    /// `workoutRecordName` first, falling back to the sender's profile.
    case interaction(recordName: String, senderID: String?)
    /// Someone's profile.
    case profile(userID: String)
    /// The Grove tab.
    case feed
    /// The Today tab.
    case today
    /// The workout in progress, expanded.
    case activeWorkout

    /// Key in a local notification's `userInfo` naming the route.
    nonisolated static let routeKey = "groveRoute"
    nonisolated static let userIDKey = "groveUserID"
    nonisolated static let recordNameKey = "groveRecordName"

    /// `userInfo` for a local notification that should open `route`.
    nonisolated var userInfo: [String: String] {
        switch self {
        case .post(let recordName, let authorID):
            var info = [Self.routeKey: "post", Self.recordNameKey: recordName]
            info[Self.userIDKey] = authorID
            return info
        case .interaction(let recordName, let senderID):
            var info = [Self.routeKey: "interaction", Self.recordNameKey: recordName]
            info[Self.userIDKey] = senderID
            return info
        case .profile(let userID): return [Self.routeKey: "profile", Self.userIDKey: userID]
        case .feed: return [Self.routeKey: "feed"]
        case .today: return [Self.routeKey: "today"]
        case .activeWorkout: return [Self.routeKey: "activeWorkout"]
        }
    }

    /// The route for a notification's payload: Grove's own local notifications carry
    /// `routeKey`; CloudKit pushes carry a `ck` dictionary naming the subscription and record.
    /// Returns nil when the tap should just open the app.
    nonisolated static func from(userInfo: [AnyHashable: Any]) -> NotificationRoute? {
        if let kind = userInfo[routeKey] as? String {
            let userID = userInfo[userIDKey] as? String
            let recordName = userInfo[recordNameKey] as? String
            switch kind {
            case "post": return recordName.map { .post(recordName: $0, authorID: userID) }
            case "interaction": return recordName.map { .interaction(recordName: $0, senderID: userID) }
            case "profile": return userID.map { .profile(userID: $0) }
            case "feed": return .feed
            case "today": return .today
            case "activeWorkout": return .activeWorkout
            default: return nil
            }
        }

        guard userInfo["ck"] != nil,
              let notification = CKNotification(fromRemoteNotificationDictionary: userInfo) as? CKQueryNotification,
              let subscriptionID = notification.subscriptionID,
              let recordID = notification.recordID else { return nil }
        return CloudKitSubscriptionManager.route(
            subscriptionID: subscriptionID,
            recordName: recordID.recordName,
            recordFields: notification.recordFields ?? [:]
        )
    }
}

/// Holds the route from the last tapped notification until the UI is ready to show it.
///
/// A tap can arrive before any view exists (cold launch: the notification delegate is set
/// in `didFinishLaunching`, and the response is delivered right after), so the route waits
/// here and `ContentView` / `SocialFeedView` consume it once they appear.
@MainActor @Observable
final class NotificationRouter {
    static let shared = NotificationRouter()

    /// The route waiting to be shown. Whoever shows it sets this back to nil.
    var pending: NotificationRoute?

    private init() {}
}
