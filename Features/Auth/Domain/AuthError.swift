import Foundation
import SwiftUI

/// Canonical authentication failures surfaced to the UI.
///
/// Every `AuthService` implementation (Firebase, mock, future SSO) must map
/// its native errors into this enum so view models and views stay provider
/// agnostic. The UI renders `messageKey` via `LocalizedStringKey` for i18n.
public enum AuthError: Error, Sendable, Equatable {
    case invalidEmail
    case weakPassword
    case wrongPassword
    case userNotFound
    case emailAlreadyInUse
    case accountDisabled
    case tooManyRequests
    case networkUnavailable
    case userCancelled
    case providerNotConfigured
    case requiresRecentLogin
    case missingCredential
    case accountExistsWithDifferentCredential
    case invalidVerificationCode
    case unknown(String)

    /// Key into `Localizable.xcstrings` used by SwiftUI views.
    public var messageKey: LocalizedStringKey { LocalizedStringKey(messageKeyString) }

    /// Same key as `messageKey`, as a plain `String`.
    ///
    /// `LocalizedStringKey` is opaque — it can be rendered but not read
    /// back — so anything that needs to *reason* about the key rather than
    /// display it (tests, and `GuestUpgradeErrorCopy`, which substitutes
    /// link-specific wording for a handful of cases) has to go through the
    /// string form.
    public var messageKeyString: String {
        switch self {
        case .invalidEmail:                         return "auth.error.invalidEmail"
        case .weakPassword:                         return "auth.error.weakPassword"
        case .wrongPassword:                        return "auth.error.wrongPassword"
        case .userNotFound:                         return "auth.error.userNotFound"
        case .emailAlreadyInUse:                    return "auth.error.emailAlreadyInUse"
        case .accountDisabled:                      return "auth.error.accountDisabled"
        case .tooManyRequests:                      return "auth.error.tooManyRequests"
        case .networkUnavailable:                   return "auth.error.networkUnavailable"
        case .userCancelled:                        return "auth.error.userCancelled"
        case .providerNotConfigured:                return "auth.error.providerNotConfigured"
        case .requiresRecentLogin:                  return "auth.error.requiresRecentLogin"
        case .missingCredential:                    return "auth.error.missingCredential"
        case .accountExistsWithDifferentCredential: return "auth.error.accountExistsWithDifferentCredential"
        case .invalidVerificationCode:              return "auth.error.invalidVerificationCode"
        case .unknown:                              return "auth.error.unknown"
        }
    }

    /// Stable string for analytics / Crashlytics breadcrumbs. Does not leak
    /// user PII — only the error category.
    public var analyticsCode: String {
        switch self {
        case .invalidEmail:                         return "invalid_email"
        case .weakPassword:                         return "weak_password"
        case .wrongPassword:                        return "wrong_password"
        case .userNotFound:                         return "user_not_found"
        case .emailAlreadyInUse:                    return "email_already_in_use"
        case .accountDisabled:                      return "account_disabled"
        case .tooManyRequests:                      return "too_many_requests"
        case .networkUnavailable:                   return "network_unavailable"
        case .userCancelled:                        return "user_cancelled"
        case .providerNotConfigured:                return "provider_not_configured"
        case .requiresRecentLogin:                  return "requires_recent_login"
        case .missingCredential:                    return "missing_credential"
        case .accountExistsWithDifferentCredential: return "account_exists_with_different_credential"
        case .invalidVerificationCode:              return "invalid_verification_code"
        case .unknown:                              return "unknown"
        }
    }

    /// `true` for transient failures that we can retry without user input.
    public var isRetryable: Bool {
        switch self {
        case .networkUnavailable, .tooManyRequests, .unknown: return true
        default: return false
        }
    }
}
