import Foundation

/// Canonical id for every achievement the app ships in v1
/// (C66 — see [coffee.md L13-L21](../../../../coffee.md)). These
/// are the **only** values `Achievement.id` can take; new badges
/// in future phases extend the enum and the catalog in lock-step.
///
/// Raw values are persisted to `UserDefaults` (Phase 8 / C85 unlock
/// detection — `UnlockEventStore`), so renames are breaking schema
/// changes — only ever extend, never rename / reorder.
public enum AchievementID: String, Hashable, Sendable, Codable, CaseIterable, Identifiable {

    /// `Identifiable` conformance (C83) — needed for SwiftUI
    /// `.sheet(item:)` / `.navigationDestination(item:)` bindings
    /// keyed off the catalog id rather than a full `Achievement`
    /// (locked achievements have no `Achievement` value, so the
    /// strip's tap callback can only carry an id).
    public var id: AchievementID { self }

    /// Granted on (or very shortly after) profile creation. Drops off
    /// the strip after 30 days — newcomer is a starter badge, not a
    /// forever-tag.
    case newcomer

    /// "True to taste" (2026-12-20). One drink type logged at least
    /// 50 times, at any point in the history. `Achievement.parameter`
    /// carries that `drinkTypeID`. The raw value stays `drinkLover` so
    /// stored celebrations keep matching.
    case drinkLover

    /// Tried ≥ 5 distinct drink types ever. Common starter for an
    /// adventurous user.
    case experimenter

    /// "Early bird" (2026-12-20): 30 cups logged in the morning,
    /// 05:00 to 10:59. The raw value stays `morningPerson`.
    case morningPerson

    /// "Afternoon cup" (2026-12-20): 30 cups from 13:00 to 17:59.
    case afternoonPerson

    /// "Evening barista" (2026-12-20): 30 cups from 18:00 to 04:59.
    case eveningPerson

    /// Logged at least one coffee on 10 consecutive calendar days.
    /// Doesn't require the streak to be currently active — once
    /// achieved, the badge stays.
    case streakKeeper

    /// Lifetime spend ≥ €1000 equivalent (FX-converted via
    /// `FXSnapshot`); see `AchievementEvaluator.bigSpenderThreshold`.
    case bigSpender

    /// Logged coffee at ≥ 10 distinct places. Identity by trimmed
    /// lowercase `place.address`, falling back to 4-decimal lat/lon
    /// when address is empty.
    case explorer

    /// Logged coffee in ≥ 3 distinct countries (by `place.countryCode`,
    /// ISO 3166-1 alpha-2, case-insensitive).
    case traveller
}

/// One unlocked badge for the current user (C66 pure-core baseline,
/// **simplified in C81** — Phase 8 v1 spec dropped `tier` and
/// `unlockedAt` from the public surface based on user feedback:
///
/// - **Tier (gold/silver/bronze) removed** — users see all badges as
///   equal value rather than sorted by rarity. Tier-based ordering
///   replaced by catalog declaration order (`AchievementCatalog.entries`),
///   so the strip / full screen always renders the same canonical
///   sequence regardless of which subset is unlocked.
/// - **`unlockedAt` removed** — the algorithmic unlock date had no
///   user-facing surface that justified keeping it (the detail sheet
///   no longer shows "Unlocked on …"). First-unlock detection for
///   the celebration modal (Phase 8 / C85) only needs the **set** of
///   known-unlocked ids, not their dates.
///
/// `Achievement` is a **value snapshot**: re-evaluating against the
/// same `(records, profile, fxSnapshot)` triple always produces the
/// same set in the same order. The C85 unlock detector compares the
/// id-set of two successive evaluations to fire the celebration
/// screen for newly-introduced ids; the order of the result drives
/// strip / full-screen rendering.
///
/// `parameter`
/// -----------
///
/// Carries the contextual sub-id for badges that vary by content.
/// Today only `drinkLover` uses it (carries the dominant `drinkTypeID`).
/// Other badges leave it `nil`. Future achievements may attach
/// `placeID`, `countryCode`, etc.
public struct Achievement: Identifiable, Equatable, Hashable, Sendable {

    public let id: AchievementID
    public let parameter: String?

    public init(
        id: AchievementID,
        parameter: String? = nil
    ) {
        self.id = id
        self.parameter = parameter
    }
}
