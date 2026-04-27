import Foundation

/// A drink size the user has created on top of the bundled catalog.
///
/// Lives at `/users/{uid}/drinkSizes/{id}` (D1 of the Phase 3 kickoff).
/// Records reference it by `drinkSizeID: String` — same contract as
/// system drink sizes — so the rest of the schema stays untouched.
/// User ids use UUID strings, which never collide with the camelCase
/// ids of `CatalogDrinkSize` (`ml100`, `ml150`, …).
///
/// Shape rationale
/// ---------------
///
/// We deliberately keep the model to a single user-controlled field:
/// `volumeML`. The bundled catalog already proves the design — sizes
/// are pure volume buckets, and the display name is computed on
/// demand via `MeasurementFormatter` so iOS handles plurals and unit
/// symbols (`100 ml` / `100 мл`) per locale.
///
/// Free-form labels were considered and rejected for v1: most users
/// would leave them blank, the field would just clutter the form,
/// and "My travel mug" doubles as a translation hazard for a global
/// release. If demand surfaces later we can layer it on without a
/// migration — a `nil` decode falls back to the volume.
public struct UserDrinkSize: Equatable, Hashable, Identifiable, Sendable {

    /// Stable identifier. UUID so it never collides with the
    /// camelCase ids of the bundled `CatalogDrinkSize`.
    public let id: UUID

    /// Volume in millilitres. Canonical unit — display layers convert
    /// to oz/ml on render via `MeasurementFormatter`.
    public let volumeML: Int

    /// Wall-clock instant the user added this size. Drives
    /// recency-first ordering in the picker.
    public let createdAt: Date

    public init(id: UUID, volumeML: Int, createdAt: Date) {
        self.id = id
        self.volumeML = volumeML
        self.createdAt = createdAt
    }
}

// MARK: - Validation

extension UserDrinkSize {

    /// Hard lower bound. 1 ml is silly in practice, but the cleanest
    /// invariant ("any positive volume") and lets niche cases through
    /// (a 5 ml syrup shot, a 25 ml ristretto, …) without a bespoke
    /// allowlist.
    public static let minVolumeML: Int = 1

    /// Hard upper bound. 2000 ml = 2 L, well past the largest
    /// real-world serving (Starbucks Trenta = 916 ml). Enforced
    /// client- and server-side so a runaway numpad input can never
    /// poison the picker.
    public static let maxVolumeML: Int = 2_000

    public enum ValidationError: Error, Equatable, Sendable {
        case volumeOutOfRange(min: Int, max: Int)
    }

    /// Cleans up user input before persisting. Volumes outside
    /// `[minVolumeML, maxVolumeML]` are rejected; everything else
    /// is accepted as-is.
    public static func validate(
        volumeML: Int
    ) -> Result<Int, ValidationError> {
        guard volumeML >= minVolumeML, volumeML <= maxVolumeML else {
            return .failure(.volumeOutOfRange(min: minVolumeML, max: maxVolumeML))
        }
        return .success(volumeML)
    }
}

// MARK: - Display

extension UserDrinkSize {

    /// Locale-aware display name like `350 ml` (en) or `350 мл` (ru).
    /// Mirrors `CatalogDrinkSize.displayName` byte-for-byte so the
    /// picker can render system and custom rows side-by-side without
    /// a discontinuity in formatting.
    public var displayName: String {
        let measurement = Measurement<UnitVolume>(
            value: Double(volumeML),
            unit: .milliliters
        )
        return measurement.formatted(.measurement(width: .abbreviated, usage: .asProvided))
    }
}
