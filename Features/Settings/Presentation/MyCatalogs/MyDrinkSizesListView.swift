import SwiftUI

/// Settings → My Catalogs → Sizes (Phase 7 / C77).
///
/// Lists the user's custom drink sizes with **swipe-to-delete only**.
/// Volume edit is intentionally **not** shipped — changing the
/// volume of a size that's already referenced by records would
/// retroactively mutate the audit data ("the entry was 350 ml but
/// now it's 375 ml"), which is a worse behaviour than asking the
/// user to delete + re-add. This is documented in
/// `MyCatalogsViewModel` and aligns with the existing repo
/// orphan-on-delete contract.
///
/// Empty state: friendly help text. The `+` for adding sizes lives
/// in the AddRecord size picker, not here, mirroring the Drinks list.
struct MyDrinkSizesListView: View {

    @Bindable var viewModel: MyCatalogsViewModel

    @State private var pendingDelete: UserDrinkSize?

    var body: some View {
        Group {
            if viewModel.drinkSizes.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .background(Color.app.backgroundSecondary.ignoresSafeArea())
        .navigationTitle("settings.myCatalogs.sizes.title")
        .navigationBarTitleDisplayMode(.inline)
        .alert(
            "settings.myCatalogs.delete.confirm.title",
            isPresented: deleteConfirmBinding,
            presenting: pendingDelete
        ) { item in
            Button("settings.myCatalogs.delete.confirm.cta", role: .destructive) {
                Task { await viewModel.deleteDrinkSize(id: item.id) }
                pendingDelete = nil
            }
            Button("common.cancel", role: .cancel) { pendingDelete = nil }
        } message: { item in
            Text("settings.myCatalogs.sizes.delete.message \(item.displayName)")
        }
        .overlay { if viewModel.isMutating { mutatingOverlay } }
    }

    // MARK: - List

    @ViewBuilder
    private var list: some View {
        List {
            Section {
                ForEach(viewModel.drinkSizes) { item in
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
                Text("settings.myCatalogs.sizes.footer")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private func row(for item: UserDrinkSize) -> some View {
        // No tap-to-edit affordance — the row body is `.contentShape(Rectangle())`
        // for swipe but not a button. Sizes are display-only here.
        HStack(spacing: AppSpacing.md) {
            Image(systemName: "drop")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 24, alignment: .leading)
                .accessibilityHidden(true)

            Text(item.displayName)
                .font(.app.body.monospacedDigit())
                .foregroundStyle(Color.app.textPrimary)

            Spacer()
        }
        .padding(.vertical, AppSpacing.xs)
        .contentShape(Rectangle())
    }

    // MARK: - Empty state

    @ViewBuilder
    private var emptyState: some View {
        EmptyState(
            "settings.myCatalogs.sizes.empty.title",
            description: "settings.myCatalogs.sizes.empty.description",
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

    private var deleteConfirmBinding: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { newValue in if !newValue { pendingDelete = nil } }
        )
    }
}
