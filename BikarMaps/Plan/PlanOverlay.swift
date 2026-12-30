import UIKit
import Observation
import simd
import BikarCore
import BikarEngine

/// Draws everything on Plan's map over its underlay: the country (regions, hills, water, villages, roads), the routes
/// with their start lines, forks and named legs, the zones, the placed models, and the selection's handles.
final class PlanOverlayView: UIView {
    private unowned let canvas: PlanCanvasView
    private var state: PlanState { canvas.state }

    init(canvas: PlanCanvasView) {
        self.canvas = canvas
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    private final class Again: @unchecked Sendable {
        weak var view: UIView?
        init(_ v: UIView) { view = v }
        func fire() { DispatchQueue.main.async { [self] in MainActor.assumeIsolated { view?.setNeedsDisplay() } } }
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let again = Again(self)
        withObservationTracking {
            render(ctx)
        } onChange: {
            again.fire()
        }
    }

    // MARK: Colours

    static let routeColours: [UInt32] = [0xFF5A1F, 0x2F7DF6, 0x1FA971, 0xB84FE0, 0xE8A317, 0xE8436F, 0x14A8B8, 0x7A5CFF]
    static func routeColour(_ i: Int) -> UIColor { UIColor(hex: routeColours[i % routeColours.count]) }

    static func biomeColour(_ b: String) -> UIColor {
        switch b {
        case "coast": UIColor(hex: 0x3FA9C9)
        case "village": UIColor(hex: 0x86BC52)
        case "forest": UIColor(hex: 0x2E7D3A)
        case "desert": UIColor(hex: 0xD9B36C)
        case "alpine": UIColor(hex: 0x8E9AA6)
        case "snow": UIColor(hex: 0xDDE6EE)
        case "city": UIColor(hex: 0x8D8F99)
        case "grid": UIColor(hex: 0xC040FF)
        case "mars": UIColor(hex: 0xC4562F)
        default: UIColor(hex: 0x9A9A9A)
        }
    }

    static let accent = UIColor(hex: 0xFF5A1F)
    static let selectionColour = UIColor(hex: 0xFFD21F)
    private var dark: Bool { traitCollection.userInterfaceStyle == .dark }
    private var ink: UIColor { dark ? UIColor(white: 0.95, alpha: 1) : UIColor(white: 0.08, alpha: 1) }
    private var paper: UIColor { dark ? UIColor(white: 0.1, alpha: 1) : UIColor(white: 1, alpha: 1) }

    // MARK: Drawing

    private func render(_ ctx: CGContext) {
        let d = state.doc
        let layers = state.layers
        _ = state.selection
        _ = state.hover
        let plain = canvas.underlay.kind == .plain || canvas.underlay.tiles.isEmpty

        // The ground: plain country's colours, or nothing under a picture.
        if plain {
            let land = dark ? UIColor(hex: 0x2A2D27) : UIColor(hex: 0xEEF0E6)
            let sea = dark ? UIColor(hex: 0x1B2E3D) : UIColor(hex: 0xB9D7EA)
            ctx.setFillColor((d.coasts.isEmpty ? land : sea).cgColor)
            ctx.fill(bounds)
            if !d.coasts.isEmpty {
                ctx.setFillColor(land.cgColor)
                for c in d.coasts where c.count >= 3 { ctx.addPath(path(c, closed: true)); ctx.fillPath() }
            }
        } else if canvas.underlay.kind == .appleMap || canvas.underlay.kind == .satellite {
            // Apple's map is under everything; a light veil keeps the drawing readable.
            ctx.setFillColor((dark ? UIColor.black : UIColor.white).withAlphaComponent(0.12).cgColor)
            ctx.fill(bounds)
        }

        drawBox(ctx, d)
        if layers.contains(.regions) { drawRegions(ctx, d, plain: plain) }
        if layers.contains(.hills) { drawHills(ctx, d) }
        if layers.contains(.water) { drawWater(ctx, d, plain: plain) }
        if layers.contains(.roads) { drawNetwork(ctx, d) }
        if layers.contains(.villages) { drawVillages(ctx, d) }
        if layers.contains(.zones) { drawZones(ctx, d) }
        // What's placed goes under the routes (so a road is never lost under its own furniture); the selected one on top.
        if layers.contains(.placements) { drawPlacements(ctx, d, selectedOnly: false) }
        drawRoutes(ctx, d)
        if layers.contains(.placements) { drawPlacements(ctx, d, selectedOnly: true) }
        drawLandmarks(ctx, d)
        drawSelection(ctx, d)
        drawGhost(ctx)
        drawWords()
        drawScale(ctx)
    }

    private func path(_ pts: [SIMD2<Double>], closed: Bool) -> CGPath {
        let p = CGMutablePath()
        guard let first = pts.first else { return p }
        p.move(to: canvas.view(first))
        for q in pts.dropFirst() { p.addLine(to: canvas.view(q)) }
        if closed { p.closeSubpath() }
        return p
    }

    private func visibleRect(margin: Double = 0) -> CGRect { canvas.visible.insetBy(dx: -margin, dy: -margin) }

    private func onScreen(_ m: SIMD2<Double>, margin: Double = 0) -> Bool {
        visibleRect(margin: margin).contains(CGPoint(x: m.x, y: m.y))
    }

    private func drawBox(_ ctx: CGContext, _ d: PlanDoc) {
        let a = canvas.view(d.box.origin), b = canvas.view(d.box.origin + SIMD2(d.box.size, d.box.size))
        ctx.saveGState()
        ctx.setStrokeColor(ink.withAlphaComponent(0.35).cgColor)
        ctx.setLineWidth(1)
        ctx.setLineDash(phase: 0, lengths: [6, 5])
        ctx.stroke(CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y))
        ctx.restoreGState()
    }

    private func drawRegions(_ ctx: CGContext, _ d: PlanDoc, plain: Bool) {
        let labels = state.layers.contains(.labels)
        for (i, r) in d.regions.enumerated() {
            let c = canvas.view(r.centre), rad = CGFloat(r.radius * canvas.scale)
            let circle = CGRect(x: c.x - rad, y: c.y - rad, width: 2 * rad, height: 2 * rad)
            guard circle.intersects(bounds.insetBy(dx: -4, dy: -4)) else { continue }
            let col = Self.biomeColour(r.biome)
            let selected = state.selection == .region(i), hovered = state.hover == .region(i)
            if plain || selected {
                ctx.setFillColor(col.withAlphaComponent(plain ? 0.30 : 0.14).cgColor)
                ctx.fillEllipse(in: circle)
            }
            ctx.setStrokeColor(col.withAlphaComponent(selected ? 1 : hovered ? 0.9 : plain ? 0.55 : 0.4).cgColor)
            ctx.setLineWidth(selected ? 2.5 : hovered ? 1.8 : 1)
            ctx.strokeEllipse(in: circle)
            handle(ctx, c, size: 7, fill: col, ring: selected)
            if labels {
                // A big region is named just inside its top edge, where it's out of the way; a small one under its middle.
                let top = CGPoint(x: c.x, y: max(c.y - rad + 8, bounds.minY + 6))
                let at = rad > 110 && top.y < c.y - 30 ? top : CGPoint(x: c.x, y: c.y + 9)
                label(r.name.isEmpty || r.name == Self.biomeTitle(r.biome) ? Self.biomeTitle(r.biome) : "\(r.name) · \(Self.biomeTitle(r.biome))", at: at, size: 11, weight: .semibold, colour: ink, rank: selected ? 0 : 4)
            }
        }
    }

    static func biomeTitle(_ b: String) -> String { Biome(fileName: b)?.name ?? b }

    static func hillAxis(_ h: PlanDoc.Hill, _ axis: Int) -> SIMD2<Double> {
        let a = h.rotation * .pi / 180
        let local = axis == 0 ? SIMD2(h.sigma.x, 0) : SIMD2(0, h.sigma.y)
        return h.centre + SIMD2(local.x * cos(a) - local.y * sin(a), local.x * sin(a) + local.y * cos(a))
    }

    private func drawHills(_ ctx: CGContext, _ d: PlanDoc) {
        for (i, h) in d.hills.enumerated() {
            guard onScreen(h.centre, margin: max(h.sigma.x, h.sigma.y) * 2.2) else { continue }
            let c = canvas.view(h.centre)
            let col = h.height >= 0 ? UIColor(hex: 0x9A6230) : UIColor(hex: 0x4F6C8C)
            let selected = state.selection == .hill(i)
            ctx.saveGState()
            ctx.translateBy(x: c.x, y: c.y)
            ctx.rotate(by: CGFloat(h.rotation * .pi / 180))
            let rings: [Double] = selected ? [1, 2] : [1]
            for (k, f) in rings.enumerated() {
                let rx = CGFloat(h.sigma.x * f * canvas.scale), ry = CGFloat(h.sigma.y * f * canvas.scale)
                ctx.setStrokeColor(col.withAlphaComponent(selected ? 0.95 : 0.45).cgColor)
                ctx.setLineWidth(selected ? 2 : 1)
                ctx.setLineDash(phase: 0, lengths: k == 0 ? [] : [4, 4])
                ctx.strokeEllipse(in: CGRect(x: -rx, y: -ry, width: 2 * rx, height: 2 * ry))
            }
            ctx.restoreGState()
            handle(ctx, c, size: 7, fill: col, ring: selected, shape: .triangle)
            if state.layers.contains(.labels) {
                label(String(format: "%@%.0f m", h.height >= 0 ? "+" : "", h.height), at: CGPoint(x: c.x, y: c.y + 8), size: 10, weight: .medium, colour: col, rank: 6)
            }
        }
    }

    private func drawWater(_ ctx: CGContext, _ d: PlanDoc, plain: Bool) {
        let water = state.waterColour.map({ UIColor(hex: $0) }) ?? UIColor(hex: 0x3A8FD8)
        // Coasts: the land's edge.
        for (i, c) in d.coasts.enumerated() where c.count >= 3 {
            let selected = state.selection == .coast(i) || { if case .coastPoint(i, _)? = state.selection { true } else { false } }()
            ctx.setStrokeColor(UIColor(hex: 0xC9A86A).withAlphaComponent(selected ? 1 : plain ? 0.8 : 0.6).cgColor)
            ctx.setLineWidth(selected ? 2.5 : 1.4)
            ctx.addPath(path(c, closed: true))
            ctx.strokePath()
        }
        for r in d.rivers where r.points.count >= 2 {
            let line = RouteDesign.catmullRom(r.points, closed: false, samples: max(r.points.count * 12, 48))
            ctx.setStrokeColor(water.withAlphaComponent(plain ? 0.75 : 0.4).cgColor)
            ctx.setLineWidth(max(CGFloat(r.width * canvas.scale), 2))
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.addPath(path(line, closed: false))
            ctx.strokePath()
        }
        for (i, l) in d.lakes.enumerated() where l.points.count >= 3 {
            let selected: Bool = switch state.selection {
            case .lake(i)?, .lakePoint(i, _)?: true
            default: false
            }
            ctx.setFillColor(water.withAlphaComponent(0.6).cgColor)
            ctx.addPath(path(l.points, closed: true))
            ctx.fillPath()
            ctx.setStrokeColor((selected ? Self.selectionColour : water.planDarker(0.25)).cgColor)
            ctx.setLineWidth(selected ? 2.5 : 1.2)
            ctx.addPath(path(l.points, closed: true))
            ctx.strokePath()
            if state.layers.contains(.labels), let n = l.name {
                label(n, at: canvas.view(PlanState.centroid(l.points)), size: 10, weight: .medium, colour: ink, rank: 4)
            }
        }
    }

    private func drawNetwork(_ ctx: CGContext, _ d: PlanDoc) {
        guard !d.roads.isEmpty else { return }
        let vis = visibleRect(margin: 50)
        ctx.setStrokeColor(ink.withAlphaComponent(0.32).cgColor)
        ctx.setLineWidth(max(min(CGFloat(6 * canvas.scale), 3), 0.8))
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        let p = CGMutablePath()
        for (k, road) in d.roads.enumerated() where road.count >= 2 {
            if k < d.roadBounds.count, !d.roadBounds[k].intersects(vis) { continue }
            p.move(to: canvas.view(road[0]))
            for q in road.dropFirst() { p.addLine(to: canvas.view(q)) }
        }
        ctx.addPath(p)
        ctx.strokePath()
    }

    private func drawVillages(_ ctx: CGContext, _ d: PlanDoc) {
        let col = UIColor(hex: 0xB0663A)
        for (i, v) in d.villages.enumerated() {
            guard onScreen(v.centre, margin: v.radius) else { continue }
            let c = canvas.view(v.centre), r = CGFloat(v.radius * canvas.scale)
            let selected = state.selection == .village(i)
            ctx.saveGState()
            ctx.setStrokeColor(col.withAlphaComponent(selected ? 1 : 0.7).cgColor)
            ctx.setLineWidth(selected ? 2.2 : 1.2)
            ctx.setLineDash(phase: 0, lengths: [2, 3])
            ctx.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            ctx.restoreGState()
            if let sq = v.square {
                let s = CGFloat(sq * canvas.scale)
                ctx.setFillColor(col.withAlphaComponent(0.25).cgColor)
                ctx.fillEllipse(in: CGRect(x: c.x - s, y: c.y - s, width: 2 * s, height: 2 * s))
            }
            handle(ctx, c, size: 8, fill: col, ring: selected, shape: .square)
            if state.layers.contains(.labels) { label(v.name, at: CGPoint(x: c.x, y: c.y + 9), size: 11, weight: .semibold, colour: col.planDarker(dark ? -0.4 : 0.2), rank: selected ? 0 : 3) }
        }
    }

    static func within(_ u: Double, _ from: Double, _ to: Double) -> Bool {
        to >= from ? (u >= from && u <= to) : (u >= from || u <= to)
    }

    private func drawZones(_ ctx: CGContext, _ d: PlanDoc) {
        for (i, z) in d.zones.enumerated() {
            guard let r = d.routeIndex(z.route), state.layers.contains(.otherRoutes) || r == state.active,
                  let c = state.curves[ifAny: r] else { continue }
            let line = c.stretch(from: z.from, to: z.to)
            let col = z.colour.map({ UIColor(hex: $0) }) ?? UIColor(hex: 0x9B6BFF)
            let selected = state.selection == .zone(i), hovered = state.hover == .zone(i)
            ctx.setLineCap(.butt)
            ctx.setLineJoin(.round)
            if selected {
                ctx.setStrokeColor(Self.selectionColour.cgColor)
                ctx.setLineWidth(30)
                ctx.addPath(path(line, closed: false))
                ctx.strokePath()
            }
            ctx.setStrokeColor(col.withAlphaComponent(selected || hovered ? 0.8 : 0.45).cgColor)
            ctx.setLineWidth(25)
            ctx.addPath(path(line, closed: false))
            ctx.strokePath()
            if z.gate {
                for (u, on) in [(z.from, true), (z.to, true)] where on { gateMark(ctx, c, u) }
            }
        }
    }

    private func gateMark(_ ctx: CGContext, _ c: RouteCurve, _ u: Double) {
        let p = canvas.view(c.point(at: u))
        let t = c.tangent(at: u)
        let n = CGPoint(x: -t.y * 13, y: t.x * 13)
        ctx.setStrokeColor(UIColor(hex: 0xFF6A20).cgColor)
        ctx.setLineWidth(3)
        ctx.move(to: CGPoint(x: p.x - n.x, y: p.y - n.y))
        ctx.addLine(to: CGPoint(x: p.x + n.x, y: p.y + n.y))
        ctx.strokePath()
    }

    private func drawRoutes(_ ctx: CGContext, _ d: PlanDoc) {
        let a = state.active
        let others = state.layers.contains(.otherRoutes)
        // The other routes first, thin.
        if others {
            for (r, c) in state.curves.enumerated() where r != a {
                let hovered = state.hover?.routeIndex == r
                ctx.setStrokeColor(Self.routeColour(r).withAlphaComponent(hovered ? 0.95 : 0.6).cgColor)
                ctx.setLineWidth(hovered ? 4 : 2.5)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                ctx.setLineDash(phase: 0, lengths: [])
                ctx.addPath(path(c.pts, closed: false))
                ctx.strokePath()
            }
        }
        guard let route = d.routes[ifAny: a], let c = state.curves[ifAny: a] else { return }
        let colour = Self.routeColour(a)
        let selectedRoute = state.selection?.routeIndex == a

        // Its forks' other roads, dashed.
        for (f, b) in (state.branches[ifAny: a] ?? []).enumerated() {
            let sel: Bool = switch state.selection {
            case .fork(a, f)?, .forkPoint(a, f, _)?: true
            default: false
            }
            ctx.setLineCap(.round)
            ctx.setStrokeColor(paper.withAlphaComponent(0.85).cgColor)
            ctx.setLineWidth(6)
            ctx.addPath(path(b, closed: false))
            ctx.strokePath()
            ctx.saveGState()
            ctx.setStrokeColor((sel ? Self.selectionColour : colour).cgColor)
            ctx.setLineWidth(3.5)
            ctx.setLineDash(phase: 0, lengths: [7, 5])
            ctx.addPath(path(b, closed: false))
            ctx.strokePath()
            ctx.restoreGState()
            if let fork = route.forks[ifAny: f] {
                for u in [fork.start, fork.end] { handle(ctx, canvas.view(c.point(at: u)), size: 9, fill: paper, ring: false, shape: .diamond, stroke: colour) }
                for p in fork.points { handle(ctx, canvas.view(p), size: 7, fill: colour, ring: false, shape: .diamond) }
                if state.layers.contains(.labels), let n = fork.name, let mid = b[ifAny: b.count / 2] {
                    label(n, at: canvas.view(mid), size: 10, weight: .semibold, colour: colour, rank: 2)
                }
            }
        }

        // The named legs (climbs red, sprints green) under the road.
        let legs = route.legs
        if !legs.isEmpty {
            for (i, span) in LegsMath.spans(legs).enumerated() {
                let l = legs[i]
                let isClimb = l.name != nil && !l.isSprint
                guard l.isSprint || isClimb || state.selectedLeg == i && state.profileFork == nil else { continue }
                let line = c.stretch(from: span.from, to: span.to)
                let col: UIColor = state.selectedLeg == i && state.profileFork == nil ? Self.selectionColour
                    : l.isSprint ? UIColor(hex: 0x1FB45A) : UIColor(hex: 0xC4123F)
                ctx.setStrokeColor(col.withAlphaComponent(0.75).cgColor)
                ctx.setLineWidth(state.selectedLeg == i ? 19 : 15)
                ctx.setLineCap(.butt)
                ctx.addPath(path(line, closed: false))
                ctx.strokePath()
                if state.layers.contains(.labels), let n = l.name, let mid = line[ifAny: line.count / 2] {
                    let p = canvas.view(mid)
                    let ink = l.isSprint ? UIColor(hex: 0x1FB45A) : UIColor(hex: 0xC4123F)
                    label((l.isSprint ? "Sprint · " : "Climb · ") + n, at: CGPoint(x: p.x, y: p.y - 24), size: 11, weight: .bold, colour: ink.planDarker(dark ? -0.45 : 0.15), rank: 1)
                }
            }
        }

        // The road: a pale casing and the route's colour.
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(paper.withAlphaComponent(0.9).cgColor)
        ctx.setLineWidth(selectedRoute ? 9 : 7.5)
        ctx.addPath(path(c.pts, closed: false))
        ctx.strokePath()
        ctx.setStrokeColor((state.selection == .route(a) ? colour.planLighter(0.15) : colour).cgColor)
        ctx.setLineWidth(selectedRoute ? 5 : 4)
        ctx.addPath(path(c.pts, closed: false))
        ctx.strokePath()

        // Which way round: an arrow every so often.
        let every = 140.0 / canvas.scale
        if c.length > 0 {
            ctx.setFillColor(paper.cgColor)
            for s in RouteCurve.steps(c.length, every: every, from: every / 2) {
                let u = s / c.length
                let p = canvas.view(c.point(at: u))
                if bounds.insetBy(dx: -10, dy: -10).contains(p) {
                    let t = c.tangent(at: u)
                    arrow(ctx, at: p, dir: CGPoint(x: t.x, y: t.y), size: 5)
                }
            }
        }

        // The start line: a chequered bar across the road.
        startLine(ctx, c)

        // Where the profile's pointer is.
        if let u = state.profileHover {
            let p = canvas.view(c.point(at: u))
            ctx.setFillColor(Self.selectionColour.cgColor)
            ctx.setStrokeColor(ink.cgColor)
            ctx.setLineWidth(1.5)
            ctx.fillEllipse(in: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12))
            ctx.strokeEllipse(in: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12))
        }

        // Its points, when it's selected or close enough in to be worth grabbing.
        if canvas.showsPoints(of: a) {
            let vis = visibleRect(margin: 20 / canvas.scale)
            for (i, p) in route.points.enumerated() where vis.contains(CGPoint(x: p.x, y: p.y)) {
                let sel = state.selection == .routePoint(a, i), hov = state.hover == .routePoint(a, i)
                handle(ctx, canvas.view(p), size: sel ? 11 : hov ? 10 : 8, fill: sel ? Self.selectionColour : paper, ring: sel, stroke: colour)
            }
        }
    }

    private func startLine(_ ctx: CGContext, _ c: RouteCurve) {
        guard c.pts.count >= 2 else { return }
        let p = canvas.view(c.point(at: 0))
        let t = c.tangent(at: 0.0006)
        let n = CGPoint(x: -t.y, y: t.x)
        let half: CGFloat = 11, w: CGFloat = 5
        ctx.saveGState()
        ctx.translateBy(x: p.x, y: p.y)
        ctx.concatenate(CGAffineTransform(a: CGFloat(t.x), b: CGFloat(t.y), c: n.x, d: n.y, tx: 0, ty: 0))
        for k in 0..<6 {
            for row in 0..<2 {
                ctx.setFillColor(((k + row) % 2 == 0 ? UIColor.black : UIColor.white).cgColor)
                ctx.fill(CGRect(x: -w + CGFloat(row) * w, y: -half + CGFloat(k) * (2 * half / 6), width: w, height: 2 * half / 6))
            }
        }
        ctx.setStrokeColor(UIColor.black.cgColor)
        ctx.setLineWidth(1)
        ctx.stroke(CGRect(x: -w, y: -half, width: 2 * w, height: 2 * half))
        ctx.restoreGState()
        if state.layers.contains(.labels) {
            label("Start", at: CGPoint(x: p.x + n.x * 22, y: p.y + n.y * 22 - 6), size: 10, weight: .heavy, colour: ink, rank: 0)
        }
    }

    static func turnHandle(_ at: SIMD2<Double>, yaw: Double, scale: Double) -> SIMD2<Double> {
        let a = yaw * .pi / 180
        return at + SIMD2(sin(a), -cos(a)) * (26 / scale)
    }

    private func drawPlacements(_ ctx: CGContext, _ d: PlanDoc, selectedOnly: Bool) {
        let col = UIColor(hex: 0x7A3FD1)
        let vis = visibleRect(margin: 40 / canvas.scale)
        let many = d.placements.count > 400 && canvas.scale < 0.4
        let scenery = state.layers.contains(.scenery)
        for (i, pl) in d.placements.enumerated() {
            let selected = state.selection == .placement(i), hovered = state.hover == .placement(i)
            if selectedOnly != selected { continue }
            // Clearings are only room kept free: nothing to see. The rest of the scenery shows when asked for.
            if pl.kind == .clearing && !selected { continue }
            if pl.isScenery && !scenery && !selected { continue }
            if pl.kind == .tree, case .at(let at) = pl.place, !selected, !hovered {
                guard vis.contains(CGPoint(x: at.x, y: at.y)) else { continue }
                let p = canvas.view(at)
                let r: CGFloat = canvas.scale > 1 ? 4 : 2.5
                ctx.setFillColor(UIColor(hex: 0x2E8B3A).withAlphaComponent(0.85).cgColor)
                ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                continue
            }
            switch pl.place {
            case .at(let at):
                guard vis.contains(CGPoint(x: at.x, y: at.y)) else { continue }
                let p = canvas.view(at)
                if many && !selected {
                    ctx.setFillColor(col.withAlphaComponent(0.8).cgColor)
                    ctx.fillEllipse(in: CGRect(x: p.x - 2, y: p.y - 2, width: 4, height: 4))
                    continue
                }
                if selected, pl.clear > 0 {
                    let r = CGFloat(pl.clear * canvas.scale)
                    ctx.saveGState()
                    ctx.setStrokeColor(col.withAlphaComponent(0.6).cgColor)
                    ctx.setLineDash(phase: 0, lengths: [3, 3])
                    ctx.strokeEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                    ctx.restoreGState()
                }
                let a = pl.yaw * .pi / 180
                let tip = CGPoint(x: p.x + CGFloat(sin(a)) * 13, y: p.y - CGFloat(cos(a)) * 13)
                ctx.setStrokeColor((selected ? Self.selectionColour : col).cgColor)
                ctx.setLineWidth(2)
                ctx.move(to: p)
                ctx.addLine(to: tip)
                ctx.strokePath()
                let shape: HandleShape = switch pl.thing {
                case .model: .circle
                case .scene: .square
                case .billboard: .diamond
                }
                handle(ctx, p, size: selected || hovered ? 12 : 10, fill: selected ? Self.selectionColour : col, ring: selected, shape: shape, stroke: paper)
                if selected {
                    let h = canvas.view(Self.turnHandle(at, yaw: pl.yaw, scale: canvas.scale))
                    handle(ctx, h, size: 8, fill: paper, ring: false, stroke: col)
                }
                if state.layers.contains(.labels), selected || hovered || canvas.scale > 0.6 {
                    label(Self.shortName(pl), at: CGPoint(x: p.x, y: p.y + 9), size: 10, weight: .medium, colour: ink, rank: selected ? 0 : 5)
                }
            case .scatter(let c, let r, let n):
                guard onScreen(c, margin: r) else { continue }
                let p = canvas.view(c), rr = CGFloat(r * canvas.scale)
                ctx.saveGState()
                ctx.setFillColor(col.withAlphaComponent(0.08).cgColor)
                ctx.fillEllipse(in: CGRect(x: p.x - rr, y: p.y - rr, width: 2 * rr, height: 2 * rr))
                ctx.setStrokeColor((selected ? Self.selectionColour : col).withAlphaComponent(0.85).cgColor)
                ctx.setLineWidth(selected ? 2.2 : 1.2)
                ctx.setLineDash(phase: 0, lengths: [5, 3])
                ctx.strokeEllipse(in: CGRect(x: p.x - rr, y: p.y - rr, width: 2 * rr, height: 2 * rr))
                ctx.restoreGState()
                handle(ctx, p, size: 9, fill: col, ring: selected, shape: .circle, stroke: paper)
                if selected { handle(ctx, canvas.view(c + SIMD2(r, 0)), size: 8, fill: paper, ring: false, stroke: col) }
                if state.layers.contains(.labels) {
                    label("\(Self.shortName(pl)) ×\(n)", at: CGPoint(x: p.x, y: p.y + 9), size: 10, weight: .medium, colour: ink, rank: 5)
                }
            case .along(let route, let from, let to, let every, let side, let offset, let bend):
                guard let r = d.routeIndex(route), state.layers.contains(.otherRoutes) || r == state.active,
                      let c = state.curves[ifAny: r] else { continue }
                let sides: [Double] = switch side {
                case "left": [-offset]
                case "both": offset > 0 ? [offset, -offset] : [0]
                default: [offset]
                }
                for o in sides {
                    let line = c.beside(from: from, to: to, offset: o)
                    ctx.saveGState()
                    ctx.setStrokeColor((selected ? Self.selectionColour : col).withAlphaComponent(selected || hovered ? 0.95 : 0.6).cgColor)
                    ctx.setLineWidth(selected ? 3 : 2)
                    ctx.setLineDash(phase: 0, lengths: bend ? [] : [2, 4])
                    ctx.addPath(path(line, closed: false))
                    ctx.strokePath()
                    ctx.restoreGState()
                    // The copies, where they'd be far enough apart to see.
                    if let e = every, e > 0, e * canvas.scale > 5, c.length > 0 {
                        let span = RouteCurve.wrap(to - from) == 0 && to != from ? 1 : RouteCurve.wrap(to - from)
                        ctx.setFillColor(col.withAlphaComponent(0.8).cgColor)
                        for s in RouteCurve.steps(span * c.length, every: e) {
                            let u = from + s / c.length
                            let q = c.point(at: u), t = c.tangent(at: u)
                            let v = canvas.view(q + SIMD2(-t.y, t.x) * o)
                            if bounds.contains(v) { ctx.fillEllipse(in: CGRect(x: v.x - 2.5, y: v.y - 2.5, width: 5, height: 5)) }
                        }
                    }
                }
                if selected {
                    handle(ctx, canvas.view(c.point(at: from)), size: 11, fill: paper, ring: false, shape: .square, stroke: col)
                    handle(ctx, canvas.view(c.point(at: to)), size: 11, fill: col, ring: false, shape: .square, stroke: paper)
                }
            case .unreadable:
                continue
            }
        }
    }

    static func shortName(_ p: PlanDoc.Placement) -> String {
        switch p.kind {
        case .osmBuildings: return "Buildings (OpenStreetMap)"
        case .osmRoads: return "Side roads (OpenStreetMap)"
        case .clearing: return "Clearing (OpenStreetMap)"
        default: break
        }
        return switch p.thing {
        case .model(let n): n.hasPrefix("base:") ? String(n.dropFirst(5)) : n
        case .scene(let n): n
        case .billboard: "billboard"
        }
    }

    private func drawLandmarks(_ ctx: CGContext, _ d: PlanDoc) {
        guard state.layers.contains(.labels) || !d.landmarks.isEmpty else { return }
        for l in d.landmarks where onScreen(l.at) {
            let p = canvas.view(l.at)
            handle(ctx, p, size: 7, fill: UIColor(hex: 0x444C5C), ring: false, shape: .diamond, stroke: paper)
            if state.layers.contains(.labels), canvas.scale > 0.3 { label(l.kind, at: CGPoint(x: p.x, y: p.y + 7), size: 9, weight: .regular, colour: ink.withAlphaComponent(0.7), rank: 7) }
        }
    }

    private func drawSelection(_ ctx: CGContext, _ d: PlanDoc) {
        guard let s = state.selection else { return }
        switch s {
        case .region(let i):
            guard let r = d.regions[ifAny: i] else { return }
            handle(ctx, canvas.view(r.centre + SIMD2(r.radius, 0)), size: 10, fill: paper, ring: false, stroke: Self.biomeColour(r.biome))
        case .village(let i):
            guard let v = d.villages[ifAny: i] else { return }
            handle(ctx, canvas.view(v.centre + SIMD2(v.radius, 0)), size: 10, fill: paper, ring: false, stroke: UIColor(hex: 0xB0663A))
            if let sq = v.square { handle(ctx, canvas.view(v.centre + SIMD2(0, sq)), size: 8, fill: UIColor(hex: 0xB0663A), ring: false) }
        case .hill(let i):
            guard let h = d.hills[ifAny: i] else { return }
            handle(ctx, canvas.view(Self.hillAxis(h, 0)), size: 9, fill: paper, ring: false, stroke: UIColor(hex: 0x9A6230))
            handle(ctx, canvas.view(Self.hillAxis(h, 1)), size: 9, fill: paper, ring: false, stroke: UIColor(hex: 0x9A6230))
        case .lake(let l), .lakePoint(let l, _):
            guard let lake = d.lakes[ifAny: l] else { return }
            for (i, p) in lake.points.enumerated() {
                let sel = s == .lakePoint(l, i)
                handle(ctx, canvas.view(p), size: sel ? 11 : 8, fill: sel ? Self.selectionColour : paper, ring: sel, stroke: UIColor(hex: 0x2A6FB0))
            }
        case .coast(let c), .coastPoint(let c, _):
            guard let coast = d.coasts[ifAny: c] else { return }
            let vis = visibleRect(margin: 10 / canvas.scale)
            for (i, p) in coast.enumerated() where vis.contains(CGPoint(x: p.x, y: p.y)) {
                let sel = s == .coastPoint(c, i)
                handle(ctx, canvas.view(p), size: sel ? 10 : 7, fill: sel ? Self.selectionColour : paper, ring: sel, stroke: UIColor(hex: 0xA07A3A))
            }
        case .forkPoint(let r, let f, let i):
            if let p = d.routes[ifAny: r]?.forks[ifAny: f]?.points[ifAny: i] {
                handle(ctx, canvas.view(p), size: 11, fill: Self.selectionColour, ring: true, shape: .diamond)
            }
        case .zone(let i):
            guard let z = d.zones[ifAny: i], let r = d.routeIndex(z.route), let c = state.curves[ifAny: r] else { return }
            handle(ctx, canvas.view(c.point(at: z.from)), size: 12, fill: paper, ring: false, shape: .square, stroke: ink)
            handle(ctx, canvas.view(c.point(at: z.to)), size: 12, fill: ink, ring: false, shape: .square, stroke: paper)
        default: break
        }
    }

    private func drawGhost(_ ctx: CGContext) {
        guard let g = state.ghost else { return }
        let p = canvas.view(g)
        ctx.setFillColor(paper.withAlphaComponent(0.9).cgColor)
        ctx.setStrokeColor(Self.accent.cgColor)
        ctx.setLineWidth(1.5)
        let r = CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)
        ctx.fillEllipse(in: r)
        ctx.strokeEllipse(in: r)
        ctx.move(to: CGPoint(x: p.x - 3.5, y: p.y))
        ctx.addLine(to: CGPoint(x: p.x + 3.5, y: p.y))
        ctx.move(to: CGPoint(x: p.x, y: p.y - 3.5))
        ctx.addLine(to: CGPoint(x: p.x, y: p.y + 3.5))
        ctx.strokePath()
    }

    /// A scale bar in the bottom-left corner: a round number of metres or kilometres.
    private func drawScale(_ ctx: CGContext) {
        let want = 110 / canvas.scale
        let steps: [Double] = [1, 2, 5, 10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10_000, 20_000, 50_000]
        let m = steps.last { $0 <= want } ?? 1
        let w = CGFloat(m * canvas.scale)
        let o = CGPoint(x: 14, y: bounds.maxY - 16)
        ctx.setFillColor(paper.withAlphaComponent(0.8).cgColor)
        ctx.fill(CGRect(x: o.x - 6, y: o.y - 18, width: w + 12 + 40, height: 26))
        ctx.setStrokeColor(ink.cgColor)
        ctx.setLineWidth(2)
        ctx.move(to: CGPoint(x: o.x, y: o.y - 5))
        ctx.addLine(to: o)
        ctx.addLine(to: CGPoint(x: o.x + w, y: o.y))
        ctx.addLine(to: CGPoint(x: o.x + w, y: o.y - 5))
        ctx.strokePath()
        let text = m >= 1000 ? "\(Int(m / 1000)) km" : "\(Int(m)) m"
        label(text, at: CGPoint(x: o.x + w + 22, y: o.y - 13), size: 11, weight: .semibold, colour: ink, halo: false, now: true)
    }

    // MARK: Marks and words

    enum HandleShape { case circle, square, diamond, triangle }

    private func handle(_ ctx: CGContext, _ p: CGPoint, size: CGFloat, fill: UIColor, ring: Bool, shape: HandleShape = .circle, stroke: UIColor? = nil) {
        guard bounds.insetBy(dx: -size, dy: -size).contains(p) else { return }
        let r = CGRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size)
        let path = CGMutablePath()
        switch shape {
        case .circle: path.addEllipse(in: r)
        case .square: path.addRect(r.insetBy(dx: 0.5, dy: 0.5))
        case .diamond:
            path.move(to: CGPoint(x: p.x, y: r.minY)); path.addLine(to: CGPoint(x: r.maxX, y: p.y))
            path.addLine(to: CGPoint(x: p.x, y: r.maxY)); path.addLine(to: CGPoint(x: r.minX, y: p.y)); path.closeSubpath()
        case .triangle:
            path.move(to: CGPoint(x: p.x, y: r.minY)); path.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            path.addLine(to: CGPoint(x: r.minX, y: r.maxY)); path.closeSubpath()
        }
        if ring {
            ctx.setFillColor(Self.selectionColour.withAlphaComponent(0.35).cgColor)
            ctx.fillEllipse(in: r.insetBy(dx: -6, dy: -6))
        }
        ctx.setFillColor(fill.cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.setStrokeColor((stroke ?? paper).cgColor)
        ctx.setLineWidth(1.5)
        ctx.addPath(path)
        ctx.strokePath()
    }

    private func arrow(_ ctx: CGContext, at p: CGPoint, dir: CGPoint, size: CGFloat) {
        let n = CGPoint(x: -dir.y, y: dir.x)
        ctx.move(to: CGPoint(x: p.x + dir.x * size, y: p.y + dir.y * size))
        ctx.addLine(to: CGPoint(x: p.x - dir.x * size + n.x * size * 0.8, y: p.y - dir.y * size + n.y * size * 0.8))
        ctx.addLine(to: CGPoint(x: p.x - dir.x * size - n.x * size * 0.8, y: p.y - dir.y * size - n.y * size * 0.8))
        ctx.closePath()
        ctx.fillPath()
    }

    /// Words on the map wait until everything else is drawn, then go down most important first (the start, the climbs,
    /// the villages, the regions…), each only where it doesn't run into one already there.
    private struct Words {
        var text: String
        var at: CGPoint
        var size: CGFloat
        var weight: UIFont.Weight
        var colour: UIColor
        var halo: Bool
        var rank: Int
    }
    private var words: [Words] = []

    private func label(_ text: String, at p: CGPoint, size: CGFloat, weight: UIFont.Weight, colour: UIColor, halo: Bool = true,
                       rank: Int = 5, now: Bool = false) {
        guard !text.isEmpty, bounds.insetBy(dx: -200, dy: -40).contains(p) else { return }
        let w = Words(text: text, at: p, size: size, weight: weight, colour: colour, halo: halo, rank: rank)
        if now { put(w) } else { words.append(w) }
    }

    private func drawWords() {
        var placed: [CGRect] = []
        for w in words.enumerated().sorted(by: { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }).map(\.element) {
            let r = put(w, measureOnly: true)
            guard !placed.contains(where: { $0.intersects(r.insetBy(dx: -3, dy: -1)) }) else { continue }
            placed.append(r)
            put(w)
        }
        words.removeAll()
    }

    @discardableResult private func put(_ w: Words, measureOnly: Bool = false) -> CGRect {
        let font = UIFont.systemFont(ofSize: w.size, weight: w.weight)
        let s = NSAttributedString(string: w.text, attributes: [.font: font, .foregroundColor: w.colour])
        let size = s.size()
        let o = CGPoint(x: w.at.x - size.width / 2, y: w.at.y)
        let rect = CGRect(origin: o, size: size)
        guard !measureOnly else { return rect }
        if w.halo {
            let h = NSAttributedString(string: w.text, attributes: [.font: font, .foregroundColor: paper.withAlphaComponent(0.85),
                                                                    .strokeColor: paper.withAlphaComponent(0.85), .strokeWidth: 5])
            h.draw(at: o)
        }
        s.draw(at: o)
        return rect
    }

    // MARK: Geometry

    static func inside(_ p: SIMD2<Double>, _ poly: [SIMD2<Double>]) -> Bool {
        guard poly.count >= 3 else { return false }
        var c = false
        var j = poly.count - 1
        for i in 0..<poly.count {
            let a = poly[i], b = poly[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { c.toggle() }
            j = i
        }
        return c
    }
}

extension UIColor {
    /// Darker by `k` (0–1); negative lightens.
    func planDarker(_ k: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        if k >= 0 { return UIColor(red: r * (1 - k), green: g * (1 - k), blue: b * (1 - k), alpha: a) }
        let l = -k
        return UIColor(red: r + (1 - r) * l, green: g + (1 - g) * l, blue: b + (1 - b) * l, alpha: a)
    }

    func planLighter(_ k: CGFloat) -> UIColor { planDarker(-k) }
}

extension PlanState {
    /// The map's water colour (theme.json's), for its lakes: lava stays lava on the plan.
    var waterColour: UInt32? { theme?[plan: "water", "color"]?.planString.flatMap(MapColour.parse) }
}
