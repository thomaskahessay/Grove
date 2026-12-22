import SwiftUI
import SwiftData

/// The rarely used end of Settings: the app tour, hidden people, signing out and deleting.
struct AccountHelpView: View {
    let user: User
    @Environment(\.modelContext) private var modelContext
    @Environment(CloudKitSocialService.self) private var socialService
    @Environment(CoachMarkManager.self) private var coachMarkManager

    @State private var showingDeleteConfirm = false
    @State private var showingSignOutConfirm = false

    var body: some View {
        List {
            Section {
                Button {
                    coachMarkManager.replay()
                } label: {
                    SettingsLabel(title: "Show app tour", icon: "signpost.right.fill", tint: .sage)
                }
            }
            .listRowBackground(Color.groveCardBackground)

            if !socialService.hiddenUserNames.isEmpty {
                hiddenPeopleSection
            }

            Section {
                Button {
                    showingSignOutConfirm = true
                } label: {
                    SettingsLabel(title: "Sign out", icon: "rectangle.portrait.and.arrow.right", tint: .sand)
                }
                Button(role: .destructive) {
                    showingDeleteConfirm = true
                } label: {
                    Text("Delete account")
                        .foregroundStyle(Color.groveAdaptive(light: "A03F2C", dark: "EE9A86"))
                }
            } header: {
                Text("Account")
            }
            .listRowBackground(Color.groveCardBackground)
        }
        .scrollContentBackground(.hidden)
        .background(Color.groveBackground)
        .navigationTitle("Account and help")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Sign Out?", isPresented: $showingSignOutConfirm) {
            Button("Sign Out", role: .destructive) {
                user.appleUserID = "signed-out-\(UUID().uuidString)"
                user.onboardingCompletedAt = nil
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll be signed out and returned to the sign-in screen. Your data will be kept and linked when you sign back in.")
        }
        .alert("Delete Account?", isPresented: $showingDeleteConfirm) {
            Button("Delete", role: .destructive) {
                modelContext.delete(user)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will permanently delete your account, workouts, and all data. This cannot be undone.")
        }
    }

    private var hiddenPeopleSection: some View {
        Section {
            ForEach(socialService.hiddenUserNames.sorted { $0.value < $1.value }, id: \.key) { id, name in
                HStack {
                    Text(name)
                    Spacer()
                    Button("Show") {
                        Task { await socialService.unhideUser(id) }
                    }
                    .foregroundStyle(Color.groveAdaptive(light: "4A6B3D", dark: "B9D3AD"))
                }
            }
        } header: {
            Text("Hidden from your grove")
        } footer: {
            Text("Hiding only affects this phone. They aren't told and can still see your posts.")
        }
        .listRowBackground(Color.groveCardBackground)
    }
}
