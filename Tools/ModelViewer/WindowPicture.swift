import AppKit
import SceneKit

/// A picture of the app's window without putting it on the screen (`-window-snapshot <png>`): AppKit draws the list, the
/// toolbar and the panels, and a snapshot of the 3D view, which it can't draw itself.
@MainActor
enum WindowPicture {
    static func write(to file: URL) {
        guard let shown = NSApp.windows.first(where: { $0.contentView != nil && $0.frame.width > 300 }),
              let content = shown.contentView, let frame = content.superview else { return }
        // Each 3D view's own snapshot stands in its place while AppKit draws.
        let stands = all(SCNView.self, in: content).filter { $0.bounds.width > 100 }.map { scene in
            let stand = NSImageView(image: scene.snapshot())
            stand.imageScaling = .scaleAxesIndependently
            stand.frame = scene.frame
            scene.superview?.addSubview(stand, positioned: .above, relativeTo: scene)
            return stand
        }
        defer { stands.forEach { $0.removeFromSuperview() } }
        guard let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { return }
        frame.cacheDisplay(in: frame.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: file)
    }

    private static func all<V: NSView>(_ type: V.Type, in view: NSView) -> [V] {
        (view as? V).map { [$0] } ?? view.subviews.flatMap { all(type, in: $0) }
    }
}
