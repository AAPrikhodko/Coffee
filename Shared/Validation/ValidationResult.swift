import Foundation
import SwiftUI

/// Outcome of a validator applied to a single form field.
///
/// `valid` is silent on purpose — the UI distinguishes "not yet touched" from
/// "valid" via its own focus tracking rather than forcing validators to carry
/// an extra state.
public enum ValidationResult: Sendable, Equatable {
    case valid
    case invalid(reason: ValidationReason)

    public var isValid: Bool {
        if case .valid = self { return true }
        return false
    }

    public var reason: ValidationReason? {
        if case .invalid(let reason) = self { return reason }
        return nil
    }
}

/// Canonical reasons a form field can be rejected. Extend carefully — every
/// case must have a matching localization key in `Localizable.xcstrings`.
public enum ValidationReason: Sendable, Equatable {
    case emailEmpty
    case emailMalformed

    case passwordEmpty
    case passwordTooShort(minimum: Int)
    case passwordMissingLetter
    case passwordMissingDigit

    case passwordConfirmationMismatch

    public var messageKey: LocalizedStringKey {
        switch self {
        case .emailEmpty:                    return "validation.email.empty"
        case .emailMalformed:                return "validation.email.malformed"
        case .passwordEmpty:                 return "validation.password.empty"
        case .passwordTooShort:              return "validation.password.tooShort"
        case .passwordMissingLetter:         return "validation.password.missingLetter"
        case .passwordMissingDigit:          return "validation.password.missingDigit"
        case .passwordConfirmationMismatch:  return "validation.password.confirmationMismatch"
        }
    }
}
