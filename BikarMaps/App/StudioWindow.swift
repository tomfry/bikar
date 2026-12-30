import SwiftUI
import UIKit

/// The studio window's size on the Mac. Catalyst's `.defaultSize` fixes a window at that size (it can't be resized
/// at all), so the window is sized here instead: resizable from `minimum` up to the whole screen, and opened at
/// `first` the first time (after that the Mac puts it back where you left it).
struct StudioWindowSizer: UIViewRepresentable {
    static let minimum = CGSize(width: 960, height: 620)
    static let first = CGSize(width: 1440, height: 920)
    private static let sizedKey = "studio.windowSized"

    func makeUIView(context: Context) -> SizerView { SizerView() }
    func updateUIView(_ view: SizerView, context: Context) {}

    final class SizerView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let scene = window?.windowScene else { return }
            scene.sizeRestrictions?.minimumSize = StudioWindowSizer.minimum
            scene.sizeRestrictions?.maximumSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
            #if targetEnvironment(macCatalyst)
            guard !UserDefaults.standard.bool(forKey: StudioWindowSizer.sizedKey) else { return }
            UserDefaults.standard.set(true, forKey: StudioWindowSizer.sizedKey)
            let screen = scene.screen.bounds
            let size = CGSize(width: min(StudioWindowSizer.first.width, screen.width - 40),
                              height: min(StudioWindowSizer.first.height, screen.height - 80))
            let origin = CGPoint(x: screen.midX - size.width / 2, y: max(screen.minY + 30, screen.midY - size.height / 2))
            scene.requestGeometryUpdate(.Mac(systemFrame: CGRect(origin: origin, size: size)))
            #endif
        }
    }
}
