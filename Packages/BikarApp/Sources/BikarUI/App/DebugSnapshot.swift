import SceneKit
import UIKit
import BikarCore
import BikarApp

/// Debug: `-bikar-snapshot <png> <seconds>` (repeatable) writes the app's window to a PNG that long after
/// launch, with the 3D view in it (a Metal view doesn't draw into a snapshot of the window, so its own
/// render is laid into it first, under its overlays: the riders' name tags as they're on screen). For checking layouts where the screen can't be captured, such as a
/// locked Mac. The sandboxed Mac build can only write inside its container, so a path it can't write
/// falls back to its temporary folder; the log says where it went.
@MainActor
enum DebugSnapshot {
    static func scheduleFromLaunchFlags() {
        for (path, delay) in LaunchFlags.snapshots {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(delay))
                write(to: path)
            }
        }
    }

    static func write(to path: String) {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first else {
            log("no window")
            return
        }
        var overlays: [UIView] = []
        for view in sceneViews(in: window) {
            let image = UIImageView(image: view.snapshot())
            image.frame = view.bounds
            // Over the Metal layer that shows the picture brought up by MetalFX (`SceneUpscaler`), if there is one, and
            // under everything else.
            let metal = view.subviews.lastIndex { $0.layer is CAMetalLayer }
            view.insertSubview(image, at: metal.map { $0 + 1 } ?? 0)
            overlays.append(image)
            log("3D view \(Int(view.bounds.width))×\(Int(view.bounds.height)) pt at \(String(format: "%.2f", view.contentScaleFactor))x")
        }
        let png = UIGraphicsImageRenderer(bounds: window.bounds).pngData { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        overlays.forEach { $0.removeFromSuperview() }
        var url = URL(fileURLWithPath: path)
        if (try? png.write(to: url)) == nil {
            url = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
            try? png.write(to: url)
        }
        var mac = ""
        #if targetEnvironment(macCatalyst)
        if let frame = window.windowScene?.effectiveGeometry.systemFrame {
            mac = " (\(Int(frame.width))×\(Int(frame.height)) Mac points)"
        }
        #endif
        log("window \(Int(window.bounds.width))×\(Int(window.bounds.height)) pt\(mac) → \(url.path)")
    }

    /// To standard error, which isn't buffered, so it shows while the app runs.
    private static func log(_ line: String) {
        FileHandle.standardError.write(Data("bikar-snapshot: \(line)\n".utf8))
    }

    private static func sceneViews(in view: UIView) -> [SCNView] {
        (view as? SCNView).map { [$0] } ?? view.subviews.flatMap(sceneViews)
    }
}
