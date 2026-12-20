import SwiftUI

/// "Who sees it" on Step 3 of the record form (2026-12-16).
///
/// A pill under the step title, shown only to someone who shares to
/// the community feed. A menu with two plain answers — the feed, or
/// only me — so the choice is about the whole record, not a field.
struct AddRecordFeedChoice: View {

    let sharesToFeed: Bool
    /// 2026-12-20: drunk over a day before saving, so the feed is not
    /// an option: "Only me" with no menu, and ⓘ says why.
    var isBackdated: Bool = false
    let onChange: (Bool) -> Void

    @State private var showsBackdatedInfo = false

    var body: some View {
        if isBackdated {
            backdatedPill
        } else {
            menu
        }
    }

    private var backdatedPill: some View {
        HStack(spacing: AppSpacing.xs) {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: "lock.fill")
                    .font(.app.caption1.weight(.semibold))
                Text("addRecord.feed.private")
                    .font(.app.footnote.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.app.textSecondary)
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.xs + AppSpacing.xxs)
            .background(Capsule().fill(Color.app.surfaceRaised))
            .accessibilityElement(children: .combine)

            Button {
                showsBackdatedInfo = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.app.body)
                    .foregroundStyle(Color.app.textTertiary)
                    .frame(minWidth: 32, minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("addRecord.feed.backdated.info"))
            .popover(isPresented: $showsBackdatedInfo) {
                Text("addRecord.feed.backdated.info")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 260, alignment: .leading)
                    .padding(AppSpacing.lg)
                    .presentationCompactAdaptation(.popover)
            }
        }
        // Keeps the pill centred under the title, ⓘ to its right.
        .padding(.leading, 32 + AppSpacing.xs)
        .accessibilityIdentifier("addRecord.feed.backdated")
    }

    private var menu: some View {
        Menu {
            Picker(selection: Binding(get: { sharesToFeed }, set: onChange)) {
                Label("addRecord.feed.shared", systemImage: "person.2.fill").tag(true)
                Label("addRecord.feed.private", systemImage: "lock.fill").tag(false)
            } label: {
                Text("addRecord.feed.menu.title")
            }
            .pickerStyle(.inline)
        } label: {
            // 2026-12-16: both answers are laid out, one shown, so the
            // pill keeps one width and does not jump when it changes.
            ZStack {
                labelRow(shares: true).opacity(sharesToFeed ? 1 : 0)
                labelRow(shares: false).opacity(sharesToFeed ? 0 : 1)
            }
            .padding(.horizontal, AppSpacing.md)
            .padding(.vertical, AppSpacing.xs + AppSpacing.xxs)
            .background(
                Capsule().fill(sharesToFeed ? Color.app.brandPrimary.opacity(0.14) : Color.app.surfaceRaised)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: sharesToFeed)
        .accessibilityLabel(Text("addRecord.feed.menu.title"))
        .accessibilityValue(Text(sharesToFeed ? "addRecord.feed.shared" : "addRecord.feed.private"))
        .accessibilityIdentifier("addRecord.feed.choice")
        .transaction { $0.animation = nil }
    }

    private func labelRow(shares: Bool) -> some View {
        HStack(spacing: AppSpacing.xs) {
            Image(systemName: shares ? "person.2.fill" : "lock.fill")
                .font(.app.caption1.weight(.semibold))
            Text(shares ? "addRecord.feed.shared" : "addRecord.feed.private")
                .font(.app.footnote.weight(.semibold))
                .lineLimit(1)
            Image(systemName: "chevron.up.chevron.down")
                .font(.app.caption2.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
        }
        .foregroundStyle(shares ? Color.app.brandPrimary : Color.app.textSecondary)
        .accessibilityHidden(shares != sharesToFeed)
    }
}
