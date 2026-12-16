import SwiftUI

/// "Who sees it" on Step 3 of the record form (2026-12-16).
///
/// A pill under the step title, shown only to someone who shares to
/// the community feed. A menu with two plain answers — the feed, or
/// only me — so the choice is about the whole record, not a field.
struct AddRecordFeedChoice: View {

    let sharesToFeed: Bool
    let onChange: (Bool) -> Void

    var body: some View {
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
