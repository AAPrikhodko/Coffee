import Foundation

/// Identifies which user-authored entity a Free/Premium gate applies
/// to. Phase 3 ships three:
///
/// - `.drinkType`  → `/users/{uid}/drinkTypes/`  (C32)
/// - `.drinkSize`  → `/users/{uid}/drinkSizes/`  (C33)
/// - `.placeType`  → `/users/{uid}/placeTypes/`  (C34)
///
/// The enum is the single seam between the `EntitlementsService`
/// (which doesn't know about repositories) and the `AddRecordViewModel`
/// (which doesn't know how Free/Premium policy is decided). Adding a
/// fourth Free-gated entity (e.g. a saved-place from the map flow)
/// is one new case here + one new branch in the VM.
public enum CustomEntityKind: String, CaseIterable, Hashable, Sendable {
    case drinkType
    case drinkSize
    case placeType

    /// Hard ceiling for every plan, including Premium. Not a
    /// monetisation lever (custom catalogs are free since 1.0): it
    /// keeps pickers usable and Firestore collections bounded.
    public var protectiveCap: Int {
        switch self {
        case .drinkType: return 30
        case .drinkSize: return 15
        case .placeType: return 15
        }
    }
}
