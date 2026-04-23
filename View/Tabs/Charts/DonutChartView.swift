//
//  DonutChartView.swift
//  Coffee
//
//  Created by Andrei on 28.05.2025.
//

import SwiftUI
import Charts

@available(iOS 17.0, *)
struct DonutChartView: View {
    let items: [GroupedItem]
    let totalValue: Double
    let measure: ChartsTabView2.Measure

    @State private var selectedLabel: String?

    var body: some View {
        VStack {
            Chart(items) { item in
                SectorMark(
                    angle: .value("Value", item.value),
                    innerRadius: .ratio(0.6),
                    outerRadius: selectedLabel == item.label ? 175 : 150,
                    angularInset: 1
                )
                .foregroundStyle(item.color)
                .cornerRadius(6)
                .opacity(selectedLabel == nil || selectedLabel == item.label ? 1 : 0.4)
            }
            .chartAngleSelection(value: $selectedLabel)
            .frame(height: 220)
            .animation(.spring(), value: selectedLabel)

            if let selected = items.first(where: { $0.label == selectedLabel }) {
                Text(selected.label)
                    .font(.headline)
                Text(formattedValue(for: selected.value))
                    .font(.title2).bold()
            } else {
                Text(formattedValue(for: totalValue))
                    .font(.title2).bold()
            }
        }
        .padding()
    }

    private func formattedValue(for value: Double) -> String {
        switch measure {
        case .spent:  return String(format: "%.2f €", value)
        case .cups:   return "\(Int(value)) Cups"
        case .liters: return String(format: "%.1f L", value)
        }
    }
}




