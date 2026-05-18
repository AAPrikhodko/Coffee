import Charts
import SwiftUI

/// Home screen — first cut for Phase 2.
///
/// Layout, top-down:
///
/// 1. Identity header — avatar, full name, "member since".
/// 2. Stats hero — lifetime cup count + lifetime spent in base
///    currency. The hero degrades gracefully when the FX snapshot
///    is unavailable.
/// 3. Recent activity — the last five records, with a chevron row
///    that previews "see all" (lands in Phase 3 with the calendar).
/// 4. Primary CTA — "Add coffee" pill that presents `AddRecordView`
///    as a sheet. The sheet dismisses itself on success and the
///    records observation reflects the new entry on the next tick.
///
/// Sign-out moves into the toolbar as a small icon for now; the full
/// settings tab is deferred per the Phase 2 / Variant C plan.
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

                VStack(spacing: AppSpacing.xl) {
                    // C70: narrative insights zone. Renders only when
                    // the evaluator has anything to say (a fresh user
                    // with 0 records sees nothing here — old stats /
                    // trends / recent below still surface the
                    // "you're new" empty state). The hero is always
                    // the highest-priority qualifying insight; the
                    // grid takes the rest. Same `selectedInsight`
                    // drives the detail sheet for both surfaces, so
                    // tap-anywhere behaviour is uniform.
                    insightZone

                    // Old Phase 2 cards stay in place this checkpoint.
                    // C71 will rip them out (and the recentActivity
                    // list collapses into a single `HomeRecordsSheet`
                    // crumb) — keeping them now lets the manual smoke
                    // compare new vs old on the same screen.
                    HomeStatsCard(
                        stats: viewModel.stats,
                        baseCurrencyCode: profile.baseCurrencyCode,
                        isLoading: viewModel.isLoading
                    )
                    HomeTrendsCard(
                        stats: viewModel.stats,
                        isLoading: viewModel.isLoading
                    )
                    recentActivitySection
                    Spacer(minLength: AppSpacing.xxl)
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.top, AppSpacing.lg)
                .padding(.bottom, AppSpacing.huge) // room for sticky CTA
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
            .overlay(alignment: .bottom) {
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

    /// C70 insight zone: hero + 2-col grid. Empty when the evaluator
    /// produces nothing — the wrapper view renders as zero-height so
    /// the rest of the stack collapses naturally without us needing
    /// an outer `if`.
    @ViewBuilder
    private var insightZone: some View {
        if let hero = viewModel.insights.first {
            VStack(spacing: AppSpacing.md) {
                HomeInsightHero(
                    content: HomeInsightContentBuilder.hero(
                        for: hero,
                        drinkTypeName: { viewModel.drinkTypeName(forID: $0) },
                        placeTypeName: { viewModel.placeTypeName(forID: $0) }
                    ),
                    onTap: { selectedInsight = hero }
                )

                HomeInsightGrid(
                    tiles: Array(viewModel.insights.dropFirst()),
                    drinkTypeName: { viewModel.drinkTypeName(forID: $0) },
                    placeTypeName: { viewModel.placeTypeName(forID: $0) },
                    onTap: { selectedInsight = $0 }
                )
            }
        }
    }

    @ViewBuilder
    private var recentActivitySection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            HStack {
                Text("home.recent.title")
                    .font(.app.title3)
                    .foregroundStyle(Color.app.textPrimary)
                Spacer()
                if !viewModel.records.isEmpty {
                    Text(verbatim: "\(viewModel.records.count)")
                        .font(.app.subheadline.weight(.semibold))
                        .foregroundStyle(Color.app.textTertiary)
                }
            }

            if viewModel.isLoading {
                HomeRecentSkeleton()
            } else if viewModel.records.isEmpty {
                HomeEmptyRecentCard {
                    presentAddRecord()
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.recentRecords().enumerated()), id: \.element.id) { idx, record in
                        HomeRecordRow(
                            record: record,
                            drinkChoice: viewModel.drinkTypeChoice(for: record),
                            sizeChoice: viewModel.drinkSizeChoice(for: record),
                            placeChoice: viewModel.placeTypeChoice(for: record)
                        )
                        if idx < viewModel.recentRecords().count - 1 {
                            Divider().padding(.leading, 64)
                        }
                    }
                }
                .appCard(padding: 0)
            }
        }
    }

    private var addRecordCTA: some View {
        AppButton.primary("home.action.addCoffee", size: .large, leadingIcon: .add) {
            presentAddRecord()
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.bottom, AppSpacing.lg)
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

// MARK: - Stats card

private struct HomeStatsCard: View {
    let stats: HomeStats
    let baseCurrencyCode: String
    let isLoading: Bool

    var body: some View {
        AppCard {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                Text("home.stats.title")
                    .font(.app.headline)
                    .foregroundStyle(Color.app.textPrimary)

                if isLoading {
                    HStack(spacing: AppSpacing.lg) {
                        statTile(
                            value: "—",
                            label: "home.stats.cups",
                            icon: .coffee
                        )
                        AppDivider().frame(width: 1, height: 56)
                        statTile(
                            value: "—",
                            label: "home.stats.spent",
                            icon: .currency
                        )
                    }
                } else {
                    HStack(spacing: AppSpacing.lg) {
                        statTile(
                            value: stats.cupsCount.formatted(),
                            label: "home.stats.cups",
                            icon: .coffee
                        )
                        AppDivider().frame(width: 1, height: 56)
                        statTile(
                            value: stats.totalSpent.formatted(),
                            label: "home.stats.spent",
                            icon: .currency
                        )
                    }

                    if stats.unconvertedRecordsCount > 0 {
                        HStack(spacing: AppSpacing.sm) {
                            Image(app: .info)
                                .foregroundStyle(Color.app.textTertiary)
                            Text("home.stats.partialFXNote")
                                .font(.app.footnote)
                                .foregroundStyle(Color.app.textTertiary)
                        }
                    }
                }
            }
        }
    }

    private func statTile(value: String, label: LocalizedStringKey, icon: AppIcon) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            HStack(spacing: AppSpacing.sm) {
                Image(app: icon)
                    .foregroundStyle(Color.app.brandPrimary)
                Text(value)
                    .font(.app.title2.weight(.bold))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Text(label)
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Trends card

/// Period-scoped metrics that complement the lifetime hero. The
/// 10-day row gets a sparkline + delta pill so the user sees the
/// shape of recent activity at a glance — a flat number can't
/// tell "8 cups bunched on Monday" apart from "8 cups spread
/// evenly". The 365-day row keeps the simpler tile layout: a
/// year is too far back to sparkline meaningfully on the home
/// card.
private struct HomeTrendsCard: View {
    let stats: HomeStats
    let isLoading: Bool

    var body: some View {
        AppCard {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                Text("home.trends.title")
                    .font(.app.headline)
                    .foregroundStyle(Color.app.textPrimary)

                VStack(alignment: .leading, spacing: AppSpacing.md) {
                    HStack(alignment: .firstTextBaseline, spacing: AppSpacing.md) {
                        statTile(
                            value: isLoading ? "—" : stats.cupsLast10Days.formatted(),
                            label: "home.trends.last10Days",
                            icon: .coffee
                        )
                        if !isLoading,
                           let pct = stats.cupsLast10DaysChangePercent {
                            HomeTrendsDeltaPill(percent: pct)
                        }
                    }

                    if !isLoading {
                        HomeTrendsSparkline(series: stats.cupsLast10DaysSeries)
                            .frame(height: 36)
                            .accessibilityHidden(true)
                    }
                }

                AppDivider()

                statTile(
                    value: isLoading ? "—" : stats.spentLast365Days.formatted(),
                    label: "home.trends.last365Days",
                    icon: .currency
                )
            }
        }
    }

    private func statTile(value: String, label: LocalizedStringKey, icon: AppIcon) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xxs) {
            HStack(spacing: AppSpacing.sm) {
                Image(app: icon)
                    .foregroundStyle(Color.app.brandPrimary)
                Text(value)
                    .font(.app.title2.weight(.bold))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Text(label)
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Delta pill

private struct HomeTrendsDeltaPill: View {
    let percent: Double

    var body: some View {
        let isPositive = percent >= 0
        let tint: Color = isPositive ? Color.app.success : Color.app.error
        let arrow: String = isPositive ? "arrow.up.right" : "arrow.down.right"
        // Round to whole percent — the home card is a glance
        // surface, not a finance dashboard. Sign is rendered
        // explicitly so the user reads "+15%" / "−15%" rather
        // than "15%" / "-15%" which is jarring when negative.
        let magnitude = Int(abs(percent).rounded())
        let formatted = "\(isPositive ? "+" : "−")\(magnitude)%"

        return HStack(spacing: AppSpacing.xxs) {
            Image(systemName: arrow)
                .font(.app.caption1.weight(.semibold))
            Text(verbatim: formatted)
                .font(.app.caption1.weight(.semibold))
                .monospacedDigit()
        }
        .foregroundStyle(tint)
        .padding(.horizontal, AppSpacing.sm)
        .padding(.vertical, AppSpacing.xxs)
        .background(tint.opacity(0.12), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            isPositive
                ? Text("home.trends.last10Days.changeUp \(magnitude)")
                : Text("home.trends.last10Days.changeDown \(magnitude)")
        )
    }
}

// MARK: - Sparkline

/// Minimal Swift Charts line + area sparkline over the
/// 10-day cup series. We deliberately hide axes/legend — this is a
/// shape preview, not a chart. When all values are zero the chart
/// renders a flat line at baseline, which is the right empty state
/// (the surrounding pill + count still tell the user "0 cups").
private struct HomeTrendsSparkline: View {
    let series: [Int]

    var body: some View {
        // Axis labels are non-localized: the chart is
        // `.accessibilityHidden(true)` and visually hides axes, so
        // they only exist for Charts' internal plumbing.
        Chart {
            ForEach(Array(series.enumerated()), id: \.offset) { index, value in
                AreaMark(
                    x: .value("Day", index),
                    y: .value("Cups", value)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            Color.app.brandPrimary.opacity(0.25),
                            Color.app.brandPrimary.opacity(0.00),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Day", index),
                    y: .value("Cups", value)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(Color.app.brandPrimary)
                .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartYScale(domain: 0...max(1, (series.max() ?? 0)))
    }
}

// MARK: - Recent activity row

private struct HomeRecordRow: View {
    let record: Record
    /// Either a system catalog entry or a user-created custom drink.
    /// `nil` when the record points at an id that no longer exists
    /// in either catalog (orphan after a custom-drink delete) — the
    /// row falls back to a neutral avatar and "Unknown drink".
    let drinkChoice: DrinkTypeChoice?
    /// `nil` when the record references a deleted custom size — the
    /// row simply omits the size badge instead of rendering a
    /// confusing placeholder.
    let sizeChoice: DrinkSizeChoice?
    /// `nil` when the record's `placeTypeID` no longer resolves to
    /// either the system catalog or a user place (e.g. the user
    /// deleted the custom place after creating the record). The row
    /// then omits the place icon entirely — better than rendering an
    /// "Unknown" badge that adds noise without information.
    let placeChoice: PlaceTypeChoice?

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            drinkAvatar
                .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                drinkLabel
                    .font(.app.body.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)

                HStack(spacing: AppSpacing.xs) {
                    if let placeChoice {
                        placeBadge(for: placeChoice)
                        Text("·")
                    }
                    if let sizeChoice {
                        Text(sizeChoice.displayName)
                        Text("·")
                    }
                    Text(record.date, style: .date)
                }
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
            }

            Spacer(minLength: AppSpacing.sm)

            if let firstPhotoURL {
                photoThumb(firstPhotoURL)
                    .frame(width: 32, height: 32)
            }

            Text(record.price.formatted())
                .font(.app.body.weight(.medium))
                .foregroundStyle(Color.app.textPrimary)
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.md)
        .frame(minHeight: 64)
    }

    /// First valid URL from `record.photoURLs`, or `nil` when the
    /// record carries no photos / only malformed entries. We resolve
    /// once per body evaluation and pass the URL down to the thumb,
    /// so the SwiftUI view tree stays stable when the array is empty.
    private var firstPhotoURL: URL? {
        record.photoURLs
            .lazy
            .compactMap { URL(string: $0) }
            .first
    }

    /// Trailing photo indicator. We use `AsyncImage` so the SDK
    /// handles caching and progressive load; on failure we render
    /// a small placeholder rather than disappearing — the absence
    /// of the thumb would tell the user "no photo" when actually
    /// there is one and the load just hasn't returned yet.
    @ViewBuilder
    private func photoThumb(_ url: URL) -> some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFill()
            case .empty:
                Rectangle().fill(Color.app.surfaceRaised)
            case .failure:
                Image(systemName: "photo")
                    .foregroundStyle(Color.app.textTertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.app.surfaceRaised)
            @unknown default:
                Rectangle().fill(Color.app.surfaceRaised)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var drinkLabel: some View {
        switch drinkChoice {
        case .system(let type):
            // System catalog drinks ship with a localisation key —
            // routed through `Localizable.xcstrings`.
            Text(LocalizedStringKey(type.localizationKey))
        case .custom(let type):
            // Custom names are user-typed; render verbatim so the
            // catalog lookup doesn't accidentally rewrite them.
            Text(verbatim: type.name)
        case .none:
            Text("home.recent.drink.unknown")
        }
    }

    @ViewBuilder
    private var drinkAvatar: some View {
        ZStack {
            Circle()
                .fill(Color.app.brandPrimary.opacity(0.10))
            switch drinkChoice {
            case .system(let type):
                if let assetName = type.iconAssetName {
                    Image(assetName)
                        .resizable()
                        .scaledToFit()
                        .padding(8)
                } else {
                    Image(systemName: type.sfSymbolName)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color.app.brandPrimary)
                }
            case .custom(let type):
                Text(type.emoji)
                    .font(.system(size: 24))
            case .none:
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
            }
        }
    }

    // Compact place indicator next to the drink size. We render
    // *only* the icon (SF Symbol for system catalog entries,
    // emoji for custom user places) to keep the metadata row at a
    // glanceable two-line height. The full place name still surfaces
    // on the record detail screen.
    @ViewBuilder
    private func placeBadge(for choice: PlaceTypeChoice) -> some View {
        switch choice {
        case .system(let type):
            Image(systemName: type.sfSymbolName)
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .accessibilityLabel(LocalizedStringKey(type.localizationKey))
        case .custom(let type):
            Text(type.emoji)
                .accessibilityLabel(Text(verbatim: type.name))
        }
    }
}

// MARK: - Skeleton + empty + error

private struct HomeRecentSkeleton: View {
    var body: some View {
        VStack(spacing: AppSpacing.sm) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: AppSpacing.md) {
                    Circle()
                        .fill(Color.app.surfaceRaised)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        Capsule()
                            .fill(Color.app.surfaceRaised)
                            .frame(width: 140, height: 12)
                        Capsule()
                            .fill(Color.app.surfaceRaised)
                            .frame(width: 80, height: 10)
                    }
                    Spacer()
                    Capsule()
                        .fill(Color.app.surfaceRaised)
                        .frame(width: 60, height: 12)
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.vertical, AppSpacing.md)
            }
        }
        .appCard(padding: 0)
    }
}

private struct HomeEmptyRecentCard: View {
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: AppSpacing.md) {
            Image(app: .coffee)
                .font(.system(size: 36))
                .foregroundStyle(Color.app.textTertiary)
            Text("home.recent.empty.title")
                .font(.app.headline)
                .foregroundStyle(Color.app.textPrimary)
                .multilineTextAlignment(.center)
            Text("home.recent.empty.description")
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
            AppButton.secondary("home.action.addFirst", size: .medium, leadingIcon: .add) {
                onAdd()
            }
            .padding(.top, AppSpacing.xs)
            .frame(maxWidth: 240)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.xl)
        .padding(.horizontal, AppSpacing.lg)
        .appCard(padding: 0)
    }
}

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
