// Where the tabs and the open note go, for each edge of the screen.
// Screen frames use AppKit's coordinates (y grows upward). Positions inside the tab
// strip are top-left based, like the strip's flipped view.

import CoreGraphics

enum Layout {
    static let noteSize = CGSize(width: 320, height: 410)
}

struct StripGeometry: Equatable {
    var edge: Edge
    var count: Int
    var area: CGRect   // the screen's visible frame: no menu bar, no Dock

    static let roomyGap: CGFloat = 6
    static let thickness: CGFloat = 6        // tabs at rest: a thin colored line
    static let margin: CGFloat = 24

    /// How far the strip reaches into the screen when it shows the tab names.
    var expandedThickness: CGFloat { edge.isVertical ? 184 : 34 }
    var preferredLength: CGFloat { edge.isVertical ? 44 : 128 }

    private var available: CGFloat { (edge.isVertical ? area.height : area.width) - 2 * Self.margin }
    private var fitsRoomy: Bool {
        CGFloat(count) * preferredLength + CGFloat(max(count - 1, 0)) * Self.roomyGap <= available
    }

    /// The space between tabs; it gets tighter when there are many notes.
    var gap: CGFloat { fitsRoomy ? Self.roomyGap : 2 }

    var tabLength: CGFloat {
        guard count > 0, !fitsRoomy else { return preferredLength }
        return max(4, (available - CGFloat(count - 1) * gap) / CGFloat(count))
    }

    var length: CGFloat { CGFloat(count) * tabLength + CGFloat(max(count - 1, 0)) * gap }

    func stripFrame(expanded: Bool) -> CGRect {
        let t = expanded ? expandedThickness : Self.thickness
        switch edge {
        case .right: return CGRect(x: area.maxX - t, y: (area.midY - length / 2).rounded(), width: t, height: length)
        case .left: return CGRect(x: area.minX, y: (area.midY - length / 2).rounded(), width: t, height: length)
        case .top: return CGRect(x: (area.midX - length / 2).rounded(), y: area.maxY - t, width: length, height: t)
        case .bottom: return CGRect(x: (area.midX - length / 2).rounded(), y: area.minY, width: length, height: t)
        }
    }

    /// Tab `i` inside the strip, top-left based.
    func tabRect(_ i: Int, expanded: Bool) -> CGRect {
        let t = expanded ? expandedThickness : Self.thickness
        let along = CGFloat(i) * (tabLength + gap)
        return edge.isVertical ? CGRect(x: 0, y: along, width: t, height: tabLength)
                               : CGRect(x: along, y: 0, width: tabLength, height: t)
    }

    /// The tab under a point inside the strip (a gap counts as the tab before it).
    func tabIndex(atLocal p: CGPoint) -> Int? {
        let along = edge.isVertical ? p.y : p.x
        guard count > 0, along >= 0 else { return nil }
        let i = Int(along / (tabLength + gap))
        return i < count ? i : nil
    }

    /// The middle of tab `i`, in screen coordinates.
    func tabCenter(_ i: Int) -> CGPoint {
        let f = stripFrame(expanded: false)
        let along = CGFloat(i) * (tabLength + gap) + tabLength / 2
        return edge.isVertical ? CGPoint(x: f.midX, y: f.maxY - along) : CGPoint(x: f.minX + along, y: f.midY)
    }

    /// The note beside tab `i`. Closed, it sits a little closer to the edge, where it
    /// slides in from.
    /// With `besideLabels` it sits next to the tab names instead of next to the thin tabs.
    func noteFrame(tab i: Int, size: CGSize, open: Bool, besideLabels: Bool = false) -> CGRect {
        let c = tabCenter(i)
        let inset = (besideLabels ? expandedThickness : Self.thickness) + 8
        let slide: CGFloat = open ? 0 : 26
        var r = CGRect(origin: .zero, size: size)
        func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { min(max(v, lo), max(lo, hi)) }
        switch edge {
        case .right:
            r.origin.x = area.maxX - inset - size.width + slide
            r.origin.y = clamp(c.y - size.height / 2, area.minY + 12, area.maxY - 12 - size.height)
        case .left:
            r.origin.x = area.minX + inset - slide
            r.origin.y = clamp(c.y - size.height / 2, area.minY + 12, area.maxY - 12 - size.height)
        case .top:
            r.origin.y = area.maxY - inset - size.height + slide
            r.origin.x = clamp(c.x - size.width / 2, area.minX + 12, area.maxX - 12 - size.width)
        case .bottom:
            r.origin.y = area.minY + inset - slide
            r.origin.x = clamp(c.x - size.width / 2, area.minX + 12, area.maxX - 12 - size.width)
        }
        return r.integral
    }
}
