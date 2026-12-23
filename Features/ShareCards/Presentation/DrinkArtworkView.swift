import SwiftUI

/// Which cup is drawn on a share card without a photo. One picture per
/// catalog drink; a person's own drink gets `house`.
public enum DrinkArtwork: String, CaseIterable, Sendable {
    case espresso, americano, cappuccino, latte, macchiato, flatWhite, mocha, cortado
    case house

    public init(drinkTypeID: String) {
        self = DrinkArtwork(rawValue: drinkTypeID) ?? .house
    }
}

/// A cup seen from above, drawn in code so it stays sharp at any size
/// (the catalog icons come from different sets and blur when large).
/// All drinks share one scene: table, saucer, cup, light from the top
/// left. Only the cup, the coffee and the pattern on it change.
struct DrinkArtworkView: View {

    let artwork: DrinkArtwork

    var body: some View {
        let style = Style.of(artwork)
        Canvas { context, size in
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(
                    Gradient(colors: [style.table.0, style.table.1]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: size.width, y: size.height)
                )
            )
            // The scene is drawn in a square of ±1 around the centre.
            let unit = min(size.width, size.height) / 2
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: unit, y: unit)
            Self.drawSaucer(context)
            context.scaleBy(x: 1.14, y: 1.14)
            Self.drawCup(context, style: style)
            var coffee = context
            coffee.scaleBy(x: style.coffee, y: style.coffee)
            Self.drawCoffee(coffee, style: style)
            coffee.clip(to: Self.circle(1))
            Self.drawPattern(coffee, artwork: artwork, style: style)
            Self.drawShine(coffee)
        }
        .accessibilityHidden(true)
    }

    // MARK: - Scene

    private struct Style {
        var table: (Color, Color)
        var cup: CGFloat = 0.5
        var coffee: CGFloat = 0.42
        var glass = false
        var liquid: (Color, Color)
        var foam = Color(hex: 0xFFF3E0)

        static func of(_ artwork: DrinkArtwork) -> Style {
            switch artwork {
            case .espresso:
                Style(table: (Color(hex: 0xC98F5E), Color(hex: 0x9A6138)), cup: 0.42, coffee: 0.335,
                      liquid: (Color(hex: 0x7A431C), Color(hex: 0x32180A)), foam: Color(hex: 0xC98A48))
            case .americano:
                Style(table: (Color(hex: 0x8FA39A), Color(hex: 0x5F776E)), cup: 0.54, coffee: 0.46,
                      liquid: (Color(hex: 0x54301A), Color(hex: 0x1F0F07)), foam: Color(hex: 0xA8713F))
            case .cappuccino:
                Style(table: (Color(hex: 0xD9A06B), Color(hex: 0xB27242)), cup: 0.52, coffee: 0.44,
                      liquid: (Color(hex: 0xB87843), Color(hex: 0x8A5128)))
            case .latte:
                Style(table: (Color(hex: 0x9DB0B8), Color(hex: 0x6B838E)), cup: 0.55, coffee: 0.47,
                      liquid: (Color(hex: 0xC48A56), Color(hex: 0x9A6236)))
            case .macchiato:
                Style(table: (Color(hex: 0xC97F63), Color(hex: 0x9C5540)), cup: 0.43, coffee: 0.345,
                      liquid: (Color(hex: 0x7F4820), Color(hex: 0x3D1E0D)))
            case .flatWhite:
                Style(table: (Color(hex: 0x86AFA9), Color(hex: 0x56827D)), cup: 0.5, coffee: 0.42,
                      liquid: (Color(hex: 0xB37441), Color(hex: 0x834C25)))
            case .mocha:
                Style(table: (Color(hex: 0xB98A86), Color(hex: 0x86595A)), cup: 0.53, coffee: 0.45,
                      liquid: (Color(hex: 0x7D4A2F), Color(hex: 0x4A2818)))
            case .cortado:
                Style(table: (Color(hex: 0xD8B27A), Color(hex: 0xB1864B)), cup: 0.42, coffee: 0.365, glass: true,
                      liquid: (Color(hex: 0xB97A45), Color(hex: 0x8B5229)))
            case .house:
                Style(table: (Color(hex: 0xB99C7C), Color(hex: 0x8A6A4A)),
                      liquid: (Color(hex: 0xA56937), Color(hex: 0x6E3F1E)))
            }
        }
    }

    private static func circle(_ radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    /// Light falls from the top left on everything round.
    private static func lit(_ radius: CGFloat, _ colors: [Color]) -> GraphicsContext.Shading {
        .linearGradient(
            Gradient(colors: colors),
            startPoint: CGPoint(x: -radius * 0.7, y: -radius * 0.7),
            endPoint: CGPoint(x: radius * 0.7, y: radius * 0.7)
        )
    }

    private static func shadow(_ context: GraphicsContext, _ path: Path, offset: CGFloat, blur: CGFloat, opacity: Double) {
        var context = context
        context.addFilter(.blur(radius: blur))
        context.translateBy(x: offset, y: offset * 1.3)
        context.fill(path, with: .color(Color(hex: 0x2A1408).opacity(opacity)))
    }

    private static func drawSaucer(_ context: GraphicsContext) {
        shadow(context, circle(0.8), offset: 0.05, blur: 0.06, opacity: 0.42)
        context.fill(circle(0.8), with: lit(0.8, [Color(hex: 0xFFFDF8), Color(hex: 0xE6D8C4)]))
        context.fill(circle(0.755), with: lit(0.755, [Color(hex: 0xF1E6D6), Color(hex: 0xFBF4E9)]))
        context.fill(circle(0.6), with: lit(0.6, [Color(hex: 0xE3D4BF), Color(hex: 0xF6ECDE)]))
        context.fill(circle(0.585), with: lit(0.585, [Color(hex: 0xF4EADC), Color(hex: 0xEADDCB)]))
    }

    private static func drawCup(_ context: GraphicsContext, style: Style) {
        let r = style.cup
        shadow(context, circle(r), offset: 0.055, blur: 0.05, opacity: 0.38)
        if style.glass {
            context.fill(circle(r), with: lit(r, [Color(hex: 0xFFFFFF).opacity(0.95), Color(hex: 0xD9CDBB).opacity(0.9)]))
            context.stroke(circle(r - 0.006), with: .color(.white.opacity(0.9)), lineWidth: 0.012)
            context.fill(circle(style.coffee + 0.018), with: .color(Color(hex: 0x7A4A28).opacity(0.35)))
            return
        }
        // The handle points to the bottom right, like for a right hand.
        var handle = context
        handle.rotate(by: .degrees(38))
        let grip = Path(roundedRect: CGRect(x: r - 0.06, y: -0.07, width: 0.29, height: 0.14), cornerRadius: 0.07)
        shadow(handle, grip, offset: 0.03, blur: 0.03, opacity: 0.35)
        handle.fill(grip, with: .linearGradient(
            Gradient(colors: [Color(hex: 0xFFFFFF), Color(hex: 0xDCCDB7)]),
            startPoint: CGPoint(x: r, y: -0.07), endPoint: CGPoint(x: r, y: 0.07)
        ))
        context.fill(circle(r), with: lit(r, [Color(hex: 0xFFFFFF), Color(hex: 0xE4D6C2)]))
        // Inner wall: the shaded side faces the light.
        context.fill(circle(r - 0.028), with: lit(r, [Color(hex: 0xCDBBA2), Color(hex: 0xFFFAF2)]))
    }

    /// From here on the coffee surface is the unit circle.
    private static func drawCoffee(_ context: GraphicsContext, style: Style) {
        context.fill(circle(1), with: .radialGradient(
            Gradient(colors: [style.liquid.0, style.liquid.0, style.liquid.1]),
            center: .zero, startRadius: 0, endRadius: 1
        ))
        context.stroke(circle(0.975), with: .color(style.foam.opacity(0.45)), lineWidth: 0.05)
    }

    private static func drawShine(_ context: GraphicsContext) {
        var shine = context
        shine.addFilter(.blur(radius: 0.035))
        var arc = Path()
        arc.addArc(center: .zero, radius: 0.84, startAngle: .degrees(198), endAngle: .degrees(246), clockwise: false)
        shine.stroke(arc, with: .color(.white.opacity(0.42)), style: StrokeStyle(lineWidth: 0.07, lineCap: .round))
        // The cup wall throws a soft shadow on the coffee.
        var wall = context
        wall.addFilter(.blur(radius: 0.06))
        wall.stroke(circle(1.03, x: 0.05, y: 0.06), with: .color(Color(hex: 0x2A1408).opacity(0.4)), lineWidth: 0.1)
    }

    // MARK: - Patterns

    private static func drawPattern(_ context: GraphicsContext, artwork: DrinkArtwork, style: Style) {
        switch artwork {
        case .espresso: crema(context, color: style.foam, strength: 1)
        case .americano: crema(context, color: style.foam, strength: 0.45)
        case .cappuccino:
            pour(context, heart(scale: 0.62, y: 0.02), color: style.foam)
            cocoa(context)
        case .latte: rosetta(context, color: style.foam)
        case .macchiato:
            crema(context, color: Color(hex: 0xB97A40), strength: 0.8)
            pour(context, circle(0.5), color: style.foam)
            var swirl = context
            swirl.addFilter(.blur(radius: 0.03))
            swirl.stroke(circle(0.27, x: 0.04, y: 0.03), with: .color(Color(hex: 0xDDB98C).opacity(0.8)), lineWidth: 0.05)
        case .flatWhite: tulip(context, color: style.foam)
        case .mocha: mocha(context, cream: style.foam)
        case .cortado: pour(context, heart(scale: 0.45, y: 0.05), color: style.foam)
        case .house: pour(context, heart(scale: 0.52, y: 0.02), color: style.foam)
        }
    }

    /// Milk poured on coffee: the edge melts a little, the middle is clean.
    private static func pour(_ context: GraphicsContext, _ path: Path, color: Color) {
        var halo = context
        halo.addFilter(.blur(radius: 0.045))
        halo.stroke(path, with: .color(color.opacity(0.5)), lineWidth: 0.07)
        context.fill(path, with: .color(color))
    }

    private static func heart(scale: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0.95))
        p.addCurve(to: CGPoint(x: -0.95, y: -0.25), control1: CGPoint(x: -0.25, y: 0.6), control2: CGPoint(x: -0.95, y: 0.35))
        p.addCurve(to: CGPoint(x: 0, y: -0.45), control1: CGPoint(x: -0.95, y: -0.95), control2: CGPoint(x: -0.15, y: -0.95))
        p.addCurve(to: CGPoint(x: 0.95, y: -0.25), control1: CGPoint(x: 0.15, y: -0.95), control2: CGPoint(x: 0.95, y: -0.95))
        p.addCurve(to: CGPoint(x: 0, y: 0.95), control1: CGPoint(x: 0.95, y: 0.35), control2: CGPoint(x: 0.25, y: 0.6))
        p.closeSubpath()
        return p.applying(CGAffineTransform(translationX: x, y: y).scaledBy(x: scale, y: scale))
    }

    /// A crescent with drooping ends, the building block of both the
    /// tulip and the rosetta.
    private static func petal(width: CGFloat, height: CGFloat, y: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: y - height * 0.35))
        p.addCurve(to: CGPoint(x: width, y: y - height * 0.95), control1: CGPoint(x: width * 0.3, y: y - height * 0.35), control2: CGPoint(x: width * 0.75, y: y - height * 0.6))
        p.addCurve(to: CGPoint(x: 0, y: y + height * 0.55), control1: CGPoint(x: width * 1.12, y: y - height * 0.2), control2: CGPoint(x: width * 0.45, y: y + height * 0.5))
        p.addCurve(to: CGPoint(x: -width, y: y - height * 0.95), control1: CGPoint(x: -width * 0.45, y: y + height * 0.5), control2: CGPoint(x: -width * 1.12, y: y - height * 0.2))
        p.addCurve(to: CGPoint(x: 0, y: y - height * 0.35), control1: CGPoint(x: -width * 0.75, y: y - height * 0.6), control2: CGPoint(x: -width * 0.3, y: y - height * 0.35))
        p.closeSubpath()
        return p
    }

    private static func tulip(_ context: GraphicsContext, color: Color) {
        pour(context, petal(width: 0.66, height: 0.36, y: 0.38), color: color)
        pour(context, petal(width: 0.54, height: 0.32, y: 0.06), color: color)
        pour(context, heart(scale: 0.3, y: -0.38), color: color)
    }

    private static func rosetta(_ context: GraphicsContext, color: Color) {
        let widths: [CGFloat] = [0.44, 0.58, 0.63, 0.58, 0.48, 0.35]
        for (index, width) in widths.enumerated() {
            pour(context, petal(width: width, height: 0.155, y: 0.62 - CGFloat(index) * 0.19), color: color)
        }
        pour(context, heart(scale: 0.19, y: -0.6), color: color)
        var stem = Path()
        stem.move(to: CGPoint(x: 0, y: -0.5))
        stem.addLine(to: CGPoint(x: 0, y: 0.84))
        context.stroke(stem, with: .color(color), style: StrokeStyle(lineWidth: 0.035, lineCap: .round))
    }

    /// Golden foam that gathers at the edge, with fine bubbles.
    private static func crema(_ context: GraphicsContext, color: Color, strength: Double) {
        var ring = context
        ring.addFilter(.blur(radius: 0.09))
        ring.stroke(circle(0.86), with: .color(color.opacity(0.95 * strength)), lineWidth: 0.26)
        var swirl = context
        swirl.addFilter(.blur(radius: 0.05))
        for (radius, start, length) in [(0.6, 20.0, 150.0), (0.42, 200.0, 130.0), (0.24, 60.0, 170.0)] {
            var arc = Path()
            arc.addArc(center: .zero, radius: radius, startAngle: .degrees(start), endAngle: .degrees(start + length), clockwise: false)
            swirl.stroke(arc, with: .color(color.opacity(0.5 * strength)), style: StrokeStyle(lineWidth: 0.09, lineCap: .round))
        }
        for index in 0..<46 {
            // Golden-angle spread: even, and the same on every render.
            let angle = Double(index) * 2.399963
            let distance = 0.62 + 0.32 * Double((index * 37) % 46) / 46
            let radius = 0.007 + 0.012 * CGFloat((index * 13) % 7) / 7
            context.fill(
                circle(radius, x: cos(angle) * distance, y: sin(angle) * distance),
                with: .color(Color(hex: 0xF0C48A).opacity(0.7 * strength))
            )
        }
    }

    private static func cocoa(_ context: GraphicsContext) {
        for index in 0..<90 {
            let angle = Double(index) * 2.399963
            let distance = 0.92 * (Double(index) / 90).squareRoot()
            context.fill(
                circle(0.006 + 0.008 * CGFloat((index * 11) % 5) / 5, x: cos(angle) * distance, y: sin(angle) * distance),
                with: .color(Color(hex: 0x5A2E14).opacity(0.5))
            )
        }
    }

    /// Whipped cream spiral under chocolate lines.
    private static func mocha(_ context: GraphicsContext, cream: Color) {
        pour(context, circle(0.66), color: cream)
        var spiral = Path()
        for step in 0...160 {
            let t = CGFloat(step) / 160
            let angle = t * 2 * .pi * 2.6
            let point = CGPoint(x: cos(angle) * 0.6 * t, y: sin(angle) * 0.6 * t)
            if step == 0 { spiral.move(to: point) } else { spiral.addLine(to: point) }
        }
        var fold = context
        fold.addFilter(.blur(radius: 0.02))
        fold.stroke(spiral, with: .color(Color(hex: 0xDDBF9A).opacity(0.9)), style: StrokeStyle(lineWidth: 0.045, lineCap: .round))
        var zigzag = Path()
        for index in 0...8 {
            let y = -0.56 + CGFloat(index) * 0.14
            let half = (0.44 - y * y).squareRoot() * 0.92
            let point = CGPoint(x: index.isMultiple(of: 2) ? -half : half, y: y)
            if index == 0 { zigzag.move(to: point) } else { zigzag.addLine(to: point) }
        }
        context.stroke(zigzag, with: .color(Color(hex: 0x4A2413)), style: StrokeStyle(lineWidth: 0.05, lineCap: .round, lineJoin: .round))
    }
}

extension Color {
    /// Fixed colours of the share cards: a picture that leaves the app
    /// looks the same in light and dark appearance.
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

#Preview {
    ScrollView {
        LazyVGrid(columns: [GridItem(), GridItem()]) {
            ForEach(DrinkArtwork.allCases, id: \.self) { DrinkArtworkView(artwork: $0).aspectRatio(1, contentMode: .fit) }
        }
    }
}
