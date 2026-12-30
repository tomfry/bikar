import AppKit

/// Bikar's icon for the menu bar: the slatted sunset sun on the horizon with the road running up to it, in one colour
/// so macOS can draw it in the menu bar's own (a template image).
/// - `.reachable`: riders anywhere can reach the relay. Drawn solid.
/// - `.local`: relaying, but the internet can't reach it unasked yet. Drawn faint.
/// - `.off`: the relay is off or can't get out. Struck through.
enum MenuBarIcon {
    enum Look { case reachable, local, off }

    static func image(_ look: Look) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            draw(look)
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Bikar Server"
        return img
    }

    private static func draw(_ look: Look) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.setFillColor(NSColor.black.withAlphaComponent(look == .local ? 0.5 : 1).cgColor)
        g.setStrokeColor(NSColor.black.withAlphaComponent(look == .local ? 0.5 : 1).cgColor)
        // The sun: a disc sitting on the horizon, its lower half cut by two slats (as in the app's icon).
        let horizon = 6.6
        g.saveGState()
        g.addEllipse(in: CGRect(x: 2, y: horizon - 5.6, width: 14, height: 14))
        g.clip()
        // Above the horizon only, in three bands with the slats (thicker nearer the horizon) between them.
        g.fill(CGRect(x: 0, y: horizon + 0.9, width: 18, height: 1.5))
        g.fill(CGRect(x: 0, y: horizon + 3.45, width: 18, height: 0.9))
        g.fill(CGRect(x: 0, y: horizon + 5.15, width: 18, height: 18))
        g.restoreGState()
        // The horizon.
        g.fill(CGRect(x: 0.5, y: horizon - 0.15, width: 17, height: 1.2))
        // The road: its two edges running up to the horizon, with a dash down the middle.
        g.setLineWidth(1.3)
        g.setLineCap(.round)
        g.move(to: CGPoint(x: 3.2, y: 0.8)); g.addLine(to: CGPoint(x: 7.9, y: horizon - 1.0))
        g.move(to: CGPoint(x: 14.8, y: 0.8)); g.addLine(to: CGPoint(x: 10.1, y: horizon - 1.0))
        g.strokePath()
        g.fill(CGRect(x: 8.45, y: 0.8, width: 1.1, height: 1.9))
        g.fill(CGRect(x: 8.6, y: 3.6, width: 0.8, height: 1.1))
        guard look == .off else { return }
        // Struck through, with a gap either side of the stroke so it reads against the sun.
        g.setBlendMode(.clear)
        g.setLineWidth(3.4)
        g.move(to: CGPoint(x: 2, y: 16)); g.addLine(to: CGPoint(x: 16, y: 2))
        g.strokePath()
        g.setBlendMode(.normal)
        g.setLineWidth(1.4)
        g.move(to: CGPoint(x: 2, y: 16)); g.addLine(to: CGPoint(x: 16, y: 2))
        g.strokePath()
    }
}
