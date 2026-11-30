import SwiftUI

/// Trailing counter used in the section headers of My Catalogs list
/// views (drinks · sizes · places). Mirrors `AddRecordPickers`
/// `customSectionCounter` byte-for-byte so the two surfaces read as
/// the same control — same visibility rules, same lock glyph, same
/// brand-colour CTA cue, same a11y copy.
///
/// Visibility rules live in `CustomCatalogCounter` (shared with AddRecord).
///
/// Localised a11y label reuses the AddRecord keys
/// (`addRecord.section.counter` / `.locked`) — we deliberately don't
/// fork them. A user who's heard "1 of 3 custom drinks" in the picker
/// should hear the same string in Settings → My Catalogs.
struct MyCatalogsSectionCounter: View {

    let count: Int
    let limit: Int?
    let offersUpgrade: Bool

    var body: some View {
        if let limit, CustomCatalogCounter.isVisible(count: count, limit: limit, offersUpgrade: offersUpgrade) {
            let isLocked = CustomCatalogCounter.isLocked(count: count, limit: limit, offersUpgrade: offersUpgrade)
            HStack(spacing: AppSpacing.xxs) {
                Text(verbatim: "\(count)/\(limit)")
                    .monospacedDigit()
                if isLocked {
                    Image(systemName: "lock.fill")
                        .imageScale(.small)
                }
            }
            .font(.app.caption2.weight(.medium))
            .foregroundStyle(
                isLocked ? Color.app.brandPrimary : Color.app.textTertiary
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                isLocked
                    ? Text("addRecord.section.counter.locked \(count) \(limit)")
                    : Text("addRecord.section.counter \(count) \(limit)")
            )
        }
    }
}
