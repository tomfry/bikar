import SwiftUI
import BikarCore

/// The ride's own climbs and descents as a skyline at sunset, over its results. A still picture, drawn once.
struct RideHorizon: View, Equatable {
    /// The road's heights, evenly spaced through the ride, 0 the lowest to 1 the highest.
    let heights: [Double]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let r = h * 0.46
            ZStack {
                LinearGradient(colors: [Theme.bg, Theme.violet.opacity(0.45), Theme.magenta.opacity(0.6), Theme.orange.opacity(0.8)],
                               startPoint: .top, endPoint: .bottom)
                RetroSun(centre: CGPoint(x: w * 0.72, y: h * 0.56), r: r, horizon: h)
                skyline(w, h).fill(Theme.bg.opacity(0.94))
                ridge(w, h).stroke(Theme.cyan, style: StrokeStyle(lineWidth: 2, lineJoin: .round)).shadow(color: Theme.cyan, radius: 5)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.magenta.opacity(0.5)))
        // The figures under it say it all.
        .accessibilityHidden(true)
    }

    private func ridge(_ w: CGFloat, _ h: CGFloat) -> Path {
        Path { p in
            for (i, v) in heights.enumerated() {
                let at = CGPoint(x: w * CGFloat(i) / CGFloat(max(heights.count - 1, 1)), y: h * (0.9 - 0.52 * v))
                if i == 0 { p.move(to: at) } else { p.addLine(to: at) }
            }
        }
    }

    private func skyline(_ w: CGFloat, _ h: CGFloat) -> Path {
        var p = ridge(w, h)
        p.addLine(to: CGPoint(x: w, y: h))
        p.addLine(to: CGPoint(x: 0, y: h))
        p.closeSubpath()
        return p
    }

    /// The skyline of a ride's heights (metres), `count` across; nil for a ride too short to have one. A flat ride stays
    /// low: it takes 60 m of height to fill it.
    static func heights(_ metres: [Double], count: Int = 90) -> [Double]? {
        guard metres.count > 10, let low = metres.min(), let high = metres.max() else { return nil }
        let span = max(high - low, 60)
        return (0..<count).map { (metres[$0 * (metres.count - 1) / (count - 1)] - low) / span }
    }
}
