import SwiftUI

/// Trailing counter used in the section headers of My Catalogs list
/// views (drinks · sizes · places). Mirrors `AddRecordPickers`
/// `customSectionCounter` byte-for-byte so the two surfaces read as
/// the same control — same visibility rules, same lock glyph, same
/// brand-colour CTA cue, same a11y copy.
///
/// Visibility rules (kept intentionally identical to AddRecord):
/// - **Hidden when `limit == nil`** — Premium is unlimited; counter
///   would be redundant noise.
/// - **Hidden when `count == 0`** — `0/3` reads as "you've used 0
///   out of 3", which is a quota message we'd rather not ship before
///   the user has even tried the feature.
/// - Visible from `1/3` upward; at `count >= limit` we add a small
///   `lock.fill` glyph and switch to `brandPrimary` so the counter
///   reads as a CTA rather than a passive metric.
///
/// Localised a11y label reuses the AddRecord keys
/// (`addRecord.section.counter` / `.locked`) — we deliberately don't
/// fork them. A user who's heard "1 of 3 custom drinks" in the picker
/// should hear the same string in Settings → My Catalogs.
struct MyCatalogsSectionCounter: View {

    let count: Int
    let limit: Int?

    var body: some View {
        if let limit, count >= 1 {
            HStack(spacing: AppSpacing.xxs) {
                Text(verbatim: "\(count)/\(limit)")
                    .monospacedDigit()
                if count >= limit {
                    Image(systemName: "lock.fill")
                        .imageScale(.small)
                }
            }
            .font(.app.caption2.weight(.medium))
            .foregroundStyle(
                count >= limit ? Color.app.brandPrimary : Color.app.textTertiary
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                count >= limit
                    ? Text("addRecord.section.counter.locked \(count) \(limit)")
                    : Text("addRecord.section.counter \(count) \(limit)")
            )
        }
    }
}
