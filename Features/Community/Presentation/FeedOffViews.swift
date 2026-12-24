import SwiftUI
import TipKit

/// "You are not in the feed" as a quiet icon (2026-12-24): beside the
/// title of Home's feed card and in the header of the full feed. It adds
/// no height and does not nag someone who switched sharing off on purpose.
struct FeedOffIcon: View {
    var body: some View {
        Image(app: .peopleOff)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Color.app.textSecondary)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

/// Home's icon: a tap explains it and offers to share.
struct FeedOffButton: View {

    let membership: FeedMembership
    var tip: HomeFeedOffTip?
    let onTurnOn: () -> Void

    @State private var isExplaining = false
    @State private var wantsToTurnOn = false

    var body: some View {
        Button {
            tip?.invalidate(reason: .actionPerformed)
            isExplaining = true
        } label: {
            FeedOffIcon()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("feed.off.title"))
        .accessibilityIdentifier("home.feed.off")
        .popover(isPresented: $isExplaining, arrowEdge: .top) {
            explanation
                .presentationCompactAdaptation(.popover)
                // The next sheet or alert can only come up once this
                // one is gone.
                .onDisappear {
                    guard wantsToTurnOn else { return }
                    wantsToTurnOn = false
                    onTurnOn()
                }
        }
        .coffeeTip(tip)
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("feed.off.title")
                    .font(.app.subheadline.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                Text(membership == .guest ? "feed.off.message.guest" : "feed.off.message")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)

            FeedOffAction(titleKey: membership == .guest ? "feed.off.action.guest" : "settings.privacy.sharing.row") {
                wantsToTurnOn = true
                isExplaining = false
            }
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: 280, alignment: .leading)
    }
}

/// The first row of the full feed; scrolls away with the posts.
struct FeedOffRow: View {

    let membership: FeedMembership
    let onTurnOn: () -> Void

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            Image(app: .peopleOff)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.app.textSecondary)
                .frame(width: 32)
                .accessibilityHidden(true)
            Text("feed.off.title")
                .font(.app.subheadline.weight(.medium))
                .foregroundStyle(Color.app.textPrimary)
            Spacer(minLength: AppSpacing.sm)
            FeedOffAction(
                titleKey: membership == .guest ? "feed.off.action.guest" : "feed.off.action",
                action: onTurnOn
            )
        }
        .padding(AppSpacing.md)
        .appCard(padding: 0)
    }
}

private struct FeedOffAction: View {
    let titleKey: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(titleKey)
                .font(.app.footnote.weight(.semibold))
                .foregroundStyle(Color.app.textOnBrand)
                .lineLimit(1)
                .padding(.horizontal, AppSpacing.md)
                .padding(.vertical, AppSpacing.sm)
                .background(Capsule().fill(Color.app.brandPrimary))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("feed.off.turnOn")
    }
}
