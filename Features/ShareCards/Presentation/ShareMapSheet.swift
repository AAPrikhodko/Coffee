import SwiftUI

struct ShareMapSheet: View {

    let card: ShareMapCard
    let geometryRepository: any CountryGeometryRepository
    var personName: String?
    var personPhotoURL: URL?

    @State private var geometry: ShareMapGeometry?
    @State private var options = ShareMapCard.Options(projection: .globe, labels: .none)
    @State private var globe = GlobeProjection(
        center: .init(latitude: 30, longitude: 15), radius: 215, middle: ShareMapCardView.mapMiddle
    )
    @State private var globeBeforeDrag: GlobeProjection?
    @State private var hasFailed = false
    @State private var theme = ShareCardTheme.dark
    @State private var personPhoto: UIImage?
    /// The globe has moved under a finger: no more hints.
    @State private var hasTurned = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ShareCardSheet(kind: .map, isReady: geometry != nil) {
            if let geometry {
                ShareMapCardView(card: card, options: options, geometry: geometry, globe: globe, signature: signature, theme: theme)
                    .highPriorityGesture(turning, including: options.projection == .globe ? .all : .subviews)
            } else {
                ZStack {
                    if hasFailed {
                        Text("share.card.failed").foregroundStyle(theme.muted)
                    } else {
                        ProgressView().tint(theme.gold)
                    }
                }
                .shareCardFrame(theme)
            }
        } overlay: {
            turnHint
        } controls: {
            controls
        }
        .task {
            guard geometry == nil else { return }
            do {
                let countries = try await geometryRepository.loadAll()
                let prepared = await Task.detached(priority: .userInitiated) {
                    ShareMapGeometry(countries: countries)
                }.value
                options = card.suggestedOptions(centers: prepared.centers)
                globe = ShareMapCardView.initialGlobe(for: card, geometry: prepared)
                geometry = prepared
                await showThatItTurns()
            } catch {
                hasFailed = !Task.isCancelled
            }
        }
        .task {
            guard let personPhotoURL else { return }
            personPhoto = try? await AvatarImageCache.shared.image(for: personPhotoURL)
        }
        .analyticsScreen(.shareMap)
    }

    private var controls: some View {
        VStack(spacing: AppSpacing.md) {
            Picker("share.map.projection", selection: $options.projection) {
                Text("share.map.projection.globe").tag(ShareMapCard.Projection.globe)
                Text("share.map.projection.world").tag(ShareMapCard.Projection.world)
            }
            .pickerStyle(.segmented)
            Picker("share.map.labels", selection: $options.labels) {
                Text("share.map.labels.countries").tag(ShareMapCard.Labels.countries)
                Text("share.map.labels.cities").tag(ShareMapCard.Labels.cities)
                Text("share.map.labels.none").tag(ShareMapCard.Labels.none)
            }
            .pickerStyle(.segmented)
            ShareCardThemePicker(theme: $theme)
            ShareCardSwitches(rows: switches)
        }
    }

    private var switches: [ShareCardSwitches.Row] {
        var rows: [ShareCardSwitches.Row] = [
            .init(id: "flags", title: "share.map.flags", isOn: $options.flags),
            .init(id: "numbers", title: "share.map.numbers", isOn: $options.numbers),
        ]
        if personName != nil {
            rows.append(.init(id: "name", title: "share.map.name", isOn: $options.name))
        }
        return rows
    }

    private var signature: ShareCardFooter.Signature? {
        personName.map { .init(name: $0, photo: personPhoto.map(Image.init(uiImage:))) }
    }

    /// A small mark in the corner until the first turn.
    private var turnHint: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear
            if geometry != nil, options.projection == .globe, !hasTurned {
                Image(systemName: "rotate.3d")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.black.opacity(0.5), in: Circle())
                    .padding(.trailing, AppSpacing.sm)
                    // On the map, clear of the title.
                    .padding(.top, 136 * ShareCardStyle.previewScale)
                    .transition(.opacity)
                    .accessibilityLabel(Text("share.map.turnHint"))
            }
        }
        .animation(.easeOut(duration: 0.3), value: hasTurned)
        .allowsHitTesting(false)
    }

    /// The globe sways once to the side and back, which says "I turn"
    /// without words.
    private func showThatItTurns() async {
        guard options.projection == .globe, !reduceMotion else { return }
        try? await Task.sleep(for: .seconds(0.6))
        let start = globe, began = Date.now, duration = 1.8
        while !Task.isCancelled, !hasTurned, options.projection == .globe {
            let progress = Date.now.timeIntervalSince(began) / duration
            guard progress < 1 else { break }
            // Starts and ends at rest, farthest in the middle.
            globe = start.turned(by: CGSize(width: -55 * (1 - cos(progress * 2 * .pi)) / 2, height: 0))
            try? await Task.sleep(for: .milliseconds(16))
        }
        if !hasTurned { globe = start }
    }

    private var turning: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .local)
            .onChanged { value in
                hasTurned = true
                let start = globeBeforeDrag ?? globe
                globeBeforeDrag = start
                globe = start.turned(by: value.translation)
            }
            .onEnded { _ in globeBeforeDrag = nil }
    }
}
