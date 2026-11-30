import SwiftUI

/// Footer copy shown once a custom catalog hits its protective cap.
/// Shared by the AddRecord pickers and Settings → My Catalogs.
enum CustomCatalogCapCopy {
    static func key(for kind: CustomEntityKind, limit: Int) -> LocalizedStringKey {
        switch kind {
        case .drinkType: return "catalog.cap.reached.drinkType \(limit)"
        case .drinkSize: return "catalog.cap.reached.drinkSize \(limit)"
        case .placeType: return "catalog.cap.reached.placeType \(limit)"
        }
    }
}
