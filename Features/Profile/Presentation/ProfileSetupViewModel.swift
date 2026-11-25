import Foundation
import Observation
import SwiftUI

/// Coordinates the 3-step extended-registration wizard.
///
/// Owns:
/// - The mutable `UserProfileDraft` shared between all three steps.
/// - Current step index + navigation rules (cannot advance if the
///   current step has invalid required fields).
/// - Submission state (`isSubmitting`, `topLevelError`).
///
/// The view model intentionally does *not* own the wizard's navigation
/// stack — SwiftUI's `TabView(.page)` renders all three steps and reacts
/// to `currentStep`. That keeps the model easy to unit-test (state
/// transitions are pure) and avoids NavigationPath gymnastics.
@MainActor
@Observable
public final class ProfileSetupViewModel {

    // MARK: - Steps

    public enum Step: Int, CaseIterable, Sendable {
        case avatarName = 0
        case countryCurrency = 1
        case consent = 2

        public var number: Int { rawValue + 1 }

        public static let total: Int = allCases.count

        /// Fields that block advancing past this step.
        public var requiredFields: Set<UserProfileDraft.Field> {
            switch self {
            case .avatarName:      return [.firstName]
            case .countryCurrency: return [.country, .currency]
            case .consent:         return [.privacy]
            }
        }
    }

    // MARK: - Dependencies

    private let userID: String
    private let profileService: UserProfileService
    private let avatarUploadService: any AvatarUploadService
    private let onCompleted: (@MainActor (UserProfile) -> Void)?

    // MARK: - Public observable state

    public var draft: UserProfileDraft
    public private(set) var currentStep: Step = .avatarName
    public private(set) var isSubmitting: Bool = false
    public private(set) var topLevelError: UserProfileError?

    /// `true` once the user has tapped a currency in the picker. While
    /// `false`, changing the country auto-updates the currency to match
    /// the country's typical ISO 4217 code. After the first manual pick
    /// we treat the currency as user-owned and never rewrite it silently.
    private var hasManuallyPickedCurrency: Bool = false

    // MARK: - Init

    public init(
        userID: String,
        profileService: UserProfileService,
        avatarUploadService: any AvatarUploadService = PhotoUploadServiceMock(),
        initialDraft: UserProfileDraft = .init(),
        onCompleted: (@MainActor (UserProfile) -> Void)? = nil
    ) {
        self.userID = userID
        self.profileService = profileService
        self.avatarUploadService = avatarUploadService
        self.draft = Self.seeded(initialDraft)
        self.onCompleted = onCompleted
    }

    /// Fills blanks with locale-driven guesses so the wizard does not
    /// open completely empty. Anything the caller already provided
    /// wins over the auto-detected values.
    private static func seeded(_ base: UserProfileDraft) -> UserProfileDraft {
        var draft = base
        if draft.countryCode.isEmpty, let auto = CountryCatalog.autoDetect() {
            draft.countryCode = auto.code
        }
        if draft.currencyCode.isEmpty, !draft.countryCode.isEmpty,
           let auto = CurrencyCatalog.currency(forCountry: draft.countryCode) {
            draft.currencyCode = auto.code
        }
        return draft
    }

    // MARK: - Derived state

    public var progressFraction: Double {
        Double(currentStep.rawValue + 1) / Double(Step.total)
    }

    public var isOnFirstStep: Bool { currentStep == .avatarName }
    public var isOnLastStep: Bool { currentStep == .consent }

    /// `true` when the user can advance past the current step.
    public var canAdvance: Bool {
        draft.invalidFields.isDisjoint(with: currentStep.requiredFields)
    }

    /// Primary CTA title — "Continue" on intermediate steps, "Complete" on last.
    public var primaryActionTitle: LocalizedStringKey {
        isOnLastStep ? "profile.action.complete" : "profile.action.continue"
    }

    // MARK: - Intents — draft mutations

    /// Updates the selected country and, unless the user has already picked
    /// a currency from the picker, syncs the currency to the country's
    /// default ISO 4217 code.
    public func setCountry(_ code: String) {
        draft.countryCode = code
        guard !hasManuallyPickedCurrency,
              let matched = CurrencyCatalog.currency(forCountry: code) else {
            return
        }
        draft.currencyCode = matched.code
    }

    public func setCurrency(_ code: String) {
        draft.currencyCode = code
        hasManuallyPickedCurrency = true
    }

    public func setAvatar(_ data: Data?) {
        draft.avatarImageData = data
    }

    public func togglePrivacy() {
        draft.hasAcceptedPrivacy.toggle()
    }

    public func dismissTopLevelError() {
        topLevelError = nil
    }

    // MARK: - Intents — navigation

    public func goNext() async {
        guard canAdvance else { return }
        if isOnLastStep {
            await submit()
            return
        }
        if let next = Step(rawValue: currentStep.rawValue + 1) {
            withAnimation { currentStep = next }
        }
    }

    public func goBack() {
        guard !isOnFirstStep, let prev = Step(rawValue: currentStep.rawValue - 1) else {
            return
        }
        withAnimation { currentStep = prev }
    }

    // MARK: - Intents — submission

    public func submit() async {
        guard draft.isValid, let profile = draft.build(userID: userID) else {
            return
        }
        isSubmitting = true
        defer { isSubmitting = false }

        let uploadedAvatar = await uploadPickedAvatar()
        let toSave = uploadedAvatar.map { profile.withAvatarURL($0, updatedAt: profile.updatedAt) } ?? profile

        do {
            let saved = try await profileService.saveProfile(toSave)
            onCompleted?(saved)
        } catch {
            if let uploadedAvatar { try? await avatarUploadService.delete(url: uploadedAvatar) }
            topLevelError = (error as? UserProfileError) ?? .unknown(String(describing: error))
        }
    }

    /// Best-effort: a photo that fails to upload must not hold up
    /// registration. The profile then keeps the provider photo (if any)
    /// and the user can set one later from Account.
    private func uploadPickedAvatar() async -> URL? {
        guard let data = draft.avatarImageData,
              let url = try? await avatarUploadService.uploadAvatar(
                  jpegData: data,
                  userID: userID,
                  avatarID: UUID()
              ) else { return nil }
        AvatarImageCache.shared.store(data, for: url)
        return url
    }
}
