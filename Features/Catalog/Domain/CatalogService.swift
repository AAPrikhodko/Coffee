import Foundation

/// Source of the static catalogs used across the app.
///
/// Phase 2 ships a single bundled-JSON implementation (`BundledCatalogService`)
/// per the architectural decision in the Phase 2 plan: keep catalogs offline-
/// first, no Firestore mirror until a real product reason emerges. Adding a
/// remote source later means writing a second conforming type and swapping
/// it in `ServiceContainer.live()` — call sites stay untouched.
public protocol CatalogService: Sendable {
    /// Loads, decodes and validates every catalog in one go. Synchronous
    /// because bundled JSON is microseconds to read; async would only
    /// add ceremony.
    func load() throws -> AppCatalogs
}

/// Errors surfaced by `BundledCatalogService` when JSON files cannot be
/// found or decoded. Validation errors come back as
/// `AppCatalogs.ValidationError` and propagate through `load()` unchanged.
public enum CatalogServiceError: Error, Equatable {
    /// The named JSON file was not present in the bundle. Either the file
    /// is missing on disk or it has not been added to the target's
    /// "Copy Bundle Resources" build phase.
    case resourceMissing(fileName: String)
    /// The JSON file exists but cannot be decoded into the expected
    /// shape. The associated value is a short description suitable for
    /// debugging logs.
    case decodingFailed(fileName: String, message: String)
}
