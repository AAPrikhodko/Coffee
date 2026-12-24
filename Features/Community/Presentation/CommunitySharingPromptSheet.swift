import SwiftUI

/// The one-time "Share in the feed?" question (C138, decided 2026-12-14).
///
/// Same chrome as the permissions wizard (`PermissionCard`: hero,
/// title, description, check-mark bullets, large primary + tertiary
/// secondary), with a preview row showing how the user will appear.
/// "Share" is the consent; "Not now" is remembered and never asked
/// again — sharing stays one switch away in Settings.
struct CommunitySharingPromptSheet: View {

    let coordinator: CommunitySharingCoordinator
    let details: CommunityPublicDetails
    let initials: String
    /// What the newest record would look like as a post.
    let previewSummary: String
    let onFinished: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            PermissionCard(
                icon: .people,
                tint: Color.app.brandPrimary,
                titleKey: "community.share.prompt.title",
                descriptionKey: "community.share.prompt.description",
                bullets: [
                    "community.share.prompt.bullet.profile",
                    "community.share.prompt.bullet.posts",
                    "community.share.prompt.bullet.control"
                ],
                primaryTitleKey: "community.share.prompt.action.share",
                secondaryTitleKey: "community.share.prompt.action.notNow",
                isRequesting: coordinator.isWorking,
                statusMessageKey: failureMessage,
                onPrimary: {
                    Task {
                        if await coordinator.share(details) { onFinished() }
                    }
                },
                onSecondary: {
                    coordinator.decline()
                    onFinished()
                },
                accessory: AnyView(preview),
                footer: AnyView(legalNote),
                heroSize: 88
            )
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.app.background.ignoresSafeArea())
        .presentationDetents([.large])
        .interactiveDismissDisabled(coordinator.isWorking)
        .analyticsScreen(.communitySharing)
    }

    // MARK: - Preview

    private var preview: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("community.share.prompt.preview.caption")
                .font(.app.footnote.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
                .textCase(.uppercase)

            FeedPostRow(content: .init(
                avatarURL: details.avatarURL,
                initials: initials,
                displayName: details.displayName ?? String(localized: "community.share.prompt.preview.noName"),
                countryCode: details.countryCode,
                summary: previewSummary,
                timeText: nil,
                thumbnailURL: nil
            ))
        }
        .appCard(padding: AppSpacing.md)
    }

    private var legalNote: some View {
        Button {
            openURL(AppLinks.termsOfService)
        } label: {
            Text("community.share.prompt.legal")
                .font(.app.caption1)
                .foregroundStyle(Color.app.textTertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("settings.about.externalLink.a11yHint"))
    }

    private var failureMessage: LocalizedStringKey? {
        switch coordinator.failure {
        case nil: nil
        case .nameMissing: "community.share.error.nameMissing"
        case .accountRequired: "community.share.error.accountRequired"
        case .network: "community.share.error.network"
        case .other: "community.share.error.other"
        }
    }
}

/// How the person would look in the feed, for screens that offer to join
/// and do not know the profile themselves (the record form).
struct FeedIdentity {
    var details: CommunityPublicDetails
    var initials: String
    var previewSummary: String
}

extension EnvironmentValues {
    @Entry var feedIdentity: FeedIdentity?
}

/// Text for the preview row: the newest record as a post would read it.
enum CommunitySharingPreview {

    static func summary(
        latest record: Record?,
        catalogs: AppCatalogs,
        customDrinkTypes: [UserDrinkType]
    ) -> String {
        guard let record else { return String(localized: "community.share.prompt.preview.sample") }
        let drink = DrinkTypeChoice.resolve(
            id: record.drinkTypeID,
            systemCatalog: catalogs,
            customDrinkTypes: customDrinkTypes
        )?.displayName ?? String(localized: "charts.records.row.unknownDrink")
        let place = [record.place.name, record.place.cityName]
            .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return place.isEmpty ? drink : "\(drink) · \(place.joined(separator: ", "))"
    }
}
