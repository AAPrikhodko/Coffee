import Foundation

/// The public name shown in the community: first name and the initial
/// of the last name, "Andrei P." (decided 2026-12-14 instead of a
/// nickname). The full last name never leaves the device's private
/// profile. Not unique: avatar, flag and profile tell people apart.
public enum CommunityDisplayName {

    /// Matches `incomingPublicProfileIsWellFormed` in `firestore.rules`.
    public static let maxLength = 60

    /// `nil` when there is no usable first name: the guest placeholder
    /// or an empty one. Such users are asked for a name before sharing.
    public static func make(firstName: String, lastName: String?) -> String? {
        let first = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !first.isEmpty, first != UserProfile.guestPlaceholderName else { return nil }

        let initial = lastName?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .first
            .map { " \(String($0).uppercased())." } ?? ""
        return String(first.prefix(maxLength - initial.count)) + initial
    }

    public static func make(from profile: UserProfile) -> String? {
        make(firstName: profile.firstName, lastName: profile.lastName)
    }
}
