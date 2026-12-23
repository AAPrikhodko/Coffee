import SwiftUI

/// "My world in coffee": visited countries in gold on a globe or a flat
/// map, with as many names, flags and numbers as fit calmly.
struct ShareMapCardView: View {

    let card: ShareMapCard
    let options: ShareMapCard.Options
    let geometry: ShareMapGeometry
    let globe: GlobeProjection
    var signature: ShareCardFooter.Signature?
    var theme: ShareCardTheme = .dark

    /// Where the globe is centred; the title is above, the facts below.
    static let mapMiddle = CGPoint(x: 180, y: 285)
    /// Names stay between the title and the facts.
    private var labelArea: CGRect {
        CGRect(x: 8, y: 128, width: 344, height: min(418, factsTop - 8) - 128)
    }

    static func initialGlobe(for card: ShareMapCard, geometry: ShareMapGeometry) -> GlobeProjection {
        // Whole countries, not only the cities in them.
        .fitting(
            .enclosing(card.cities.map(\.coordinates) + card.countries.flatMap { geometry.edges[$0.code] ?? [] }),
            halfWidth: 148,
            middle: mapMiddle
        )
    }

    private var world: WorldProjection {
        WorldProjection(
            points: card.visitedPoints(centers: geometry.centers),
            width: ShareCardStyle.size.width,
            // Up a little when many rows of flags need the room.
            middleY: min(245, factsTop - 114)
        )
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                draw(context)
            }
            if options.projection == .globe { topFade }
            title
                .padding(.top, 44)
                .padding(.horizontal, ShareCardStyle.margin)
            facts
                .padding(.horizontal, ShareCardStyle.margin)
                .padding(.bottom, Self.bottomMargin)
                .background { if options.projection == .globe { factsFade } }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .shareCardFrame(theme)
    }

    // MARK: - Text

    private var title: some View {
        ShareCardTitle(first: "share.map.title.first", second: "share.map.title.second", theme: theme)
    }

    private static let bottomMargin: CGFloat = 36
    private static let footerHeight: CGFloat = 30
    private static let numbersHeight: CGFloat = 60

    private var hasFlags: Bool { options.flags && !card.countries.isEmpty }

    /// Where the facts begin; the map and its names keep above it.
    private var factsTop: CGFloat {
        ShareCardStyle.size.height - Self.bottomMargin - Self.footerHeight - 24
            - (options.numbers ? Self.numbersHeight : 0)
            - (hasFlags ? FlagGrid(count: card.countries.count).height + 14 : 0)
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasFlags {
                flags
                    .padding(.bottom, 14)
            }
            if options.numbers {
                HStack(alignment: .top, spacing: 0) {
                    number(card.countries.count, String(localized: "share.map.countries \(card.countries.count)"))
                    number(card.cityCount, String(localized: "share.map.cities \(card.cityCount)"))
                    number(card.cupCount, String(localized: "share.map.cups \(card.cupCount)"), isLast: true)
                }
                .frame(height: Self.numbersHeight, alignment: .top)
            }
            ShareCardFooter(theme: theme, signature: options.name ? signature : nil)
                .frame(height: Self.footerHeight)
                .padding(.top, 24)
        }
    }

    private func number(_ value: Int, _ phrase: String, isLast: Bool = false) -> some View {
        ShareCardNumber(value: value, phrase: phrase, theme: theme, isLast: isLast)
    }

    /// Every flag, however many: they get smaller instead of being cut.
    struct FlagGrid {
        let size: CGFloat, perRow: Int, rowHeight: CGFloat, count: Int

        init(count: Int) {
            self.count = count
            (size, perRow, rowHeight) = switch count {
            case ...10: (22, 10, 30)
            case ...24: (18, 12, 25)
            case ...60: (15, 14, 21)
            case ...150: (10.5, 20, 15.5)
            default: (9.5, 22, 14)
            }
        }

        var rows: Int { (count + perRow - 1) / perRow }
        var height: CGFloat { CGFloat(rows) * rowHeight }
    }

    private var flags: some View {
        let grid = FlagGrid(count: card.countries.count)
        let cell = (ShareCardStyle.size.width - ShareCardStyle.margin * 2) / CGFloat(grid.perRow)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<grid.rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(card.countries.dropFirst(row * grid.perRow).prefix(grid.perRow)) { country in
                        Text(verbatim: country.flag)
                            .font(.system(size: grid.size))
                            .fixedSize()
                            .frame(width: cell, height: grid.rowHeight, alignment: .leading)
                    }
                }
            }
        }
    }

    private var topFade: some View {
        LinearGradient(
            stops: [.init(color: theme.background, location: 0.6), .init(color: theme.background.opacity(0), location: 1)],
            startPoint: .top, endPoint: .bottom
        )
        .frame(height: 175)
    }

    /// The globe dissolves right above the facts.
    private var factsFade: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [theme.background.opacity(0), theme.background], startPoint: .top, endPoint: .bottom)
                .frame(height: 64)
            theme.background
        }
        .padding(.top, -60)
    }

    // MARK: - Map

    private func draw(_ context: GraphicsContext) {
        let visited = Set(card.countries.map(\.code))
        let isGlobe = options.projection == .globe
        let world = world
        if isGlobe {
            let r = globe.radius
            context.fill(
                Path(ellipseIn: CGRect(x: globe.middle.x - r, y: globe.middle.y - r, width: r * 2, height: r * 2)),
                with: .color(theme.sea)
            )
        }
        for ring in geometry.rings {
            if !isGlobe, ring.code == "AQ" { continue }
            guard let points = isGlobe ? globe.outline(ring.vectors) : ring.points.map(world.place) else { continue }
            var path = Path()
            path.addLines(points)
            path.closeSubpath()
            context.fill(path, with: .color(visited.contains(ring.code) ? theme.gold : theme.land))
            context.stroke(path, with: .color(isGlobe ? theme.sea : theme.background), lineWidth: isGlobe ? 0.8 : 0.5)
        }
        drawPlaces(context, projection: isGlobe ? globe : world, isGlobe: isGlobe)
    }

    /// Box around a country's main land on the card.
    private func area(of code: String, _ projection: any ShareMapProjecting) -> CGRect {
        let ends = (geometry.edges[code] ?? []).compactMap(projection.point)
        guard let first = ends.first else { return .null }
        return ends.dropFirst().reduce(CGRect(origin: first, size: .zero)) {
            $0.union(CGRect(origin: $1, size: .zero))
        }
    }

    private func drawPlaces(_ context: GraphicsContext, projection: any ShareMapProjecting, isGlobe: Bool) {
        let isNamingCities = options.labels == .cities
        // Dots thin out as they multiply.
        let radius: CGFloat = card.cities.count <= ShareMapCard.maxLabels ? 3.6 : card.cities.count <= 40 ? 2.6 : 1.9
        let dots = card.cities.compactMap { projection.point($0.coordinates) }
        // Country names sit where the dots are, so it is one or the other.
        for dot in options.labels == .countries ? [] : dots.reversed() {
            let box = CGRect(x: dot.x - radius, y: dot.y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: box.insetBy(dx: -1.2, dy: -1.2)), with: .color(theme.mapInk))
            context.fill(Path(ellipseIn: box), with: .color(theme == .dark ? theme.onGold : .white))
        }

        let named: [(name: String, anchor: CGPoint, area: CGRect)]
        switch options.labels {
        case .none: return
        case .cities:
            named = card.cities.prefix(ShareMapCard.maxLabels).compactMap { city in
                projection.point(city.coordinates).map { (city.name, $0, .zero) }
            }
        case .countries:
            named = card.countries.prefix(ShareMapCard.maxLabels + 2).compactMap { country in
                geometry.centers[country.code].flatMap(projection.point).map { center in
                    (country.name, center, area(of: country.code, projection))
                }
            }
        }
        let areas = card.countries.map { area(of: $0.code, projection) }
        let size: CGFloat = isGlobe ? 12.5 : 10.5
        func text(_ name: String, _ color: Color) -> GraphicsContext.ResolvedText {
            context.resolve(Text(verbatim: name).font(ShareCardStyle.font(size, .bold)).foregroundStyle(color))
        }
        let items = named.map { place in
            let size = text(place.name, .white).measure(in: CGSize(width: 200, height: 40))
            // On the country when it is wide enough, beside it otherwise.
            let gap = isNamingCities ? 7 : place.area.width >= size.width * 0.7 ? 0 : place.area.width / 2 + 3
            // Beside its own country a name must not land on another gold one.
            let foreign = isNamingCities || gap == 0 ? [] : areas.filter { $0 != place.area }
            return MapLabelLayout.Item(anchor: place.anchor, size: size, gap: gap, foreign: foreign)
        }
        let frames = MapLabelLayout.frames(
            for: items, in: labelArea, obstacles: isNamingCities ? dots : []
        )
        for (place, frame) in zip(named, frames) {
            guard let frame else { continue }
            let middle = CGPoint(x: frame.midX, y: frame.midY)
            // A dark outline keeps the name readable on gold and on land.
            let outline = text(place.name, theme.background)
            for step in 0..<12 {
                let angle = Double(step) / 12 * 2 * .pi
                context.draw(outline, at: CGPoint(x: middle.x + cos(angle) * 1.5, y: middle.y + sin(angle) * 1.5))
            }
            context.draw(text(place.name, theme.mapInk), at: middle)
        }
    }
}
