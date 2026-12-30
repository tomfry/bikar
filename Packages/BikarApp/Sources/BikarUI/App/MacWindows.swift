import UIKit
import BikarCore
import BikarApp

extension MacApp {
    /// The Mac's windows: no smaller than the phone layouts fit in (`minimumWindow`).
    @MainActor public static func configureWindows() {
        #if targetEnvironment(macCatalyst)
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.sizeRestrictions?.minimumSize = minimumWindow
            // Debug: `-bikar-mac-window 1280x800` (or `1280x800+40+60`) sizes and places the window, in Mac
            // points, to check the layouts.
            if let f = LaunchFlags.macWindow {
                let origin = f.count == 4 ? CGPoint(x: f[2], y: f[3]) : scene.effectiveGeometry.systemFrame.origin
                scene.requestGeometryUpdate(.Mac(systemFrame: CGRect(x: origin.x, y: origin.y, width: f[0], height: f[1])))
            }
        }
        #endif
    }
}
