import SwiftUI

extension AchievementCatalogEntry {
    /// What it takes to earn the badge, shared by the grid tile and the
    /// detail sheet. Big Spender's threshold is quoted in the user's
    /// currency; every other condition is static copy.
    func conditionText(bigSpender display: BigSpenderDisplay) -> Text {
        guard id == .bigSpender else { return Text(LocalizedStringKey(descriptionKey)) }
        let threshold = display.formatted(anchorAmount: AchievementEvaluator.bigSpenderThreshold)
        return Text("achievements.bigSpender.description.amount \(threshold)")
    }
}
