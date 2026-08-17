import SwiftUI
import MapKit

/// Small map preview rendered inside the AddRecord form's place
/// section. Tappable surface — wraps it in a `NavigationLink` to push
/// `LocationDetailMapView` for the actual pick.
///
/// Post-C96 visual contract
/// ------------------------
///
/// - The map is the whole surface — no separate address row below.
///   Address (and POI name when known) lives in a small material
///   capsule **on top** of the map, top-leading. The capsule is
///   omitted when no place is set so an empty-state map reads as
///   "an empty map", not as "an empty card with a label".
/// - "Tap to choose" hint capsule and "Pick a place on the map"
///   placeholder string are both gone — the centred pin glyph plus
///   the surrounding `NavigationLink` chrome already telegraph
///   tappability without extra copy.
/// - When auto-detect is in flight (`isAutoDetecting == true`) the
///   capsule shows a small spinner + "Locating you…" so the user
///   knows the form is doing something on their behalf.
struct AddRecordMapPreview: View {

    let place: Location.Place?
    let fallbackCoordinates: Location.Coordinates
    /// `true` while `AddRecordViewModel.autoDetectInitialPlaceIfNeeded()`
    /// is fetching the device's coordinates / reverse-geocoding /
    /// snapping to a POI. Drives the "Locating you…" overlay so an
    /// empty `place` doesn't read as "auto-detect didn't run".
    var isAutoDetecting: Bool = false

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
        ZStack(alignment: .topLeading) {
            // C97.2 polish: 160pt → 320pt. Step 2 had ~280pt of empty
            // space below the preview before the indicator; doubling
            // the canvas turns the map into the page's hero element
            // (Apple Find My / Maps idiom — the map *is* the content,
            // not a thumbnail). Tested on iPhone 17 Pro at ~750pt
            // content area; 320pt = ~43% of the page.
            Map(position: .constant(cameraPosition), interactionModes: [])
                .frame(height: 320)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .allowsHitTesting(false)
                .overlay {
                    if place == nil && !isAutoDetecting {
                        // Subtle desaturate so the empty-state map
                        // doesn't compete with the rest of the form.
                        Color.app.background.opacity(0.35)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }

            // C100b teardrop pin — matches LocationDetailMapView so
            // the wizard preview and the full-screen picker read as
            // the same affordance.
            ZStack {
                Image(systemName: "mappin")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(place == nil ? Color.app.textTertiary : Color.app.brandPrimary)
                    .shadow(color: .black.opacity(0.25), radius: 3, x: 0, y: 1)
                    .offset(y: -15)
                Circle()
                    .fill(
                        (place == nil ? Color.app.textTertiary : Color.app.brandPrimary)
                            .opacity(0.4)
                    )
                    .frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)

            // Address / locating capsule overlays the top of the map.
            if isAutoDetecting && place == nil {
                locatingCapsule
                    .padding(AppSpacing.sm)
            } else if let place {
                addressCapsule(for: place)
                    .padding(AppSpacing.sm)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("addRecord.mapPreview")
    }

    /// Top-of-map material chip showing the resolved name (when
    /// known) and a single-line address. Two-line max so a long
    /// thoroughfare still fits on small screens; the user reads
    /// the full string in the detail map sheet anyway.
    ///
    /// C97.1 polish: dropped the leading `mappin.circle.fill` icon —
    /// the centred pin glyph on the map below already tells the
    /// user "this is a map row", and the icon on the capsule
    /// duplicated the same SF Symbol used by the section header
    /// (`mappin.and.ellipse`). Removing it lets the address text
    /// breathe and makes the capsule feel more like a label
    /// floating over the map than a separate row.
    ///
    /// C97.2 polish: bumped contrast — `.ultraThinMaterial` was
    /// translucent enough that a long address could disappear into
    /// the colour of the streets behind it (Paris green/blue).
    /// Switched to `.regularMaterial` for a denser scrim and pulled
    /// the address text from `textSecondary` to `textPrimary`
    /// (with `.medium` weight) so name + address read at the same
    /// visual weight against the map. Apple Maps "Suggested Places"
    /// cards over satellite view use the same trick.
    private func addressCapsule(for place: Location.Place) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let name = place.name, !name.isEmpty {
                Text(name)
                    .font(.app.footnote.weight(.semibold))
                    .foregroundStyle(Color.app.textPrimary)
                    .lineLimit(1)
            }
            Text(place.address)
                .font(.app.caption1.weight(.medium))
                .foregroundStyle(Color.app.textPrimary)
                .lineLimit(2)
        }
        .padding(.vertical, AppSpacing.xs)
        .padding(.horizontal, AppSpacing.sm)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var locatingCapsule: some View {
        HStack(spacing: AppSpacing.xs) {
            ProgressView()
                .controlSize(.small)
                .tint(Color.app.brandPrimary)
            Text("addRecord.place.locating")
                .font(.app.footnote.weight(.semibold))
                .foregroundStyle(Color.app.textSecondary)
        }
        .padding(.vertical, AppSpacing.xs)
        .padding(.horizontal, AppSpacing.sm)
        .background(.ultraThinMaterial, in: Capsule())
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

#Preview("Auto-detecting") {
    Form {
        AddRecordMapPreview(
            place: nil,
            fallbackCoordinates: Location.Coordinates(latitude: 51.5125, longitude: -0.1240),
            isAutoDetecting: true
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
