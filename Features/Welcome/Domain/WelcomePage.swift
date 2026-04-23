import Foundation
import SwiftUI

/// Copy and artwork metadata for a single onboarding page.
///
/// Instances are built on the fly by `WelcomeStateMachine.pages` so that the
/// order and length of the onboarding sequence is data-driven — adding or
/// reordering pages requires no view changes.
///
/// Not `Sendable` because `LocalizedStringKey` is not `Sendable`. This value
/// is only ever read from the main actor (the onboarding view), so cross-actor
/// transfer is not a concern.
public struct WelcomePage: Identifiable, Equatable {
    public let id: Int
    public let icon: AppIcon
    public let tint: Color
    public let titleKey: LocalizedStringKey
    public let descriptionKey: LocalizedStringKey

    public init(
        id: Int,
        icon: AppIcon,
        tint: Color,
        titleKey: LocalizedStringKey,
        descriptionKey: LocalizedStringKey
    ) {
        self.id = id
        self.icon = icon
        self.tint = tint
        self.titleKey = titleKey
        self.descriptionKey = descriptionKey
    }

    public static func == (lhs: WelcomePage, rhs: WelcomePage) -> Bool {
        lhs.id == rhs.id && lhs.icon == rhs.icon
    }
}
