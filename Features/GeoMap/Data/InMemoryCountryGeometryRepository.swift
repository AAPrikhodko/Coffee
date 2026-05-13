import Foundation

/// In-memory `CountryGeometryRepository` for SwiftUI previews and
/// unit tests that don't want to load the bundled Natural Earth
/// JSON. Defaults to an empty array (Countries view degrades to its
/// "no polygons" state — exactly what previews want, since they
/// don't run on a device with the resource bundle wired correctly
/// in every preview-only target).
///
/// Tests can pre-load fixtures by passing a hand-crafted array to
/// `init(geometries:)` to drive scenarios like "single visited
/// country" without touching disk.
public final class InMemoryCountryGeometryRepository: CountryGeometryRepository {

    private let geometries: [CountryGeometry]
    private let throwsOnLoad: CountryGeometryError?

    public init(
        geometries: [CountryGeometry] = [],
        throwsOnLoad: CountryGeometryError? = nil
    ) {
        self.geometries = geometries
        self.throwsOnLoad = throwsOnLoad
    }

    public func loadAll() async throws -> [CountryGeometry] {
        if let throwsOnLoad {
            throw throwsOnLoad
        }
        return geometries
    }
}
