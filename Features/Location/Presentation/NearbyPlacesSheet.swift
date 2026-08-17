import SwiftUI

/// Medium sheet listing places the user can pin instead of the raw
/// coordinate under the centre pin.
///
/// Shown from `LocationDetailMapView` when the user taps "Choose
/// nearby" on the address card (C100b). Two sections, both sorted by
/// distance from the pin:
///
/// 1. **Your places** (C100c) — spots the user has logged before that
///    happen to be in view. First because "the usual" is by far the
///    most likely answer, and because picking one carries a known
///    address that works with no network.
/// 2. **Nearby** — whatever MapKit found around the viewport.
///
/// Section 1 is hidden when empty, which is most of the time; the
/// sheet then reads exactly as it did before.
struct NearbyPlacesSheet: View {

    let pois: [Location.NearbyPOI]
    let knownPlaces: [Location.Place]
    let pinCoordinates: Location.Coordinates
    let selectedPOIID: UUID?
    let onPick: (Location.NearbyPOI) -> Void
    let onPickKnown: (Location.Place) -> Void

    @Environment(\.dismiss) private var dismiss

    private var sortedPOIs: [(poi: Location.NearbyPOI, distanceMeters: Double)] {
        pois
            .map { (poi: $0, distanceMeters: pinCoordinates.distance(to: $0.coordinates)) }
            .sorted { $0.distanceMeters < $1.distanceMeters }
    }

    var body: some View {
        List {
            if !knownPlaces.isEmpty {
                Section {
                    ForEach(knownPlaces) { place in
                        Button {
                            onPickKnown(place)
                            dismiss()
                        } label: {
                            knownPlaceRow(place)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("location.nearby.yourPlaces.section")
                }
            }

            Section {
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
            } header: {
                // Only worth a header when there's another section to
                // tell it apart from — otherwise the navigation title
                // already says what this list is.
                if !knownPlaces.isEmpty {
                    Text("location.nearby.section")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("location.nearby.sheet.title")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func knownPlaceRow(_ place: Location.Place) -> some View {
        placeRow(
            glyph: AppIcon.clock.rawValue,
            title: place.name ?? place.address,
            subtitle: place.address,
            distanceMeters: pinCoordinates.distance(to: place.coordinates)
        )
    }

    private func row(_ entry: (poi: Location.NearbyPOI, distanceMeters: Double)) -> some View {
        placeRow(
            glyph: glyph(for: entry.poi.category),
            title: entry.poi.name,
            subtitle: entry.poi.address,
            distanceMeters: entry.distanceMeters
        )
        .accessibilityAddTraits(entry.poi.id == selectedPOIID ? [.isSelected] : [])
    }

    private func placeRow(
        glyph: String,
        title: String,
        subtitle: String,
        distanceMeters: Double
    ) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            Image(systemName: glyph)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.app.brandPrimary)
                .frame(width: 28, height: 28)
                .background(
                    Circle().fill(Color.app.brandPrimary.opacity(0.12))
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.app.body.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(2)
                Text(subtitle)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: AppSpacing.sm)
            Text(distanceLabel(meters: distanceMeters))
                .font(.app.caption1.weight(.medium))
                .foregroundStyle(Color.app.textTertiary)
                .monospacedDigit()
        }
        .padding(.vertical, AppSpacing.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func glyph(for category: Location.NearbyPOI.Category) -> String {
        switch category {
        case .cafe: return "cup.and.saucer.fill"
        case .bakery: return "fork.knife"
        case .other: return AppIcon.pinDrop.rawValue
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
            knownPlaces: [
                Location.Place(
                    name: "The usual",
                    coordinates: Location.Coordinates(latitude: 51.5124, longitude: -0.1241),
                    address: "9 Regular Rd",
                    cityName: "London",
                    countryCode: "GB",
                    placeTypeID: "cafe"
                )
            ],
            pinCoordinates: Location.Coordinates(latitude: 51.5125, longitude: -0.1240),
            selectedPOIID: nil,
            onPick: { _ in },
            onPickKnown: { _ in }
        )
    }
}
#endif
