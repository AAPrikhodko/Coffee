import CoreGraphics

/// Places names next to their dots so that none covers another one.
/// Names come most important first; one that has no free spot is left
/// out rather than drawn over its neighbour.
public enum MapLabelLayout {

    public struct Item: Equatable, Sendable {
        public var anchor: CGPoint
        public var size: CGSize
        /// Distance from the anchor; 0 centres the name on it.
        public var gap: CGFloat
        /// Areas where this name would seem to belong to something else.
        public var foreign: [CGRect]
        public init(anchor: CGPoint, size: CGSize, gap: CGFloat = 0, foreign: [CGRect] = []) {
            self.foreign = foreign
            self.anchor = anchor
            self.size = size
            self.gap = gap
        }
    }

    /// - Parameters:
    ///   - obstacles: Points a name must not cover (the dots).
    /// - Returns: A frame per item, `nil` for the ones left out.
    public static func frames(
        for items: [Item], in bounds: CGRect, obstacles: [CGPoint] = []
    ) -> [CGRect?] {
        var taken: [CGRect] = []
        return items.map { item in
            let frame = candidates(item, in: bounds).first { frame in
                bounds.contains(frame)
                    && !item.foreign.contains { $0.intersects(frame) }
                    && !taken.contains { $0.insetBy(dx: -2, dy: -1).intersects(frame) }
                    && !obstacles.contains { $0 != item.anchor && frame.insetBy(dx: -3, dy: -2).contains($0) }
            }
            if let frame { taken.append(frame) }
            return frame
        }
    }

    private static func candidates(_ item: Item, in bounds: CGRect) -> [CGRect] {
        let (a, s, gap) = (item.anchor, item.size, item.gap)
        let centered = CGRect(x: a.x - s.width / 2, y: a.y - s.height / 2, width: s.width, height: s.height)
        guard gap > 0 else {
            // A country cut by the edge of the card keeps its name on it.
            let x = min(max(centered.minX, bounds.minX), max(bounds.minX, bounds.maxX - s.width))
            let centered = CGRect(origin: CGPoint(x: x, y: centered.minY), size: s)
            return [centered, centered.offsetBy(dx: 0, dy: -s.height), centered.offsetBy(dx: 0, dy: s.height)]
        }
        let side = s.width / 2 + gap, tall = s.height / 2 + gap * 0.7
        return [
            centered.offsetBy(dx: side, dy: 0), centered.offsetBy(dx: -side, dy: 0),
            centered.offsetBy(dx: 0, dy: -tall), centered.offsetBy(dx: 0, dy: tall),
            centered.offsetBy(dx: side, dy: -tall), centered.offsetBy(dx: -side, dy: -tall),
            centered.offsetBy(dx: side, dy: tall), centered.offsetBy(dx: -side, dy: tall),
        ]
    }
}
