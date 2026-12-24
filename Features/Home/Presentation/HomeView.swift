import SwiftUI
import TipKit

/// Home screen — Home v2 layout (C71, **C93** unified template).
///
/// Layout, top-down (inside the sticky `AccountHeader`):
///
/// 1. **Insight grid** — two columns of `HomeInsightTile`s in priority
///    order: lifetime first, latest sip last (C113).
/// 2. **Add coffee CTA** — sticky pill that presents `AddRecordView`.
///
/// Zero-record state shows a single friendly prompt (`HomeEmptyHomeCard`)
/// instead of any insights — there's nothing meaningful to aggregate
/// from an empty list, so the screen just asks the user to log
/// their first cup.
///
/// Pre-C71 stats / trends / recent-activity cards were removed:
/// every aggregate that lived there is now part of the insight zone
/// (lifetime → lifetime insight; trends → covered by Charts);
/// "recent activity" collapses to `latestSip` because a full
/// reverse-chrono list on Home doesn't earn its real estate (the
/// dedicated Charts/Calendar surfaces already let the user browse).
/// C141: what Home needs for the "Coffee around the world" card.
public struct HomeCommunity {
    let liveFeed: LiveFeedViewModel
    let feedService: any FeedService
    let sharing: CommunitySharingCoordinator
    let details: CommunityPublicDetails
    let catalogs: AppCatalogs

    init(
        liveFeed: LiveFeedViewModel,
        feedService: any FeedService,
        sharing: CommunitySharingCoordinator,
        details: CommunityPublicDetails,
        catalogs: AppCatalogs
    ) {
        self.liveFeed = liveFeed
        self.feedService = feedService
        self.sharing = sharing
        self.details = details
        self.catalogs = catalogs
    }
}

public struct HomeView: View {

    @Bindable var viewModel: HomeViewModel
    let user: AuthUser
    let profile: UserProfile
    let addRecordServices: HomeAddRecordServices
    /// Threaded for `AccountView`. C69 polish v1.2 wired the whole
    /// identity row in `AccountHeader` to open a profile-edit sheet
    /// (avatar + name + secondary lines = one tap target — Apple
    /// Music "now playing" pattern). **C92** swapped the destination
    /// from a modal `EditProfileSheet` to a pushed `AccountView`
    /// (same destination as Settings → Account drill-down — single
    /// merged surface for identity edit + Sign Out + Delete).
    let userProfileService: any UserProfileService
    /// C105: avatar edit inside `AccountView`.
    let avatarUploadService: any AvatarUploadService
    /// C102a: collaborators for the guest upgrade, passed straight through
    /// to `AccountView` (the avatar-tap destination).
    let guestUpgradeServices: GuestUpgradeServices
    /// **C92**: tapping Sign Out / Delete Account inside the merged
    /// `AccountView` reuses these closures so behaviour matches
    /// Settings → Account exactly. Both surfaces share the same
    /// `AppRouter.signOut()` / `AppRouter.deleteAccount()`
    /// implementation.
    let onSignOut: () -> Void
    let onDeleteAccount: () async throws -> Void
    /// C98: post-save celebration coordinator. Captured by
    /// `startAddRecord()`'s `onSubmitted` closure so a save initiated
    /// from the Home tab feeds the same toast/milestone pipeline as
    /// saves from Calendar / GeoMap.
    let saveCelebrationCoordinator: SaveCelebrationCoordinator
    /// C141: the "Coffee around the world" card; `nil` in previews.
    let community: HomeCommunity?

    @State private var addRecordViewModel: AddRecordViewModel?
    /// C141: a feed post opened from the card or "All posts".
    /// The opened post with its cheers model, as one item: a separate
    /// `@State` for the model reached the sheet's first build as `nil`
    /// (no "Want to try" button until the second opening).
    @State private var selectedPost: OpenedPost?
    /// Join or create an account after the post sheet closes: a cheer
    /// needs membership, and two sheets cannot be up at once.
    @State private var afterPostSheet: PostCheersModel.TapOutcome?
    /// Made once per push, so a Home re-render never reloads the list.
    @State private var feedList: FeedListViewModel?
    @State private var myCheers: MyCheersViewModel?
    @State private var isPresentingMyCheers = false
    @State private var savedPostIDs: Set<String> = []
    /// Comma-joined earned award ids the user has looked at; `nil`
    /// until the first launch with the Awards window (counts as seen).
    @AppStorage("home.achievements.seenEarned") private var seenAwards: String?
    @State private var isPresentingFeed = false
    /// C141: "Share your coffee — join" from the card.
    @State private var isPresentingJoin = false
    /// Sharing is paused: the same question Settings asks.
    @State private var confirmsResume = false
    @State private var resumeFailed = false
    /// **C92**: navigation push state for the merged `AccountView`.
    /// Renamed from `isPresentingEditProfile` (which drove a modal
    /// `EditProfileSheet`) to reflect the new destination.
    @State private var isPresentingAccount: Bool = false
    @State private var isSharingPortrait = false
    /// C69 introduced; **C83 generalised** to carry `AchievementID`
    /// instead of a full `Achievement` — locked taps from the
    /// redesigned strip have no `Achievement` value (only an id),
    /// and the detail sheet now branches on
    /// `AchievementProgress.isUnlocked` rather than on the presence
    /// of an `Achievement`. `AchievementID` conforms to
    /// `Identifiable` so `.sheet(item:)` works directly.
    @State private var selectedAchievementID: AchievementID?
    /// C70: tap on an insight hero or grid tile surfaces a `.medium`
    /// detent detail sheet. `HomeInsight` is `Identifiable` (id =
    /// `HomeInsightKind`), so `.sheet(item:)` is the cleanest binding.
    @State private var selectedInsight: HomeInsight?
    /// C83: navigation push state for the trailing "View all" chip
    /// in the achievement strip. Toggling fires
    /// `.navigationDestination(isPresented:)` to push
    /// `AllAchievementsView`.
    @State private var isPresentingAllAchievements: Bool = false
    /// C114: achievements → insights → profile, one popover at a time.
    @State private var tipGroup = TipGroup.home(generation: TipsCenter.shared.generation)

    public init(
        viewModel: HomeViewModel,
        user: AuthUser,
        profile: UserProfile,
        addRecordServices: HomeAddRecordServices,
        userProfileService: any UserProfileService,
        avatarUploadService: any AvatarUploadService,
        guestUpgradeServices: GuestUpgradeServices,
        onSignOut: @escaping () -> Void,
        onDeleteAccount: @escaping () async throws -> Void,
        saveCelebrationCoordinator: SaveCelebrationCoordinator,
        community: HomeCommunity? = nil
    ) {
        self.community = community
        self.viewModel = viewModel
        self.user = user
        self.profile = profile
        self.addRecordServices = addRecordServices
        self.userProfileService = userProfileService
        self.avatarUploadService = avatarUploadService
        self.guestUpgradeServices = guestUpgradeServices
        self.onSignOut = onSignOut
        self.saveCelebrationCoordinator = saveCelebrationCoordinator
        self.onDeleteAccount = onDeleteAccount
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                // 2026-12-15: one background, every block a card with
                // its title inside; the top row scrolls with the rest.
                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    topRow
                    insightZone
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.sm)
                .padding(.bottom, AppSpacing.xl)
            }
            // C71: pull-to-refresh re-fetches the FX snapshot and
            // recomputes all stats / achievements / insights
            // against the freshly-loaded rates. Records themselves
            // arrive via Firestore listener (always live), so the
            // user-visible effect is "exchange rate refresh" — the
            // gesture is offered for symmetry with Charts and as
            // a recovery affordance after an FX outage.
            .refreshable {
                await viewModel.refreshFXSnapshot()
            }
            // C72 polish v1.1: secondary fills the whole scroll
            // surface (including the sticky CTA's `safeAreaInset`
            // band) so rubber-band overscroll, ScrollView's empty
            // bottom area, and the CTA strip all read as one
            // continuous "content zone" against the `AccountHeader`
            // band above. `AccountHeader` keeps its own opaque
            // `Color.app.background` fill, so the two zones stay
            // visually distinct without needing a card-shaped
            // container around the insight section.
            .background(Color.app.backgroundSecondary.ignoresSafeArea())
            // C69 polish v1.2: own the entire top chrome. The system
            // navigation bar is hidden completely; the hero IS the
            // header, pinned via `safeAreaInset(.top)` so scroll content
            // slides UNDER it. There is no second copy in the scroll
            // content — overlap (the polish v1 / v1.1 bug) is impossible
            // by construction. GeoMap already ships without a nav-bar
            // title, so the inconsistency with Charts/Calendar is a
            // recognised pattern rather than a regression.
            .toolbar(.hidden, for: .navigationBar)
            // C72 polish v1 (Доп 11): Add Coffee CTA via
            // `safeAreaInset(.bottom)` instead of overlay. The scroll
            // content now physically ends at the top of the button —
            // no overlap, no manual `.padding(.bottom, .huge)` voodoo
            // reserving phantom space. The error banner stays as a
            // top-overlay (transient, modal-feeling).
            .safeAreaInset(edge: .bottom, spacing: 0) {
                addRecordCTA
            }
            .overlay(alignment: .top) { errorBanner }
            .task { await viewModel.start() }
            // 2026-12-20: a tapped "Want to try" push opens its post.
            .task(id: PushRouter.shared.pendingPostID) { await openPushedPost() }
            // C68 polish v1: push profile-driven base-currency changes
            // (from `AccountView` — formerly `EditProfileSheet`) into
            // the view-model. The VM recomputes lifetime + rolling
            // totals against the cached FX snapshot — no re-fetch,
            // no remount, no lost state. See
            // `HomeViewModel.updateBaseCurrency(_:)` for the full
            // rationale of why a "let → mutable + .onChange" pattern
            // was needed instead of letting SwiftUI recreate the VM.
            .onChange(of: profile.baseCurrencyCode) { _, newCode in
                viewModel.updateBaseCurrency(newCode)
            }
            // Home is the first tab and stays mounted, so it owns the
            // app-wide "has records" tip rule.
            .onChange(of: viewModel.records.isEmpty, initial: true) { _, isEmpty in
                CoffeeTipRules.hasRecords = !isEmpty
            }
            .onChange(of: TipsCenter.shared.generation) { _, generation in
                tipGroup = .home(generation: generation)
            }
            // `.sheet(item:)` instead of `.sheet(isPresented:)` so the
            // sheet only ever presents with a non-nil view model. The
            // earlier two-State pattern (`presentingAddRecord` +
            // `addRecordViewModel`) raced on the first tap because
            // SwiftUI sometimes captured the content closure before
            // the second state mutation propagated, producing a brief
            // empty sheet.
            .sheet(item: $addRecordViewModel) { vm in
                AddRecordView(viewModel: vm)
            }
            // **C92**: identity tap pushes the merged `AccountView`
            // instead of presenting `EditProfileSheet` modally. Same
            // destination is reachable from Settings → Account
            // drill-down — single source of truth for "manage my
            // account". Saved values re-enter via
            // `AppRouter.profileStream` (Firestore listener) so no
            // callback wiring is needed; the screen pops itself on
            // explicit Save (Apple Settings → Apple ID pattern).
            .navigationDestination(isPresented: $isPresentingFeed) {
                if let feedList {
                    FeedListView(
                        viewModel: feedList,
                        membership: { community.map(feedMembership) ?? .sharing },
                        onTurnOn: turnOnSharing,
                        present: { presentPost($0, now: $1) },
                        onOpenPost: { openPost($0) }
                    )
                }
            }
            .navigationDestination(isPresented: $isPresentingMyCheers) {
                if let myCheers {
                    MyCheersView(
                        viewModel: myCheers,
                        present: { presentPost($0, now: $1) },
                        onOpenPost: { openPost($0) }
                    )
                }
            }
            .sheet(item: $selectedPost, onDismiss: runAfterPostSheet) { opened in
                let post = opened.post
                FeedPostSheet(
                    presentation: presentPost(post),
                    cheers: opened.cheers,
                    onCheersOutcome: { outcome in
                        guard outcome == .needsMembership || outcome == .needsAccount else { return }
                        afterPostSheet = outcome
                        selectedPost = nil
                    },
                    authorProfile: authorProfile(for: post),
                    cheererProfile: community.map { _ in { id in publicProfile(of: id, onHidden: {}) } },
                    moderation: community?.sharing.moderation,
                    onRemoveFromFeed: post.author.userID == user.id
                        ? { await viewModel.stopSharing(postID: post.id) }
                        : nil,
                    shareSheet: viewModel.ownRecord(postID: post.id).map { record in
                        {
                            ShareCupSheet(
                                card: .make(
                                    record: record,
                                    drinkName: viewModel.drinkTypeName(forID: record.drinkTypeID)
                                        ?? String(localized: "charts.records.row.unknownDrink"),
                                    allRecords: viewModel.records,
                                    cityIndex: viewModel.cityIndex
                                ),
                                photoURL: record.photoURLs.first.flatMap(URL.init(string:))
                            )
                        }
                    }
                )
                .task {
                    // Ready before "Share" is tapped: the post shows its
                    // own copy of the photo, the card takes the original.
                    guard let url = viewModel.ownRecord(postID: post.id)?.photoURLs.first.flatMap(URL.init(string:)) else { return }
                    _ = try? await AvatarImageCache.recordPhotos.image(for: url)
                }
            }
            .sheet(isPresented: $isPresentingJoin) {
                if let community {
                    CommunitySharingPromptSheet(
                        coordinator: community.sharing,
                        details: community.details,
                        initials: profile.initials,
                        previewSummary: CommunitySharingPreview.summary(
                            latest: viewModel.records.max(by: { $0.date < $1.date }),
                            catalogs: community.catalogs,
                            customDrinkTypes: viewModel.customDrinkTypes
                        ),
                        onFinished: { isPresentingJoin = false }
                    )
                }
            }
            .navigationDestination(isPresented: $isPresentingAccount) {
                AccountView(
                    profile: profile,
                    authUser: user,
                    guestUpgradeServices: guestUpgradeServices,
                    userProfileService: userProfileService,
                    avatarUploadService: avatarUploadService,
                    onSignOut: onSignOut,
                    onDeleteAccount: onDeleteAccount
                )
            }
            // C69: tap on an unlocked achievement opens the
            // detail card. `.sheet(item:)` so we only ever
            // present when a concrete `Achievement` is selected;
            // dropping `selectedAchievement` back to `nil` on
            // dismiss is handled by SwiftUI automatically.
            // C70: insight detail sheet. `.sheet(item:)` matches the
            // achievement pattern below — present only when a concrete
            // insight is selected, drop back to nil on dismiss
            // automatically. Content built fresh per presentation so
            // formatters re-evaluate against the current locale (RTL
            // / Dynamic Type switches between presentations).
            .sheet(item: $selectedInsight) { insight in
                HomeInsightDetailSheet(
                    content: HomeInsightContentBuilder.detail(
                        for: insight,
                        drinkTypeName: { viewModel.drinkTypeName(forID: $0) },
                        placeTypeName: { viewModel.placeTypeName(forID: $0) },
                        spentAtCurrentRate: viewModel.includesConvertedSpend
                    ),
                    drinkTypeName: { viewModel.drinkTypeName(forID: $0) }
                )
            }
            .sheet(item: $selectedAchievementID) { id in
                if let entry = AchievementCatalog.entry(for: id) {
                    // C83 — both unlocked and locked taps land here.
                    // The sheet branches on `progress.isUnlocked`:
                    // unlocked path renders the narrative stat row
                    // (looking up `Achievement.parameter` from the VM
                    // for drinkLover); locked path renders progress
                    // bar + hint copy. `AchievementDetailStats.stat`
                    // returns nil for locked ids so the unlocked
                    // branch's stat slot is naturally empty.
                    let wasCelebrated = viewModel.celebratedIDs.contains(id.rawValue)
                    // Look up the live unlocked Achievement first
                    // (carries `parameter` for drinkLover). When the
                    // rule no longer fires (today only newcomer past
                    // day 30) but the celebration store still
                    // remembers the unlock, synthesize a stat lookup
                    // with a parameter-less Achievement so the
                    // sticky-earned hero still gets its stat capsule
                    // (e.g. "Joined 47 days ago" for newcomer).
                    // C86 polish A1.
                    let liveAchievement = viewModel.achievements.first(where: { $0.id == id })
                    let statLookupAchievement = liveAchievement
                        ?? (wasCelebrated ? Achievement(id: id, parameter: nil) : nil)
                    AchievementDetailSheet(
                        entry: entry,
                        progress: AchievementProgressEvaluator.progress(
                            for: id,
                            records: viewModel.records,
                            profile: profile,
                            fxSnapshot: viewModel.fxSnapshot
                        ),
                        stat: statLookupAchievement.flatMap { unlocked in
                            AchievementDetailStats.stat(
                                for: unlocked,
                                records: viewModel.records,
                                profile: profile,
                                fxSnapshot: viewModel.fxSnapshot
                            )
                        },
                        wasCelebrated: wasCelebrated
                    )
                }
            }
            // C83 — trailing "View all" chip pushes the All
            // Achievements full screen. C84 swapped the body for a
            // 2-column LazyVGrid of `AchievementGridTile`s; tap on
            // any tile reuses this view's `selectedAchievementID`
            // sheet binding so the detail card layers on top of the
            // pushed grid (no detail-sheet duplication, no
            // records/profile/fxSnapshot replumbing into the grid
            // view itself).
            .navigationDestination(isPresented: $isPresentingAllAchievements) {
                AllAchievementsView(
                    progresses: viewModel.progresses,
                    celebratedIDs: viewModel.celebratedIDs,
                    stats: earnedAchievementStats,
                    onTap: { selectedAchievementID = $0 }
                )
            }
        }
        // On the stack, not on Home: the full feed asks this too, and an
        // alert of a covered screen never comes up.
        .alert("settings.privacy.sharing.start.title", isPresented: $confirmsResume) {
            Button("settings.privacy.sharing.start.confirm") {
                guard let community else { return }
                Task { resumeFailed = await !community.sharing.resume() }
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("feed.off.confirm.message")
        }
        .alert("community.share.error.other", isPresented: $resumeFailed) {
            Button("common.ok", role: .cancel) {}
        }
        .environment(\.bigSpenderDisplay, viewModel.bigSpenderDisplay)
        .environment(\.savedPostIDs, savedPostIDs)
        .environment(\.hiddenAuthorIDs, community?.sharing.moderation.hiddenAuthorIDs ?? [])
        // C144: the live card fills past hidden authors.
        .onChange(of: community?.sharing.moderation.hiddenAuthorIDs ?? [], initial: true) { _, ids in
            community?.liveFeed.hiddenAuthorIDs = ids
        }
    }

    // MARK: - Sections

    /// Insight zone: section title plus the tile grid. Every kind,
    /// latest sip included, uses the same `HomeInsightTile` chrome.
    @ViewBuilder
    private var insightZone: some View {
        if viewModel.isLoading {
            HomeLoadingPlaceholder()
        } else if viewModel.records.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                HomeEmptyHomeCard { presentAddRecord() }
                feedCard
            }
        } else {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                feedCard

                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    HStack {
                        Text("home.portrait.title")
                            .font(HomeCardTitle.font)
                            .foregroundStyle(Color.app.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: AppSpacing.sm)
                        if !viewModel.insights.isEmpty { sharePortraitButton }
                    }

                    insightGrid(viewModel.insights)
                }
                .padding(AppSpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .appCard(padding: 0)
            }
        }
    }

    /// The tiles below, as a picture.
    private var sharePortraitButton: some View {
        Button {
            isSharingPortrait = true
        } label: {
            Image(app: .share)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Color.app.brandPrimary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // A full touch area without a taller header.
        .padding(.vertical, -12)
        .padding(.trailing, -12)
        .accessibilityLabel(Text("share.card.a11y"))
        .accessibilityIdentifier("home.portrait.share")
        .sheet(isPresented: $isSharingPortrait) {
            SharePortraitSheet(portrait: .make(
                insights: viewModel.insights,
                earned: awardsSummary.earnedIDs,
                achievements: viewModel.achievements,
                records: viewModel.records,
                profile: profile,
                fxSnapshot: viewModel.fxSnapshot,
                drinkName: { viewModel.drinkTypeName(forID: $0) }
            ))
        }
    }

    // MARK: - Top row

    private var awardsSummary: AchievementSummary {
        AchievementSummary(progresses: viewModel.progresses, celebratedIDs: viewModel.celebratedIDs)
    }

    private var topRow: some View {
        let awards = awardsSummary
        return HomeTopRow(
            profile: profile,
            awards: awards,
            hasNewAward: awards.hasNew(seen: AchievementSummary.seenSet(from: seenAwards)),
            cheers: cheersState,
            onProfile: { isPresentingAccount = true },
            onAwards: {
                seenAwards = awards.seenValue
                isPresentingAllAchievements = true
            },
            onCheers: openCheers,
            profileTip: currentTip as? HomeProfileTip,
            awardsTip: currentTip as? HomeAchievementsTip
        )
        .onChange(of: awards.seenValue, initial: true) { _, value in
            // Awards earned before this window existed are not "new".
            if seenAwards == nil, !value.isEmpty { seenAwards = value }
        }
        // "Want to try" count, live.
        .task(id: user.id) {
            guard let community, user.isPersistent else { return }
            for await ids in community.feedService.savedPostIDsStream(userID: user.id) {
                savedPostIDs = ids
            }
        }
    }

    private var cheersState: HomeTopRow.CheersState {
        guard user.isPersistent else { return .guest }
        guard let community else { return .notMember }
        if community.sharing.membership != nil || !community.sharing.hasLoadedMembership {
            return .member(saved: savedPostIDs.count)
        }
        return .notMember
    }

    private func openCheers() {
        switch cheersState {
        case .guest:
            isPresentingAccount = true
        case .notMember:
            isPresentingJoin = true
        case .member:
            guard let community else { return }
            myCheers = MyCheersViewModel(service: community.feedService, userID: user.id)
            isPresentingMyCheers = true
        }
    }

    @ViewBuilder
    private var feedCard: some View {
        if let community {
            CommunityFeedCard(
                feed: community.liveFeed,
                membership: feedMembership(community),
                offTip: currentTip as? HomeFeedOffTip,
                present: { presentPost($0, now: $1) },
                onOpenPost: { openPost($0) },
                onOpenAll: {
                    feedList = FeedListViewModel(service: community.feedService)
                    isPresentingFeed = true
                },
                onTurnOn: turnOnSharing
            )
        }
    }

    /// 2026-12-20: the stat line of every earned award, for the Awards
    /// grid. Same lookup as the sheet, sticky-earned included.
    private var earnedAchievementStats: [AchievementID: AchievementDetailStat] {
        var stats: [AchievementID: AchievementDetailStat] = [:]
        for progress in viewModel.progresses {
            let id = progress.id
            let wasCelebrated = viewModel.celebratedIDs.contains(id.rawValue)
            guard let achievement = viewModel.achievements.first(where: { $0.id == id })
                ?? (wasCelebrated ? Achievement(id: id, parameter: nil) : nil) else { continue }
            stats[id] = AchievementDetailStats.stat(
                for: achievement,
                records: viewModel.records,
                profile: profile,
                fxSnapshot: viewModel.fxSnapshot
            )
        }
        return stats
    }

    private func openPushedPost() async {
        let router = PushRouter.shared
        guard let postID = router.pendingPostID, let community else { return }
        router.pendingPostID = nil
        // Left the feed meanwhile: Home is where we stay.
        guard let post = try? await community.feedService.post(id: postID) else { return }
        isPresentingFeed = false
        isPresentingMyCheers = false
        openPost(post)
    }

    private func openPost(_ post: FeedPost) {
        var cheers: PostCheersModel?
        if let community {
            let sharing = community.sharing
            let isPersistent = user.isPersistent
            cheers = PostCheersModel(
                post: post,
                userID: user.id,
                service: community.feedService,
                analytics: sharing.analyticsService,
                viewer: {
                    guard isPersistent else { return .guest }
                    return sharing.isMember ? .member : .notMember
                }
            )
        }
        selectedPost = OpenedPost(post: post, cheers: cheers)
    }

    private func runAfterPostSheet() {
        defer { afterPostSheet = nil }
        // A cup may have just left the "Want to try" list.
        if isPresentingMyCheers, let myCheers {
            Task { await myCheers.load() }
        }
        switch afterPostSheet {
        case .needsMembership: isPresentingJoin = true
        case .needsAccount: isPresentingAccount = true
        default: break
        }
    }

    private func feedMembership(_ community: HomeCommunity) -> FeedMembership {
        community.sharing.feedMembership
    }

    private func turnOnSharing() {
        guard let community else { return }
        switch feedMembership(community) {
        case .sharing: break
        case .paused: confirmsResume = true
        case .notMember: isPresentingJoin = true
        case .guest: isPresentingAccount = true
        }
    }

    /// C143: the post author's public profile, inside the post sheet.
    private func authorProfile(for post: FeedPost) -> (() -> PublicProfileView)? {
        guard community != nil else { return nil }
        let authorID = post.author.userID
        return { publicProfile(of: authorID, onHidden: { selectedPost = nil }) }
    }

    /// Anyone's public profile: a post's author, or (2026-12-20) one of
    /// the people who want to try your cup.
    private func publicProfile(of userID: String, onHidden: @escaping () -> Void) -> PublicProfileView {
        let sharing = community?.sharing
        let catalogs = community?.catalogs ?? .preview
        let isMine = userID == user.id
        let viewer = isMine ? nil : ViewerCoffee(records: viewModel.records)
        return PublicProfileView(
            model: PublicProfileModel(userID: userID, isMine: isMine) { id in
                guard let sharing else { throw CancellationError() }
                return try await sharing.profile(of: id)
            },
            moderation: sharing?.moderation,
            onHidden: onHidden,
            present: { profile in
                PublicProfilePresentation.make(profile: profile, isMine: isMine, viewer: viewer, catalogs: catalogs)
            }
        )
    }

    private func presentPost(_ post: FeedPost, now: Date = .now) -> FeedPostPresentation {
        FeedPostPresentation.make(
            post: post,
            catalogs: community?.catalogs ?? .preview,
            baseCurrencyCode: viewModel.baseCurrencyCode,
            fxSnapshot: viewModel.fxSnapshot,
            viewerID: user.id,
            now: now
        )
    }

    /// **C113:** two columns of achievement-style tiles. `Grid` rather
    /// than `LazyVGrid` so both tiles of a row share the taller height;
    /// an odd last tile stays half-width.
    private func insightGrid(_ insights: [HomeInsight], showsTip: Bool = true) -> some View {
        let tipID = showsTip ? insights.first?.id : nil
        // Variant C (2026-12-15): three to a row.
        let perRow = 3
        let rows = stride(from: 0, to: insights.count, by: perRow).map {
            Array(insights[$0..<min($0 + perRow, insights.count)])
        }
        return Grid(horizontalSpacing: AppSpacing.xs + 2, verticalSpacing: AppSpacing.xs + 2) {
            ForEach(rows, id: \.first?.id) { row in
                GridRow {
                    ForEach(row) { insight in
                        insightTile(insight)
                            .coffeeTip(
                                insight.id == tipID ? currentTip as? HomeInsightsTip : nil,
                                arrowEdge: .top
                            )
                    }
                    ForEach(row.count..<perRow, id: \.self) { _ in
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    }
                }
            }
        }
    }

    /// Held back while an achievement celebration is on screen.
    private var currentTip: (any Tip)? {
        viewModel.celebrationQueue.isEmpty ? tipGroup.currentTip : nil
    }

    private func insightTile(_ insight: HomeInsight) -> some View {
        HomeInsightTile(
            content: HomeInsightContentBuilder.tile(
                for: insight,
                drinkTypeName: { viewModel.drinkTypeName(forID: $0) },
                placeTypeName: { viewModel.placeTypeName(forID: $0) }
            ),
            isCompact: true,
            onTap: { selectedInsight = insight }
        )
    }

    /// Add Coffee CTA. Lives inside `safeAreaInset(.bottom)` (set up
    /// at the view-level above) so the scroll content auto-resizes
    /// to leave room and physically ends at the top of the button.
    /// Background matches the scroll surface (`backgroundSecondary`)
    /// so the safe-area band reads as part of the same continuous
    /// "content zone" — no visible seam between the scroll content
    /// and the CTA strip.
    private var addRecordCTA: some View {
        AppButton.primary("home.action.addCoffee", size: .large, leadingIcon: .add) {
            presentAddRecord()
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.bottom, AppSpacing.sm)
        .padding(.top, AppSpacing.sm)
        .background(Color.app.backgroundSecondary)
        .accessibilityIdentifier("home.addCoffee")
    }

    @ViewBuilder
    private var errorBanner: some View {
        if let error = viewModel.topLevelError {
            HomeErrorBanner(
                error: error,
                onDismiss: { viewModel.dismissTopLevelError() },
                onRetry: { Task { await viewModel.refreshFXSnapshot() } }
            )
            .padding(.horizontal, AppSpacing.lg)
            .padding(.top, AppSpacing.sm)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    // MARK: - Intents

    private func presentAddRecord() {
        // Build a fresh VM for every sheet presentation so the form
        // never shows stale state from a previous attempt. Setting
        // `addRecordViewModel` is sufficient — `.sheet(item:)` reads
        // it directly and presents. The form dismisses itself via
        // its environment `dismiss` on success.
        //
        // C98: `onSubmitted` flows the saved record into the
        // `SaveCelebrationCoordinator`. The `achievementUnlockPending`
        // flag is read at callback-time — in practice the records
        // observation stream resolves a few hundred ms after the
        // submit returns, so the queue is almost always empty here
        // and the achievement overlay (if any) stacks on top via
        // z-order — see `MainAuthenticatedShell.body` for the
        // layering rationale.
        let coordinator = saveCelebrationCoordinator
        let homeVM = viewModel
        addRecordViewModel = viewModel.makeAddRecordViewModel(
            services: addRecordServices,
            onSubmitted: { saved in
                coordinator.recordSaved(
                    saved,
                    achievementUnlockPending: !homeVM.celebrationQueue.isEmpty
                )
            }
        )
    }
}

// MARK: - Loading placeholder

/// Lightweight loading state for the insight zone (C71). The old
/// per-card skeletons (3-row recent activity, sparkline shimmer)
/// went away with the cards themselves — at this stage the user
/// has *one* mental section to wait for ("the insights"), so a
/// single centred ProgressView is honest and fast.
private struct HomeLoadingPlaceholder: View {
    var body: some View {
        VStack(spacing: AppSpacing.md) {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(Color.app.brandPrimary)
            Text("home.insights.loading")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.xxl)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Empty state (zero records)

/// Friendly "log your first coffee" prompt (C71). Replaces the
/// pre-C71 `HomeEmptyRecentCard` (which lived inside the recent-
/// activity section) — it's now the only thing shown when the
/// user has zero records, so the wording is slightly broader
/// ("nothing logged yet" rather than "no recent records").
private struct HomeEmptyHomeCard: View {
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: AppSpacing.md) {
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 44, weight: .regular))
                .foregroundStyle(Color.app.brandPrimary.opacity(0.75))
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)

            Text("home.empty.title")
                .font(.app.title3.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)

            Text("home.empty.description")
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            AppButton.secondary("home.action.addFirst", size: .medium, leadingIcon: .add) {
                onAdd()
            }
            .padding(.top, AppSpacing.xs)
            .frame(maxWidth: 240)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.xxl)
        .padding(.horizontal, AppSpacing.lg)
        .appCard(padding: 0)
    }
}

// MARK: - Error banner

private struct HomeErrorBanner: View {
    let error: HomeError
    let onDismiss: () -> Void
    let onRetry: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            Image(app: .warning)
                .foregroundStyle(Color.app.warning)
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(messageKey)
                    .font(.app.subheadline.weight(.medium))
                    .foregroundStyle(Color.app.textPrimary)
                if showRetry {
                    Button("home.action.retry") { onRetry() }
                        .font(.app.footnote.weight(.semibold))
                        .foregroundStyle(Color.app.brandPrimary)
                }
            }
            Spacer(minLength: AppSpacing.sm)
            Button(action: onDismiss) {
                Image(app: .close)
                    .foregroundStyle(Color.app.textTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(AppSpacing.md)
        .background(AppShape.md.fill(Color.app.surfaceRaised))
        .overlay(AppShape.md.stroke(Color.app.borderSubtle, lineWidth: 0.5))
        .appShadow(.soft)
    }

    private var messageKey: LocalizedStringKey {
        switch error {
        case .offline:           return "home.error.offline"
        case .permissionDenied:  return "home.error.permissionDenied"
        case .fxOffline:         return "home.error.fxOffline"
        case .underlying:        return "home.error.unknown"
        }
    }

    private var showRetry: Bool {
        if case .fxOffline = error { return true }
        return false
    }
}

#if DEBUG
private enum HomePreviewFixtures {
    static let user = AuthUser(
        id: "preview-user",
        email: "andrei@example.com",
        displayName: "Andrei K",
        photoURL: nil,
        isAnonymous: false,
        isEmailVerified: true,
        providers: [.email],
        createdAt: .now
    )

    static let profile = UserProfile(
        userID: "preview-user",
        firstName: "Andrei",
        lastName: "K",
        countryCode: "RU",
        baseCurrencyCode: "USD",
        avatarURL: nil,
        privacyAcceptedAt: .now,
        createdAt: .now,
        updatedAt: .now
    )

    static func services(_ container: ServiceContainer) -> HomeAddRecordServices {
        HomeAddRecordServices(
            geocodingService: container.geocodingService,
            currentLocationProvider: container.currentLocationProvider,
            placeSearchService: container.placeSearchService,
            nearbyPOIService: container.nearbyPOIService,
            recentPlacesRepository: container.recentPlacesRepository,
            fallbackCoordinates: Location.Coordinates(latitude: 51.5125, longitude: -0.124),
            entitlementsService: container.entitlementsService,
            photoUploadService: container.photoUploadService
        )
    }

    @MainActor
    static func upgradeServices(_ container: ServiceContainer) -> GuestUpgradeServices {
        GuestUpgradeServices(
            authService: container.authService,
            obtainAppleCredential: {
                .apple(idToken: "preview", rawNonce: "nonce", fullName: nil)
            },
            obtainGoogleCredential: {
                .google(idToken: "preview", accessToken: nil)
            }
        )
    }
}

#Preview("Home — populated") {
    let container = ServiceContainer.preview()
    let user = HomePreviewFixtures.user
    let profile = HomePreviewFixtures.profile
    if let mock = container.recordRepository as? RecordRepositoryMock {
        Task {
            _ = try? await mock.create(.fixture(
                userID: user.id,
                drinkTypeID: "cappuccino",
                drinkSizeID: "ml300",
                price: Money(amount: 4.20, currencyCode: "USD"),
                date: Date()
            ))
            _ = try? await mock.create(.fixture(
                userID: user.id,
                drinkTypeID: "espresso",
                drinkSizeID: "ml100",
                price: Money(amount: 2.50, currencyCode: "EUR"),
                date: Date().addingTimeInterval(-86400)
            ))
            _ = try? await mock.create(.fixture(
                userID: user.id,
                drinkTypeID: "americano",
                drinkSizeID: "ml250",
                price: Money(amount: 380, currencyCode: "JPY"),
                date: Date().addingTimeInterval(-172800)
            ))
        }
    }
    let homeVM = HomeViewModel(
        userID: user.id,
        profile: profile,
        recordRepository: container.recordRepository,
        fxService: container.fxService,
        appCatalogs: container.appCatalogs,
        userDrinkTypeRepository: container.userDrinkTypeRepository,
        userDrinkSizeRepository: container.userDrinkSizeRepository,
        userPlaceTypeRepository: container.userPlaceTypeRepository
    )
    return HomeView(
        viewModel: homeVM,
        user: user,
        profile: profile,
        addRecordServices: HomePreviewFixtures.services(container),
        userProfileService: container.userProfileService,
        avatarUploadService: container.avatarUploadService,
        guestUpgradeServices: HomePreviewFixtures.upgradeServices(container),
        onSignOut: {},
        onDeleteAccount: {},
        saveCelebrationCoordinator: SaveCelebrationCoordinator(
            userIDProvider: { user.id },
            historyProvider: { homeVM.records },
            store: container.saveMilestoneStore
        )
    )
}

#Preview("Home — empty") {
    let container = ServiceContainer.preview()
    let user = HomePreviewFixtures.user
    let profile = HomePreviewFixtures.profile
    let homeVM = HomeViewModel(
        userID: user.id,
        profile: profile,
        recordRepository: container.recordRepository,
        fxService: container.fxService,
        appCatalogs: container.appCatalogs,
        userDrinkTypeRepository: container.userDrinkTypeRepository,
        userDrinkSizeRepository: container.userDrinkSizeRepository,
        userPlaceTypeRepository: container.userPlaceTypeRepository
    )
    return HomeView(
        viewModel: homeVM,
        user: user,
        profile: profile,
        addRecordServices: HomePreviewFixtures.services(container),
        userProfileService: container.userProfileService,
        avatarUploadService: container.avatarUploadService,
        guestUpgradeServices: HomePreviewFixtures.upgradeServices(container),
        onSignOut: {},
        onDeleteAccount: {},
        saveCelebrationCoordinator: SaveCelebrationCoordinator(
            userIDProvider: { user.id },
            historyProvider: { homeVM.records },
            store: container.saveMilestoneStore
        )
    )
}
#endif

/// A post opened in the sheet, with its cheers model (C142).
struct OpenedPost: Identifiable {
    let post: FeedPost
    let cheers: PostCheersModel?
    var id: String { post.id }
}
