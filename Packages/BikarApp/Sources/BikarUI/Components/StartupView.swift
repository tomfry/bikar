import SwiftUI
import UIKit
import BikarCore
import BikarEngine
import BikarApp

/// The startup screen (App/Startup.swift): the launch screen's wordmark, in the same place, with the home screen's
/// sunset coming up behind it (stars, a striped sun on the horizon, the grid running towards you) and a small
/// "loading" sign. It's drawn and faded by Core Animation, so it keeps moving, and fades smoothly, while the app is busy
/// on the main thread building the home screen underneath.
struct StartupView: View {
    /// Fade away now; when it has, it tells `Startup`.
    var fading: Bool

    var body: some View {
        StartupScreen(fading: fading)
            .ignoresSafeArea()
            .accessibilityElement()
            .accessibilityLabel("Bikar is starting")
            .accessibilityIdentifier("startupScreen")
    }
}

private struct StartupScreen: UIViewRepresentable {
    var fading: Bool

    func makeUIView(context: Context) -> StartupScreenView { StartupScreenView() }

    func updateUIView(_ view: StartupScreenView, context: Context) {
        if fading { view.fadeOut() }
    }
}

final class StartupScreenView: UIView {
    /// Everything but the wordmark, which is there from the first frame as it is on the launch screen.
    private let scene = CALayer()
    private let sky = CAGradientLayer()
    private let ground = CAGradientLayer()
    private let glow = CAGradientLayer()
    /// The sun, cut off at the horizon.
    private let sunClip = CALayer()
    private let sun = CAGradientLayer()
    private let sunShape = CAShapeLayer()
    private let grid = CALayer()
    private let gridFade = CAGradientLayer()
    private let rays = CAShapeLayer()
    private var rungs: [CALayer] = []
    private var stars: [CALayer] = []
    private let logo = UIImageView(image: UIImage(named: "LaunchLogo"))
    private let hint = UIView()
    private let hintLabel = UILabel()
    private let spinner = RetroSpinnerView(size: 18)
    /// On the first launch of a new build the sign says "first-time setup" (`FirstRun`).
    private let firstRun = FirstRun.launch
    /// Just the sunset, without the wordmark or the sign: behind "What's today's ride?" (`StartupBackdrop`).
    var backdrop = false {
        didSet {
            logo.isHidden = backdrop
            hint.isHidden = backdrop
        }
    }
    private var laidOut = CGSize.zero
    private var faded = false

    private static let rungCount = 14
    /// A rung's run from the horizon to the bottom, in seconds: `RetroBackdrop`'s pace (a fourteenth every 1/0.35 s).
    private static let rungTrip: CFTimeInterval = Double(rungCount) / 0.35

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(hex: 0x0A0618)
        isUserInteractionEnabled = true
        sky.colors = [UIColor(hex: 0x05030F), UIColor(hex: 0x1D0A3D), UIColor(hex: 0x4A1260)].map(\.cgColor)
        ground.colors = [UIColor(hex: 0x2A0B45), UIColor(hex: 0x0A0618)].map(\.cgColor)
        glow.type = .radial
        glow.colors = [UIColor(hex: 0xFF2E88, alpha: 0.35), UIColor(hex: 0xFF2E88, alpha: 0.35), UIColor(hex: 0xFF2E88, alpha: 0)].map(\.cgColor)
        sun.colors = [UIColor(hex: 0xFFE45E), UIColor(hex: 0xFF8A3D), UIColor(hex: 0xFF2E88)].map(\.cgColor)
        sunShape.fillRule = .evenOdd
        sun.mask = sunShape
        rays.fillColor = nil
        rays.strokeColor = UIColor(hex: 0xFF2E88, alpha: 0.35).cgColor
        rays.lineWidth = 1
        gridFade.colors = [UIColor(white: 1, alpha: 0), UIColor(white: 1, alpha: 1), UIColor(white: 1, alpha: 0.23)].map(\.cgColor)
        grid.mask = gridFade
        grid.addSublayer(rays)
        for _ in 0..<Self.rungCount {
            let rung = CALayer()
            rung.backgroundColor = UIColor(hex: 0xFF2E88, alpha: 0.35).cgColor
            grid.addSublayer(rung)
            rungs.append(rung)
        }
        for _ in 0..<50 {
            let star = CALayer()
            star.backgroundColor = UIColor.white.cgColor
            star.cornerRadius = 0.8
            stars.append(star)
        }
        sunClip.masksToBounds = true
        sunClip.addSublayer(sun)
        [sky, ground].forEach(scene.addSublayer)
        stars.forEach(scene.addSublayer)
        [glow, sunClip, grid].forEach(scene.addSublayer)
        layer.addSublayer(scene)
        addSubview(logo)

        hint.backgroundColor = UIColor(white: 0, alpha: 0.55)
        if firstRun {
            hint.layer.borderColor = UIColor(hex: 0xFF2E88, alpha: 0.5).cgColor
            hint.layer.borderWidth = 1
            hint.layer.shadowColor = UIColor(hex: 0xFF2E88).cgColor
            hint.layer.shadowRadius = 10
            hint.layer.shadowOpacity = 0.35
            hint.layer.shadowOffset = .zero
        }
        hint.addSubview(spinner)
        hint.addSubview(hintLabel)
        addSubview(hint)
        // Core Animation drops the stars' and the grid's animations in the background: laid out again, they're back.
        NotificationCenter.default.addObserver(self, selector: #selector(cameBack), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    @objc private func cameBack() {
        guard laidOut != .zero else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layOut(laidOut)
        CATransaction.commit()
    }

    required init?(coder: NSCoder) { fatalError("not from a storyboard") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 1, bounds.height > 1, bounds.size != laidOut else { return }
        laidOut = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layOut(bounds.size)
        CATransaction.commit()
        if !faded {
            // The first frame is the launch screen as it was; the sunset comes up behind the wordmark, and the
            // "loading" sign a moment later (a quick launch is gone before it shows).
            faded = true
            fadeIn(scene, after: 0.05, over: 0.6)
            // First-time setup is worth saying straight away; "loading" only if the launch is taking a while.
            fadeIn(hint.layer, after: firstRun ? 0.15 : 0.5, over: 0.4)
        }
    }

    private func layOut(_ size: CGSize) {
        let w = size.width, h = size.height
        // On a Mac a big window scales the app up (MacScale); the wordmark and sign grow with it.
        #if targetEnvironment(macCatalyst)
        let k = MacScale.factor(for: size)
        #else
        let k: CGFloat = 1
        #endif
        scene.frame = CGRect(origin: .zero, size: size)
        // The wordmark exactly where the launch screen has it: the middle of the screen.
        logo.bounds = CGRect(origin: .zero, size: logo.image?.size ?? .zero)
        logo.center = CGPoint(x: w / 2, y: h / 2)
        logo.transform = CGAffineTransform(scaleX: k, y: k)

        let horizon = (h * 0.72).rounded()
        sky.frame = CGRect(x: 0, y: 0, width: w, height: horizon)
        ground.frame = CGRect(x: 0, y: horizon, width: w, height: h - horizon)

        // The sun setting on the horizon below the wordmark, slatted across its lower part as the app icon's is.
        let r = min(h * 0.1, w * 0.22)
        let c = CGPoint(x: w / 2, y: horizon - r * 0.35)
        glow.frame = CGRect(x: c.x - r * 1.9, y: c.y - r * 1.9, width: r * 3.8, height: r * 3.8)
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        glow.locations = [0, NSNumber(value: 0.8 / 1.9), 1]
        sunClip.frame = CGRect(x: 0, y: 0, width: w, height: horizon)
        sun.frame = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
        let disc = UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: 2 * r, height: 2 * r))
        let unit = r / 80
        for i in 0..<6 {
            let y = r + r * (-0.25 + Double(i) * 0.13)
            disc.append(UIBezierPath(rect: CGRect(x: -1, y: y, width: 2 * r + 2, height: (2 + Double(i) * 1.6) * unit)))
        }
        sunShape.frame = sun.bounds
        sunShape.path = disc.cgPath

        // Stars across the sky, twinkling (standing still with Reduce Motion, as the grid does).
        let still = UIAccessibility.isReduceMotionEnabled
        for (i, star) in stars.enumerated() {
            let x = abs((sin(Double(i) * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1))
            let y = abs((sin(Double(i) * 78.233) * 12543.123).truncatingRemainder(dividingBy: 1))
            star.frame = CGRect(x: x * w, y: y * horizon * 0.9, width: 1.6, height: 1.6)
            star.removeAllAnimations()
            if still {
                star.opacity = 0.55
                continue
            }
            let twinkle = CABasicAnimation(keyPath: "opacity")
            twinkle.fromValue = 0.3
            twinkle.toValue = 0.8
            twinkle.duration = .pi / Double(1 + i % 5)
            twinkle.autoreverses = true
            twinkle.repeatCount = .infinity
            twinkle.timeOffset = Double(i)
            star.add(twinkle, forKey: "twinkle")
        }

        // The grid: lines out from the vanishing point, and rungs running towards you, fading in from the horizon.
        grid.frame = CGRect(x: 0, y: horizon, width: w, height: h - horizon)
        gridFade.frame = grid.bounds
        gridFade.locations = [0, 0.5, 1]
        let fan = UIBezierPath()
        for i in -12...12 {
            fan.move(to: CGPoint(x: w / 2, y: 0))
            fan.addLine(to: CGPoint(x: w / 2 + Double(i) * w * 0.22, y: h - horizon))
        }
        rays.frame = grid.bounds
        rays.path = fan.cgPath
        let depth = h - horizon
        let steps = 40
        let ys = (0...steps).map { NSNumber(value: depth * pow(Double($0) / Double(steps), 2.2)) }
        for (k, rung) in rungs.enumerated() {
            rung.frame = CGRect(x: 0, y: 0, width: w, height: 1)
            rung.removeAllAnimations()
            if still {
                rung.position.y = depth * pow(Double(k) / Double(Self.rungCount), 2.2)
                continue
            }
            let run = CAKeyframeAnimation(keyPath: "position.y")
            run.values = ys
            run.duration = Self.rungTrip
            run.repeatCount = .infinity
            run.timeOffset = Self.rungTrip * Double(k) / Double(Self.rungCount)
            rung.add(run, forKey: "run")
        }

        // "Loading", in a dark pill low on the screen, as the map's "drawing the map" sign is: on a new build's first
        // launch, "first-time setup" in sunset yellow, a little bigger, with why underneath.
        let size: CGFloat = (firstRun ? 12 : 10) * Theme.textScale * k
        let font = UIFont.monospacedSystemFont(ofSize: size, weight: firstRun ? .heavy : .bold)
        hintLabel.attributedText = NSAttributedString(string: firstRun ? tr("FIRST-TIME SETUP", comment: "Startup screen: the first launch of a new version, while it sets up. A label in capitals.") : tr("LOADING", comment: "Startup screen: while the app loads. A label in capitals, short."), attributes: [
            .font: font, .kern: (firstRun ? 2.5 : 2) * k,
            .foregroundColor: firstRun ? UIColor(hex: 0xFFD84A) : UIColor(white: 1, alpha: 0.55)])
        hintLabel.sizeToFit()
        let spinSide = (firstRun ? 20 : 15) * k
        spinner.bounds = CGRect(x: 0, y: 0, width: spinSide, height: spinSide)
        let pad = (firstRun ? 16 : 12) * k, gap = (firstRun ? 10 : 6) * k
        let pill = CGSize(width: pad + spinSide + gap + hintLabel.bounds.width + pad,
                          height: max(spinSide, hintLabel.bounds.height) + (firstRun ? 16 : 10) * k)
        hint.bounds = CGRect(origin: .zero, size: pill)
        hint.layer.cornerRadius = pill.height / 2
        hint.center = CGPoint(x: w / 2, y: h - max(safeAreaInsets.bottom, 16) - 28 * k - pill.height / 2)
        spinner.center = CGPoint(x: pad + spinSide / 2, y: pill.height / 2)
        hintLabel.center = CGPoint(x: pad + spinSide + gap + hintLabel.bounds.width / 2, y: pill.height / 2)
    }

    private var fadingOut = false

    /// Fades the whole screen away, showing the home screen beneath; then `Startup` takes it away.
    func fadeOut() {
        guard !fadingOut else { return }
        fadingOut = true
        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseInOut]) {
            self.alpha = 0
        } completion: { _ in
            Startup.shared.faded()
        }
    }

    /// Fades a layer in on Core Animation's clock, so it carries on while the main thread is busy.
    private func fadeIn(_ layer: CALayer, after delay: CFTimeInterval, over duration: CFTimeInterval) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.beginTime = CACurrentMediaTime() + delay
        fade.duration = duration
        fade.fillMode = .backwards
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "fadeIn")
    }
}
