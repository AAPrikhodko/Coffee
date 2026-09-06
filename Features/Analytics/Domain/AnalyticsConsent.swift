import Foundation

/// What the user answered when asked about usage analytics.
///
/// The absence of a value is meaningful and is modelled as `nil` at the
/// call sites rather than a third case: "has not been asked" resolves
/// differently depending on where the user is, and folding it into this
/// enum would invite call sites to treat it as a decision.
public enum AnalyticsConsent: String, Sendable, Equatable, CaseIterable {
    case granted
    case denied
}

/// Decides whether analytics may run, from two inputs: what the user
/// answered, and whether the law where they are requires them to be
/// asked at all.
///
/// The split is deliberate. Under the GDPR (and the UK's version of it)
/// analytics that profiles a user needs freely given consent up front,
/// so collection stays off until they say yes. Everywhere else the same
/// processing rests on legitimate interest, which permits collection by
/// default but obliges us to offer a way out — hence the Settings
/// toggle, which exists for everyone regardless of region.
///
/// This mirrors what `web/privacy.html` promises in writing. Change the
/// behaviour here and the published policy becomes a lie.
public enum AnalyticsConsentPolicy {

    /// The 31 countries where we ask first: the 27 EU member states,
    /// the three non-EU EEA states (Iceland, Liechtenstein, Norway),
    /// and the United Kingdom.
    ///
    /// Switzerland is deliberately absent — the revised FADP has no
    /// prior-consent requirement for analytics of this kind.
    public static let consentRequiredRegions: Set<String> = [
        // EU
        "AT", "BE", "BG", "HR", "CY", "CZ", "DK", "EE", "FI", "FR",
        "DE", "GR", "HU", "IE", "IT", "LV", "LT", "LU", "MT", "NL",
        "PL", "PT", "RO", "SK", "SI", "ES", "SE",
        // EEA, non-EU
        "IS", "LI", "NO",
        // United Kingdom
        "GB"
    ]

    /// Whether the user must be asked before anything is collected.
    ///
    /// An unknown region counts as "ask" on purpose: guessing wrong in
    /// that direction costs us one screen and some data, guessing wrong
    /// in the other direction is an unlawful collection.
    ///
    /// The region comes from the device's Region setting, not from GPS
    /// or the network. That is imprecise — someone in Berlin with their
    /// iPhone set to the United States will not be asked — but the
    /// alternatives are worse: an IP lookup means shipping the address
    /// to a third party before consent exists, and the location
    /// permission may itself have been declined.
    public static func requiresExplicitConsent(regionCode: String?) -> Bool {
        guard let regionCode, !regionCode.isEmpty else { return true }
        return consentRequiredRegions.contains(regionCode.uppercased())
    }

    /// Whether Firebase Analytics may collect right now.
    public static func isCollectionEnabled(
        decision: AnalyticsConsent?,
        requiresExplicitConsent: Bool
    ) -> Bool {
        switch decision {
        case .granted: return true
        case .denied:  return false
        case nil:      return !requiresExplicitConsent
        }
    }

    /// Whether the onboarding wizard should show the consent step.
    ///
    /// Only once, and only where consent is required — a user who has
    /// already answered is never asked again, and one who opted out via
    /// Settings is not re-prompted on the next fresh install of the
    /// wizard either, because the answer outlives the flow.
    public static func shouldPrompt(
        decision: AnalyticsConsent?,
        requiresExplicitConsent: Bool
    ) -> Bool {
        decision == nil && requiresExplicitConsent
    }
}
