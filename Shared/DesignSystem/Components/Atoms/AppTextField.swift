//
//  AppTextField.swift
//  Coffee — Design System • Atoms
//
//  Single-line text input with label, helper, error, and optional leading
//  or trailing icon. Focus and error states pulse the border instead of
//  changing its thickness to avoid jitter.
//

import SwiftUI

public struct AppTextField: View {

    public enum Kind {
        case plain
        case email
        case password
        /// Sign-up password field. Reports `.newPassword` content type so iOS
        /// suggests a strong password from Keychain instead of presenting the
        /// "fill from saved password" half-sheet, which is both visually empty
        /// and irrelevant during account creation. C87 polish (#13).
        case newPassword
        case numeric
        case decimal

        var keyboardType: UIKeyboardType {
            switch self {
            case .plain:                       return .default
            case .email:                       return .emailAddress
            case .password, .newPassword:      return .default
            case .numeric:                     return .numberPad
            case .decimal:                     return .decimalPad
            }
        }

        var contentType: UITextContentType? {
            switch self {
            case .email:        return .emailAddress
            case .password:     return .password
            case .newPassword:  return .newPassword
            default:            return nil
            }
        }

        var autocapitalization: TextInputAutocapitalization {
            switch self {
            case .email, .password, .newPassword: return .never
            default:                              return .sentences
            }
        }

        var isSecure: Bool {
            switch self {
            case .password, .newPassword: return true
            default:                      return false
            }
        }

        var disablesAutocorrect: Bool {
            switch self {
            case .email, .password, .newPassword: return true
            default:                              return false
            }
        }
    }

    // MARK: Input

    private let labelKey: LocalizedStringKey?
    private let placeholderKey: LocalizedStringKey
    @Binding private var text: String
    private let kind: Kind
    private let helperKey: LocalizedStringKey?
    private let errorKey: LocalizedStringKey?
    private let leadingIcon: AppIcon?
    private let trailingIcon: AppIcon?
    private let onTrailingTap: (() -> Void)?
    private let submitLabel: SubmitLabel
    private let onSubmit: (() -> Void)?

    @FocusState private var isFocused: Bool
    @State private var isRevealed: Bool = false

    public init(
        label: LocalizedStringKey? = nil,
        placeholder: LocalizedStringKey,
        text: Binding<String>,
        kind: Kind = .plain,
        helper: LocalizedStringKey? = nil,
        error: LocalizedStringKey? = nil,
        leadingIcon: AppIcon? = nil,
        trailingIcon: AppIcon? = nil,
        onTrailingTap: (() -> Void)? = nil,
        submitLabel: SubmitLabel = .next,
        onSubmit: (() -> Void)? = nil
    ) {
        self.labelKey = label
        self.placeholderKey = placeholder
        self._text = text
        self.kind = kind
        self.helperKey = helper
        self.errorKey = error
        self.leadingIcon = leadingIcon
        self.trailingIcon = trailingIcon
        self.onTrailingTap = onTrailingTap
        self.submitLabel = submitLabel
        self.onSubmit = onSubmit
    }

    // MARK: View

    public var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            if let labelKey {
                Text(labelKey)
                    .font(.app.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.app.textPrimary)
            }

            HStack(spacing: AppSpacing.sm) {
                if let leadingIcon {
                    Image(app: leadingIcon)
                        .foregroundStyle(Color.app.textTertiary)
                }

                Group {
                    if kind.isSecure && !isRevealed {
                        SecureField(placeholderKey, text: $text)
                    } else {
                        TextField(placeholderKey, text: $text)
                    }
                }
                .font(.app.body)
                .foregroundStyle(Color.app.textPrimary)
                .keyboardType(kind.keyboardType)
                .textContentType(kind.contentType)
                .textInputAutocapitalization(kind.autocapitalization)
                .autocorrectionDisabled(kind.disablesAutocorrect)
                .submitLabel(submitLabel)
                .focused($isFocused)
                .onSubmit { onSubmit?() }

                if kind.isSecure {
                    revealButton
                } else if let trailingIcon {
                    Button {
                        onTrailingTap?()
                    } label: {
                        Image(app: trailingIcon)
                            .foregroundStyle(Color.app.textTertiary)
                    }
                    .buttonStyle(.plain)
                    .disabled(onTrailingTap == nil)
                }
            }
            .padding(.vertical, AppSpacing.md)
            .padding(.horizontal, AppSpacing.md)
            .frame(minHeight: 48)
            .background(AppShape.md.fill(Color.app.surfaceRaised))
            .overlay(AppShape.md.stroke(borderColor, lineWidth: borderWidth))
            .animation(.easeOut(duration: 0.15), value: isFocused)
            .animation(.easeOut(duration: 0.15), value: errorKey != nil)

            if let errorKey {
                Label {
                    Text(errorKey)
                        .font(.app.footnote)
                } icon: {
                    Image(app: .warning)
                        .imageScale(.small)
                }
                .foregroundStyle(Color.app.error)
            } else if let helperKey {
                Text(helperKey)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textTertiary)
            }
        }
    }

    /// Swapping SecureField ↔ TextField replaces the focused view, so
    /// focus is handed back explicitly or the keyboard would drop.
    private var revealButton: some View {
        Button {
            let wasFocused = isFocused
            isRevealed.toggle()
            if wasFocused { isFocused = true }
        } label: {
            Image(app: isRevealed ? .conceal : .reveal)
                .foregroundStyle(Color.app.textTertiary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -AppSpacing.md)
        .padding(.trailing, -AppSpacing.sm)
        .accessibilityLabel(isRevealed ? "textField.password.hide" : "textField.password.show")
    }

    private var borderColor: Color {
        if errorKey != nil { return Color.app.error }
        if isFocused       { return Color.app.brandPrimary }
        return Color.app.borderSubtle
    }

    private var borderWidth: CGFloat {
        (isFocused || errorKey != nil) ? 1.5 : 1
    }
}
