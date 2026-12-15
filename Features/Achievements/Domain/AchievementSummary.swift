import Foundation

/// What Home's one-line achievements row shows (decided 2026-12-15):
/// up to three earned badges, "N of M", a progress bar and a dot while
/// an earned achievement has not been looked at yet.
///
/// "Earned" follows the strip's C90.b rule: criteria met now, or
/// celebrated on this device at some point.
struct AchievementSummary: Equatable {

    static let badgeLimit = 3

    let earnedIDs: [AchievementID]
    let total: Int
    /// Up to three badges: the latest earned in catalog order, or,
    /// with nothing earned, the closest locked ones.
    let badgeIDs: [AchievementID]
    let badgesAreEarned: Bool

    init(progresses: [AchievementProgress], celebratedIDs: Set<String>) {
        let earned = progresses.filter {
            $0.isUnlocked || celebratedIDs.contains($0.id.rawValue)
        }
        earnedIDs = earned.map(\.id)
        total = progresses.count
        if earned.isEmpty {
            badgeIDs = progresses
                .enumerated()
                .sorted { lhs, rhs in
                    lhs.element.fraction == rhs.element.fraction
                        ? lhs.offset < rhs.offset
                        : lhs.element.fraction > rhs.element.fraction
                }
                .prefix(Self.badgeLimit)
                .map(\.element.id)
            badgesAreEarned = false
        } else {
            badgeIDs = Array(earned.suffix(Self.badgeLimit).map(\.id))
            badgesAreEarned = true
        }
    }

    var earnedCount: Int { earnedIDs.count }

    var fraction: Double {
        total == 0 ? 0 : Double(earnedCount) / Double(total)
    }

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
