import Foundation
import Observation

/// C146a: this device's push address and where the server finds it.
///
/// The token is the FCM registration token; it is saved at
/// `users/{uid}/devices/{token}` and the server sends "Want to try"
/// pushes to every token there.
public protocol PushDeviceService: Sendable {
    /// Registers with APNs and returns the FCM token, or `nil` when
    /// none arrives (no network, no APNs on this device).
    func currentToken() async -> String?
    func save(token: String, for userID: String) async throws
    func remove(token: String, for userID: String) async throws
}

/// C146a: whether this person wants the pushes, per account on this
/// device. `nil` — never asked yet.
public protocol PushPreferenceStore: Sendable {
    func wantsCheersPushes(for userID: String) -> Bool?
    func setWantsCheersPushes(_ wants: Bool, for userID: String)
}

/// 2026-12-20: where a tapped push asks to go. The app delegate sets
/// it; Home opens the post and clears it — also on a cold start, when
/// the tap arrives before Home is on screen.
@Observable
@MainActor
public final class PushRouter {
    public static let shared = PushRouter()

    public var pendingPostID: String?

    public init() {}
}
