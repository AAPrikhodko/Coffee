import SwiftUI

/// Pure-core picker for the silent-toast copy variant. Eight short
/// strings (Phase 8.5 / C98) — half are independent of the cup
/// counter ("Sip logged."), half embed it as a `%lld` placeholder
/// ("Cup #137 in the books."). Rotating between them keeps "Saved"
/// from feeling like a generic system alert after the user's tenth
/// save in a session.
///
/// Why a pure helper, not a state-driven random choice
/// ---------------------------------------------------
///
/// Two reasons:
///
/// 1. **Predictability.** The user perceives "the app is rotating
///    its phrasing" rather than "the app is choosing randomly".
///    Random can feel arbitrary; rotation feels intentional.
/// 2. **Testability.** Pure `pickCopy(rotationIndex:)` returns a
///    deterministic value, so the rotation contract ("8 saves =
///    8 distinct strings") is provable in a unit test instead of
///    statistical.
///
/// Caller is responsible for incrementing the rotation index — the
/// catalog is stateless. `SaveMilestoneStore.nextToastRotationIndex`
/// owns the persisted counter.
public enum SaveToastCopyCatalog {

    /// Number of distinct copy variants in the rotation. Used by
    /// the catalog itself for modulo-folding and by tests to assert
    /// "rotation cycle = N".
    public static let variantCount: Int = 8

    /// Picks the localised copy key for the given rotation index.
    /// Wraps modulo internally — any non-negative index is safe.
    /// Callers pass the value returned by
    /// `SaveMilestoneStore.nextToastRotationIndex`.
    ///
    /// The returned `LocalizedStringKey` must be paired with the
    /// supplied `cupCount` argument when the variant embeds
    /// `%lld`. See `containsCupCount` for the handful of variants
    /// that do — view-layer is expected to use
    /// `Text(copy.key, tableName: nil)` with format-arguments where
    /// `containsCupCount == true`, and a plain `Text(copy.key)`
    /// otherwise.
    ///
    /// We return both the key AND a flag for cup-count substitution
    /// so the view-layer can branch without re-parsing the key
    /// string at render time.
    public static func pickCopy(rotationIndex: Int) -> SaveToastCopy {
        let safeIndex = ((rotationIndex % variantCount) + variantCount) % variantCount
        return Self.allVariants[safeIndex]
    }

    /// Hand-ordered roster of copy variants. Order is the rotation
    /// order — hand-ordered (not alphabetised) so adjacent saves
    /// vary in *style* (cup-count → free copy → cup-count → free
    /// copy → …) rather than clustering all "+1 cup" variants
    /// together.
    static let allVariants: [SaveToastCopy] = [
        SaveToastCopy(key: "save.toast.copy.0", containsCupCount: false),
        SaveToastCopy(key: "save.toast.copy.1", containsCupCount: true),
        SaveToastCopy(key: "save.toast.copy.2", containsCupCount: false),
        SaveToastCopy(key: "save.toast.copy.3", containsCupCount: true),
        SaveToastCopy(key: "save.toast.copy.4", containsCupCount: false),
        SaveToastCopy(key: "save.toast.copy.5", containsCupCount: true),
        SaveToastCopy(key: "save.toast.copy.6", containsCupCount: false),
        SaveToastCopy(key: "save.toast.copy.7", containsCupCount: true),
    ]
}

/// One entry in the toast copy rotation. `key` is the
/// `Localizable.xcstrings` lookup; `containsCupCount` flags whether
/// the localised string embeds a `%lld` placeholder.
public struct SaveToastCopy: Equatable, Sendable, Hashable {
    public let key: String
    public let containsCupCount: Bool

    /// Convenience for SwiftUI `Text(_:)` usage. Always returns the
    /// raw key as a `LocalizedStringKey`; cup-count substitution is
    /// applied by the caller through `Text(_:tableName:)` overloads
    /// that accept format arguments.
    public var localizedStringKey: LocalizedStringKey {
        LocalizedStringKey(key)
    }
}
