import Foundation

/// Visibility rules for the "n/N" counter in the "My …" section headers
/// (AddRecord pickers and Settings → My Catalogs).
///
/// - With an upgrade on offer (Free) the counter shows from the first
///   custom item and turns into a lock at the cap: it is the upsell cue.
/// - Without one (1.0 launch, Premium) the cap is a protective ceiling,
///   so the counter appears only in the last `revealWindow` slots and
///   never shows a lock.
public enum CustomCatalogCounter {

    public static let revealWindow: Int = 5

    public static func isVisible(count: Int, limit: Int?, offersUpgrade: Bool) -> Bool {
        guard let limit, count >= 1 else { return false }
        return offersUpgrade || count >= limit - revealWindow
    }

    public static func isLocked(count: Int, limit: Int?, offersUpgrade: Bool) -> Bool {
        guard let limit else { return false }
        return offersUpgrade && count >= limit
    }

    /// The protective cap is reached: `+` is disabled and a footer
    /// explains why. Never true while an upgrade is on offer, because
    /// then `+` routes to the paywall instead.
    public static func isAtProtectiveCap(count: Int, limit: Int?, offersUpgrade: Bool) -> Bool {
        guard let limit, !offersUpgrade else { return false }
        return count >= limit
    }
}
