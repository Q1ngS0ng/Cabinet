import QuartzCore

/// Pure geometry of the genie effect: where each horizontal edge of the tray is at a given progress,
/// how strips are placed between those edges, and how the snapshot hands over to the live panel.
nonisolated enum MenuBarTrayGenie {
    /// Progress at which the outline is final; the remaining span fades the snapshot out over the live panel.
    static let settle = 0.86
    /// Each strip reaches this fraction into the next one, which is drawn on top, so no seam can open.
    static let overlap = 0.1
    /// Progress over which the snapshot fades in from the collapsed source point.
    static let fadeIn = 0.08

    /// One horizontal edge of the bent outline (y up).
    struct Edge: Equatable { var y: CGFloat; var minX: CGFloat; var maxX: CGFloat }

    /// About 12 pt per strip keeps the curve smooth without needless layers.
    static func rows(forHeight height: CGFloat) -> Int { max(18, min(40, Int(height / 12))) }

    /// Edges from the top of the tray to its bottom. The lower part leaves the source first and widens
    /// while the upper part still forms a narrow neck; every row reaches its final place at `settle`.
    static func outline(progress: Double, target: CGRect, source: CGPoint, rows: Int) -> [Edge] {
        let shape = min(1, max(0, progress / settle))
        let lag = 0.45, neck = min(24, target.width), count = max(1, rows)
        return (0...count).map { row in
            let v = Double(row) / Double(count)
            let t = min(1, max(0, (shape - (1 - v) * lag) / (1 - lag)))
            let drop = CGFloat(1 - (1 - t) * (1 - t))
            let spread = CGFloat(t * t * (3 - 2 * t))
            let width = neck + (target.width - neck) * spread
            let center = source.x + (target.midX - source.x) * spread
            let finalY = target.maxY - CGFloat(v) * target.height
            return Edge(y: source.y + (finalY - source.y) * drop, minX: center - width / 2, maxX: center + width / 2)
        }
    }

    /// One quad per strip, bottom-left, bottom-right, top-right, top-left. Every strip but the last is
    /// extended by `overlap` past its lower edge along its own slope.
    static func quads(_ edges: [Edge]) -> [[CGPoint]] {
        zip(edges, edges.dropFirst()).enumerated().map { index, pair in
            let (top, edge) = pair
            let reach = index == edges.count - 2 ? 0 : CGFloat(overlap)
            let bottom = Edge(y: edge.y + (edge.y - top.y) * reach, minX: edge.minX + (edge.minX - top.minX) * reach,
                              maxX: edge.maxX + (edge.maxX - top.maxX) * reach)
            return [CGPoint(x: bottom.minX, y: bottom.y), CGPoint(x: bottom.maxX, y: bottom.y),
                    CGPoint(x: top.maxX, y: top.y), CGPoint(x: top.minX, y: top.y)]
        }
    }

    /// The live panel is shown, under the snapshot, once the outline has settled.
    static func showsPanel(at progress: Double) -> Bool { progress > settle }

    /// Fades in from the collapsed point, then out over the settled span to reveal the live panel.
    static func snapshotOpacity(at progress: Double) -> Double {
        let reveal = max(0, (progress - settle) / (1 - settle))
        return max(0, min(1, progress / fadeIn, 1 - reveal))
    }

    /// Projective transform taking a layer of `size`, anchored at its origin, onto a quad ordered
    /// bottom-left, bottom-right, top-right, top-left. Nil for a degenerate quad.
    static func transform(from size: CGSize, to quad: [CGPoint]) -> CATransform3D? {
        guard quad.count == 4, size.width > 0, size.height > 0,
              quad[3].y - quad[0].y > 0.05, quad[2].y - quad[1].y > 0.05 else { return nil }
        let (x0, y0, x1, y1) = (quad[0].x, quad[0].y, quad[1].x, quad[1].y)
        let (x2, y2, x3, y3) = (quad[2].x, quad[2].y, quad[3].x, quad[3].y)
        let dx3 = x0 - x1 + x2 - x3, dy3 = y0 - y1 + y2 - y3
        var g: CGFloat = 0, h: CGFloat = 0
        if abs(dx3) > 1e-9 || abs(dy3) > 1e-9 {
            let dx1 = x1 - x2, dx2 = x3 - x2, dy1 = y1 - y2, dy2 = y3 - y2
            let det = dx1 * dy2 - dx2 * dy1
            guard abs(det) > 1e-9 else { return nil }
            g = (dx3 * dy2 - dx2 * dy3) / det
            h = (dx1 * dy3 - dx3 * dy1) / det
        }
        var square = CATransform3DIdentity
        square.m11 = x1 - x0 + g * x1; square.m12 = y1 - y0 + g * y1; square.m14 = g
        square.m21 = x3 - x0 + h * x3; square.m22 = y3 - y0 + h * y3; square.m24 = h
        square.m41 = x0; square.m42 = y0
        return CATransform3DConcat(CATransform3DMakeScale(1 / size.width, 1 / size.height, 1), square)
    }
}
