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

/// Geocoded city names in the UI language, shared by every tab (C132).
///
/// View models hand it each `CityIndex` they build; it geocodes one
/// point per spelling group and publishes `names` (group key → name).
/// The names feed back into `CityIndex.build(localizedNames:)`, which
/// merges spellings the geocoder calls the same city and shows its
/// name. Subscribers registered with `onChange` rebuild then.
@MainActor
@Observable
public final class CityNameDirectory {

    /// Spelling-group key → geocoded name.
    public private(set) var names: [String: String] = [:]

    @ObservationIgnored private let localizer: (any CityNameLocalizing)?
    @ObservationIgnored private var requested: Set<String> = []
    @ObservationIgnored private var queue: [CityIndex.NameGroup] = []
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var subscribers: [@MainActor () -> Void] = []

    /// Names land in batches of this size, so a cold cache doesn't
    /// rebuild every tab once per city.
    static let publishBatchSize = 5

    public init(localizer: (any CityNameLocalizing)?) {
        self.localizer = localizer
    }

    /// Called after `names` changes. Handlers capture their owner weakly.
    public func onChange(_ handler: @escaping @MainActor () -> Void) {
        subscribers.append(handler)
    }

    /// Queues one lookup per spelling group not asked for yet. Lookups
    /// run one at a time; the localizer caches answers on disk and backs
    /// off when rate-limited, so a group the geocoder skipped is retried
    /// the next time an index arrives.
    public func localize(_ index: CityIndex) {
        guard localizer != nil else { return }
        for group in index.nameGroups where !requested.contains(group.key) {
            requested.insert(group.key)
            queue.append(group)
        }
        startWorkerIfNeeded()
    }

    private func startWorkerIfNeeded() {
        guard worker == nil, !queue.isEmpty, let localizer else { return }
        worker = Task { [weak self] in
            var pending: [String: String] = [:]
            while let self, !self.queue.isEmpty {
                let next = self.queue.removeFirst()
                if let name = await localizer.name(forCityID: next.key, at: next.anchor) {
                    if self.names[next.key] != name { pending[next.key] = name }
                } else {
                    self.requested.remove(next.key)
                }
                if pending.count >= Self.publishBatchSize || self.queue.isEmpty {
                    self.publish(pending)
                    pending = [:]
                }
            }
            self?.worker = nil
        }
    }

    private func publish(_ batch: [String: String]) {
        guard !batch.isEmpty else { return }
        names.merge(batch) { _, new in new }
        for handler in subscribers { handler() }
    }
}
