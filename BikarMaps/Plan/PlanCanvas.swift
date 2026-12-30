import SwiftUI
import UIKit
import Observation
import simd
import BikarCore

/// What's under the pointer on Plan's map: a handle, a point, a road, an area.
enum PlanHit: Equatable {
    case routePoint(Int, Int)
    case forkPoint(Int, Int, Int)
    /// On route `r`'s road, `u` round its lap, after control point `segment`, at `at` (metres).
    case routeRoad(Int, u: Double, segment: Int, at: SIMD2<Double>)
    case forkRoad(Int, Int, after: Int, at: SIMD2<Double>)
    case start(Int)
    case regionCentre(Int), regionRim(Int)
    case hillCentre(Int), hillSigma(Int, axis: Int)
    case lakePoint(Int, Int), lakeEdge(Int, after: Int, at: SIMD2<Double>), lakeBody(Int)
    case coastPoint(Int, Int), coastEdge(Int, after: Int, at: SIMD2<Double>)
    case villageCentre(Int), villageRim(Int), villageSquare(Int)
    case placement(Int), placementTurn(Int), scatterRim(Int), along(Int)
    case stretchEnd(PlanSelection, StretchEnd)
    case zone(Int)

    /// What clicking it selects.
    var selection: PlanSelection {
        switch self {
        case .routePoint(let r, let i): .routePoint(r, i)
        case .forkPoint(let r, let f, let i): .forkPoint(r, f, i)
        case .routeRoad(let r, _, _, _), .start(let r): .route(r)
        case .forkRoad(let r, let f, _, _): .fork(r, f)
        case .regionCentre(let i), .regionRim(let i): .region(i)
        case .hillCentre(let i), .hillSigma(let i, _): .hill(i)
        case .lakePoint(let l, let i): .lakePoint(l, i)
        case .lakeEdge(let l, _, _), .lakeBody(let l): .lake(l)
        case .coastPoint(let c, let i): .coastPoint(c, i)
        case .coastEdge(let c, _, _): .coast(c)
        case .villageCentre(let i), .villageRim(let i), .villageSquare(let i): .village(i)
        case .placement(let i), .placementTurn(let i), .scatterRim(let i), .along(let i): .placement(i)
        case .stretchEnd(let s, _): s
        case .zone(let i): .zone(i)
        }
    }
}

/// Plan's map: the map from above, zoomed with a pinch, the scroll wheel or ⌘-scroll, moved by dragging empty ground or
/// scrolling, with everything on it to click, drag and right-click.
struct PlanCanvas: UIViewRepresentable {
    let state: PlanState
    let underlay: PlanUnderlay

    func makeUIView(context: Context) -> PlanCanvasView { PlanCanvasView(state: state, underlay: underlay) }
    func updateUIView(_ view: PlanCanvasView, context: Context) { view.refresh() }
}

/// Redraws a view from any thread (Observation's change callbacks are `@Sendable`).
private final class Redraw: @unchecked Sendable {
    weak var view: UIView?
    let action: @MainActor (UIView) -> Void
    init(_ view: UIView, _ action: @escaping @MainActor (UIView) -> Void) { self.view = view; self.action = action }
    func fire() { DispatchQueue.main.async { [self] in MainActor.assumeIsolated { if let v = view { action(v) } } } }
}

final class PlanCanvasView: UIView, UIContextMenuInteractionDelegate, UIGestureRecognizerDelegate {
    let state: PlanState
    let underlay: PlanUnderlay
    private let under = UIView()
    private(set) lazy var overlay = PlanOverlayView(canvas: self)
    private var underLayers: [CALayer] = []

    /// The camera: the map's metres at the view's middle, and points per metre.
    var centre = SIMD2<Double>(0, 0)
    var scale = 0.05
    private var fitted = false
    private var lastLook = 0
    private var lastFit = 0
    private var lastZoom = 0
    /// Whether the camera's been moved (by you, or to show something): until then, it keeps the whole map in view.
    private var userMoved = false
    private var lastSize = CGSize.zero

    private enum Drag {
        case pan(centre: SIMD2<Double>, view: CGPoint)
        case item(PlanHit, grab: SIMD2<Double>, start: PlanDoc)
    }
    private var down: (view: CGPoint, hit: PlanHit?, mods: UIKeyModifierFlags, taps: Int)?
    private var drag: Drag?

    init(state: PlanState, underlay: PlanUnderlay) {
        self.state = state
        self.underlay = underlay
        lastFit = state.fitSerial
        lastZoom = state.zoomRequest?.serial ?? 0
        super.init(frame: .zero)
        isMultipleTouchEnabled = false
        backgroundColor = .clear
        under.isUserInteractionEnabled = false
        under.clipsToBounds = true
        addSubview(under)
        overlay.isUserInteractionEnabled = false
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.contentMode = .redraw
        addSubview(overlay)

        // Two-finger scrolling moves the map; a mouse's wheel (and ⌘ with scrolling) zooms; a pinch zooms.
        let scroll = UIPanGestureRecognizer(target: self, action: #selector(scrolled(_:)))
        scroll.allowedScrollTypesMask = .continuous
        scroll.allowedTouchTypes = []
        scroll.delegate = self
        addGestureRecognizer(scroll)
        let wheel = UIPanGestureRecognizer(target: self, action: #selector(wheeled(_:)))
        wheel.allowedScrollTypesMask = .discrete
        wheel.allowedTouchTypes = []
        wheel.delegate = self
        addGestureRecognizer(wheel)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        pinch.delegate = self
        addGestureRecognizer(pinch)
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:)))
        addGestureRecognizer(hover)
        addInteraction(UIContextMenuInteraction(delegate: self))
        watchUnderlay()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var canBecomeFirstResponder: Bool { true }

    override func layoutSubviews() {
        super.layoutSubviews()
        under.frame = bounds
        overlay.frame = bounds
        if !fitted, bounds.width > 10 {
            fitted = true
            lastSize = bounds.size
            if let cam = state.savedCamera {
                centre = cam.centre
                scale = cam.scale
                userMoved = true
            } else {
                fitAll()
            }
        } else if bounds.size != lastSize, bounds.width > 10 {
            // The window's still settling (the panels coming in): keep the whole map in view until you've moved it.
            lastSize = bounds.size
            if !userMoved { fitAll() }
        }
        applyRequests()
        cameraChanged()
    }

    /// Called whenever SwiftUI updates the view: takes up a "look at" request and redraws.
    func refresh() {
        // Read what SwiftUI should watch, whatever happens next.
        _ = (state.fitSerial, state.zoomRequest?.serial, state.lookAt?.serial)
        if applyRequests() { cameraChanged() }
        overlay.setNeedsDisplay()
    }

    /// Takes up a "fit everything" or "look at this" the state asked for, once the view has a size.
    @discardableResult private func applyRequests() -> Bool {
        guard bounds.width > 10 else { return false }
        var moved = false
        if state.fitSerial != lastFit {
            lastFit = state.fitSerial
            fitAll()
            userMoved = false
            moved = true
        }
        if let z = state.zoomRequest, z.serial != lastZoom {
            lastZoom = z.serial
            zoom(by: z.factor, around: mid)
            moved = true
        }
        if let l = state.lookAt, l.serial != lastLook {
            lastLook = l.serial
            userMoved = true
            centre = l.point
            if let span = l.span { scale = min(max(Double(min(bounds.width, bounds.height)) / span, minScale), maxScale) }
            fitted = true
            moved = true
            let s = state
            let serial = l.serial
            Task { @MainActor in if s.lookAt?.serial == serial { s.lookAt = nil } }
        }
        return moved
    }

    // MARK: The camera

    var mid: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }
    var minScale: Double { Double(max(bounds.width, 200)) / max(state.doc.box.size * 4, 1000) }
    let maxScale = 40.0

    @inline(__always) func view(_ m: SIMD2<Double>) -> CGPoint {
        CGPoint(x: (m.x - centre.x) * scale + Double(bounds.midX), y: (m.y - centre.y) * scale + Double(bounds.midY))
    }
    @inline(__always) func map(_ v: CGPoint) -> SIMD2<Double> {
        SIMD2((Double(v.x) - Double(bounds.midX)) / scale + centre.x, (Double(v.y) - Double(bounds.midY)) / scale + centre.y)
    }
    var visible: CGRect {
        let a = map(.zero), b = map(CGPoint(x: bounds.maxX, y: bounds.maxY))
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    func fitAll() {
        let e = state.doc.routes.isEmpty ? (state.doc.box.origin, state.doc.box.origin + SIMD2(state.doc.box.size, state.doc.box.size)) : state.doc.extent
        fit(lo: e.0, hi: e.1)
    }

    func fit(lo: SIMD2<Double>, hi: SIMD2<Double>) {
        guard bounds.width > 10 else { return }
        let size = simd_max(hi - lo, SIMD2(200, 200))
        centre = (lo + hi) / 2
        scale = min(Double(bounds.width) / size.x, Double(bounds.height) / size.y) * 0.86
        scale = min(max(scale, minScale), maxScale)
        cameraChanged()
    }

    func zoom(by f: Double, around p: CGPoint) {
        userMoved = true
        let m = map(p)
        scale = min(max(scale * f, minScale), maxScale)
        centre = m - SIMD2(Double(p.x - bounds.midX), Double(p.y - bounds.midY)) / scale
        cameraChanged()
    }

    private func cameraChanged() {
        if fitted { state.savedCamera = (centre, scale) }
        layoutUnderlay()
        overlay.setNeedsDisplay()
        underlay.refine(visible: visible, pixelsAcross: Double(bounds.width) * Double(window?.screen.scale ?? 2))
    }

    // MARK: The underlay's pictures

    private func watchUnderlay() {
        let redraw = Redraw(self) { v in (v as? PlanCanvasView)?.rebuildUnderlay() }
        withObservationTracking {
            _ = underlay.tiles
            _ = underlay.detail
            _ = underlay.opacity
            _ = underlay.kind
        } onChange: {
            redraw.fire()
        }
    }

    private func rebuildUnderlay() {
        watchUnderlay()
        for l in underLayers { l.removeFromSuperlayer() }
        underLayers = (underlay.tiles + underlay.detail).map { t in
            let l = CALayer()
            l.contents = t.image
            l.contentsGravity = .resize
            l.minificationFilter = .trilinear
            l.magnificationFilter = .linear
            l.edgeAntialiasingMask = []
            l.actions = ["position": NSNull(), "bounds": NSNull(), "frame": NSNull(), "contents": NSNull()]
            l.setValue(NSValue(cgRect: t.rect), forKey: "metres")
            under.layer.addSublayer(l)
            return l
        }
        under.alpha = CGFloat(underlay.opacity)
        layoutUnderlay()
        overlay.setNeedsDisplay()
    }

    private func layoutUnderlay() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in underLayers {
            guard let r = (l.value(forKey: "metres") as? NSValue)?.cgRectValue else { continue }
            let a = view(SIMD2(r.minX, r.minY)), b = view(SIMD2(r.maxX, r.maxY))
            // A hair of overlap so the strips' seams never show.
            l.frame = CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y).insetBy(dx: 0, dy: -0.75)
        }
        CATransaction.commit()
    }

    // MARK: Scrolling and zooming

    @objc private func scrolled(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        if g.modifierFlags.contains(.command) {
            zoom(by: exp(Double(-t.y) * 0.01), around: g.location(in: self))
        } else {
            userMoved = true
            centre -= SIMD2(Double(t.x), Double(t.y)) / scale
            cameraChanged()
        }
    }

    @objc private func wheeled(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        zoom(by: exp(Double(t.y) * 0.012), around: g.location(in: self))
    }

    private var pinchLast: CGFloat = 1
    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        if g.state == .began { pinchLast = 1 }
        let f = g.scale / pinchLast
        pinchLast = g.scale
        zoom(by: Double(f), around: g.location(in: self))
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    // MARK: The pointer

    @objc private func hovered(_ g: UIHoverGestureRecognizer) {
        switch g.state {
        case .began, .changed:
            let p = g.location(in: self)
            let hit = hitTest(p)
            var ghost: SIMD2<Double>?
            if state.editable, state.tool == nil {
                if case .routeRoad(let r, _, _, let at) = hit, state.selection?.routeIndex == r, state.selection != nil { ghost = at }
                if case .forkRoad(let r, let f, _, let at) = hit, isForkSelected(r, f) { ghost = at }
                if case .lakeEdge(let l, _, let at) = hit, isLakeSelected(l) { ghost = at }
                if case .coastEdge(let c, _, let at) = hit, isCoastSelected(c) { ghost = at }
            }
            if state.ghost != ghost { state.ghost = ghost }
            let h = hit?.selection
            if state.hover != h { state.hover = h }
            pointer = map(p)
            overlay.setNeedsDisplay()
        default:
            if state.ghost != nil { state.ghost = nil }
            if state.hover != nil { state.hover = nil }
            pointer = nil
            overlay.setNeedsDisplay()
        }
    }
    /// Where the pointer is (metres), for the status bar.
    private(set) var pointer: SIMD2<Double>?

    private func isForkSelected(_ r: Int, _ f: Int) -> Bool {
        switch state.selection {
        case .fork(r, f)?, .forkPoint(r, f, _)?: true
        default: false
        }
    }
    private func isLakeSelected(_ l: Int) -> Bool {
        switch state.selection {
        case .lake(l)?, .lakePoint(l, _)?: true
        default: false
        }
    }
    private func isCoastSelected(_ c: Int) -> Bool {
        switch state.selection {
        case .coast(c)?, .coastPoint(c, _)?: true
        default: false
        }
    }

    // MARK: Clicking and dragging

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        _ = becomeFirstResponder()
        let p = t.location(in: self)
        down = (p, hitTest(p), event?.modifierFlags ?? [], t.tapCount)
        drag = nil
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let d = down, let t = touches.first else { return }
        let p = t.location(in: self)
        if drag == nil {
            guard hypot(p.x - d.view.x, p.y - d.view.y) > 3 else { return }
            drag = beginDrag(d)
        }
        moveDrag(to: p, mods: event?.modifierFlags ?? [])
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let d = drag { endDrag(d) } else if let d = down { click(d) }
        down = nil
        drag = nil
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if case .item? = drag { state.revertPreview() }
        down = nil
        drag = nil
    }

    private func beginDrag(_ d: (view: CGPoint, hit: PlanHit?, mods: UIKeyModifierFlags, taps: Int)) -> Drag {
        let pan = Drag.pan(centre: centre, view: d.view)
        guard state.editable, state.tool == nil, var hit = d.hit else { return pan }
        let m = map(d.view)
        let doc = state.doc
        switch hit {
        case .routeRoad(let r, _, let seg, let at):
            // Dragging the selected route's road pulls out a new point there.
            guard state.selection?.routeIndex == r, isRouteOrPoint(state.selection) else { return pan }
            state.doc.routes[r].points.insert(at, at: seg + 1)
            state.rebuildCurve(r)
            state.selection = .routePoint(r, seg + 1)
            hit = .routePoint(r, seg + 1)
            return .item(hit, grab: .zero, start: doc)
        case .forkRoad(let r, let f, let after, let at):
            guard isForkSelected(r, f) else { return pan }
            state.doc.routes[r].forks[f].points.insert(at, at: after + 1)
            state.rebuildCurve(r)
            state.selection = .forkPoint(r, f, after + 1)
            return .item(.forkPoint(r, f, after + 1), grab: .zero, start: doc)
        case .lakeEdge(let l, let after, let at):
            guard isLakeSelected(l) else { return pan }
            state.doc.lakes[l].points.insert(at, at: after + 1)
            state.selection = .lakePoint(l, after + 1)
            return .item(.lakePoint(l, after + 1), grab: .zero, start: doc)
        case .coastEdge(let c, let after, let at):
            guard isCoastSelected(c) else { return pan }
            state.doc.coasts[c].insert(at, at: after + 1)
            state.selection = .coastPoint(c, after + 1)
            return .item(.coastPoint(c, after + 1), grab: .zero, start: doc)
        case .lakeBody, .start, .along, .zone:
            return pan
        case .placement(let i) where d.mods.contains(.alternate):
            state.selection = .placement(i)
            return .item(.placementTurn(i), grab: .zero, start: doc)
        default:
            break
        }
        state.selection = hit.selection
        let anchor = state.spot(of: hit.selection) ?? m
        let grab: SIMD2<Double>
        switch hit {
        case .routePoint, .forkPoint, .lakePoint, .coastPoint: grab = .zero
        default: grab = anchor - m
        }
        return .item(hit, grab: grab, start: doc)
    }

    private func moveDrag(to p: CGPoint, mods: UIKeyModifierFlags) {
        guard let drag else { return }
        let m = map(p)
        switch drag {
        case .pan(let c, let v):
            userMoved = true
            centre = c - SIMD2(Double(p.x - v.x), Double(p.y - v.y)) / scale
            cameraChanged()
        case .item(let hit, let grab, let start):
            // The thing went from under the mouse (an undo mid-drag): stop.
            guard state.isValid(hit.selection) else { self.drag = nil; down = nil; return }
            let at = (m + grab).planCentimetres()
            switch hit {
            case .routePoint(let r, let i): state.previewRoutePoint(r, i, to: at)
            case .forkPoint(let r, let f, let i): state.previewForkPoint(r, f, i, to: at)
            case .regionCentre(let i): state.previewMove(.region(i), to: at, from: start)
            case .hillCentre(let i): state.previewMove(.hill(i), to: at, from: start)
            case .villageCentre(let i): state.previewMove(.village(i), to: at, from: start)
            case .lakePoint(let l, let i): state.previewMove(.lakePoint(l, i), to: at, from: start)
            case .coastPoint(let c, let i): state.previewMove(.coastPoint(c, i), to: at, from: start)
            case .placement(let i): state.previewMove(.placement(i), to: at, from: start)
            case .regionRim(let i):
                state.doc.regions[i].radius = max((simd_distance(state.doc.regions[i].centre, m)).rounded(), 10)
            case .villageRim(let i):
                state.doc.villages[i].radius = min(max(simd_distance(state.doc.villages[i].centre, m).rounded(), 20), 5000)
            case .villageSquare(let i):
                state.doc.villages[i].square = min(max(simd_distance(state.doc.villages[i].centre, m).rounded(), 5), 1000)
            case .scatterRim(let i):
                if case .scatter(let c, _, let n) = state.doc.placements[i].place {
                    state.doc.placements[i].place = .scatter(centre: c, radius: max(simd_distance(c, m).rounded(), 1), count: n)
                }
            case .hillSigma(let i, let axis):
                let h = state.doc.hills[i]
                let a = -h.rotation * .pi / 180
                let d = m - h.centre
                let local = SIMD2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a))
                if axis == 0 { state.doc.hills[i].sigma.x = max(abs(local.x).rounded(), 5) } else { state.doc.hills[i].sigma.y = max(abs(local.y).rounded(), 5) }
            case .placementTurn(let i):
                guard let c = state.spot(of: .placement(i)) else { break }
                let d = m - c
                var yaw = atan2(d.x, -d.y) * 180 / .pi
                if mods.contains(.shift) { yaw = (yaw / 15).rounded() * 15 }
                state.previewYaw(i, PlanState.normalYaw(yaw.rounded()))
            case .stretchEnd(let s, let end):
                let route: String? = switch s {
                case .placement(let i): if case .along(let r, _, _, _, _, _, _) = state.doc.placements[i].place { r } else { nil }
                case .zone(let i): state.doc.zones[ifAny: i]?.route
                default: nil
                }
                if let ri = state.doc.routeIndex(route), let c = state.curves[ifAny: ri], let n = c.nearest(to: m) {
                    state.previewStretch(s, end: end, to: n.u)
                }
            default: break
            }
            overlay.setNeedsDisplay()
        }
    }

    private func endDrag(_ d: Drag) {
        guard case .item(let hit, _, let start) = d, state.isValid(hit.selection) else { return }
        switch hit {
        case .routePoint(let r, let i):
            let added = start.routes[ifAny: r]?.points.count != state.doc.routes[ifAny: r]?.points.count
            state.commitRoutePoints(r, action: added ? "Add Point" : "Move Point")
            state.selection = .routePoint(r, i)
        case .forkPoint(let r, let f, _):
            let added = start.routes[ifAny: r]?.forks[ifAny: f]?.points.count != state.doc.routes[ifAny: r]?.forks[ifAny: f]?.points.count
            state.commitForkPoints(r, f, action: added ? "Add Point" : "Move Point")
        case .regionCentre(let i): state.commitMove(.region(i))
        case .hillCentre(let i): state.commitMove(.hill(i))
        case .villageCentre(let i): state.commitMove(.village(i))
        case .lakePoint(let l, let i):
            let added = start.lakes[ifAny: l]?.points.count != state.doc.lakes[ifAny: l]?.points.count
            state.setField(.lake(l), ["points"], .planMetresList(state.doc.lakes[l].points), action: added ? "Add Point" : "Move Point")
            state.selection = .lakePoint(l, i)
        case .coastPoint(let c, let i):
            let added = start.coasts[ifAny: c]?.count != state.doc.coasts[ifAny: c]?.count
            let pts = state.doc.coasts[c]
            state.changeMap(added ? "Add Point" : "Move Point") { $0[plan: "world", "terrain", "coasts", .index(c)] = .planMetresList(pts) }
            state.selection = .coastPoint(c, i)
        case .placement(let i): state.commitMove(.placement(i))
        case .regionRim(let i): state.setField(.region(i), ["radius"], .number(state.doc.regions[i].radius), action: "Resize Region")
        case .villageRim(let i): state.setField(.village(i), ["radius"], .number(state.doc.villages[i].radius), action: "Resize Village")
        case .villageSquare(let i):
            state.setField(.village(i), ["square"], .number(state.doc.villages[i].square ?? 30), action: "Resize Square")
        case .scatterRim(let i):
            if case .scatter(_, let r, _) = state.doc.placements[i].place {
                state.setField(.placement(i), ["scatter", "radius"], .number(r), action: "Resize Scatter")
            }
        case .hillSigma(let i, _):
            let s = state.doc.hills[i].sigma
            state.setField(.hill(i), ["sigma"], .array([.number(s.x), .number(s.y)]), action: "Resize Hill")
        case .placementTurn(let i): state.commitYaw(i)
        case .stretchEnd(let s, _): state.commitStretch(s)
        default: break
        }
    }

    private func click(_ d: (view: CGPoint, hit: PlanHit?, mods: UIKeyModifierFlags, taps: Int)) {
        let m = map(d.view).planCentimetres()
        if let tool = state.tool {
            place(tool, at: m, keep: d.mods.contains(.shift))
            return
        }
        if d.taps >= 2, d.hit == nil {
            zoom(by: d.mods.contains(.alternate) ? 0.5 : 2, around: d.view)
            return
        }
        guard let hit = d.hit else {
            state.selection = nil
            return
        }
        if state.editable {
            switch hit {
            case .routeRoad(let r, _, let seg, let at) where state.selection?.routeIndex == r && isRouteOrPoint(state.selection):
                state.insertRoutePoint(r, after: seg, at: at.planCentimetres())
                return
            case .forkRoad(let r, let f, let after, let at) where isForkSelected(r, f):
                state.insertForkPoint(r, f, after: after, at: at.planCentimetres())
                return
            case .lakeEdge(let l, let after, let at) where isLakeSelected(l):
                state.insertPolygonPoint(.lake(l), after: after, at: at.planCentimetres())
                return
            case .coastEdge(let c, let after, let at) where isCoastSelected(c):
                state.insertPolygonPoint(.coast(c), after: after, at: at.planCentimetres())
                return
            default: break
            }
        }
        state.selection = hit.selection
    }

    private func isRouteOrPoint(_ s: PlanSelection?) -> Bool {
        switch s {
        case .route?, .routePoint?: true
        default: false
        }
    }

    /// What a click does with an "Add" chosen.
    func place(_ tool: PlanAdd, at m: SIMD2<Double>, keep: Bool = false) {
        guard state.editable else { return }
        let near = state.nearestRoute(to: m, within: 40 / scale)
        switch tool {
        case .region: state.addRegion(at: m)
        case .hill: state.addHill(at: m)
        case .lake: state.addLake(at: m)
        case .village: state.addVillage(at: m)
        case .route: state.addRoute(at: m)
        case .zone:
            guard let (r, u) = near else { state.note = "Click on a route: a zone is a stretch of one."; return }
            state.addZone(route: r, at: u)
        case .thing(let ref, let scene, let how):
            if how == .along, near == nil { state.note = "Click on a route to line them along it."; return }
            state.addPlacement(ref: ref, scene: scene, how: how, at: m)
            if state.studio?.modelToPlace != nil { state.studio?.modelToPlace = nil }
        }
        if !keep {
            state.tool = nil
            state.note = nil
        }
    }

    // MARK: Keys

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard let key = presses.first?.key else { return super.pressesBegan(presses, with: event) }
        let mods = key.modifierFlags
        switch key.keyCode {
        case .keyboardDeleteOrBackspace, .keyboardDeleteForward:
            if let s = state.selection, state.editable { state.delete(s) }
        case .keyboardEscape:
            if state.tool != nil {
                state.tool = nil
                state.note = nil
                state.studio?.modelToPlace = nil
            } else {
                state.selection = nil
            }
        case .keyboardLeftArrow, .keyboardRightArrow, .keyboardUpArrow, .keyboardDownArrow:
            let step = mods.contains(.shift) ? 10.0 : 1.0
            let d: SIMD2<Double> = switch key.keyCode {
            case .keyboardLeftArrow: SIMD2(-step, 0)
            case .keyboardRightArrow: SIMD2(step, 0)
            case .keyboardUpArrow: SIMD2(0, -step)
            default: SIMD2(0, step)
            }
            if !nudge(by: d) {
                centre += d * 40 / scale / step
                cameraChanged()
            }
        case .keyboardEqualSign, .keypadPlus:
            zoom(by: 1.5, around: mid)
        case .keyboardHyphen, .keypadHyphen:
            zoom(by: 1 / 1.5, around: mid)
        default:
            super.pressesBegan(presses, with: event)
        }
    }

    /// Moves the selected point or thing by `d` metres; false if nothing movable is selected.
    private func nudge(by d: SIMD2<Double>) -> Bool {
        guard state.editable, let s = state.selection, let at = state.spot(of: s) else { return false }
        let to = at + d
        let start = state.doc
        switch s {
        case .routePoint(let r, let i):
            state.previewRoutePoint(r, i, to: to)
            state.commitRoutePoints(r, action: "Nudge Point")
        case .forkPoint(let r, let f, let i):
            state.previewForkPoint(r, f, i, to: to)
            state.commitForkPoints(r, f, action: "Nudge Point")
        case .region, .hill, .village, .lake, .lakePoint, .coastPoint:
            state.previewMove(s, to: to, from: start)
            state.commitMove(s)
        case .placement(let i):
            guard state.doc.placements[i].at != nil || { if case .scatter = state.doc.placements[i].place { true } else { false } }() else { return false }
            state.previewMove(s, to: to, from: start)
            state.commitMove(s)
        default:
            return false
        }
        return true
    }

    // MARK: Finding what's under the pointer

    /// Points within this many points of the pointer count as under it.
    private let reach: CGFloat = 8

    func hitTest(_ p: CGPoint) -> PlanHit? {
        let d = state.doc
        let layers = state.layers
        func near(_ m: SIMD2<Double>, _ r: CGFloat? = nil) -> Bool {
            let v = view(m)
            return hypot(v.x - p.x, v.y - p.y) <= (r ?? reach)
        }
        let m = map(p)
        let metresReach = Double(reach) / scale

        // The selected thing's own handles first.
        if let s = state.selection {
            switch s {
            case .region(let i) where d.regions.indices.contains(i):
                if near(d.regions[i].centre + SIMD2(d.regions[i].radius, 0)) { return .regionRim(i) }
            case .village(let i) where d.villages.indices.contains(i):
                let v = d.villages[i]
                if near(v.centre + SIMD2(v.radius, 0)) { return .villageRim(i) }
                if let sq = v.square, near(v.centre + SIMD2(0, sq)) { return .villageSquare(i) }
            case .hill(let i) where d.hills.indices.contains(i):
                let h = d.hills[i]
                if near(PlanOverlayView.hillAxis(h, 0)) { return .hillSigma(i, axis: 0) }
                if near(PlanOverlayView.hillAxis(h, 1)) { return .hillSigma(i, axis: 1) }
            case .placement(let i) where d.placements.indices.contains(i):
                let pl = d.placements[i]
                switch pl.place {
                case .at(let at):
                    if near(PlanOverlayView.turnHandle(at, yaw: pl.yaw, scale: scale)) { return .placementTurn(i) }
                case .scatter(let c, let r, _):
                    if near(c + SIMD2(r, 0)) { return .scatterRim(i) }
                case .along(let route, let from, let to, _, _, _, _):
                    if let ri = d.routeIndex(route), let c = state.curves[ifAny: ri] {
                        if near(c.point(at: from), 10) { return .stretchEnd(s, .from) }
                        if near(c.point(at: to), 10) { return .stretchEnd(s, .to) }
                    }
                case .unreadable: break
                }
            case .zone(let i) where d.zones.indices.contains(i):
                let z = d.zones[i]
                if let ri = d.routeIndex(z.route), let c = state.curves[ifAny: ri] {
                    if near(c.point(at: z.from), 10) { return .stretchEnd(s, .from) }
                    if near(c.point(at: z.to), 10) { return .stretchEnd(s, .to) }
                }
            case .lake(let l), .lakePoint(let l, _):
                guard d.lakes.indices.contains(l) else { break }
                if let i = d.lakes[l].points.firstIndex(where: { near($0) }) { return .lakePoint(l, i) }
                if let e = edge(d.lakes[l].points, closed: true, near: m, within: metresReach) { return .lakeEdge(l, after: e.after, at: e.at) }
            case .coast(let c), .coastPoint(let c, _):
                guard d.coasts.indices.contains(c) else { break }
                if let i = d.coasts[c].firstIndex(where: { near($0) }) { return .coastPoint(c, i) }
                if let e = edge(d.coasts[c], closed: true, near: m, within: metresReach) { return .coastEdge(c, after: e.after, at: e.at) }
            default: break
            }
        }

        // The active route's points and forks' points.
        let a = state.active
        if let route = d.routes[ifAny: a], showsPoints(of: a) {
            if let i = route.points.indices.min(by: { simd_distance(route.points[$0], m) < simd_distance(route.points[$1], m) }),
               near(route.points[i]) { return .routePoint(a, i) }
            for (f, fork) in route.forks.enumerated() {
                if let i = fork.points.firstIndex(where: { near($0) }) { return .forkPoint(a, f, i) }
            }
        }

        // Placed things' markers.
        if layers.contains(.placements) {
            for (i, pl) in d.placements.enumerated().reversed() {
                if pl.kind == .clearing || pl.isScenery && !layers.contains(.scenery) { continue }
                switch pl.place {
                case .at(let at): if near(at, 9) { return .placement(i) }
                case .scatter(let c, _, _): if near(c, 9) { return .placement(i) }
                default: break
                }
            }
        }
        // Centres of regions, hills and villages.
        if layers.contains(.villages) {
            for (i, v) in d.villages.enumerated().reversed() where near(v.centre, 10) { return .villageCentre(i) }
        }
        if layers.contains(.hills) {
            for (i, h) in d.hills.enumerated().reversed() where near(h.centre, 9) { return .hillCentre(i) }
        }
        if layers.contains(.regions) {
            for (i, r) in d.regions.enumerated().reversed() where near(r.centre, 10) { return .regionCentre(i) }
        }

        // The roads: the active route's, its forks', then the others'.
        let order = [a] + d.routes.indices.filter { $0 != a && layers.contains(.otherRoutes) }
        for r in order {
            guard let c = state.curves[ifAny: r], let n = c.nearest(to: m), n.distance * scale <= Double(reach) else { continue }
            let at = c.point(at: n.u)
            if simd_distance(at, c.point(at: 0)) * scale < 6 { return .start(r) }
            return .routeRoad(r, u: n.u, segment: c.segment(ofSample: n.sample), at: at)
        }
        if let branches = state.branches[ifAny: a], let route = d.routes[ifAny: a] {
            for (f, b) in branches.enumerated() {
                guard let e = edge(b, closed: false, near: m, within: metresReach) else { continue }
                let per = max(500 / max(route.forks[f].points.count + 1, 1), 4)
                return .forkRoad(a, f, after: min(e.after / per, route.forks[f].points.count) - 1, at: e.at)
            }
        }

        // Stretches along the roads.
        if layers.contains(.zones) {
            for (i, z) in d.zones.enumerated().reversed() {
                guard let ri = d.routeIndex(z.route), layers.contains(.otherRoutes) || ri == a, let c = state.curves[ifAny: ri],
                      let n = c.nearest(to: m), n.distance * scale <= 12, PlanOverlayView.within(n.u, z.from, z.to) else { continue }
                return .zone(i)
            }
        }
        if layers.contains(.placements) {
            for (i, pl) in d.placements.enumerated().reversed() {
                guard !pl.isScenery || layers.contains(.scenery),
                      case .along(let route, let from, let to, _, let side, let offset, _) = pl.place,
                      let ri = d.routeIndex(route), let c = state.curves[ifAny: ri], let n = c.nearest(to: m),
                      PlanOverlayView.within(n.u, from, to), abs(n.distance - offset) * scale <= 7 || (side == "both" && offset < 1)
                else { continue }
                return .along(i)
            }
        }
        // Inside a lake, or on a coast's line.
        if layers.contains(.water) {
            for (l, lake) in d.lakes.enumerated().reversed() where PlanOverlayView.inside(m, lake.points) { return .lakeBody(l) }
            for (c, coast) in d.coasts.enumerated() {
                if let e = edge(coast, closed: true, near: m, within: metresReach * 0.7) { return .coastEdge(c, after: e.after, at: e.at) }
            }
        }
        // The edges of villages and regions: drag one to resize it.
        if layers.contains(.villages) {
            for (i, v) in d.villages.enumerated().reversed() where abs(simd_distance(v.centre, m) - v.radius) * scale <= 5 { return .villageRim(i) }
        }
        if layers.contains(.regions) {
            for (i, r) in d.regions.enumerated().reversed() where abs(simd_distance(r.centre, m) - r.radius) * scale <= 5 { return .regionRim(i) }
        }
        return nil
    }

    /// Whether the active route's points are shown (and can be grabbed): when it's selected, or close enough in.
    func showsPoints(of r: Int) -> Bool {
        guard state.layers.contains(.otherRoutes) || r == state.active else { return false }
        guard let route = state.doc.routes[ifAny: r], let c = state.curves[ifAny: r], route.points.count > 0 else { return false }
        // Selected, its points show once they're a few points apart; otherwise once they're well apart.
        let apart = c.length / Double(route.points.count) * scale
        return state.selection?.routeIndex == r ? apart > 7 : apart > 26
    }

    /// The nearest edge of a line of points to `m`, within `within` metres.
    private func edge(_ pts: [SIMD2<Double>], closed: Bool, near m: SIMD2<Double>, within: Double) -> (after: Int, at: SIMD2<Double>)? {
        guard pts.count >= 2 else { return nil }
        var best: (Int, SIMD2<Double>, Double)?
        let n = closed ? pts.count : pts.count - 1
        for i in 0..<n {
            let a = pts[i], b = pts[(i + 1) % pts.count]
            let ab = b - a
            let l2 = simd_length_squared(ab)
            let t = l2 > 0 ? min(max(simd_dot(m - a, ab) / l2, 0), 1) : 0
            let q = a + ab * t
            let d = simd_distance(q, m)
            if d <= within, best == nil || d < best!.2 { best = (i, q, d) }
        }
        return best.map { ($0.0, $0.1) }
    }

    // MARK: The right-click menu

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        let hit = hitTest(location)
        let m = map(location).planCentimetres()
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self else { return nil }
            return MainActor.assumeIsolated { self.menu(for: hit, at: m) }
        }
    }

    private func menu(for hit: PlanHit?, at m: SIMD2<Double>) -> UIMenu {
        var items: [UIMenuElement] = []
        let edit = state.editable
        func action(_ title: String, _ symbol: String, destructive: Bool = false, enabled: Bool = true, _ run: @escaping @MainActor () -> Void) -> UIAction {
            var attributes: UIMenuElement.Attributes = destructive ? [.destructive] : []
            if !enabled { attributes.insert(.disabled) }
            return UIAction(title: title, image: UIImage(systemName: symbol), attributes: attributes) { _ in MainActor.assumeIsolated { run() } }
        }
        if let hit {
            let sel = hit.selection
            state.selection = sel
            switch hit {
            case .routeRoad(let r, let u, let seg, let at):
                items.append(action("Add a Point Here", "plus.circle", enabled: edit) { [weak self] in self?.state.insertRoutePoint(r, after: seg, at: at.planCentimetres()) })
                items.append(action("Add a Zone Here", "square.stack.3d.down.right", enabled: edit) { [weak self] in self?.state.addZone(route: r, at: u) })
                items.append(action("Show in Street View", "binoculars") { [weak self] in self?.state.showInStreetView(route: r, lap: u) })
            case .routePoint(let r, let i):
                items.append(action("Show in Street View", "binoculars") { [weak self] in
                    guard let self, let c = self.state.curves[ifAny: r], let n = c.nearest(to: self.state.doc.routes[r].points[i]) else { return }
                    self.state.showInStreetView(route: r, lap: n.u)
                })
                items.append(action("Delete Point", "trash", destructive: true, enabled: edit) { [weak self] in self?.state.deleteRoutePoint(r, i) })
            case .placement(let i), .placementTurn(let i), .along(let i), .scatterRim(let i):
                items.append(action("Duplicate", "plus.square.on.square", enabled: edit) { [weak self] in self?.state.duplicatePlacement(i) })
                items.append(action("Show in Street View", "binoculars") { [weak self] in self?.state.showInStreetView(sel) })
                items.append(action("Delete", "trash", destructive: true, enabled: edit) { [weak self] in self?.state.delete(sel) })
            default:
                items.append(action("Show in Street View", "binoculars") { [weak self] in self?.state.showInStreetView(sel) })
                if case .start = hit {} else {
                    items.append(action("Delete", "trash", destructive: true, enabled: edit) { [weak self] in self?.state.delete(sel) })
                }
            }
        } else {
            items.append(action("Show in Street View", "binoculars") { [weak self] in self?.state.showInStreetView(point: m) })
        }
        if edit {
            let adds: [UIMenuElement] = [
                action("Model Here…", "cube") { [weak self] in self?.state.pickModelAt = m },
                action("Region", "circle.dashed") { [weak self] in self?.state.addRegion(at: m) },
                action("Hill", "mountain.2") { [weak self] in self?.state.addHill(at: m) },
                action("Lake", "drop") { [weak self] in self?.state.addLake(at: m) },
                action("Village", "house") { [weak self] in self?.state.addVillage(at: m) },
                action("Route Round Here", "point.topleft.down.to.point.bottomright.curvepath") { [weak self] in self?.state.addRoute(at: m) },
            ]
            items.append(UIMenu(title: "Add", image: UIImage(systemName: "plus"), children: adds))
        }
        return UIMenu(children: items)
    }
}

extension PlanState {
    /// Undoes a drag that was cancelled: what's drawn goes back to the files.
    func revertPreview() {
        doc = PlanDoc.read(map: map, props: props, theme: theme, chart: chart)
        rebuildCurves()
    }

    func showInStreetView(route r: Int, lap u: Double) {
        guard let route = doc.routes[ifAny: r], let c = curves[ifAny: r] else { return }
        studio?.show(StudioFocus(point: c.point(at: u), route: route.id, lap: u, heading: c.heading(at: u)), in: .street)
    }

    func showInStreetView(point p: SIMD2<Double>) {
        if let (r, u) = nearestRoute(to: p, within: 25) {
            showInStreetView(route: r, lap: u)
        } else {
            studio?.show(StudioFocus(point: p, heading: 0), in: .street)
        }
    }

    func showInStreetView(_ s: PlanSelection) {
        switch s {
        case .route(let r): showInStreetView(route: r, lap: 0)
        case .routePoint(let r, let i):
            if let c = curves[ifAny: r], let p = doc.routes[ifAny: r]?.points[ifAny: i], let n = c.nearest(to: p) { showInStreetView(route: r, lap: n.u) }
        case .zone(let i):
            if let z = doc.zones[ifAny: i], let r = doc.routeIndex(z.route) { showInStreetView(route: r, lap: z.from) }
        case .placement(let i):
            if case .along(let route, let from, _, _, _, _, _)? = doc.placements[ifAny: i]?.place, let r = doc.routeIndex(route) {
                showInStreetView(route: r, lap: from)
            } else if let p = spot(of: s) {
                studio?.show(StudioFocus(point: p, heading: 0), in: .street)
            }
        default:
            if let p = spot(of: s) { showInStreetView(point: p) }
        }
    }
}
