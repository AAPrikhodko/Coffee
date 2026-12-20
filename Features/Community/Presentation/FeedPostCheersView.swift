import SwiftUI

/// The cheer button pinned under the post sheet (C142, laid out
/// 2026-12-15 like Home's "Add coffee").
///
/// Full width, 56 pt. Filled while there is something to do; once you
/// cheered, it turns outlined and the hands stay filled. The hands
/// bounce and the phone taps once. Above an untouched button a line
/// says what a cheer is.
struct FeedPostCheersBar: View {

    @Bindable var model: PostCheersModel
    let onOutcome: (PostCheersModel.TapOutcome) -> Void

    var body: some View {
        VStack(spacing: AppSpacing.xs) {
            if model.failed {
                Text("feed.cheers.failed")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.error)
            }

            Button {
                Task { onOutcome(await model.tap()) }
            } label: {
                HStack(spacing: AppSpacing.sm) {
                    // 2026-12-15: "Want to try" — a bookmark, not applause.
                    Image(systemName: model.hasCheered ? "bookmark.fill" : "bookmark")
                        .symbolEffect(.bounce, value: model.hasCheered)
                    Text(model.hasCheered ? "feed.cheers.saved" : "feed.cheers.button")
                }
                .font(.app.headline.weight(.semibold))
                .foregroundStyle(model.hasCheered ? Color.app.brandPrimary : Color.app.textOnBrand)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(AppShape.md.fill(model.hasCheered ? Color.clear : Color.app.brandPrimary))
                .overlay(AppShape.md.stroke(Color.app.brandPrimary, lineWidth: model.hasCheered ? 1.5 : 0))
                .contentShape(AppShape.md)
                .animation(.spring(duration: 0.3), value: model.hasCheered)
                .animation(.default, value: model.count)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.impact(weight: .light), trigger: model.hasCheered)
            .accessibilityLabel(Text("feed.cheers.a11y \(model.count)"))
            .accessibilityAddTraits(model.hasCheered ? .isSelected : [])
            .accessibilityIdentifier("feed.cheers.button")
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.top, AppSpacing.sm)
        .padding(.bottom, AppSpacing.sm)
        .background(Color.app.backgroundSecondary)
        .task { await model.load() }
    }
}

/// 2026-12-20: everyone who wants to try your cup; a row opens their
/// public profile.
struct FeedPostCheerersList: View {

    @Bindable var model: PostCheersModel
    var profile: ((String) -> PublicProfileView)?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(model.cheerers.enumerated()), id: \.element.id) { index, cheerer in
                    if index > 0 { FeedPostCheererRow.divider }
                    if let profile {
                        NavigationLink {
                            profile(cheerer.userID)
                        } label: {
                            FeedPostCheererRow(profile: cheerer, showsChevron: true)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        FeedPostCheererRow(profile: cheerer, showsChevron: false)
                    }
                }
            }
            .appCard(padding: 0)
            .padding(.horizontal, AppSpacing.lg)
            .padding(.vertical, AppSpacing.md)
        }
        .background(Color.app.sheetBackgroundSecondary)
        .navigationTitle(Text("feed.cheers.section \(model.count)"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }
}

private struct FeedPostCheererRow: View {

    let profile: CommunityProfile
    let showsChevron: Bool

    static var divider: some View {
        Rectangle()
            .fill(Color.app.borderStrong.opacity(0.7))
            .frame(height: 0.5)
            .padding(.leading, AppSpacing.md)
    }

    var body: some View {
        HStack(spacing: AppSpacing.sm) {
            ProfileAvatarView(
                url: profile.avatarURL,
                initials: FeedPostPresentation.initials(of: profile.displayName),
                size: 28
            )
            Text(verbatim: profile.countryCode.isEmpty
                 ? profile.displayName
                 : "\(profile.displayName) \(CountryCatalog.flagEmoji(for: profile.countryCode))")
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 0)
            if showsChevron {
                Image(app: .chevronRight)
                    .font(.app.footnote.weight(.semibold))
                    .foregroundStyle(Color.app.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm)
        .accessibilityElement(children: .combine)
    }
}
