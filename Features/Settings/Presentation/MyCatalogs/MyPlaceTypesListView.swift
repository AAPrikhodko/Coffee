import SwiftUI

/// Settings → My Catalogs → Places (Phase 7 / C77).
///
/// Mirror of `MyDrinkTypesListView` for `UserPlaceType`. Same row
/// recipe (emoji + name + edit chevron), same swipe-to-delete with
/// confirmation, same edit sheet (`EditCatalogItemSheet` with
/// `.placeType` kind), same empty state pattern. System catalog
/// place types are not shown — implicit "default item protection"
/// via the data source split.
struct MyPlaceTypesListView: View {

    @Bindable var viewModel: MyCatalogsViewModel

    @State private var editing: UserPlaceType?
    @State private var pendingDelete: UserPlaceType?

    var body: some View {
        Group {
            if viewModel.placeTypes.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .background(Color.app.backgroundSecondary.ignoresSafeArea())
        .navigationTitle("settings.myCatalogs.places.title")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { item in
            EditCatalogItemSheet(
                kind: .placeType(initial: item),
                onSave: { name, emoji in
                    await viewModel.updatePlaceType(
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
                Task { await viewModel.deletePlaceType(id: item.id) }
                pendingDelete = nil
            }
            Button("common.cancel", role: .cancel) { pendingDelete = nil }
        } message: { item in
            Text("settings.myCatalogs.places.delete.message \(item.emoji) \(item.name)")
        }
        .overlay { if viewModel.isMutating { mutatingOverlay } }
    }

    @ViewBuilder
    private var list: some View {
        List {
            Section {
                ForEach(viewModel.placeTypes) { item in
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
                Text("settings.myCatalogs.places.footer")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private func row(for item: UserPlaceType) -> some View {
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

    @ViewBuilder
    private var emptyState: some View {
        EmptyState(
            "settings.myCatalogs.places.empty.title",
            description: "settings.myCatalogs.places.empty.description",
            icon: .map
        )
    }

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
