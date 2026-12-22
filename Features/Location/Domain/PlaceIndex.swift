import Foundation

/// The one rule for "the same place" across a person's records (C153).
/// Awards, Home and "In common with you" all ask it.
///
/// A key made from a single record can't do this: records saved before
/// C134 have no `mapItemID`, so the same café would split into an old
/// and a new one. The index looks at all records together:
///
/// 1. Same `mapItemID` is the same place, whatever language the name
///    and address are in. Different ids are different places, even at
///    one address (two cafés in a mall).
/// 2. A named record without an id joins a place with the same name at
///    the same address or within `sameNameRadius`.
/// 3. A record without a name joins the only place at its address. With
///    several there is no telling which one, so it stays a map point.
/// 4. No address either: coordinates rounded to ~11 m.
public struct PlaceIndex: Sendable {

    /// Covers a pin dropped by hand next to the café.
    static let sameNameRadius: Double = 100

    private struct Group {
        let id: String
        let mapItemID: String?
        var addresses: Set<String>
        let coordinates: Location.Coordinates
    }

    private var idByRecord: [UUID: String] = [:]
    private var mapItemIDByRecord: [UUID: String] = [:]

    public init(records: [Record]) {
        // A fixed order, so the same records always group the same way.
        let sorted = records.sorted {
            $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date
        }
        var groups: [Group] = []
        var byMapItemID: [String: Int] = [:]
        var byName: [String: [Int]] = [:]
        var byAddress: [String: Set<Int>] = [:]

        func add(_ record: Record, to index: Int) {
            let address = Self.normalized(record.place.address)
            if !address.isEmpty {
                groups[index].addresses.insert(address)
                byAddress[address, default: []].insert(index)
            }
            idByRecord[record.id] = groups[index].id
            mapItemIDByRecord[record.id] = groups[index].mapItemID
        }

        func addGroup(_ record: Record, id: String, mapItemID: String? = nil) -> Int {
            groups.append(Group(
                id: id,
                mapItemID: mapItemID,
                addresses: [],
                coordinates: record.place.coordinates
            ))
            return groups.count - 1
        }

        for record in sorted {
            guard let mapItemID = record.place.mapItemID else { continue }
            let index = byMapItemID[mapItemID] ?? addGroup(record, id: "map|\(mapItemID)", mapItemID: mapItemID)
            byMapItemID[mapItemID] = index
            // Every spelling counts: the name follows the app language.
            let name = Self.normalized(record.place.name)
            if !name.isEmpty, byName[name]?.contains(index) != true {
                byName[name, default: []].append(index)
            }
            add(record, to: index)
        }

        for record in sorted where record.place.mapItemID == nil {
            let name = Self.normalized(record.place.name)
            guard !name.isEmpty else { continue }
            let address = Self.normalized(record.place.address)
            let candidates = (byName[name] ?? []).map { index in
                (
                    index: index,
                    sameAddress: !address.isEmpty && groups[index].addresses.contains(address),
                    distance: groups[index].coordinates.distance(to: record.place.coordinates)
                )
            }
            let match = candidates
                .filter { $0.sameAddress || $0.distance <= Self.sameNameRadius }
                .min {
                    $0.sameAddress == $1.sameAddress ? $0.distance < $1.distance : $0.sameAddress
                }
            if let match {
                add(record, to: match.index)
            } else {
                let index = addGroup(record, id: "named|\(record.id.uuidString)")
                byName[name, default: []].append(index)
                add(record, to: index)
            }
        }

        // Taken before the loop: only places from the steps above count.
        let namedByAddress = byAddress
        for record in sorted where record.place.mapItemID == nil && Self.normalized(record.place.name).isEmpty {
            let address = Self.normalized(record.place.address)
            if let only = namedByAddress[address], only.count == 1, let index = only.first {
                add(record, to: index)
            } else if !address.isEmpty {
                idByRecord[record.id] = "address|\(address)"
            } else {
                idByRecord[record.id] = String(
                    format: "point|%.4f,%.4f",
                    record.place.coordinates.latitude,
                    record.place.coordinates.longitude
                )
            }
        }
    }

    /// Meaningful only inside this index, never stored.
    public func placeID(forRecordID id: UUID) -> String? {
        idByRecord[id]
    }

    /// The Apple Maps id of the record's place, also for an older record
    /// of a café that a newer one identified.
    public func mapItemID(forRecordID id: UUID) -> String? {
        mapItemIDByRecord[id]
    }

    public var placeCount: Int {
        Set(idByRecord.values).count
    }

    /// Trims, folds case and accents ("Café" and "cafe").
    private static func normalized(_ text: String?) -> String {
        (text ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
