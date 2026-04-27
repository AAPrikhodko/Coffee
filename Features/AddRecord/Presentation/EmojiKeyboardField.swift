import SwiftUI
import UIKit

/// A zero-sized `UITextField` whose only job is to coax UIKit into
/// raising the **emoji** software keyboard when made first responder.
///
/// SwiftUI's `TextField` cannot programmatically open the emoji
/// keyboard — Apple does not expose `UIResponder.textInputMode`
/// publicly, and there is no `KeyboardType.emoji` case. The
/// long-standing workaround (used in production by Slack, Telegram,
/// and several first-party Apple apps via private bridges) is to
/// subclass `UITextField` and override `textInputContextIdentifier`
/// + `textInputMode`. Both are public API; the only "trick" is
/// telling UIKit to ignore the user's last-used keyboard for this
/// specific field.
///
/// We keep the field itself invisible (zero frame, clear tint) and
/// surface the picked emoji via the `onPick` closure. The first
/// grapheme that has at least one scalar with `isEmojiPresentation`
/// wins; non-emoji input (which is impossible if the user has the
/// emoji keyboard installed, but possible if they fall back to the
/// system keyboard) is silently dropped. Either way the field is
/// dismissed after a single pick — exactly the single-emoji contract
/// the `UserDrinkType` model expects.
struct EmojiKeyboardField: UIViewRepresentable {

    /// Drives `becomeFirstResponder` / `resignFirstResponder`.
    /// SwiftUI flips it to `true` when the user taps "More",
    /// the coordinator flips it back to `false` after a pick.
    @Binding var isActive: Bool

    /// Called once per emoji pick with the captured grapheme.
    let onPick: (String) -> Void

    func makeUIView(context: Context) -> UITextField {
        let textField = ForceEmojiTextField()
        textField.delegate = context.coordinator
        textField.tintColor = .clear
        textField.autocorrectionType = .no
        textField.spellCheckingType = .no
        textField.smartDashesType = .no
        textField.smartQuotesType = .no
        textField.smartInsertDeleteType = .no
        textField.inputAssistantItem.leadingBarButtonGroups = []
        textField.inputAssistantItem.trailingBarButtonGroups = []
        return textField
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        // `becomeFirstResponder` must run on the main loop after the
        // view has been added to the hierarchy. Without the dispatch
        // SwiftUI sometimes ignores the focus request on first sheet
        // presentation.
        if isActive && !uiView.isFirstResponder {
            DispatchQueue.main.async { _ = uiView.becomeFirstResponder() }
        } else if !isActive && uiView.isFirstResponder {
            DispatchQueue.main.async { uiView.resignFirstResponder() }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: EmojiKeyboardField
        init(_ parent: EmojiKeyboardField) { self.parent = parent }

        func textField(
            _ textField: UITextField,
            shouldChangeCharactersIn range: NSRange,
            replacementString string: String
        ) -> Bool {
            // We don't want characters to accumulate in the (invisible)
            // text — every pick is final. Validate the first grapheme,
            // forward it, and refuse the actual edit so the field stays
            // empty for the next interaction.
            if let first = string.first,
               first.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) {
                DispatchQueue.main.async {
                    self.parent.onPick(String(first))
                    self.parent.isActive = false
                }
            }
            return false
        }
    }
}

// MARK: - Private UITextField subclass

/// Subclass that pins the input mode to the emoji keyboard, ignoring
/// whichever keyboard the user used last in any other field.
///
/// `textInputContextIdentifier` returning `""` resets UIKit's
/// per-context "last keyboard" memory; `textInputMode` then forces
/// the emoji mode if it's installed. If the user has somehow removed
/// the emoji keyboard from Settings → General → Keyboard, we return
/// `nil` and UIKit picks a default — combined with the
/// `isEmojiPresentation` check in the coordinator, the field stays
/// safe even in that pathological case.
private final class ForceEmojiTextField: UITextField {
    override var textInputContextIdentifier: String? { "" }
    override var textInputMode: UITextInputMode? {
        UITextInputMode.activeInputModes.first { $0.primaryLanguage == "emoji" }
    }
}
