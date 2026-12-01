import Foundation
import Observation

/// A record's merged city, ready to show.
public struct CityLabel: Hashable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Device-language city names shared by every tab (C132).
///
/// One instance per signed-in session, handed to the view models that
/// show cities. They ask it to `localize` the cities of their latest
/// `CityIndex` and read `name(for:)` when rendering; the `@Observable`
/// dictionary re-renders them as translations land. Until then, and
/// whenever the geocoder has nothing better, the stored spelling shows.
@MainActor
@Observable
public final class CityNameDirectory {

    /// City id → localised name.
    public private(set) var names: [String: String] = [:]

    @ObservationIgnored private let localizer: (any CityNameLocalizing)?
    @ObservationIgnored private var requested: Set<String> = []
    @ObservationIgnored private var queue: [(id: String, anchor: Location.Coordinates)] = []
    @ObservationIgnored private var worker: Task<Void, Never>?

    public init(localizer: (any CityNameLocalizing)?) {
        self.localizer = localizer
    }

    public func name(for city: GeoMapCity) -> String {
        name(forCityID: city.id, fallback: city.name)
    }

    public func name(forCityID id: String, fallback: String) -> String {
        names[id] ?? fallback
    }

    public func label(forRecordID recordID: UUID, in index: CityIndex) -> CityLabel? {
        guard let id = index.cityID(forRecordID: recordID), let city = index.city(id: id) else { return nil }
        return CityLabel(id: id, name: name(for: city))
    }

    /// Queues one lookup per city not asked for yet. Lookups run one at a
    /// time; the localizer caches answers on disk and backs off when
    /// rate-limited, so a city the geocoder skipped is retried the next
    /// time an index arrives.
    public func localize(_ index: CityIndex) {
        guard localizer != nil else { return }
        for city in index.cities where !requested.contains(city.id) {
            guard let anchor = index.anchor(forCityID: city.id) else { continue }
            requested.insert(city.id)
            queue.append((city.id, anchor))
        }
        startWorkerIfNeeded()
    }

    private func startWorkerIfNeeded() {
        guard worker == nil, !queue.isEmpty, let localizer else { return }
        worker = Task { [weak self] in
            while let self, !self.queue.isEmpty {
                let next = self.queue.removeFirst()
                if let name = await localizer.name(forCityID: next.id, at: next.anchor) {
                    if self.names[next.id] != name { self.names[next.id] = name }
                } else {
                    self.requested.remove(next.id)
                }
            }
            self?.worker = nil
        }
    }
}
