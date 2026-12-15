import SwiftUI
import TipKit

/// The title inside every Home card (2026-12-15): one style for all.
enum HomeCardTitle {
    static let font = Font.app.headline.weight(.semibold)
}

/// Home's top row (decided 2026-12-15): equal windows — Profile ·
/// Awards · Cheers — in the same card chrome as every other Home
/// block, chevron in the top-right corner, the whole window one
/// button. Rating joins as a window in 1.3.
///
/// While the windows fit, they share the width; with more than three,
/// or at accessibility text sizes, the row becomes a horizontal shelf
/// whose last visible window is cut by about a third, so it reads as
/// scrollable (the Wi-Fi Map pattern).
struct HomeTopRow: View {

    enum CheersState: Equatable {
        /// Cups this member saved to try (2026-12-15).
        case member(saved: Int)
        case notMember
        case guest
    }

    let profile: UserProfile
    let awards: AchievementSummary
    let hasNewAward: Bool
    let cheers: CheersState
    let onProfile: () -> Void
    let onAwards: () -> Void
    let onCheers: () -> Void
    var profileTip: (any Tip)?
    var awardsTip: (any Tip)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let windowCount = 3

    var body: some View {
        if windowCount > 3 || dynamicTypeSize >= .accessibility1 {
            GeometryReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: AppSpacing.sm) {
                        windows(width: proxy.size.width / 2.6)
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollClipDisabled()
            }
            .frame(height: dynamicTypeSize >= .accessibility3 ? 220 : 180)
        } else {
            HStack(alignment: .top, spacing: AppSpacing.sm) {
                windows(width: nil)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func windows(width: CGFloat?) -> some View {
        window(width: width, action: onProfile, identifier: "home.top.profile") { profileContent }
            .coffeeTip(profileTip, arrowEdge: .top)
        window(width: width, action: onAwards, identifier: "home.top.awards") { awardsContent }
            .coffeeTip(awardsTip, arrowEdge: .top)
        window(width: width, action: onCheers, identifier: "home.top.cheers") { cheersContent }
    }

    private func window<Content: View>(
        width: CGFloat?,
        action: @escaping () -> Void,
        identifier: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Button(action: action) {
            content()
                .padding(AppSpacing.sm + 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(alignment: .topTrailing) {
                    Image(app: .chevronRight)
                        .font(.app.caption1.weight(.semibold))
                        .foregroundStyle(Color.app.textTertiary)
                        .padding(AppSpacing.sm + 2)
                        .accessibilityHidden(true)
                }
                .background(AppShape.lg.fill(Color.app.surfaceRaised))
                .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
                .contentShape(AppShape.lg)
        }
        .buttonStyle(.plain)
        .frame(width: width)
        .frame(maxWidth: width == nil ? .infinity : nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Profile

    private var profileContent: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            ProfileAvatarView(url: profile.avatarURL, initials: profile.initials, size: 48)
            Spacer(minLength: 0)
            Text(verbatim: profile.firstName)
                .font(.app.subheadline.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let country = CountryCatalog.find(profile.countryCode) {
                ViewThatFits(in: .horizontal) {
                    Text(verbatim: "\(country.flagEmoji) \(country.displayName)")
                    Text(verbatim: country.flagEmoji)
                }
                .font(.app.caption1)
                .foregroundStyle(Color.app.textSecondary)
                .lineLimit(1)
            }
        }
    }

    // MARK: - Awards

    private var awardsContent: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            HStack(spacing: AppSpacing.xxs) {
                Text("home.top.awards.title")
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if hasNewAward {
                    Circle()
                        .fill(Color.app.error)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                }
            }
            Spacer(minLength: 0)
            LazyVGrid(
                columns: [GridItem(.fixed(26), spacing: 6), GridItem(.fixed(26), spacing: 6)],
                alignment: .leading,
                spacing: 6
            ) {
                ForEach(awards.slots) { slot in
                    AwardBadge(slot: slot)
                }
            }
            .accessibilityHidden(true)
            Text("home.top.awards.count \(awards.earnedCount) \(awards.total)")
                .font(.app.caption1)
                .monospacedDigit()
                .foregroundStyle(Color.app.textSecondary)
                .lineLimit(1)
        }
        .accessibilityValue(hasNewAward ? Text("home.achievements.new") : Text(verbatim: ""))
    }

    // MARK: - Cheers

    static var wantToTryTitleLines: [String] {
        String(localized: "home.top.wantToTry.title").components(separatedBy: "\n")
    }

    private var cheersContent: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            // One word group per line ("Want / to try"), each shrunk to
            // fit rather than hyphenated.
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(Self.wantToTryTitleLines.enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .font(.app.subheadline.weight(.semibold))
            .foregroundStyle(Color.app.textPrimary)
            .padding(.trailing, AppSpacing.md)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("feed.cheers.button"))
            Spacer(minLength: 0)
            switch cheers {
            case .member(let saved):
                HStack(spacing: AppSpacing.xxs) {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.app.brandPrimary)
                    Text(verbatim: "\(saved)")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.app.textPrimary)
                        .contentTransition(.numericText())
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                Text("home.top.cheers.received")
                    .font(.app.caption1)
                    .foregroundStyle(Color.app.textSecondary)
                    .lineLimit(1)
            case .notMember, .guest:
                Image(systemName: "bookmark")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.app.textTertiary)
                Text(cheers == .guest ? "home.top.cheers.guest" : "home.top.cheers.join")
                    .font(.app.caption1)
                    .foregroundStyle(Color.app.brandPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
        }
    }
}

/// One badge of the Awards window: earned in the strip's filled style,
/// locked with its progress ring.
private struct AwardBadge: View {
    let slot: AchievementSummary.Slot

    var body: some View {
        ZStack {
            if slot.isEarned {
                Circle().fill(Color.app.brandPrimary)
            } else {
                Circle().fill(Color.app.brandPrimary.opacity(0.08))
                Circle().stroke(Color.app.brandPrimary.opacity(0.18), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: slot.fraction)
                    .stroke(Color.app.brandPrimary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            if let symbol = AchievementCatalog.entry(for: slot.id)?.symbolName {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(slot.isEarned ? Color.app.textOnBrand : Color.app.textTertiary)
                    .symbolRenderingMode(.monochrome)
            }
        }
        .frame(width: 26, height: 26)
    }
}
