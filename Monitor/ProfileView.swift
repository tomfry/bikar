import SwiftUI
import BikarCore

/// A lap's profile: the main road's height from the start line round to it again, shaded by gradient (flat green,
/// then yellow, orange and red as it steepens, blue going down), the summit and sprint banners marked, and every
/// rider on it where they are now. Riders on a fork's other road sit at the matching point, at their own road's height.
struct ProfileView: View {
    let lap: MapLap
    let riders: [RiderRow]
    var selected: String? = nil
    /// Small (under a course card): no labels.
    var compact = false

    private struct Sample { var s: Double; var e: Double; var grade: Double }

    var body: some View {
        Canvas { g, size in
            let L = max(lap.length, 1)
            let n = compact ? 120 : 300
            var pts: [Sample] = []
            for i in 0...n {
                let s = L * Double(i) / Double(n)
                pts.append(Sample(s: s, e: lap.road.elevation(line: -1, s: min(s, L - 0.01)), grade: lap.road.main.grade(at: min(s, L - 0.01))))
            }
            let es = pts.map(\.e) + riders.map(\.elevation)
            var lo = es.min() ?? 0, hi = es.max() ?? 1
            // A flat course shouldn't look mountainous: at least 30 m from bottom to top.
            if hi - lo < 30 { let mid = (hi + lo) / 2; lo = mid - 15; hi = mid + 15 }
            let left: CGFloat = compact ? 0 : 38, bottom: CGFloat = compact ? 0 : 16, top: CGFloat = compact ? 2 : 18
            let w = size.width - left, h = size.height - bottom - top
            func x(_ s: Double) -> CGFloat { left + w * CGFloat(s / L) }
            func y(_ e: Double) -> CGFloat { top + h * CGFloat(1 - (e - lo) / (hi - lo)) * 0.92 }
            let base = top + h

            // Banners: a band over the road they cover.
            for seg in lap.segments {
                let r = CGRect(x: x(seg.start), y: top, width: max(x(seg.end) - x(seg.start), 2), height: h)
                let c: Color = seg.kind == .kom ? .pink : .green
                g.fill(Path(r), with: .color(c.opacity(0.10)))
                if !compact {
                    g.draw(Text((seg.kind == .kom ? "⛰ " : "⚡︎ ") + seg.name).font(.system(size: 9, weight: .semibold)).foregroundStyle(c.opacity(0.9)),
                           at: CGPoint(x: r.midX, y: top - 8))
                }
            }
            // The road in its gradients' colours: one shape for each stretch of the same colour, so no seams show.
            var i = 0
            while i < pts.count - 1 {
                let band = Self.band((pts[i].grade + pts[i + 1].grade) / 2)
                var j = i + 1
                while j < pts.count - 1, Self.band((pts[j].grade + pts[j + 1].grade) / 2) == band { j += 1 }
                var p = Path()
                p.move(to: CGPoint(x: x(pts[i].s), y: base))
                for k in i...j { p.addLine(to: CGPoint(x: x(pts[k].s), y: y(pts[k].e))) }
                p.addLine(to: CGPoint(x: x(pts[j].s), y: base))
                p.closeSubpath()
                g.fill(p, with: .color(Self.bands[band].opacity(0.75)))
                i = j
            }
            var line = Path()
            for (i, p) in pts.enumerated() { i == 0 ? line.move(to: CGPoint(x: x(p.s), y: y(p.e))) : line.addLine(to: CGPoint(x: x(p.s), y: y(p.e))) }
            g.stroke(line, with: .color(.white.opacity(0.85)), lineWidth: compact ? 1 : 1.5)
            // The start and finish line.
            g.fill(Path(CGRect(x: x(0), y: top, width: 2, height: h)), with: .color(.yellow.opacity(0.8)))

            // The riders: people as dots, bots as diamonds, the selected one bigger and named.
            for r in riders.sorted(by: { ($0.key == selected ? 1 : 0) < ($1.key == selected ? 1 : 0) }) {
                let at = CGPoint(x: x(r.lapPos.truncatingRemainder(dividingBy: L)), y: y(r.elevation))
                let big = r.key == selected
                let rad: CGFloat = big ? 6 : (compact ? 3 : 4.5)
                let color: Color = r.isBot ? (r.race != 0 ? .orange : .purple) : (r.race != 0 ? .yellow : (r.flags.contains(.drafting) ? .cyan : .green))
                var shape = Path()
                if r.isBot {
                    shape.move(to: CGPoint(x: at.x, y: at.y - rad))
                    shape.addLine(to: CGPoint(x: at.x + rad, y: at.y))
                    shape.addLine(to: CGPoint(x: at.x, y: at.y + rad))
                    shape.addLine(to: CGPoint(x: at.x - rad, y: at.y))
                    shape.closeSubpath()
                } else {
                    shape = Path(ellipseIn: CGRect(x: at.x - rad, y: at.y - rad, width: rad * 2, height: rad * 2))
                }
                g.fill(shape, with: .color(color))
                g.stroke(shape, with: .color(.black.opacity(0.6)), lineWidth: 0.8)
                if big {
                    g.draw(Text("\(r.flag) \(r.name) · \(String(format: "%+.1f%%", r.grade))").font(.system(size: 11, weight: .bold)),
                           at: CGPoint(x: at.x, y: at.y - 14))
                }
            }

            guard !compact else { return }
            // Scales: height on the left, distance along the bottom.
            let label = Font.system(size: 9).monospacedDigit()
            g.draw(Text("\(Int(hi.rounded())) m").font(label).foregroundStyle(.secondary), at: CGPoint(x: left / 2, y: y(hi)), anchor: .center)
            g.draw(Text("\(Int(lo.rounded())) m").font(label).foregroundStyle(.secondary), at: CGPoint(x: left / 2, y: y(lo)), anchor: .center)
            let km = L / 1000
            let step = km > 12 ? 2.0 : (km > 5 ? 1.0 : 0.5)
            var k = 0.0
            while k <= km + 1e-6 {
                g.draw(Text(k == 0 ? "0 km" : String(format: step < 1 ? "%.1f" : "%.0f", k)).font(label).foregroundStyle(.secondary),
                       at: CGPoint(x: x(k * 1000), y: base + 8), anchor: k == 0 ? .leading : .center)
                k += step
            }
        }
    }

    /// The gradient's colour: blue downhill, green flat, then yellow, orange, red and magenta as it steepens.
    static func color(_ grade: Double) -> Color { bands[band(grade)] }

    static let bands = [Color(red: 0.25, green: 0.55, blue: 1), Color(red: 0.2, green: 0.75, blue: 0.45), Color(red: 0.85, green: 0.85, blue: 0.25),
                        Color(red: 1, green: 0.6, blue: 0.2), Color(red: 0.95, green: 0.3, blue: 0.25), Color(red: 0.85, green: 0.15, blue: 0.55)]

    static func band(_ grade: Double) -> Int {
        switch grade {
        case ..<(-2): 0
        case ..<2: 1
        case ..<4: 2
        case ..<7: 3
        case ..<10: 4
        default: 5
        }
    }
}

/// The profile with a line of facts above it, for the course pane and the live race.
struct ProfileCard: View {
    let lap: MapLap
    let riders: [RiderRow]
    var selected: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("PROFILE").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                Text(String(format: "%.1f km lap · %.0f m climbing", lap.length / 1000, lap.course.ascent)).font(.caption).foregroundStyle(.secondary)
                Spacer()
                let climbing = riders.filter { $0.grade >= 4 }.count
                if climbing > 0 { Text("\(climbing) on a climb").font(.caption).foregroundStyle(.orange) }
            }
            ProfileView(lap: lap, riders: riders, selected: selected)
        }
    }
}
