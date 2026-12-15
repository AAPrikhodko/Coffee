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
            .disabled(!model.hasLoaded)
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

/// Someone else's post: how many want to try it, as one more card
/// (2026-12-15) rather than a line crowding the button.
struct FeedPostWantCountCard: View {

    let count: Int

    var body: some View {
        HStack(spacing: AppSpacing.xs) {
            Image(systemName: "bookmark.fill")
                .foregroundStyle(Color.app.brandPrimary)
            Text("feed.cheers.a11y \(count)")
                .font(.app.subheadline.weight(.semibold))
                .foregroundStyle(Color.app.textPrimary)
                .monospacedDigit()
                .contentTransition(.numericText())
            Spacer(minLength: 0)
        }
        .padding(AppSpacing.md)
        .appCard(padding: 0)
        .animation(.default, value: count)
        .accessibilityElement(children: .combine)
    }
}

/// Who cheered your own post: a card in the sheet's card stack.
struct FeedPostCheerersCard: View {

    @Bindable var model: PostCheersModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: "bookmark.fill")
                    .foregroundStyle(Color.app.brandPrimary)
                Text("feed.cheers.section \(model.count)")
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
            }
            .padding(AppSpacing.md)
            .accessibilityAddTraits(.isHeader)

            if !model.hasLoaded {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, AppSpacing.md)
            } else if !model.cheerers.isEmpty {
                // 2026-12-15: nobody yet → just the "· 0" header.
                ForEach(model.cheerers) { profile in
                    Rectangle()
                        .fill(Color.app.borderStrong.opacity(0.7))
                        .frame(height: 0.5)
                        .padding(.leading, AppSpacing.md)
                    cheererRow(profile)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard(padding: 0)
        .task { await model.load() }
    }

    private func cheererRow(_ profile: CommunityProfile) -> some View {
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
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm)
        .accessibilityElement(children: .combine)
    }
}
