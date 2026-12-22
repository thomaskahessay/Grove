import SwiftUI

/// Shown instead of the app when the saved data can't be opened, so nobody mistakes it
/// for an empty Grove and deletes the app.
struct DataStoreErrorView: View {
    let failure: DataStore.Failure
    let onRetry: () -> Void

    @State private var retries = 0
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: failure.hadData ? "lock.shield" : "externaldrive.badge.exclamationmark")
                    .font(.system(size: 48))
                    .foregroundStyle(Color.groveSage)
                    .padding(.bottom, 8)
                    .accessibilityHidden(true)

                Text(failure.hadData ? "Grove couldn't open your workouts" : "Grove couldn't get set up")
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundStyle(Color.groveText)

                if failure.hadData {
                    Text("Your saved data is still on this phone.")
                        .foregroundStyle(Color.groveText)
                    Text("Please don't delete Grove. That would erase it for good.")
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.groveMutedRust)
                    Text("Try again first. If that doesn't help, restart your phone, then share the details with whoever gave you Grove.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("It couldn't create a place to save your workouts. Check that this phone has free space, then try again.")
                        .foregroundStyle(.secondary)
                }

                Button("Try Again") {
                    retries += 1
                    onRetry()
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 16)

                if retries > 0 {
                    // The same screen again looks like the button did nothing.
                    Text(retries == 1 ? "Still can't open it." : "Still can't open it. Tried \(retries) times.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                ShareLink(item: failure.details) {
                    Label("Share details", systemImage: "square.and.arrow.up")
                }
                .foregroundStyle(Color.groveText)
                .padding(.top, 4)
            }
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity)
            // Centered when it fits, scrolls when the text is large.
            .frame(minHeight: height)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .background(Color.groveBackground.ignoresSafeArea())
    }
}
