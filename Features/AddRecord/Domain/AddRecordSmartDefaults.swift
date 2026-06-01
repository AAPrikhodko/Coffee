import Foundation

/// Seeds an `AddRecordDraft` from the user's most-recent record so the
/// form opens pre-filled on the same drink, size and place type the user
/// picked last time.
///
/// Mirrors Apple's "remember last choice" idiom (Calendar event default
/// duration, Reminders default time, Mail compose signature). Light
/// memory pattern — *not* statistical favourites: we don't try to
/// guess "your usual", we just continue where the user left off.
///
/// Caller-provided fields on `base` always win — Calendar's "Add for
/// this day" and GeoMap's prefill flows pre-set specific values
/// (`date`, `currencyCode`) that must take precedence over the
/// last-record memory.
public enum AddRecordSmartDefaults {

    /// Catch-all bundled `placeTypeID` used when neither the caller-
    /// provided draft nor the user's last record carries a category.
    /// Mirrors the `"other"` entry in `place_types.json` — kept here
    /// as a constant so production callsites don't sprinkle string
    /// literals through the codebase.
    public static let defaultPlaceTypeID: String = "other"

    /// - Parameters:
    ///   - base: Pre-built draft from the call site. Any field already
    ///     set here is preserved. Empty / nil fields are filled from
    ///     `lastRecord` or the fallback values.
    ///   - lastRecord: User's most-recent record. `nil` on a fresh
    ///     account or when the records stream hasn't emitted yet.
    ///   - fallbackPlaceTypeID: Bundled catalog id used when neither
    ///     `base.placeTypeID` nor `lastRecord` carry a value. Production
    ///     callers pass the well-known `"other"` id (see
    ///     `place_types.json` — it's the catch-all entry that already
    ///     exists for backwards compatibility).
    public static func seeded(
        base: AddRecordDraft,
        lastRecord: Record?,
        fallbackPlaceTypeID: String
    ) -> AddRecordDraft {
        var draft = base
        if (draft.drinkTypeID ?? "").isEmpty {
            draft.drinkTypeID = lastRecord?.drinkTypeID
        }
        if (draft.drinkSizeID ?? "").isEmpty {
            draft.drinkSizeID = lastRecord?.drinkSizeID
        }
        if (draft.placeTypeID ?? "").isEmpty {
            // C96 will override this auto-derived value when reverse-
            // geocoding succeeds and exposes a useful POI category.
            // Until then we fall back on memory → catch-all.
            draft.placeTypeID = lastRecord?.place.placeTypeID ?? fallbackPlaceTypeID
        }
        return draft
    }
}
