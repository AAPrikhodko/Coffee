import Foundation

/// Names the exact fields a wizard step is still missing (C121), so the
/// hint under the step badges reads "Step 1: add the drink and price"
/// instead of a generic "drink, size or price".
public enum AddRecordMissingFields {

    /// Mandatory fields of each wizard step, in on-screen order.
    public static let stepFields: [[AddRecordDraft.Field]] = [
        [.drinkType, .drinkSize, .priceAmount, .currency],
        [.date, .place],
        [.placeType]
    ]

    /// First step (0-based) with an invalid field and those fields in
    /// on-screen order; `nil` when nothing is missing.
    public static func firstIncomplete(
        invalid: Set<AddRecordDraft.Field>
    ) -> (stepIndex: Int, fields: [AddRecordDraft.Field])? {
        for (index, fields) in stepFields.enumerated() {
            let missing = fields.filter(invalid.contains)
            if !missing.isEmpty { return (index, missing) }
        }
        return nil
    }

    /// "Шаг 1: укажи напиток и цену." The list is joined by
    /// `ListFormatter`, so the conjunction follows the language.
    public static func hint(
        invalid: Set<AddRecordDraft.Field>,
        locale: Locale = .current
    ) -> String? {
        guard let (stepIndex, fields) = firstIncomplete(invalid: invalid) else { return nil }
        let formatter = ListFormatter()
        formatter.locale = locale
        let names = fields.map(name(of:))
        let list = formatter.string(from: names) ?? names.joined(separator: ", ")
        return String(localized: "addRecord.wizard.missing \(stepIndex + 1) \(list)")
    }

    private static func name(of field: AddRecordDraft.Field) -> String {
        switch field {
        case .drinkType:   return String(localized: "addRecord.wizard.missing.field.drinkType")
        case .drinkSize:   return String(localized: "addRecord.wizard.missing.field.drinkSize")
        case .priceAmount: return String(localized: "addRecord.wizard.missing.field.price")
        case .currency:    return String(localized: "addRecord.wizard.missing.field.currency")
        case .date:        return String(localized: "addRecord.wizard.missing.field.date")
        case .place:       return String(localized: "addRecord.wizard.missing.field.place")
        case .placeType:   return String(localized: "addRecord.wizard.missing.field.placeType")
        }
    }
}
