import Foundation

/// Namespace for Phase 2's geo-primitives (coordinates, places,
/// geocoding). Implemented as a case-less enum following the standard
/// Swift idiom for synthetic namespaces — the type can never be
/// instantiated, it just gives a stable prefix for the nested types
/// declared across the rest of `Features/Location/`.
///
/// ### Why a namespace and not top-level types?
/// During Phase 2 transition the legacy `Model/Place` and
/// `Model/Shared/Coordinates` still exist and are referenced by
/// legacy view-models and views that we delete in commit C21. Defining
/// new top-level `Place` / `Coordinates` would collide with them and
/// break the build. Nesting under `Location` lets the new types ship
/// alongside the legacy ones; once C21 removes legacy code, we can
/// promote the nested types to top-level if we want unprefixed names.
public enum Location {}
