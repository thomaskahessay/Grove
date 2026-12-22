import SwiftData
import SwiftUI
import UserNotifications
import WidgetKit

extension View {
    /// Delete Account from start to finish: asks, removes the user's iCloud records, then
    /// the data on this phone. If iCloud fails, the account stays and the sheet offers a retry.
    func deleteAccountFlow(isPresented: Binding<Bool>) -> some View {
        modifier(DeleteAccountFlow(isConfirming: isPresented))
    }
}

private struct DeleteAccountFlow: ViewModifier {
    @Binding var isConfirming: Bool
    @State private var isDeleting = false

    func body(content: Content) -> some View {
        content
            .alert("Delete Account?", isPresented: $isConfirming) {
                Button("Delete", role: .destructive) { isDeleting = true }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently deletes your workouts, plans and records from this phone, and your Grove profile, posts, and reactions from iCloud. Reactions friends left on your posts belong to them and stay in iCloud, but no longer show in Grove. This cannot be undone.")
            }
            .sheet(isPresented: $isDeleting) {
                DeleteAccountProgressView()
            }
    }
}

private struct DeleteAccountProgressView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CloudKitSocialService.self) private var socialService

    @State private var progress = AccountCloudDeletion.Progress(phase: .finding)
    @State private var failureMessage: String?

    var body: some View {
        VStack(spacing: 20) {
            if let failureMessage {
                failure(failureMessage)
            } else {
                running
            }
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.groveBackground.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        // Closing the sheet wouldn't stop the deletion.
        .interactiveDismissDisabled(failureMessage == nil)
        .onAppear { start() }
    }

    private var running: some View {
        VStack(spacing: 16) {
            Text("Deleting your account")
                .font(.headline)
                .foregroundStyle(Color.groveText)
            if progress.phase == .deleting, progress.total > 0 {
                SwiftUI.ProgressView(value: Double(progress.completed), total: Double(progress.total))
                    .tint(Color.groveSage)
            } else {
                SwiftUI.ProgressView()
            }
            Text(statusText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var statusText: String {
        // SwiftUI resets this view's state while the sheet is torn down on success.
        if socialService.needsLocalErasure { return "Finishing up" }
        switch progress.phase {
        case .finding: return "Finding your posts and reactions in iCloud"
        case .deleting: return "Removed \(progress.completed) of \(progress.total) from iCloud"
        case .finishing: return "Finishing up"
        }
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.icloud")
                .font(.largeTitle)
                .foregroundStyle(Color.groveMutedRust)
                .accessibilityHidden(true)
            Text("Your account wasn't deleted")
                .font(.headline)
                .foregroundStyle(Color.groveText)
            ScrollView {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            Button("Try Again") { start() }
                .buttonStyle(PrimaryButtonStyle())
            Button("Keep Account") { dismiss() }
                .foregroundStyle(Color.groveText)
        }
    }

    private func start() {
        guard !socialService.isDeletingAccount else { return }
        failureMessage = nil
        progress = .init(phase: .finding)
        // Not `.task`: that would cancel partway if the view went away.
        Task { await deleteAccount() }
    }

    private func deleteAccount() async {
        do {
            guard let user = try modelContext.fetch(FetchDescriptor<User>()).first else {
                dismiss()
                return
            }
            // On success ContentView replaces the app, this sheet included.
            try await socialService.deleteAccount(
                appleUserID: user.appleUserID,
                sharedWorkoutIDs: user.workouts.filter(\.isShared).map(\.id),
                onProgress: { progress = $0 }
            )
        } catch let failure as AccountCloudDeletion.Failure {
            failureMessage = failure.message
        } catch {
            print("[Grove] ERROR: Account deletion failed: \(error)")
            failureMessage = "Something went wrong. Your account and workouts are still on this phone. Try again to finish."
        }
    }
}

/// Stands in for the whole app while the deleted account's data is erased from this phone,
/// so no screen is left reading a deleted model.
struct AccountErasureView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(CloudKitSocialService.self) private var socialService
    @Environment(WorkoutSessionManager.self) private var sessionManager

    @State private var hasFailed = false

    var body: some View {
        VStack(spacing: 16) {
            if hasFailed {
                Text("Your iCloud records are gone, but Grove couldn't clear the data on this phone.")
                    .foregroundStyle(Color.groveText)
                Button("Try Again") { erase() }
                    .buttonStyle(PrimaryButtonStyle())
            } else {
                SwiftUI.ProgressView()
                Text("Clearing this phone")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.groveBackground.ignoresSafeArea())
        .task {
            // Let the screens this replaced (and the sheet) finish going away.
            try? await Task.sleep(for: .seconds(1))
            erase()
        }
    }

    private func erase() {
        guard socialService.needsLocalErasure else { return }
        sessionManager.resetForDeletedAccount()
        do {
            try AccountLocalDeletion.run(context: modelContext)
        } catch {
            print("[Grove] ERROR: Failed to erase local data: \(error)")
            hasFailed = true
            return
        }
        // Reminders for a plan that no longer exists.
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        WidgetCenter.shared.reloadAllTimelines()
        socialService.finishAccountDeletion()
    }
}
