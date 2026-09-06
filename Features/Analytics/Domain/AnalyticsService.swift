import Foundation

/// The app's whole surface onto the analytics vendor.
///
/// One method today because C103 only decides *whether* collection runs;
/// event logging arrives in C103c and lands here. Keeping the seam
/// narrow now means the vendor stays swappable and, more usefully, that
/// tests can assert on what we told it without linking Firebase.
public protocol AnalyticsService: Sendable {
    /// Turns collection on or off. Firebase persists this across
    /// launches, but we set it explicitly on every launch anyway so the
    /// running state is always a function of the stored decision rather
    /// than of whatever the SDK remembers.
    func setCollectionEnabled(_ enabled: Bool)
}
