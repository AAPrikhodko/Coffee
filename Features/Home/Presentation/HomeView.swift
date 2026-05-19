import SwiftUI

/// Home screen — Home v2 layout (C71).
///
/// Layout, top-down (inside the sticky `AccountHeader`):
///
/// 1. **Insight hero** (`HomeInsightHero`) — the single highest-
///    priority narrative insight, full-width, brand-tinted.
/// 2. **Insight grid** (`HomeInsightGrid`) — 2-column grid of the
///    remaining pattern insights, with span-2-on-odd-count to keep
///    the bottom row flush.
/// 3. **Latest sip** (`HomeLatestSipFooter`) — full-width footer
///    surfacing the single most-recent record; tap opens the same
///    `HomeInsightDetailSheet` as the grid tiles.
/// 4. **Add coffee CTA** — sticky pill that presents `AddRecordView`.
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
public struct HomeView: View {

    @Bindable var viewModel: HomeViewModel
    let user: AuthUser
    let profile: UserProfile
    let addRecordServices: HomeAddRecordServices
    /// Threaded for `EditProfileSheet`. C69 polish v1.2 wires the
    /// whole identity row in `AccountHeader` to open the sheet
    /// (avatar + name + secondary lines are one tap target — Apple
    /// Music "now playing" pattern). Phase 7 will add a Settings →
    /// Profile row using the same sheet on the second surface.
    let userProfileService: any UserProfileService
    let onSignOut: () -> Void

    @State private var addRecordViewModel: AddRecordViewModel?
    @State private var isPresentingEditProfile: Bool = false
    /// C69: tap on an unlocked achievement strip badge surfaces a
    /// `.medium` detent detail sheet. `Achievement` is `Identifiable`,
    /// so `.sheet(item:)` is the cleanest binding — guarantees we
    /// only ever present with a concrete value (no race between
    /// "presenting" Bool and "selected" optional).
    @State private var selectedAchievement: Achievement?
    /// C70: tap on an insight hero or grid tile surfaces a `.medium`
    /// detent detail sheet. `HomeInsight` is `Identifiable` (id =
    /// `HomeInsightKind`), so `.sheet(item:)` is the cleanest binding
    /// — same pattern as `selectedAchievement` above.
    @State private var selectedInsight: HomeInsight?
    /// C69 polish v1.2 collapse-on-scroll state. We measure the
    /// ScrollView's vertical offset via a `PreferenceKey` (see
    /// `HomeScrollOffsetKey` below) and convert it to a bistable
    /// `isCompact` flag via hysteresis in `.onChange` (see
    /// `updateCompactState(for:)`). Stored on the view, not the VM —
    /// it's a pure UI concern (scroll state isn't business logic).
    @State private var scrollOffset: CGFloat = 0

    /// C69 polish v1.2: bistable mode for the sticky `AccountHeader`.
    /// `false` renders the full hero (avatar + name + country + member-
    /// since + achievement strip + sign-out). `true` renders the compact
    /// bar (small avatar + name + sign-out) with a hairline divider.
    /// Hysteresis prevents ping-pong when a finger rests near the swap
    /// threshold; the `withAnimation` block in `updateCompactState`
    /// drives the morph through one `easeInOut(0.25)` curve so all
    /// height / opacity / position changes arrive together.
    @State private var isCompact: Bool = false

    public init(
        viewModel: HomeViewModel,
        user: AuthUser,
        profile: UserProfile,
        addRecordServices: HomeAddRecordServices,
        userProfileService: any UserProfileService,
        onSignOut: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.user = user
        self.profile = profile
        self.addRecordServices = addRecordServices
        self.userProfileService = userProfileService
        self.onSignOut = onSignOut
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                // C69 polish v1.2: invisible 0-height probe anchored at
                // the top of the scroll content reports its `minY` via
                // PreferenceKey on every layout pass. We translate that
                // delta into a bistable `isCompact` flag via hysteresis
                // (`updateCompactState`). Background GeometryReader
                // keeps the probe from contributing to layout — it
                // occupies the ScrollView's coordinate space but no
                // visible space.
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: HomeScrollOffsetKey.self,
                        value: proxy.frame(in: .named(Self.scrollSpace)).minY
                    )
                }
                .frame(height: 0)

                // C72 polish v1 (Доп 12 D): insight zone lives in a
                // `backgroundSecondary` "section" with a rounded top
                // edge. The `AccountHeader` above keeps the base
                // background, so the two zones read as separate
                // surfaces (Wallet "card-on-list" idiom) — gives the
                // header weight without a divider line, and grounds
                // the data section visually. Horizontal padding moves
                // inside the section so the rounded background spans
                // edge-to-edge.
                insightSection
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
            .coordinateSpace(name: Self.scrollSpace)
            .onPreferenceChange(HomeScrollOffsetKey.self) { newValue in
                scrollOffset = newValue
                updateCompactState(for: newValue)
            }
            .background(Color.app.background.ignoresSafeArea())
            // C69 polish v1.2: own the entire top chrome. The system
            // navigation bar is hidden completely; the hero IS the
            // header, pinned via `safeAreaInset(.top)` so scroll content
            // slides UNDER it. There is no second copy in the scroll
            // content — overlap (the polish v1 / v1.1 bug) is impossible
            // by construction. GeoMap already ships without a nav-bar
            // title, so the inconsistency with Charts/Calendar is a
            // recognised pattern rather than a regression.
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                AccountHeader(
                    profile: profile,
                    achievements: viewModel.achievements,
                    isCompact: isCompact,
                    onIdentityTap: { isPresentingEditProfile = true },
                    onAchievementTap: { selectedAchievement = $0 },
                    onSignOut: onSignOut
                )
            }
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
            // C68 polish v1: push profile-driven base-currency changes
            // (from `EditProfileSheet`) into the view-model. The VM
            // recomputes lifetime + rolling totals against the cached
            // FX snapshot — no re-fetch, no remount, no lost state.
            // See `HomeViewModel.updateBaseCurrency(_:)` for the full
            // rationale of why a "let → mutable + .onChange" pattern
            // was needed instead of letting SwiftUI recreate the VM.
            .onChange(of: profile.baseCurrencyCode) { _, newCode in
                viewModel.updateBaseCurrency(newCode)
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
            // C68: profile edit. Driven by `isPresentingEditProfile`
            // rather than `.sheet(item:)` because we don't carry a
            // value across — `profile` is already in scope. The
            // saved value re-enters via `AppRouter.profileStream`
            // (Firestore listener), so we don't need a callback to
            // propagate; the sheet dismisses itself on success.
            .sheet(isPresented: $isPresentingEditProfile) {
                EditProfileSheet(
                    profile: profile,
                    userProfileService: userProfileService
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
                        placeTypeName: { viewModel.placeTypeName(forID: $0) }
                    )
                )
            }
            .sheet(item: $selectedAchievement) { achievement in
                if let entry = AchievementCatalog.entry(for: achievement.id) {
                    // C69 polish v1 (G3): the sheet renders a per-
                    // achievement narrative number ("Longest streak:
                    // 12 days", "Visited 4 countries", …). The helper
                    // returns nil when there's nothing honest to say
                    // (no convertible FX records for Big Spender,
                    // missing drinkLover parameter); the sheet then
                    // simply omits the stat row.
                    AchievementDetailSheet(
                        achievement: achievement,
                        entry: entry,
                        stat: AchievementDetailStats.stat(
                            for: achievement,
                            records: viewModel.records,
                            profile: profile,
                            fxSnapshot: viewModel.fxSnapshot
                        )
                    )
                }
            }
        }
    }

    // MARK: - Collapse-on-scroll

    /// Named coordinate space the scroll-offset probe reports into.
    /// Lives on the type (not as a property) so the GeometryReader
    /// and `.coordinateSpace(...)` agree without threading a String.
    private static let scrollSpace = "home.scroll"

    /// Scroll-offset thresholds for the bistable `AccountHeader`
    /// mode swap (C69 polish v1.2).
    ///
    /// `scrollOffset` is **negative** when the user scrolls up
    /// (content slides up under the sticky header).
    ///
    /// - `showCompactBelow` (-90): once the user has scrolled past
    ///   this point, the achievement strip has cleared the visible
    ///   area — safe to collapse the header into compact mode.
    ///   Picked larger than polish v1.1 (-50) because the full
    ///   header is now taller (strip lives inside the header, not
    ///   above it in scroll content) and we want collapse to fire
    ///   after the user has visibly committed to scrolling.
    /// - `hideCompactAbove` (-60): on the way back, the header
    ///   stays compact until the user is well clear of the swap
    ///   point — 30pt hysteresis band, large enough to feel
    ///   decisive, small enough not to feel laggy. (Polish v1.1
    ///   used 25pt; widened here to match the bigger geometry.)
    private static let showCompactBelow: CGFloat = -90
    private static let hideCompactAbove: CGFloat = -60

    /// Bistable update with hysteresis. Called from the scroll-
    /// offset `.onChange` handler. The animation curve matches
    /// the `AccountHeader.body` morph curve so the parent-driven
    /// flag and the header's own internal animation arrive in
    /// lockstep.
    private func updateCompactState(for offset: CGFloat) {
        if isCompact {
            if offset > Self.hideCompactAbove {
                withAnimation(.easeInOut(duration: 0.25)) {
                    isCompact = false
                }
            }
        } else {
            if offset < Self.showCompactBelow {
                withAnimation(.easeInOut(duration: 0.25)) {
                    isCompact = true
                }
            }
        }
    }

    // MARK: - Sections

    /// C71 insight zone: 3-slot stack (hero / grid / latestSip
    /// footer) plus loading + empty placeholders.
    ///
    /// Routing rules:
    ///
    /// - `latestSip` is **always** rendered as a full-width footer
    ///   when present. It never competes for the hero slot or a
    ///   grid cell — its visual weight is record-shaped, not
    ///   pattern-shaped, and full-width keeps the rhythm clean.
    /// - The hero is the highest-priority **non-latestSip** insight.
    /// - The grid takes everything else (also non-latestSip).
    /// - Grid handles the span-2-when-odd rule internally so the
    ///   layout stays flush even with 1 / 3 / 5 middle tiles.
    @ViewBuilder
    private var insightZone: some View {
        if viewModel.isLoading {
            HomeLoadingPlaceholder()
        } else if viewModel.records.isEmpty {
            HomeEmptyHomeCard { presentAddRecord() }
        } else {
            let nonLatest = viewModel.insights.filter { $0.kind != .latestSip }
            let latest = viewModel.insights.first(where: { $0.kind == .latestSip })

            VStack(spacing: AppSpacing.md) {
                if let hero = nonLatest.first {
                    HomeInsightHero(
                        content: HomeInsightContentBuilder.hero(
                            for: hero,
                            drinkTypeName: { viewModel.drinkTypeName(forID: $0) },
                            placeTypeName: { viewModel.placeTypeName(forID: $0) }
                        ),
                        onTap: { selectedInsight = hero }
                    )
                }

                HomeInsightGrid(
                    tiles: Array(nonLatest.dropFirst()),
                    drinkTypeName: { viewModel.drinkTypeName(forID: $0) },
                    placeTypeName: { viewModel.placeTypeName(forID: $0) },
                    onTap: { selectedInsight = $0 }
                )

                if case .latestSip(let record) = latest {
                    HomeLatestSipFooter(
                        record: record,
                        drinkChoice: viewModel.drinkTypeChoice(for: record),
                        onTap: { selectedInsight = latest }
                    )
                }
            }
        }
    }

    /// `backgroundSecondary` "section" containing the insight zone.
    /// Rounded top corners + edge-to-edge fill produces the Wallet-
    /// style card boundary against the `AccountHeader` above (C72
    /// polish v1 — Доп 12 D).
    ///
    /// Why `UnevenRoundedRectangle` (and not `.background(...)` on a
    /// padded view): we want the fill to span the full screen width
    /// regardless of the inner content's horizontal padding. Inset
    /// the content inside the section, not the section itself, so the
    /// background bleeds to the device edges.
    private var insightSection: some View {
        VStack(spacing: AppSpacing.xl) {
            insightZone
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.top, AppSpacing.xl)
        .padding(.bottom, AppSpacing.xl)
        .frame(maxWidth: .infinity)
        .background(
            UnevenRoundedRectangle(
                topLeadingRadius: 24,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 24,
                style: .continuous
            )
            .fill(Color.app.backgroundSecondary)
        )
    }

    /// Add Coffee CTA. Lives inside `safeAreaInset(.bottom)` (set up
    /// at the view-level above) so the scroll content auto-resizes
    /// to leave room and physically ends at the top of the button.
    /// The opaque background fill keeps scrolling content from
    /// bleeding through the safe-area band when the scroll bounces.
    private var addRecordCTA: some View {
        AppButton.primary("home.action.addCoffee", size: .large, leadingIcon: .add) {
            presentAddRecord()
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.bottom, AppSpacing.sm)
        .padding(.top, AppSpacing.sm)
        .background(Color.app.background)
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
        // its environment `dismiss` on success; we don't need an
        // `onSubmitted` callback to drive presentation state.
        addRecordViewModel = viewModel.makeAddRecordViewModel(
            services: addRecordServices,
            onSubmitted: nil
        )
    }
}

// MARK: - Scroll offset PreferenceKey

/// Reports the scroll-content's top `minY` in the named
/// `HomeView.scrollSpace`. Convention: positive when the user pulls
/// down (rubber-band), 0 at rest, negative as the user scrolls up.
/// Consumed by `HomeView.updateCompactState(for:)` which drives the
/// bistable `isCompact` flag on `AccountHeader` (C69 polish v1.2).
///
/// Uses `min` as the reducer (rather than the default `value =
/// nextValue()`) so multiple GeometryReader emissions per frame
/// resolve to the "most scrolled" reading — a defensive guard
/// against transient overshoot on bouncy scroll release.
private struct HomeScrollOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = min(value, nextValue())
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
    return HomeView(
        viewModel: HomeViewModel(
            userID: user.id,
            profile: profile,
            recordRepository: container.recordRepository,
            fxService: container.fxService,
            appCatalogs: container.appCatalogs,
            userDrinkTypeRepository: container.userDrinkTypeRepository,
            userDrinkSizeRepository: container.userDrinkSizeRepository,
            userPlaceTypeRepository: container.userPlaceTypeRepository
        ),
        user: user,
        profile: profile,
        addRecordServices: HomePreviewFixtures.services(container),
        userProfileService: container.userProfileService,
        onSignOut: {}
    )
}

#Preview("Home — empty") {
    let container = ServiceContainer.preview()
    let user = HomePreviewFixtures.user
    let profile = HomePreviewFixtures.profile
    return HomeView(
        viewModel: HomeViewModel(
            userID: user.id,
            profile: profile,
            recordRepository: container.recordRepository,
            fxService: container.fxService,
            appCatalogs: container.appCatalogs,
            userDrinkTypeRepository: container.userDrinkTypeRepository,
            userDrinkSizeRepository: container.userDrinkSizeRepository,
            userPlaceTypeRepository: container.userPlaceTypeRepository
        ),
        user: user,
        profile: profile,
        addRecordServices: HomePreviewFixtures.services(container),
        userProfileService: container.userProfileService,
        onSignOut: {}
    )
}
#endif
