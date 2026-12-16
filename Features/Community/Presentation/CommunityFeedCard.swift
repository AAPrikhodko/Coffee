import SwiftUI

/// Home's "Now drinking" block (C141, renamed 2026-12-15).
///
/// Section title (`title3` semibold) with an honest LIVE badge: the
/// dot pulses only while the newest post is under 15 minutes old;
/// otherwise the title stands alone. Below, a card with the three
/// newest posts (`FeedPostRow`), a line that invites non-members to
/// share, and "All posts ›". Post ages re-render every 30 s, so
/// "5 min ago" never freezes.
struct CommunityFeedCard: View {

    enum Membership: Equatable {
        case member
        /// An account that has not joined: invite to share.
        case notMember
        /// A guest: publishing needs an account.
        case guest
    }

    let feed: LiveFeedViewModel
    let membership: Membership
    let present: (FeedPost, Date) -> FeedPostPresentation
    let onOpenPost: (FeedPost) -> Void
    let onOpenAll: () -> Void
    let onJoin: () -> Void
    let onCreateAccount: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// C144: posts of authors the viewer hid never show.
    @Environment(\.hiddenAuthorIDs) private var hiddenAuthorIDs

    private var posts: [FeedPost] { feed.posts.filter { !hiddenAuthorIDs.contains($0.author.userID) } }

    var body: some View {
        // 2026-12-15: one Home rule — a block is a card with its title
        // inside, top-left, LIVE (or a chevron) on the right.
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(spacing: 0) {
                header(now: context.date)
                    .padding(.horizontal, AppSpacing.md)
                    .padding(.top, AppSpacing.md)
                    .padding(.bottom, AppSpacing.xs)
                content(now: context.date)
                invite
                rowDivider
                allPostsRow
            }
            .appCard(padding: 0)
            .clipShape(AppShape.lg)
        }
        .task { await feed.observe() }
    }

    // MARK: - Header

    private func header(now: Date) -> some View {
        HStack(spacing: AppSpacing.sm) {
            Text("home.feed.title")
                .font(HomeCardTitle.font)
                .foregroundStyle(Color.app.textPrimary)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: AppSpacing.sm)

            if feed.hasLoaded, feed.isLive(now: now) {
                FeedLiveBadge()
            }
        }
    }

    // MARK: - Posts

    @ViewBuilder
    private func content(now: Date) -> some View {
        if !feed.hasLoaded {
            // Grey rows only while loading; a short feed just makes
            // the card shorter.
            VStack(spacing: 0) {
                ForEach(0..<CommunityFeedCard.placeholderCount, id: \.self) { index in
                    if index > 0 { rowDivider }
                    FeedPostRow(content: CommunityFeedCard.placeholderRow)
                        .padding(.horizontal, AppSpacing.md)
                        .padding(.vertical, AppSpacing.sm)
                }
            }
            .redacted(reason: .placeholder)
            .accessibilityHidden(true)
        } else if posts.isEmpty {
            VStack(spacing: AppSpacing.xs) {
                Text("home.feed.empty.title")
                    .font(.app.subheadline.weight(.medium))
                    .foregroundStyle(Color.app.textPrimary)
                Text("home.feed.empty.message")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(AppSpacing.lg)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(posts.enumerated()), id: \.element.id) { index, post in
                    if index > 0 { rowDivider }
                    Button {
                        onOpenPost(post)
                    } label: {
                        FeedPostRow(content: present(post, now).rowContent)
                            .padding(.horizontal, AppSpacing.md)
                            .padding(.vertical, AppSpacing.sm)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .transition(reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .move(edge: .top).combined(with: .opacity),
                            removal: .opacity
                        ))
                }
            }
            .clipped()
            .animation(reduceMotion ? .easeInOut(duration: 0.3) : .spring(duration: 0.5), value: posts.map(\.id))
        }
    }

    // MARK: - Invite and footer

    @ViewBuilder
    private var invite: some View {
        switch membership {
        case .member:
            EmptyView()
        case .notMember:
            rowDivider
            inviteRow(titleKey: "home.feed.invite.join", action: onJoin)
        case .guest:
            rowDivider
            inviteRow(titleKey: "home.feed.invite.account", action: onCreateAccount)
        }
    }

    private func inviteRow(titleKey: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.md) {
                Image(app: .people)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.app.brandPrimary)
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 24, alignment: .leading)
                    .accessibilityHidden(true)
                Text(titleKey)
                    .font(.app.subheadline.weight(.medium))
                    .foregroundStyle(Color.app.brandPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: AppSpacing.sm)
            }
            .padding(AppSpacing.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var allPostsRow: some View {
        Button(action: onOpenAll) {
            HStack {
                Text("home.feed.allPosts")
                    .font(.app.subheadline.weight(.medium))
                    .foregroundStyle(Color.app.textPrimary)
                Spacer()
                Image(app: .chevronRight)
                    .font(.app.footnote.weight(.semibold))
                    .foregroundStyle(Color.app.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(AppSpacing.md)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.feed.allPosts")
    }

    private static let placeholderCount = LiveFeedViewModel.limit

    private static let placeholderRow = FeedPostRow.Content(
        avatarURL: nil,
        initials: " ",
        displayName: "Coffee Lover",
        countryCode: nil,
        summary: "Flat white · Café, City",
        timeText: "5 min ago",
        thumbnailURL: nil
    )

    /// Settings' hairline, inset to the text column (32 pt avatar).
    private var rowDivider: some View {
        Rectangle()
            .fill(Color.app.borderStrong.opacity(0.7))
            .frame(height: 0.5)
            .padding(.leading, AppSpacing.md + 32 + AppSpacing.md)
            .accessibilityHidden(true)
    }
}

/// Pulsing dot + LIVE (Home's feed card and "All posts").
struct FeedLiveBadge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // 2026-12-15: a little more air between the dot and LIVE.
        HStack(spacing: AppSpacing.xs + AppSpacing.xxs) {
            LiveDot(animated: !reduceMotion)
            AppBadge("home.feed.badge.live", tone: .error)
        }
        // 2026-12-16: a toolbar slot is narrow on smaller phones and
        // wrapped "LIVE" onto two lines; the badge keeps its own width.
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// The red LIVE dot; pulses unless Reduce Motion is on.
private struct LiveDot: View {
    let animated: Bool
    @State private var pulsing = false

    var body: some View {
        Circle()
            .fill(Color.app.error)
            .frame(width: 8, height: 8)
            .scaleEffect(pulsing ? 1.35 : 1)
            .opacity(pulsing ? 0.55 : 1)
            .onAppear {
                guard animated else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    pulsing = true
                }
            }
            .accessibilityHidden(true)
    }
}
