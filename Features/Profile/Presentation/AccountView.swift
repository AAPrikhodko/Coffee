import SwiftUI
import PhotosUI

/// Single push-view that consolidates **profile editing** (formerly
/// `EditProfileSheet`, modal) and **account/session actions** —
/// Sign Out, Delete Account (formerly `AccountDetailView`, push) —
/// into one Apple Settings → Apple ID-style screen. C92 Phase 8.5
/// (closes #1, plus avatar passthrough for #4).
///
/// Why merge the two surfaces
/// --------------------------
///
/// Pre-C92 the user reached identity edit from two entry points
/// (Home avatar tap → modal sheet; Settings → Account drill-down →
/// "Edit profile" row → modal sheet) and session actions from a
/// third (Settings → Account drill-down). Two different
/// presentation modes (modal vs push) and three different visual
/// chromes (sheet form, push hero+cards, sheet form again) for a
/// single semantic concept ("manage my account"). This collapses
/// to one push view with one chrome — Apple Settings → Apple ID
/// idiom.
///
/// Layout (top-down, single Form)
/// ------------------------------
///
/// ```
/// ┌─────────────────────────────────────────────┐
/// │              ◯◯◯  (avatar 88pt)             │  ← hero
/// │              Andrei Prikhodko               │
/// │              🇷🇺 Russia                      │
/// │              Member since April 2026        │
/// │                                             │
/// │  IDENTITY                                   │
/// │  ┌─────────────────────────────────────────┐│
/// │  │ First name   [Andrei            ]       ││
/// │  │ Last name    [Prikhodko         ]       ││
/// │  └─────────────────────────────────────────┘│
/// │                                             │
/// │  REGION                                     │
/// │  ┌─────────────────────────────────────────┐│
/// │  │ 🇷🇺  Country     Russia            RU › ││
/// │  │ ₽   Currency    Russian Ruble    RUB › ││
/// │  └─────────────────────────────────────────┘│
/// │                                             │
/// │  SESSION                                    │
/// │  ┌─────────────────────────────────────────┐│
/// │  │ ⎋ Sign Out                              ││
/// │  │ ─────────────────────────────────────── ││
/// │  │ ⊗ Delete Account                        ││
/// │  └─────────────────────────────────────────┘│
/// └─────────────────────────────────────────────┘
/// ```
///
/// Toolbar: ✓ confirmation button on the trailing edge, enabled
/// only when the draft is valid AND has unsaved changes — matches
/// EditProfileSheet's pattern. Tapping ✓ saves and pops back; the
/// auth stream handles tear-down on Sign Out / Delete.
///
/// Avatar (Phase 8.5 #4)
/// ---------------------
///
/// The hero avatar uses `AsyncImage(profile.avatarURL)` when present
/// with the existing initials disc as a fallback. Google sign-ins
/// publish a profile photo URL via `User.photoURL` which now flows
/// through `RootView.seededDraft → UserProfileDraft.avatarURL →
/// UserProfile.avatarURL` on the first save (see C92 in
/// `UserProfile.swift` and `RootView.seededDraft(for:)`). Apple
/// sign-in does NOT publish a photo (Apple privacy guideline);
/// email sign-up has no provider photo either. Both fall back to
/// initials.
///
/// C105: the hero avatar is also the edit control — tap with no photo
/// opens the library picker, tap with a photo offers Choose / Remove.
/// Unlike the text fields it applies immediately (Contacts pattern)
/// rather than waiting for ✓: an upload is a committed side effect,
/// not a draft value.
public struct AccountView: View {

    // MARK: - Inputs

    let profile: UserProfile
    /// C102a: needed for `isAnonymous`. Until now this screen only ever
    /// saw the profile, which cannot distinguish a guest from a signed-up
    /// user — both have a name, a country, and a "member since" date.
    let authUser: AuthUser
    /// C102a: auth service + provider credential closures for the guest
    /// upgrade. See `GuestUpgradeServices` for why they travel as a bundle.
    let guestUpgradeServices: GuestUpgradeServices
    let userProfileService: any UserProfileService
    let avatarUploadService: any AvatarUploadService
    let onSignOut: () -> Void
    /// Throws `AuthError`. The caller (`AppRouter.deleteAccount()`)
    /// has already done provider-agnostic mapping, so we only branch
    /// on `.requiresRecentLogin` (Apple-required re-auth prompt) vs.
    /// "everything else" (generic alert).
    let onDeleteAccount: () async throws -> Void

    // MARK: - State

    @Environment(\.dismiss) private var dismiss

    @State private var draft: UserProfileDraft
    @State private var isSaving: Bool = false
    @State private var isConfirmingCurrencyChange: Bool = false
    /// Picked in the currency sheet, waiting for the confirmation alert,
    /// which can only appear once the sheet has finished dismissing.
    @State private var pendingCurrencyCode: String?
    @State private var saveError: SaveErrorAlert?
    @State private var isPresentingCountryPicker: Bool = false
    @State private var isPresentingCurrencyPicker: Bool = false
    @State private var isPresentingDeleteConfirm: Bool = false
    @State private var deleteError: DeleteError?
    @State private var isDeleting: Bool = false
    /// C102a: signing out of a guest session is unrecoverable — there is no
    /// credential to sign back in with, so the uid and every record under it
    /// become unreachable. A named account can always come back, which is
    /// why only the guest path gets a confirmation.
    @State private var isPresentingGuestSignOutConfirm: Bool = false
    /// Built in `init` rather than lazily on first tap: creating it inside
    /// `body` would mutate `@State` during a view update, and the object is
    /// inert until something calls one of its `link…` methods anyway.
    @State private var linkViewModel: LinkAccountViewModel
    @State private var isPresentingLinkForm: Bool = false
    /// Tracks the avatar locally so a name save right after a photo
    /// change can't write back the stale URL before the profile stream
    /// catches up.
    @State private var avatarURL: URL?
    /// The just-picked photo, shown instead of re-downloading it.
    @State private var localAvatar: UIImage?
    @State private var isUpdatingAvatar: Bool = false
    @State private var isPresentingAvatarPicker: Bool = false
    @State private var avatarPickerItem: PhotosPickerItem?

    public init(
        profile: UserProfile,
        authUser: AuthUser,
        guestUpgradeServices: GuestUpgradeServices,
        userProfileService: any UserProfileService,
        avatarUploadService: any AvatarUploadService,
        onSignOut: @escaping () -> Void,
        onDeleteAccount: @escaping () async throws -> Void
    ) {
        self.profile = profile
        self.authUser = authUser
        self.guestUpgradeServices = guestUpgradeServices
        self.userProfileService = userProfileService
        self.avatarUploadService = avatarUploadService
        _avatarURL = State(initialValue: profile.avatarURL)
        self.onSignOut = onSignOut
        self.onDeleteAccount = onDeleteAccount
        _linkViewModel = State(
            initialValue: LinkAccountViewModel(services: guestUpgradeServices)
        )
        // Seed the draft from the persisted profile.
        // `hasAcceptedPrivacy = true` unconditionally — the user
        // already agreed at onboarding; editing later doesn't
        // re-prompt. The avatar is not part of the draft: it saves on
        // its own (see `updateAvatar`), and `save()` writes back the
        // `avatarURL` state rather than the draft's copy.
        _draft = State(initialValue: UserProfileDraft(
            firstName: profile.firstName,
            lastName: profile.lastName ?? "",
            countryCode: profile.countryCode,
            currencyCode: profile.baseCurrencyCode,
            avatarImageData: nil,
            avatarURL: profile.avatarURL,
            hasAcceptedPrivacy: true
        ))
    }

    // MARK: - Body

    public var body: some View {
        Form {
            heroSection
            if authUser.isAnonymous {
                guestUpgradeSection
            }
            identitySection
            regionSection
            sessionSection
        }
        .scrollContentBackground(.hidden)
        .background(Color.app.background)
        .navigationTitle("account.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .disabled(isSaving || isDeleting)
        .overlay {
            if isSaving || isDeleting {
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
        .sheet(isPresented: $isPresentingCountryPicker) {
            CountryPickerSheet(
                selectedCode: draft.countryCode,
                onSelect: { country in draft.countryCode = country.code }
            )
        }
        .sheet(isPresented: $isPresentingCurrencyPicker, onDismiss: {
            if pendingCurrencyCode != nil { isConfirmingCurrencyChange = true }
        }) {
            CurrencyPickerSheet(
                selectedCode: draft.currencyCode,
                onSelect: { currency in
                    if currency.code != profile.baseCurrencyCode {
                        pendingCurrencyCode = currency.code
                    }
                }
            )
        }
        .navigationDestination(isPresented: $isPresentingLinkForm) {
            LinkAccountView(viewModel: linkViewModel)
        }
        .onChange(of: linkViewModel.linkedUser) { _, user in
            guard let user else { return }
            Task { await applyLinkedIdentity(user) }
        }
        // Guest sign-out is a one-way door — spell that out before it
        // closes. Named accounts keep the existing immediate behaviour.
        .confirmationDialog(
            "account.guest.signOut.confirm.title",
            isPresented: $isPresentingGuestSignOutConfirm,
            titleVisibility: .visible
        ) {
            Button("account.guest.signOut.confirm.cta", role: .destructive) {
                onSignOut()
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("account.guest.signOut.confirm.message")
        }
        // Changing the base currency re-prices every total in the app
        // at today's rate, so it is confirmed and saved on its own,
        // without waiting for ✓ (leaving via Back used to drop it).
        .alert(
            Text("account.currency.confirm.title \(pendingCurrencyCode ?? "")"),
            isPresented: $isConfirmingCurrencyChange,
            presenting: pendingCurrencyCode
        ) { code in
            Button("account.currency.confirm.cta") {
                pendingCurrencyCode = nil
                Task { await saveCurrency(code) }
            }
            Button("common.cancel", role: .cancel) { pendingCurrencyCode = nil }
        } message: { _ in
            Text("account.currency.confirm.message")
        }
        .alert(
            "account.save.errorTitle",
            isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            ),
            presenting: saveError
        ) { _ in
            Button("common.ok", role: .cancel) { saveError = nil }
        } message: { alert in
            Text(alert.message)
        }
        // Two-step delete: tap row → confirm dialog → call closure
        // → success or error alert. `confirmationDialog` is preferred
        // over `alert` for destructive actions (Apple HIG — multi-
        // button red bottom sheet instead of pop-up).
        .confirmationDialog(
            "account.delete.confirm.title",
            isPresented: $isPresentingDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("account.delete.confirm.cta", role: .destructive) {
                Task { await runDelete() }
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("account.delete.confirm.message")
        }
        .alert(
            errorAlertTitleKey,
            isPresented: errorAlertBinding,
            presenting: deleteError
        ) { error in
            switch error {
            case .requiresRecentLogin:
                Button("account.delete.error.signOut", role: .destructive) {
                    onSignOut()
                }
                Button("common.cancel", role: .cancel) { deleteError = nil }
            case .generic:
                Button("common.ok", role: .cancel) { deleteError = nil }
            }
        } message: { error in
            Text(error.messageKey)
        }
    }

    // MARK: - Hero

    /// Centered identity block used as the first Form section's
    /// content — Apple Settings → Apple ID pattern, the hero IS a
    /// row but reads as a card-less zone because we strip the
    /// section's default insets and background.
    private var heroSection: some View {
        Section {
            VStack(spacing: AppSpacing.sm) {
                avatarControl
                    .padding(.bottom, AppSpacing.xs)

                Text(profile.displayName)
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.center)

                if let country = CountryCatalog.find(profile.countryCode) {
                    HStack(spacing: AppSpacing.xxs) {
                        Text(verbatim: country.flagEmoji)
                            .font(.app.subheadline)
                        Text(verbatim: country.displayName)
                            .font(.app.subheadline)
                            .foregroundStyle(Color.app.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }

                Text(
                    "home.identity.memberSince \(HomeMemberSinceFormatter.format(profile.createdAt))"
                )
                .font(.app.footnote)
                .foregroundStyle(Color.app.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, AppSpacing.md)
        }
        // Strip the section's row chrome so the hero floats — no
        // grouped-list inset, no separator line, no fill.
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets())
    }

    /// 88pt avatar disc. Uses `AsyncImage(url:)` when the persisted
    /// profile carries a provider photo URL (typically Google),
    /// otherwise renders the initials disc that has been the C68+
    /// fallback. The placeholder during async load is the same
    /// initials disc so there's no visual jump.
    @ViewBuilder
    private var avatarView: some View {
        if let localAvatar {
            Image(uiImage: localAvatar)
                .resizable()
                .scaledToFill()
                .frame(width: 88, height: 88)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.app.borderSubtle, lineWidth: 0.5))
        } else if let url = avatarURL {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                case .failure, .empty:
                    initialsDisc
                @unknown default:
                    initialsDisc
                }
            }
            .frame(width: 88, height: 88)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.app.borderSubtle, lineWidth: 0.5))
        } else {
            initialsDisc
                .frame(width: 88, height: 88)
        }
    }

    /// Button when there's nothing to remove, menu when there is — a
    /// one-item menu would be a wasted tap.
    @ViewBuilder
    private var avatarControl: some View {
        Group {
            if avatarURL == nil {
                Button {
                    isPresentingAvatarPicker = true
                } label: {
                    avatarWithBadge
                }
            } else {
                Menu {
                    Button("account.avatar.choose", systemImage: "photo.on.rectangle") {
                        isPresentingAvatarPicker = true
                    }
                    Button("account.avatar.remove", systemImage: "trash", role: .destructive) {
                        Task { await updateAvatar(nil) }
                    }
                } label: {
                    avatarWithBadge
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(isUpdatingAvatar)
        .accessibilityLabel("account.avatar.a11y")
        .photosPicker(
            isPresented: $isPresentingAvatarPicker,
            selection: $avatarPickerItem,
            matching: .images,
            photoLibrary: .shared()
        )
        .onChange(of: avatarPickerItem) { _, item in
            guard let item else { return }
            avatarPickerItem = nil
            Task { await pickAvatar(item) }
        }
        .onChange(of: profile.avatarURL) { _, url in
            guard !isUpdatingAvatar else { return }
            avatarURL = url
        }
    }

    private var avatarWithBadge: some View {
        ZStack(alignment: .bottomTrailing) {
            avatarView
                .overlay {
                    if isUpdatingAvatar {
                        Circle()
                            .fill(.ultraThinMaterial)
                            .overlay { ProgressView() }
                    }
                }
            Circle()
                .fill(Color.app.brandPrimary)
                .frame(width: 28, height: 28)
                .overlay(
                    Image(app: .camera)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.app.textOnBrand)
                )
                .overlay(Circle().stroke(Color.app.background, lineWidth: 2))
                .offset(x: 2, y: 2)
        }
        .frame(width: 88, height: 88)
        .contentShape(Circle())
    }

    private var initialsDisc: some View {
        ZStack {
            Circle()
                .fill(Color.app.brandPrimary.opacity(0.12))
            Text(profile.initials.isEmpty ? "☕" : profile.initials)
                .font(.system(size: 36, weight: .bold, design: .rounded))
                .foregroundStyle(Color.app.brandPrimary)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Guest upgrade section (C102a)

    /// Sits directly under the hero, above identity and region, because it
    /// is the single most consequential thing this screen can offer a
    /// guest — Apple puts "Finish setting up your iPhone" in the same slot
    /// for the same reason. For a named account the section is absent
    /// entirely rather than shown disabled: there is nothing to finish.
    private var guestUpgradeSection: some View {
        Section {
            VStack(alignment: .leading, spacing: AppSpacing.md) {
                Text("account.guest.pitch")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                GuestUpgradeOptions(
                    viewModel: linkViewModel,
                    onEmailTapped: { isPresentingLinkForm = true },
                    identifierPrefix: "account.guest"
                )
            }
            .padding(.vertical, AppSpacing.xs)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(
                top: 0, leading: AppSpacing.xs,
                bottom: 0, trailing: AppSpacing.xs
            ))
        } header: {
            Text("account.guest.section")
        }
    }

    // MARK: - Identity section

    /// C102b: derived rather than a flag flipped on a successful link.
    ///
    /// A named account still carrying the `Guest` placeholder is the same
    /// situation whether the link happened a second ago on this screen, a
    /// minute ago in the prompt sheet, or last week before the app was
    /// killed. A stored flag would only have caught the first of those.
    private var isAskingForName: Bool {
        !authUser.isAnonymous && GuestUpgradeName.isPlaceholder(profile)
    }

    private var identitySection: some View {
        Section {
            if isAskingForName {
                // In practice only after an email link, which carries no name.
                // Not an alert: the user has already done the thing that
                // mattered, and interrupting a success with a modal would
                // make a nicety feel like a chore.
                Text("account.link.namePrompt")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            TextField(
                "account.field.firstName",
                text: $draft.firstName
            )
            .textContentType(.givenName)
            .submitLabel(.next)
            .autocorrectionDisabled()

            TextField(
                "account.field.lastName",
                text: $draft.lastName
            )
            .textContentType(.familyName)
            .submitLabel(.done)
            .autocorrectionDisabled()
        } header: {
            Text("account.section.identity")
        }
    }

    // MARK: - Region section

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
            Text("account.section.region")
        }
    }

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

    // MARK: - Session section

    private var sessionSection: some View {
        Section {
            Button(role: .destructive) {
                if authUser.isAnonymous {
                    isPresentingGuestSignOutConfirm = true
                } else {
                    onSignOut()
                }
            } label: {
                rowLabel(
                    titleKey: "account.signOut.row",
                    systemImage: "rectangle.portrait.and.arrow.right"
                )
            }
            // `.buttonStyle(.borderless)` keeps the row's tap target
            // alive while letting `role: .destructive` paint the
            // text in `Color.app.error` — `.plain` would cancel the
            // role tinting.
            .buttonStyle(.borderless)

            Button(role: .destructive) {
                isPresentingDeleteConfirm = true
            } label: {
                rowLabel(
                    titleKey: "account.delete.row",
                    systemImage: "trash"
                )
            }
            .buttonStyle(.borderless)
        } header: {
            Text("account.section.session")
        }
    }

    private func rowLabel(
        titleKey: LocalizedStringKey,
        systemImage: String
    ) -> some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .frame(width: 24, alignment: .leading)
                .accessibilityHidden(true)

            Text(titleKey)
                .font(.app.body)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: AppSpacing.sm)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button {
                Task { await save() }
            } label: {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
            }
            .disabled(!isValid || isSaving || !hasChanges)
            .accessibilityLabel("account.save.a11y")
        }
    }

    // MARK: - Validation

    private var isValid: Bool {
        !draft.firstName.trimmingCharacters(in: .whitespaces).isEmpty
            && !draft.countryCode.isEmpty
            && !draft.currencyCode.isEmpty
    }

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
            avatarURL: avatarURL,
            privacyAcceptedAt: profile.privacyAcceptedAt,
            // Service preserves the persisted `createdAt` server-
            // side; passing the value here is belt-and-braces.
            createdAt: profile.createdAt,
            updatedAt: now
        )

        do {
            _ = try await userProfileService.saveProfile(updated)
            // Pop back to the parent surface — Apple Settings →
            // Apple ID → Name pattern (Save dismisses, Cancel
            // discards). The persisted profile re-enters the view
            // tree via `AppRouter.profileStream` so the parent
            // re-renders with the new values.
            dismiss()
        } catch {
            saveError = SaveErrorAlert(error: error)
        }
    }

    @MainActor
    private func saveCurrency(_ code: String) async {
        isSaving = true
        defer { isSaving = false }
        let updated = profile
            .withBaseCurrencyCode(code)
            .withAvatarURL(avatarURL, updatedAt: Date())
        do {
            _ = try await userProfileService.saveProfile(updated)
            draft.currencyCode = code
        } catch {
            saveError = SaveErrorAlert(error: error)
        }
    }

    // MARK: - Avatar (C105)

    @MainActor
    private func pickAvatar(_ item: PhotosPickerItem) async {
        isUpdatingAvatar = true
        let data = try? await item.loadTransferable(type: Data.self)
        let jpeg = await Task.detached(priority: .userInitiated) {
            data.flatMap(AvatarImageEncoder.jpeg(from:))
        }.value
        guard let jpeg else {
            isUpdatingAvatar = false
            return
        }
        await updateAvatar(jpeg)
    }

    /// `nil` removes the photo.
    @MainActor
    private func updateAvatar(_ jpeg: Data?) async {
        isUpdatingAvatar = true
        defer { isUpdatingAvatar = false }
        let updater = ProfileAvatarUpdater(
            uploader: avatarUploadService,
            profileService: userProfileService
        )
        do {
            let saved = try await updater.setAvatar(
                jpeg,
                for: profile.withAvatarURL(avatarURL, updatedAt: profile.updatedAt)
            )
            avatarURL = saved.avatarURL
            localAvatar = jpeg.flatMap(UIImage.init(data:))
        } catch {
            saveError = SaveErrorAlert(error: error)
        }
    }

    // MARK: - Guest upgrade flow (C102a)

    /// Reconciles the profile with the identity we just attached.
    ///
    /// The auth stream re-emits the upgraded `AuthUser` by itself (see the
    /// broadcast in `FirebaseAuthService.link…`), which is what makes the
    /// guest section disappear. This only deals with the name, and only
    /// when the profile is still carrying the auto-seeded placeholder — a
    /// guest who took the trouble to type their own name keeps it, even if
    /// Apple thinks otherwise.
    @MainActor
    private func applyLinkedIdentity(_ user: AuthUser) async {
        guard let updated = GuestUpgradeName.adopted(
            profile: profile,
            linkedUser: user
        ) else { return }

        draft.firstName = updated.firstName
        draft.lastName = updated.lastName ?? ""
        // Best-effort: the upgrade itself already succeeded, and failing to
        // persist a name is not worth an error alert that would read as
        // "your account was not saved". The fields are populated either
        // way, so the user can hit ✓ themselves.
        _ = try? await userProfileService.saveProfile(updated)
    }

    // MARK: - Delete flow

    @MainActor
    private func runDelete() async {
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await onDeleteAccount()
            // Success: auth stream emits `.signedOut`, router
            // re-resolves to the auth flow, this view is unmounted
            // automatically.
        } catch let error as AuthError where error == .requiresRecentLogin {
            deleteError = .requiresRecentLogin
        } catch let error as AuthError where error == .userCancelled {
            return
        } catch {
            deleteError = .generic
        }
    }

    // MARK: - Error model

    /// Minimal local error view-model for the delete flow.
    private enum DeleteError: Identifiable {
        case requiresRecentLogin
        case generic

        var id: String {
            switch self {
            case .requiresRecentLogin: return "requiresRecentLogin"
            case .generic: return "generic"
            }
        }

        var messageKey: LocalizedStringKey {
            switch self {
            case .requiresRecentLogin: return "account.delete.error.requiresRecentLogin.message"
            case .generic: return "account.delete.error.generic.message"
            }
        }
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { deleteError != nil },
            set: { newValue in
                if !newValue { deleteError = nil }
            }
        )
    }

    private var errorAlertTitleKey: LocalizedStringKey {
        switch deleteError {
        case .requiresRecentLogin: return "account.delete.error.requiresRecentLogin.title"
        case .generic, .none: return "common.error"
        }
    }
}

// MARK: - Save error alert

/// Identifiable wrapper around save errors so they drive a
/// `.alert(item:)` cleanly. Mirrors the previous
/// `EditProfileSheet.SaveErrorAlert` structure byte-for-byte.
private struct SaveErrorAlert: Identifiable {
    let id = UUID()
    let message: String

    init(error: Error) {
        if let domain = error as? UserProfileError {
            switch domain {
            case .notFound:
                self.message = NSLocalizedString(
                    "account.save.error.notFound", comment: ""
                )
            case .networkUnavailable:
                self.message = NSLocalizedString(
                    "account.save.error.network", comment: ""
                )
            case .permissionDenied:
                self.message = NSLocalizedString(
                    "account.save.error.permission", comment: ""
                )
            case .unknown(let detail):
                self.message = detail
            }
        } else if case PhotoUploadError.offline = error {
            self.message = NSLocalizedString("account.save.error.network", comment: "")
        } else if error is PhotoUploadError {
            self.message = NSLocalizedString("account.avatar.error.generic", comment: "")
        } else {
            self.message = error.localizedDescription
        }
    }
}

#if DEBUG
@MainActor
private func previewUpgradeServices(
    initialUser: AuthUser = .previewStub
) -> GuestUpgradeServices {
    GuestUpgradeServices(
        authService: AuthServiceMock(initialUser: initialUser),
        obtainAppleCredential: {
            .apple(idToken: "preview", rawNonce: "nonce", fullName: nil)
        },
        obtainGoogleCredential: {
            .google(idToken: "preview", accessToken: nil)
        }
    )
}

#Preview("Account view — no avatar") {
    NavigationStack {
        AccountView(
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
            authUser: .previewStub,
            guestUpgradeServices: previewUpgradeServices(),
            userProfileService: UserProfileServiceMock(),
            avatarUploadService: PhotoUploadServiceMock(),
            onSignOut: {},
            onDeleteAccount: {}
        )
    }
}

#Preview("Account view — with Google avatar URL") {
    NavigationStack {
        AccountView(
            profile: UserProfile(
                userID: "preview",
                firstName: "Andrei",
                lastName: "Prikhodko",
                countryCode: "RU",
                baseCurrencyCode: "RUB",
                avatarURL: URL(string: "https://lh3.googleusercontent.com/a/example.jpg"),
                privacyAcceptedAt: .now,
                createdAt: .now.addingTimeInterval(-86_400 * 90),
                updatedAt: .now
            ),
            authUser: .previewStub,
            guestUpgradeServices: previewUpgradeServices(),
            userProfileService: UserProfileServiceMock(),
            avatarUploadService: PhotoUploadServiceMock(),
            onSignOut: {},
            onDeleteAccount: {}
        )
    }
}

#Preview("Account view — guest") {
    NavigationStack {
        AccountView(
            profile: .anonymousDefault(userID: "preview_anon", countryCode: "KG"),
            authUser: .previewAnonymous,
            guestUpgradeServices: previewUpgradeServices(initialUser: .previewAnonymous),
            userProfileService: UserProfileServiceMock(),
            avatarUploadService: PhotoUploadServiceMock(),
            onSignOut: {},
            onDeleteAccount: {}
        )
    }
}
#endif
