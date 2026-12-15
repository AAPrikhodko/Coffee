import SwiftUI

/// Apple Wallet-style numpad sheet for entering the record's price.
///
/// Layout, top to bottom:
/// 1. Big amount display — locale-formatted text driven by
///    `AddRecordNumpadEngine.displayString`.
/// 2. Two capsules under it: currency (pushes `AddRecordCurrencyPicker`)
///    and the "Free" toggle. They sit with the amount they modify, away
///    from the toolbar's "Done", which they used to share a line with.
/// 3. Numpad grid — 1–9, then `.` / `0` / ⌫ on the bottom row.
///
/// The sheet binds to `viewModel.draft.priceAmountText` directly,
/// so each keystroke is reflected on the form the moment it lands —
/// the toolbar's "Done" button is just a polite dismiss-shortcut, not
/// a commit boundary. Swipe-down dismissal preserves the typed value
/// for the same reason (matches Apple Wallet, Health, Fitness).
///
/// The view wraps itself in a `NavigationStack` so the currency
/// picker can be pushed onto an internal stack without leaking into
/// the host's nav state.
struct AddRecordPriceInputSheet: View {

    @Bindable var viewModel: AddRecordViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: AppSpacing.md) {
                Spacer(minLength: 0)
                amountDisplay
                HStack(spacing: AppSpacing.sm) {
                    currencyChip
                    freeToggle
                }
                Spacer(minLength: AppSpacing.sm)
                numpad
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.bottom, AppSpacing.md)
            .background(Color.app.sheetBackground.ignoresSafeArea())
            .navigationTitle("addRecord.section.price")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("addRecord.priceInput.done") { dismiss() }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("addRecord.priceInput.done")
                }
            }
        }
        // C96: default to medium so the numpad doesn't feel like a
        // separate full-screen page (Apple Wallet's "Add Funds" pad
        // sits at the same height). `.large` stays available as the
        // expanded fallback for landscape / smallest-class devices.
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Currency chip

    /// C97.1 polish: only the ISO code stays in the chip. The
    /// currency symbol used to lead the chip but it duplicates the
    /// same glyph shown in `amountDisplay` directly below — reading
    /// "$ USD ⌖ $12.50" felt like a typo on USD/EUR/GBP, and like
    /// "RUB RUB" on RUB where the symbol equals the code. Code-only
    /// is unambiguous in any locale.
    private var currencyChip: some View {
        NavigationLink {
            AddRecordCurrencyPicker(viewModel: viewModel)
        } label: {
            HStack(spacing: AppSpacing.xs) {
                // C100a.2: cross-fade the chip text when auto-detect
                // swaps the currency (RUB → EUR etc). The animation
                // is scoped to the Text alone so the surrounding
                // chip / chevron don't shimmer.
                Text(viewModel.selectedCurrency?.code ?? viewModel.draft.currencyCode)
                    .font(.app.subheadline.weight(.semibold))
                    .contentTransition(.opacity)
                    .animation(.smooth(duration: 0.35), value: viewModel.draft.currencyCode)
                Image(app: .chevronRight)
                    .imageScale(.small)
            }
            .foregroundStyle(Color.app.brandPrimary)
            .padding(.vertical, AppSpacing.sm)
            .padding(.horizontal, AppSpacing.md)
            .background(AppShape.pill.fill(Color.app.surfaceRaised))
            .overlay(AppShape.pill.stroke(Color.app.borderSubtle, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(viewModel.draft.isFree)
        .opacity(viewModel.draft.isFree ? 0.4 : 1)
        .accessibilityIdentifier("addRecord.priceInput.currency")
    }

    // MARK: - Free toggle (C108)

    /// A capsule that fills when on, matching the currency chip next to
    /// it. The numpad and currency stay on screen (disabled) when free,
    /// so the layout doesn't jump and switching back finds the typed
    /// amount where it was.
    private var freeToggle: some View {
        let isFree = viewModel.draft.isFree
        return Button {
            withAnimation(.snappy(duration: 0.2)) { viewModel.setFree(!isFree) }
        } label: {
            HStack(spacing: AppSpacing.xs) {
                Image(systemName: "cup.and.saucer.fill")
                    .imageScale(.small)
                Text("addRecord.price.free")
                    .font(.app.subheadline.weight(.semibold))
            }
            .foregroundStyle(isFree ? Color.app.textOnBrand : Color.app.brandPrimary)
            .padding(.vertical, AppSpacing.sm)
            .padding(.horizontal, AppSpacing.md)
            .background(AppShape.pill.fill(isFree ? Color.app.brandPrimary : Color.app.surfaceRaised))
            .overlay(AppShape.pill.stroke(isFree ? Color.clear : Color.app.borderSubtle, lineWidth: 1))
            .contentShape(AppShape.pill)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isFree)
        .accessibilityAddTraits(isFree ? [.isSelected] : [])
        .accessibilityIdentifier("addRecord.priceInput.free")
    }

    // MARK: - Amount display

    @ViewBuilder
    private var amountDisplay: some View {
        if viewModel.draft.isFree {
            Text("addRecord.price.free")
                .font(.system(size: 52, weight: .light, design: .rounded))
                .foregroundStyle(Color.app.brandPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .transition(.opacity)
                .accessibilityIdentifier("addRecord.priceInput.amount")
        } else {
            paidAmountDisplay
        }
    }

    private var paidAmountDisplay: some View {
        let isPlaceholder = viewModel.draft.priceAmountText.isEmpty
        let displayed = AddRecordNumpadEngine.displayString(
            text: viewModel.draft.priceAmountText,
            locale: .current
        )
        let symbol = viewModel.selectedCurrency?.symbol ?? viewModel.draft.currencyCode
        return HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
            Text(symbol)
                .font(.system(size: 28, weight: .light, design: .rounded))
                .foregroundStyle(isPlaceholder ? Color.app.textTertiary : Color.app.textSecondary)
                .contentTransition(.opacity)
                .animation(.smooth(duration: 0.35), value: viewModel.draft.currencyCode)
            Text(displayed)
                .font(.system(size: 52, weight: .light, design: .rounded))
                .foregroundStyle(isPlaceholder ? Color.app.textTertiary : Color.app.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("addRecord.priceInput.amount")
    }

    // MARK: - Numpad

    private var numpad: some View {
        // Three rows of digits, one row of `.` / `0` / ⌫. We pre-flatten
        // the keys so the grid is straightforward — `LazyVGrid` would
        // be overkill for nine buttons.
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
                separatorKey
                digitKey(0)
                backspaceKey
            }
        }
    }

    private func digitKey(_ digit: Int) -> some View {
        NumpadKey(
            label: .digit(digit),
            isEnabled: !viewModel.draft.isFree,
            action: { append(digit: digit) }
        )
        .accessibilityIdentifier("addRecord.priceInput.digit.\(digit)")
    }

    private var separatorKey: some View {
        let allowed = AddRecordNumpadEngine.fractionDigits(forCurrencyCode: viewModel.draft.currencyCode) > 0
        let separator = Locale.current.decimalSeparator ?? "."
        return NumpadKey(
            label: .text(separator),
            isEnabled: allowed && !viewModel.draft.isFree,
            action: appendSeparator
        )
        .accessibilityIdentifier("addRecord.priceInput.separator")
    }

    private var backspaceKey: some View {
        NumpadKey(
            label: .icon("delete.backward"),
            isEnabled: !viewModel.draft.priceAmountText.isEmpty && !viewModel.draft.isFree,
            action: backspace
        )
        .accessibilityLabel(Text("addRecord.numpad.backspace"))
        .accessibilityIdentifier("addRecord.priceInput.backspace")
    }

    // MARK: - Mutations

    private func append(digit: Int) {
        viewModel.setPriceText(AddRecordNumpadEngine.appending(
            digit: digit,
            to: viewModel.draft.priceAmountText,
            currencyCode: viewModel.draft.currencyCode
        ))
    }

    private func appendSeparator() {
        viewModel.setPriceText(AddRecordNumpadEngine.appendingDecimalSeparator(
            to: viewModel.draft.priceAmountText,
            currencyCode: viewModel.draft.currencyCode
        ))
    }

    private func backspace() {
        viewModel.setPriceText(AddRecordNumpadEngine.backspaced(
            text: viewModel.draft.priceAmountText
        ))
    }
}

// MARK: - NumpadKey

/// One physical key on the numpad. Three label variants cover every
/// button we need without forcing the call-site to choose a font:
///
/// - `.digit(Int)` — large rounded digit.
/// - `.text(String)` — the locale's decimal separator (a real `.` or
///   `,`, depending on the user's locale).
/// - `.icon(String)` — SF Symbol name, used for the backspace key.
///
/// Disabled keys (e.g. `.` for JPY, `⌫` on an empty field) keep their
/// shape but fade out and stop accepting taps.
private struct NumpadKey: View {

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
                .frame(height: 48)
                .foregroundStyle(isEnabled ? Color.app.textPrimary : Color.app.textTertiary)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.app.surfaceRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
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
                .font(.system(size: 24, weight: .regular, design: .rounded))
        case .text(let value):
            Text(value)
                .font(.system(size: 24, weight: .regular, design: .rounded))
        case .icon(let name):
            Image(systemName: name)
                .font(.system(size: 20, weight: .regular))
        }
    }
}

#if DEBUG
#Preview("Numpad — empty USD") {
    let container = ServiceContainer.preview()
    return AddRecordPriceInputSheet(
        viewModel: AddRecordViewModel(
            userID: "preview-user",
            recordRepository: container.recordRepository,
            appCatalogs: container.appCatalogs,
            defaultCurrencyCode: "USD"
        )
    )
}

#Preview("Numpad — JPY (no separator)") {
    let container = ServiceContainer.preview()
    return AddRecordPriceInputSheet(
        viewModel: AddRecordViewModel(
            userID: "preview-user",
            recordRepository: container.recordRepository,
            appCatalogs: container.appCatalogs,
            defaultCurrencyCode: "JPY",
            initialDraft: AddRecordDraft(
                priceAmountText: "1234",
                currencyCode: "JPY"
            )
        )
    )
}

#Preview("Numpad — typed amount") {
    let container = ServiceContainer.preview()
    return AddRecordPriceInputSheet(
        viewModel: AddRecordViewModel(
            userID: "preview-user",
            recordRepository: container.recordRepository,
            appCatalogs: container.appCatalogs,
            defaultCurrencyCode: "EUR",
            initialDraft: AddRecordDraft(
                priceAmountText: "12.50",
                currencyCode: "EUR"
            )
        )
    )
}
#endif
