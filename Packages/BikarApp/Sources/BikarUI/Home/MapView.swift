import SceneKit
import SwiftUI
import UIKit
import simd
import BikarCore
import BikarEngine
import BikarApp

/// The course map on the setup screen. What's on the table (`MapData`, `MapScene`, `MapDetail`) is built in
/// CourseMap.swift; this is the view you move it with, and the way into Street View.
struct CourseMap: UIViewRepresentable {
    let data: MapData
    let world: WorldModel
    /// What Street View rides with: the app's settings (graphics, units) and your kit.
    let settings: AppSettings
    let kit: Kit
    /// Something's over the card (a sheet, a full-screen page): it stops drawing until it's back.
    var covered = false
    /// It stands still rather than turning (Reduce Motion).
    var still = false

    final class Coordinator { var key = "" }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let v = MapView(frame: .zero)
        v.backgroundColor = UIColor(hex: 0x0A0618)
        // A map stays as it is in Arabic, Urdu and Persian: north is up and its buttons where they always are.
        v.semanticContentAttribute = .forceLeftToRight
        // The card: two samples are plenty for a small turning picture (the full map has four).
        v.antialiasingMode = MapDebug.off.contains("msaa") ? .none : MapDebug.card3D ? .multisampling4X : .multisampling2X
        v.isPlaying = true
        v.street = (settings, kit)
        v.turns = !still
        v.hold(.home, covered)
        install(v, context)
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) {
        if let map = v as? MapView {
            map.street = (settings, kit)
            map.turns = !still
            map.hold(.home, covered)
        }
        guard context.coordinator.key != data.key else { return }
        install(v, context)
    }

    private func install(_ v: SCNView, _ context: Context) {
        context.coordinator.key = data.key
        (v as? MapView)?.show(data, world: world)
    }
}

/// The map's view, as a maps app behaves. It opens north up and stays still until you move it. In 3D it keeps
/// one tilt (⌘-drag, or two fingers up and down, changes it); 2D looks straight down. Drag to pan, scroll or pinch
/// to zoom, twist (or ⌘-drag sideways) to turn. Down the right: the compass, 2D/3D, the whole route, zoom, and Street
/// View, which shows any point of the route from the saddle. The camera orbits a point on the table, and the detail
/// streams in as you come closer.
@MainActor
final class MapView: SCNView, UIGestureRecognizerDelegate {
    private var data: MapData?
    private var world: WorldModel?
    private var built: MapScene.Built?
    private var detail: MapDetail?
    /// What Street View needs from the app: its settings and your kit. Without it there's no Street View button.
    var street: (settings: AppSettings, kit: Kit)? {
        didSet { riderButton.isHidden = street == nil || !isFullScreen }
    }

    // Camera: an orbit about `target` (scene units), `dist` away, `yaw` round (0 is north up) and `pitch` up from
    // the table (degrees; 90 is straight down, the 2D view).
    private var yaw: Float = 0
    private var pitch: Float = MapView.defaultPitch
    private var dist: Float = 30
    private var target = MapView.defaultTarget
    private var fitDistance: Float = 30
    /// The tilt 3D goes back to from 2D: the default, or wherever you last tilted it.
    private var tilt3D: Float = MapView.defaultPitch
    /// A move the camera eases into (a button's: north up, 2D/3D, the whole route); parts left nil stay put.
    private struct Goal {
        var yaw: Float?
        var pitch: Float?
        var dist: Float?
        var target: SIMD3<Float>?
    }
    private var goal: Goal?
    /// The table's height scale right now (eases towards the data's exaggeration, or 1 when zoomed in).
    private var vert: Float = 1
    private var lastSize = CGSize.zero
    private var lastInsets = UIEdgeInsets.zero
    private var link: CADisplayLink?
    private var lastStep: CFTimeInterval = 0
    private var lastDetail: CFTimeInterval = 0

    // At rest: slower once nothing's moving, and not at all while something covers it.
    private var pace = MapPace()
    /// What's over the map: a page or sheet over the home screen's card, Street View, or the full map over the card.
    enum Cover { case home, street, full }
    private var covers: Set<Cover> = []
    /// The card turns (not with Reduce Motion).
    var turns = true { didSet { if turns != oldValue { resume() } } }
    private var resting = false
    /// The full map is drawn lighter where the graphics level or the device's state asks for it (`GraphicsProfile.lightMap`).
    var lightens = false { didSet { lighten(CACurrentMediaTime()) } }
    private var light = false
    private var lastLightCheck: CFTimeInterval = 0
    /// SceneKit's own pace, as the view was made with; 60 on a Mac, as the ride is: a big window can't be drawn at 120 every
    /// time, and an uneven 120 looks rougher than an even 60.
    private lazy var fullRate = MacApp.isMac ? 60 : preferredFramesPerSecond

    // The buttons (MapControls.swift). Zoom and turn act while held; the rest act once.
    private enum Held { case zoomIn, zoomOut, turnLeft, turnRight }
    private var held: Held?
    private var heldSince: CFTimeInterval = 0
    private let compass = MapCompass()
    private let modeButton = MapControlStyle.button(text: "2D")
    private let fitButton = MapControlStyle.button(symbol: "scope")
    private let zoomPill = MapZoomPill()
    private let riderButton = MapControlStyle.button(symbol: "figure.outdoor.cycle", color: MapControlStyle.rider)
    private let expandButton = MapControlStyle.button(symbol: "arrow.up.left.and.arrow.down.right")
    private var controls: [UIView] { [compass, modeButton, fitButton, zoomPill, riderButton, expandButton] }
    /// Street View: the prompt while you choose a point, the ring on the route where you'd stand, and the rider
    /// you're carrying when you drag him out of his button.
    private let hint = PaddedLabel()
    private let ring = UIView()
    private let titleLabel = PaddedLabel()
    private let subtitleLabel = UILabel()
    /// The map data's credit (© OpenStreetMap contributors), bottom left of the full map. The card has its own, in
    /// SwiftUI under its other caption.
    private let creditLabel = UILabel()
    private var carried: UIImageView?
    private var picking = false
    private var buttonSide: CGFloat = 30
    /// Shown full screen (the expand button closes it instead).
    var isFullScreen = false {
        didSet { setExpandGlyph(); showControlsForMode(); setNeedsLayout() }
    }
    var onClose: (() -> Void)?

    static let defaultPitch: Float = 48
    static let defaultTarget = SIMD3<Float>(0, 0.3, -0.4)
    private static let minDistance: Float = 0.2
    /// Never under the table, never upside down: from a low angle in 3D to straight down in 2D.
    private static let minPitch: Float = 14
    private static let maxPitch: Float = 90
    /// Street View from a launch flag opens once, not again with every map.
    private static var openedStreetView = false
    private static var openedFullScreen = false

    override init(frame: CGRect, options: [String: Any]? = nil) {
        super.init(frame: frame, options: options)
        setUpGestures()
        setUpControls()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUpGestures()
        setUpControls()
    }

    deinit {
        if LaunchFlags.arguments.contains("-bikar-memlog") { print("[map-mem] a map view was freed") }
    }

    // MARK: Scene

    /// Puts a map on the table. A new route on the same map (another of Velora's courses) comes in without a blank: its
    /// scene is uploaded to the GPU while the old one is still showing, then swapped in whole, and the view stays where
    /// you had it. A different map starts from its overview.
    func show(_ data: MapData, world: WorldModel) {
        let keep = self.data?.title == data.title && self.data?.fabric == data.fabric
        if built != nil, MapMemory.tight {
            // Two cities don't fit in a 4 GB iPad: the old map goes before the next is built, and the table is empty for
            // the moment it takes.
            release()
            install(MapScene.make(data, world: world), data: data, world: world, keepView: keep)
            return
        }
        let b = MapScene.make(data, world: world)
        showGeneration += 1
        let gen = showGeneration
        guard built != nil else {
            install(b, data: data, world: world, keepView: false)
            return
        }
        let box = SceneBox(built: b)
        prepareKeepingAlive([box.built.scene]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, gen == self.showGeneration else { return }
                self.install(box.built, data: data, world: world, keepView: keep)
            }
        }
    }

    private var showGeneration = 0
    private var installedOnce = false

    /// Lets go of the map on show: its scene, what's streamed into it, and its data.
    func release() {
        showGeneration += 1
        detail = nil
        scene = nil
        built = nil
        data = nil
        world = nil
    }

    private func install(_ b: MapScene.Built, data: MapData, world: WorldModel, keepView: Bool) {
        let kept = (yaw: yaw, pitch: pitch, tilt: tilt3D, zoom: zoom, target: target)
        let first = !installedOnce
        installedOnce = true
        self.data = data
        self.world = world
        built = b
        scene = b.scene
        pointOfView = b.camera
        let graphics = street.map { GraphicsProfile.current($0.settings).quality } ?? .spectacular
        detail = MapDebug.off.contains("detail") ? nil
            : MapDetail(world: world, data: data, built: b, view: self, graphics: graphics,
                        streams: (isFullScreen || MapDebug.card3D) && !data.card)
        if LaunchFlags.stats { showsStatistics = true }
        if Self.memLog { geometryMB = Self.geometryBytes(b.scene.rootNode) / 1_048_576 }
        frameCamera()
        resetView()
        if keepView {
            yaw = kept.yaw
            pitch = kept.pitch
            tilt3D = kept.tilt
            dist = min(max(fitDistance * kept.zoom, Self.minDistance), fitDistance * 1.3)
            target = kept.target
        }
        vert = wantedVert()
        b.exag.simdScale = SIMD3(1, vert, 1)
        if keepView { clampTarget() }
        if !isFullScreen { Self.shownCard = self }
        if first { applyDebugFlags(data, world) }
        applyCamera()
        layoutOverlay()
        refreshControls()
        startLink()
    }

    /// Debug: `-bikar-mapzoom 0.2 -bikar-mapfocus 0.35 -bikar-mapyaw 30` opens the map zoomed in on a point of the route
    /// (a fraction of the lap) and turned; `-bikar-map2d` opens it in 2D; `-bikar-mapfull` full screen;
    /// `-bikar-streetview 0.3` opens Street View at that fraction of the lap; `-bikar-maptour 0.3` runs a scripted
    /// camera (in on that point of the lap, along the road, out again) for recording. For screenshots and tests.
    private func applyDebugFlags(_ data: MapData, _ world: WorldModel) {
        if let z = Self.debugValue("-bikar-mapzoom").flatMap(Float.init) {
            dist = min(max(fitDistance * z, Self.minDistance), fitDistance * 1.3)
            vert = wantedVert()
            built?.exag.simdScale = SIMD3(1, vert, 1)
            if let f = Self.debugValue("-bikar-mapfocus").flatMap(Double.init) {
                let p = world.route.main.point(f * world.route.main.length)
                let t = data.map(p.x, p.y, p.z)
                target = SIMD3(t.x, t.y * vert + 0.15, t.z)
            }
        }
        if let y = Self.debugValue("-bikar-mapyaw").flatMap(Float.init) { yaw = y }
        if ProcessInfo.processInfo.arguments.contains("-bikar-map2d") { pitch = Self.maxPitch }
        if let f = Self.debugValue("-bikar-maptour").flatMap(Double.init) { tour = (f, 0) }
        // `-bikar-mapfullcycle 15`: open the full map from the card and close it again, twice, 15 s apart (for measuring
        // that closing it gives its memory back).
        if let every = Self.debugValue("-bikar-mapfullcycle").flatMap(Double.init), !isFullScreen, !Self.openedFullScreen {
            Self.openedFullScreen = true
            // (Whichever card is on show then: the home screen may have made the card afresh meanwhile.)
            Task { @MainActor in
                for round in 1...2 {
                    try? await Task.sleep(for: .seconds(every))
                    print("[map-mem] full map open \(round): \(String(format: "%.0f", MemoryGauge.usedMB)) MB before")
                    Self.shownCard?.presentFullScreen()
                    try? await Task.sleep(for: .seconds(every))
                    print("[map-mem] full map close \(round): \(String(format: "%.0f", MemoryGauge.usedMB)) MB before")
                    Self.openFull?.dismiss(animated: true)
                }
            }
        }
        if ProcessInfo.processInfo.arguments.contains("-bikar-mapfull"), !isFullScreen, !Self.openedFullScreen {
            Self.openedFullScreen = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.presentFullScreen() }
        }
        if let f = Self.debugValue("-bikar-streetview").flatMap(Double.init), !Self.openedStreetView {
            Self.openedStreetView = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.presentStreetView(at: f * world.route.main.length)
            }
        }
    }

    /// The table's height scale for the zoom: the map's exaggeration in the overview, true scale close in. The card never
    /// comes close, and keeps the whole of it at whatever zoom its course is framed.
    private func wantedVert() -> Float {
        guard let data else { return 1 }
        guard isFullScreen else { return data.exaggeration }
        return data.exaggeration == 1 ? 1 : (1 + (data.exaggeration - 1) * min(max((zoom - 0.22) / 0.3, 0), 1))
    }

    private static func debugValue(_ flag: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 1, bounds.height > 1, bounds.size != lastSize || safeAreaInsets != lastInsets else { return }
        let resized = bounds.size != lastSize
        let wasFit = abs(dist - fitDistance) < 0.01
        lastSize = bounds.size
        lastInsets = safeAreaInsets
        if resized {
            frameCamera()
            if wasFit { dist = fitDistance }
            // Drawn again at its new size, if it had stopped.
            if resting { resume() }
        }
        layoutControls()
        layoutOverlay()
    }

    /// Full screen on a phone, the title and buttons keep below the Dynamic Island and clear of the corners.
    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { link?.invalidate(); link = nil } else if built != nil { startLink() }
    }

    private func startLink() {
        defer { resume() }
        guard link == nil, window != nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(step(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        lastStep = 0
    }

    /// Something's come over the map, or gone.
    func hold(_ cover: Cover, _ on: Bool) {
        guard covers.contains(cover) != on else { return }
        if on { covers.insert(cover) } else { covers.remove(cover) }
        if covers.isEmpty { resume() }
    }

    /// Draws again, at full speed.
    private func resume() {
        resting = false
        isPlaying = true
        link?.isPaused = false
        lastStep = 0
        wake()
    }

    /// Stops drawing: the last picture stays.
    private func rest() {
        guard !resting else { return }
        resting = true
        isPlaying = false
        link?.isPaused = true
    }

    /// Something's about to move: full speed from this frame.
    private func wake() {
        pace.wake(CACurrentMediaTime())
        setRate(0)
    }

    private func setRate(_ rate: Int) {
        let frames = rate == 0 ? fullRate : rate
        if preferredFramesPerSecond != frames { preferredFramesPerSecond = frames }
        // The camera's steps at the same pace as the pictures.
        let f = Float(frames)
        let range: CAFrameRateRange = frames == 0 ? .default : CAFrameRateRange(minimum: f, maximum: f, preferred: f)
        if let link, link.preferredFrameRateRange != range { link.preferredFrameRateRange = range }
    }

    /// The end of a frame: how fast to draw the next, or whether to stop. A covered map first finishes coming to its
    /// place and its names fading in, so it's whole when it's uncovered.
    private func settlePace(_ now: CFTimeInterval) {
        let gesture = gestureRecognizers?.contains { $0.state == .began || $0.state == .changed } ?? false
        // The card's slow turn isn't a move to wait for.
        let pose = MapPace.Pose(yaw: isFullScreen ? yaw : 0, pitch: pitch, dist: dist, vert: vert, target: target)
        let still = pace.still(pose, busy: gesture || held != nil || goal != nil || zoomGoal != nil || tour != nil, now: now)
        if covers.isEmpty, isFullScreen || turns {
            // The card turns by the time gone by, so at any pace it turns as fast.
            setRate(isFullScreen ? MapPace.rate(still: still, light: light) : tour != nil ? 0 : light ? MapPace.light : MapPace.resting)
        } else if still > 1 {
            rest()
        }
    }

    /// Looks now and then whether the map should be drawn lighter. Once it is, it stays so until it's closed, rather than
    /// changing back and forth as the device warms and cools.
    private func lighten(_ now: CFTimeInterval) {
        guard lightens else { return }
        if !light, now - lastLightCheck > 1 {
            lastLightCheck = now
            light = !MapDebug.off.contains("light") && GraphicsProfile.lightMap(street?.settings ?? AppSettings())
            if light, antialiasingMode == .multisampling4X { antialiasingMode = .multisampling2X }
        }
        // Each map shown (the card's, then the full one) has a floor of its own.
        if light, let floor = built?.floorNode.geometry as? SCNFloor, floor.reflectivity > 0 { floor.reflectivity = 0 }
    }

    /// Works out how far back the camera sits to show the whole table in a view of this shape.
    private func frameCamera() {
        guard let cam = pointOfView?.camera else { return }
        let tall = bounds.height > bounds.width
        cam.projectionDirection = tall ? .horizontal : .vertical
        cam.fieldOfView = CGFloat(MapCamera.view)
        // The table's corner is this far from its centre; a little more for the labels round the edge.
        let radius = Double(MapData.extent) * 0.72 + 1.2
        let half = cam.fieldOfView * .pi / 360
        fitDistance = Float(radius / sin(half) * 0.86)
        applyCamera()
    }

    /// The camera from yaw and pitch as an orientation, not a look-at, so it can look straight down (2D) with north
    /// still up the screen.
    private func applyCamera() {
        guard let camNode = pointOfView else { return }
        camNode.simdPosition = camera.position
        camNode.simdOrientation = camera.orientation
    }

    private var camera: MapCamera { MapCamera(target: target, yaw: yaw, pitch: pitch, dist: dist) }

    /// Zoom as a fraction of the whole-table view: 1 is the overview, small numbers are close in.
    private var zoom: Float { dist / max(fitDistance, 0.01) }
    private var is2D: Bool { (goal?.pitch ?? pitch) > 89 }

    @objc private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = lastStep == 0 ? 1 / 60 : Float(min(now - lastStep, 0.1))
        lastStep = now
        guard data != nil else { return }
        // A held button keeps acting (after a short pause, so a tap is one step).
        if let held, now - heldSince > 0.25 { apply(held, dt: dt) }
        settle(dt: dt)
        if tour != nil { runTour(dt: dt) }
        if !isFullScreen, tour == nil { spinCard(dt: dt) }
        if let goal { ease(goal, dt: dt) }
        settleHeight(dt: dt)
        // Heights ease back to true scale as you come in close.
        let wantVert = wantedVert()
        if abs(wantVert - vert) > 0.0005, let built {
            vert += (wantVert - vert) * (1 - exp(-dt * 4))
            built.exag.simdScale = SIMD3(1, vert, 1)
            keepTargetOnGround()
        }
        if let built {
            // The start's and the climbs' poles go as you come in close, fading rather than blinking out.
            let poles = min(max((zoom - 0.18) / 0.08, 0), 1)
            built.markersNode?.isHidden = poles == 0
            if let m = built.markersNode, abs(m.opacity - CGFloat(poles)) > 0.004 { m.opacity = CGFloat(poles) }
        }
        applyCamera()
        if isFullScreen, let built, let cam = pointOfView, let lens = cam.camera, bounds.height > 1 {
            // Close in, the floor and its reflection are off the screen: not drawn.
            let half = tan(Float(lens.fieldOfView) * .pi / 360), aspect = Float(bounds.width / bounds.height)
            let tall = lens.projectionDirection == .horizontal
            built.floorNode.isHidden = MapScene.tableFills(from: cam.simdPosition, facing: cam.simdOrientation,
                                                           halfWidth: tall ? half : half * aspect, halfHeight: tall ? half / aspect : half)
        }
        if let built, let cam = pointOfView {
            // Names keep their size on screen, and make way for each other.
            let across = Float(cam.camera?.projectionDirection == .horizontal ? bounds.width : bounds.height)
            let fov = Float(cam.camera?.fieldOfView ?? 36) * .pi / 180
            // Smaller in the setup screen's card, and on a phone's full screen, than on a big screen.
            let labelScale: CGFloat = isFullScreen ? (min(bounds.width, bounds.height) > 600 ? 1 : 0.82) : 0.52
            MapLabels.update(built.labels, view: self, camera: cam, zoom: zoom, vert: vert, dt: dt,
                             unitsPerPoint: 2 * tan(fov / 2) / max(across, 1), scale: labelScale)
        }
        detail?.frame(zoom: zoom, dist: dist, vert: vert)
        if abs(compass.heading - yaw) > 0.05 { compass.heading = yaw }
        if now - lastDetail > 0.25 {
            lastDetail = now
            detail?.update(targetTable: SIMD2(target.x, target.z), zoom: zoom, dist: dist, vert: vert, now: now)
        }
        lighten(now)
        settlePace(now)
        if Self.memLog, now - lastMemLog > 2 {
            lastMemLog = now
            let gpu = Double(device?.currentAllocatedSize ?? 0) / 1_048_576
            print(String(format: "[map-mem] %@ %.0f MB used · Metal %.0f MB · scene geometry %.0f MB · %.0fx%.0f px",
                         isFullScreen ? "full" : "card", MemoryGauge.usedMB, gpu, geometryMB,
                         bounds.width * contentScaleFactor, bounds.height * contentScaleFactor))
        }
    }

    /// `-bikar-memlog`: the map's own memory line every two seconds (what the app uses, what Metal holds, and the bytes
    /// of the scene's geometry as handed to SceneKit).
    private static let memLog = LaunchFlags.arguments.contains("-bikar-memlog")
    private var lastMemLog: CFTimeInterval = 0
    private var geometryMB: Double = 0

    private static func geometryBytes(_ root: SCNNode) -> Double {
        var seen = Set<ObjectIdentifier>()
        var bytes = 0
        root.enumerateHierarchy { n, _ in
            guard let g = n.geometry, seen.insert(ObjectIdentifier(g)).inserted else { return }
            // From the counts, not `data` (a Metal buffer's source has none to hand back).
            for s in g.sources { bytes += s.vectorCount * s.componentsPerVector * s.bytesPerComponent }
            for e in g.elements { bytes += e.primitiveCount * 3 * e.bytesPerIndex }
        }
        return Double(bytes)
    }

    // MARK: The card: the course, turning

    /// How fast the card turns (degrees a second: a turn in 45 s) and how steeply it looks down.
    private static let cardSpin: Float = 8
    private static let cardPitch: Float = 46
    private var cardFrame: (key: String, centre: SIMD3<Float>, dist: Float)?

    /// The setup screen's card shows the chosen course filling the view and turning slowly about its middle, not
    /// the whole table.
    private func spinCard(dt: Float) {
        guard let f = courseFraming() else { return }
        groundY = nil
        goal = nil
        zoomGoal = nil
        let k = 1 - exp(-dt * 3)
        if turns { yaw = Self.turned(yaw, by: dt) }
        pitch += (Self.cardPitch - pitch) * k
        target += (f.centre - target) * k
        dist += (f.dist - dist) * k
    }

    /// The card's turn after so many seconds more: by the time gone by, not by the frame.
    static func turned(_ yaw: Float, by dt: Float) -> Float { (yaw + dt * cardSpin).truncatingRemainder(dividingBy: 360) }

    /// Where the camera looks and how far back it sits for the course's own circle to fill the view's narrow side,
    /// whichever way it has turned.
    private func courseFraming() -> (centre: SIMD3<Float>, dist: Float)? {
        guard let data, !data.routeLine.isEmpty, let cam = pointOfView?.camera, bounds.width > 1 else { return nil }
        let key = "\(data.title)|\(data.routeLine.count)|\(data.routeLine[0].p)|\(Int(bounds.width))x\(Int(bounds.height))"
        if let f = cardFrame, f.key == key { return (f.centre, f.dist) }
        var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        var y: Float = 0
        for r in data.routeLine {
            lo = simd_min(lo, SIMD2(r.p.x, r.p.z)); hi = simd_max(hi, SIMD2(r.p.x, r.p.z))
            y += r.p.y
        }
        let c = (lo + hi) / 2
        var radius: Float = 0.05
        for r in data.routeLine { radius = max(radius, simd_distance(SIMD2(r.p.x, r.p.z), c)) }
        let half = Float(cam.fieldOfView) * .pi / 360
        let f = (centre: SIMD3(c.x, y / Float(data.routeLine.count) * vert, c.y), dist: radius * 1.06 / sin(half))
        cardFrame = (key, f.centre, f.dist)
        return f
    }

    /// The scripted camera of `-bikar-maptour`: where on the lap it centres, and how far into the 30 s script it is.
    private var tour: (fraction: Double, t: Float)?

    /// Two seconds of the overview, in to 0.05 over six, along the road for six, in to 0.012, a turn, out to 0.3 and back
    /// to the overview; then again.
    private func runTour(dt: Float) {
        guard var t = tour, let data, let world, !data.routeLine.isEmpty else { return }
        t.t = (t.t + dt).truncatingRemainder(dividingBy: 30)
        tour = t
        let s = t.t
        func lerp(_ a: Float, _ b: Float, _ x: Float) -> Float { a + (b - a) * min(max(x, 0), 1) }
        func smooth(_ x: Float) -> Float { let c = min(max(x, 0), 1); return c * c * (3 - 2 * c) }
        let zoom: Float
        var along = t.fraction
        switch s {
        case ..<2: zoom = 1
        case ..<8: zoom = exp(lerp(log(1), log(0.05), smooth((s - 2) / 6)))
        case ..<14: zoom = 0.05; along += Double(smooth((s - 8) / 6)) * 0.08
        case ..<18: zoom = exp(lerp(log(0.05), log(0.012), smooth((s - 14) / 4))); along += 0.08
        case ..<24: zoom = exp(lerp(log(0.012), log(0.3), smooth((s - 18) / 6))); along += 0.08
        default: zoom = exp(lerp(log(0.3), log(1), smooth((s - 24) / 6))); along += 0.08
        }
        groundY = nil
        yaw = s < 18 ? 0 : lerp(0, 40, smooth((s - 18) / 6)) * (1 - smooth((s - 24) / 6))
        dist = fitDistance * zoom
        let p = world.route.main.point(along.truncatingRemainder(dividingBy: 1) * world.route.main.length)
        let q = data.map(p.x, p.y, p.z)
        let focus = SIMD3(q.x, q.y * vert + 0.15, q.z)
        // Out at the overview the camera looks at the table's middle; in close, at the road.
        let pull = smooth((1 - zoom) / 0.6)
        target = Self.defaultTarget + (focus - Self.defaultTarget) * pull
    }

    /// One frame of an eased move.
    private func ease(_ g: Goal, dt: Float) {
        let k = 1 - exp(-dt * 7)
        var done = true
        if let p = g.pitch {
            if abs(p - pitch) < 0.15 { pitch = p } else { pitch += (p - pitch) * k; done = false }
        }
        if let y = g.yaw {
            // The shortest way round.
            let turn = Self.wrap(yaw - y)
            if abs(turn) < 0.2 { yaw = y } else { yaw -= turn * k; done = false }
        }
        // How far the view slides with it: as far as the zoom has come, so it pulls straight back from where you were.
        var slide = k
        if let d = g.dist {
            let next = MapCamera.zoomed(dist, to: d, by: k)
            if abs(d - dist) > 0.01 * d { slide = (next - dist) / (d - dist) }
            dist = next
            if dist != d { done = false }
        }
        if let t = g.target {
            groundY = nil
            if simd_distance(t, target) < 0.005 { target = t } else { target += (t - target) * slide; done = false }
        }
        if done { goal = nil }
        refreshControls()
    }

    /// An angle in degrees brought into -180..<180.
    private static func wrap(_ a: Float) -> Float {
        var x = (a + 180).truncatingRemainder(dividingBy: 360)
        if x < 0 { x += 360 }
        return x - 180
    }

    private func keepTargetOnGround() {
        guard let data else { return }
        let h = data.groundHeight(atTable: SIMD2(target.x, target.z))
        groundY = max((h - data.base) * data.k, data.waterY ?? -1) * vert + 0.15
    }

    /// The height the camera's point is coming to (`keepTargetOnGround`): it rides over the hills rather than bumping up
    /// and down each one as the view slides or zooms.
    private var groundY: Float?

    private func settleHeight(dt: Float) {
        guard let y = groundY else { return }
        if abs(y - target.y) < max(dist, 0.1) * 0.0005 { target.y = y; groundY = nil } else { target.y += (y - target.y) * (1 - exp(-dt * 8)) }
    }

    // MARK: Gestures — as a maps app behaves

    /// One finger (or the mouse) drags the map: the ground under it stays under it, and it coasts when let go. A
    /// pinch zooms about the fingers; two fingers twisted turn the map; two fingers dragged up or down tilt it; a
    /// double-tap zooms in a step at that point, a two-finger tap zooms out. On a Mac the scroll wheel (or a trackpad
    /// scroll) zooms about the pointer, and a drag with ⌘ held turns the map sideways and tilts it up and down (⌥ or
    /// the right button do too). Turning and tilting are only ever deliberate, so a casual drag never moves them.
    private func setUpGestures() {
        let drag = UIPanGestureRecognizer(target: self, action: #selector(dragPan(_:)))
        drag.maximumNumberOfTouches = 1
        drag.allowedScrollTypesMask = []
        drag.delegate = self
        addGestureRecognizer(drag)
        let tilt = UIPanGestureRecognizer(target: self, action: #selector(twoFingerDrag(_:)))
        tilt.minimumNumberOfTouches = 2
        tilt.maximumNumberOfTouches = 2
        tilt.allowedScrollTypesMask = []
        tilt.delegate = self
        addGestureRecognizer(tilt)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:)))
        pinch.delegate = self
        addGestureRecognizer(pinch)
        let twist = UIRotationGestureRecognizer(target: self, action: #selector(twist(_:)))
        twist.delegate = self
        addGestureRecognizer(twist)
        let wheel = UIPanGestureRecognizer(target: self, action: #selector(scrollZoom(_:)))
        wheel.allowedScrollTypesMask = .all
        wheel.allowedTouchTypes = []
        wheel.delegate = self
        addGestureRecognizer(wheel)
        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        double.numberOfTapsRequired = 2
        addGestureRecognizer(double)
        let twoTap = UITapGestureRecognizer(target: self, action: #selector(twoFingerTap(_:)))
        twoTap.numberOfTouchesRequired = 2
        addGestureRecognizer(twoTap)
        let tap = UITapGestureRecognizer(target: self, action: #selector(singleTap(_:)))
        tap.require(toFail: double)
        addGestureRecognizer(tap)
        // On the setup screen the map is a picture: a tap opens the full map, and nothing else moves it.
        let open = UITapGestureRecognizer(target: self, action: #selector(cardTapped))
        addGestureRecognizer(open)
        cardTap = open
    }

    private weak var cardTap: UITapGestureRecognizer?

    @objc private func cardTapped() {
        guard !isFullScreen else { return }
        presentFullScreen()
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        !(g is UITapGestureRecognizer) && !(other is UITapGestureRecognizer)
    }

    /// A touch that lands on a button (the rider, carried out onto the route for Street View) is the button's alone: the
    /// map doesn't pan, turn or zoom along with it, however quickly the finger leaves the button. (A pan only begins some
    /// points from where the finger came down, by when a quick drag on an iPad is already off the button.) Only the map's
    /// own drag, tilt, pinch, twist and scroll ask: the taps and the rider's carry have no delegate.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        wake()
        guard g.view === self, let v = touch.view, !MapDebug.off.contains("touchfix") else { return true }
        return !controls.contains { !$0.isHidden && v.isDescendant(of: $0) }
    }

    /// The page this map sits on scrolls with the same gestures: here the map wins, so dragging and scrolling over
    /// it move the map, not the page.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other.view is UIScrollView
    }

    /// Drags and taps that start on a button belong to the button.
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        wake()
        guard g.view === self else { return super.gestureRecognizerShouldBegin(g) }
        // The setup screen's card: only the tap that opens the full map; no zoom, pan, turn or tilt, and a scroll
        // over it scrolls the page.
        if g === cardTap { return !isFullScreen && !controls.contains { !$0.isHidden && $0.frame.insetBy(dx: -4, dy: -4).contains(g.location(in: self)) } }
        if !isFullScreen { return false }
        if g is UIPanGestureRecognizer, g.numberOfTouches == 0 { return true }   // a scroll
        let p = g.location(in: self)
        return !controls.contains { !$0.isHidden && $0.frame.insetBy(dx: -4, dy: -4).contains(p) }
    }

    /// Where a screen point meets the table's ground plane at the height the camera looks at, in scene units.
    private func groundPoint(at p: CGPoint, planeY: Float? = nil) -> SIMD3<Float>? {
        camera.ground(at: p, in: bounds.size, y: planeY)
    }

    /// Moves the view so the ground point `anchor` sits under the screen point `p` (how a map keeps the ground
    /// under your finger while you drag, pinch or turn).
    private func keep(_ anchor: SIMD3<Float>, under p: CGPoint) {
        var c = camera
        c.keep(anchor, under: p, in: bounds.size)
        target = c.target
        clampTarget()
    }

    /// A gesture took over: whatever the camera was doing on its own stops.
    private func touched() {
        goal = nil
        panVelocity = .zero
        zoomGoal = nil
        refreshControls()
    }

    // Panning, with inertia; or, with ⌘ held, turning and tilting.
    private var dragAnchor: SIMD3<Float>?
    private var dragTurns = false
    private var panVelocity = SIMD3<Float>.zero
    private var lastDragTime: CFTimeInterval = 0

    @objc private func dragPan(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: self)
        if g.state == .began {
            touched()
            dragTurns = !g.modifierFlags.intersection([.command, .alternate]).isEmpty || g.buttonMask.contains(.secondary)
        }
        if dragTurns {
            guard g.state == .began || g.state == .changed else { dragTurns = false; return }
            let t = g.translation(in: self)
            g.setTranslation(.zero, in: self)
            let centre = CGPoint(x: bounds.midX, y: bounds.midY)
            let anchor = groundPoint(at: centre)
            yaw -= Float(t.x) * 0.35
            pitch = min(max(pitch + Float(t.y) * 0.25, Self.minPitch), Self.maxPitch)
            if pitch < 85 { tilt3D = pitch }
            if let anchor { keep(anchor, under: centre) }
            refreshControls()
            return
        }
        switch g.state {
        case .began:
            dragAnchor = groundPoint(at: p)
            lastDragTime = CACurrentMediaTime()
        case .changed:
            guard let anchor = dragAnchor else { return }
            let before = target
            keep(anchor, under: p)
            let now = CACurrentMediaTime()
            let dt = Float(max(now - lastDragTime, 1 / 120))
            // A rolling estimate of how fast the map is moving, for the coast after the finger lifts.
            let v = (target - before) / dt
            panVelocity = panVelocity * 0.6 + v * 0.4
            lastDragTime = now
        case .ended:
            dragAnchor = nil
            if CACurrentMediaTime() - lastDragTime > 0.12 { panVelocity = .zero }
            let speed = simd_length(panVelocity)
            let cap = dist * 1.6
            if speed > cap { panVelocity *= cap / speed }
        default:
            dragAnchor = nil
            panVelocity = .zero
        }
    }

    // Two fingers: pinch to zoom about the fingers, twist to turn, drag up and down to tilt. Each only engages once
    // it's clearly meant (a pinch past 3%, a twist past 11°, a vertical drag past 14 pt with no pinch), and once
    // two fingers have committed to tilting they can't zoom or turn until they lift, so a slightly uneven pinch
    // never corkscrews the view.
    private struct TwoFingers {
        var zooming = false, turning = false, tilting = false
        var scale: CGFloat = 1, rotation: CGFloat = 0
        var baseScale: CGFloat = 1, baseRotation: CGFloat = 0, baseY: CGFloat = 0
        var startDist: Float = 0, startYaw: Float = 0
        var anchor: SIMD3<Float>?
        var lastY: CGFloat = 0
    }
    private var two = TwoFingers()

    /// A pinch, twist or tilt ended: the next starts afresh, once none of them is still going.
    private func endTwoFingers(_ g: UIGestureRecognizer) {
        let going = gestureRecognizers?.contains { o in
            o !== g && (o.state == .began || o.state == .changed)
                && (o is UIPinchGestureRecognizer || o is UIRotationGestureRecognizer || (o as? UIPanGestureRecognizer)?.minimumNumberOfTouches == 2)
        } ?? false
        if !going { two = TwoFingers() }
    }

    private func beginTwoFingers(at p: CGPoint) {
        guard two.anchor == nil else { return }
        touched()
        two = TwoFingers()
        two.anchor = groundPoint(at: p) ?? target
    }

    @objc private func pinch(_ g: UIPinchGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began:
            beginTwoFingers(at: p)
            two.scale = g.scale
        case .changed:
            two.scale = g.scale
            if two.tilting { return }
            if !two.zooming, abs(g.scale - 1) > 0.03 {
                two.zooming = true
                two.baseScale = g.scale
                two.startDist = dist
            }
            if two.zooming {
                dist = min(max(two.startDist * Float(two.baseScale / max(g.scale, 0.05)), Self.minDistance), fitDistance * 1.3)
            }
            // Whether zooming yet or not, the ground stays under the fingers: two fingers also pan.
            if let a = two.anchor { keep(a, under: p) } else { keepTargetOnGround() }
        default: endTwoFingers(g)
        }
    }

    @objc private func twist(_ g: UIRotationGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began:
            beginTwoFingers(at: p)
            two.rotation = g.rotation
        case .changed:
            two.rotation = g.rotation
            if two.tilting { return }
            if !two.turning, abs(g.rotation) > 0.19 {
                two.turning = true
                two.baseRotation = g.rotation
                two.startYaw = yaw
            }
            if two.turning {
                yaw = two.startYaw + Float(g.rotation - two.baseRotation) * 180 / .pi
                if let a = two.anchor { keep(a, under: p) }
                refreshControls()
            }
        default: endTwoFingers(g)
        }
    }

    @objc private func twoFingerDrag(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self)
        switch g.state {
        case .began:
            beginTwoFingers(at: g.location(in: self))
            two.baseY = t.y
            two.lastY = t.y
        case .changed:
            if two.zooming || two.turning { two.lastY = t.y; return }
            if !two.tilting {
                // Both fingers moving together, up or down, with no pinch or twist to speak of.
                let dy = t.y - two.baseY
                let steady = abs(two.scale - 1) < 0.05 && abs(two.rotation) < 0.1
                if steady, abs(dy) > 14, abs(t.x) < abs(dy) * 0.7 {
                    two.tilting = true
                    two.lastY = t.y
                } else {
                    two.lastY = t.y
                    return
                }
            }
            let dy = Float(t.y - two.lastY)
            two.lastY = t.y
            pitch = min(max(pitch + dy * 0.3, Self.minPitch), Self.maxPitch)
            if pitch < 85 { tilt3D = pitch }
            keepTargetOnGround()
            refreshControls()
        default: endTwoFingers(g)
        }
    }

    /// The scroll wheel, a trackpad's two-finger scroll or a mouse's surface: zoom about the pointer. Each step moves where
    /// the zoom is going, and it eases there (`settle`), so a wheel's notches run together.
    @objc private func scrollZoom(_ g: UIPanGestureRecognizer) {
        if g.state == .began {
            goal = nil
            panVelocity = .zero
            refreshControls()
        }
        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        guard t.y != 0 else { return }
        let p = g.location(in: self)
        zoomOn(by: exp(-Float(t.y) * 0.004), about: groundPoint(at: p), at: p)
    }

    /// Moves where the zoom is going by a factor (under 1 comes in), from where it was already going.
    private func zoomOn(by factor: Float, about anchor: SIMD3<Float>?, at p: CGPoint) {
        let going = zoomGoal?.dist ?? dist
        zoomGoal = (min(max(going * factor, Self.minDistance), fitDistance * 1.3), anchor, p)
    }

    // Taps: double-tap zooms in a step at that point; a two-finger tap zooms out.
    private var zoomGoal: (dist: Float, anchor: SIMD3<Float>?, at: CGPoint)?

    @objc private func doubleTap(_ g: UITapGestureRecognizer) {
        let p = g.location(in: self)
        touched()
        zoomGoal = (max(dist * 0.5, Self.minDistance), groundPoint(at: p), p)
    }

    @objc private func twoFingerTap(_ g: UITapGestureRecognizer) {
        let p = g.location(in: self)
        touched()
        zoomGoal = (min(dist * 2, fitDistance * 1.3), groundPoint(at: p), p)
    }

    /// While choosing a point for Street View, a tap on the route stands you there.
    @objc private func singleTap(_ g: UITapGestureRecognizer) {
        guard picking else { return }
        let p = g.location(in: self)
        if let hit = routePoint(near: p) {
            setPicking(false)
            presentStreetView(at: hit.s)
        } else {
            hint.text = MacApp.isMac ? tr("CLICK ON THE GLOWING ROUTE ITSELF", comment: "The map, choosing a point for Street View: a hint on a Mac. Short, in capitals.")
                : tr("TAP ON THE GLOWING ROUTE ITSELF", comment: "The map, choosing a point for Street View: a hint. Short, in capitals.")
        }
    }

    /// The coast after a drag, and an animated zoom step: both advance every frame.
    private func settle(dt: Float) {
        if simd_length(panVelocity) > 0.001, dragAnchor == nil {
            target += panVelocity * dt
            panVelocity *= exp(-dt * 3.2)
            if simd_length(panVelocity) < 0.002 { panVelocity = .zero }
            clampTarget()
        }
        if let goal = zoomGoal {
            dist = MapCamera.zoomed(dist, to: goal.dist, by: 1 - exp(-dt * 12))
            if let a = goal.anchor { keep(a, under: goal.at) } else { keepTargetOnGround() }
            if dist == goal.dist { zoomGoal = nil }
        }
    }

    private func clampTarget() {
        let lim = MapData.extent / 2
        target.x = min(max(target.x, -lim), lim)
        target.z = min(max(target.z, -lim), lim)
        keepTargetOnGround()
    }

    /// The whole route, north up, in 3D (or 2D when `-bikar-map2d` asks).
    private func resetView() {
        panVelocity = .zero
        zoomGoal = nil
        goal = nil
        groundY = nil
        pitch = Self.defaultPitch
        tilt3D = Self.defaultPitch
        dist = fitDistance
        target = Self.defaultTarget
        yaw = 0
        refreshControls()
    }

    // MARK: Buttons

    /// Its labels and buttons, not the scene: SceneKit offers every node of the table (each building, tree and tile)
    /// and works out each one's bounds under the scene lock the renderer holds, so VoiceOver or a UI test reading the
    /// screen would wait minutes.
    override var accessibilityElements: [Any]? {
        get { (([titleLabel, subtitleLabel, hint] as [UIView]) + controls).filter { !$0.isHidden } }
        set {}
    }

    private func setUpControls() {
        for v in controls { addSubview(v) }
        compass.left.addTarget(self, action: #selector(turnLeftDown), for: .touchDown)
        compass.right.addTarget(self, action: #selector(turnRightDown), for: .touchDown)
        zoomPill.plus.addTarget(self, action: #selector(zoomInDown), for: .touchDown)
        zoomPill.minus.addTarget(self, action: #selector(zoomOutDown), for: .touchDown)
        for b in [compass.left, compass.right, zoomPill.plus, zoomPill.minus] {
            b.addTarget(self, action: #selector(letGo), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        }
        compass.north.addTarget(self, action: #selector(northUp), for: .primaryActionTriggered)
        modeButton.addTarget(self, action: #selector(toggle2D), for: .primaryActionTriggered)
        fitButton.addTarget(self, action: #selector(showWholeRoute), for: .primaryActionTriggered)
        riderButton.addTarget(self, action: #selector(riderTapped), for: .primaryActionTriggered)
        expandButton.addTarget(self, action: #selector(expandTapped), for: .primaryActionTriggered)
        riderButton.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(carryRider(_:))))

        fitButton.accessibilityLabel = tr("Show the whole route", comment: "The map, VoiceOver: the button that zooms out to the whole route.")
        fitButton.accessibilityIdentifier = "map_fit"
        modeButton.accessibilityIdentifier = "map_2d3d"
        riderButton.accessibilityLabel = tr("Street View", comment: "The map, VoiceOver: the button that opens Street View (the route seen from the saddle).")
        riderButton.accessibilityHint = tr("Then tap the route, or drag the rider onto it, to see that point from the saddle")
        riderButton.accessibilityIdentifier = "map_streetView"
        riderButton.isHidden = street == nil
        showControlsForMode()
        expandButton.accessibilityIdentifier = "map_expand"
        setExpandGlyph()

        titleLabel.isHidden = true
        titleLabel.isUserInteractionEnabled = false
        titleLabel.textColor = UIColor(hex: 0x22E4FF)
        titleLabel.backgroundColor = UIColor(hex: 0x0B0518, alpha: 0.78)
        titleLabel.layer.cornerRadius = 10
        titleLabel.layer.borderWidth = 1.5
        titleLabel.layer.borderColor = UIColor(hex: 0x22E4FF, alpha: 0.85).cgColor
        titleLabel.layer.masksToBounds = true
        titleLabel.accessibilityTraits = .header
        addSubview(titleLabel)
        subtitleLabel.isHidden = true
        subtitleLabel.isUserInteractionEnabled = false
        subtitleLabel.textColor = UIColor(hex: 0xC8C0E0)
        subtitleLabel.textAlignment = .right
        subtitleLabel.layer.shadowColor = UIColor.black.cgColor
        subtitleLabel.layer.shadowOpacity = 0.9
        subtitleLabel.layer.shadowRadius = 2
        subtitleLabel.layer.shadowOffset = .zero
        addSubview(subtitleLabel)
        creditLabel.isHidden = true
        creditLabel.isUserInteractionEnabled = false
        creditLabel.textColor = UIColor(hex: 0xC8C0E0)
        creditLabel.font = UIFont.systemFont(ofSize: 10, weight: .semibold)
        creditLabel.layer.shadowColor = UIColor.black.cgColor
        creditLabel.layer.shadowOpacity = 0.9
        creditLabel.layer.shadowRadius = 2
        creditLabel.layer.shadowOffset = .zero
        creditLabel.accessibilityIdentifier = "mapCredit"
        addSubview(creditLabel)

        hint.isHidden = true
        hint.isUserInteractionEnabled = false
        hint.numberOfLines = 2
        hint.textAlignment = .center
        hint.textColor = .black
        hint.backgroundColor = MapControlStyle.rider
        hint.layer.cornerRadius = 10
        hint.layer.masksToBounds = true
        addSubview(hint)
        ring.isHidden = true
        ring.isUserInteractionEnabled = false
        ring.layer.borderColor = MapControlStyle.rider.cgColor
        ring.layer.borderWidth = 3
        ring.backgroundColor = MapControlStyle.rider.withAlphaComponent(0.25)
        addSubview(ring)
    }

    private func setExpandGlyph() {
        guard var c = expandButton.configuration else { return }
        c.image = UIImage(systemName: isFullScreen ? "xmark" : "arrow.up.left.and.arrow.down.right")
        expandButton.configuration = c
        expandButton.accessibilityLabel = isFullScreen ? tr("Close the map") : tr("Show the map full screen")
    }

    @objc private func turnLeftDown() { press(.turnLeft) }
    @objc private func turnRightDown() { press(.turnRight) }
    @objc private func zoomInDown() { press(.zoomIn) }
    @objc private func zoomOutDown() { press(.zoomOut) }
    @objc private func letGo() { held = nil }   // not `release`: that would override NSObject's

    private func press(_ h: Held) {
        wake()
        panVelocity = .zero
        goal = nil
        held = h
        heldSince = CACurrentMediaTime()
        apply(h, dt: 0.22)
    }

    /// A button acting for `dt` seconds: zoom by a factor, turn by degrees (left turns the map anticlockwise).
    private func apply(_ h: Held, dt: Float) {
        switch h {
        case .zoomIn: zoomOn(by: exp(-dt * 1.6), about: nil, at: .zero)
        case .zoomOut: zoomOn(by: exp(dt * 1.6), about: nil, at: .zero)
        case .turnLeft: yaw -= 70 * dt
        case .turnRight: yaw += 70 * dt
        }
        refreshControls()
    }

    private func move(_ change: (inout Goal) -> Void) {
        wake()
        panVelocity = .zero
        zoomGoal = nil
        var g = goal ?? Goal()
        change(&g)
        goal = g
        refreshControls()
    }

    @objc private func northUp() { move { $0.yaw = 0 } }

    /// 2D looks straight down; 3D goes back to the tilt you had.
    @objc private func toggle2D() {
        let flat = is2D
        if !flat, pitch < 85 { tilt3D = pitch }
        move { $0.pitch = flat ? self.tilt3D : Self.maxPitch }
    }

    /// Back out to the whole route, keeping the way the map's turned and tilted.
    @objc private func showWholeRoute() {
        move {
            $0.dist = self.fitDistance
            $0.target = Self.defaultTarget
        }
    }

    @objc private func expandTapped() {
        setPicking(false)
        if isFullScreen { onClose?() } else { presentFullScreen() }
    }

    /// The card shows only the expand button; the full map has every control.
    private func showControlsForMode() {
        for v in [zoomPill, fitButton, modeButton, compass] as [UIView] { v.isHidden = !isFullScreen }
        riderButton.isHidden = street == nil || !isFullScreen
    }

    private func refreshControls() {
        compass.heading = yaw
        let flat = is2D
        // The button offers the other view, as a maps app's does.
        let title = flat ? "3D" : "2D"
        if modeButton.configuration?.title != title {
            modeButton.configuration?.title = title
            MapControlStyle.size(modeButton, side: buttonSide)
        }
        modeButton.accessibilityLabel = flat ? tr("Show in 3D") : tr("Show in 2D, from straight above")
    }

    // MARK: Street View

    @objc private func riderTapped() {
        // With VoiceOver there's no route to aim at: stand at the start line.
        if UIAccessibility.isVoiceOverRunning {
            presentStreetView(at: 0)
            return
        }
        setPicking(!picking)
    }

    private func setPicking(_ on: Bool) {
        picking = on
        hint.isHidden = !on
        if on {
            hint.text = MacApp.isMac ? tr("CLICK THE ROUTE TO SEE IT FROM THE SADDLE", comment: "The map: a hint on a Mac after pressing Street View. Short, in capitals.")
                : tr("TAP THE ROUTE TO SEE IT FROM THE SADDLE", comment: "The map: a hint after pressing Street View. Short, in capitals.")
        }
        if !on { ring.isHidden = true }
        if var c = riderButton.configuration {
            c.background.backgroundColor = on ? MapControlStyle.rider : MapControlStyle.ink
            c.baseForegroundColor = on ? .black : MapControlStyle.rider
            riderButton.configuration = c
        }
        riderButton.accessibilityValue = on ? tr("Choosing a point", comment: "The map, VoiceOver: Street View is waiting for you to pick a point on the route.") : nil
        setNeedsLayout()
        layoutHint()
    }

    /// The nearest point of the route to a screen point, if it's within reach of a fingertip: how far along the lap
    /// (metres) and where it is on screen.
    private func routePoint(near p: CGPoint, within reach: CGFloat = 56) -> (s: Double, at: CGPoint)? {
        guard let data, !data.routeLine.isEmpty else { return nil }
        var best: (d: CGFloat, i: Int, at: CGPoint)?
        for (i, r) in data.routeLine.enumerated() {
            let q = projectPoint(SCNVector3(r.p.x, r.p.y * vert + 0.03, r.p.z))
            guard q.z > 0, q.z < 1 else { continue }
            let at = CGPoint(x: CGFloat(q.x), y: CGFloat(q.y))
            let d = hypot(at.x - p.x, at.y - p.y)
            if d < (best?.d ?? reach) { best = (d, i, at) }
        }
        // `MapData.routeLine` samples the lap every 20 m.
        return best.map { (min(Double($0.i) * 20, world?.route.main.length ?? .infinity), $0.at) }
    }

    /// Dragging the rider out of his button and dropping him on the route, as a maps app's Street View works.
    @objc private func carryRider(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: self)
        let side = buttonSide * 1.3
        switch g.state {
        case .began:
            touched()
            setPicking(true)
            let image = UIImage(systemName: "figure.outdoor.cycle",
                                withConfiguration: UIImage.SymbolConfiguration(pointSize: side * 0.7, weight: .bold))
            let v = UIImageView(image: image)
            v.tintColor = MapControlStyle.rider
            v.layer.shadowColor = UIColor.black.cgColor
            v.layer.shadowOpacity = 0.7
            v.layer.shadowRadius = 4
            v.layer.shadowOffset = .zero
            addSubview(v)
            carried = v
            fallthrough
        case .changed:
            // Held above the fingertip so you can see where he'll land.
            carried?.center = CGPoint(x: p.x, y: p.y - side * 0.8)
            if let hit = routePoint(near: p) {
                ring.bounds = CGRect(x: 0, y: 0, width: side * 0.7, height: side * 0.7)
                ring.layer.cornerRadius = side * 0.35
                ring.center = hit.at
                ring.isHidden = false
            } else {
                ring.isHidden = true
            }
        case .ended:
            let hit = routePoint(near: p)
            carried?.removeFromSuperview()
            carried = nil
            setPicking(false)
            if let hit { presentStreetView(at: hit.s) }
        default:
            carried?.removeFromSuperview()
            carried = nil
            setPicking(false)
        }
    }

    /// Street View at `s` metres along the lap: the ride's own world, from the saddle. The map stops drawing
    /// underneath until you come back.
    private func presentStreetView(at s: Double) {
        guard let world, let street, let root = window?.rootViewController else { return }
        var top = root
        while let next = top.presentedViewController { top = next }
        let vc = StreetViewController(world: world, start: s, settings: street.settings, kit: street.kit)
        vc.onClose = { [weak self] in
            self?.hold(.street, false)
        }
        hold(.street, true)
        rest()
        top.present(vc, animated: true)
    }

    // MARK: Full screen

    /// The same map, the whole screen: a UIKit presentation from wherever this map sits, so the home screen
    /// needs no part in it. The new view takes this one's camera.
    private func presentFullScreen() {
        guard let data, let world, let root = window?.rootViewController else { return }
        var top = root
        while let next = top.presentedViewController { top = next }
        let vc = MapFullScreenController(data: data, world: world, street: street, yaw: yaw, pitch: pitch, zoom: zoom, target: target)
        vc.modalPresentationStyle = .fullScreen
        vc.modalTransitionStyle = .crossDissolve
        Self.openFull = vc
        // The card, and the home screen's moving backdrop, stop under it (on a Mac they stay in the window).
        hold(.full, true)
        OpenPages.shared.fullMap = true
        vc.onClosed = { [weak self] in
            OpenPages.shared.fullMap = false
            self?.hold(.full, false)
        }
        top.present(vc, animated: true)
    }

    /// Closes the full map (and Street View over it), if it's open: another page is on its way.
    static func closeFullMap() { openFull?.presentingViewController?.dismiss(animated: true) }

    /// For `-bikar-mapfullcycle`: the card on show and the full map open (weak: they're the home screen's and the
    /// presentation's to keep).
    private static weak var shownCard: MapView?
    private static weak var openFull: MapFullScreenController?

    /// Takes over another map's view.
    func adopt(yaw: Float, pitch: Float, zoom: Float, target: SIMD3<Float>) {
        self.yaw = yaw
        self.pitch = min(max(pitch, Self.minPitch), Self.maxPitch)
        if pitch < 85 { tilt3D = self.pitch }
        self.target = target
        self.dist = min(max(fitDistance * zoom, Self.minDistance), fitDistance * 1.3)
        goal = nil
        applyCamera()
        refreshControls()
    }

    // MARK: Layout

    /// The buttons' size: a maps app's on a full screen, smaller in the setup screen's card, and never so big the
    /// column runs off a short map.
    private var metrics: (side: CGFloat, inset: CGFloat, gap: CGFloat) {
        let inset: CGFloat = isFullScreen ? 16 : 10
        let preferred: CGFloat = isFullScreen ? 44 : (bounds.width < 420 ? 30 : 34)
        let room = bounds.height - safeAreaInsets.top - safeAreaInsets.bottom - 2 * inset
        let side = max(22, min(preferred, (room / 8.6).rounded(.down)))
        return (side, inset, (side * 0.22).rounded())
    }

    /// The expand button top right; under it, from the bottom up: Street View, zoom, the whole route, 2D/3D and
    /// the compass, all on one centre line, inside the safe area.
    private func layoutControls() {
        let (b, inset, gap) = metrics
        buttonSide = b
        let right = bounds.width - safeAreaInsets.right - inset
        let compassSide = (b * 1.5).rounded()
        let cx = right - compassSide / 2
        expandButton.frame = CGRect(x: cx - b / 2, y: safeAreaInsets.top + inset, width: b, height: b)
        var y = bounds.height - safeAreaInsets.bottom - inset
        func place(_ v: UIView, _ w: CGFloat, _ h: CGFloat) {
            y -= h
            v.frame = CGRect(x: (cx - w / 2).rounded(), y: y.rounded(), width: w, height: h)
            y -= gap
        }
        place(riderButton, b, b)
        place(zoomPill, b, (b * 1.9).rounded())
        place(fitButton, b, b)
        place(modeButton, b, b)
        place(compass, compassSide, compassSide)
        for button in [riderButton, fitButton, expandButton] { MapControlStyle.size(button, side: b) }
        MapControlStyle.size(modeButton, side: b)
        layoutHint()
    }

    /// The Street View prompt: centred in the map clear of the buttons, a third of the way down.
    private func layoutHint() {
        guard !hint.isHidden else { return }
        let (b, inset, _) = metrics
        hint.font = UIFont.monospacedSystemFont(ofSize: max(10, b * 0.36), weight: .heavy)
        let left = safeAreaInsets.left + inset
        let right = bounds.width - safeAreaInsets.right - inset - b * 1.5 - 10
        let width = max(right - left, 120)
        let size = hint.sizeThatFits(CGSize(width: width, height: 200))
        let w = min(size.width, width), h = size.height
        hint.frame = CGRect(x: (left + (width - w) / 2).rounded(), y: (safeAreaInsets.top + (bounds.height - safeAreaInsets.top) * 0.3).rounded(),
                            width: w, height: h)
    }

    /// The world's name (VELORA, LONDON) in a pill top right of the full map, beside the expand button, with what's lit
    /// under it; below the safe area, so on a phone it clears the Dynamic Island. The card names both over the map, where
    /// they don't hide a third of it.
    private func layoutOverlay() {
        if let credit = data?.credit, isFullScreen, bounds.width > 1 {
            creditLabel.text = credit
            let size = creditLabel.sizeThatFits(CGSize(width: bounds.width - 24, height: 20))
            creditLabel.frame = CGRect(x: safeAreaInsets.left + 12, y: bounds.height - safeAreaInsets.bottom - 8 - size.height,
                                       width: size.width, height: size.height)
            creditLabel.isHidden = false
        } else {
            creditLabel.isHidden = true
        }
        guard isFullScreen, let data, let title = data.title, bounds.width > 1 else {
            titleLabel.isHidden = true
            subtitleLabel.isHidden = true
            return
        }
        let compact = bounds.width < 420
        let (b, inset, _) = metrics
        let top = safeAreaInsets.top + inset
        let rightEdge = bounds.width - safeAreaInsets.right - inset - (b * 1.5) / 2 - b / 2 - 8
        titleLabel.text = title
        titleLabel.font = UIFont.monospacedSystemFont(ofSize: compact ? 20 : 28, weight: .black)
        let size = titleLabel.sizeThatFits(CGSize(width: 600, height: 100))
        titleLabel.frame = CGRect(x: rightEdge - size.width, y: top, width: size.width, height: size.height)
        titleLabel.isHidden = false
        subtitleLabel.text = data.subtitle
        subtitleLabel.font = UIFont.monospacedSystemFont(ofSize: compact ? 9 : 11, weight: .heavy)
        let sub = subtitleLabel.sizeThatFits(CGSize(width: max(rightEdge - inset, 60), height: 40))
        let subWidth = min(sub.width, max(rightEdge - inset - safeAreaInsets.left, 60))
        subtitleLabel.frame = CGRect(x: rightEdge - subWidth, y: titleLabel.frame.maxY + 5, width: subWidth, height: sub.height)
        subtitleLabel.isHidden = data.subtitle == nil
    }
}

/// A map's scene handed back to the main thread once the GPU has it.
private struct SceneBox: @unchecked Sendable {
    let built: MapScene.Built
}

/// A label with room round its text, for the Street View prompt.
private final class PaddedLabel: UILabel {
    private let pad = UIEdgeInsets(top: 7, left: 12, bottom: 7, right: 12)

    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: pad)) }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let inner = super.sizeThatFits(CGSize(width: size.width - pad.left - pad.right, height: size.height - pad.top - pad.bottom))
        return CGSize(width: inner.width + pad.left + pad.right, height: inner.height + pad.top + pad.bottom)
    }
}

/// The course map filling the screen, presented from the map on the setup screen; its ✕ button dismisses it. It opens at
/// once on the card's flat map, and the whole 3D table (the relief, a real city's buildings and trees) is built for it
/// meanwhile and swapped in. Closing it lets all of that go, so the home screen is back to the card alone.
@MainActor
final class MapFullScreenController: UIViewController {
    private let map = MapView(frame: .zero)
    private let drawing = UIStackView()
    private let data: MapData
    private let world: WorldModel
    private let street: (settings: AppSettings, kit: Kit)?
    private let start: (yaw: Float, pitch: Float, zoom: Float, target: SIMD3<Float>)

    init(data: MapData, world: WorldModel, street: (settings: AppSettings, kit: Kit)?, yaw: Float, pitch: Float, zoom: Float, target: SIMD3<Float>) {
        self.data = data
        self.world = world
        self.street = street
        self.start = (yaw, pitch, zoom, target)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(hex: 0x0A0618)
        map.backgroundColor = UIColor(hex: 0x0A0618)
        // (Two samples on a Mac: a whole window at its pixels is four times a phone's, and they're too small to see more.)
        map.antialiasingMode = MapDebug.off.contains("msaa") ? .none : MacApp.isMac ? .multisampling2X : .multisampling4X
        map.isPlaying = true
        map.isFullScreen = true
        map.street = street
        map.lightens = true
        map.onClose = { [weak self] in self?.dismiss(animated: true) }
        map.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(map)
        NSLayoutConstraint.activate([
            map.leadingAnchor.constraint(equalTo: view.leadingAnchor), map.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            map.topAnchor.constraint(equalTo: view.topAnchor), map.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        map.show(data, world: world)
        map.adopt(yaw: start.yaw, pitch: start.pitch, zoom: start.zoom, target: start.target)
        guard data.card else { return }
        showDrawing()
        let world = self.world, card = data
        Task { @MainActor [weak self] in
            let full = await Self.fullData(world, card: card)
            guard let self, !self.closed else { return }
            self.map.show(full, world: world)
            self.drawing.isHidden = true
        }
    }

    /// Once it's closed (not merely covered by Street View) the map lets go of its scene and data straight away, rather
    /// than whenever the view itself is freed.
    private var closed = false
    var onClosed: (() -> Void)?

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // (Gone from the presentation another way too: dismissed from under it, with Street View on top.)
        guard isBeingDismissed || presentingViewController == nil, !closed else { return }
        closed = true
        onClosed?()
        map.release()
    }

    /// The whole 3D table being built: shared, so a map closed and opened again while it's still building waits for the
    /// same one rather than building a second beside it. Let go of as soon as it's done (a finished task keeps its result).
    private static var building: (key: String, task: Task<MapData, Never>)?

    /// `card`: the card's own data, whose drawn map (already on the GPU) the full map reuses.
    private static func fullData(_ world: WorldModel, card: MapData) async -> MapData {
        let task: Task<MapData, Never>
        if let b = building, b.key == world.key {
            task = b.task
        } else {
            task = Task.detached(priority: .userInitiated) { MapData.build(world, full: true, card: card) }
            building = (world.key, task)
        }
        let data = await task.value
        if building?.task == task { building = nil }
        return data
    }

    /// "Drawing the 3D map", at the foot of the screen while it's built.
    private func showDrawing() {
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.color = UIColor(hex: 0x22E4FF)
        spinner.startAnimating()
        let label = UILabel()
        label.text = tr("DRAWING THE 3D MAP", comment: "The map, while it's being built. Short, in capitals.")
        label.font = UIFont.monospacedSystemFont(ofSize: 11, weight: .bold)
        label.textColor = UIColor(hex: 0xC8C0E0)
        drawing.addArrangedSubview(spinner)
        drawing.addArrangedSubview(label)
        drawing.spacing = 8
        drawing.isLayoutMarginsRelativeArrangement = true
        drawing.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 7, leading: 12, bottom: 7, trailing: 14)
        drawing.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        drawing.layer.cornerRadius = 15
        drawing.isUserInteractionEnabled = false
        drawing.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(drawing)
        NSLayoutConstraint.activate([
            drawing.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            drawing.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
        ])
    }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
}
