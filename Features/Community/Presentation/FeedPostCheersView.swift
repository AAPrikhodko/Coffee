import SwiftUI

/// Cheers in the post sheet (C142).
///
/// Someone else's post: one capsule button, outlined until you cheer,
/// filled in the brand colour after; the hands bounce and the phone
/// taps once. A line under an untouched button says what a cheer is.
/// Your own post: an eyebrow section "Cheers · N" with who cheered,
/// in the sheet's place-section style.
struct FeedPostCheersView: View {

    @Bindable var model: PostCheersModel
    let onOutcome: (PostCheersModel.TapOutcome) -> Void

    var body: some View {
        Group {
            if model.isMine {
                cheerersSection
            } else {
                button
            }
        }
        .task { await model.load() }
    }

    // MARK: - Button

    private var button: some View {
        VStack(spacing: AppSpacing.xs) {
            Button {
                Task { onOutcome(await model.tap()) }
            } label: {
                HStack(spacing: AppSpacing.xs) {
                    Image(systemName: model.hasCheered ? "hands.clap.fill" : "hands.clap")
                        .symbolEffect(.bounce, value: model.hasCheered)
                    Text("feed.cheers.button")
                    if model.count > 0 {
                        Text(verbatim: "\(model.count)")
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                }
                .font(.app.subheadline.weight(.semibold))
                .foregroundStyle(model.hasCheered ? Color.app.textOnBrand : Color.app.brandPrimary)
                .padding(.horizontal, AppSpacing.lg)
                .padding(.vertical, AppSpacing.sm)
                .frame(minHeight: 44)
                .background(
                    Capsule().fill(model.hasCheered ? Color.app.brandPrimary : Color.clear)
                )
                .overlay(Capsule().stroke(Color.app.brandPrimary, lineWidth: 1.5))
                .contentShape(Capsule())
                .animation(.spring(duration: 0.3), value: model.hasCheered)
                .animation(.default, value: model.count)
            }
            .buttonStyle(.plain)
            .disabled(!model.hasLoaded)
            .sensoryFeedback(.impact(weight: .light), trigger: model.hasCheered)
            .accessibilityLabel(Text("feed.cheers.a11y \(model.count)"))
            .accessibilityAddTraits(model.hasCheered ? .isSelected : [])
            .accessibilityIdentifier("feed.cheers.button")

            if model.failed {
                Text("feed.cheers.failed")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.error)
            } else if !model.hasCheered {
                Text("feed.cheers.hint")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Who cheered

    private var cheerersSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack(spacing: AppSpacing.xxs) {
                Image(systemName: "hands.clap.fill")
                Text("feed.cheers.section \(model.count)")
            }
            .font(.app.footnote.weight(.semibold))
            .foregroundStyle(Color.app.textSecondary)
            .textCase(.uppercase)
            .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 0) {
                if !model.hasLoaded {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(AppSpacing.md)
                } else if model.cheerers.isEmpty {
                    Text("feed.cheers.empty")
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(AppSpacing.md)
                } else {
                    ForEach(Array(model.cheerers.enumerated()), id: \.element.id) { index, profile in
                        if index > 0 {
                            Rectangle()
                                .fill(Color.app.borderSubtle)
                                .frame(height: 0.5)
                                .padding(.leading, AppSpacing.md + 28 + AppSpacing.sm)
                        }
                        cheererRow(profile)
                    }
                }
            }
            .background(AppShape.lg.fill(Color.app.surfaceRaised))
            .overlay(AppShape.lg.stroke(Color.app.borderSubtle, lineWidth: 0.5))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
