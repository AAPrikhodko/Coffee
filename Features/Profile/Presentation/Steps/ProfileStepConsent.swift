import SwiftUI

/// Step 3 — Privacy / Terms consent.
///
/// Single tappable row toggles `hasAcceptedPrivacy`. The row doubles as the
/// legal disclosure, with inline links to the Terms and Privacy documents
/// that open in an in-app Safari view. URLs are placeholders in C13; they
/// point to `coffee.md` on GitHub (or anywhere the project hosts docs) and
/// will be replaced with real legal copy before App Store submission.
struct ProfileStepConsent: View {

    @Bindable var viewModel: ProfileSetupViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                heading

                summary

                consentRow

                if let error = viewModel.topLevelError {
                    InfoBanner(
                        tone: .error,
                        title: errorTitle(for: error),
                        actionTitle: "common.dismiss",
                        action: { viewModel.dismissTopLevelError() }
                    )
                }
            }
            .padding(.horizontal, AppSpacing.xl)
            .padding(.vertical, AppSpacing.xl)
        }
        .background(Color.app.background)
    }

    // MARK: - Subviews

    private var heading: some View {
        VStack(spacing: AppSpacing.xs) {
            Image(app: .shield)
                .font(.system(size: 40))
                .foregroundStyle(Color.app.brandPrimary)
                .padding(.bottom, AppSpacing.sm)
            Text("profile.step.consent.title")
                .font(.app.title2)
                .fontWeight(.bold)
                .foregroundStyle(Color.app.textPrimary)
            Text("profile.step.consent.subtitle")
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AppSpacing.md)
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            summaryRow(icon: .coffee,  title: "profile.consent.row.records")
            summaryRow(icon: .map,     title: "profile.consent.row.locations")
            summaryRow(icon: .currency, title: "profile.consent.row.currency")
        }
        .padding(.vertical, AppSpacing.md)
        .padding(.horizontal, AppSpacing.md)
        .background(AppShape.md.fill(Color.app.surfaceRaised))
        .overlay(AppShape.md.stroke(Color.app.borderSubtle, lineWidth: 1))
    }

    private func summaryRow(icon: AppIcon, title: LocalizedStringKey) -> some View {
        HStack(spacing: AppSpacing.md) {
            Image(app: icon)
                .font(.system(size: 18))
                .foregroundStyle(Color.app.brandPrimary)
                .frame(width: 24)
            Text(title)
                .font(.app.subheadline)
                .foregroundStyle(Color.app.textPrimary)
            Spacer()
        }
    }

    private var consentRow: some View {
        Button {
            viewModel.togglePrivacy()
        } label: {
            // C87 polish (#16): the previous `.firstTextBaseline` alignment
            // recomputed the HStack baseline whenever the checkmark Image
            // appeared / disappeared inside the ZStack, which made the
            // multi-line consent text "jump" by ~1pt on every tap. `.top` is
            // visually equivalent (checkbox sits next to the first line) and
            // independent of the checkmark's font baseline, so toggling the
            // state no longer reflows the surrounding text.
            HStack(alignment: .top, spacing: AppSpacing.md) {
                checkbox
                consentText
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(AppSpacing.md)
            .background(AppShape.md.fill(Color.app.surfaceRaised))
            .overlay(AppShape.md.stroke(Color.app.borderSubtle, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var checkbox: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(viewModel.draft.hasAcceptedPrivacy ? Color.app.brandPrimary : Color.app.borderSubtle, lineWidth: 1.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(viewModel.draft.hasAcceptedPrivacy ? Color.app.brandPrimary : .clear)
                )
            if viewModel.draft.hasAcceptedPrivacy {
                Image(app: .checkmark)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.app.textOnBrand)
            }
        }
        // Pin the entire stack to a fixed footprint so the checkmark Image
        // can't push the HStack around when it appears (see #16).
        .frame(width: 22, height: 22)
        // Nudge to the cap-height baseline of the consent text so the box
        // visually "anchors" to the first line rather than its top edge.
        .padding(.top, 2)
    }

    private var consentText: some View {
        // `AttributedString` via markdown lets us render inline links
        // without building a per-platform rich-text widget. The two URLs
        // are placeholders — real Terms / Privacy documents arrive before
        // App Store submission (see plan §1.6).
        let markdown = NSLocalizedString("profile.consent.text", comment: "")
        let attributed = (try? AttributedString(
            markdown: markdown,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(markdown)
        return Text(attributed)
            .font(.app.footnote)
            .foregroundStyle(Color.app.textSecondary)
            .tint(Color.app.brandPrimary)
            .multilineTextAlignment(.leading)
    }

    // MARK: - Error mapping

    private func errorTitle(for error: UserProfileError) -> LocalizedStringKey {
        switch error {
        case .notFound:            return "profile.error.notFound"
        case .networkUnavailable:  return "profile.error.network"
        case .permissionDenied:    return "profile.error.permissionDenied"
        case .unknown:             return "profile.error.unknown"
        }
    }
}
