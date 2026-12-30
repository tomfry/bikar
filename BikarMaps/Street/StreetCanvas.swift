import Foundation
import SceneKit
import SwiftUI
import UIKit
import simd
import BikarCore

/// Holds Street View's 3D view and takes the pointer and the keys: drag to look round (or to move the selected model,
/// with ⌥ to turn it), scroll to go along or zoom, click to select or place, right-click for what you can do there, and
/// W A S D, Q E, Shift and the arrows to move.
@MainActor final class StreetCanvas: UIView, UIContextMenuInteractionDelegate {
    let session: StreetSession
    let interactive: Bool
    private weak var sceneView: SCNView?
    /// Told when a placing click has placed its model (so the studio can forget the model it asked to place).
    var placed: (() -> Void)?

    init(session: StreetSession, interactive: Bool) {
        self.session = session
        self.interactive = interactive
        super.init(frame: .zero)
        backgroundColor = .black
        clipsToBounds = true
        guard interactive else { isUserInteractionEnabled = false; return }
        let drag = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        drag.maximumNumberOfTouches = 1
        addGestureRecognizer(drag)
        let scroll = UIPanGestureRecognizer(target: self, action: #selector(scroll(_:)))
        scroll.allowedScrollTypesMask = .all
        scroll.allowedTouchTypes = []
        addGestureRecognizer(scroll)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(click(_:))))
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hover(_:))))
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:))))
        addInteraction(UIContextMenuInteraction(delegate: self))
    }

    required init?(coder: NSCoder) { nil }

    /// Puts a world's view in this canvas (taking it from wherever it was).
    func show(_ view: SCNView) {
        if sceneView === view, view.superview === self { return }
        if let old = sceneView, old !== view, old.superview === self { old.removeFromSuperview() }
        view.frame = bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        insertSubview(view, at: 0)
        sceneView = view
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        sceneView?.frame = bounds
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            session.attach(self)
            if interactive { DispatchQueue.main.async { [weak self] in _ = self?.becomeFirstResponder() } }
            if interactive { runScriptIfAsked() }
        }
    }

    // MARK: Pointing

    /// The ray from the camera through a point of the view (world, unit direction).
    func ray(at p: CGPoint) -> (origin: SIMD3<Float>, direction: SIMD3<Float>)? {
        guard let v = sceneView, v.pointOfView != nil else { return nil }
        let q = convert(p, to: v)
        let a = v.unprojectPoint(SCNVector3(Float(q.x), Float(q.y), 0))
        let b = v.unprojectPoint(SCNVector3(Float(q.x), Float(q.y), 1))
        let o = SIMD3<Float>(a.x, a.y, a.z), d = SIMD3<Float>(b.x, b.y, b.z) - o
        guard simd_length(d) > 1e-6 else { return nil }
        return (o, simd_normalize(d))
    }

    private func ground(at p: CGPoint) -> SIMD3<Float>? {
        guard let stage = session.stage, let r = ray(at: p) else { return nil }
        return StreetGeometry.rayGround(origin: r.origin, direction: r.direction, ground: stage.ground)
    }

    /// The placements under a point (smallest first), leaving out any the ground's in front of.
    private func placements(at p: CGPoint) -> [Int] {
        guard let stage = session.stage, let r = ray(at: p) else { return [] }
        let hits = stage.picker.candidates(origin: r.origin, direction: r.direction)
        guard let far = hits.map(\.distance).max() else { return [] }
        let g = StreetGeometry.rayGround(origin: r.origin, direction: r.direction, reach: far, ground: stage.ground)
        let groundAt = g.map { simd_distance($0, r.origin) } ?? .greatestFiniteMagnitude
        return hits.filter { $0.distance < groundAt + 1.5 }.map(\.placement)
    }

    /// The placement under a point: the selected one if it's there (so a drag moves what you selected), otherwise the
    /// smallest there.
    private func placement(at p: CGPoint) -> Int? {
        let all = placements(at: p)
        if let s = session.selected, all.contains(s) { return s }
        return all.first
    }

    // MARK: Pointer

    private enum DragKind { case look, move, turn }
    private var dragKind = DragKind.look
    private var lastDrag = CGPoint.zero
    private var grab = SIMD2<Float>.zero

    @objc private func drag(_ g: UIPanGestureRecognizer) {
        drag(g.state, at: g.location(in: self), moved: g.translation(in: self), turning: g.modifierFlags.contains(.alternate))
    }

    /// A drag of the pointer: looking round, or moving (or with ⌥ turning) the selected placement it started on.
    private func drag(_ state: UIGestureRecognizer.State, at p: CGPoint, moved t: CGPoint, turning: Bool) {
        switch state {
        case .began:
            _ = becomeFirstResponder()
            lastDrag = .zero
            dragKind = .look
            if session.canEdit, session.placing == nil, let i = session.selected, placement(at: p) == i,
               let s = StreetEdits.summary(session.project.json("props.json"), index: i), let at = s.at, let stage = session.stage {
                let start = stage.frame.world(at)
                dragKind = turning ? .turn : .move
                if let hit = ground(at: p) { grab = SIMD2(hit.x, hit.z) - start } else { grab = .zero }
                session.dragGhost = (i, start, StreetGeometry.worldYaw(fromProps: s.yaw), Float(s.scale))
            }
        case .changed:
            let dx = t.x - lastDrag.x, dy = t.y - lastDrag.y
            lastDrag = t
            switch dragKind {
            case .look:
                session.look(dx: Float(dx), dy: Float(dy))
            case .move:
                if let hit = ground(at: p), var ghost = session.dragGhost {
                    ghost.at = SIMD2(hit.x, hit.z) - grab
                    session.dragGhost = ghost
                }
            case .turn:
                if var ghost = session.dragGhost {
                    ghost.yaw -= Float(dx) * 0.01
                    session.dragGhost = ghost
                }
            }
        case .ended:
            if let ghost = session.dragGhost {
                switch dragKind {
                case .move: session.commitDrag { $0.move(ghost.index, to: ghost.at) }
                case .turn: session.commitDrag { $0.turn(ghost.index, to: StreetGeometry.propsYaw(fromWorld: ghost.yaw)) }
                case .look: session.dragGhost = nil
                }
            }
            dragKind = .look
        default:
            session.dragGhost = nil
            dragKind = .look
        }
    }

    @objc private func scroll(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        session.scroll(dy: Float(t.y))
    }

    @objc private func pinch(_ g: UIPinchGestureRecognizer) {
        session.zoom(Float(g.scale))
        g.scale = 1
    }

    @objc private func click(_ g: UITapGestureRecognizer) {
        click(at: g.location(in: self))
    }

    /// A click: places the model being placed there, or selects what's there (or nothing).
    private func click(at p: CGPoint) {
        _ = becomeFirstResponder()
        if let thing = session.placing {
            guard session.canEdit, let at = ground(at: p) else { return }
            session.add(thing, at: at, yaw: session.placeYaw)
            session.placing = nil
            session.placeAt = nil
            placed?()
            return
        }
        // Clicking again where several things stand goes on to the next (a sign, then the gateway it's on).
        let all = placements(at: p)
        if let s = session.selected, let k = all.firstIndex(of: s) {
            session.selected = all[(k + 1) % all.count]
        } else {
            session.selected = all.first
        }
    }

    @objc private func hover(_ g: UIHoverGestureRecognizer) {
        guard session.placing != nil else { return }
        switch g.state {
        case .began, .changed: session.placeAt = ground(at: g.location(in: self))
        default: session.placeAt = nil
        }
    }

    // MARK: Keys

    override var canBecomeFirstResponder: Bool { interactive }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for p in presses { if let k = p.key, key(k, down: true) { handled = true } }
        if !handled { super.pressesBegan(presses, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for p in presses { if let k = p.key, key(k, down: false) { handled = true } }
        if !handled { super.pressesEnded(presses, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        session.keys = []
        super.pressesCancelled(presses, with: event)
    }

    /// One key down or up; whether Street View took it.
    private func key(_ k: UIKey, down: Bool) -> Bool {
        if !k.modifierFlags.intersection([.command, .control]).isEmpty { return false }
        return key(k.keyCode, down: down)
    }

    private func key(_ code: UIKeyboardHIDUsage, down: Bool) -> Bool {
        let held: StreetGeometry.Keys?
        switch code {
        case .keyboardW, .keyboardUpArrow: held = .forward
        case .keyboardS, .keyboardDownArrow: held = .back
        case .keyboardA: held = .left
        case .keyboardD: held = .right
        case .keyboardQ: held = .down
        case .keyboardE: held = .up
        case .keyboardLeftShift, .keyboardRightShift: held = .fast
        case .keyboardLeftArrow:
            held = .turnLeft
            if down, session.mode == .ride { session.step(-5) }
        case .keyboardRightArrow:
            held = .turnRight
            if down, session.mode == .ride { session.step(5) }
        case .keyboardSpacebar:
            if down, session.mode == .ride { session.playing.toggle() }
            return true
        case .keyboardDeleteOrBackspace, .keyboardDeleteForward:
            guard let i = session.selected, session.canEdit else { return false }
            if down { session.delete(i) }
            return true
        case .keyboardEscape:
            if down {
                if session.placing != nil { session.placing = nil; placed?() } else { session.selected = nil }
            }
            return true
        case .keyboardOpenBracket, .keyboardCloseBracket:
            let by: Double = code == .keyboardOpenBracket ? -15 : 15
            if down {
                if session.placing != nil { session.placeYaw -= Float(by * .pi / 180) }
                else if let i = session.selected, session.canEdit { session.turn(i, by: by) }
            }
            return true
        default:
            return false
        }
        if let held {
            if down { session.keys.insert(held) } else { session.keys.remove(held) }
        }
        return true
    }

    // MARK: Checks without a pointer

    /// `-maps-street-script "<steps>"` (for checks and screenshots): once the world's up, acts in the view as the pointer
    /// and the keys do, through the same code, a step every second and a half, each logged (`[street-script]`). Steps,
    /// split by `;`: `click x y`, `drag x y x y [opt]`, `right x y` (logs the menu), `hover x y`, `key <name>`,
    /// `hold <name> <seconds>`, `scroll x y dy`, `theme <path> <JSON>` (theme.json changed as Look changes it) and
    /// `wait <seconds>`, x and y fractions of the view's width and height; key names `w a s d q e`,
    /// `left right up down space delete escape [ ]`.
    private static var scriptRan = false

    private func runScriptIfAsked() {
        guard !Self.scriptRan, let text = UserDefaults.standard.string(forKey: "maps-street-script") else { return }
        Self.scriptRan = true
        Task { @MainActor [weak self] in
            while let s = self?.session, s.stage == nil || s.building { try? await Task.sleep(for: .milliseconds(250)) }
            try? await Task.sleep(for: .seconds(1.5))
            for (n, step) in text.split(separator: ";").enumerated() {
                guard let self else { return }
                let w = step.split(separator: " ").map(String.init)
                guard let verb = w.first else { continue }
                let f = w.dropFirst().compactMap { Double($0) }
                let size = bounds.size
                func at(_ i: Int) -> CGPoint { CGPoint(x: f[i] * size.width, y: f[i + 1] * size.height) }
                switch verb {
                case "click" where f.count >= 2: click(at: at(0))
                case "drag" where f.count >= 4:
                    let a = at(0), b = at(2), turning = w.contains("opt")
                    drag(.began, at: a, moved: .zero, turning: turning)
                    for k in 1...12 {
                        let t = CGFloat(k) / 12
                        let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                        drag(.changed, at: p, moved: CGPoint(x: p.x - a.x, y: p.y - a.y), turning: turning)
                        try? await Task.sleep(for: .milliseconds(30))
                    }
                    drag(.ended, at: b, moved: CGPoint(x: b.x - a.x, y: b.y - a.y), turning: turning)
                case "right" where f.count >= 2:
                    let p = at(0)
                    let hit = placement(at: p)
                    if let hit { session.selected = hit }
                    let m = menu(placement: hit, spot: ground(at: p))
                    Self.log("[street-script] menu: " + Self.titles(m).joined(separator: " | "))
                case "scroll" where f.count >= 3: session.scroll(dy: Float(f[2]))
                case "hover" where f.count >= 2: session.placeAt = ground(at: at(0))
                case "theme" where w.count >= 3:
                    // `theme sky.zenith "#00ff00"`: one value of theme.json changed, as Look changes it.
                    if let value = try? JSONValue.parse(Data(w[2...].joined(separator: " ").utf8)) {
                        var theme = session.project.json("theme.json") ?? .object([:])
                        theme = Self.setting(theme, w[1].split(separator: ".").map(String.init), value)
                        session.project.setJSON("theme.json", theme, action: "Change the Theme")
                    }
                case "key" where w.count >= 2:
                    if let code = Self.code(w[1]) { _ = key(code, down: true); _ = key(code, down: false) }
                case "hold" where w.count >= 3:
                    if let code = Self.code(w[1]), let secs = Double(w[2]) {
                        _ = key(code, down: true)
                        try? await Task.sleep(for: .seconds(secs))
                        _ = key(code, down: false)
                    }
                case "wait" where f.count >= 1: try? await Task.sleep(for: .seconds(f[0]))
                default: Self.log("[street-script] step \(n + 1) not understood: \(step)")
                }
                let props = StreetEdits.placements(session.project.json("props.json")).count
                Self.log("[street-script] step \(n + 1) \(step): selected \(session.selected.map(String.init) ?? "nothing"), \(props) placements, "
                      + "camera \(session.mode.rawValue), revision \(session.project.revision)")
                try? await Task.sleep(for: .seconds(1.5))
            }
            Self.log("[street-script] done")
        }
    }

    private static func setting(_ v: JSONValue, _ path: [String], _ value: JSONValue) -> JSONValue {
        guard let k = path.first else { return value }
        var o: [String: JSONValue] = [:]
        if case .object(let existing) = v { o = existing }
        o[k] = setting(o[k] ?? .object([:]), Array(path.dropFirst()), value)
        return .object(o)
    }

    /// A line in the log at once (standard error isn't held back as standard output is in a file).
    private static func log(_ line: String) { FileHandle.standardError.write(Data((line + "\n").utf8)) }

    private static func code(_ name: String) -> UIKeyboardHIDUsage? {
        switch name {
        case "w": .keyboardW
        case "a": .keyboardA
        case "s": .keyboardS
        case "d": .keyboardD
        case "q": .keyboardQ
        case "e": .keyboardE
        case "left": .keyboardLeftArrow
        case "right": .keyboardRightArrow
        case "up": .keyboardUpArrow
        case "down": .keyboardDownArrow
        case "space": .keyboardSpacebar
        case "delete": .keyboardDeleteOrBackspace
        case "escape": .keyboardEscape
        case "[": .keyboardOpenBracket
        case "]": .keyboardCloseBracket
        default: nil
        }
    }

    private static func titles(_ m: UIMenu) -> [String] {
        m.children.flatMap { e -> [String] in
            if let sub = e as? UIMenu { return sub.title.isEmpty ? titles(sub) : [sub.title + " ▸"] + (sub.options.contains(.displayInline) ? titles(sub) : []) }
            return [(e as? UIAction)?.title ?? "?"]
        }
    }

    // MARK: Right-click

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard session.stage != nil else { return nil }
        let hit = placement(at: location)
        let spot = ground(at: location)
        guard hit != nil || spot != nil else { return nil }
        if let hit { session.selected = hit }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            self?.menu(placement: hit, spot: spot)
        }
    }

    private func menu(placement i: Int?, spot: SIMD3<Float>?) -> UIMenu {
        let s = session
        var sections: [UIMenuElement] = []
        if let i, let sum = StreetEdits.summary(s.project.json("props.json"), index: i) {
            var items: [UIMenuElement] = []
            if s.canEdit {
                items.append(UIAction(title: "Turn Left 15°", image: UIImage(systemName: "rotate.left")) { _ in s.turn(i, by: -15) })
                items.append(UIAction(title: "Turn Right 15°", image: UIImage(systemName: "rotate.right")) { _ in s.turn(i, by: 15) })
                if sum.kind == .at {
                    items.append(UIAction(title: "Duplicate", image: UIImage(systemName: "plus.square.on.square")) { _ in s.duplicate(i) })
                }
            }
            if let at = sum.at {
                items.append(UIAction(title: "Show in Plan", image: UIImage(systemName: "map")) { _ in s.showInPlan?(at) })
            }
            if s.canEdit {
                items.append(UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in s.delete(i) })
            }
            sections.append(UIMenu(title: sum.thing, options: .displayInline, children: items))
        }
        if let spot {
            var items: [UIMenuElement] = []
            if s.canEdit { items.append(addMenu(at: spot)) }
            items.append(UIAction(title: "Ride from Here", image: UIImage(systemName: "bicycle")) { _ in s.ride(from: spot) })
            items.append(UIAction(title: "Orbit Around Here", image: UIImage(systemName: "rotate.3d")) { _ in s.orbit(around: spot) })
            items.append(UIAction(title: "Fly Here", image: UIImage(systemName: "airplane")) { _ in s.flyTo(spot) })
            if let m = s.metres(SIMD2(spot.x, spot.z)) {
                items.append(UIAction(title: "Show in Plan", image: UIImage(systemName: "map")) { _ in s.showInPlan?(m) })
            }
            sections.append(UIMenu(title: "", options: .displayInline, children: items))
        }
        return UIMenu(title: "", children: sections)
    }

    /// "Add Model Here": the map's own models and scenes, then Bikar's by kind.
    private func addMenu(at spot: SIMD3<Float>) -> UIMenu {
        let s = session
        let files = s.project.files
        var children: [UIMenuElement] = []
        let own = StreetCatalog.models(files).map { name in
            UIAction(title: name) { _ in s.add(.model(name), at: spot) }
        }
        if !own.isEmpty { children.append(UIMenu(title: "This Map's Models", options: .displayInline, children: own)) }
        let scenes = StreetCatalog.scenes(files).map { name in
            UIAction(title: name) { _ in s.add(.scene(name), at: spot) }
        }
        if !scenes.isEmpty { children.append(UIMenu(title: "This Map's Scenes", options: .displayInline, children: scenes)) }
        let base = StreetCatalog.base.map { kind in
            UIMenu(title: kind.name, children: kind.models.map { m in UIAction(title: m.title) { _ in s.add(.model(m.ref), at: spot) } })
        }
        children.append(UIMenu(title: "Bikar's Models", children: base))
        return UIMenu(title: "Add Model Here", image: UIImage(systemName: "plus.circle"), children: children)
    }
}

/// Street View's canvas in SwiftUI.
struct StreetCanvasView: UIViewRepresentable {
    let session: StreetSession
    var interactive = true
    var placed: (() -> Void)? = nil

    func makeUIView(context: Context) -> StreetCanvas {
        let c = StreetCanvas(session: session, interactive: interactive)
        c.placed = placed
        return c
    }

    func updateUIView(_ c: StreetCanvas, context: Context) {
        c.placed = placed
    }

    static func dismantleUIView(_ c: StreetCanvas, coordinator: ()) {
        c.session.detach(c)
    }
}
