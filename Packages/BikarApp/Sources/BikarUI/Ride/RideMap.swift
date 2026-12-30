import SwiftUI
import BikarCore
import simd
import BikarApp

/// The small map on the road's panel, as cycling games have one: the course round you from above, north up,
/// the road ahead bright and the rest dim, the coast and lakes of a built-in map under it, the other riders as dots in
/// their colours and you as an arrow the way you're riding. It follows you, about two kilometres across (the whole
/// course, if it's smaller than that). Hidden with the minimal stats.
struct RideMap: View {
    let source: RoadSource

    /// The metres the map shows across its longer side.
    static let span = 2_000.0
    /// The metres of road ahead drawn bright.
    static let ahead = 1_500.0

    var body: some View {
        let picture = source.map()
        // The canvas draws from the picture alone, off the main actor if SwiftUI wants (as it can lay a view out there).
        Canvas(renderer: { @Sendable (ctx: inout GraphicsContext, size: CGSize) in
            // (The panel's round top corners, cut as the map is drawn: `dash` has no mask.)
            ctx.clip(to: UnevenRoundedRectangle(topLeadingRadius: DashShape.corner, topTrailingRadius: DashShape.corner).path(in: CGRect(origin: .zero, size: size)))
            Self.draw(picture, in: &ctx, size: size)
        })
            .keepsLeftToRight()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// What the map shows, worked out on the main actor: the canvas only draws it.
    struct Picture: Sendable {
        /// What's shown, in the course's unit box: its middle, and what must fit across its longer side, or (`whole`) both ways.
        var centre = SIMD2<Double>.zero
        var across = 1.0
        var whole: SIMD2<Double>?
        var land: [Shape] = []
        var lakes: [Shape] = []
        var road = Path()
        var branches: [Path] = []
        var ahead: [SIMD2<Double>] = []
        var riders: [(at: SIMD2<Double>, color: Color)] = []
        var you = SIMD2<Double>.zero
        /// The way you're riding, in the unit box (x east, y south).
        var heading = SIMD2<Double>(0, -1)
    }

    /// A ring of the coast or a lake, as a path made once in the unit box, and the box it lies in.
    struct Shape: Sendable {
        let path: Path
        let box: CGRect

        init(_ ring: [SIMD2<Double>]) {
            path = RideMap.path(ring, closed: true)
            box = path.boundingRect
        }
    }

    nonisolated static func path(_ pts: [SIMD2<Double>], closed: Bool = false) -> Path {
        var path = Path()
        for (i, q) in pts.enumerated() {
            let p = CGPoint(x: q.x, y: q.y)
            i == 0 ? path.move(to: p) : path.addLine(to: p)
        }
        if closed { path.closeSubpath() }
        return path
    }

    /// What doesn't move on a course's map: its road, its forks' roads, its bounds, and a built-in map's coast and
    /// lakes (in the same unit box as its courses). Worked out once per course.
    struct Ground {
        var road = Path()
        var branches: [Path] = []
        var lo = SIMD2<Double>.zero, hi = SIMD2<Double>.zero
        var land: [Shape] = []
        var lakes: [Shape] = []
    }

    @MainActor private static var grounds: [String: Ground] = [:]

    @MainActor static func ground(_ design: RouteDesign, _ line: (pts: [SIMD2<Double>], cum: [Double])) -> Ground {
        if let g = grounds[design.id] { return g }
        var g = Ground()
        g.road = path(line.pts)
        g.branches = design.splits.map { path(design.branch($0, main: line)) }
        g.lo = line.pts[0]; g.hi = g.lo
        for q in line.pts { g.lo = simd_min(g.lo, q); g.hi = simd_max(g.hi, q) }
        if let pack = BuiltInPacks.pack(of: design), let terrain = pack.file.world.terrain {
            let box = pack.file.world.box
            g.land = terrain.coasts.map { Shape($0.map(box.unit)) }
            g.lakes = terrain.lakes.map { Shape($0.points.map(box.unit)) }
        }
        grounds[design.id] = g
        return g
    }

    @MainActor static func picture(_ engine: RideEngine) -> Picture {
        picture(engine.course.request.design, at: engine.distance,
                riders: engine.standings.filter { !$0.isUser && !$0.out }.map { ($0.distance, Color(hex: $0.colorHex)) })
    }

    /// Riding with others: people in white, bots dimmer.
    @MainActor static func picture(_ session: MultiplayerSession) -> Picture {
        let at = session.you.s
        return picture(session.design, at: at, riders: session.riders.map { (at + $0.gap, $0.isBot ? Theme.violet : .white) })
    }

    @MainActor private static func picture(_ design: RouteDesign, at distance: Double, riders: [(at: Double, color: Color)]) -> Picture {
        let lap = MapLap.of(design)
        let line = lap.drawn
        guard line.pts.count > 1, let drawnLength = line.cum.last, drawnLength > 0, lap.length > 0 else { return Picture() }
        let ground = Self.ground(design, line)
        // Metres along the lap to the unit box's distances along the drawn road (they differ a little: the legs set the
        // lap's length).
        let perMetre = drawnLength / lap.length
        func u(_ metres: Double) -> Double {
            let f = metres / lap.length
            return design.isLoop ? f - f.rounded(.down) : min(max(f, 0), 1)
        }
        func at(_ metres: Double) -> SIMD2<Double> { RouteDesign.point(line, at: u(metres)) }

        var p = Picture()
        p.road = ground.road
        p.branches = ground.branches
        p.land = ground.land
        p.lakes = ground.lakes
        p.you = at(distance)
        let next = at(distance + 25)
        if simd_length(next - p.you) > 1e-9 { p.heading = simd_normalize(next - p.you) }
        let steps = 30
        p.ahead = (0...steps).map { at(distance + ahead * Double($0) / Double(steps)) }
        p.riders = riders.map { (at($0.at), $0.color) }

        // The window: two kilometres across round you, or the whole course where it's smaller.
        let whole = ground.hi - ground.lo
        p.across = span * perMetre
        if max(whole.x, whole.y) <= p.across {
            p.centre = (ground.lo + ground.hi) / 2
            p.whole = whole * 1.15
        } else {
            p.centre = p.you
        }
        return p
    }

    nonisolated static func draw(_ p: Picture, in ctx: inout GraphicsContext, size: CGSize) {
        guard !p.road.isEmpty else { return }
        let scale = p.whole.map { min(size.width / max($0.x, 1e-9), size.height / max($0.y, 1e-9)) } ?? max(size.width, size.height) / p.across
        func map(_ q: SIMD2<Double>) -> CGPoint {
            CGPoint(x: size.width / 2 + (q.x - p.centre.x) * scale, y: size.height / 2 + (q.y - p.centre.y) * scale)
        }
        // The unit box to the canvas, for the shapes made ahead; the rings that don't reach the window are left out.
        let toCanvas = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: size.width / 2 - p.centre.x * scale, ty: size.height / 2 - p.centre.y * scale)
        let window = CGRect(origin: .zero, size: size).applying(toCanvas.inverted())
        func shown(_ shapes: [Shape]) -> [Path] { shapes.filter { $0.box.intersects(window) }.map { $0.path.applying(toCanvas) } }
        // Sea under everything where the map has a coast; land over it, lakes over the land.
        if !p.land.isEmpty {
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.cyan.opacity(0.1)))
            let land = shown(p.land)
            for ring in land { ctx.fill(ring, with: .color(Theme.bg.opacity(0.85))) }
            for ring in land { ctx.fill(ring, with: .color(Theme.lime.opacity(0.1))) }
        }
        for lake in shown(p.lakes) { ctx.fill(lake, with: .color(Theme.cyan.opacity(0.22))) }

        let round = StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
        ctx.stroke(p.road.applying(toCanvas), with: .color(.white.opacity(0.5)), style: round)
        for b in p.branches {
            ctx.stroke(b.applying(toCanvas), with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 3]))
        }
        let ahead = path(p.ahead).applying(toCanvas)
        ctx.stroke(ahead, with: .color(Theme.cyan.opacity(0.35)), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
        ctx.stroke(ahead, with: .color(Theme.cyan), style: round)

        for r in p.riders {
            let c = map(r.at)
            let dot = CGRect(x: c.x - 3.5, y: c.y - 3.5, width: 7, height: 7)
            ctx.fill(Path(ellipseIn: dot.insetBy(dx: -1.2, dy: -1.2)), with: .color(.black.opacity(0.7)))
            ctx.fill(Path(ellipseIn: dot), with: .color(r.color))
        }

        // You: an arrow the way you're riding.
        let c = map(p.you)
        let f = CGPoint(x: p.heading.x, y: p.heading.y)
        let side = CGPoint(x: -f.y, y: f.x)
        var arrow = Path()
        arrow.move(to: CGPoint(x: c.x + f.x * 8, y: c.y + f.y * 8))
        arrow.addLine(to: CGPoint(x: c.x - f.x * 5 + side.x * 5.5, y: c.y - f.y * 5 + side.y * 5.5))
        arrow.addLine(to: CGPoint(x: c.x - f.x * 2, y: c.y - f.y * 2))
        arrow.addLine(to: CGPoint(x: c.x - f.x * 5 - side.x * 5.5, y: c.y - f.y * 5 - side.y * 5.5))
        arrow.closeSubpath()
        ctx.fill(arrow, with: .color(.black.opacity(0.7)))
        ctx.stroke(arrow, with: .color(.black.opacity(0.7)), lineWidth: 3)
        ctx.fill(arrow, with: .color(Theme.yellow))
    }
}
