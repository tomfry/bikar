import SwiftUI
import simd
import BikarCore

/// A course drawn from its design (and its river), with every rider on it as a dot where they are now.
struct CourseCanvas: View {
    let design: RouteDesign
    let riders: [RiderRow]
    let selected: String?
    var labels = true

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            Canvas { g, size in
                let lap = MapLap.of(design)
                let main = lap.drawn
                let box = bounds(main.pts)
                func map(_ p: SIMD2<Double>) -> CGPoint {
                    let s = min(size.width / box.size.x, size.height / box.size.y) * 0.92
                    let off = SIMD2(Double(size.width), Double(size.height)) / 2 - (box.lo + box.size / 2) * s
                    return CGPoint(x: p.x * s + off.x, y: p.y * s + off.y)
                }
                if design.river.count > 1 {
                    var river = Path()
                    for (i, p) in design.catmullRomOpen(design.river).enumerated() { i == 0 ? river.move(to: map(p)) : river.addLine(to: map(p)) }
                    let w = design.riverWidth / (design.metresPerUnit ?? 1)
                    let s = min(size.width / box.size.x, size.height / box.size.y) * 0.92
                    g.stroke(river, with: .color(.blue.opacity(0.35)), style: StrokeStyle(lineWidth: max(4, w * s), lineCap: .round, lineJoin: .round))
                }
                var road = Path()
                for (i, p) in main.pts.enumerated() { i == 0 ? road.move(to: map(p)) : road.addLine(to: map(p)) }
                g.stroke(road, with: .color(.cyan.opacity(0.25)), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                g.stroke(road, with: .color(.cyan), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                for split in design.splits {
                    var b = Path()
                    for (i, p) in design.branch(split, main: main).enumerated() { i == 0 ? b.move(to: map(p)) : b.addLine(to: map(p)) }
                    g.stroke(b, with: .color(.white.opacity(0.6)), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
                if labels {
                    for l in design.landmarks {
                        let p = map(l.at)
                        g.fill(Path(ellipseIn: CGRect(x: p.x - 2, y: p.y - 2, width: 4, height: 4)), with: .color(.yellow.opacity(0.6)))
                        g.draw(Text(landmarkName(l.kind)).font(.system(size: 9)).foregroundStyle(.yellow.opacity(0.7)), at: CGPoint(x: p.x, y: p.y - 9))
                    }
                }
                if let start = main.pts.first {
                    let p = map(start)
                    g.fill(Path(CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(.yellow))
                }
                for r in riders {
                    let u = lap.mainEquivalent(line: r.line, s: r.s) / lap.length
                    var pt = RouteDesign.point(main, at: u)
                    if r.line >= 0, let f = lap.forks.first(where: { $0.id == r.line }), let split = design.splits.first(where: { abs($0.u0 - f.u0) < 1e-9 }) {
                        let br = design.branch(split, main: main)
                        let i = Int((r.s / max(f.altLength, 1)).clamped(0, 1) * Double(br.count - 1))
                        pt = br[i]
                    }
                    let p = map(pt)
                    let big = r.key == selected
                    let color: Color = r.race != 0 ? .yellow : (r.flags.contains(.drafting) ? .cyan : .green)
                    let rad: CGFloat = big ? 7 : 4.5
                    if r.isBot {
                        // Bots are diamonds (yours with a white rim), people are dots.
                        var d = Path()
                        d.move(to: CGPoint(x: p.x, y: p.y - rad))
                        d.addLine(to: CGPoint(x: p.x + rad, y: p.y))
                        d.addLine(to: CGPoint(x: p.x, y: p.y + rad))
                        d.addLine(to: CGPoint(x: p.x - rad, y: p.y))
                        d.closeSubpath()
                        g.fill(d, with: .color(r.race != 0 ? .orange : .purple))
                        if r.mine { g.stroke(d, with: .color(.white.opacity(0.8)), lineWidth: 1) }
                    } else {
                        g.fill(Path(ellipseIn: CGRect(x: p.x - rad, y: p.y - rad, width: rad * 2, height: rad * 2)), with: .color(color))
                    }
                    if labels { g.draw(Text("\(r.flag) \(r.name)").font(.system(size: 10, weight: .semibold)), at: CGPoint(x: p.x, y: p.y + 12)) }
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(design.name)'s course, seen from above, with \(peopleAndBots(riders))")
    }

    private func bounds(_ pts: [SIMD2<Double>]) -> (lo: SIMD2<Double>, size: SIMD2<Double>) {
        var lo = pts.first ?? .zero, hi = lo
        for p in pts { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        return (lo, simd_max(hi - lo, SIMD2(0.05, 0.05)))
    }

    private func landmarkName(_ k: String) -> String {
        k.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression).capitalized
    }
}

/// One course: its drawing, its profile and everyone on it, under the name of the map it's on.
struct CoursePane: View {
    @Environment(MonitorModel.self) private var model
    let index: Int
    @State private var selected: String?

    var body: some View {
        if let d = MapLibrary.find(index: index) {
            let lap = MapLap.of(d)
            let rows = model.riders(onCourse: index)
            VSplitView {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(MapGroups.mapName(of: d) + " ›").font(.title2).foregroundStyle(.secondary)
                        Text(d.name).font(.title2.bold())
                        Text(String(format: "%.2f km lap · %.0f m climbing · %d fork%@ · hash %@", lap.length / 1000, lap.course.ascent,
                                    lap.forks.count, lap.forks.count == 1 ? "" : "s", lap.physicsHash))
                            .foregroundStyle(.secondary)
                    }
                    CourseCanvas(design: d, riders: rows, selected: selected)
                    Text("People: ● racing  ● free riding  ● drafting · Bots: ◆ riding  ◆ racing (yours rimmed) · ■ start/finish").font(.caption).foregroundStyle(.secondary)
                    ProfileCard(lap: lap, riders: rows, selected: selected).frame(height: 150)
                }
                .padding(16)
                .frame(minHeight: 480)
                RidersTable(rows: rows, selection: $selected)
            }
        }
    }
}
