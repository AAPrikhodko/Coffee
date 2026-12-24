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

    /// Bundled `placeTypeID` when nothing better is known: no last cup,
    /// or no venue recognised nearby. "cafe", not "other" (2026-12-24).
    public static let defaultPlaceTypeID: String = "cafe"

    /// - Parameters:
    ///   - base: Pre-built draft from the call site. Any field already
    ///     set here is preserved. Empty / nil fields are filled from
    ///     `lastRecord` or the fallback values.
    ///   - lastRecord: User's most-recent record. `nil` on a fresh
    ///     account or when the records stream hasn't emitted yet.
    ///   - fallbackPlaceTypeID: Used when neither `base.placeTypeID` nor
    ///     `lastRecord` carry a value.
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
            // Detecting the place overrides this when it succeeds (C96).
            draft.placeTypeID = lastRecord?.place.placeTypeID ?? fallbackPlaceTypeID
        }
        return draft
    }
}
