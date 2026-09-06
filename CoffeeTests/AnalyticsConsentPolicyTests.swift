import XCTest
@testable import Coffee

final class AnalyticsConsentPolicyTests: XCTestCase {

    // MARK: - Jurisdiction

    func test_requiresExplicitConsent_isTrueAcrossTheEEAAndUK() {
        for region in ["DE", "FR", "IE", "PL", "NO", "IS", "LI", "GB"] {
            XCTAssertTrue(
                AnalyticsConsentPolicy.requiresExplicitConsent(regionCode: region),
                "\(region) is covered by the GDPR or its UK equivalent"
            )
        }
    }

    func test_requiresExplicitConsent_isFalseElsewhere() {
        for region in ["US", "RU", "JP", "BR", "CH", "TR", "AU"] {
            XCTAssertFalse(
                AnalyticsConsentPolicy.requiresExplicitConsent(regionCode: region),
                "\(region) has no prior-consent requirement for analytics"
            )
        }
    }

    func test_requiresExplicitConsent_isCaseInsensitive() {
        XCTAssertTrue(AnalyticsConsentPolicy.requiresExplicitConsent(regionCode: "de"))
        XCTAssertTrue(AnalyticsConsentPolicy.requiresExplicitConsent(regionCode: "gB"))
    }

    /// An unreadable region must fall on the cautious side: the cost of
    /// asking someone who did not need to be asked is one screen, the
    /// cost of the reverse is an unlawful collection.
    func test_requiresExplicitConsent_treatsUnknownRegionAsCovered() {
        XCTAssertTrue(AnalyticsConsentPolicy.requiresExplicitConsent(regionCode: nil))
        XCTAssertTrue(AnalyticsConsentPolicy.requiresExplicitConsent(regionCode: ""))
    }

    func test_consentRequiredRegions_countsThirtyCountries() {
        // 27 EU + Iceland, Liechtenstein, Norway + the UK.
        XCTAssertEqual(AnalyticsConsentPolicy.consentRequiredRegions.count, 31)
    }

    // MARK: - Collection

    func test_collection_isOffUntilAnsweredWhereConsentIsRequired() {
        XCTAssertFalse(AnalyticsConsentPolicy.isCollectionEnabled(
            decision: nil, requiresExplicitConsent: true
        ))
    }

    /// Outside the EEA and the UK the same processing rests on
    /// legitimate interest, so silence means yes — with the Settings
    /// toggle as the way out.
    func test_collection_isOnUntilRefusedWhereConsentIsNotRequired() {
        XCTAssertTrue(AnalyticsConsentPolicy.isCollectionEnabled(
            decision: nil, requiresExplicitConsent: false
        ))
    }

    func test_collection_followsAnExplicitAnswerInEitherRegion() {
        for requiresConsent in [true, false] {
            XCTAssertTrue(AnalyticsConsentPolicy.isCollectionEnabled(
                decision: .granted, requiresExplicitConsent: requiresConsent
            ))
            XCTAssertFalse(AnalyticsConsentPolicy.isCollectionEnabled(
                decision: .denied, requiresExplicitConsent: requiresConsent
            ))
        }
    }

    // MARK: - Prompting

    func test_prompt_onlyWhenConsentIsRequiredAndUnanswered() {
        XCTAssertTrue(AnalyticsConsentPolicy.shouldPrompt(
            decision: nil, requiresExplicitConsent: true
        ))
        XCTAssertFalse(AnalyticsConsentPolicy.shouldPrompt(
            decision: nil, requiresExplicitConsent: false
        ))
    }

    func test_prompt_neverRepeatsAnAnsweredQuestion() {
        for decision in AnalyticsConsent.allCases {
            XCTAssertFalse(AnalyticsConsentPolicy.shouldPrompt(
                decision: decision, requiresExplicitConsent: true
            ), "\(decision) has already been answered")
        }
    }
}
