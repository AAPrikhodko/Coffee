import SwiftUI

/// Medium sheet listing cafes / bakeries near the centre pin.
///
/// Shown from `LocationDetailMapView` when the user taps
/// "Choose nearby" on the address card (C100b). Rows are sorted
/// by distance from the current pin; tap picks a POI and dismisses.
struct NearbyPlacesSheet: View {

    let pois: [Location.NearbyPOI]
    let pinCoordinates: Location.Coordinates
    let selectedPOIID: UUID?
    let onPick: (Location.NearbyPOI) -> Void

    @Environment(\.dismiss) private var dismiss

    private var sortedPOIs: [(poi: Location.NearbyPOI, distanceMeters: Double)] {
        pois
            .map { (poi: $0, distanceMeters: pinCoordinates.distance(to: $0.coordinates)) }
            .sorted { $0.distanceMeters < $1.distanceMeters }
    }

    var body: some View {
        List {
            ForEach(sortedPOIs, id: \.poi.id) { entry in
                Button {
                    onPick(entry.poi)
                    dismiss()
                } label: {
                    row(entry)
                }
                .buttonStyle(.plain)
                .listRowBackground(
                    entry.poi.id == selectedPOIID
                        ? Color.app.brandPrimary.opacity(0.12)
                        : nil
                )
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("location.nearby.sheet.title")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ entry: (poi: Location.NearbyPOI, distanceMeters: Double)) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            Image(systemName: glyph(for: entry.poi.category))
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .frame(width: 28, height: 28)
                .background(
                    Circle().fill(Color.app.brandPrimary.opacity(0.12))
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.poi.name)
                    .font(.app.body.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(2)
                Text(entry.poi.address)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: AppSpacing.sm)
            Text(distanceLabel(meters: entry.distanceMeters))
                .font(.app.caption1.weight(.medium))
                .foregroundStyle(Color.app.textTertiary)
                .monospacedDigit()
        }
        .padding(.vertical, AppSpacing.xs)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(entry.poi.id == selectedPOIID ? [.isSelected] : [])
    }

    private func glyph(for category: Location.NearbyPOI.Category) -> String {
        switch category {
        case .cafe: return "cup.and.saucer.fill"
        case .bakery: return "fork.knife"
        case .other: return "mappin"
        }
    }

    private func distanceLabel(meters: Double) -> String {
        if meters < 1_000 {
            return String(format: "%.0f m", meters)
        }
        return String(format: "%.1f km", meters / 1_000)
    }
}

#if DEBUG
#Preview("Nearby places") {
    NavigationStack {
        NearbyPlacesSheet(
            pois: [
                Location.NearbyPOI(
                    name: "Snap Cafe",
                    category: .cafe,
                    coordinates: Location.Coordinates(latitude: 51.5126, longitude: -0.1240),
                    address: "1 Test St",
                    cityName: "London",
                    countryCode: "GB"
                )
            ],
            pinCoordinates: Location.Coordinates(latitude: 51.5125, longitude: -0.1240),
            selectedPOIID: nil,
            onPick: { _ in }
        )
    }
}
#endif
