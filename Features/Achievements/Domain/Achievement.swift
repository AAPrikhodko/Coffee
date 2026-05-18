import Foundation

/// Canonical id for every achievement the app ships in v1
/// (C66 — see [coffee.md L13-L21](../../../../coffee.md)). These
/// are the **only** values `Achievement.id` can take; new badges
/// in future phases extend the enum and the catalog in lock-step.
///
/// Raw values are persisted to Firestore in Phase 8 (unlock-event
/// records), so renames are breaking schema changes — only ever
/// extend, never rename / reorder.
public enum AchievementID: String, Hashable, Sendable, Codable, CaseIterable {
    /// Granted on (or very shortly after) profile creation. Drops off
    /// the strip after 30 days — newcomer is a starter badge, not a
    /// forever-tag.
    case newcomer

    /// "Любитель {drink}". One drink type dominated the user's first
    /// 20 records (≥ 70%). `Achievement.parameter` carries the
    /// `drinkTypeID` so UI can render "Cappuccino lover" / "Любитель
    /// капучино" without re-querying the records.
    case drinkLover

    /// Tried ≥ 5 distinct drink types ever. Common starter for an
    /// adventurous user.
    case experimenter

    /// ≥ 60 % of records logged before 11:00 wall-clock (calendar's
    /// hour component), once the user has at least 20 records total.
    case morningPerson

    /// Logged at least one coffee on 10 consecutive calendar days.
    /// Doesn't require the streak to be currently active — once
    /// achieved, the badge stays.
    case streakKeeper

    /// Lifetime spend ≥ USD 60 equivalent (FX-converted via
    /// `FXSnapshot`). USD chosen as a stable cross-currency anchor;
    /// see `AchievementEvaluator` doc-comments for rationale.
    case bigSpender

    /// Logged coffee at ≥ 10 distinct places. Identity by trimmed
    /// lowercase `place.address`, falling back to 4-decimal lat/lon
    /// when address is empty.
    case explorer

    /// Logged coffee in ≥ 3 distinct countries (by `place.countryCode`,
    /// ISO 3166-1 alpha-2, case-insensitive).
    case traveller
}

/// One unlocked badge for the current user (C66 — pure-core baseline,
/// Phase 8 will layer persistence + unlock-event-detection on top).
///
/// `Achievement` is a **value snapshot**: re-evaluating against the
/// same `(records, profile, fxSnapshot)` triple always produces the
/// same set in the same order. Phase 8 will compare successive
/// evaluations to detect first-unlock events for the fullscreen modal,
/// but C66 itself is stateless — perfect for unit testing.
///
/// `unlockedAt`
/// ------------
///
/// The evaluator computes a best-effort unlock date — the date of the
/// record that pushed the rule across its threshold. For Newcomer
/// that's `profile.createdAt`. For multi-record rules (Experimenter,
/// Streak Keeper, Big Spender, Explorer, Traveller) it's the date of
/// the record that introduced the qualifying distinct value / pushed
/// the cumulative sum past threshold. Used by Home v2's identity
/// strip to break tier ties by recency (N1 in the plan).
///
/// Phase 8 will replace this with a Firestore-persisted first-detected
/// timestamp (so the "unlocked X days ago" stays stable across
/// re-evaluations). For C66 the algorithmic date is deterministic and
/// good enough for visual ordering.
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
    public let tier: AchievementTier
    public let unlockedAt: Date
    public let parameter: String?

    public init(
        id: AchievementID,
        tier: AchievementTier,
        unlockedAt: Date,
        parameter: String? = nil
    ) {
        self.id = id
        self.tier = tier
        self.unlockedAt = unlockedAt
        self.parameter = parameter
    }
}
