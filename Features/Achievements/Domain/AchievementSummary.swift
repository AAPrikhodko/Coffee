import Foundation

/// What Home's "Awards" tile shows (decided 2026-12-15): a 2×2 of
/// badges — up to three most recently listed earned ones, the rest
/// filled with the locked ones closest to unlocking, each with its
/// progress — plus "N of M" and a dot while something earned has not
/// been looked at yet.
///
/// "Earned" follows the strip's C90.b rule: criteria met now, or
/// celebrated on this device at some point.
struct AchievementSummary: Equatable {

    struct Slot: Equatable, Identifiable {
        let id: AchievementID
        let isEarned: Bool
        /// 0…1; 1 for earned slots.
        let fraction: Double
    }

    static let slotCount = 4
    static let earnedSlotLimit = 3

    let earnedIDs: [AchievementID]
    let total: Int
    let slots: [Slot]

    init(progresses: [AchievementProgress], celebratedIDs: Set<String>) {
        func isEarned(_ progress: AchievementProgress) -> Bool {
            progress.isUnlocked || celebratedIDs.contains(progress.id.rawValue)
        }
        let earned = progresses.filter(isEarned)
        earnedIDs = earned.map(\.id)
        total = progresses.count

        let earnedSlots = earned.suffix(Self.earnedSlotLimit).map {
            Slot(id: $0.id, isEarned: true, fraction: 1)
        }
        let lockedSlots = progresses
            .enumerated()
            .filter { !isEarned($0.element) }
            .sorted { lhs, rhs in
                lhs.element.fraction == rhs.element.fraction
                    ? lhs.offset < rhs.offset
                    : lhs.element.fraction > rhs.element.fraction
            }
            .prefix(Self.slotCount - earnedSlots.count)
            .map { Slot(id: $0.element.id, isEarned: false, fraction: $0.element.fraction) }
        slots = earnedSlots + lockedSlots
    }

    var earnedCount: Int { earnedIDs.count }

    /// True while something earned is missing from `seen`.
    func hasNew(seen: Set<String>) -> Bool {
        earnedIDs.contains { !seen.contains($0.rawValue) }
    }

    /// The value to store once the user opens the collection.
    var seenValue: String {
        earnedIDs.map(\.rawValue).sorted().joined(separator: ",")
    }

    static func seenSet(from stored: String?) -> Set<String> {
        guard let stored, !stored.isEmpty else { return [] }
        return Set(stored.split(separator: ",").map(String.init))
    }
}
