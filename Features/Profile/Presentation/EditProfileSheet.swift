import SwiftUI

/// Sheet for editing the user's persisted profile after onboarding
/// (C68 — first UI piece of Home v2). Mirrors the wizard's two
/// data steps (identity + region) in a single scroll-free `Form`
/// because the user is editing — not learning — so the multi-step
/// affordance buys nothing.
///
/// Why a self-contained `View` (no separate `EditProfileViewModel`)
/// ----------------------------------------------------------------
///
/// The form is small (4 fields + 2 picker sheets) and stateful only
/// inside the modal: open → mutate `draft` → save → close. There's
/// no live data to observe, no async stream to subscribe to, no
/// `@Observable` state needed by anything outside the sheet. A
/// view-model would be three more files and zero new capability —
/// `@State private var draft: UserProfileDraft` + the save action
/// inline is the path of least overhead.
///
/// Avatar
/// ------
///
/// Avatar editing ships as a **locked placeholder** in C68 (see
/// `avatarSection` doc). Firebase Storage is blocked on this project
/// pending the Blaze upgrade card-payment issue (see "Firebase
/// Storage в проде" in `docs/phase-status.md`). The lock icon +
/// hint copy match the rest of the app's "available soon" pattern
/// (Photo upload error banner in AddRecord). When Storage unblocks,
/// this section swaps in `AvatarPicker` from the wizard's Step 1.
///
/// Why `Form` (not custom rows like the wizard)
/// --------------------------------------------
///
/// The wizard's hand-crafted picker rows live in
/// `ProfileStepCountryCurrency` because they sit inside the
/// onboarding hero, which has its own visual language (large
/// headings, branded buttons). The settings-style edit sheet is
/// closer to iOS Settings → Account: list-rows, Form sections,
/// system disclosure chevrons. `Form` gives us all of that for
/// free + free dynamic-type / dark-mode adaptation. Country and
/// currency rows still use the existing `CountryPickerSheet` /
/// `CurrencyPickerSheet` molecules (`Features/Profile/Presentation/Components/`)
/// — the picker UX is identical to the wizard, only the trigger
/// chrome differs.
public struct EditProfileSheet: View {

    // MARK: - Inputs

    /// The profile to edit. Owner of `userID`, `createdAt`,
    /// `privacyAcceptedAt`, `avatarURL` — these are preserved
    /// unchanged on save (only the four user-editable fields
    /// move). `createdAt` is also pinned server-side by
    /// `FirestoreUserProfileService.saveProfile` as a second
    /// safety net.
    let profile: UserProfile

    /// Service used to persist edits. The sheet doesn't subscribe
    /// to `profileStream` — the parent (`HomeView` / `RootView`'s
    /// `AppRouter`) already does, and the saved value re-enters
    /// via that observer within ~hundreds of ms. We rely on that
    /// loop rather than carrying our own state cache.
    let userProfileService: any UserProfileService

    /// Optional success callback. Defaults to nil — the parent's
    /// router observation propagates the new profile through the
    /// view tree without needing a manual push. Tests / previews
    /// use it to assert save behaviour without a real Firestore.
    var onSaved: ((UserProfile) -> Void)?

    // MARK: - State

    @Environment(\.dismiss) private var dismiss

    @State private var draft: UserProfileDraft
    @State private var isSaving: Bool = false
    @State private var saveError: SaveErrorAlert?
    @State private var isPresentingCountryPicker: Bool = false
    @State private var isPresentingCurrencyPicker: Bool = false

    // MARK: - Init

    public init(
        profile: UserProfile,
        userProfileService: any UserProfileService,
        onSaved: ((UserProfile) -> Void)? = nil
    ) {
        self.profile = profile
        self.userProfileService = userProfileService
        self.onSaved = onSaved
        // Seed the draft from the persisted profile. `hasAcceptedPrivacy`
        // is true unconditionally — the user already agreed at
        // onboarding; editing later doesn't re-prompt. Avatar bytes
        // start nil because we don't read the persisted `avatarURL`
        // into memory (would require an extra Storage round-trip we
        // can't afford during the Spark-plan gate anyway).
        _draft = State(initialValue: UserProfileDraft(
            firstName: profile.firstName,
            lastName: profile.lastName ?? "",
            countryCode: profile.countryCode,
            currencyCode: profile.baseCurrencyCode,
            avatarImageData: nil,
            hasAcceptedPrivacy: true
        ))
    }

    // MARK: - Body

    public var body: some View {
        NavigationStack {
            Form {
                identitySection
                avatarSection
                regionSection
            }
            .scrollContentBackground(.hidden)
            .background(Color.app.background)
            .navigationTitle("editProfile.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .disabled(isSaving)
            .overlay {
                if isSaving {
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
        }
        .sheet(isPresented: $isPresentingCountryPicker) {
            CountryPickerSheet(
                selectedCode: draft.countryCode,
                onSelect: { country in
                    draft.countryCode = country.code
                }
            )
        }
        .sheet(isPresented: $isPresentingCurrencyPicker) {
            CurrencyPickerSheet(
                selectedCode: draft.currencyCode,
                onSelect: { currency in
                    draft.currencyCode = currency.code
                }
            )
        }
        .alert(item: $saveError) { alert in
            Alert(
                title: Text("editProfile.save.errorTitle"),
                message: Text(alert.message),
                dismissButton: .default(Text("common.ok"))
            )
        }
    }

    // MARK: - Sections

    private var identitySection: some View {
        Section {
            TextField(
                "editProfile.field.firstName",
                text: $draft.firstName
            )
            .textContentType(.givenName)
            .submitLabel(.next)
            .autocorrectionDisabled()

            TextField(
                "editProfile.field.lastName",
                text: $draft.lastName
            )
            .textContentType(.familyName)
            .submitLabel(.done)
            .autocorrectionDisabled()
        } header: {
            Text("editProfile.section.identity")
        }
    }

    /// Avatar placeholder card with a lock icon + hint copy.
    /// Tappable but no-op for now (lock-icon + hint communicate the
    /// blocked state without needing a destructive interaction).
    /// Storage unblock work is tracked as a known debt; once it
    /// lands, this section swaps for the wizard's `AvatarPicker`.
    private var avatarSection: some View {
        Section {
            HStack(spacing: AppSpacing.md) {
                ZStack {
                    Circle()
                        .fill(Color.app.brandPrimary.opacity(0.12))
                        .frame(width: 56, height: 56)
                    Text(profile.initials.isEmpty ? "☕" : profile.initials)
                        .font(.app.title3.weight(.bold))
                        .foregroundStyle(Color.app.brandPrimary)
                    // Lock badge — bottom-trailing on the circle,
                    // signals "you can't change this right now" with
                    // zero modal interaction (Apple Settings → Apple
                    // ID uses the same overlay style for grayed-out
                    // profile photo on family devices).
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.app.textOnBrand)
                        .padding(4)
                        .background(Color.app.textSecondary, in: Circle())
                        .offset(x: 20, y: 20)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("editProfile.avatar.placeholder")
                        .font(.app.subheadline.weight(.semibold))
                        .foregroundStyle(Color.app.textPrimary)
                    Text("editProfile.avatar.lockHint")
                        .font(.app.footnote)
                        .foregroundStyle(Color.app.textSecondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.9)
                }
                Spacer()
            }
            .padding(.vertical, AppSpacing.xs)
        } header: {
            Text("editProfile.section.avatar")
        }
    }

    private var regionSection: some View {
        Section {
            Button {
                isPresentingCountryPicker = true
            } label: {
                pickerRow(
                    titleKey: "profile.country.label",
                    leadingGlyph: selectedCountry?.flagEmoji,
                    primary: selectedCountry?.displayName
                        ?? NSLocalizedString("profile.country.empty", comment: ""),
                    secondary: selectedCountry?.code
                )
            }
            .buttonStyle(.plain)

            Button {
                isPresentingCurrencyPicker = true
            } label: {
                pickerRow(
                    titleKey: "profile.currency.label",
                    leadingGlyph: selectedCurrency?.symbol,
                    primary: selectedCurrency?.displayName
                        ?? NSLocalizedString("profile.currency.empty", comment: ""),
                    secondary: selectedCurrency?.code
                )
            }
            .buttonStyle(.plain)
        } header: {
            Text("editProfile.section.region")
        }
    }

    /// Compact Settings-style row: glyph + (primary / secondary)
    /// stacked + trailing chevron. Used for both country and
    /// currency triggers. Kept inside the file (not extracted into
    /// the design system) because the layout assumptions are tied
    /// to `Form` row insets — promoting it would require either
    /// hosting in a styled `HStack` or layout adjustments callers
    /// would need to know about. If/when Settings (Phase 7) wants
    /// the same row it lifts to the design system, not now.
    private func pickerRow(
        titleKey: LocalizedStringKey,
        leadingGlyph: String?,
        primary: String,
        secondary: String?
    ) -> some View {
        HStack(spacing: AppSpacing.md) {
            if let leadingGlyph {
                Text(leadingGlyph)
                    .font(.system(size: 24))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 32, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(titleKey)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textTertiary)
                Text(primary)
                    .font(.app.body)
                    .foregroundStyle(Color.app.textPrimary)
            }
            Spacer()
            if let secondary {
                Text(secondary)
                    .font(.app.footnote.monospacedDigit())
                    .foregroundStyle(Color.app.textTertiary)
            }
            Image(app: .chevronRight)
                .foregroundStyle(Color.app.textTertiary)
        }
        .contentShape(Rectangle())
        .padding(.vertical, AppSpacing.xxs)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("common.cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button {
                Task { await save() }
            } label: {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
            }
            .disabled(!isValid || isSaving || !hasChanges)
        }
    }

    // MARK: - Validation

    /// True iff the draft has the minimum data for a valid save
    /// (excluding privacy — the user already accepted during
    /// onboarding). Mirrors `UserProfileDraft.isValid` minus the
    /// privacy clause because editing a profile doesn't re-prompt
    /// consent.
    private var isValid: Bool {
        !draft.firstName.trimmingCharacters(in: .whitespaces).isEmpty
            && !draft.countryCode.isEmpty
            && !draft.currencyCode.isEmpty
    }

    /// True iff at least one editable field differs from the
    /// persisted profile. Used to dim the ✓ when the user has the
    /// sheet open but hasn't touched anything — Settings-app
    /// pattern (Apple Settings → Name & Photo). Prevents a no-op
    /// save round-trip + accidental `updatedAt` bump.
    private var hasChanges: Bool {
        let trimmedFirst = draft.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLast = draft.lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedFirst != profile.firstName { return true }
        if trimmedLast != (profile.lastName ?? "") { return true }
        if draft.countryCode != profile.countryCode { return true }
        if draft.currencyCode != profile.baseCurrencyCode { return true }
        return false
    }

    // MARK: - Lookups

    private var selectedCountry: Country? {
        CountryCatalog.find(draft.countryCode)
    }

    private var selectedCurrency: CatalogCurrency? {
        CurrencyCatalog.find(draft.currencyCode)
    }

    // MARK: - Save

    @MainActor
    private func save() async {
        guard isValid, hasChanges else { return }
        isSaving = true
        defer { isSaving = false }

        let trimmedFirst = draft.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLast = draft.lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date()
        let updated = UserProfile(
            userID: profile.userID,
            firstName: trimmedFirst,
            lastName: trimmedLast.isEmpty ? nil : trimmedLast,
            countryCode: draft.countryCode,
            baseCurrencyCode: draft.currencyCode,
            avatarURL: profile.avatarURL,
            privacyAcceptedAt: profile.privacyAcceptedAt,
            // Service preserves the persisted `createdAt` server-side
            // so this is just a placeholder. We deliberately pass
            // `profile.createdAt` (not `now`) anyway as belt-and-
            // braces in case a future code path bypasses the service.
            createdAt: profile.createdAt,
            updatedAt: now
        )

        do {
            let saved = try await userProfileService.saveProfile(updated)
            onSaved?(saved)
            dismiss()
        } catch {
            saveError = SaveErrorAlert(error: error)
        }
    }
}

// MARK: - Error alert payload

/// Identifiable wrapper around save errors so they drive a
/// `.alert(item:)` cleanly. The error message is built once at
/// failure time so the alert content stays stable across re-renders.
private struct SaveErrorAlert: Identifiable {
    let id = UUID()
    let message: String

    init(error: Error) {
        if let domain = error as? UserProfileError {
            switch domain {
            case .notFound:
                self.message = NSLocalizedString(
                    "editProfile.save.error.notFound", comment: ""
                )
            case .networkUnavailable:
                self.message = NSLocalizedString(
                    "editProfile.save.error.network", comment: ""
                )
            case .permissionDenied:
                self.message = NSLocalizedString(
                    "editProfile.save.error.permission", comment: ""
                )
            case .unknown(let detail):
                self.message = detail
            }
        } else {
            self.message = error.localizedDescription
        }
    }
}

#if DEBUG
#Preview {
    EditProfileSheet(
        profile: UserProfile(
            userID: "preview-user",
            firstName: "Andrei",
            lastName: "Prikhodko",
            countryCode: "RU",
            baseCurrencyCode: "RUB",
            avatarURL: nil,
            privacyAcceptedAt: .now,
            createdAt: .now,
            updatedAt: .now
        ),
        userProfileService: UserProfileServiceMock()
    )
}
#endif
