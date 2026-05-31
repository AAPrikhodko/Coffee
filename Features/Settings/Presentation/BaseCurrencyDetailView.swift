import SwiftUI

/// Settings → Preferences → Base currency drill-down (C76).
///
/// Mirrors the body of `CurrencyPickerSheet` (popular section + full
/// ISO 4217 list, searchable) but as a **push** destination instead of
/// a modal sheet — Apple Settings.app drill-down convention, mirrors
/// `AppearanceDetailView` (C75).
///
/// On select:
///   1. Build a fresh `UserProfile` with the new `baseCurrencyCode`.
///      All other identity / region / metadata fields are preserved
///      verbatim (see `EditProfileSheet.save()` for the same recipe —
///      `createdAt` is also pinned server-side by
///      `FirestoreUserProfileService.saveProfile`).
///   2. Light haptic — Apple Settings.app commit-on-tap idiom.
///   3. Async `userProfileService.saveProfile(updated)`. The parent
///      (`AppRouter.profileStream`) emits the new profile → the whole
///      view tree re-renders → Settings row trailing value updates.
///   4. Auto-pop the nav stack (Apple Settings → Apple ID → Country
///      pattern: select → bounce back to parent automatically).
///
/// Re-tapping the active currency is a no-op (no haptic, no save) —
/// matches the "silent acknowledgement" feel of Theme picker (C75).
///
/// Errors
/// ------
///
/// On `saveProfile` failure (network drop, permission flip) we **do
/// not** auto-pop — the row stays selectable so the user can retry.
/// A lightweight inline error (`ProgressView` overlay → `Alert`) is
/// shown via the same pattern as `EditProfileSheet.SaveErrorAlert`.
/// Repeating the tap drives a fresh save attempt; a system-level
/// network bump is enough to clear most transient failures.
///
/// We do not implement an offline-queue for v1 — Firestore SDK
/// already buffers writes locally and replays on reconnect, so a
/// "stale" baseCurrency on a flaky link self-heals when the user
/// next opens the app online.
struct BaseCurrencyDetailView: View {

    let profile: UserProfile
    let userProfileService: any UserProfileService

    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""
    @State private var pendingCode: String?
    @State private var saveError: SaveErrorAlert?

    var body: some View {
        List {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                Section {
                    ForEach(CurrencyCatalog.popular) { currency in
                        row(for: currency)
                    }
                } header: {
                    Text("profile.currency.popularSection")
                }

                Section {
                    ForEach(CurrencyCatalog.all) { currency in
                        row(for: currency)
                    }
                } header: {
                    Text("profile.currency.allSection")
                }
            } else {
                ForEach(CurrencyCatalog.search(query)) { currency in
                    row(for: currency)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.app.backgroundSecondary.ignoresSafeArea())
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
        .navigationTitle("settings.preferences.baseCurrency.row")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(pendingCode != nil)
        .overlay {
            if pendingCode != nil {
                Color.app.background.opacity(0.6)
                    .ignoresSafeArea()
                    .overlay {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .tint(Color.app.brandPrimary)
                            .scaleEffect(1.2)
                    }
            }
        }
        .alert(item: $saveError) { alert in
            Alert(
                title: Text(alert.titleKey),
                message: Text(alert.messageKey),
                dismissButton: .default(Text("common.ok"))
            )
        }
    }

    // MARK: - Row

    /// One currency row. Visual recipe is **byte-for-byte identical**
    /// to `CurrencyPickerSheet.row(for:)` (symbol column 44pt + name +
    /// code subtitle + trailing checkmark when selected) so the
    /// picker reads the same way whether it's reached from onboarding
    /// (`ProfileStepCountryCurrency` → `CurrencyPickerSheet`),
    /// EditProfile (modal sheet) or here (Settings drill-down).
    @ViewBuilder
    private func row(for currency: CatalogCurrency) -> some View {
        Button {
            select(currency)
        } label: {
            HStack(spacing: AppSpacing.md) {
                Text(currency.symbol)
                    .font(.app.bodyEmphasized)
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 44, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(currency.displayName)
                        .font(.app.body)
                        .foregroundStyle(Color.app.textPrimary)
                    Text(currency.code)
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textTertiary)
                }
                Spacer()
                if currency.code == profile.baseCurrencyCode {
                    Image(app: .checkmark)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.app.brandPrimary)
                }
            }
            .padding(.vertical, AppSpacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Selection

    private func select(_ currency: CatalogCurrency) {
        guard currency.code != profile.baseCurrencyCode else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        pendingCode = currency.code
        Task { await commit(code: currency.code) }
    }

    @MainActor
    private func commit(code: String) async {
        defer { pendingCode = nil }
        let now = Date()
        let updated = UserProfile(
            userID: profile.userID,
            firstName: profile.firstName,
            lastName: profile.lastName,
            countryCode: profile.countryCode,
            baseCurrencyCode: code,
            avatarURL: profile.avatarURL,
            privacyAcceptedAt: profile.privacyAcceptedAt,
            createdAt: profile.createdAt,
            updatedAt: now
        )
        do {
            _ = try await userProfileService.saveProfile(updated)
            dismiss()
        } catch {
            saveError = SaveErrorAlert(error: error)
        }
    }

    // MARK: - Error model

    /// Lightweight Identifiable wrapper so SwiftUI's `.alert(item:)`
    /// can present per-error messaging. Mirrors
    /// `AccountView.SaveErrorAlert` byte-for-byte (extracted into a
    /// shared helper only when a third call-site appears). Pre-C92
    /// this used `editProfile.save.*` keys; the consolidation pass
    /// renamed the catalog to the `account.save.*` namespace and
    /// missed this third call-site — fixed here so the alert shows
    /// localised copy instead of raw `LocalizedStringKey` literals.
    private struct SaveErrorAlert: Identifiable {
        let id = UUID()
        let titleKey: LocalizedStringKey
        let messageKey: LocalizedStringKey

        init(error: Error) {
            titleKey = "account.save.errorTitle"
            let nsError = error as NSError
            switch nsError.domain {
            case NSURLErrorDomain:
                messageKey = "account.save.error.network"
            default:
                messageKey = "account.save.error.notFound"
            }
        }
    }
}

#if DEBUG
#Preview("Base currency — RUB selected") {
    NavigationStack {
        BaseCurrencyDetailView(
            profile: UserProfile(
                userID: "preview",
                firstName: "Andrei",
                lastName: "Prikhodko",
                countryCode: "RU",
                baseCurrencyCode: "RUB",
                avatarURL: nil,
                privacyAcceptedAt: .now,
                createdAt: .now.addingTimeInterval(-86_400 * 90),
                updatedAt: .now
            ),
            userProfileService: UserProfileServiceMock()
        )
    }
}
#endif
