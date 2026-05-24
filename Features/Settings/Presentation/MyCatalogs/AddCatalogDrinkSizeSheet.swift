import Foundation
import SwiftUI

/// Settings → My Catalogs → Sizes → "+" add sheet (C77 polish v1).
///
/// Standalone numpad-based form for adding a custom drink size
/// from Settings, without touching `AddRecordViewModel`. Visually
/// mirrors `AddCustomDrinkSizeSheet` (C31 reference: Apple Wallet
/// numpad + locale-formatted preview) so the gesture of "type a
/// volume" reads identically across both surfaces.
///
/// Decoupling rationale
/// --------------------
/// `AddCustomDrinkSizeSheet` lives next to `AddRecordViewModel` and
/// pokes its `customDrinkSizeError`, `isMutatingCustomDrinkSizes`,
/// `addCustomDrinkSize` directly. Re-using it here would either:
/// (a) leak `AddRecordViewModel` into Settings — wrong, the user
///     isn't recording anything, and `draft` would carry stale
///     state from a previous AddRecord session, or
/// (b) require a refactor of the AddRecord sheet into a closure-
///     based form, which carries regression risk for the AddRecord
///     happy path.
/// Cheaper to re-implement the 80-line numpad recipe here. Visual
/// reference is `AddCustomDrinkSizeSheet` — keep them in sync if
/// the design language ever changes.
struct AddCatalogDrinkSizeSheet: View {

    @Bindable var viewModel: MyCatalogsViewModel
    /// Called when the sheet finishes interacting. `didCommit == true`
    /// when the form ended in a "you're done" state — either a fresh
    /// add succeeded or a friendly dup-hint was raised. `false` only
    /// for explicit Cancel.
    let onClose: (_ didCommit: Bool) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var volumeText: String = ""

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
            .navigationTitle("settings.myCatalogs.add.drinkSize.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(viewModel.isMutating)
    }

    // MARK: - Volume display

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
            .accessibilityIdentifier("settings.myCatalogs.add.drinkSize.preview")
            .accessibilityValue(Text(preview))
    }

    // MARK: - Hint

    @ViewBuilder
    private var hint: some View {
        switch viewModel.sizeAddHint {
        case .duplicateSystem(let volumeML):
            Text("settings.myCatalogs.add.drinkSize.dupSystem \(formattedVolume(volumeML))")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
        case .duplicateCustom(let volumeML):
            Text("settings.myCatalogs.add.drinkSize.dupCustom \(formattedVolume(volumeML))")
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
                .multilineTextAlignment(.center)
        case .none:
            if !isClientSideValid && !volumeText.isEmpty {
                Text("settings.myCatalogs.add.drinkSize.outOfRange \(UserDrinkSize.minVolumeML) \(UserDrinkSize.maxVolumeML)")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.error)
                    .multilineTextAlignment(.center)
            } else {
                Text("settings.myCatalogs.add.drinkSize.footer")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textTertiary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    // MARK: - Numpad

    private var numpad: some View {
        VStack(spacing: AppSpacing.sm) {
            HStack(spacing: AppSpacing.sm) { digitKey(1); digitKey(2); digitKey(3) }
            HStack(spacing: AppSpacing.sm) { digitKey(4); digitKey(5); digitKey(6) }
            HStack(spacing: AppSpacing.sm) { digitKey(7); digitKey(8); digitKey(9) }
            HStack(spacing: AppSpacing.sm) {
                emptyKey
                digitKey(0)
                backspaceKey
            }
        }
    }

    private func digitKey(_ digit: Int) -> some View {
        AddCatalogDrinkSizeNumpadKey(
            label: .digit(digit),
            isEnabled: canAcceptMoreDigits,
            action: { append(digit: digit) }
        )
        .accessibilityIdentifier("settings.myCatalogs.add.drinkSize.digit.\(digit)")
    }

    private var backspaceKey: some View {
        AddCatalogDrinkSizeNumpadKey(
            label: .icon("delete.backward"),
            isEnabled: !volumeText.isEmpty,
            action: backspace
        )
        .accessibilityLabel(Text("addRecord.numpad.backspace"))
        .accessibilityIdentifier("settings.myCatalogs.add.drinkSize.backspace")
    }

    private var emptyKey: some View {
        AddCatalogDrinkSizeNumpadKey(
            label: .text(" "),
            isEnabled: false,
            action: {}
        )
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - Mutations

    private var canAcceptMoreDigits: Bool { volumeText.count < Self.maxDigits }

    private func append(digit: Int) {
        guard canAcceptMoreDigits else { return }
        if volumeText == "0" {
            volumeText = String(digit)
        } else {
            volumeText.append(String(digit))
        }
        if viewModel.sizeAddHint != nil { viewModel.dismissSizeAddHint() }
    }

    private func backspace() {
        guard !volumeText.isEmpty else { return }
        volumeText.removeLast()
        if viewModel.sizeAddHint != nil { viewModel.dismissSizeAddHint() }
    }

    private var parsedVolume: Int? {
        guard let value = Int(volumeText), value > 0 else { return nil }
        return value
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("common.cancel") {
                viewModel.dismissSizeAddHint()
                onClose(false)
            }
            .disabled(viewModel.isMutating)
        }
        ToolbarItem(placement: .topBarTrailing) {
            if viewModel.isMutating {
                ProgressView()
            } else {
                Button("common.save") { Task { await save() } }
                    .fontWeight(.semibold)
                    .disabled(!isClientSideValid)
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
        let didCommit = await viewModel.addDrinkSize(volumeML: volume)
        guard didCommit else { return }
        onClose(true)
    }

    // MARK: - Volume formatting

    /// Locale-formatted volume preview ("`350 ml`" / "`350 мл`").
    /// Uses the same `MeasurementFormatter` recipe as
    /// `AddCustomDrinkSizeSheet.formattedVolume(_:)` so both
    /// surfaces render identical strings.
    private func formattedVolume(_ ml: Int) -> String {
        Self.formattedVolume(ml)
    }

    private static func formattedVolume(_ ml: Int) -> String {
        let measurement = Measurement<UnitVolume>(value: Double(ml), unit: .milliliters)
        return measurement.formatted(.measurement(width: .abbreviated, usage: .asProvided))
    }
}

// MARK: - Numpad key

/// Local numpad key — visually identical to the private
/// `SizeNumpadKey` in `AddCustomDrinkSizeSheet`. Kept private to
/// this file so each sheet owns its own button geometry without
/// depending on a shared design-system component (which doesn't
/// exist yet — if we add a third numpad somewhere, we promote
/// this to `AppNumpadKey`).
private struct AddCatalogDrinkSizeNumpadKey: View {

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
