import Foundation
import Observation

/// Loads one member's public profile for the profile screen (C143).
@Observable
@MainActor
public final class PublicProfileModel {

    public enum State: Equatable {
        case loading
        case loaded(CommunityProfile)
        /// The member left the community (or never joined).
        case missing
        case failed
    }

    public let userID: String
    public let isMine: Bool
    public private(set) var state: State = .loading

    private let load: @Sendable (String) async throws -> CommunityProfile?

    public init(
        userID: String,
        isMine: Bool,
        load: @escaping @Sendable (String) async throws -> CommunityProfile?
    ) {
        self.userID = userID
        self.isMine = isMine
        self.load = load
    }

    public func reload() async {
        do {
            if let profile = try await load(userID) {
                state = .loaded(profile)
            } else {
                state = .missing
            }
        } catch {
            if case .loaded = state { return }
            state = .failed
        }
    }
}
