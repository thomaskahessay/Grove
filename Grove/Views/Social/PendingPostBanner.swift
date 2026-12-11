import SwiftUI

/// A workout that isn't on the feed yet: uploading, waiting to retry, or failed for good.
/// Shown on the workout's detail screen and at the top of the feed, with a Retry button.
struct PendingPostBanner: View {
    let entry: PendingPost
    /// The feed lists several workouts, so it names each one.
    var showsWorkoutName = false

    @Environment(CloudKitSocialService.self) private var socialService

    private var isPosting: Bool { socialService.postQueue.isPosting(entry.workoutID) }

    private var title: String {
        if isPosting && !entry.hasFailed { return "Posting to your grove…" }
        return showsWorkoutName
            ? "\u{201C}\(entry.workoutName)\u{201D} isn't posted yet"
            : "Not posted to your grove yet"
    }

    private var subtitle: String? {
        guard entry.hasFailed else { return nil }
        let reason = entry.lastError ?? "Something went wrong."
        if isPosting { return "Trying again…" }
        if entry.needsManualRetry { return reason }
        let sentence = reason.hasSuffix(".") ? reason : reason + "."
        return "\(sentence) Grove will keep trying."
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: entry.needsManualRetry ? "exclamationmark.icloud.fill" : "icloud.and.arrow.up")
                .font(.title3)
                .foregroundStyle(entry.hasFailed ? Color.groveMutedRust : Color.groveSage)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.groveText)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Color.groveTextSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isPosting {
                SwiftUI.ProgressView()
            } else if entry.hasFailed {
                Button("Retry") {
                    socialService.postQueue.retry(entry.workoutID)
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.bordered)
                .tint(.groveSage)
            }
        }
        .padding(12)
        .background((entry.hasFailed ? Color.groveMutedRust : Color.groveSage).opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}
