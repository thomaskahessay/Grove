import SwiftUI
import SwiftData

struct SocialFeedView: View {
    @Environment(CloudKitSocialService.self) private var socialService
    @Query private var users: [User]

    @State private var selectedSeedItem: SharedWorkoutItem?
    @State private var selectedDetailItem: SharedWorkoutItem?
    @State private var templateImportItem: SharedWorkoutItem?
    /// Last time you viewed the feed, captured on appear so the "caught up" divider
    /// doesn't move while you're looking. Saved back to the user when you leave.
    @State private var lastSeen: Date?
    /// Set when the feed disappears because it opened a post or profile on top of itself,
    /// so coming back doesn't count as a new visit.
    @State private var isShowingPushedPage = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsNetwork = false
    @State private var selectedConnection: RootConnection?
    @State private var selectedProfileUserID: String?
    /// Tracks which workout just had a seed sent — triggers the drop animation immediately
    @State private var seedAnimationWorkoutID: String?
    @State private var showSunlightUnavailableAlert = false

    private var user: User? { users.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Your workouts that didn't post, with Retry. Shown even without
                    // iCloud: signing in is often what fixes them.
                    ForEach(socialService.postQueue.failedPosts) { pendingPost in
                        PendingPostBanner(entry: pendingPost, showsWorkoutName: true)
                    }

                    if !socialService.iCloudAvailable {
                        iCloudUnavailableView
                    } else {
                        if let error = socialService.error {
                            errorBanner(error)
                        }

                        if socialService.isOffline && socialService.friends.isEmpty && socialService.feedItems.isEmpty {
                            offlineView
                        } else {
                            VStack(alignment: .leading, spacing: 16) {
                                groveSection
                                if socialService.feedItems.isEmpty && !socialService.isLoading {
                                    noActivityView
                                } else {
                                    feedList
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .background {
                                SocialMeadow().padding(.horizontal, -16)
                            }
                            .zIndex(-1) // Keep retry and error banners above the extended sky.
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .groveNavigationBackdrop()
            .navigationTitle("Your grove")
            .toolbar {
                #if DEBUG
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            Task { await socialService.addTestFriend() }
                        } label: {
                            Label("Add Test Friend", systemImage: "person.badge.plus.fill")
                        }
                        Button(role: .destructive) {
                            Task { await socialService.removeAllTestData() }
                        } label: {
                            Label("Remove Test Data", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ladybug")
                            .foregroundStyle(Color.groveNeutral)
                    }
                }
                #endif
            }
            .onAppear {
                // Back from a post or profile: same visit, so the divider stays put.
                if isShowingPushedPage {
                    isShowingPushedPage = false
                    return
                }
                lastSeen = user?.lastFeedCheckDate
                // Preview data: pretend the last visit was 5 hours ago so the divider shows.
                if socialService.isPreviewMode && lastSeen == nil {
                    lastSeen = Date().addingTimeInterval(-5 * 3600)
                }
            }
            .onDisappear {
                // Opening a post or profile isn't leaving the feed; switching tabs is.
                if selectedDetailItem != nil || selectedProfileUserID != nil {
                    isShowingPushedPage = true
                } else {
                    markFeedSeen()
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { markFeedSeen() }
            }
            // Posts and profiles from a tapped notification (ContentView switched tabs).
            .onChange(of: NotificationRouter.shared.pending, initial: true) {
                openNotificationRoute()
            }
            .refreshable {
                // Run in an unstructured Task: SwiftUI cancels the refreshable task when the
                // view re-renders mid-refresh (e.g. friends/isLoading changing), which would
                // abort the CloudKit queries partway through.
                await Task {
                    await socialService.fetchFriends()
                    await socialService.fetchFeed()
                    await socialService.fetchRootConnections()
                    await socialService.checkAvailableSunlight()
                }.value
            }
            .sheet(item: $selectedSeedItem) { item in
                SeedPickerSheet(item: item) { message, isCustom in
                    Task {
                        if await socialService.sendSeed(
                            to: item.id, recipientID: item.userID, message: message, isCustom: isCustom
                        ) {
                            seedAnimationWorkoutID = item.id
                        }
                    }
                }
            }
            .navigationDestination(isPresented: $showsNetwork) {
                network
            }
            .navigationDestination(for: String.self) { userID in
                FriendProfileView(userID: userID)
            }
            // `.id`: a notification can replace the open post or profile with another
            // one; without it the destination keeps the previous one's loaded state.
            .navigationDestination(item: $selectedProfileUserID) { userID in
                FriendProfileView(userID: userID)
                    .id(userID)
            }
            .navigationDestination(item: $selectedDetailItem) { item in
                WorkoutInteractionDetailView(item: item)
                    .id(item.id)
            }
            .sheet(item: $selectedConnection) { connection in
                InteractionBreakdownSheet(connection: connection)
                    .presentationDetents([.medium])
            }
            .sheet(item: $templateImportItem) { item in
                TemplateImportSheet(sharedTemplate: SharedTemplate.from(feedItem: item))
            }
            .alert("Share a Workout First", isPresented: $showSunlightUnavailableAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("You need to share a workout to the feed before you can send sunlight to others.")
            }
        }
    }

    // MARK: - Notification routes

    private func openNotificationRoute() {
        let router = NotificationRouter.shared
        guard let route = router.pending else { return }
        switch route {
        case .profile(let userID):
            router.pending = nil
            selectedDetailItem = nil
            selectedProfileUserID = userID
        case .post(let recordName, let authorID):
            router.pending = nil
            Task { await openPost(recordName, fallbackUserID: authorID) }
        case .interaction(let recordName, let senderID):
            router.pending = nil
            Task {
                if let postName = await socialService.postRecordName(forInteraction: recordName) {
                    await openPost(postName, fallbackUserID: senderID)
                } else {
                    openFallback(userID: senderID)
                }
            }
        case .today, .feed, .activeWorkout:
            return  // ContentView's
        }
    }

    /// Opens a post, loading it if it isn't in the feed. If it can't be loaded (deleted,
    /// offline), opens the author's profile instead, or says so.
    private func openPost(_ recordName: String, fallbackUserID: String?) async {
        if let item = await socialService.sharedWorkoutItem(recordName: recordName, myUserID: user?.appleUserID) {
            selectedProfileUserID = nil
            selectedDetailItem = item
        } else {
            openFallback(userID: fallbackUserID)
        }
    }

    private func openFallback(userID: String?) {
        if let userID, userID != user?.appleUserID {
            selectedDetailItem = nil
            selectedProfileUserID = userID
        } else {
            socialService.error = socialService.isOffline
                ? "You're offline. Couldn't open that post."
                : "Couldn't open that post. It may have been removed."
        }
    }

    // MARK: - Seen tracking

    private func markFeedSeen() {
        user?.lastFeedCheckDate = Date()
    }

    // MARK: - Grove

    /// Most recent loaded post per user, for blooms (today) and droops (quiet).
    private var lastWorkoutByUser: [String: Date] {
        var latest: [String: Date] = [:]
        for item in socialService.feedItems where (latest[item.userID] ?? .distantPast) < item.completedAt {
            latest[item.userID] = item.completedAt
        }
        return latest
    }

    private var userTrainedToday: Bool {
        user?.workouts.contains { $0.completedAt.map(Calendar.current.isDateInToday) ?? false } ?? false
    }

    /// This week's workouts per friend (from their shared posts, which the feed loads for
    /// the last two weeks) against the goal on their profile.
    private var weekByUser: [String: GroveWeekProgress] {
        var datesByUser: [String: [Date]] = [:]
        for item in socialService.feedItems {
            datesByUser[item.userID, default: []].append(item.completedAt)
        }
        var result: [String: GroveWeekProgress] = [:]
        for friend in socialService.friends {
            result[friend.id] = GroveWeekProgress(dates: datesByUser[friend.id] ?? [], target: friend.daysPerWeek)
        }
        return result
    }

    private var userWeek: GroveWeekProgress? {
        guard let user else { return nil }
        return GroveWeekProgress(dates: user.workouts.compactMap(\.completedAt), target: user.preferredDaysPerWeek)
    }

    /// "3 of 4 have trained this week · 1 at goal"
    private var weeklyRecap: String {
        let weeks = Array(weekByUser.values) + (userWeek.map { [$0] } ?? [])
        let active = weeks.filter { $0.trained > 0 }.count
        let atGoal = weeks.filter(\.reachedGoal).count
        let base = active == weeks.count && !weeks.isEmpty
            ? "Everyone has trained this week"
            : "\(active) of \(weeks.count) have trained this week"
        return atGoal > 0 ? base + " · \(atGoal) at goal" : base
    }

    private var groveSection: some View {
        let weeks = weekByUser
        let dates = lastWorkoutByUser
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("This week").font(.headline)
                Spacer()
                Button { showsNetwork = true } label: {
                    Label("View Grove", systemImage: "tree.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)
                .tint(Color.groveInk)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 9) {
                    Button { showsNetwork = true } label: {
                        WeekPortrait(name: "You", photo: user?.profileImageData, week: userWeek,
                                     active: userTrainedToday)
                    }
                    ForEach(socialService.friends) { friend in
                        Button { selectedProfileUserID = friend.id } label: {
                            WeekPortrait(name: friend.displayName, photo: friend.profileImageData,
                                         week: weeks[friend.id],
                                         active: dates[friend.id].map(Calendar.current.isDateInToday) ?? false)
                        }
                    }
                }
                .padding(.vertical, 3)
            }
            .buttonStyle(.plain)
            if !socialService.friends.isEmpty {
                Text(weeklyRecap).font(.caption.weight(.semibold))
            }
        }
        .foregroundStyle(Color.groveInk)
    }

    private var network: some View {
        ZStack {
            SocialMeadow(immersive: true).ignoresSafeArea()
            GroveNetworkView(
                connections: socialService.rootConnections,
                friends: socialService.friends,
                userStreak: user?.currentStreak ?? 0,
                isWilted: user?.isStreakWilted ?? false,
                wiltedAtStage: user?.wiltedAtStage ?? 0,
                lastWorkoutByUser: lastWorkoutByUser,
                userTrainedToday: userTrainedToday,
                userIdentity: user?.appleUserID,
                weekByUser: weekByUser,
                userWeek: userWeek,
                onFriendTap: { friendID in
                    selectedProfileUserID = friendID
                },
                onConnectionTap: { connection in
                    selectedConnection = connection
                }
            )
        }
        .navigationTitle("Our grove")
        .scrollEdgeEffectHidden(true, for: .top)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
    }

    // MARK: - Feed List

    private enum FeedRow: Identifiable {
        case day(String)
        case caughtUp(since: Date, nothingNew: Bool)
        case post(SharedWorkoutItem)

        var id: String {
            switch self {
            case .day(let title): "day-\(title)"
            case .caughtUp: "caught-up"
            case .post(let item): item.id
            }
        }
    }

    /// Posts grouped under day headers, with a "caught up" divider before the first post
    /// you'd already have seen on your last visit.
    private var feedRows: [FeedRow] {
        var rows: [FeedRow] = []
        var currentDay: Date?
        var placedDivider = lastSeen == nil
        let calendar = Calendar.current

        for (index, item) in socialService.feedItems.enumerated() {
            if !placedDivider, let lastSeen, item.completedAt <= lastSeen {
                rows.append(.caughtUp(since: lastSeen, nothingNew: index == 0))
                placedDivider = true
                currentDay = nil  // repeat the day header below the divider
            }
            let day = calendar.startOfDay(for: item.completedAt)
            if day != currentDay {
                rows.append(.day(Self.dayTitle(for: day)))
                currentDay = day
            }
            rows.append(.post(item))
        }
        return rows
    }

    private static func dayTitle(for day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        let days = calendar.dateComponents([.day], from: day, to: calendar.startOfDay(for: Date())).day ?? 0
        if days < 7 { return day.formatted(.dateTime.weekday(.wide)) }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private var feedList: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(feedRows) { row in
                switch row {
                case .day(let title):
                    Text(title)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.groveInk)
                        .padding(.top, 6)
                        .accessibilityAddTraits(.isHeader)
                case .caughtUp(let since, let nothingNew):
                    caughtUpDivider(since: since, nothingNew: nothingNew)
                case .post(let item):
                    feedCard(item)
                }
            }

            feedFooter
        }
    }

    private func caughtUpDivider(since: Date, nothingNew: Bool) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle")
                Text("You're all caught up")
            }
            .font(.subheadline)
            .fontWeight(.medium)
            .foregroundStyle(Color.groveAccent)
            if nothingNew {
                Text("Nothing new since \(since.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(Color.groveNeutral)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    /// Honest end of the list: how far back the loaded posts go, plus "Show older".
    private var feedFooter: some View {
        VStack(spacing: 10) {
            if let since = socialService.feedLoadedSince {
                let days = Calendar.current.dateComponents([.day], from: since, to: Calendar.current.startOfDay(for: Date())).day ?? 0
                Text(socialService.feedHasOlderPosts
                     ? "That's everything from the last \(days) days"
                     : "That's every post in your grove")
                    .font(.caption)
                    .foregroundStyle(Color.groveNeutral)
            }
            if socialService.feedHasOlderPosts {
                Button {
                    Task { await socialService.loadOlderFeed() }
                } label: {
                    if socialService.isLoadingOlderFeed {
                        SwiftUI.ProgressView()
                    } else {
                        Text("Show older")
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .foregroundStyle(Color.groveAccent)
                    }
                }
                .disabled(socialService.isLoadingOlderFeed)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private func feedCard(_ item: SharedWorkoutItem) -> some View {
        FeedItemCard(
            item: item,
            interactions: socialService.interactionsByWorkout[item.id],
            showSunlight: socialService.availableSunlightCount > 0,
            isOwnPost: item.userID == socialService.currentUserID,
            onUseTemplate: item.exercisesJSON != nil && item.userID != socialService.currentUserID ? {
                templateImportItem = item
            } : nil,
            triggerSeedAnimation: .init(
                get: { seedAnimationWorkoutID == item.id },
                set: { if !$0 { seedAnimationWorkoutID = nil } }
            ),
            onProfileTap: {
                selectedProfileUserID = item.userID
            },
            onWater: {
                await socialService.sendWater(to: item.id, recipientID: item.userID)
            },
            onSeed: { selectedSeedItem = item },
            onSunlight: {
                guard let source = await socialService.myLatestSharedWorkoutRecordName() else {
                    showSunlightUnavailableAlert = true
                    return false
                }
                return await socialService.sendSunlight(
                    to: item.id, recipientID: item.userID, fromWorkoutRecordName: source
                )
            }
        )
        .onTapGesture {
            selectedDetailItem = item
        }
    }

    private func errorBanner(_ error: String) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.groveMutedRust)
            Text(error)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                socialService.error = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("Dismiss")
        }
        .padding(12)
        .background(Color.groveMutedRust.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Empty States

    private var iCloudUnavailableView: some View {
        VStack(spacing: 16) {
            Image(systemName: "icloud.slash")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("iCloud Required")
                .font(.headline)
                .foregroundStyle(Color.groveInk)
            Text("Sign in to iCloud in Settings to use social features.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
        .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 16))
    }

    private var offlineView: some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("You're Offline")
                .font(.headline)
                .foregroundStyle(Color.groveInk)
            Text("Connect to the internet to see friends and activity.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                Task {
                    if let user { await socialService.refreshAll(user: user) }
                }
            } label: {
                Text("Retry")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .background(Color.groveFill)
                    .clipShape(Capsule())
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
        .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 16))
    }

    private var noActivityView: some View {
        VStack(spacing: 16) {
            Image(systemName: "figure.run.circle")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("No Shared Workouts Yet")
                .font(.headline)
                .foregroundStyle(Color.groveInk)
            Text("When anyone in your grove shares a workout, it shows up here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
        .background(Color.grovePanel, in: RoundedRectangle(cornerRadius: 16))
    }
}

#Preview("Full Social Feed") {
    SocialFeedView()
        .environment(SocialPreviewData.socialService)
        .modelContainer(.preview)
}

private struct WeekPortrait: View {
    let name: String
    let photo: Data?
    let week: GroveWeekProgress?
    let active: Bool

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().fill(.thinMaterial)
                if let photo, let image = UIImage(data: photo) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: 48, height: 48).clipShape(Circle())
                } else {
                    Text(name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined())
                        .font(.headline)
                }
            }
            .frame(width: 48, height: 48)
            .padding(4)
            .overlay {
                Circle().stroke(.white.opacity(0.48), lineWidth: 3)
                if let week, let target = week.target, target > 0 {
                    Circle().trim(from: 0, to: min(1, CGFloat(week.trained) / CGFloat(target)))
                        .stroke(Color.groveAccent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if active {
                    Image(systemName: "leaf.fill").font(.caption2)
                        .foregroundStyle(.white).padding(4)
                        .background(LandscapePalette.pasture.action, in: Circle())
                        .shadow(color: .green.opacity(0.55), radius: 4)
                }
            }
            Text(name.split(separator: " ").first.map(String.init) ?? name)
                .font(.caption.weight(.medium)).lineLimit(1)
        }
        .frame(width: 66)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue("\(week?.trained ?? 0) training days this week" +
                            (week?.target.map { " of \($0)" } ?? "") + (active ? ", trained today" : ""))
    }
}

private struct SocialMeadow: View {
    var immersive = false
    @Environment(\.colorScheme) private var scheme

    @Environment(\.groveTheme) private var theme

    var body: some View {
        if theme == .classic {
            Color.groveBackground.ignoresSafeArea().allowsHitTesting(false)
        } else {
            meadow
        }
    }

    @ViewBuilder private var meadow: some View {
        let dark = scheme == .dark
        let sky = LandscapePalette.pasture.sky.mix(with: .black, by: dark ? 0.48 : 0)
        GeometryReader { proxy in
            let rise: CGFloat = immersive ? 0 : 190
            let height = immersive ? proxy.size.height : 535
            ZStack(alignment: .top) {
                MeadowLawn()
                    .overlay {
                        Rectangle().fill(dark ? Color.black.opacity(0.30) : Color.white.opacity(0.48))
                            .padding(.bottom, -400)
                    }
                ZStack {
                    PaintedField()
                        .frame(width: proxy.size.width, height: height).clipped()
                        .saturation(0.94)
                        .colorMultiply(dark ? Color(red: 0.63, green: 0.72, blue: 0.69) : .white)
                    LinearGradient(stops: [
                        .init(color: sky, location: 0),
                        .init(color: sky, location: 0.30),
                        .init(color: sky.mix(with: .white, by: dark ? 0.10 : 0.52), location: 0.43),
                        .init(color: .clear, location: 0.52)
                    ], startPoint: .top, endPoint: .bottom)
                    RadialGradient(stops: [
                        .init(color: .white, location: 0),
                        .init(color: .white, location: 0.042),
                        .init(color: Color(red: 1, green: 0.90, blue: 0.66).opacity(0.67), location: 0.09),
                        .init(color: .white.opacity(0.16), location: 0.5),
                        .init(color: .clear, location: 1)
                    ], center: UnitPoint(x: 0.78, y: immersive ? 0.27 : 0.25),
                       startRadius: 0, endRadius: proxy.size.width * 0.46)
                    .blendMode(.screen)
                    if !immersive {
                        LinearGradient(colors: [.clear, dark ? .black.opacity(0.68) : .white.opacity(0.72)],
                                       startPoint: UnitPoint(x: 0.5, y: 0.42), endPoint: UnitPoint(x: 0.5, y: 0.62))
                    }
                }
                .frame(height: height)
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: immersive ? 0.76 : 0.6),
                                           .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                }
                .background(alignment: .top) { sky.frame(height: 450).offset(y: -450) }
                .offset(y: -rise)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
