import SwiftUI

/// "Add custom drink" form, presented as a medium-detent sheet from
/// the drink picker's toolbar `+`.
///
/// Two fields:
/// - **Emoji** — single grapheme. The system emoji keyboard is the
///   discovery mechanism; we don't bundle our own picker grid.
/// - **Name** — free text up to `UserDrinkType.maxNameCharacters`.
///
/// The "Add" button stays disabled until both fields look valid on
/// the client. The view model re-validates server-side and surfaces
/// any failure through `customDrinkTypeError` (rendered by the
/// parent picker).
struct AddCustomDrinkTypeSheet: View {

    @Bindable var viewModel: AddRecordViewModel
    /// Called when the sheet finishes interacting. `didSave == true`
    /// when a new drink type was persisted (the parent picker pops
    /// itself in response, so the user sees their pick stamped on
    /// the form).
    let onClose: (_ didSave: Bool) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var emoji: String = ""
    @FocusState private var focusedField: Field?

    private enum Field: Hashable { case emoji, name }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: AppSpacing.md) {
                        Text("addRecord.customDrink.emoji.label")
                            .foregroundStyle(Color.app.textSecondary)
                        Spacer()
                        TextField(
                            "addRecord.customDrink.emoji.placeholder",
                            text: $emoji
                        )
                        .multilineTextAlignment(.trailing)
                        .font(.system(size: 28))
                        .frame(width: 64)
                        .focused($focusedField, equals: .emoji)
                        .onChange(of: emoji) { _, newValue in
                            // Keep only the first grapheme. Lets users
                            // pick from suggestions without the field
                            // accumulating multiple symbols.
                            if let first = newValue.first, newValue.count > 1 {
                                emoji = String(first)
                            }
                        }
                        .accessibilityIdentifier("addRecord.customDrink.emoji")
                    }
                    HStack(spacing: AppSpacing.md) {
                        Text("addRecord.customDrink.name.label")
                            .foregroundStyle(Color.app.textSecondary)
                        Spacer()
                        TextField(
                            "addRecord.customDrink.name.placeholder",
                            text: $name
                        )
                        .multilineTextAlignment(.trailing)
                        .focused($focusedField, equals: .name)
                        .submitLabel(.done)
                        .onSubmit { Task { await save() } }
                        .accessibilityIdentifier("addRecord.customDrink.name")
                    }
                } footer: {
                    if name.count > UserDrinkType.maxNameCharacters {
                        Text("addRecord.customDrink.name.tooLong \(UserDrinkType.maxNameCharacters)")
                            .foregroundStyle(Color.app.error)
                    } else {
                        Text("addRecord.customDrink.footer")
                            .foregroundStyle(Color.app.textTertiary)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.app.background.ignoresSafeArea())
            .navigationTitle("addRecord.customDrink.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .onAppear { focusedField = .emoji }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(viewModel.isMutatingCustomDrinkTypes)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("addRecord.customDrink.cancel") {
                onClose(false)
            }
            .disabled(viewModel.isMutatingCustomDrinkTypes)
            .accessibilityIdentifier("addRecord.customDrink.cancel")
        }
        ToolbarItem(placement: .topBarTrailing) {
            if viewModel.isMutatingCustomDrinkTypes {
                ProgressView()
            } else {
                Button("addRecord.customDrink.save") {
                    Task { await save() }
                }
                .fontWeight(.semibold)
                .disabled(!isClientSideValid)
                .accessibilityIdentifier("addRecord.customDrink.save")
            }
        }
    }

    /// Cheap up-front validation that mirrors `UserDrinkType.validate`.
    /// Server-side validation is the source of truth — this is only
    /// here to gate the toolbar button so the user gets an obvious
    /// affordance for "ready to save" / "still editing".
    private var isClientSideValid: Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEmoji = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty,
              trimmedName.count <= UserDrinkType.maxNameCharacters,
              !trimmedEmoji.isEmpty else { return false }
        return true
    }

    private func save() async {
        guard isClientSideValid else { return }
        let didSave = await viewModel.addCustomDrinkType(name: name, emoji: emoji)
        if didSave { onClose(true) }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Add custom drink — empty") {
    let container = ServiceContainer.preview()
    return AddCustomDrinkTypeSheet(
        viewModel: AddRecordViewModel(
            userID: "preview-user",
            recordRepository: container.recordRepository,
            appCatalogs: container.appCatalogs,
            defaultCurrencyCode: "USD",
            userDrinkTypeRepository: container.userDrinkTypeRepository
        ),
        onClose: { _ in }
    )
}
#endif
