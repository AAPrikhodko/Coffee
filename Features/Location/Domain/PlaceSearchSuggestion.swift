import Foundation

extension Location {
    /// One row in the as-you-type search list.
    ///
    /// What you see is what `MKLocalSearchCompleter` gives back:
    /// a primary line (POI / business / street name) and a
    /// secondary line (locality / region context). Crucially,
    /// **no coordinates** — completer suggestions are intentionally
    /// cheap, and resolving each one to coordinates would burn API
    /// quota for rows the user never picks. Coordinates land via
    /// `PlaceSearchService.resolve(suggestion:)` once the user
    /// taps a row.
    ///
    /// `id` is generated client-side at construction; completion
    /// rows have no stable backing identifier we can lean on, and
    /// SwiftUI's `Identifiable`-driven `List` needs one anyway.
    public struct PlaceSearchSuggestion: Identifiable, Equatable, Hashable, Sendable {
        public let id: UUID
        /// Primary row text — POI / business / street.
        public let title: String
        /// Secondary row text — locality / region / country.
        /// Free to be empty for top-level matches like
        /// "London" where MapKit returns no second line.
        public let subtitle: String
        /// Opaque payload used by the live completer-backed
        /// service to round-trip the source `MKLocalSearchCompletion`
        /// back into `MKLocalSearch.Request(completion:)` during
        /// `resolve`. Mocks ignore this field. We model it as an
        /// arbitrary string so the protocol stays free of MapKit
        /// types — the live impl encodes whatever it needs.
        public let resolveToken: String

        public init(
            id: UUID = UUID(),
            title: String,
            subtitle: String,
            resolveToken: String = ""
        ) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.resolveToken = resolveToken
        }
    }
}
