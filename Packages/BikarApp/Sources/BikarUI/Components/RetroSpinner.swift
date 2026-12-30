import SwiftUI
import UIKit
import BikarApp

/// The retro loading wheel: twelve neon bars in a ring, sunset yellow round to magenta, with a bright bar chasing
/// round and a fading tail behind it. Core Animation turns it, so it keeps going while the app is busy on the main
/// thread (building the home screen, or a ride's world).
final class RetroSpinnerView: UIView {
    private let ring = CAReplicatorLayer()
    private let bar = CALayer()
    private static let bars = 12
    private static let turn: CFTimeInterval = 1.1

    init(size: CGFloat = 22) {
        super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
        isUserInteractionEnabled = false
        let n = Self.bars
        // Each bar's colour steps from sunset yellow to hot magenta round the ring.
        ring.instanceCount = n
        ring.instanceTransform = CATransform3DMakeRotation(2 * .pi / CGFloat(n), 0, 0, 1)
        ring.instanceColor = UIColor(red: 1, green: 0.85, blue: 0.29, alpha: 1).cgColor
        ring.instanceGreenOffset = -0.67 / Float(n)
        ring.instanceBlueOffset = 0.26 / Float(n)
        ring.instanceDelay = Self.turn / Double(n)
        bar.backgroundColor = UIColor.white.cgColor
        bar.shadowColor = UIColor(red: 1, green: 0.18, blue: 0.53, alpha: 1).cgColor
        bar.shadowOffset = .zero
        bar.shadowRadius = 2.5
        bar.shadowOpacity = 0.9
        bar.opacity = 0.18
        ring.addSublayer(bar)
        layer.addSublayer(ring)
        layOutBars()
        spin()
        // The background drops the animation, and coming back doesn't move the view to a window again.
        NotificationCenter.default.addObserver(self, selector: #selector(cameBack), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    @objc private func cameBack() { if window != nil { spin() } }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: CGSize { bounds.size }

    override func layoutSubviews() {
        super.layoutSubviews()
        layOutBars()
    }

    // Back in a window (the app returning from the background drops animations): turning again.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { spin() }
    }

    private func layOutBars() {
        let s = min(bounds.width, bounds.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.frame = bounds
        bar.bounds = CGRect(x: 0, y: 0, width: s * 0.12, height: s * 0.3)
        bar.cornerRadius = s * 0.06
        bar.position = CGPoint(x: bounds.midX, y: bounds.midY - s * 0.32)
        CATransaction.commit()
    }

    private func spin() {
        guard bar.animation(forKey: "chase") == nil else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0.18
        fade.duration = Self.turn
        fade.repeatCount = .infinity
        bar.add(fade, forKey: "chase")
    }
}

/// `RetroSpinnerView` in SwiftUI.
struct RetroSpinner: UIViewRepresentable {
    var size: CGFloat = 22

    func makeUIView(context: Context) -> RetroSpinnerView { RetroSpinnerView(size: size) }
    func updateUIView(_ view: RetroSpinnerView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: RetroSpinnerView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
}

/// "First-time setup", in a dark pill with the retro wheel: shown on the first launch and the first ride of a new build
/// (`FirstRun`). The badge says enough on its own.
struct FirstTimeSetupSign: View {
    var body: some View {
        HStack(spacing: 10) {
            RetroSpinner(size: 20)
            Text("FIRST-TIME SETUP").font(Theme.mono(12, .black)).labelTracking(2.5).foregroundStyle(Theme.sunset)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Capsule().fill(Color.black.opacity(0.55)))
        .overlay(Capsule().strokeBorder(Theme.magenta.opacity(0.5), lineWidth: 1))
        .shadow(color: Theme.magenta.opacity(0.35), radius: 10)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("firstTimeSetup")
    }
}
