import SwiftUI
import MapKit

/// Small map preview rendered inside the AddRecord form's place
/// section. Tappable surface — wraps it in a `NavigationLink` to push
/// `LocationDetailMapView` for the actual pick.
///
/// The preview is read-only (no gestures) and shows either:
/// - The current pin if one was selected (with the address line
///   underneath).
/// - A muted placeholder map centred on the form's fallback
///   coordinates with a "Tap to choose" hint.
struct AddRecordMapPreview: View {

    let place: Location.Place?
    let fallbackCoordinates: Location.Coordinates

    private var coordinates: Location.Coordinates {
        place?.coordinates ?? fallbackCoordinates
    }

    private var cameraPosition: MapCameraPosition {
        .region(MKCoordinateRegion(
            center: coordinates.clCoordinate,
            latitudinalMeters: 600,
            longitudinalMeters: 600
        ))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            ZStack {
                Map(position: .constant(cameraPosition), interactionModes: [])
                    .frame(height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .allowsHitTesting(false)
                    .overlay {
                        if place == nil {
                            Color.app.background.opacity(0.55)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }

                VStack(spacing: 0) {
                    Image(app: .pin)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(place == nil ? Color.app.textTertiary : Color.app.brandPrimary)
                        .shadow(color: .black.opacity(0.25), radius: 3, x: 0, y: 1)
                        .offset(y: -14)
                    Spacer().frame(height: 28)
                }
                .accessibilityHidden(true)

                if place == nil {
                    VStack(spacing: AppSpacing.xs) {
                        Image(app: .map)
                            .font(.system(size: 20))
                            .foregroundStyle(Color.app.textSecondary)
                        Text("addRecord.place.tapToChoose")
                            .font(.app.footnote.weight(.semibold))
                            .foregroundStyle(Color.app.textSecondary)
                    }
                    .padding(AppSpacing.sm)
                    .background(.ultraThinMaterial, in: Capsule())
                }
            }

            if let place {
                addressLine(for: place)
            } else {
                Text("addRecord.place.placeholder")
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textTertiary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("addRecord.mapPreview")
    }

    private func addressLine(for place: Location.Place) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.sm) {
            Image(app: .pin)
                .foregroundStyle(Color.app.brandPrimary)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                if let name = place.name, !name.isEmpty {
                    Text(name)
                        .font(.app.body.weight(.semibold))
                        .foregroundStyle(Color.app.textPrimary)
                        .lineLimit(1)
                }
                Text(place.address)
                    .font(.app.footnote)
                    .foregroundStyle(Color.app.textSecondary)
                    .lineLimit(2)
            }
        }
    }
}

#if DEBUG
#Preview("Empty preview") {
    Form {
        AddRecordMapPreview(
            place: nil,
            fallbackCoordinates: Location.Coordinates(latitude: 51.5125, longitude: -0.1240)
        )
    }
}

#Preview("Filled preview") {
    Form {
        AddRecordMapPreview(
            place: .fixture,
            fallbackCoordinates: Location.Coordinates(latitude: 51.5125, longitude: -0.1240)
        )
    }
}
#endif
