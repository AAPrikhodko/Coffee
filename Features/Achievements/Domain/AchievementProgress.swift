import Foundation

/// Per-achievement progress snapshot (C82 — Phase 8 v1).
///
/// Where `Achievement` answers "is this badge unlocked, with what
/// optional parameter?", `AchievementProgress` answers "how close is
/// the user to unlocking it?". Built by `AchievementProgressEvaluator`
/// for every catalog id at every recompute tick — the strip's
/// circular ring (C83), the detail sheet's locked-branch progress
/// bar (this checkpoint), and the All Achievements full screen's
/// inline progress (C84) all read this same value type.
///
/// Why a flat `current / target` pair (not a typed enum per
/// achievement)
/// -------------------------------------------------------------
///
/// 1. Every progress UI we have today (linear ProgressView, circular
///    ring) accepts a single `Double` fraction. Wrapping `current`
///    and `target` keeps the divisor explicit ("12 of 20 records",
///    not just "60% there") for the hint copy that surrounds the
///    bar.
/// 2. Different achievements have different "natural progress"
///    representations (record count vs USD spent vs distinct
///    countries). A flat `Int / Int` lets the per-id evaluator pick
///    the most-meaningful representation per badge without forcing
///    every other achievement to satisfy the same shape.
/// 3. The hint-copy resolver (in `AchievementDetailSheet`) inspects
///    `id` to switch on the right `LocalizedStringKey`, with
///    `remaining` interpolated as the count slot. The struct stays
///    pure data; the localised text lives in xcstrings.
public struct AchievementProgress: Equatable, Hashable, Sendable {

    /// The catalog id this progress snapshot is for.
    public let id: AchievementID

    /// How far the user has come, in the units the per-id evaluator
    /// chose (records logged, distinct drinks, USD spent, etc.).
    /// Always `≥ 0`; clamped at `init`.
    public let current: Int

    /// Threshold at which `isUnlocked` flips true. Always `> 0` —
    /// `init` precondition catches accidental zero-target progress
    /// (which would imply an unlock-by-existing achievement, which
    /// we don't have today).
    public let target: Int

    public init(id: AchievementID, current: Int, target: Int) {
        precondition(target > 0, "AchievementProgress requires target > 0")
        self.id = id
        self.current = max(0, current)
        self.target = target
    }

    /// `true` once `current >= target`. Returns the same answer the
    /// evaluator would return from `AchievementEvaluator.evaluate(...)`
    /// for this id — by construction, since both consume the same
    /// records / profile inputs.
    public var isUnlocked: Bool { current >= target }

    /// `target - current`, floored at 0. Used by hint copy
    /// ("Sip in %lld more countries").
    public var remaining: Int { max(target - current, 0) }

    /// Capped 0…1 fraction for `ProgressView(value:)` and
    /// `Circle.trim`. Always finite; `target > 0` is enforced at init.
    public var fraction: Double {
        min(Double(current) / Double(target), 1.0)
    }
}
