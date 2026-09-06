import Foundation

/// Chooses the wording for a failed guest upgrade.
///
/// `AuthError.messageKeyString` is written for the sign-in screens, where
/// "this email is already registered" is a helpful nudge towards the sign-in
/// tab. During an upgrade the same failure means something materially
/// different and much more alarming: the guest is holding unsaved records,
/// and the account they were trying to create already belongs to someone —
/// possibly to their own older session. Telling them to "sign in instead"
/// without mentioning that their current records would not come along is
/// how you turn a support email into a one-star review.
///
/// Only the cases whose meaning actually shifts are overridden; everything
/// else falls through to the shared copy so translators maintain one string.
public enum GuestUpgradeErrorCopy {

    public static func messageKey(for error: AuthError) -> String {
        switch error {
        case .emailAlreadyInUse, .accountExistsWithDifferentCredential:
            // Merging two accounts means re-parenting every Firestore
            // document under a different uid. Until that exists we are
            // honest about the limitation instead of implying it works.
            return "account.link.error.alreadyTaken"
        case .requiresRecentLogin:
            // Firebase asks for a fresh sign-in before sensitive changes.
            // A guest has no credential to re-enter, so the generic
            // "sign out and back in" instruction would be a dead end.
            return "account.link.error.staleSession"
        default:
            return error.messageKeyString
        }
    }
}
