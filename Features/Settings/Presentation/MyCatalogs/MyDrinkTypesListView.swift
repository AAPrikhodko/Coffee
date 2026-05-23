import SwiftUI

/// Settings → My Catalogs → Drinks (Phase 7 / C77).
///
/// Lists the user's custom drink types with swipe-to-delete and a
/// trailing "Edit" button on each row that raises
/// `EditCatalogItemSheet`. System (bundled) catalog drinks are
/// **not** shown — they're shipped with the app and have no UI for
/// rename / delete by design (that's the "default item protection"
/// referenced in the phase-plan, satisfied implicitly via the data
/// source split — we read from `UserDrinkTypeRepository`, not from
/// `AppCatalogs`).
///
/// Empty state: friendly help text with a hint that points users
/// at the `+` toolbar in the AddRecord drink picker. We don't
/// surface an "Add" button here on purpose — Settings is for
/// managing existing items; creation belongs in AddRecord where
/// the new drink is committed against a real record.
///
/// Delete confirmation alert tells the user that records still
/// referencing the drink will render as "Unknown drink" — this is
/// what `Choice.resolve(...)` does for orphan ids today, no schema
/// change. We don't ask if they want to re-stamp the records:
/// that would mutate audit data on records they didn't open.
struct MyDrinkTypesListView: View {

    @Bindable var viewModel: MyCatalogsViewModel

    @State private var editing: UserDrinkType?
    @State private var pendingDelete: UserDrinkType?

    var body: some View {
        Group {
            if viewModel.drinkTypes.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .background(Color.app.backgroundSecondary.ignoresSafeArea())
        .navigationTitle("settings.myCatalogs.drinks.title")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { item in
            EditCatalogItemSheet(
                kind: .drinkType(initial: item),
                onSave: { name, emoji in
                    await viewModel.updateDrinkType(
                        id: item.id,
                        newName: name,
                        newEmoji: emoji
                    )
                }
            )
        }
        .alert(
            "settings.myCatalogs.delete.confirm.title",
            isPresented: deleteConfirmBinding,
            presenting: pendingDelete
        ) { item in
            Button("settings.myCatalogs.delete.confirm.cta", role: .destructive) {
                Task { await viewModel.deleteDrinkType(id: item.id) }
                pendingDelete = nil
            }
            Button("common.cancel", role: .cancel) { pendingDelete = nil }
        } message: { item in
            Text("settings.myCatalogs.drinks.delete.message \(item.emoji) \(item.name)")
        }
        .overlay { if viewModel.isMutating { mutatingOverlay } }
    }

    // MARK: - List

    @ViewBuilder
    private var list: some View {
        List {
            Section {
                ForEach(viewModel.drinkTypes) { item in
                    row(for: item)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                pendingDelete = item
                            } label: {
                                Label("common.delete", systemImage: "trash")
                            }
                        }
                }
            } footer: {
                // Apple-style footer hint — explains where to ADD
                // items so users don't search for a `+` toolbar
                // we deliberately didn't ship.
                Text("settings.myCatalogs.drinks.footer")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private func row(for item: UserDrinkType) -> some View {
        Button { editing = item } label: {
            HStack(spacing: AppSpacing.md) {
                Text(item.emoji)
                    .font(.system(size: 28))
                    .frame(width: 36, height: 36)

                Text(item.name)
                    .font(.app.body)
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: AppSpacing.sm)

                Image(systemName: "pencil")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.app.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, AppSpacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Empty state

    @ViewBuilder
    private var emptyState: some View {
        EmptyState(
            "settings.myCatalogs.drinks.empty.title",
            description: "settings.myCatalogs.drinks.empty.description",
            icon: .coffee
        )
    }

    // MARK: - Mutating overlay

    @ViewBuilder
    private var mutatingOverlay: some View {
        Color.app.background.opacity(0.6)
            .ignoresSafeArea()
            .overlay {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(Color.app.brandPrimary)
                    .scaleEffect(1.2)
            }
    }

    // MARK: - Helpers

    private var deleteConfirmBinding: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { newValue in if !newValue { pendingDelete = nil } }
        )
    }
}
