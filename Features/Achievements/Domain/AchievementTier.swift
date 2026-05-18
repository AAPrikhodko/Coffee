import Foundation

/// Rarity / impressiveness ranking for `Achievement` (C66, kickoff for
/// Phase 8).
///
/// Drives **identity-strip ordering** on Home v2 — see N1 in the Home
/// v2 plan: rarer achievements surface to the left of the 5-slot strip
/// (epic → rare → common); within a tier, newer unlocks beat older.
///
/// The integer raw values are the public sort key, not just an
/// internal detail: persistence (Phase 8) will write the raw int into
/// Firestore so the iOS app and any future cross-platform reader agree
/// on ordering. Renaming a case (or shuffling rawValues) is therefore
/// a breaking schema change — extend the enum, don't reorder it.
///
/// Why three tiers (and not more)
/// ------------------------------
///
/// - **Common** — easy starter badges (every user gets a few in week 1).
///   Newcomer / Experimenter / Morning Person live here.
/// - **Rare** — habit-establishing, takes weeks of consistent use.
///   Drink Lover, Streak Keeper, Big Spender.
/// - **Epic** — long-tail discovery (months / years of varied logging).
///   Explorer (10 places), Traveller (3 countries).
///
/// More tiers (legendary, mythic, …) buy nothing for v1 — the
/// identity-strip shows 5 slots; with 8 catalog entries spread across
/// 3 tiers we already get a clean visual hierarchy. Adding new tiers
/// later is one case-append (and one Firestore migration).
public enum AchievementTier: Int, Comparable, Hashable, Sendable, Codable {
    case common = 0
    case rare = 1
    case epic = 2

    /// Higher raw value = more impressive. So `epic > rare > common`.
    public static func < (lhs: AchievementTier, rhs: AchievementTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
