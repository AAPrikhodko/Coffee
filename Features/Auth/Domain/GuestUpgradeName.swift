import Foundation

/// Decides what happens to the profile name once a guest account has been
/// linked to a real identity provider.
///
/// A guest never sees the setup wizard, so `AppRouter` auto-seeds their
/// profile with `UserProfile.guestPlaceholderName`. Left alone, someone who
/// signs up with Apple after a hundred saved cups keeps being greeted as
/// "Guest" on Home and in the account hero until they happen to open the
/// identity fields and notice.
///
/// Apple and Google hand a display name over with the credential, so in
/// those cases the right move is to write it through silently — asking
/// someone to retype a name we already have is friction for its own sake.
/// Email linking gives us only an address, and deriving `andrei.p1987` into
/// a human name is the kind of cleverness that is wrong often enough to be
/// insulting, so there we ask instead of guess.
public enum GuestUpgradeName {

    public enum Outcome: Equatable, Sendable {
        /// Provider supplied a name and the profile still holds the
        /// placeholder — persist it without interrupting the user.
        case adopt(firstName: String, lastName: String?)
        /// Nothing to adopt and the profile is still nameless. Worth a
        /// gentle nudge, not a blocking form.
        case ask
        /// The user already named themselves. Never overwrite that, even
        /// if the provider disagrees.
        case keep
    }

    /// The profile to persist after a link, or `nil` when nothing should
    /// change.
    ///
    /// Shared by both upgrade surfaces — the section in `AccountView` and
    /// the prompt sheet (C102b) — so a Google name lands the same way
    /// whichever one the user came through. Kept pure and returning a value
    /// rather than writing through a service so the decision stays testable
    /// without a profile-service double.
    public static func adopted(
        profile: UserProfile,
        linkedUser: AuthUser,
        now: Date = Date()
    ) -> UserProfile? {
        guard case let .adopt(firstName, lastName) = resolve(
            profile: profile,
            linkedUser: linkedUser
        ) else { return nil }

        return UserProfile(
            userID: profile.userID,
            firstName: firstName,
            lastName: lastName,
            countryCode: profile.countryCode,
            baseCurrencyCode: profile.baseCurrencyCode,
            avatarURL: linkedUser.photoURL ?? profile.avatarURL,
            privacyAcceptedAt: profile.privacyAcceptedAt,
            createdAt: profile.createdAt,
            updatedAt: now
        )
    }

    public static func resolve(
        profile: UserProfile,
        linkedUser: AuthUser
    ) -> Outcome {
        guard isPlaceholder(profile) else { return .keep }
        guard let name = split(linkedUser.displayName) else { return .ask }
        return .adopt(firstName: name.first, lastName: name.last)
    }

    /// A profile counts as unnamed when the last name is absent and the
    /// first name is either empty or the literal placeholder. The
    /// case-insensitive compare covers a guest who typed "guest" themselves
    /// — adopting a provider name over that loses nothing.
    static func isPlaceholder(_ profile: UserProfile) -> Bool {
        let first = profile.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let last = (profile.lastName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard last.isEmpty else { return false }
        return first.isEmpty
            || first.caseInsensitiveCompare(UserProfile.guestPlaceholderName) == .orderedSame
    }

    /// Splits a provider display name on the first space, matching
    /// `RootView.seededDraft(for:)` so a user who links sees the same
    /// first/last split they would have got signing up normally.
    static func split(_ displayName: String?) -> (first: String, last: String?)? {
        guard
            let trimmed = displayName?.trimmingCharacters(in: .whitespacesAndNewlines),
            !trimmed.isEmpty
        else { return nil }

        let parts = trimmed.split(separator: " ", maxSplits: 1).map(String.init)
        guard let first = parts.first else { return nil }
        let last = parts.count > 1
            ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
        return (first, last.isEmpty ? nil : last)
    }
}
