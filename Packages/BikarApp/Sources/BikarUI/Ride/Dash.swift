import SwiftUI
import BikarCore
import BikarApp

// The ride screen's dashboard: two panels of one size, you at the left and the road at the right, the ride's strip hung
// between them, and the middle left to your rider. Dark glass cut away at the corner nearest the road, a neon line round
// it, power on a row of lamps.

/// A dashboard panel's outline: round corners, with the lower corner nearest the middle of the screen cut away (`trailing`
/// on the left-hand panel, `leading` on the right-hand one), or both lower corners (`both`: the strip along the top).
struct DashShape: Shape {
    enum Cut { case none, leading, trailing, both }
    var cut: Cut
    var size: CGFloat = 14
    static let corner: CGFloat = 10
    var radius: CGFloat = corner

    func path(in r: CGRect) -> Path {
        let k = min(size, r.height * 0.45, r.width * 0.3), c = min(radius, r.height / 2)
        let left = cut == .leading || cut == .both, right = cut == .trailing || cut == .both
        var p = Path()
        p.move(to: CGPoint(x: r.minX + c, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.midY), radius: c)
        if right {
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - k))
            p.addLine(to: CGPoint(x: r.maxX - k, y: r.maxY))
        } else {
            p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.midX, y: r.maxY), radius: c)
        }
        if left {
            p.addLine(to: CGPoint(x: r.minX + k, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY - k))
        } else {
            p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.midY), radius: c)
        }
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.midX, y: r.minY), radius: c)
        p.closeSubpath()
        return p
    }
}

extension View {
    /// On the dashboard's glass, in its outline. Its place is told to the world, which draws no names behind it.
    func dash(_ cut: DashShape.Cut, name: String) -> some View {
        // Clipped to its box, not to its outline: a mask is made again on every frame the world moves behind it, which
        // would be nearly half of what Smooth's picture costs. What reaches a corner is cut to it as it's drawn
        // (`RideMap`).
        clipped()
            .background(DashShape(cut: cut).fill(Theme.glass))
            .overlay(DashShape(cut: cut).stroke(Theme.neon.opacity(0.75), lineWidth: 1.2))
            .hudPanel(name)
            .hudSpot(name)
    }
}

/// How big the dashboard's parts are in a window: one set of sizes for both sides, so they balance.
struct DashSize: Equatable {
    enum Kind { case phone, side, wide, tall }
    /// A phone held upright, a phone on its side, an iPad or a Mac window on its side, an iPad upright.
    let kind: Kind
    /// Each panel's width.
    let side: CGFloat
    /// Your watts, the figures under them, what's next's countdown and the strip's figures (points before `textScale`).
    let power: CGFloat, figure: CGFloat, countdown: CGFloat, strip: CGFloat
    let margin: CGFloat, gap: CGFloat
    let button: CGFloat

    /// The same panels with smaller figures, for a window short of height.
    func scaled(_ f: CGFloat) -> DashSize {
        DashSize(kind: kind, side: side, power: power * f, figure: figure * f, countdown: countdown * f, strip: strip, margin: margin, gap: gap, button: button)
    }

    private init(kind: Kind, side: CGFloat, power: CGFloat, figure: CGFloat, countdown: CGFloat, strip: CGFloat, margin: CGFloat, gap: CGFloat, button: CGFloat) {
        (self.kind, self.side, self.power, self.figure, self.countdown) = (kind, side, power, figure, countdown)
        (self.strip, self.margin, self.gap, self.button) = (strip, margin, gap, button)
    }

    init(_ window: CGSize, scale: CGFloat = Theme.textScale) {
        let w = window.width
        if window.width > window.height {
            if Room.roomyLandscape(window) {
                (kind, side, margin, gap, button) = (.wide, min(max(w * 0.26, 270), 350), 16, 10, 76)
            } else {
                (kind, side, margin, gap, button) = (.side, min(max(w * 0.275, 186), 224) * (scale > 1 ? 1.08 : 1), 4, 6, w < 700 ? 56 : 62)
            }
        } else if Room.roomyPortrait(window) {
            (kind, side, margin, gap, button) = (.tall, min(max(w * 0.33, 236), 330), 16, 10, 80)
        } else {
            (kind, side, margin, gap, button) = (.phone, (w - 24 - 8) / 2, 12, 8, 70)
        }
        // Upright on a phone the panels are under the world, with the height for more.
        power = side * (kind == .phone ? 0.42 : 0.33) / scale
        figure = side * (kind == .phone ? 0.155 : 0.122) / scale
        countdown = side * 0.135 / scale
        strip = kind == .tall ? 27 : kind == .wide ? 26 : 20
    }
}

/// Your power against the target, as lamps along a dashboard: lit up to your watts, with a white mark at the target. In
/// your zone's colour on the target, dimmer off it.
struct PowerLamps: View {
    let power: Double
    let target: Double
    let color: Color

    static let lamps = 24
    /// The lamps lit at `power`: the target is two thirds of the way along.
    static func lit(_ power: Double, of target: Double) -> Int {
        guard target > 0 else { return 0 }
        return Int((power / (target * 1.5) * Double(lamps)).rounded().clamped(0, Double(lamps)))
    }

    var body: some View {
        let lit = Self.lit(power, of: target), mark = Self.lamps * 2 / 3
        let on = target > 0 && abs(power / target - 1) <= 0.05
        Canvas { ctx, size in
            let step = size.width / CGFloat(Self.lamps), lean = size.height * 0.35
            for i in 0..<Self.lamps {
                let x = CGFloat(i) * step, w = step - 2
                var lamp = Path()
                lamp.move(to: CGPoint(x: x + lean, y: 2))
                lamp.addLine(to: CGPoint(x: x + lean + w, y: 2))
                lamp.addLine(to: CGPoint(x: x + w, y: size.height - 2))
                lamp.addLine(to: CGPoint(x: x, y: size.height - 2))
                lamp.closeSubpath()
                ctx.fill(lamp, with: .color(i < lit ? color.opacity(on || i >= mark ? 1 : 0.8) : .white.opacity(0.14)))
            }
            let x = CGFloat(mark) * step - 1
            ctx.fill(Path(CGRect(x: x + lean / 2 - 1.5, y: 0, width: 3, height: size.height)), with: .color(.white))
        }
        .accessibilityHidden(true)
    }
}

/// A figure over its small label, both in the middle of an even share of the row, so none moves as another changes.
struct DashFigure: View {
    let value: String
    let label: String
    let size: CGFloat
    var color: Color = .white
    var labelColor: Color = Theme.glassLabel

    var body: some View {
        VStack(spacing: 0) {
            Text(value).font(Theme.mono(size, .heavy)).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.55)
                .steadyDigits()
            Text(label).font(Theme.mono(10, .bold)).foregroundStyle(labelColor).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

// MARK: - Where things are

extension EnvironmentValues {
    /// Told where each panel over the world is, as it comes, moves or goes (nil): the world hides the names behind them.
    @Entry var hudPanels: (@MainActor @Sendable (String, CGRect?) -> Void)?
}

private struct HUDPanel: ViewModifier {
    @Environment(\.hudPanels) private var panels
    let name: String
    /// Its own: turning the phone brings one layout's panel before the other's of the same name goes.
    @State private var id = UUID()

    func body(content: Content) -> some View {
        let key = "\(name) \(id)"
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { panels?(key, $0) }
            .onDisappear { panels?(key, nil) }
    }
}

extension View {
    func hudPanel(_ name: String) -> some View { modifier(HUDPanel(name: name)) }
}
