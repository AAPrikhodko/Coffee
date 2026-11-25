import SwiftUI

extension EnvironmentValues {
    /// Set by Home from its live base currency and FX snapshot, so the
    /// achievement tiles and sheets it presents can quote Big Spender's
    /// threshold in that currency without threading it through each.
    @Entry var bigSpenderDisplay: BigSpenderDisplay = .anchorOnly
}
