import Foundation

/// Stateless password validator used on sign-up forms.
///
/// Firebase itself only enforces a 6-character minimum, but we require
/// 8 characters plus at least one letter and one digit so users are less
/// likely to get locked out of travel accounts they rarely touch.
public enum PasswordValidator {
    public static let minimumLength = 8

    public static func validate(_ raw: String) -> ValidationResult {
        if raw.isEmpty {
            return .invalid(reason: .passwordEmpty)
        }
        if raw.count < minimumLength {
            return .invalid(reason: .passwordTooShort(minimum: minimumLength))
        }
        if raw.rangeOfCharacter(from: .letters) == nil {
            return .invalid(reason: .passwordMissingLetter)
        }
        if raw.rangeOfCharacter(from: .decimalDigits) == nil {
            return .invalid(reason: .passwordMissingDigit)
        }
        return .valid
    }

    /// Coarse strength estimation in the range 0..<4 used to drive the
    /// strength meter on sign-up. Intentionally simple — we do not try to
    /// estimate entropy or dictionary proximity; that is what the backend
    /// does via Identity Toolkit signals.
    public static func strength(_ raw: String) -> PasswordStrength {
        var score = 0
        if raw.count >= minimumLength { score += 1 }
        if raw.count >= 12 { score += 1 }
        if raw.rangeOfCharacter(from: .uppercaseLetters) != nil
            && raw.rangeOfCharacter(from: .lowercaseLetters) != nil { score += 1 }
        if raw.rangeOfCharacter(from: .symbols.union(.punctuationCharacters)) != nil { score += 1 }
        return PasswordStrength(rawValue: min(score, 3)) ?? .weak
    }

    public static func matches(_ password: String, confirmation: String) -> ValidationResult {
        password == confirmation
            ? .valid
            : .invalid(reason: .passwordConfirmationMismatch)
    }
}

public enum PasswordStrength: Int, Sendable, CaseIterable {
    case weak = 0
    case fair = 1
    case good = 2
    case strong = 3
}
