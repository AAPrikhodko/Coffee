import SwiftUI

/// "Add custom size" form, presented from the size picker's toolbar
/// `+`. Reuses the visual language of `AddRecordPriceInputSheet`
/// (Apple Wallet numpad) so the gesture of "type a number" is
/// consistent across the AddRecord flow.
///
/// Layout, top to bottom:
/// 1. Big locale-formatted preview ("`350 ml`") that updates
///    keystroke-by-keystroke.
/// 2. Inline hint area: validation message, dedup hint, or a calm
///    instruction.
/// 3. Numpad — digits + backspace, no decimal separator (volumes
///    are integer ml in the canonical model).
///
/// Smart dedup
/// -----------
///
/// On `Save`, the ViewModel checks whether the entered volume
/// already exists in the bundled catalog or in the user's custom
/// sizes. In either case it auto-selects the existing size and
/// surfaces a dedup hint via `customDrinkSizeError`. The sheet
/// reads that hint **before** dismissing — if it's `duplicate*`,
/// we close immediately (the form is now valid with the existing
/// size). Validation/network errors keep the sheet open with an
/// inline message.
struct AddCustomDrinkSizeSheet: View {

    @Bindable var viewModel: AddRecordViewModel
    /// Called when the sheet finishes interacting. `didSave == true`
    /// when the form ended up with a valid selection — whether a
    /// new size was created or an existing one was reused.
    let onClose: (_ didSave: Bool) -> Void

    @Environment(\.dismiss) private var dismiss

    /// Live numeric input. Stored as `String` so the numpad can
    /// distinguish "" (placeholder) from "0" without a tagged enum.
    @State private var volumeText: String = ""

    /// Hard cap on the input length. `maxVolumeML` is 2000, so 4
    /// digits is enough; we still cap explicitly so the display
    /// can't overflow on rapid taps before the validator catches
    /// the value.
    private static let maxDigits: Int = 4

    var body: some View {
        NavigationStack {
            VStack(spacing: AppSpacing.lg) {
                Spacer(minLength: AppSpacing.md)
                volumeDisplay
                hint
                    .frame(maxWidth: .infinity, alignment: .center)
                Spacer(minLength: AppSpacing.md)
                numpad
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.bottom, AppSpacing.lg)
            .background(Color.app.background.ignoresSafeArea())
            .navigationTitle("addRecord.customSize.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(viewModel.isMutatingCustomDrinkSizes)
    }

    // MARK: - Volume display

    /// Locale-formatted preview ("`350 ml`" / "`350 мл`"). Falls
    /// back to a placeholder string when the user hasn't typed yet
    /// so the layout doesn't jump on the first digit.
    private var volumeDisplay: some View {
        let isPlaceholder = parsedVolume == nil
        let preview: String = {
            if let volume = parsedVolume {
                return Self.formattedVolume(volume)
            }
            return Self.formattedVolume(0)
        }()
        return Text(preview)
            .font(.system(size: 64, weight: .light, design: .rounded))
            .foregroundStyle(isPlaceholder ? Color.app.textTertiary : Color.app.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityIdentifier("addRecord.customSize.preview")
            .accessibilityValue(Text(preview))
    }

    @ViewBuilder
    private var hint: some View {
        if let error = viewModel.customDrinkSizeError, !error.isDuplicate {
            Text(hintMessage(error))
                .font(.app.footnote)
                .foregroundStyle(Color.app.error)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("addRecord.customSize.hint")
        } else if !volumeText.isEmpty, !isClientSideValid {
            Text("addRecord.customSize.error.volumeOutOfRange \(UserDrinkSize.minVolumeML) \(UserDrinkSize.maxVolumeML)")
                .font(.app.footnote)
                .foregroundStyle(Color.app.error)
                .multilineTextAlignment(.center)
        } else {
            Text("addRecord.customSize.footer")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textTertiary)
                .multilineTextAlignment(.center)
        }
    }

    private func hintMessage(_ error: AddCustomDrinkSizeError) -> LocalizedStringKey {
        switch error {
        case .volumeOutOfRange(let min, let max):
            return "addRecord.customSize.error.volumeOutOfRange \(min) \(max)"
        case .permissionDenied:
            return "addRecord.customSize.error.permissionDenied"
        case .offline:
            return "addRecord.customSize.error.offline"
        case .underlying, .duplicateSystem, .duplicateCustom:
            return "addRecord.customSize.error.underlying"
        }
    }

    // MARK: - Numpad

    private var numpad: some View {
        VStack(spacing: AppSpacing.sm) {
            HStack(spacing: AppSpacing.sm) {
                digitKey(1); digitKey(2); digitKey(3)
            }
            HStack(spacing: AppSpacing.sm) {
                digitKey(4); digitKey(5); digitKey(6)
            }
            HStack(spacing: AppSpacing.sm) {
                digitKey(7); digitKey(8); digitKey(9)
            }
            HStack(spacing: AppSpacing.sm) {
                emptyKey
                digitKey(0)
                backspaceKey
            }
        }
    }

    private func digitKey(_ digit: Int) -> some View {
        SizeNumpadKey(
            label: .digit(digit),
            isEnabled: canAcceptMoreDigits,
            action: { append(digit: digit) }
        )
        .accessibilityIdentifier("addRecord.customSize.digit.\(digit)")
    }

    private var backspaceKey: some View {
        SizeNumpadKey(
            label: .icon("delete.backward"),
            isEnabled: !volumeText.isEmpty,
            action: backspace
        )
        .accessibilityLabel(Text("addRecord.numpad.backspace"))
        .accessibilityIdentifier("addRecord.customSize.backspace")
    }

    /// Visual placeholder so the bottom row stays a 3×3 grid. We
    /// could use `Color.clear`, but a disabled `SizeNumpadKey`
    /// keeps the geometry consistent with the price-input sheet.
    private var emptyKey: some View {
        SizeNumpadKey(
            label: .text(" "),
            isEnabled: false,
            action: {}
        )
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - Mutations

    private var canAcceptMoreDigits: Bool {
        volumeText.count < Self.maxDigits
    }

    private func append(digit: Int) {
        guard canAcceptMoreDigits else { return }
        // Drop a leading zero so the user can't end up with "0123".
        if volumeText == "0" {
            volumeText = String(digit)
        } else {
            volumeText.append(String(digit))
        }
        // Clear stale errors as soon as the user edits — prevents
        // the previous "out of range" hint from sticking after the
        // input becomes valid again.
        if viewModel.customDrinkSizeError != nil {
            viewModel.dismissCustomDrinkSizeError()
        }
    }

    private func backspace() {
        guard !volumeText.isEmpty else { return }
        volumeText.removeLast()
        if viewModel.customDrinkSizeError != nil {
            viewModel.dismissCustomDrinkSizeError()
        }
    }

    private var parsedVolume: Int? {
        guard let value = Int(volumeText), value > 0 else { return nil }
        return value
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("addRecord.customSize.cancel") {
                viewModel.dismissCustomDrinkSizeError()
                onClose(false)
            }
            .disabled(viewModel.isMutatingCustomDrinkSizes)
            .accessibilityIdentifier("addRecord.customSize.cancel")
        }
        ToolbarItem(placement: .topBarTrailing) {
            if viewModel.isMutatingCustomDrinkSizes {
                ProgressView()
            } else {
                Button("addRecord.customSize.save") {
                    Task { await save() }
                }
                .fontWeight(.semibold)
                .disabled(!isClientSideValid)
                .accessibilityIdentifier("addRecord.customSize.save")
            }
        }
    }

    private var isClientSideValid: Bool {
        guard let volume = parsedVolume else { return false }
        if case .success = UserDrinkSize.validate(volumeML: volume) {
            return true
        }
        return false
    }

    private func save() async {
        guard let volume = parsedVolume else { return }
        let didSelect = await viewModel.addCustomDrinkSize(volumeML: volume)
        guard didSelect else { return }
        // Either a fresh add or a dedup hit — the form has a valid
        // selection, so close. The picker reads `customDrinkSizeError`
        // *after* close to decide whether to flash a toast/inline
        // hint; for v1 we just close silently on dedup, since the
        // user already sees the volume they typed selected on the
        // form.
        onClose(true)
    }

    // MARK: - Helpers

    /// Locale-aware abbreviated volume string. Static so the
    /// preview can format on every keystroke without rebuilding a
    /// formatter.
    private static func formattedVolume(_ ml: Int) -> String {
        let measurement = Measurement<UnitVolume>(
            value: Double(ml),
            unit: .milliliters
        )
        return measurement.formatted(.measurement(width: .abbreviated, usage: .asProvided))
    }
}

// MARK: - SizeNumpadKey

/// Local copy of the numpad key visual used in
/// `AddRecordPriceInputSheet`. Kept private so each sheet owns its
/// own button geometry and the price sheet's enums stay narrow.
private struct SizeNumpadKey: View {

    enum Label {
        case digit(Int)
        case text(String)
        case icon(String)
    }

    let label: Label
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            content
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .foregroundStyle(isEnabled ? Color.app.textPrimary : Color.app.textTertiary)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.app.surfaceRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.app.borderSubtle, lineWidth: 0.5)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }

    @ViewBuilder
    private var content: some View {
        switch label {
        case .digit(let value):
            Text(String(value))
                .font(.system(size: 28, weight: .regular, design: .rounded))
        case .text(let value):
            Text(value)
                .font(.system(size: 28, weight: .regular, design: .rounded))
        case .icon(let name):
            Image(systemName: name)
                .font(.system(size: 22, weight: .regular))
        }
    }
}

#if DEBUG
#Preview("Add custom size — empty") {
    let container = ServiceContainer.preview()
    return AddCustomDrinkSizeSheet(
        viewModel: AddRecordViewModel(
            userID: "preview-user",
            recordRepository: container.recordRepository,
            appCatalogs: container.appCatalogs,
            defaultCurrencyCode: "USD",
            userDrinkTypeRepository: container.userDrinkTypeRepository,
            userDrinkSizeRepository: container.userDrinkSizeRepository
        ),
        onClose: { _ in }
    )
}
#endif
