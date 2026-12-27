// Where the handle and the panel go, for each edge of the screen.
// Frames use AppKit's screen coordinates (y grows upward).

import CoreGraphics

struct DockGeometry: Equatable {
    var edge: Edge
    var area: CGRect   // the screen's visible frame: no menu bar, no Dock

    static let length: CGFloat = 78          // how long the handle is
    static let rest: CGFloat = 9             // how far it peeks out at rest
    static let peek: CGFloat = 17            // ...and with the pointer on it
    static let gap: CGFloat = 10
    static let panelSize = CGSize(width: 360, height: 480)
    static let pageTop: CGFloat = 54         // the panel's pages start below the chips

    func handleFrame(peek: Bool) -> CGRect {
        let t = peek ? Self.peek : Self.rest
        let l = Self.length
        switch edge {
        case .right: return CGRect(x: area.maxX - t, y: (area.midY - l / 2).rounded(), width: t, height: l)
        case .left: return CGRect(x: area.minX, y: (area.midY - l / 2).rounded(), width: t, height: l)
        case .top: return CGRect(x: (area.midX - l / 2).rounded(), y: area.maxY - t, width: l, height: t)
        case .bottom: return CGRect(x: (area.midX - l / 2).rounded(), y: area.minY, width: l, height: t)
        }
    }

    /// Where the pointer counts as being on the handle: a little more than the handle.
    func hitFrame(screen: CGRect? = nil) -> CGRect {
        var r = handleFrame(peek: true)
        r = edge.isVertical ? r.insetBy(dx: 0, dy: -12) : r.insetBy(dx: -12, dy: 0)
        // Along the top the pointer stops in the menu bar, above the handle.
        if edge == .top, let s = screen { r.size.height = s.maxY - r.minY }
        return r
    }

    /// The open panel, beside the handle.
    func panelFrame(size: CGSize = DockGeometry.panelSize) -> CGRect {
        let h = handleFrame(peek: true)
        let inset = Self.peek + Self.gap
        var r = CGRect(origin: .zero, size: size)
        func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { min(max(v, lo), max(lo, hi)) }
        switch edge {
        case .right:
            r.origin.x = area.maxX - inset - size.width
            r.origin.y = clamp(h.midY - size.height / 2, area.minY + 12, area.maxY - 12 - size.height)
        case .left:
            r.origin.x = area.minX + inset
            r.origin.y = clamp(h.midY - size.height / 2, area.minY + 12, area.maxY - 12 - size.height)
        case .top:
            r.origin.y = area.maxY - inset - size.height
            r.origin.x = clamp(h.midX - size.width / 2, area.minX + 12, area.maxX - 12 - size.width)
        case .bottom:
            r.origin.y = area.minY + inset
            r.origin.x = clamp(h.midX - size.width / 2, area.minX + 12, area.maxX - 12 - size.width)
        }
        return r.integral
    }
}
