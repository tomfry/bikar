import Observation
import SceneKit
import Metal
import SwiftUI
import Synchronization
import UIKit
import simd
import BikarCore
import BikarModelKit

public enum CameraMode: Int, CaseIterable, Sendable {
    case chase, front, side, above
    public var title: String {
        switch self {
        case .chase: tr("Chase", comment: "Ride screen camera: behind the rider. Short.")
        case .front: tr("Front", comment: "Ride screen camera: in front of the rider, looking back. Short.")
        case .side: tr("Side", comment: "Ride screen camera: beside the rider. Short.")
        case .above: tr("Above", comment: "Ride screen camera: high above the rider. Short.")
        }
    }
    public var symbol: String {
        switch self {
        case .chase: "video.fill"
        case .front: "person.fill.viewfinder"
        case .side: "rectangle.portrait.and.arrow.right"
        case .above: "arrow.down.to.line"
        }
    }
}

/// Road-relative camera boom. Filter the angle around the rider, never the
/// rider's world position. Filtering world coordinates cuts across switchbacks.
struct RideCameraRig {
    private var previous: SIMD3<Float>?
    private var mode: CameraMode?
    private var direction: SIMD3<Float>?
    private(set) var rise: Float = 0
    private(set) var lead: Float = 0
    /// Whether the chase view has been put in its place, so what it follows is eased from there.
    private var placed = false
    /// The speed the camera has caught up with, and how far back that leaves it (`drift`).
    private var followed: Float?
    private var drifted: Float = 0
    /// The road's slope under the rider (metres a metre, up positive), as the camera tilts with it.
    private var slope: Float?
    private var sideAngle: Float?
    private var framingAngle: Float?
    private var sideTime: Float = 0
    private var side: Float = 1
    private var across: Float?

    /// The camera's own place across the road: it follows the rider's gently, so a rider moving over moves in the picture
    /// a little instead of the whole world swinging. Never more than `slack` metres off them.
    mutating func lane(_ rider: Float, slack: Float, dt: Double) -> Float {
        let old = across ?? rider
        let next = (old + (rider - old) * Float(1 - exp(-dt / 1.1))).clamped(rider - slack, rider + slack)
        across = next
        return next
    }

    mutating func begin(_ mode: CameraMode, rider: SIMD3<Float>) -> Bool {
        let reset = self.mode != mode || (previous.map { simd_distance_squared($0, rider) > 144 } ?? true)
        if reset { self = RideCameraRig() }
        self.mode = mode
        previous = rider
        return reset
    }

    /// The road sample can coincide with the bike at a route endpoint or
    /// double back at a fork. Constrain it to the local tangent's hemisphere.
    static func bearing(_ chord: SIMD3<Float>, tangent: SIMD3<Float>, limit: Float) -> SIMD3<Float> {
        let flat = SIMD3<Float>(tangent.x, 0, tangent.z)
        let f = simd_length_squared(flat) > 0.0001 ? simd_normalize(flat) : SIMD3(0, 0, -1)
        let right = SIMD3(-f.z, 0, f.x)
        let along = simd_dot(chord, f)
        let angle = atan2(simd_dot(chord, right), max(0.1, along)).clamped(-limit, limit) * sstep(0, 1, along)
        return f * cos(angle) + right * sin(angle)
    }

    mutating func heading(_ target: SIMD3<Float>, dt: Double) -> SIMD3<Float> {
        let old = direction ?? target
        let right = SIMD3(-old.z, 0, old.x)
        let delta = atan2(simd_dot(target, right), simd_dot(target, old))
        let cap = Float(dt) * 3.2
        let step = (delta * Float(1 - exp(-dt * 12))).clamped(-cap, cap)
        let next = simd_normalize(old * cos(step) + right * sin(step))
        direction = next
        return next
    }

    /// The rider stays within a few degrees of the middle, side to side, even when the exit is across the hairpin. Up and
    /// down, the camera is tilted for the horizon (`RideFraming`), not at the rider. `halfTall` is the tangent of half the
    /// view's angle top to bottom. Heights are relative to the axle line. `held` (0…1): how far it keeps from turning towards
    /// the road ahead unless that's a real bend, as a ride starts. `back`: how much further behind you it is (`drift`).
    mutating func chase(rider: SIMD3<Float>, behind: SIMD3<Float>, ahead: SIMD3<Float>,
                        tangent: SIMD3<Float>, indoor: Float, held: Float = 0, back: Float = 0, halfTall: Float, dt: Double) -> (SIMD3<Float>, SIMD3<Float>) {
        let framing = RideFraming.chase(halfTall: halfTall)
        let length = framing.back - Self.indoorCloser * indoor
        let aim = Self.bearing(rider - behind, tangent: tangent, limit: 0.52)
        let f = heading(aim, dt: dt)
        let side = SIMD3(-f.z, 0, f.x)
        let exit = Self.bearing(ahead - rider, tangent: f, limit: 0.72)
        let grade = ((rider.y - behind.y) / length).clamped(-0.4, 0.4)
        let eased = slope.map { $0 + (grade - $0) * Float(1 - exp(-dt * 3)) } ?? grade
        slope = eased
        let k = Float(1 - exp(-dt * 7))
        let turn = simd_dot(exit, side), still = Self.stillTurn * held
        let turned = (abs(turn) > still ? turn - (turn > 0 ? still : -still) : 0) * 0.155
        lead = placed ? lead + (turned - lead) * k : turned
        placed = true
        rise += ((behind.y - rider.y).clamped(-0.65, 1.6) - rise) * Float(1 - exp(-dt * 4))   // (gentler: over a crest the view tips, never drops)
        let y = max(1.45, framing.height - 0.3 * indoor + (rise > 0 ? rise * 0.8 : rise))
        let reach = length + back
        let eye = rider - f * reach + SIMD3(0, y, 0)
        let tilt = framing.tilt(eye: y, length: reach, slope: eased, halfTall: halfTall)
        return (eye, rider + side * (lead * reach) + SIMD3(0, y - tilt * reach, 0))
    }

    /// How much further behind you the camera is (metres) while you speed up, or nearer while you slow: it follows your speed
    /// a moment late, as if on a soft spring that never bounces. A sprint leaves it some 20 cm back, of nearly 6 m.
    mutating func drift(speed: Double, on: Bool, dt: Double) -> Float {
        let v = Float(speed), known = followed ?? v
        followed = known + (v - known) * Float(1 - exp(-dt / 1.4))
        let target = on ? ((v - followed!) * 0.15).clamped(-0.3, 0.45) : 0
        drifted += (target - drifted) * Float(1 - exp(-dt / 0.6))
        return drifted
    }

    /// How far round the road ahead may go before the view turns towards it as a ride starts (the sine of the angle: 9°), and
    /// how long that lasts: all of it for the first seconds you're moving, gone by the last.
    static let stillTurn: Float = 0.16
    static let stillFor: ClosedRange<Float> = 4...8

    /// How much closer the chase camera comes indoors (metres).
    static let indoorCloser: Float = 1.25

    /// Keep the lens on the road side of banners and start gantries. Near
    /// the edge, trade lateral reach for a rear three-quarter view, preserving
    /// distance from the rider and avoiding a zoom as they drift across lanes.
    mutating func sideBoom(_ offset: SIMD3<Float>, right: SIMD3<Float>, lane: Float, reach: Float, dt: Double) -> SIMD3<Float> {
        let limit = RouteMap.halfWidth - 0.35
        let lower = asin(((-limit - lane) / reach).clamped(-1, 1))
        let upper = asin(((limit - lane) / reach).clamped(-1, 1))
        let target = asin(simd_dot(offset, right).clamped(-1, 1)).clamped(lower, upper)
        // A lane opening up mustn't snap the camera back to a profile.
        // Filter the angle, then enforce the hard limit if the road narrows.
        let old = framingAngle ?? target
        let cap = Float(dt) * 1.15
        let step = ((target - old) * Float(1 - exp(-dt * 4))).clamped(-cap, cap)
        let angle = (old + step).clamped(lower, upper)
        framingAngle = angle
        let forward = SIMD3(right.z, 0, -right.x)
        return (right * sin(angle) - forward * cos(angle)) * reach
    }

    /// Evaluate in the final camera pose, including manual orbit and zoom.
    /// No time lag here: even the first frame after a seek must clear the mesh.
    static func opponentOpacity(eye: SIMD3<Float>, focus: SIMD3<Float>?, bike: SIMD3<Float>,
                                orientation: @autoclosure () -> simd_quatf, distance: Float) -> Float {
        var opacity: Float = 1
        if distance < 3.5 {
            // Bike-local envelope includes the wheels, Neon tail and leaning
            // helmet. Leave room for the camera's 30 cm near plane as well.
            let local = orientation().inverse.act(eye - bike) - SIMD3<Float>(0, 0.9, 0)
            let outside = simd_max(abs(local) - SIMD3<Float>(0.57, 0.94, 1.2), .zero)
            opacity = sstep(0.42, 1, simd_length(outside))
        }
        // Leave a silhouette of a rider crossing the line of sight, so the
        // player can still judge the pack. Never fade riders past the target.
        guard opacity > 0, let focus else { return opacity }
        let ray = focus - eye
        let length = simd_length(ray)
        guard length > 0.01, distance < length + 2 else { return opacity }
        let direction = ray / length
        let depth = simd_dot(bike + SIMD3(0, 1.1, 0) - eye, direction)
        guard depth > 0, depth < length else { return opacity }
        let delta = eye + direction * depth - bike
        let miss = simd_length(delta - SIMD3(0, delta.y.clamped(0.35, 1.68), 0))
        let cover = (1 - sstep(0.32, 0.85, miss)) * sstep(0, 0.85, length - depth) * sstep(0, 1, depth)
        return min(opacity, 1 - 0.82 * cover)
    }

    /// Whether a rider the bottom of the picture cuts is drawn: not once their chest is out of it, where a helmet on its
    /// own would slide along its edge. One who's drawn (`shown`) stays so a little lower than one who isn't comes in, so
    /// a rider holding their place there doesn't come and go. `halfTall`: the tangent of half the view's height.
    static func framed(eye: SIMD3<Float>, forward: SIMD3<Float>, up: SIMD3<Float>, bike: SIMD3<Float>, halfTall: Float, shown: Bool) -> Bool {
        let chest = bike + SIMD3(0, 1.2, 0) - eye
        let depth = simd_dot(chest, forward)
        return depth > 0.01 && simd_dot(chest, up) / (depth * halfTall) > (shown ? -0.96 : -0.84)
    }

    /// Wait out momentary changes of slope, then orbit behind the bike
    /// to switch shoulders. Interpolating the sign alone crosses the rider.
    mutating func sideOffset(rightBank: Float, leftBank: Float, dt: Double) -> Float {
        let difference = rightBank - leftBank
        if sideAngle == nil { side = difference > 3 ? -1 : 1 }
        sideTime = difference * side > 3 ? sideTime + Float(dt) : 0
        if sideTime > 0.65 {
            side = -side
            sideTime = 0
        }
        let target = side * 1.49
        let old = sideAngle ?? target
        let step = Float(dt) * 2.85
        let angle = old + ((target - old) * Float(1 - exp(-dt * 6))).clamped(-step, step)
        sideAngle = angle
        return angle
    }
}

/// Whether the 3D world has finished building, and which camera you're using.
@MainActor @Observable
public final class SceneStatus {
    public init() {}

    public var ready = false
    public var stage = tr("Laying the road", comment: "Ride screen, while the world is built: a stage of building it. Short.")
    public var cameraMode: CameraMode = .chase
    /// Bumped to put the view back where it started.
    var recentre = 0
    /// Street View (from the setup screen's map): the camera at a rider's eye, the rider hidden, looking where
    /// you drag.
    public var streetView = false
    /// Bikar Maps' Street View: the camera put exactly where its editor says (flying, orbiting, riding along), every
    /// frame, in place of any of the ride's own; nil for the ride's cameras.
    @ObservationIgnored public var freeCamera: FreeCamera?
    /// Where the screen's panels are over the world (in the window), by name: no rider's name is drawn behind them.
    @ObservationIgnored private(set) var panels: [String: CGRect] = [:]

    /// A panel over the world has come or moved, or gone (nil, or nothing in it).
    public func cover(_ panel: String, _ frame: CGRect?) { panels[panel] = frame.flatMap { $0.isEmpty ? nil : $0 } }

    public func nextCamera() {
        cameraMode = CameraMode(rawValue: (cameraMode.rawValue + 1) % CameraMode.allCases.count) ?? .chase
        recentre += 1
    }
}

/// Where the camera is pointed by hand: an orbit round the rider, a tilt, and a zoom.
struct CameraControl: Sendable, Equatable {
    var mode: CameraMode = .chase
    var yaw: Float = 0
    var pitch: Float = 0
    var zoom: Float = 1
    /// Street View: the camera is your eyes, not a view of you.
    var street = false
    /// A camera placed by hand (Bikar Maps' Street View): it overrides every other.
    var free: FreeCamera? = nil
    /// Reduce Motion: the camera doesn't roll into bends or widen its view with speed.
    var calm = false
    /// The camera drifts back a little as you speed up, and closes in as you slow (Settings; never with Reduce Motion).
    var drifts = true
}

/// A camera placed by hand: where it is, the point it looks at, and its view top to bottom (degrees).
public struct FreeCamera: Sendable, Equatable {
    public init(eye: SIMD3<Float>, look: SIMD3<Float>, fov: Float = 60) {
        self.eye = eye
        self.look = look
        self.fov = fov
    }

    public var eye: SIMD3<Float>
    public var look: SIMD3<Float>
    public var fov: Float = 60
}

/// Everything the render thread needs, copied from the engine on the main thread.
struct FrameState: Sendable {
    var course: Course
    var you: RiderFrame
    var bots: [RiderFrame]
    var tickUptime: Double
    var running: Bool
    var heldAt: Double?
    var lamps: [SIMD4<Float>]
    var lampsVersion: Int
    /// The lights near enough to streak the road, and how lit they are.
    var smears: [NightSmear] = []
    var smearLevel: Float = 0
    /// Each rider's own colour, you first: what a neon bike's tail throws on the road.
    var tails: [SIMD3<Float>] = []
    var camera: CameraControl
    /// A workout's gantry where its next stage begins, if one is up (`WorkoutGantryRig`).
    var gantry: SceneGantry? = nil
}

/// The 3D ride: you and the opponents on the course's roads, through its biomes, in its sky.
public struct RideSceneView: UIViewRepresentable {
    let feed: any SceneFeed
    let world: WorldModel
    let status: SceneStatus
    /// Takes the ride's screenshots (the app's `RideShots`); nil when it's not a ride (the street view).
    var shots: (any SceneShots)?
    /// Keeps the world across layout changes (`SceneHost`). Without one, the world is this view's alone.
    var host: SceneHost?

    public init(feed: any SceneFeed, world: WorldModel, status: SceneStatus, shots: (any SceneShots)? = nil, host: SceneHost? = nil) {
        self.feed = feed
        self.world = world
        self.status = status
        self.shots = shots
        self.host = host
    }

    public func makeCoordinator() -> RideScene {
        if let kept = host?.scene { return kept }
        let scene = RideScene(feed: feed, world: world, status: status, shots: shots)
        host?.scene = scene
        return scene
    }

    public func makeUIView(context: Context) -> SceneContainer {
        let box = SceneContainer(hosted: host != nil)
        if let kept = host?.view {
            box.hold(kept)
        } else {
            let view = context.coordinator.makeView()
            host?.view = view
            box.hold(view)
        }
        return box
    }

    public func updateUIView(_ uiView: SceneContainer, context: Context) {}

    public static func dismantleUIView(_ uiView: SceneContainer, coordinator: RideScene) {
        // A hosted world outlives this view: the next layout takes it up, and the host stops it when the ride closes.
        if !uiView.hosted { coordinator.stop() }
    }
}

/// One ride's 3D world, kept while the ride screen changes layout. The ride screens lay the world out differently in
/// portrait and landscape, and SwiftUI makes a new scene view for each layout. Without a host, turning the iPad round
/// would build the whole world again: the loading screen, a second world in memory beside the first, and the first torn
/// down while its terrain and roadside are still streaming in.
@MainActor public final class SceneHost {
    public init() {}

    fileprivate var scene: RideScene?
    fileprivate var view: SCNView?

    /// The ride screen has closed: stop the world and let it go.
    public func stop() {
        scene?.stop()
        scene = nil
        view = nil
    }
}

/// Holds the scene's SCNView and keeps it filling the space SwiftUI gives it. When the layout changes, the next
/// container takes the same view.
public final class SceneContainer: UIView {
    let hosted: Bool

    init(hosted: Bool) {
        self.hosted = hosted
        super.init(frame: .zero)
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { nil }

    func hold(_ view: UIView) {
        view.frame = bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(view)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        for v in subviews { v.frame = bounds }
    }
}

// MARK: - Render resolution

/// An SCNView that renders to a pixel budget rather than always at the screen's scale. A 13-inch iPad has
/// four times the pixels of the iPhone's ride view; filling them all with the bloom and grain passes would
/// cost frames, and the retro look doesn't need them. `quality` lets the frame-rate watchdog go lower still.
///
/// Below the screen's scale the picture is brought up to the screen's resolution with MetalFX where the GPU can
/// (`upscaler`), rather than stretched by Core Animation. Then this view draws nothing itself: its scene, delegate and
/// camera are the upscaler's renderer's, and it keeps its gestures, its overlays (the name tags, the frame rate) and
/// what others ask of the 3D view, answered from the upscaler: where a point lands on screen and the ray through one
/// (`projectPoint`, `unprojectPoint`), what's in view, uploading objects before they're shown, a snapshot, SceneKit's
/// counters, the anti-aliasing and the frame rate.
final class BudgetedSCNView: SCNView {
    var pixelBudget: CGFloat = 1_600_000
    var maxScale: CGFloat = 2
    var quality: CGFloat = 1 {
        didSet { if quality != oldValue { applyScale(); setNeedsLayout() } }
    }
    /// Draws the scene in this view's place, brought up to the screen's resolution (`SceneUpscaler`); nil while
    /// SceneKit draws it here.
    private(set) var upscaler: SceneUpscaler?
    /// SceneKit draws P3's numbers here (`tag`); it says its snapshots are sRGB.
    var inP3 = false

    /// The render scale (points to pixels) for a view of this many square points on a screen of this scale: as many
    /// pixels as the budget allows, never more than `maxScale` or the screen's own, times `quality`, and never under 0.6.
    static func scale(points: CGFloat, screen: CGFloat, maxScale: CGFloat, budget: CGFloat, quality: CGFloat = 1) -> CGFloat {
        max(min(screen, maxScale, (budget / points).squareRoot()) * quality, 0.6)
    }

    /// Hands the drawing to `u`, before the view is given its scene: from here its picture is under the overlays.
    func upscale(with u: SceneUpscaler) {
        upscaler = u
        isPlaying = false
        rendersContinuously = false
        u.display.frame = bounds
        u.display.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        insertSubview(u.display, at: 0)
        u.setShown(window != nil)
        // SceneKit's counters (`-bikar-stats`, the Mac's menu) on the picture that's shown.
        statistics = observe(\.showsStatistics, options: [.initial, .new]) { [weak u] _, change in
            u?.renderer.showsStatistics = change.newValue ?? false
        }
    }
    private var statistics: NSKeyValueObservation?

    override func layoutSubviews() {
        applyScale()
        super.layoutSubviews()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        upscaler?.setShown(window != nil)
        applyScale()
    }

    private func applyScale() {
        let points = bounds.width * bounds.height
        guard points > 1 else { return }
        let screen = window?.screen.scale ?? traitCollection.displayScale
        let scale = Self.scale(points: points, screen: screen, maxScale: maxScale, budget: pixelBudget, quality: quality)
        if abs(contentScaleFactor - scale) > 0.02 { contentScaleFactor = scale }
        upscaler?.resize(points: bounds.size, scale: contentScaleFactor, screen: screen)
    }

    // MARK: Drawn by the upscaler

    // SceneKit reads this view's own properties (`isPlaying`, `scene`, …) on its render queue, so they aren't
    // overridden: the scene, the frame rate and the anti-aliasing go to whichever draws it, here.

    /// The scene to draw, the delegate that moves it each frame and the camera it's seen from, drawn by SceneKit here
    /// (every frame) or by the upscaler. Under the upscaler this view keeps only the camera, for what's asked of it.
    func show(_ scene: SCNScene, delegate: any SCNSceneRendererDelegate, camera: SCNNode) {
        if let upscaler {
            upscaler.renderer.scene = scene
            upscaler.renderer.delegate = delegate
            upscaler.renderer.pointOfView = camera
            pointOfView = camera
        } else {
            self.scene = scene
            self.delegate = delegate
            pointOfView = camera
            rendersContinuously = true
            isPlaying = true
        }
    }

    /// The anti-aliasing the scene is drawn with, wherever it's drawn.
    var drawnAntialiasing: SCNAntialiasingMode {
        get {
            guard let upscaler else { return antialiasingMode }
            return switch upscaler.samples {
            case 4...: .multisampling4X
            case 2...: .multisampling2X
            default: .none
            }
        }
        set {
            guard let upscaler else { antialiasingMode = newValue; return }
            upscaler.setSamples(newValue == .multisampling4X ? 4 : newValue == .multisampling2X ? 2 : 1)
        }
    }

    /// Whether the picture's edges are smoothed once it's drawn (`EdgeSmoothing`), wherever it's drawn.
    var smoothsEdges: Bool {
        get { upscaler?.edges ?? (technique != nil) }
        set {
            guard newValue != smoothsEdges else { return }
            if let upscaler { upscaler.setEdges(newValue) } else { technique = newValue ? device.flatMap(EdgeSmoothing.technique) : nil }
        }
    }

    /// The frame rate the scene is drawn at, wherever it's drawn.
    var drawnFramesPerSecond: Int {
        get { upscaler?.framesPerSecond ?? preferredFramesPerSecond }
        set { if let upscaler { upscaler.setFramesPerSecond(newValue) } else { preferredFramesPerSecond = newValue } }
    }

    /// The picture as it's on screen: the upscaled one, at the screen's resolution.
    override func snapshot() -> UIImage {
        guard let upscaler else { return inP3 ? super.snapshot().readAsP3 : super.snapshot() }
        return upscaler.snapshot() ?? UIImage()
    }

    override func projectPoint(_ point: SCNVector3) -> SCNVector3 {
        guard upscaler != nil, let pov = pointOfView else { return super.projectPoint(point) }
        return SCNVector3(Self.project(SIMD3(point), pov: pov, size: bounds.size))
    }

    override func unprojectPoint(_ point: SCNVector3) -> SCNVector3 {
        guard upscaler != nil, let pov = pointOfView else { return super.unprojectPoint(point) }
        return SCNVector3(Self.unproject(SIMD3(point), pov: pov, size: bounds.size))
    }

    /// The nodes under a point: those the ray through it meets, nearest first.
    override func hitTest(_ point: CGPoint, options: [SCNHitTestOption: Any]? = nil) -> [SCNHitTestResult] {
        guard let upscaler, let root = upscaler.renderer.scene?.rootNode else { return super.hitTest(point, options: options) }
        let near = unprojectPoint(SCNVector3(Float(point.x), Float(point.y), 0))
        let far = unprojectPoint(SCNVector3(Float(point.x), Float(point.y), 1))
        let o = options.map { Dictionary(uniqueKeysWithValues: $0.map { ($0.key.rawValue, $0.value) }) }
        return root.hitTestWithSegment(from: near, to: far, options: o)
    }

    override func isNode(_ node: SCNNode, insideFrustumOf pointOfView: SCNNode) -> Bool {
        upscaler?.renderer.isNode(node, insideFrustumOf: pointOfView) ?? super.isNode(node, insideFrustumOf: pointOfView)
    }

    override func nodesInsideFrustum(of pointOfView: SCNNode) -> [SCNNode] {
        upscaler?.renderer.nodesInsideFrustum(of: pointOfView) ?? super.nodesInsideFrustum(of: pointOfView)
    }

    /// Uploads to the renderer that draws them.
    override func prepare(_ object: Any, shouldAbortBlock block: (() -> Bool)?) -> Bool {
        upscaler?.renderer.prepare(object, shouldAbortBlock: block) ?? super.prepare(object, shouldAbortBlock: block)
    }

    override func prepare(_ objects: [Any], completionHandler: ((Bool) -> Void)? = nil) {
        if let upscaler { upscaler.renderer.prepare(objects, completionHandler: completionHandler) } else {
            super.prepare(objects, completionHandler: completionHandler)
        }
    }

    // MARK: Projection

    /// Where a point of the world lands in a view of this size seen from `pov`, as SCNView's `projectPoint` gives it:
    /// x and y in the view's points from its top left, and z its depth, 0 at the near plane and 1 at the far one.
    static func project(_ p: SIMD3<Float>, pov: SCNNode, size: CGSize) -> SIMD3<Float> {
        guard let m = matrices(pov, size) else { return .zero }
        let c = m.projection * m.view * SIMD4(p, 1)
        let n = SIMD3(c.x, c.y, c.z) / c.w
        return SIMD3((n.x + 1) / 2 * Float(size.width), (1 - n.y) / 2 * Float(size.height), (n.z - m.depth.near) / (m.depth.far - m.depth.near))
    }

    /// The point of the world at a view point and depth (`project`'s inverse).
    static func unproject(_ q: SIMD3<Float>, pov: SCNNode, size: CGSize) -> SIMD3<Float> {
        guard let m = matrices(pov, size), size.width > 0, size.height > 0 else { return .zero }
        let n = SIMD4(q.x / Float(size.width) * 2 - 1, 1 - q.y / Float(size.height) * 2, m.depth.near + q.z * (m.depth.far - m.depth.near), 1)
        let w = (m.projection * m.view).inverse * n
        return SIMD3(w.x, w.y, w.z) / w.w
    }

    /// The camera's view and projection as it's drawn now (its presentation), and the depth its projection gives the
    /// near and far planes (whichever of the conventions SceneKit's matrix follows).
    private static func matrices(_ pov: SCNNode, _ size: CGSize) -> (view: simd_float4x4, projection: simd_float4x4, depth: (near: Float, far: Float))? {
        let shown = pov.presentation
        guard let camera = shown.camera ?? pov.camera, size.width > 0, size.height > 0 else { return nil }
        let projection = simd_float4x4(camera.projectionTransform(withViewportSize: size))
        func depth(_ d: Double) -> Float {
            let c = projection * SIMD4(0, 0, -Float(d), 1)
            return c.z / c.w
        }
        return (shown.simdWorldTransform.inverse, projection, (depth(camera.zNear), depth(camera.zFar)))
    }
}

// MARK: - Lights for the riders

/// The SceneKit lights, which light only the riders (the world lights itself in its shaders), kept in step
/// with the sky. Built on the main thread; `apply` runs on the render thread as the day moves on.
public final class RiderLights: @unchecked Sendable {
    let ambient = SCNNode()
    let sun = SCNNode()
    let rim = SCNNode()
    let fill = SCNNode()
    /// Your headlamp's beam; always there when the day changes, otherwise only on a dark ride.
    private(set) var head: SCNNode?
    /// With the sun's shadows: an invisible lit box round the camera (`shadowReach`), carried by the camera node.
    private(set) var reach: SCNNode?
    private let cycling: Bool
    /// The sun's shadows as they're drawn now: the level's own, or less while Automatic is saving frames (`setShadows`).
    @MainActor private(set) var shadows: GraphicsProfile.Shadows?

    @MainActor init(_ a: Atmosphere, cycling: Bool, shadows: GraphicsProfile.Shadows? = nil) {
        self.cycling = cycling
        self.shadows = shadows
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 900
        sun.light = SCNLight()
        sun.light?.type = .directional
        if let shadows, let l = sun.light {
            // The sun's shadows near the camera: riders, roadside trees, buildings, thrown on the road and the
            // ground. Laid over the finished picture from its depth (deferred), so the world's own shaders, which
            // don't use SceneKit's lights, are shadowed too.
            reach = Self.shadowReach(max(shadows.distance, Self.shadowDistance))
            l.shadowMode = .deferred
            l.automaticallyAdjustsShadowProjection = true
            // (Where the near map hands over to the far one SceneKit leaves a hairline of light on a shaded wall. Far
            // down the street it hardly shows; at 0.3 it stands beside the rider.)
            l.shadowCascadeSplittingFactor = 0.6
            l.shadowRadius = CGFloat(Self.look.soft)
            l.shadowBias = 2
            Self.fit(l, shadows)
        }
        rim.light = SCNLight()
        rim.light?.type = .directional
        rim.light?.intensity = 380
        fill.light = SCNLight()
        fill.light?.type = .omni
        fill.light?.color = UIColor(hex: 0xFFF1E6)
        fill.light?.attenuationStartDistance = 3
        fill.light?.attenuationEndDistance = 30
        fill.simdPosition = SIMD3(0.8, 0.6, 0)
        if cycling || a.headlight > 0.3 {
            let spot = SCNNode()
            spot.light = SCNLight()
            spot.light?.type = .spot
            spot.light?.color = UIColor(red: 1, green: 0.96, blue: 0.88, alpha: 1)
            spot.light?.spotInnerAngle = 18
            spot.light?.spotOuterAngle = 46
            spot.light?.attenuationStartDistance = 4
            spot.light?.attenuationEndDistance = 70
            spot.simdPosition = SIMD3(0, 1.1, -0.6)
            spot.simdLook(at: SIMD3(0, 0.4, -12), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
            head = spot
        }
        apply(a)
    }

    /// How far from the camera the sun's shadows reach in full (metres); `GraphicsProfile.Shadows.distance` for a level's.
    public static let shadowDistance = GraphicsProfile.Shadows.full.distance

    @MainActor private static func fit(_ l: SCNLight, _ s: GraphicsProfile.Shadows) {
        l.castsShadow = true
        l.shadowMapSize = CGSize(width: s.mapSize, height: s.mapSize)
        l.maximumShadowDistance = CGFloat(s.distance)
        l.shadowCascadeCount = s.cascades
        l.shadowSampleCount = s.samples
    }

    /// Changes the sun's shadows mid-ride (Automatic, `FrameGovernor`): lighter, off (nil), or back. Only on a ride
    /// that began with them, whose lights and box (`shadowReach`) are there. The riders' ground shadows follow from
    /// `shadows` at `RideScene.skyMoved`, which whoever calls this calls next.
    @MainActor func setShadows(_ s: GraphicsProfile.Shadows?) {
        guard reach != nil, s != shadows, let l = sun.light else { return }
        shadows = s
        if let s { Self.fit(l, s) } else { l.castsShadow = false }
    }
    /// How the shade is drawn (Base/theme.json's `shading.shade`).
    static let look = MapTheme.bundledBase?.shading.shade ?? .init()
    /// How dark the sun's shadows are under a high clear sun (the shadow colour's alpha: the share of the light taken).
    static let shadowStrength = Float(look.strength)

    /// How much of `shadowStrength` the sun's shadows have under this sky (0–1): all of it under a high clear sun; as
    /// the sun sinks, what a shadow can take, the sun's own share of the light on level ground, so a golden evening's
    /// long shadows lie across the road (by the sun's height alone there'd be none by sunset); little on a grey day,
    /// none at night or indoors.
    static func sunShadow(_ a: Atmosphere) -> Float {
        func light(_ c: SIMD3<Float>) -> Float { simd_dot(c, SIMD3(0.2126, 0.7152, 0.0722)) }
        // (A low sun's counts for more than it gives the level: a sunset is its long shadows, across a road it hardly lights.)
        let up = max(a.lightDir.y, 0), high = up + 0.38 * Float(smooth01(Double(up) / 0.1))
        let sun = light(a.sunColor) * high, sky = light(a.ambSky)
        guard sun > 0 else { return 0 }
        // (`shadowStrength` is about the high sun's share.)
        let share = min(sun / (sun + sky) / 0.7, 1)
        // A sunset's sky counts as over half night, for its lamps: its sun is up all the same.
        let dark = Float(smooth01(Double((a.night - 0.56) / 0.3)))
        return share * (1 - dark) * (1 - 0.8 * min(a.wet, 1)) * (1 - 0.85 * mist(a))
    }

    /// How much of the light a face turned from the sun is given back (`WorldMaterials.shade`) under this sky, against a
    /// high clear sun's: what the shadow laid over it takes, which is less than in step with the shadow's strength.
    static func shadeBack(_ a: Atmosphere) -> Float {
        func back(_ k: Float) -> Float { 1 / (1 - shadowStrength * k) - 1 }
        return back(sunShadow(a)) / back(1)
    }

    /// How low the sun is, for its shadows' depth and colour (0–1): all of it at sunset, none from 30 degrees up.
    private static func lowSun(_ a: Atmosphere) -> Float { Float(1 - smooth01((Double(a.lightDir.y) - 0.2) / 0.3)) }

    /// How far it's a high clear sun's light (0–1): none at night, in the wet or at sunset.
    static func highSun(_ a: Atmosphere) -> Float { sunShadow(a) * (1 - lowSun(a)) }

    /// How dark the sun's shadows are laid under this sky.
    static func shadowAlpha(_ a: Atmosphere) -> Float {
        let low = Float(look.lowStrength ?? look.strength)
        return (shadowStrength + (low - shadowStrength) * lowSun(a)) * sunShadow(a)
    }

    /// The colour the sun's shadows are laid in: the haze between you and what's near (the middle distance's greyed the
    /// shade under your own wheels), which a shadow takes nothing from, and some of the sky that lights it
    /// (`Shade.sky`), blue on a clear day. Black, they'd dull the air with the ground.
    static func shadowTint(_ a: Atmosphere) -> SIMD3<Float> {
        let low = lowSun(a), sky = Float(look.sky)
        return (a.fogColor ?? a.horizon) * (1 - exp(-a.fogDensity * 15)) + a.ambSky * (sky + (Float(look.lowSky ?? look.sky) - sky) * low)
    }

    /// How misty the air is (0–1): 1 in a sunrise's ground mist, 0 in any ordinary haze. In a mist the light comes from
    /// everywhere, so the sun's shadows and the shade at the plants' feet all but go.
    static func mist(_ a: Atmosphere) -> Float {
        min(max((a.fogDensity - 0.0012) / 0.003, 0), 1)
    }

    /// What lets the world throw sun shadows at all. SceneKit fits the sun's shadow map
    /// (`automaticallyAdjustsShadowProjection`) round only what its lights light, and the world's materials light
    /// themselves (`.constant`): on its own it would fit the riders alone, and no building, tree or wall near the road
    /// would throw a shadow (SunShadowTests). This box round the camera is lit (`.lambert`) but draws nothing (no
    /// colour, no depth, its faces turned away from the camera inside it) and throws no shadow, so the map is fitted to
    /// the camera's view out to `maximumShadowDistance` instead. A cube, so it covers that whichever way the camera
    /// turns. It's technique, not look, so it stays in the engine: it's one of this file's ten shapes in
    /// `look-allowance.json` (EngineHasNoLookTests).
    @MainActor static func shadowReach(_ distance: Float) -> SCNNode {
        let side = CGFloat(distance * 3)
        let box = SCNBox(width: side, height: side, length: side, chamferRadius: 0)
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.colorBufferWriteMask = []
        m.writesToDepthBuffer = false
        m.readsFromDepthBuffer = false
        box.materials = [m]
        let n = SCNNode(geometry: box)
        n.name = "#shadow-reach"
        n.castsShadow = false
        return n
    }

    func apply(_ a: Atmosphere) {
        // As the world's shaders have it (`WorldShaders.lighting`), so a rider stands in the same light as the road: the sun's
        // own strength, and what's all round (the sky's and the ground's, half each as an upright face has them).
        let look = RiderFinish.look
        func light(_ l: SCNLight?, _ c: SIMD3<Float>, _ k: Double) {
            let most = max(c.max(), 0.001)
            l?.color = RideScene.color(c / most)
            l?.intensity = CGFloat(1000 * Double(most) * k)
        }
        // (The light all round, no brighter or darker, with some of the sun's hue: `RiderShading.even`.)
        func evened(_ c: SIMD3<Float>) -> SIMD3<Float> {
            func bright(_ c: SIMD3<Float>) -> Float { simd_dot(c, SIMD3(0.2126, 0.7152, 0.0722)) }
            let sun = bright(a.sunColor)
            return sun > 1e-3 ? simd_mix(c, a.sunColor * (bright(c) / sun), SIMD3(repeating: Float(look.even))) : c
        }
        light(ambient.light, evened((a.ambSky + a.ambGround) / 2), look.ambient)
        light(sun.light, a.sunColor, 1)
        sun.simdLook(at: -a.lightDir, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        if reach != nil {
            sun.light?.shadowColor = RideScene.color(Self.shadowTint(a)).withAlphaComponent(CGFloat(Self.shadowAlpha(a)))
        }
        // The sky on the side away from the sun: the shade has a shape and the sky's colour.
        light(rim.light, evened(a.ambSky), look.back)
        rim.simdLook(at: SIMD3(a.sunDir.x, -0.3, a.sunDir.z), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        // (After dark it's stronger and falls away sooner: the rider you follow, in nobody's headlight, reads as well
        // as those ahead in theirs, and those get no more. A sunset counts as half night, and gets none of it.)
        let dark = smooth01((Double(a.night) - 0.56) / 0.3)
        fill.light?.intensity = CGFloat(1000 * (look.lamp + (look.lampNight - look.lamp) * Double(a.night) + look.lampOwn * dark))
        fill.light?.attenuationEndDistance = 30 + (CGFloat(look.lampReach) - 30) * dark
        if let head {
            // Fixed: on at full strength. Changing: fades in at dusk and out at dawn.
            let k: Float = cycling ? Float(smooth01(Double(a.headlight - 0.1) / 0.3)) : 1
            // Faded by intensity, never hidden: hiding a light changes every rider material's light set, which
            // recompiles their shaders mid-ride.
            head.light?.intensity = CGFloat(1800 * a.headlight * k)
        }
    }
}

// MARK: - Main thread: building, streaming, input

/// Builds the scene and keeps it fed from the main thread: terrain streaming, lamp picking, jerseys,
/// gestures, and a snapshot of the engine for the render thread every frame.
@MainActor
public final class RideScene: NSObject {
    private let feed: any SceneFeed
    private let world: WorldModel
    private let status: SceneStatus
    private let scene = SCNScene()
    private let mats: WorldMaterials
    /// The graphics level's numbers for this ride (see GraphicsProfile).
    private let gfx: GraphicsProfile
    /// A real city's chunks, full near the camera and lighter beyond.
    private var cityLOD: CityLOD?
    /// The lakes, hidden past the end of a closing fog.
    private var farPlaces: FarPlaces?
    /// The map's video boards, showing its pictures and your ride (`VideoBoards`).
    private var screens: VideoBoards?
    private let terrain: TerrainStreamer
    private let renderer: SceneRenderer
    private var link: CADisplayLink?
    private weak var view: SCNView?
    private var dressing: DressingStreamer?
    private lazy var crowd = CrowdLevels(gfx.crowdReach, mats)
    private lazy var furniture = FurnitureLevels(gfx.furnitureReach, world: world, mats: mats)
    private var lamps: [SIMD4<Float>] = []
    private var lampsVersion = 0
    private var smears: (near: [NightSmear], level: Float) = ([], 0)
    private var lastLampPick: Double = 0
    private var lastJersey: Double = 0
    private var control = CameraControl()
    private var lastRecentre = 0
    private var pendingWarmup: [SCNNode] = []
    /// Building the world around the start (`prepare`): cancelled by `stop`, so a ride closed while it loads stops
    /// building, and lets the world go.
    private var preparing: Task<Void, Never>?
    private var bannerMaterials: [String: SCNMaterial] = [:]
    /// The roadside's lamp light pools and halos, shown only at night.
    private let lampGlow = NSHashTable<SCNNode>.weakObjects()
    private var lampGlowOn = false
    /// The day as you ride; nil when the time of day stays as chosen.
    private let cycle: DayCycle?
    /// The sky now (the chosen one, when it doesn't change).
    private var sky: Atmosphere
    private var lastSkyTick: Double = 0
    private var lastSkySlow: Double = 0
    private var dayMinute: Double?
    /// Sun direction and night last given to the riders' shadows, and how much of the sun's own shadow stands in for
    /// theirs (`RiderLights.sunShadow`, 0 without the sun's shadows).
    private var riderSun = SIMD4<Float>(0, -2, 0, -1)
    private var riderSunShadow: Float = 0
    private var riderShadowReach = RiderLights.shadowDistance
    private var contactShade: Float = -1
    private var grade = PostGrade()
    /// What the picture's numbers are: P3's, on a screen that shows it (`WideColour`).
    private var numbers = WideColour.Numbers.srgb
    /// Makes the finish's table for the camera; none on Basic, whose shaders draw it.
    private lazy var gradeTable: GradeTable? = gfx.hdr ? GradeTable() : nil
    /// The riders' bike lights and light pools, switched on at dusk and off at dawn.
    private var riderLamps: [(node: SCNNode, pool: Bool)] = []
    /// The theme's zones on this route (theme.json's `zones`: `ThemeZones`), and how much of each the watched rider is
    /// in: the sky, light and fog follow them.
    private let zones: ThemeZones?
    private var zoneWeights: [Double] = []
    private var zoneSlowDue = false
    private var lastZoneSlow: Double = 0
    /// The music's mood last told to the ride (nil: not yet).
    private var zoneMusic: MapTheme.Music??
    /// The sky before the zones: the time of day's (the chosen one, when it doesn't change).
    private var baseSky: Atmosphere
    /// Mars's sky, on a ride that crosses it (`CountrySky`), how much of it the watched rider is under, and the rest of the
    /// ride's sky under it.
    private let countrySky: CountrySky?
    private var marsShare: Float = 0
    private var homeSky: Atmosphere
    private var marsSlowDue = false
    private var lastMarsSlow: Double = 0
    /// Where the map's placed copies light the road from (their `lamplight`), once they're built.
    private var mapLamps: [SIMD3<Float>] = []
    private var mapSmears: [NightSmear] = []

    private static let youLane: Float = -1.0

    private let shots: (any SceneShots)?

    public init(feed: any SceneFeed, world: WorldModel, status: SceneStatus, shots: (any SceneShots)? = nil) {
        self.feed = feed
        self.world = world
        self.status = status
        self.shots = shots
        let clock = feed.dayClock
        let cycle = clock.map { DayCycle(world: world, shared: $0.shared) }
        self.cycle = cycle
        let home = clock.flatMap { c in cycle?.atmosphere(at: c.minute) } ?? world.atmosphere
        homeSky = home
        let countrySky = CountrySky(world, clock: clock)
        self.countrySky = countrySky
        if let countrySky {
            let f = feed.sceneFrames(), p = Self.place(world, f.you, f.course)
            marsShare = countrySky.share(line: p.0, s: p.1)
        }
        let base = countrySky?.over(home, minute: clock?.minute, share: marsShare) ?? home
        baseSky = base
        // The theme's zones where the ride starts.
        let zones = world.zones
        self.zones = zones
        var a = base
        if let zones {
            let f = feed.sceneFrames()
            zoneWeights = zones.weights(at: Self.lapS(world, f.you, f.course))
            a = zones.atmosphere(base, zoneWeights)
        }
        self.sky = a
        dayMinute = clock?.minute
        let gfx = GraphicsProfile.current(feed.settings)
        // Ultra draws each model's most detailed version where it has one (`.hi.obj`).
        ModelLibrary.prefersHi = gfx.ultra
        RoadsideScenes.level = gfx.quality
        RiderModel.showsCloth = gfx.full
        RiderModel.yoursInFull = gfx.full
        self.gfx = gfx
        mats = WorldMaterials(a, fogBase: world.route.minHeight, grid: world.plan.biomes == [.grid],
                              fogEnd: gfx.hazeEnd, cloudShadows: gfx.cloudShadows, fine: gfx.full && !GraphicsProfile.off("fine"), sunReach: gfx.sunShadows?.distance ?? 0,
                              walls: world.city == nil ? 0 : Float(RiderLights.look.walls))
        // Models' projected textures draw their bumps on Spectacular and Ultra (ModelTextureShader).
        mats.modelNormals = gfx.full
        // Bark, rocks and the crowd's clothes laid in the world's metres (WorldSurfaces), their bumps on Spectacular and
        // Ultra. `-bikar-off surfaces` leaves them off, to measure what they cost.
        if !GraphicsProfile.off("surfaces") {
            WorldSurfaces.install(mats, library: MapPlacements.library(world.design), normals: gfx.full)
        }
        let lights = RiderLights(a, cycling: cycle != nil || zones != nil || countrySky != nil, shadows: gfx.sunShadows)
        let sky = SkyRig(scene: scene, materials: mats, waterLevel: world.waterLevel, seaReach: SkyRig.seaReach(world, gfx), particles: gfx.particles)
        terrain = TerrainStreamer(world: world, materials: mats, graphics: gfx)
        RiderFinish.shown = gfx.quality == .spectacular || gfx.quality == .ultra
        RiderNode.levelsAll = gfx.quality != .smooth
        let you = RiderNode(look: RiderNode.Look(feed.youLook), label: nil)
        you.addTyreContact()
        var opponents: [RiderNode] = []
        for spec in feed.sceneRiders {
            let node = RiderNode(look: RiderNode.Look(spec.look), label: spec.tag.map(RetroTextures.label))
            if gfx.sunShadows != nil { node.addTyreContact(always: false) }
            node.detailRanges = gfx.riderRanges
            node.fallOutOfStep()
            opponents.append(node)
        }
        // Each world's look past the warp gates (WarpGates), ready on every rider before the fog goes on.
        let realms = WarpGates.of(world).realms
        if realms != [.home] { for r in [you] + opponents { r.dress(for: realms) } }
        let cameraNode = SCNNode()
        renderer = SceneRenderer(world: world, mats: mats, sky: sky, lights: lights, cameraNode: cameraNode, you: you, opponents: opponents,
                                 youLane: Self.youLane,
                                 initial: Self.snapshot(feed, lamps: [], version: 0, control: CameraControl()))
        super.init()
        renderer.coverReach = gfx.coverReach
        Forests.setCoverReach(gfx.coverReach)
        buildScene(you: you, opponents: opponents, cameraNode: cameraNode, lights: lights)
        preparing = Task { [weak self] in await self?.prepare() }
    }

    nonisolated static func color(_ v: SIMD3<Float>, _ k: Float = 1) -> UIColor {
        func g(_ x: Float) -> CGFloat { CGFloat(pow(max(x * k, 0), 1 / 2.2)) }
        return UIColor(red: g(v.x), green: g(v.y), blue: g(v.z), alpha: 1)
    }

    private func buildScene(you: RiderNode, opponents: [RiderNode], cameraNode: SCNNode, lights: RiderLights) {
        let a = sky
        scene.background.contents = Self.color(a.horizon)
        terrain.root.name = "#terrain"
        scene.rootNode.addChildNode(terrain.root)

        // SceneKit lights only light the riders; the world lights itself in its shaders.
        for l in [lights.ambient, lights.sun, lights.rim] { scene.rootNode.addChildNode(l) }

        scene.rootNode.addChildNode(you.root)
        renderer.trail.node.castsShadow = false
        renderer.trail.node.enumerateHierarchy { n, _ in n.castsShadow = false }
        scene.rootNode.addChildNode(renderer.trail.node)
        addRiderLights(you, pool: false)
        let sunShadow = gfx.shadows ? RiderLights.sunShadow(a) : 0
        let shadowReach = gfx.sunShadows?.distance ?? RiderLights.shadowDistance
        you.setSun(a.lightDir, night: a.night, sunShadow: sunShadow, reach: shadowReach)
        you.eachLitMaterial { mats.fog($0); RiderFinish.ink($0) }
        if let head = lights.head { you.root.addChildNode(head) }
        for node in opponents {
            addRiderLights(node, pool: gfx.riderLightPools)
            node.setSun(a.lightDir, night: a.night, sunShadow: sunShadow, reach: shadowReach)
            node.eachLitMaterial { mats.fog($0); RiderFinish.ink($0) }
            scene.rootNode.addChildNode(node.root)
        }
        // In the dry, on Spectacular and Ultra: dust off the back wheels on gravel (a map with gravel roads) and
        // anywhere on Mars.
        if a.rain == 0, gfx.full, !GraphicsProfile.off("dust"), world.surfaces != nil || world.plan.biomes.contains(.mars) {
            // The dust is the road's own: a gravel track's colour in this country (Mars's rust), in the day's light.
            let earth = WorldModel.roadColor(.gravel, world.plan.biomes.first ?? .village)
            let c = Self.color(earth * (a.ambSky + a.sunColor * 0.6) * 1.5)
            for r in [you] + opponents { r.addDust(colour: c, amount: CGFloat(gfx.particles)) }
        }
        // In the rain, on Spectacular and Ultra: the spray off every back wheel.
        if a.rain > 0, gfx.full, !GraphicsProfile.off("spray") {
            for r in [you] + opponents { r.addSpray(colour: Self.color(simd_mix(a.horizon, SIMD3(repeating: 1), SIMD3(repeating: 0.5))), amount: CGFloat(gfx.particles)) }
        }
        riderSun = SIMD4(a.lightDir, a.night)
        riderSunShadow = sunShadow
        riderShadowReach = shadowReach

        let cam = SCNCamera()
        cam.zNear = 0.3
        cam.zFar = gfx.zFar
        cam.fieldOfView = 62
        // Post-processing by level (GraphicsProfile): HDR and bloom, then the film effects. Smooth has none, so
        // SceneKit renders straight to the screen with no extra full-screen passes.
        cam.wantsHDR = gfx.hdr
        cam.wantsExposureAdaptation = false
        if gfx.hdr {
            cam.bloomBlurRadius = gfx.bloomRadius
        }
        setGrade(first: cam)
        if gfx.filmEffects {
            // Keep high-contrast spokes, kit lettering and receding windows
            // sharp. Grain and colour separation crawl on a moving camera.
            cam.vignettingIntensity = CGFloat((world.design.theme?.post.vignette ?? MapTheme.bundledBase?.post.vignette) ?? 0.28)
            cam.vignettingPower = 1.05
        }
        cameraNode.camera = cam
        scene.rootNode.addChildNode(cameraNode)
        cameraNode.addChildNode(lights.fill)
        if let r = lights.reach { cameraNode.addChildNode(r) }
    }

    /// A rider's bike lights (and, for opponents, the pool of light ahead). On a fixed dark ride they're simply
    /// there; when the day changes they're always built, then switched on at dusk and off at dawn.
    private func addRiderLights(_ node: RiderNode, pool: Bool) {
        var before = Set<ObjectIdentifier>()
        node.root.enumerateHierarchy { n, _ in before.insert(ObjectIdentifier(n)) }
        // Lamps, their glow and the pools of light they throw are light, not things: none of it casts a shadow (a
        // pool's flat quad would, and its shadow would ride along under the rider).
        defer {
            node.root.enumerateHierarchy { n, _ in
                if !before.contains(ObjectIdentifier(n)) || n.geometry is SCNPlane { n.castsShadow = false }
            }
        }
        guard cycle != nil || zones != nil else {
            node.addLights(night: sky.night, pool: pool)
            return
        }
        node.addLights(night: 1, pool: pool)
        node.root.enumerateHierarchy { n, _ in
            // (What holds them is the rider's own to hide: a neon bike has none.)
            guard n.geometry != nil, !before.contains(ObjectIdentifier(n)) else { return }
            riderLamps.append((n, n.geometry is SCNPlane))
        }
        setRiderLamps(night: sky.night)
    }

    private func setRiderLamps(night: Float) {
        for l in riderLamps {
            l.node.isHidden = night <= 0.3
            if l.pool { l.node.opacity = CGFloat(night) }
        }
    }

    /// The island's places: what it places from data (props.json and its scenes), its lake's surface above the sea, and
    /// its set pieces (the lighthouse, the castle, the observatory and the rest: its landmark book's sites, `SetPieces`).
    private static func islandPlaces(_ w: WorldModel, mats: WorldMaterials) async -> SCNNode {
        let root = SCNNode()
        root.addChildNode(await MapPlacements.node(w, mats: mats))
        if let land = w.land {
            // Each lake a node of its own, so one behind you isn't drawn, nor one past the fog's end (FarPlaces).
            for (k, lake) in land.lakes.enumerated() where k < land.lakeInfo.count {
                var surface = MeshData()
                surface.cap(lake.pts, y: land.lakeInfo[k].level, .one, uv: LakeShore.sheet)
                LakeShore.foam(w, bank: lake.pts, level: land.lakeInfo[k].level, into: &surface)
                guard let geo = surface.makeGeometry() else { continue }
                let node = geo.node(mats.water)
                node.name = FarPlaces.name
                root.addChildNode(node)
            }
            var water = MeshData()
            GridRiverWater.ribbon(w, into: &water)
            if let geo = water.makeGeometry() { root.addChildNode(geo.node(mats.water)) }
            root.addChildNode(await SetPieces.node(w, mats: mats, turning: true))
        }
        return root
    }

    /// Builds the roadside and the ground around the start, warms the GPU up, then reveals the ride.
    private func prepare() async {
        let world = self.world
        let units = feed.settings.units
        status.stage = tr("Laying the road", comment: "Ride screen, while the world is built: a stage of building it. Short.")
        let start = feed.sceneFrames()
        let f = start.you.line.map { world.route.frame(line: $0, s: start.you.s) } ?? world.route.frame(start.you.distance, in: start.course)
        // The roadside streams like the terrain: what's within reach of the start is built now, the rest as you go.
        let dressing = DressingStreamer(world: world, units: units, race: feed.sceneRace, keep: gfx.dressingKeep) { [weak self] c in
            self?.node(for: c) ?? SCNNode()
        }
        self.dressing = dressing
        dressing.view = view
        furniture.view = view
        await dressing.preload(camera: f.pos)
        // Closed while it loaded (`stop`): build no more.
        guard !Task.isCancelled else { return }
        status.stage = tr("Raising the hills", comment: "Ride screen, while the world is built: a stage of building it. Short.")
        let root = SCNNode()
        dressing.root.name = "#roadside"
        root.addChildNode(dressing.root)
        root.addChildNode(furniture.root)
        // The island builds its own set pieces and its lake; every other map's landmarks are its landmark book's
        // (Landmarks.nodes).
        let placed: (root: SCNNode, lod: CityLOD?, screens: VideoBoards?)
        if let land = world.land, !land.roads.isEmpty {
            placed = (await Self.islandPlaces(world, mats: mats), nil, nil)
        } else {
            placed = await Landmarks.nodes(world, mats: mats, trees: gfx.cityTrees)
        }
        let (places, cityLOD, screens) = placed
        // The models the map places itself (its bridges, baked where they stand), on a map without a city's data: each
        // drawn as a roadside chunk is.
        if let placedModels = PlacedModels.make(world) {
            let chunks = await Task.detached(priority: .userInitiated) { placedModels.chunks() }.value
            for c in chunks { places.addChildNode(node(for: c)) }
        }
        guard !Task.isCancelled else { return }
        places.name = "#city"
        root.addChildNode(places)
        self.cityLOD = cityLOD
        if let cityLOD { (cityLOD.near, cityLOD.release) = gfx.cityNear }
        self.screens = screens
        cityLOD?.update(camera: f.pos)
        farPlaces = FarPlaces(places, fogEnd: gfx.fogEnd)
        farPlaces?.update(camera: f.pos)
        // What moves on the map (its life.json: balloons, boats, flocks, a launch's timeline) and whatever its landmarks
        // turn, all on the shared clock (MapLife).
        let life = await MapLife.make(world, mats: mats)
        life.adopt(places)
        root.addChildNode(life.root)
        renderer.hooks.withLock { $0.life = life }
        guard !Task.isCancelled else { return }
        // The map's placed copies: where their lamps light the road from, and their doors (MapPlacements, MapDoors).
        mapLamps = MapPlacements.lamps(world)
        mapSmears = MapPlacements.smears(world)
        let doors = MapPlacements.takeDoors(world)
        renderer.hooks.withLock { $0.doors = doors }
        // The sky pictures as the ride starts (ThemeZoneLook).
        if !mats.skyPictureSlots.isEmpty {
            mats.setSkyPictureWeights(ThemeZoneLook.pictureWeights(zones, zoneWeights, slots: mats.skyPictureSlots, theme: world.design.theme))
            mats.setSky(sky)
        }
        // The warp gates into the Neon Quarter and Mars (and a map's own, at its zones), and everyone dressed for the
        // world they're in (WarpGateRig).
        if let gates = WarpGateRig(world, mats: mats) {
            root.addChildNode(gates.root)
            renderer.hooks.withLock { $0.gates = gates }
        }
        // A workout's gantry, across the road where its next stage begins (WorkoutGantryRig).
        if feed.sceneMarksStages {
            let gantry = WorkoutGantryRig(world: world, mats: mats)
            root.addChildNode(gantry.root)
            renderer.hooks.withLock { $0.gantry = gantry }
        }
        scene.rootNode.addChildNode(root)
        await terrain.preload(camera: f.pos, forward: f.forward)
        // Stopped: no warm-up (it would keep the whole world alive on the GPU for nothing).
        guard !Task.isCancelled else { return }
        status.stage = tr("Warming up the lights", comment: "Ride screen, while the world is built: a stage of building it. Short.")
        // Compile every shader and upload every texture now, not on the first frame they're seen.
        if let v = view {
            // Every rider in both looks of a gate meanwhile, so its shaders are ready before the first gate, not at it.
            let hooks = renderer.hooks.withLock { $0 }
            hooks.gates?.warm(true, riders: [renderer.you] + renderer.opponents)
            hooks.gantry?.warm(true)
            await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in
                v.prepareKeepingAlive([scene.rootNode]) { _ in k.resume() }
            }
            hooks.gates?.warm(false, riders: [])
            hooks.gantry?.warm(false)
        } else {
            pendingWarmup = [scene.rootNode]
        }
        status.ready = true
        feed.sceneWorldBuilt()
    }

    private func node(for c: RouteDressing.Chunk) -> SCNNode {
        let n = SCNNode()
        let materials = [mats.road, mats.glow, mats.props, mats.animated, mats.windows, mats.pools, mats.halos, mats.neon, mats.boards,
                         mats.paint, mats.paintGlow, mats.wires]
        for (i, box) in c.geos.enumerated() {
            guard let box, i < materials.count else { continue }
            let g = box.node(materials[i], shadow: [2, 3, 4, 8].contains(i))
            if (5...7).contains(i) || i == 11 { g.renderingOrder = 5 }
            // The road first, then the marks laid on it (they write no depth), then everything else: so a line across
            // the road shows on it, and a wheel rolling over the line shows over it.
            if i == 0 { g.renderingOrder = -3 }
            if i == 9 || i == 10 { g.renderingOrder = -2 }
            // Light pools and halos only show at night; by day they'd be big blended quads drawn at zero brightness.
            if i == 5 || i == 6 {
                g.isHidden = !lampGlowOn
                lampGlow.add(g)
            }
            n.addChildNode(g)
        }
        // The crowd, in the detail its distance calls for (CrowdLevels).
        if let people = crowd.node(c) { n.addChildNode(people) }
        // The lamps, arches, bunting and signs in it, drawn closer to in more detail (FurnitureLevels).
        furniture.add(n, c)
        // Models' faces in projected textures, each look with its own material (ModelTextureShader).
        for t in ModelTextureShader.nodes(c, world: world, mats: mats) { n.addChildNode(t) }
        for v in c.village.nodes(world: world, mats: mats) { n.addChildNode(v) }
        for b in c.banners { n.addChildNode(banner(b)) }
        for s in c.spinners { n.addChildNode(spinner(s)) }
        // The map's moving models placed along it (a marmot that pops up, a tumbleweed that rolls), each a node of its own.
        let w = world
        for m in c.moving {
            n.addChildNode(MapLife.Copies.copy(m.model, m.transform, design: w.design, mats: mats, tints: m.tints, ground: { w.ground($0, $1).h }))
        }
        return n
    }

    /// A sign reads the right way round from both sides: two single-sided faces back to back. (One double-sided face
    /// shows its mirror image from behind: "MK 3" to a rider meeting a distance marker from its back.)
    private func banner(_ b: RouteDressing.Banner) -> SCNNode {
        if case .words = b.art { return ArchWords.node(b, bannerMaterial(b)) }
        let plane = SCNPlane(width: CGFloat(b.width), height: CGFloat(b.height))
        plane.materials = [bannerMaterial(b)]
        let node = SCNNode()
        node.simdPosition = b.position
        node.eulerAngles.y = b.yaw
        let front = SCNNode(geometry: plane)
        let back = SCNNode(geometry: plane)
        back.eulerAngles.y = .pi
        node.addChildNode(front)
        node.addChildNode(back)
        return node
    }

    /// One material per banner design: drawing a banner's image is a few milliseconds on the main thread, and the
    /// same sprint, climb and fork banners come round every lap.
    private func bannerMaterial(_ b: RouteDressing.Banner) -> SCNMaterial {
        let key = "\(b.art)|\(b.width < 3)"
        if let m = bannerMaterials[key] { return m }
        let m: SCNMaterial
        if case let .words(_, _, _, _, glow) = b.art { m = ArchWords.material(bannerImage(b), glow: glow, mats) } else { m = mats.sign(bannerImage(b), glow: 0.4) }
        m.isDoubleSided = false   // see `banner`
        bannerMaterials[key] = m
        return m
    }

    private func bannerImage(_ b: RouteDressing.Banner) -> UIImage {
        let image: UIImage
        switch b.art {
        case let .neon(title, sub, color, checker):
            image = RetroTextures.sign(title, sub: sub, color: UIColor(hex: color),
                                       size: b.width < 3 ? CGSize(width: 384, height: 160) : CGSize(width: 768, height: 200), checker: checker)
        case let .words(title, under, color, underColor, _): image = RetroTextures.archWords(title, under, color: color, underColor: underColor)
        case let .flat(title, sub, fill, text): image = RetroTextures.flatBanner(title, sub: sub, fill: fill, text: text)
        case let .fork(l, ls, r, rs, hl): image = RetroTextures.forkSign(left: l, leftSub: ls, right: r, rightSub: rs, highlightLeft: hl)
        case let .sign(library, style, text): image = MapSigns.picture(library: library, style: style, text: text)
        case let .bend(number, sub): image = RetroTextures.bendSign(number, sub: sub)
        }
        return image
    }

    private func spinner(_ s: RouteDressing.Spinner) -> SCNNode {
        let holder = SCNNode()
        holder.simdPosition = s.position
        holder.eulerAngles.y = s.yaw
        let rotor = SCNNode()
        var m = MeshData()
        let white = Atmosphere.lin(0xF2F4F6)
        switch s.kind {
        case .turbine:
            // The turbine's own rotor (base:wind-turbine's `rotor` part, in its frame about the hub), in its colours.
            if let blades = ModelLibrary.model("base:wind-turbine")?.part("rotor") {
                for piece in blades.pieces {
                    var mesh = piece.mesh
                    mesh.uvs = Array(repeating: .zero, count: mesh.positions.count)
                    m.append(mesh)
                }
                rotor.runAction(.repeatForever(.rotateBy(x: 0, y: 0, z: -.pi * 2, duration: 5.5)))
                break
            }
            m.prism(SIMD3(0, 0, -0.6), r0: 0.7, r1: 0.4, height: 1.2, sides: 8, white)
            for k in 0..<3 {
                let a = Float(k) / 3 * 2 * .pi
                let dir = SIMD3<Float>(cos(a), sin(a), 0)
                m.frustum(dir * 0.5, dir * 21, r0: 0.55, r1: 0.12, sides: 4, white)
            }
            rotor.runAction(.repeatForever(.rotateBy(x: 0, y: 0, z: -.pi * 2, duration: 5.5)))
        case .windmill:
            // The windmill's own sails (base:country-windmill's `sails` part, in its frame about the hub), in their colours.
            if let sails = ModelLibrary.model("base:country-windmill")?.part("sails") {
                for piece in sails.pieces {
                    var mesh = piece.mesh
                    mesh.uvs = Array(repeating: .zero, count: mesh.positions.count)
                    m.append(mesh)
                }
                rotor.runAction(.repeatForever(.rotateBy(x: 0, y: 0, z: .pi * 2, duration: 14)))
                break
            }
            let wood = Atmosphere.lin(0x6A4A30), sail = Atmosphere.lin(0xEDE4D2)
            for k in 0..<4 {
                let a = Float(k) / 4 * 2 * .pi
                let dir = SIMD3<Float>(cos(a), sin(a), 0)
                let side = SIMD3<Float>(-sin(a), cos(a), 0)
                m.beam(.zero, dir * 9, width: 0.3, wood)
                m.panel(dir * 2 + side * 0.2, dir * 2 + side * 1.6, dir * 9 + side * 0.2, dir * 9 + side * 1.6, sail)
            }
            rotor.runAction(.repeatForever(.rotateBy(x: 0, y: 0, z: .pi * 2, duration: 14)))
        case .dishScan:
            // The dish on its mast (base:dish-mast's `rotor` part, in its frame about the mast's head), sweeping to and fro.
            for piece in ModelLibrary.model("base:dish-mast")?.part("rotor")?.pieces ?? [] {
                var mesh = piece.mesh
                mesh.uvs = Array(repeating: .zero, count: mesh.positions.count)
                m.append(mesh)
            }
            rotor.runAction(.repeatForever(.sequence([.rotateBy(x: 0, y: 1.2, z: 0, duration: 18), .rotateBy(x: 0, y: -1.2, z: 0, duration: 18)])))
        case .dustDevil:
            let ps = SCNParticleSystem()
            ps.particleImage = RetroTextures.snowFlake
            ps.birthRate = 260 * CGFloat(gfx.particles)
            ps.particleLifeSpan = 3.2
            ps.emitterShape = SCNCylinder(radius: 1.2, height: 0.5)
            ps.birthLocation = .volume
            ps.emittingDirection = SCNVector3(0, 1, 0)
            ps.particleVelocity = 9
            ps.particleVelocityVariation = 3
            ps.spreadingAngle = 12
            ps.particleSize = 2.2
            ps.particleSizeVariation = 1
            ps.particleColor = UIColor(red: 0.78, green: 0.5, blue: 0.3, alpha: 0.22)
            ps.particleColorVariation = SCNVector4(0.05, 0.05, 0.02, 0.08)
            ps.blendMode = .alpha
            ps.isLightingEnabled = false
            ps.particleAngularVelocity = 90
            ps.acceleration = SCNVector3(0.6, 1.5, 0.2)
            holder.addParticleSystem(ps)
            holder.runAction(.repeatForever(.sequence([.moveBy(x: 40, y: 0, z: 25, duration: 24), .moveBy(x: -40, y: 0, z: -25, duration: 24)])))
        case .beacon:
            break
        }
        if let g = m.node(mats.props) { rotor.addChildNode(g) }
        holder.addChildNode(rotor)
        return holder
    }

    public func makeView() -> SCNView {
        let v = BudgetedSCNView(frame: .zero)
        v.maxScale = gfx.maxScale
        v.pixelBudget = gfx.pixelBudget
        // Below the screen's resolution, brought up to it with MetalFX where the GPU can (GraphicsProfile.upscaled).
        let fx = gfx.upscaled ? SceneUpscaler() : nil
        if let fx { v.upscale(with: fx) }
        antialiasing = fx == nil ? gfx.antialiasing : gfx.upscaledAntialiasing
        v.show(scene, delegate: renderer, camera: renderer.cameraNode)
        v.backgroundColor = Self.color(sky.horizon)
        // The sky's colour until the upscaler's first frame is shown.
        fx?.display.backgroundColor = v.backgroundColor
        v.drawnAntialiasing = antialiasing
        v.smoothsEdges = gfx.smoothsEdges
        v.drawnFramesPerSecond = gfx.frameRate
        v.showsStatistics = LaunchFlags.stats
        // One accessibility element, not the scene. SceneKit offers every node (each tree, spectator and tile) and works
        // out each one's bounds under the scene lock the renderer holds, so a screen reader or a UI test asking what's
        // on screen would wait minutes on a big iPad (with the screen frozen meanwhile).
        v.isAccessibilityElement = true
        v.accessibilityLabel = tr("The road ahead", comment: "VoiceOver: the 3D view of the road on the ride screen.")
        v.accessibilityTraits = .image
        v.contentScaleFactor = min(UIScreen.main.scale, v.maxScale)
        view = v
        upscaled = fx != nil
        takeColours(of: v, first: true)
        // (A Mac's window can go to another screen.)
        v.registerForTraitChanges([UITraitDisplayGamut.self]) { [weak self] (v: BudgetedSCNView, _: UITraitCollection) in self?.takeColours(of: v) }
        _ = heat   // (as it is now, not when the governor first asks)
        // The names drawn over the scene at the screen's own resolution, so they stay sharp at any render scale.
        let tags = NameTagOverlay(frame: v.bounds)
        tags.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // (Not in a screenshot of the picture alone: `-bikar-clean`.)
        tags.isHidden = LaunchFlags.clean
        v.addSubview(tags)
        nameTags = tags
        for r in renderer.opponents { r.tagOnOverlay = true }
        terrain.view = v
        dressing?.view = v
        furniture.view = v
        shots?.attach(v)
        // On the demo bike: the live frame rate, bottom right (and how far the render scale has been cut, if it has).
        if feed.settings.demoBike && !status.streetView && !LaunchFlags.noFPS {
            let l = UILabel()
            l.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
            l.textColor = UIColor(white: 1, alpha: 0.85)
            l.backgroundColor = UIColor(white: 0, alpha: 0.45)
            l.textAlignment = .center
            l.layer.cornerRadius = 6
            l.layer.masksToBounds = true
            l.isUserInteractionEnabled = false
            l.translatesAutoresizingMaskIntoConstraints = false
            l.text = "– fps"
            v.addSubview(l)
            NSLayoutConstraint.activate([
                l.trailingAnchor.constraint(equalTo: v.safeAreaLayoutGuide.trailingAnchor, constant: -8),
                l.bottomAnchor.constraint(equalTo: v.safeAreaLayoutGuide.bottomAnchor, constant: -6),
                l.widthAnchor.constraint(greaterThanOrEqualToConstant: 58),
                l.heightAnchor.constraint(equalToConstant: 20),
            ])
            fpsLabel = l
        }
        if !pendingWarmup.isEmpty {
            v.prepareKeepingAlive(pendingWarmup) { _ in }
            pendingWarmup = []
        }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
        pan.maximumNumberOfTouches = 1
        v.addGestureRecognizer(pan)
        v.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:))))
        let tap = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        tap.numberOfTapsRequired = 2
        v.addGestureRecognizer(tap)
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: Float(gfx.frameRate), preferred: Float(gfx.frameRate))
        link.add(to: .main, forMode: .common)
        self.link = link
        return v
    }

    public func stop() {
        if let governor, link != nil { SettledSteps.keep(gfx.quality, governor) }
        link?.invalidate()
        link = nil
        (view as? BudgetedSCNView)?.upscaler?.stop()
        preparing?.cancel()
        preparing = nil
        pendingWarmup = []
    }

    // MARK: Looking around

    @objc private func pan(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: g.view)
        g.setTranslation(.zero, in: g.view)
        control.yaw = (control.yaw - Float(t.x) * 0.0045).truncatingRemainder(dividingBy: 2 * .pi)
        control.pitch = (control.pitch + Float(t.y) * 0.004).clamped(-0.45, 0.7)
    }

    @objc private func pinch(_ g: UIPinchGestureRecognizer) {
        control.zoom = (control.zoom / Float(g.scale)).clamped(0.55, 2.2)
        g.scale = 1
    }

    @objc private func doubleTap(_ g: UITapGestureRecognizer) {
        control.yaw = 0
        control.pitch = 0
        control.zoom = 1
    }

    // MARK: Main-thread frame

    private var lastMainTick: Double = 0
    private var perfReport: Double = 0
    private var fpsLabel: UILabel?
    /// The riders' name tags, drawn at the screen's resolution over the scene (`NameTagOverlay`).
    private var nameTags: NameTagOverlay?
    private var lastFPSShown: Double = 0
    private var readySince: Double?
    private var lastRateCheck: Double = 0
    /// What iOS said of the device's heat as the ride began, and since. A ride that began hot or saving power is drawn a level
    /// lower for it (`GraphicsProfile.current`), if there is one.
    private lazy var heat = HeatWatch(start: .now, lowered: gfx.quality != GraphicsQuality.recommended)
    /// The anti-aliasing the ride is drawn with: the level's, or more when its picture is brought up to the screen's
    /// resolution (`GraphicsProfile.upscaledAntialiasing`).
    private lazy var antialiasing = gfx.antialiasing
    /// Whether the picture is brought up to the screen's resolution (`SceneUpscaler`).
    private var upscaled = false
    /// Automatic's steps: made once the view has its size, which says how far down the resolution can go.
    private var governor: FrameGovernor?
    /// The view shortened, or on its way there and back.
    private var viewEase = ViewEase()
    private var lastEase: Double = 0

    /// What streams the country, where all of it can be told to keep less (`ViewReach`), on a level whose fog closes.
    private var reaches: [any ViewReach]? {
        guard gfx.fogEnd > 0, let dressing else { return nil }
        let all: [AnyObject] = [terrain, dressing]
        let able = all.compactMap { $0 as? any ViewReach }
        return able.count == all.count ? able : nil
    }

    private func makeGovernor(_ v: BudgetedSCNView) -> FrameGovernor {
        // The render scale never goes under 0.6, whatever the governor asks for (`BudgetedSCNView.scale`).
        let full = BudgetedSCNView.scale(points: v.bounds.width * v.bounds.height, screen: v.window?.screen.scale ?? UIScreen.main.scale,
                                         maxScale: v.maxScale, budget: v.pixelBudget)
        let shadows: FrameGovernor.Shadows = switch gfx.sunShadows {
        case nil: .none
        case GraphicsProfile.Shadows.full?, GraphicsProfile.Shadows.far?: .full
        default: .light
        }
        var g = FrameGovernor(top: gfx.frameRate, antialiasing: antialiasing != .none, shadows: shadows,
                              minScale: max(Double(gfx.minQuality), min(Double(0.6 / full), 1)), upscaled: upscaled, shorterView: reaches != nil)
        if let settled = SettledSteps.of(gfx.quality, g) { g.start(at: settled) }
        return g
    }

    /// On Automatic, if frames stay slow or uneven for three seconds once the world has settled (a hot
    /// iPad, a big window), the ride gives up a step of what it draws, in the order a rider notices least
    /// (`FrameGovernor`): anti-aliasing, the shadows' detail, then resolution; and gets each back once the frame rate
    /// has held. A device that's hot or in Low Power Mode gives up the first steps at once. Smooth matters more than sharp.
    private func watchFrameRate(now: Double) {
        if let fpsLabel, now - lastFPSShown >= 0.5 {
            lastFPSShown = now
            let q = (view as? BudgetedSCNView)?.quality ?? 1
            fpsLabel.text = q < 0.99 ? String(format: " %d fps · %.0f%% ", renderer.framesPerSecond, q * 100) : " \(renderer.framesPerSecond) fps "
        }
        // A level the rider chose stays as chosen: only Automatic lowers the resolution.
        guard gfx.adaptive, status.ready, let v = view as? BudgetedSCNView, v.bounds.width > 1 else { return }
        if governor == nil {
            // From the first frame shown: as the last ride like this one settled.
            let g = makeGovernor(v)
            governor = g
            if g.level > 0 { apply(g, to: v) }
        }
        easeView(now: now)
        let since = readySince ?? now
        readySince = since
        guard now - since > 8, now - lastRateCheck >= 1 else { return }
        lastRateCheck = now
        let (hot, critical) = heat.second(.now)
        guard var g = governor else { return }
        let changed = g.second(framesPerSecond: renderer.framesPerSecond, hot: hot, critical: critical, uneven: renderer.unevenFrames)
        governor = g
        guard changed else { return }
        apply(g, to: v)
        if LaunchFlags.perf {
            let look = g.look
            print(String(format: "[perf] %d fps%@: step %d of %d (anti-aliasing %@, shadows %@, render scale %.2f, view %.1f, %d fps)", renderer.framesPerSecond,
                         critical ? ", critically hot" : hot ? ", hot" : "", g.level, g.steps.count, look.antialiasing ? "on" : "off", "\(look.shadows)",
                         Double(v.contentScaleFactor), look.view, look.framesPerSecond))
        }
    }

    /// Moves the view's length towards what Automatic asks for: the fog, and what's kept behind it (`ViewEase`).
    private func easeView(now: Double) {
        guard now - lastEase >= 0.1 else { return }
        let dt = min(now - lastEase, 0.5)
        lastEase = now
        guard let target = governor?.look.view, viewEase.fog != target || viewEase.reach != target, let reaches else { return }
        let was = viewEase
        guard viewEase.step(to: target, dt: dt) else { return }
        if viewEase.fog != was.fog { mats.setFogEnd(gfx.fogEnd * Float(viewEase.fog)) }
        if viewEase.reach != was.reach {
            let k = Float(viewEase.reach)
            for r in reaches { r.setReach(k) }
            if let cityLOD { (cityLOD.near, cityLOD.release) = (gfx.cityNear.near * k, gfx.cityNear.release * k) }
        }
    }

    /// Draws the ride with the steps the governor has taken.
    private func apply(_ g: FrameGovernor, to v: BudgetedSCNView) {
        let look = g.look
        let aa = look.antialiasing ? antialiasing : .none
        if v.drawnAntialiasing != aa { v.drawnAntialiasing = aa }
        v.smoothsEdges = gfx.smoothsEdges && look.antialiasing
        // The level's own shadows, or less: lighter, or none.
        let shadows: GraphicsProfile.Shadows? = switch look.shadows {
        case .full: gfx.sunShadows
        case .light: gfx.sunShadows == nil ? nil : .light
        case .none: nil
        }
        if shadows != renderer.lights.shadows {
            renderer.lights.setShadows(shadows)
            mats.setSunReach(shadows?.distance ?? 0)
            // The riders' ground shadows take over where the sun's now end, whether or not the day moves on.
            skyMoved()
        }
        v.quality = CGFloat(look.scale)
        if v.drawnFramesPerSecond != look.framesPerSecond {
            v.drawnFramesPerSecond = look.framesPerSecond
            let fps = Float(look.framesPerSecond)
            link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: fps, preferred: fps)
        }
    }

    /// What every mesh in the scene weighs, shown or hidden and at every level of detail, by where it hangs (for
    /// `-bikar-perf -bikar-perf-held`): each geometry's own numbers, once however many nodes draw it.
    private func heldMeshes() -> String {
        var seen = Set<ObjectIdentifier>(), all = 0, by: [String: (bytes: Int, meshes: Int)] = [:]
        func add(_ g: SCNGeometry, _ at: String) {
            for s in g.sources where seen.insert(ObjectIdentifier(s)).inserted { by[at, default: (0, 0)].bytes += s.vectorCount * s.componentsPerVector * s.bytesPerComponent }
            for e in g.elements where seen.insert(ObjectIdentifier(e)).inserted { by[at, default: (0, 0)].bytes += e.primitiveCount * 3 * e.bytesPerIndex }
            by[at, default: (0, 0)].meshes += 1
        }
        func walk(_ n: SCNNode, _ at: String) {
            let here = n.name.flatMap { $0.hasPrefix("#") ? $0 : nil } ?? at
            if let g = n.geometry {
                add(g, here)
                for l in g.levelsOfDetail ?? [] { if let g = l.geometry { add(g, here + " further off") } }
            }
            for c in n.childNodes { walk(c, here) }
        }
        walk(scene.rootNode, "other")
        for v in by.values { all += v.bytes }
        return "\(all >> 20) MB (" + by.sorted { $0.value.bytes > $1.value.bytes }.prefix(9).map { "\($0.key) \($0.value.bytes >> 20) MB in \($0.value.meshes)" }.joined(separator: ", ") + ")"
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = ProcessInfo.processInfo.systemUptime
        watchFrameRate(now: now)
        if LaunchFlags.perf {
            if lastMainTick > 0, now - lastMainTick > 0.04, status.ready {
                print(String(format: "[perf] main-thread stall %.0f ms", (now - lastMainTick) * 1000))
            }
            lastMainTick = now
            if now - perfReport > 5 {
                perfReport = now
                var nodes = 0
                scene.rootNode.enumerateHierarchy { _, _ in nodes += 1 }
                // What's drawn, and (brought up by MetalFX) what's shown.
                var drawable = (view?.layer as? CAMetalLayer)?.drawableSize ?? .zero
                var shown = ""
                if let fx = (view as? BudgetedSCNView)?.upscaler {
                    let s = fx.sizes
                    drawable = CGSize(width: s.input.x, height: s.input.y)
                    shown = " shown \(s.output.x)x\(s.output.y) (MetalFX)"
                }
                let day = dayMinute.map { String(format: " day %.1f min", $0) } ?? ""
                // What the camera can see: geometry nodes in its frustum (one draw call per material each) and their triangles.
                if let v = view, let pov = v.pointOfView {
                    var draws = 0, tris = 0
                    var by: [String: Int] = [:]
                    for n in v.nodesInsideFrustum(of: pov) where !n.isHidden {
                        guard let g = n.geometryDrawn(from: pov.presentation.simdWorldPosition) else { continue }
                        draws += g.elements.count
                        let t = g.elements.reduce(0) { $0 + $1.primitiveCount }
                        tris += t
                        var top: SCNNode? = n
                        while let q = top, q.name == nil || !(q.name!.hasPrefix("#")) { top = q.parent }
                        let m = g.firstMaterial
                        let kind = m === mats.props ? "props" : m === mats.animated ? "foliage" : m === mats.windows ? "windows"
                            : m === mats.terrain ? "ground" : m === mats.road ? "road" : m === mats.glow ? "glow" : "x"
                        by["\(top?.name ?? "other")/\(kind)", default: 0] += t
                    }
                    let parts = by.sorted { $0.value > $1.value }.prefix(9).map { "\($0.key) \($0.value / 1000)k" }.joined(separator: ", ")
                    print("[perf] in view: \(draws) draws, \(tris / 1000)k triangles (\(parts))")
                }
                // (Its own flag: going through them all is a hitch of its own.)
                if LaunchFlags.arguments.contains("-bikar-perf-held") { print("[perf] meshes held: \(heldMeshes())") }
                if let c = cityLOD { print("[perf] city: hidden behind buildings \(c.hiddenCells) near cells, \(c.hiddenChunks) far chunks; \(c.openCells) of \(c.cells.count) cells open, all of them squeezed \(c.packedBytes >> 20) MB, \(c.openedLate) opened late") }
                print("[perf] nodes \(nodes) tiles \(terrain.tileCount) (\(terrain.backlog)) chunks \(dressing?.count ?? 0) render-frames/s \(renderer.framesPerSecond) drawable \(Int(drawable.width))x\(Int(drawable.height))\(shown)\(day)")
            }
        }
        if status.recentre != lastRecentre {
            lastRecentre = status.recentre
            control.yaw = 0; control.pitch = 0; control.zoom = 1
        }
        control.mode = status.cameraMode
        control.calm = UIAccessibility.isReduceMotionEnabled
        control.drifts = feed.settings.cameraDrift && !control.calm
        control.street = status.streetView
        control.free = status.freeCamera
        updateSky(now: now)
        updateLamps(now: now)
        var state = Self.snapshot(feed, lamps: lamps, version: lampsVersion, control: control)
        (state.smears, state.smearLevel) = smears
        if smears.level > 0 { state.tails = ([renderer.you] + renderer.opponents).map(\.tailColour) }
        updateCountrySky(state, now: now)
        updateZones(state, now: now)
        // A rider given another's node is dressed before the render thread is told where they are.
        for u in feed.sceneSlotUpdates() where u.slot < renderer.opponents.count {
            let node = renderer.opponents[u.slot]
            node.setLook(RiderNode.Look(u.look))
            node.setLabel(u.tag.map(label))
            // (New armour's materials: those that have the fog are left as they are.)
            node.eachLitMaterial { mats.fog($0); RiderFinish.ink($0) }
        }
        renderer.state.withLock { $0 = state }
        shots?.tick(now: now, running: state.running && status.ready)
        if let nameTags, !nameTags.isHidden {
            let frame = renderer.tagOut.withLock { $0 }
            nameTags.update(frame, riders: renderer.opponents, panels: Array(status.panels.values))
        }
        if let v = view {
            let w = Float(v.bounds.width), h = Float(v.bounds.height)
            let rate = (v as? BudgetedSCNView)?.drawnFramesPerSecond ?? v.preferredFramesPerSecond
            renderer.hooks.withLock { $0.landscape = w > h; $0.framesPerSecond = rate; $0.aspect = max(w, h) / max(min(w, h), 1) }
        }
        let cam = renderer.cameraOut.withLock { $0 }
        terrain.update(camera: cam.pos, forward: cam.forward, now: now)
        dressing?.update(camera: cam.pos, now: now)
        crowd.update(camera: cam.pos, forward: cam.forward, now: now, behindRail: CrowdLevels.behindRail(world, cam.pos))
        furniture.update(camera: cam.pos, now: now)
        cityLOD?.update(camera: cam.pos)
        farPlaces?.update(camera: cam.pos)
        if let screens {
            screens.update(camera: cam.pos, forward: cam.forward, rider: renderer.riderOut.withLock { $0 }, now: now) { [feed] in feed.sceneLive() }
        }
        // Jerseys change rarely; swap them here rather than on the render thread.
        if now - lastJersey > 0.5 {
            lastJersey = now
            renderer.you.setJersey(feed.sceneJersey(-1))
            for i in renderer.opponents.indices { renderer.opponents[i].setJersey(feed.sceneJersey(i)) }
        }
    }

    /// Name tags drawn for riders who come and go: in a big bunch the same few trade the last nodes over and over.
    private var labels: [RiderTag: UIImage] = [:]
    private func label(_ tag: RiderTag) -> UIImage {
        if let hit = labels[tag] { return hit }
        if labels.count >= 64 { labels.removeAll() }
        let image = RetroTextures.label(tag)
        labels[tag] = image
        return image
    }

    private static func snapshot(_ feed: any SceneFeed, lamps: [SIMD4<Float>], version: Int, control: CameraControl) -> FrameState {
        let f = feed.sceneFrames()
        return FrameState(course: f.course, you: f.you, bots: f.others, tickUptime: f.tickUptime, running: f.running, heldAt: f.heldAt,
                          lamps: lamps, lampsVersion: version, camera: control, gantry: feed.sceneGantry())
    }

    /// The day moving on: a new sky for the renderer five times a second (it puts it on the shared materials and
    /// lights), and about once a second the things that can lag a little: signs, the riders' fog, shadows
    /// and bike lights.
    private func updateSky(now: Double) {
        guard let cycle, now - lastSkyTick >= 0.2, let clock = feed.dayClock else { return }
        lastSkyTick = now
        dayMinute = clock.minute
        homeSky = cycle.atmosphere(at: clock.minute)
        baseSky = countrySky?.over(homeSky, minute: dayMinute, share: marsShare) ?? homeSky
        sky = zones.map { $0.atmosphere(baseSky, zoneWeights) } ?? baseSky
        mats.setSky(sky)
        guard now - lastSkySlow >= 1 else { return }
        lastSkySlow = now
        skyMoved()
    }

    /// The sky changing at a gate to or from Mars (`CountrySky`), every frame it does, and the things that can lag a little
    /// five times a second.
    private func updateCountrySky(_ state: FrameState, now: Double) {
        guard let countrySky else { return }
        let p = Self.place(world, state.you, state.course)
        let share = countrySky.share(line: p.0, s: p.1)
        if abs(share - marsShare) > 0.002 || (share != marsShare && (share == 0 || share == 1)) {
            marsShare = share
            baseSky = countrySky.over(homeSky, minute: dayMinute, share: share)
            sky = zones.map { $0.atmosphere(baseSky, zoneWeights) } ?? baseSky
            mats.setSky(sky)
            marsSlowDue = true
        }
        guard marsSlowDue, now - lastMarsSlow >= 0.2 else { return }
        lastMarsSlow = now
        marsSlowDue = false
        skyMoved()
    }

    /// The road a rider is on, and how far along it.
    private static func place(_ world: WorldModel, _ f: RiderFrame, _ course: Course) -> (Int, Double) {
        f.line.map { ($0, f.s) } ?? world.route.place(f.distance, in: course)
    }

    /// The theme's zones (`ThemeZones`): where the watched rider is on the lap, the sky, light and fog of the zones
    /// they're in over the time of day's, every frame it changes (and the things that can lag a little five times a
    /// second), and the sky pictures with it.
    private func updateZones(_ state: FrameState, now: Double) {
        guard let zones else { return }
        let w = zones.weights(at: Self.lapS(world, state.you, state.course))
        if w.count != zoneWeights.count || zip(w, zoneWeights).contains(where: { abs($0 - $1) > 0.001 || ($0 != $1 && ($0 == 0 || $0 == 1)) }) {
            zoneWeights = w
            sky = zones.atmosphere(baseSky, w)
            if !mats.skyPictureSlots.isEmpty {
                mats.setSkyPictureWeights(ThemeZoneLook.pictureWeights(zones, w, slots: mats.skyPictureSlots, theme: world.design.theme))
            }
            mats.setSky(sky)
            zoneSlowDue = true
        }
        let mood = zones.music(zoneWeights) ?? world.design.theme?.music
        if zoneMusic == nil || zoneMusic! != mood {
            zoneMusic = .some(mood)
            feed.sceneMusic(mood)
        }
        guard zoneSlowDue, now - lastZoneSlow >= 0.2 else { return }
        lastZoneSlow = now
        zoneSlowDue = false
        skyMoved()
    }

    /// Metres round the lap (along the main road) where a rider is.
    private static func lapS(_ world: WorldModel, _ f: RiderFrame, _ course: Course) -> Double {
        let p = f.line.map { ($0, f.s) } ?? world.route.place(f.distance, in: course)
        return world.lapS(line: p.0, s: p.1)
    }

    /// The colour grade under this sky (theme.json's `post.grade`), for the camera's effects, or, on Basic, which has none,
    /// for the world's own shaders.
    private func setGrade(first camera: SCNCamera? = nil) {
        let morning = dayMinute.map { $0 < 27 || $0 > 68 } ?? (world.plan.time == .sunrise)
        let old = grade
        grade = PostGrade(theme: world.design.theme?.post.grade ?? MapTheme.bundledBase?.post.grade, sky: sky, morning: morning,
                          grid: world.plan.biomes == [.grid])
        grade.numbers = numbers
        guard gfx.hdr else { return mats.setGrade(grade.basicMatrix) }
        if let camera {
            let table = gradeTable?.made(grade)
            grade.put(on: camera, table: table)
            if table == nil, let gradeTable {   // (the GPU is busy: as soon as it's made)
                let grade = grade, renderer = renderer
                gradeTable.make(grade) { made in renderer.gradeIn.withLock { $0 = (grade, made) } }
            }
            renderer.bloom = Float(grade.look.bloom)
            renderer.glowsByDay = gfx.glowsByDay
            PostGrade.glow(sky, share: renderer.bloom, byDay: gfx.glowsByDay, on: camera)
        } else if grade != old {
            let grade = grade, renderer = renderer
            guard let gradeTable else { return renderer.gradeIn.withLock { $0 = (grade, nil) } }
            gradeTable.make(grade) { made in renderer.gradeIn.withLock { $0 = (grade, made) } }
        }
    }

    /// The picture in the colours of the screen the view is on, from now on; `first`, before anything's drawn.
    private func takeColours(of v: BudgetedSCNView, first: Bool = false) {
        // (Only where the finish is a table, which holds it for nothing: Basic would work it out in every shader, for the
        // phones that can least spare it.)
        let now = gfx.hdr && gradeTable != nil ? v.colourNumbers : .srgb
        if LaunchFlags.perf { print("[colour] \(now): SceneKit's view draws into pixel format \(v.colorPixelFormat.rawValue)") }
        v.tag(now)
        guard now != numbers else { return }
        numbers = now
        setGrade(first: first ? renderer.cameraNode.camera : nil)
    }

    /// The things that follow the sky a little behind it: signs and the riders' fog, the background, the riders' sun
    /// and their bike lights.
    private func skyMoved() {
        setGrade()
        mats.refreshTracked()
        scene.background.contents = Self.color(sky.horizon)
        let sun = SIMD4(sky.lightDir, sky.night)
        // The sun's shadows as they're drawn now: Automatic may have lightened them or turned them off (`FrameGovernor`).
        let drawn = renderer.lights.shadows
        let shade = 1 - 0.8 * RiderLights.mist(sky)
        if abs(shade - contactShade) > 0.01 {
            contactShade = shade
            Forests.setContactShade(shade)
        }
        let sunShadow = drawn != nil ? RiderLights.sunShadow(sky) : 0
        let reach = drawn?.distance ?? riderShadowReach
        if simd_distance(sun, riderSun) > 0.01 || abs(sunShadow - riderSunShadow) > 0.01 || reach != riderShadowReach {
            riderSun = sun
            riderSunShadow = sunShadow
            riderShadowReach = reach
            renderer.you.setSun(sky.lightDir, night: sky.night, sunShadow: sunShadow, reach: reach)
            for o in renderer.opponents { o.setSun(sky.lightDir, night: sky.night, sunShadow: sunShadow, reach: reach) }
        }
        setRiderLamps(night: sky.night)
    }

    /// The eight lamps nearest the stretch just ahead light the world in the shaders; the crowd count
    /// near the camera drives the cheering.
    private func updateLamps(now: Double) {
        guard now - lastLampPick > 0.25 else { return }
        lastLampPick = now
        let cam = renderer.cameraOut.withLock { $0 }
        let focus = cam.pos + cam.forward * WorldShaders.lampAhead
        var near: [(Float, SIMD3<Float>)] = []
        var cheer = 0
        // Fixed: on in the dark. Changing: they come up through the golden hour and go off after sunrise.
        let level: Float = cycle == nil && zones == nil ? (sky.night > 0.2 ? 1 : 0) : Float(smooth01(Double(sky.night - 0.1) / 0.2))
        let night = level > 0
        if night != lampGlowOn {
            lampGlowOn = night
            for n in lampGlow.allObjects { n.isHidden = !night }
        }
        var lights = night ? mapSmears : []
        for c in dressing?.loaded ?? [] where simd_distance(c.centre, cam.pos) < 420 {
            if night {
                for l in c.lamps {
                    let dd = simd_distance(l, focus)
                    if dd < WorldShaders.lampPick { near.append((dd, l)) }
                }
            }
            if night { lights += c.smears }
            for p in c.crowd where simd_distance(p, cam.pos) < 45 { cheer += 1 }
        }
        // The map's placed copies' lamps (their `lamplight`: a corridor's light panels).
        if night { for l in mapLamps { let dd = simd_distance(l, focus); if dd < WorldShaders.lampPick { near.append((dd, l)) } } }
        near.sort { $0.0 < $1.0 }
        let intensity = 2.2 * sky.night * level
        let picked = near.prefix(WorldShaders.lampCount).map { SIMD4($0.1, intensity) }
        if picked != lamps { lamps = picked; lampsVersion += 1 }
        let lamp = sky.lampColor
        smears = (NightSmear.pick(lights, eye: cam.pos, forward: cam.forward).map { s in
            var s = s
            if s.colour == .zero { s.colour = lamp }
            return s
        }, sky.night * level)
        feed.crowdLevel = min(Double(cheer) / 10, 1)
    }
}

// MARK: - Render thread: every frame, right before SceneKit draws

/// Moves riders, camera, sky and lights for each frame SceneKit renders, from SceneKit's own callback,
/// so motion is in step with the display. Rider positions are interpolated between engine ticks.
final class SceneRenderer: NSObject, SCNSceneRendererDelegate, @unchecked Sendable {
    let world: WorldModel
    let mats: WorldMaterials
    let sky: SkyRig
    let lights: RiderLights
    let cameraNode: SCNNode
    let you: RiderNode
    /// The Neon Quarter's light-trail behind you.
    let trail = Slipstream()
    /// What the main thread gives the renderer while it may already be drawing: the world's rigs as they're built (Bikar
    /// Maps builds the doors again as a map is changed), and the view's shape.
    struct Hooks: Sendable {
        /// What moves on the map, and what its landmarks turn.
        var life: MapLife?
        /// The warp gates, and who's dressed for which world.
        var gates: WarpGateRig?
        /// The map's doors, opening as riders come.
        var doors: MapDoors?
        /// A workout's gantry where its next stage begins.
        var gantry: WorkoutGantryRig?
        var landscape = false
        /// The frames a second asked of the view.
        var framesPerSecond = 60
        /// The view's long side over its short side.
        var aspect: Float = 1.5
    }
    let hooks = Mutex(Hooks())
    /// This frame's copy (render thread only): it keeps a rig alive for the frame that's using it.
    private var drawn = Hooks()
    private var life: MapLife? { drawn.life }
    private var gates: WarpGateRig? { drawn.gates }
    private var doors: MapDoors? { drawn.doors }
    private var gantry: WorkoutGantryRig? { drawn.gantry }
    private var viewLandscape: Bool { drawn.landscape }
    private var viewAspect: Float { drawn.aspect }
    /// How far inside an indoor stretch of the theme's zones the watched rider is, and its ceiling's height and the
    /// width between its walls there (the camera keeps inside them).
    private var indoor: (weight: Float, ceiling: Float, width: Float) = (0, 6, 14)
    let opponents: [RiderNode]
    let state: Mutex<FrameState>
    /// Where the camera is, for the main thread's streaming and lamp picking.
    let tagOut = Mutex(NameTagFrame())
    /// The camera's next colour grade and its table, from the main thread by way of the GPU (put on with the next frame).
    let gradeIn = Mutex<(grade: PostGrade, table: GradeTable.Made?)?>(nil)
    /// The grade's share of the sky's bloom (set before the first frame, then the render thread's alone).
    var bloom: Float = 1
    var glowsByDay = true
    let cameraOut = Mutex<(pos: SIMD3<Float>, forward: SIMD3<Float>)>((.zero, SIMD3(0, 0, -1)))
    /// Where you are on the road, for the main thread (a video board says "you are here" as you pass it).
    let riderOut = Mutex<SIMD3<Float>>(.zero)

    private let youLane: Float
    /// The others' places across the road in a solo ride: a bunch round you, who hold your line (`youLane`).
    private var bunch = RidingBunch()
    private var smooth: [Double]
    private var lastTime: Double = 0
    private var cameraRig = RideCameraRig()
    /// The time things are drawn at, in even steps, and how long you've been riding (seconds, to a minute).
    private var clock = FrameClock()
    private var ridden: Float = 0
    private var lean: Float = 0
    /// Eased side-camera distance in a cutting.
    private var sideOut: Float = 5.25
    private var fovBoost: Float = 0
    private var lastFov: CGFloat = 0
    private var lastLampsVersion = -1

    /// The chase camera's view in landscape, top to bottom (degrees): about 78° from side to side, but no more than 48°
    /// top to bottom: 41° on a phone (78° across), 48° on an iPad (about 61° across). A fixed 56° top to bottom is
    /// about 100° across on a phone: everything ahead shrinks away, and a climb's rise with it. `-bikar-fov <degrees>`
    /// holds it at that, for comparisons.
    static func landscapeFov(aspect: Float) -> Float {
        if let held = fixedFov { return held }
        let across: Float = 78 * .pi / 180
        let tall = 2 * atan(tan(across / 2) / max(aspect, 1)) * 180 / .pi
        return min(tall, 48)
    }
    /// The view side to side on a screen held upright (degrees): at most 66°, so the rider and what's beside the road
    /// aren't lost in a tall picture of bare tarmac, and less on a very tall view, so the top and bottom don't stretch.
    /// The manual FoV override holds in both orientations.
    static func portraitFov(aspect: Float) -> Float {
        if let held = fixedFov { return held }
        let tall: Float = 100 * .pi / 180
        return min(66, 2 * atan(tan(tall / 2) / max(aspect, 1)) * 180 / .pi)
    }

    /// The ride's view as it is this frame (degrees), a little wider at speed: top to bottom on its side, side to side upright.
    private var rideFov: Float {
        (viewLandscape ? Self.landscapeFov(aspect: viewAspect) : Self.portraitFov(aspect: viewAspect)) * (1 + 0.12 * fovBoost)
    }
    /// The tangent of half its angle top to bottom, whichever way the screen is held.
    private var rideHalfTall: Float { tan(rideFov * .pi / 360) * (viewLandscape ? 1 : viewAspect) }

    private static let fixedFov: Float? = LaunchFlags.value("-bikar-fov").flatMap(Float.init).map { min(max($0, 20), 90) }
    private let frameCount = Atomic<Int>(0)
    private var fpsWindowStart: Double = 0
    private var fpsFrames = 0
    private var late60 = 0, late120 = 0
    private let unevenOut = Atomic<Bool>(false)
    var unevenFrames: Bool { unevenOut.load(ordering: .relaxed) }
    private let fpsOut = Atomic<Int>(0)
    var framesPerSecond: Int { fpsOut.load(ordering: .relaxed) }
    /// The longest time between two frames this second, for `SceneFrameMeter`.
    private var meterWorst: Double = 0

    init(world: WorldModel, mats: WorldMaterials, sky: SkyRig, lights: RiderLights, cameraNode: SCNNode, you: RiderNode, opponents: [RiderNode],
         youLane: Float, initial: FrameState) {
        self.world = world
        self.mats = mats
        self.sky = sky
        self.lights = lights
        self.cameraNode = cameraNode
        self.you = you
        self.opponents = opponents
        self.youLane = youLane
        smooth = [Double](repeating: .nan, count: opponents.count + 1)
        state = Mutex(initial)
    }

    nonisolated func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
        // Drawing is the one thing here that must never wait: ask for the fast cores every frame (SceneKit's own
        // queue otherwise drifts onto the efficiency cores when the load looks light).
        if Self.fastCores { pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0) }
        if LaunchFlags.perf { pace(begin: true) }
        frame(time)
    }

    nonisolated func renderer(_ renderer: any SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
        if LaunchFlags.perf { pace(begin: false) }
    }

    /// `-bikar-off fastcores` leaves the render thread's priority alone (for comparing on a device).
    private static let fastCores = !GraphicsProfile.off("fastcores")

    // For `-bikar-perf`: how evenly frames arrive and how long each takes to draw (render thread only).
    private var crowdFocus = CrowdFocus()
    /// `GraphicsProfile.coverReach`.
    var coverReach = SIMD2<Float>(1e6, 2e6)
    private var gravelTurn = 0
    private var onMars = false
    private var paceLast: Double = 0, paceStart: Double = 0, paceReport: Double = 0
    private var paceFrames = 0, paceLate = 0, paceVeryLate = 0
    private var paceDrawSum: Double = 0, paceDrawMax: Double = 0, paceGapMax: Double = 0

    /// How far apart SceneKit says frames are, and how far things were moved on: each one's most and least (seconds).
    private var paceTimes = SIMD2(1.0, 0), paceMoves = SIMD2(1.0, 0)

    private func pace(begin: Bool) {
        let now = CACurrentMediaTime()
        if begin {
            if paceLast > 0 {
                let gap = now - paceLast
                paceFrames += 1
                if gap > 0.025 { paceLate += 1 }
                if gap > 0.042 { paceVeryLate += 1 }
                paceGapMax = max(paceGapMax, gap)
            }
            paceLast = now
            paceStart = now
        } else {
            let draw = now - paceStart
            paceDrawSum += draw
            paceDrawMax = max(paceDrawMax, draw)
            if now - paceReport > 5, paceFrames > 0 {
                print(String(format: "[pace] %d frames: %d late (>25 ms), %d very late (>42 ms), longest gap %.0f ms; drawing %.1f ms average, %.1f ms longest; qos %d; times %.1f to %.1f ms apart, moved on %.1f to %.1f ms",
                             paceFrames, paceLate, paceVeryLate, paceGapMax * 1000, paceDrawSum / Double(paceFrames) * 1000, paceDrawMax * 1000,
                             Int(qos_class_self().rawValue), paceTimes.x * 1000, paceTimes.y * 1000, paceMoves.x * 1000, paceMoves.y * 1000))
                (paceTimes, paceMoves) = (SIMD2(1, 0), SIMD2(1, 0))
                paceReport = now
                paceFrames = 0; paceLate = 0; paceVeryLate = 0; paceDrawSum = 0; paceDrawMax = 0; paceGapMax = 0
            }
        }
    }

    /// Rider position for drawing: carried forward at the rider's speed between engine ticks, and eased
    /// onto each new tick so a tick never shows as a jump.
    private func smoothed(_ i: Int, _ f: RiderFrame, now: Double, dt: Double, _ s: FrameState) -> Double {
        let total = s.course.totalLength
        let target = s.running ? min(f.distance + f.speed * (now - s.tickUptime).clamped(0, 0.3), total) : f.distance
        var d = smooth[i]
        if d.isNaN || abs(target - d) > 25 {
            d = target
        } else {
            if s.running { d += f.speed * dt }
            d += (target - d) * (1 - exp(-dt * 7))
        }
        smooth[i] = d
        return d
    }

    /// The way a rider `lane` metres off the middle goes at `d` metres along the course (`here`, its frame there).
    private func forward(_ d: Double, _ here: RouteMap.Frame, lane: Float, _ s: FrameState) -> SIMD3<Float> {
        RouteMap.forward(lane: lane, back: world.route.frame(d - 0.5, in: s.course), here: here, on: world.route.frame(d + 0.5, in: s.course))
    }

    /// The same, `s` metres along a road.
    private func forward(line: Int, s: Double, _ here: RouteMap.Frame, lane: Float) -> SIMD3<Float> {
        RouteMap.forward(lane: lane, back: world.route.frame(line: line, s: s - 0.5), here: here, on: world.route.frame(line: line, s: s + 0.5))
    }

    /// Where an opponent is drawn: on the course, or riding back up the wrong branch after a fork.
    private func place(_ f: RiderFrame, _ d: Double, lane: Float, _ s: FrameState) -> (pos: SIMD3<Float>, forward: SIMD3<Float>) {
        if let ww = f.wrongWay, d < ww.junction {
            let sd = ww.baseJunction + (ww.junction - d)
            let line = world.route.main
            let p = line.point(sd)
            let fwd2 = -line.direction(sd)
            let r = SIMD2(-fwd2.y, fwd2.x)
            return (p + SIMD3(r.x, 0, r.y) * abs(lane), simd_normalize(SIMD3(fwd2.x, 0, fwd2.y)))
        }
        let fr = world.route.frame(d, in: s.course)
        return (fr.pos + fr.right * lane, forward(d, fr, lane: lane, s))
    }

    /// The roads' curves ahead of the riders (`Cornering`), and which way the forks went when they were worked out.
    private let bends = RoadBends()
    private var taken = 0

    /// The road's way along the ground at a distance along the course, or along a road.
    private func heading(_ s: FrameState) -> RoadBends.Heading {
        { [world] d in
            let p = world.route.place(d, in: s.course)
            return world.route.line(p.line).direction(p.s)
        }
    }
    private func heading(line: Int) -> RoadBends.Heading {
        { [world] x in
            let f = world.route.frame(line: line, s: x).forward, d = SIMD2(f.x, f.z), l = simd_length(d)
            return l > 1e-4 ? d / l : SIMD2(0, -1)
        }
    }

    /// A rider's line through a bend, within their share of the road: how far over (metres, + right), and the way it's
    /// going across for each metre on. Only where they're drawn: the race, and who shelters whom, go by their lanes.
    private func line(at d: Double, gap: Double, road: Int = -1, _ heading: RoadBends.Heading) -> (across: Float, slope: Float) {
        let l = bends.line(at: d, road: road, heading), k = Cornering.reach(gap: Float(abs(gap)))
        return (l.across * k, l.slope * k)
    }

    private func frame(_ time: Double) {
        let gap = max(0, time - lastTime)
        if lastTime > 0 {
            meterWorst = max(meterWorst, gap)
            if gap > 0.025 { late60 += 1 }
            if gap > 0.0125 { late120 += 1 }
        } else {
            fpsWindowStart = time
        }
        lastTime = time
        fpsFrames += 1
        if time - fpsWindowStart >= 1 {
            let rate = Int((Double(fpsFrames) / (time - fpsWindowStart)).rounded())
            fpsOut.store(rate, ordering: .relaxed)
            // Ignore isolated spikes. Repeated missed refreshes matter even
            // when the average is high, especially at 120 Hz.
            let misses = rate > 90 ? late120 : late60
            unevenOut.store(misses >= 3 && misses * 20 >= fpsFrames, ordering: .relaxed)
            late60 = 0
            late120 = 0
            SceneFrameMeter.note(frames: fpsFrames, seconds: time - fpsWindowStart, worst: meterWorst)
            meterWorst = 0
            fpsFrames = 0
            fpsWindowStart = time
        }
        let s = state.withLock { $0 }
        drawn = hooks.withLock { $0 }
        // (SceneKit's time is the device's uptime; were it ever another clock's, uptime it is.)
        let uptime = ProcessInfo.processInfo.systemUptime
        let dt = clock.tick(abs(time - uptime) < 0.25 ? time : uptime, step: 1 / Double(max(drawn.framesPerSecond, 1)))
        let now = clock.now
        if LaunchFlags.perf {
            paceTimes = SIMD2(min(paceTimes.x, gap), max(paceTimes.y, gap))
            paceMoves = SIMD2(min(paceMoves.x, dt), max(paceMoves.y, dt))
        }
        if s.running, s.you.speed > 0.5 { ridden = min(ridden + Float(dt), 60) }
        let route = world.route
        let moving = s.running

        if let line = s.you.line {
            frameExplicit(s, line: line, now: now, dt: dt)
            return
        }
        let d = smoothed(0, s.you, now: now, dt: dt, s)
        let yf = route.frame(d, in: s.course)

        // The bunch (`RidingBunch`): shoulder to shoulder when it's big, on each other's wheels when it's strung out,
        // never through anyone. You hold your line and they ride round you, each on a line of their own.
        let shown = opponents.indices.filter { $0 < s.bots.count }
        var botD = [Double](repeating: 0, count: opponents.count)
        for i in shown { botD[i] = smoothed(i + 1, s.bots[i], now: now, dt: dt, s) }
        bunch.ride(you: .init(along: d, speed: s.you.speed), at: youLane, others: shown.map { i in
                       .init(along: botD[i], speed: s.bots[i].speed, home: s.bots[i].offYourLine.map { youLane + $0 })
                   },
                   grade: s.course.grade(at: d), moving: moving, dt: dt)
        let ways = s.course.forks.reduce(into: 0) { $0 = $0 &* 3 &+ ($1.tookAlt == true ? 2 : 1) }
        if ways != taken { taken = ways; bends.forget() }
        let heading = heading(s)
        // You hold your lane through a bend, in the middle of the picture (`Cornering.reach`): it's the others who swing wide and cut in.
        let round = line(at: d, gap: 0, heading), at = youLane + round.across
        let yourWay = simd_normalize(forward(d, yf, lane: at, s) + yf.right * round.slope)
        let yourBend = bends.bend(at: d, lane: at, speed: Float(s.heldAt ?? s.you.speed), most: you.most, heading)
        if let held = s.heldAt {
            you.hold(position: yf.pos + yf.right * at, forward: yourWay, speed: held, bend: yourBend, who: 0, sprint: LaunchFlags.sprint)
        } else {
            you.ride(position: yf.pos + yf.right * at, forward: yourWay,
                     speed: moving ? s.you.speed : 0, cadence: moving ? s.you.cadence : 0, dt: dt, footDown: s.you.footDown, bend: yourBend, sprint: s.you.sprint)
        }
        for (n, i) in shown.enumerated() {
            let b = s.bots[i]
            let wrong = b.wrongWay != nil, round = wrong ? (across: 0, slope: 0) : line(at: botD[i], gap: botD[i] - d, heading)
            let lane = bunch.lines[n].across + round.across
            let cadence: Double? = moving && b.speed > 0.5 ? nil : 0
            let p = place(b, botD[i], lane: lane, s)
            let steer = wrong ? 0 : Self.steering(across: bunch.lines[n].drift, speed: b.speed) + round.slope
            let bend = wrong ? nil : bends.bend(at: botD[i], lane: lane, speed: Float(s.heldAt ?? (moving ? b.speed : 0)), most: opponents[i].most,
                                                early: 0.4 * (opponents[i].pose.style - 1), heading)
            let way = simd_normalize(p.forward + SIMD3(-p.forward.z, 0, p.forward.x) * steer)
            if let held = s.heldAt {
                opponents[i].hold(position: p.pos, forward: way, speed: held, bend: bend ?? .init(), who: Int32(truncatingIfNeeded: i + 1), sprint: LaunchFlags.sprint)
            } else {
                opponents[i].ride(position: p.pos, forward: way, speed: moving ? b.speed : 0, cadence: cadence, dt: dt, footDown: b.footDown, road: p.forward, bend: bend, sprint: b.sprint)
            }
            if opponents[i].poolShown {
                let reach = RiderNode.poolReach
                func on(_ m: Double) -> SIMD3<Float> {
                    let over = wrong ? 0 : line(at: botD[i] + m, gap: botD[i] - d, heading).across
                    return place(b, botD[i] + m, lane: bunch.lines[n].across + over, s).pos
                }
                opponents[i].layPool(near: on(reach.near), far: on(reach.far))
            }
        }

        // Camera.
        let placed = route.place(d, in: s.course)
        setIndoor(placed)
        let (cam, look) = camera(s.camera, yf: yf, track: { route.frame(d + $0, in: s.course) }, now: now, dt: dt,
                                 moving: moving, speed: s.you.speed, lane: youLane)
        finishFrame(s, cam: cam, look: look, yf: yf, placed: placed, now: now, dt: dt)
    }

    // MARK: Multiplayer frames

    private var smoothS: [Double] = []
    private var smoothLine: [Int] = []
    private var smoothWho: [Int] = []
    private var smoothAcross: [Float] = []

    /// A rider placed explicitly on a road: carried forward at their speed between ticks and eased onto
    /// each new tick, like `smoothed`, but along their own road.
    /// `moving`: carry them on between ticks (you, only while you're riding; everyone else rides on regardless).
    /// `placed`: put straight there this frame rather than eased (new to the node, another road, or far off).
    private func smoothedS(_ i: Int, _ f: RiderFrame, line: Int, now: Double, dt: Double, _ st: FrameState, moving: Bool) -> (s: Double, placed: Bool) {
        if smoothS.count <= i {
            smoothS += [Double](repeating: .nan, count: i + 1 - smoothS.count)
            smoothLine += [Int](repeating: -99, count: i + 1 - smoothLine.count)
            smoothWho += [Int](repeating: 0, count: i + 1 - smoothWho.count)
        }
        let target = moving ? f.s + f.speed * (now - st.tickUptime).clamped(0, 0.3) : f.s
        var v = smoothS[i]
        let placed = v.isNaN || smoothLine[i] != line || smoothWho[i] != f.who || abs(target - v) > 25
        if placed {
            v = target
        } else {
            if moving { v += f.speed * dt }
            v += (target - v) * (1 - exp(-dt * 7))
        }
        smoothS[i] = v
        smoothLine[i] = line
        smoothWho[i] = f.who
        return (v, placed)
    }

    /// How far a rider's turned towards where they're moving across the road (the slope of their path), coming in from
    /// walking pace so nobody turns all at once as they start.
    private static func steering(across drift: Float, speed: Double) -> Float {
        guard speed > 1 else { return 0 }
        return (drift / Float(speed)).clamped(-0.25, 0.25) * min(Float(speed - 1) / 2, 1)
    }

    /// How far across the road another rider is drawn: eased onto where the network says, as `smoothedS` eases them
    /// along it. Their place across arrives a few times a second, and drawn as it comes, a bunch shuffling across the
    /// road would hop sideways at every update. Also how fast they're moving across (m/s), to steer them into it.
    private func smoothedAcross(_ i: Int, _ target: Float, placed: Bool, dt: Double) -> (across: Float, drift: Float) {
        if smoothAcross.count <= i { smoothAcross += [Float](repeating: .nan, count: i + 1 - smoothAcross.count) }
        let was = smoothAcross[i]
        guard !placed, !was.isNaN, abs(target - was) < 4, dt > 0 else {
            smoothAcross[i] = target
            return (target, 0)
        }
        let v = was + (target - was) * Float(1 - exp(-dt / 0.3))
        smoothAcross[i] = v
        return (v, (v - was) / Float(dt))
    }

    private func frameExplicit(_ s: FrameState, line: Int, now: Double, dt: Double) {
        let route = world.route
        let moving = s.running
        let yp = smoothedS(0, s.you, line: line, now: now, dt: dt, s, moving: moving)
        let ys = yp.s
        let yf = route.frame(line: line, s: ys)
        // Eased between ticks, as the others are.
        let yours = smoothedAcross(0, s.you.lane ?? youLane, placed: yp.placed, dt: dt)
        let yourLane = yours.across
        let steer = Self.steering(across: yours.drift, speed: s.you.speed)
        let yourWay = heading(line: line), round = self.line(at: ys, gap: 0, road: line, yourWay), at = yourLane + round.across
        you.ride(position: yf.pos + yf.right * at, forward: simd_normalize(forward(line: line, s: ys, yf, lane: at) + yf.right * (steer + round.slope)),
                 speed: moving ? s.you.speed : 0, cadence: moving ? s.you.cadence : 0, dt: dt, footDown: s.you.footDown,
                 bend: bends.bend(at: ys, lane: at, speed: Float(s.you.speed), most: you.most, road: line, yourWay), sprint: s.you.sprint)
        for i in opponents.indices {
            guard i < s.bots.count, s.bots[i].visible, let l = s.bots[i].line else {
                opponents[i].root.isHidden = true
                continue
            }
            let b = s.bots[i]
            opponents[i].root.isHidden = false
            // Others ride on while you're stopped: they don't freeze mid-stroke because you have.
            let bs = smoothedS(i + 1, b, line: l, now: now, dt: dt, s, moving: true)
            let f = route.frame(line: l, s: bs.s)
            let cadence: Double? = b.speed > 0.5 && !b.footDown ? (b.cadence > 0 ? b.cadence : nil) : 0
            let across = smoothedAcross(i + 1, b.lane ?? 0, placed: bs.placed, dt: dt)
            // Moving across the road, they steer into it (a little: a lane change, not a turn).
            let drift = Self.steering(across: across.drift, speed: b.speed)
            let way = heading(line: l), gap = l == line ? bs.s - ys : 100, round = self.line(at: bs.s, gap: gap, road: l, way)
            let at = across.across + round.across
            opponents[i].ride(position: f.pos + f.right * at, forward: simd_normalize(forward(line: l, s: bs.s, f, lane: at) + f.right * (drift + round.slope)),
                              speed: b.speed, cadence: cadence, dt: dt, footDown: b.footDown,
                              bend: bends.bend(at: bs.s, lane: at, speed: Float(b.speed), most: opponents[i].most, early: 0.4 * (opponents[i].pose.style - 1), road: l, way), sprint: b.sprint)
            if opponents[i].poolShown {
                let reach = RiderNode.poolReach
                let n = route.frame(line: l, s: bs.s + reach.near), fa = route.frame(line: l, s: bs.s + reach.far)
                opponents[i].layPool(near: n.pos + n.right * (across.across + self.line(at: bs.s + reach.near, gap: gap, road: l, way).across),
                                     far: fa.pos + fa.right * (across.across + self.line(at: bs.s + reach.far, gap: gap, road: l, way).across))
            }
            opponents[i].setReserve(b.reserve)
        }
        let placed = (line: line, s: line < 0 ? ys.truncatingRemainder(dividingBy: max(route.main.length, 1)) : ys)
        setIndoor(placed)
        let (cam, look) = camera(s.camera, yf: yf, track: { route.frame(line: line, s: ys + $0) }, now: now, dt: dt,
                                 moving: moving, speed: s.you.speed, lane: yourLane)
        finishFrame(s, cam: cam, look: look, yf: yf, placed: placed, now: now, dt: dt)
    }

    /// How far inside the theme's indoor stretches the watched rider is (`indoor`).
    private func setIndoor(_ p: (line: Int, s: Double)) {
        guard let zones = world.zones else { return }
        let i = zones.indoors(zones.weights(at: world.lapS(line: p.line, s: p.s)))
        indoor = (Float(i.weight), Float(i.ceiling), Float(i.width))
    }

    private func finishFrame(_ s: FrameState, cam: SIMD3<Float>, look: SIMD3<Float>, yf: (pos: SIMD3<Float>, forward: SIMD3<Float>, right: SIMD3<Float>),
                             placed: (line: Int, s: Double), now: Double, dt: Double) {
        cameraNode.simdPosition = cam
        let forward = simd_normalize(look - cam)
        let street = s.camera.street
        let up = simd_quatf(angle: s.camera.mode == .chase && !street ? lean : 0, axis: forward).act(SIMD3(0, 1, 0))
        cameraNode.simdLook(at: look, up: up, localFront: SIMD3(0, 0, -1))
        if you.root.isHidden != street { you.root.isHidden = street }
        if let c = cameraNode.camera {
            // Street View zooms by narrowing the view (a pinch), as a camera would.
            let fov = s.camera.free.map { CGFloat($0.fov) } ?? (street ? CGFloat(min(max((viewLandscape ? 60 : 80) * s.camera.zoom, 18), 100))
                : CGFloat(rideFov))
            if abs(fov - lastFov) > 0.05 || c.projectionDirection != (viewLandscape ? .vertical : .horizontal) {
                lastFov = fov
                c.projectionDirection = viewLandscape ? .vertical : .horizontal
                c.fieldOfView = fov
            }
        }
        cameraOut.withLock { $0 = (cam, forward) }
        riderOut.withLock { $0 = yf.pos }
        // A workout's gantry, where the ride says its next stage begins: on the course, or on a road with others.
        if let gantry {
            let route = world.route, course = s.course
            gantry.update(s.gantry, place: { g in g.line.map { route.frame(line: $0, s: g.s) } ?? route.frame(g.distance, in: course) },
                          camera: cam, dt: dt)
        }

        // Dust on gravel: one rider a frame is asked what road they're on, each every second or so.
        if you.hasDust {
            gravelTurn = (gravelTurn + 1) % max((opponents.count + 1) * 4, 1)
            if gravelTurn <= opponents.count {
                let r = gravelTurn == 0 ? you : opponents[gravelTurn - 1]
                let p = r.root.simdPosition
                r.onGravel = !r.root.isHidden && (onMars || world.roadSurface(at: SIMD2(p.x, p.z), height: p.y) == .gravel)
                r.dustier = onMars
            }
        }
        let focus = street || s.camera.free != nil ? nil : you.root.simdPosition + SIMD3<Float>(0, 1.1, 0)
        let range = max(3.5, focus.map { simd_distance(cam, $0) + 2 } ?? 0)
        let player = you.root.simdPosition
        crowdFocus.begin()
        let viewMatrix = cameraNode.simdWorldTransform.inverse
        let frameUp = cameraNode.simdWorldUp
        let far = Float(cameraNode.camera?.zFar ?? 0)
        var tags = NameTagFrame(fov: lastFov)
        if !LaunchFlags.clean { tags.labels.reserveCapacity(opponents.count) }
        for (slot, o) in opponents.enumerated() {
            let bike = o.root.simdPosition
            let visible = slot < s.bots.count && !o.root.isHidden
            if visible {
                crowdFocus.consider(slot: slot, at: bike, player: player)
            }
            let dd = simd_distance(bike, cam)
            o.setCameraDistance(dd)   // the rider's level of detail
            var alpha = dd < range ? RideCameraRig.opponentOpacity(eye: cam, focus: focus, bike: bike,
                orientation: o.leaned, distance: dd) : 1
            let framed = dd >= range || focus == nil
                || RideCameraRig.framed(eye: cam, forward: forward, up: frameUp, bike: bike, halfTall: rideHalfTall, shown: o.framed)
            alpha = min(alpha, o.fadeFramed(framed, dt: dt))
            o.setCameraOpacity(CGFloat(alpha))
            let fade = CGFloat(min(max((dd - 5) / 4, 0), 1)) * (o.tagOnOverlay ? CGFloat(alpha) : 1)
            if abs(o.tagFade - fade) > 0.01 { o.tagFade = fade }
            if visible && !LaunchFlags.clean && fade > 0.01 && o.tagOnOverlay {
                let anchor = o.root.simdWorldTransform * SIMD4(0, o.tagHeight, 0, 1)
                let p = viewMatrix * anchor
                if p.z < -0.3 && p.z > -far {
                    tags.labels.append(.init(slot: slot, centre: SIMD3(p.x, p.y, p.z), opacity: Float(fade)))
                }
            }
        }
        tagOut.withLock { swap(&$0, &tags) }

        // The day moving on: the picture's finish, and the new sky onto the materials, the riders' lights and the camera's bloom.
        if let next = gradeIn.withLock({ n in defer { n = nil }; return n }), let c = cameraNode.camera {
            next.grade.put(on: c, table: next.table?.texture)
            bloom = Float(next.grade.look.bloom)
        }
        if let a = mats.takeSky() {
            lights.apply(a)
            sky.setAtmosphere(a)
            if let c = cameraNode.camera, c.wantsHDR {
                PostGrade.glow(a, share: bloom, byDay: glowsByDay, on: c)
            }
        }

        let weights = world.biomeWeights(line: placed.line, s: placed.s)
        let biome = world.dominant(weights)
        onMars = biome == .mars   // (the riders round you are in the same country: their dust follows yours)
        life?.update(now: now, you: yf.pos)
        // Everyone dressed for the world they're riding in: a pressure suit past the gate to Mars, a light-cycle past
        // the Neon Quarter's, both looks cut at the gate while riding through it.
        dressForWorlds(s, placed: placed, now: now)
        // The bunch and the replay can move you off the preferred lane.
        // Attach both light sources to the position actually drawn.
        let bike = you.root.simdPosition
        trail.update(position: bike, forward: yf.forward, active: biome == .grid && !street,
                     speed: s.running ? Float(s.you.speed) : 0, now: now, dt: Float(dt))
        // Snow country, or high in the Alps: rain falls as snow from well below the snowline.
        let snowy = biome == .snow || (biome == .alpine && yf.pos.y > world.snowline - 260)
        // Indoors there's no weather.
        // (Nor rain on Mars, on a ride that only crosses it: its sky has the storm's dust.)
        sky.shelter(indoor.weight > 0.5 || (onMars && !world.plan.isMars))
        var flash = sky.update(camera: cam, forward: forward, snowy: snowy, now: now)
        // A map's gate flashes as you go through it.
        if let g = gates?.flash(now: now), g > flash { flash = g }
        // The map's doors open as anyone comes near.
        if let doors {
            var at = [you.root.simdPosition]
            for o in opponents where !o.root.isHidden { at.append(o.root.simdPosition) }
            doors.update(riders: at, dt: dt)
        }
        // From your bike, in your lane (from the road's centre line, the beam would light the middle of the road, not
        // what's in front of you).
        let headPos = bike + SIMD3(0, 1.2, 0) + yf.forward * 0.6 - yf.right * sin(you.cornerLean)
        let lampsChanged = s.lampsVersion != lastLampsVersion
        lastLampsVersion = s.lampsVersion
        var tails: [NightSmear] = []
        if s.smearLevel > 0 {
            for (i, r) in ([you] + opponents).enumerated() where i < s.tails.count && (i == 0 || (i <= s.bots.count && !r.root.isHidden)) {
                // A light-cycle carries no lamps (`RiderNode.lamps`): it lights the road behind it in its own colour, a pool of
                // its own from where its back wheel stands (`half` under 0: how far it reaches).
                let bike = r.root.simdPosition, front = r.root.simdWorldFront
                tails.append(r.lamps.isHidden ? NightSmear(at: bike - front * 0.7, colour: s.tails[i], half: -1.9)
                             : NightSmear(at: bike + SIMD3(0, 0.82, 0) - front * 0.36, colour: SIMD3(1.3, 0.05, 0.03), half: 0.07))
            }
        }
        mats.update(head: headPos, dir: simd_normalize(yf.forward - SIMD3(0, 0.08, 0)), lamps: s.lamps, smears: s.smears, tails: tails, smearLevel: s.smearLevel, flash: flash,
                    lampsChanged: lampsChanged, neonWeight: weights[Biome.grid.rawValue],
                    field: crowdFocus.targets(player: player, dt: dt), camera: cam, coverReach: coverReach)
    }

    /// The camera for the chosen view, then your own orbit, tilt and zoom on top of it.
    private func camera(_ ctl: CameraControl, yf: (pos: SIMD3<Float>, forward: SIMD3<Float>, right: SIMD3<Float>),
                        track: (Double) -> (pos: SIMD3<Float>, forward: SIMD3<Float>, right: SIMD3<Float>),
                        now: Double, dt: Double, moving: Bool, speed: Double, lane: Float? = nil) -> (SIMD3<Float>, SIMD3<Float>) {
        var youLane = lane ?? self.youLane
        var cam: SIMD3<Float>, look: SIMD3<Float>
        var rider = yf.pos + yf.right * youLane
        if ctl.street || ctl.free != nil {
            cameraRig = RideCameraRig()
            lean = 0
            fovBoost = 0
        } else if cameraRig.begin(ctl.mode, rider: rider) {
            lean = 0
            sideOut = 5.25
        }
        // A camera placed by hand (Bikar Maps' Street View) goes exactly where it's put.
        if let free = ctl.free { return (free.eye, free.look) }
        if ctl.street {
            // Street View: a rider's eyes in their lane, facing up the road; dragging turns the head all the way round
            // (drag right and the world follows the pointer, so you look left) and up or down.
            let eye = yf.pos + yf.right * youLane + SIMD3(0, 1.55, 0)
            var ahead = SIMD3<Float>(yf.forward.x, 0, yf.forward.z)
            ahead = simd_length(ahead) > 1e-4 ? simd_normalize(ahead) : SIMD3(0, 0, -1)
            let turned = simd_quatf(angle: -ctl.yaw, axis: SIMD3(0, 1, 0)).act(ahead)
            let side = simd_normalize(simd_cross(turned, SIMD3(0, 1, 0)))
            let dir = simd_quatf(angle: ctl.pitch, axis: side).act(turned)
            return (eye, eye + dir * 20)
        }
        // The side view keeps its distance from the rider; the others hold steady while they move across the road.
        if ctl.mode != .side {
            youLane = cameraRig.lane(youLane, slack: min(ctl.zoom, 1), dt: dt)
            rider = yf.pos + yf.right * youLane
        }
        let boostTarget = moving && !ctl.calm ? sstep(5, 16, Float(speed)) : 0
        fovBoost += (boostTarget - fovBoost) * Float(1 - exp(-dt * 1.5))
        let modeName: String? = switch ctl.mode {
        case .chase: nil
        case .front: "front"
        case .side: "sidev"
        case .above: "above"
        }
        if let view = LaunchFlags.camera, view.hasPrefix("view:") {
            // A map survey's own view (`LaunchFlags.surveyCamera`), never under the ground.
            let v = view.dropFirst(5).split(separator: ",").compactMap { Float($0) }
            if v.count == 6 {
                func at(_ r: Float, _ u: Float, _ f: Float) -> SIMD3<Float> { yf.pos + yf.right * r + SIMD3(0, u, 0) + yf.forward * f }
                var eye = at(v[0], v[1], v[2])
                eye.y = max(eye.y, world.ground(eye.x, eye.z).h + 1.2)
                return (eye, at(v[3], v[4], v[5]))
            }
        }
        switch LaunchFlags.camera ?? modeName {
        case "high":
            cam = yf.pos - yf.forward * 70 + SIMD3(0, 75, 0)
            look = yf.pos + yf.forward * 140
        case "side":
            cam = yf.pos + yf.right * 6 + SIMD3(0, 2.2, 0) - yf.forward * 3
            look = yf.pos - yf.right * 60 + SIMD3(0, 4, 0) + yf.forward * 20
        case "rside":
            cam = yf.pos - yf.right * 6 + SIMD3(0, 2.2, 0) - yf.forward * 3
            look = yf.pos + yf.right * 60 + SIMD3(0, 4, 0) + yf.forward * 20
        case "back":
            cam = yf.pos + yf.forward * 9 + SIMD3(0, 2.2, 0)
            look = yf.pos - yf.forward * 30 + SIMD3(0, 1, 0)
        case "crowd", "crowdclose":
            // Screenshots (`-bikar-cam crowd`): the crowd on your right, from the road at a standing person's eye height,
            // a few metres off; `crowdclose`, from the kerb, a couple of metres from the front row.
            let close = LaunchFlags.camera == "crowdclose"
            cam = yf.pos + yf.right * (close ? 4.2 : 0.8) + SIMD3(0, 1.6, 0) - yf.forward * (close ? 0 : 2)
            look = yf.pos + yf.right * 7.5 + SIMD3(0, 1.45, 0) + yf.forward * (close ? 1.5 : 7)
        case "front":
            let next = track(7.5)
            let future = next.pos + next.right * youLane
            let target = RideCameraRig.bearing(future - rider, tangent: yf.forward, limit: 0.65)
            let f = cameraRig.heading(target, dt: dt)
            cam = rider + f * 7.5 + SIMD3(0, 1.7 + (future.y - rider.y).clamped(-1, 1.6), 0)
            look = rider + SIMD3(0, 1.0, 0)
        case "sidev":
            func bank(_ side: Float) -> Float {
                // Only a bank beside this road can force a change of side: distant hills, the opposite lane of a
                // hairpin and the Neon skyline would otherwise send the camera across a perfectly flat road.
                if world.plan.biomes == [.grid] { return 0 }
                let p = yf.pos + yf.right * ((RouteMap.halfWidth + 1) * side)
                return max(0, world.ground(p.x, p.z).h - yf.pos.y)
            }
            let right = bank(1), left = bank(-1)
            let angle = cameraRig.sideOffset(rightBank: right, leftBank: left, dt: dt)
            let f = cameraRig.heading(RideCameraRig.bearing(yf.forward, tangent: yf.forward, limit: 0), dt: dt)
            let out = SIMD3(-f.z, 0, f.x) * sin(angle) - f * cos(angle)
            let reach: Float = 5.25
            let boom = cameraRig.sideBoom(out, right: yf.right, lane: youLane, reach: reach, dt: dt)
            var clear: Float = 3.5
            while clear < reach {
                let p = rider + boom * (min(reach, clear + 0.5) / reach)
                if world.ground(p.x, p.z).h >= rider.y + 0.9 { break }
                clear += 0.5
            }
            sideOut += (min(clear, reach) - sideOut) * Float(1 - exp(-dt * 4))
            cam = rider + boom * (min(sideOut, clear) / reach) + SIMD3(0, 1.6, 0)
            cam.y = max(cam.y, world.ground(cam.x, cam.z).h + 1.2)
            look = rider + SIMD3(0, 1.1, 0) + f * 0.42
        case "above":
            let back = track(-18)
            let behind = back.pos + back.right * youLane
            let target = RideCameraRig.bearing(rider - behind, tangent: yf.forward, limit: 0.95)
            let f = cameraRig.heading(target, dt: dt)
            cam = rider - f * 18 + SIMD3(0, 14 + (behind.y - rider.y).clamped(-3, 4), 0)
            look = rider + f * 5
        case "sight" where life?.hasSight == true, "sightclose" where life?.hasSight == true:
            // Screenshots (`-bikar-sight <name>`): looking at one of the map's moving or turning things.
            let v = life!.view(from: yf.pos, close: LaunchFlags.camera == "sightclose", world: world)!
            cam = v.cam
            look = v.look
        case "junction":
            // Screenshots (`-bikar-cam junction`): the junction nearest you (RoadJunctions), from above and behind along the
            // road with the right of way; `-bikar-junction <n>` the nth nearest instead.
            let n = LaunchFlags.value("-bikar-junction").flatMap(Int.init) ?? 0
            let near = RoadJunctions.of(world).meetings.sorted { simd_distance($0.at, yf.pos) < simd_distance($1.at, yf.pos) }
            if n < near.count {
                let m = near[n], l = world.route.line(m.major)
                let d = l.direction(m.majorS), r = l.right(m.majorS)
                // `-bikar-junction-view back,up,side` (metres) moves the camera: 18, 13 and 5 unless given.
                let v = (LaunchFlags.value("-bikar-junction-view") ?? "").split(separator: ",").compactMap { Float($0) }
                let back = v.count > 0 ? v[0] : 18, up = v.count > 1 ? v[1] : 13, side = v.count > 2 ? v[2] : 5
                cam = m.at - SIMD3(d.x, 0, d.y) * back + SIMD3(r.x, 0, r.y) * side + SIMD3(0, up, 0)
                look = m.at + SIMD3(d.x, 0, d.y) * 3
            } else {
                cam = yf.pos - yf.forward * 12 + SIMD3(0, 11, 0)
                look = yf.pos + yf.forward * 24
            }
        case "screens":
            // Screenshots (`-bikar-cam screens`): the map's video board from across the street, whoever's riding.
            if let site = Landmarks.Site.make(world), let pl = site.placed.first(where: { site.book.landmarks[$0.kind]?.board != nil }) {
                let t = simd_float4x4.place(SIMD3(pl.at.x, pl.y, pl.at.y), yaw: pl.yaw)
                let c = t * SIMD4<Float>(-16, 3.5, 46, 1), l = t * SIMD4<Float>(-11, 15, -2, 1)
                cam = SIMD3(c.x, c.y, c.z)
                look = SIMD3(l.x, l.y, l.z)
            } else {
                cam = yf.pos - yf.forward * 12 + SIMD3(0, 11, 0)
                look = yf.pos + yf.forward * 24
            }
        case "island":
            // Screenshots (`-bikar-cam island`): an island in a lake the ride crosses on a bridge (the Serpentine's), from
            // out on the water, to see it stand out of the lowered water.
            if let pl = Landmarks.Site.make(world)?.placed.first(where: { $0.kind == Landmarks.islandKind && $0.extra.count > 1
                                                                           && world.deepLakes.contains(Int($0.extra[1])) }) {
                let c = SIMD3(pl.at.x, pl.y, pl.at.y)
                cam = c + SIMD3(-62, 8, 24)
                look = c + SIMD3(0, 1.5, 0)
            } else {
                cam = yf.pos - yf.forward * 12 + SIMD3(0, 11, 0)
                look = yf.pos + yf.forward * 24
            }
        case "shore":
            // Screenshots (`-bikar-cam shore`): the edge of the lake nearest you, from the bank, looking along it (LakeShore).
            let banks: [[SIMD2<Float>]] = world.land.map { $0.lakes.map(\.pts) } ?? world.lakes.polys.map(\.pts)
            let here = SIMD2(yf.pos.x, yf.pos.z)
            if let bank = banks.min(by: { a, b in (a.map { simd_distance($0, here) }.min() ?? .infinity) < (b.map { simd_distance($0, here) }.min() ?? .infinity) }),
               let k = bank.indices.min(by: { simd_distance(bank[$0], here) < simd_distance(bank[$1], here) }) {
                let p = bank[k], next = bank[(k + 1) % bank.count]
                let mid = bank.reduce(SIMD2<Float>.zero, +) / Float(bank.count)
                let inward = simd_normalize(mid - p), along = simd_normalize(next - p)
                let at = p + inward * 4 - along * 6
                cam = SIMD3(at.x, world.ground(p.x, p.y).h + 2.2, at.y)
                let to = p + inward * 9 + along * 16
                look = SIMD3(to.x, world.ground(p.x, p.y).h - 2.5, to.y)
            } else {
                cam = yf.pos - yf.forward * 12 + SIMD3(0, 11, 0)
                look = yf.pos + yf.forward * 24
            }
        case "bridge", "bridgeclose":
            // Screenshots (`-bikar-cam bridge`): the bridge over a lake side on, from out on the water to the east.
            if let x = Landmarks.Site.make(world)?.crossings.first(where: { $0.overLake }) {
                let mid = world.route.main.point(x.mid), r = world.route.main.right(x.mid)
                let off: Float = LaunchFlags.camera == "bridgeclose" ? 34 : 78
                cam = mid + SIMD3(r.x, 0, r.y) * off + SIMD3(0, -1.2, 0) + SIMD3(r.y, 0, -r.x) * (off * 0.25)
                look = mid + SIMD3(0, -2.2, 0)
            } else {
                cam = yf.pos - yf.forward * 12 + SIMD3(0, 11, 0)
                look = yf.pos + yf.forward * 24
            }
        case "rocket" where life?.timelineRoot != nil:
            // Screenshots (`-bikar-cam rocket`): low behind your shoulder, looking past you at the map's timeline (a launch).
            let ship = life!.timelineRoot!.simdWorldPosition + SIMD3(0, 22, 0)
            var to = ship - yf.pos
            to.y = 0
            let dir = simd_length(to) > 1 ? simd_normalize(to) : yf.forward
            let side = simd_normalize(simd_cross(SIMD3(0, 1, 0), dir))
            cam = yf.pos - dir * 9 + side * 2.2 + SIMD3(0, 2.4, 0)
            look = ship
        case "rocketclose" where life?.timelineRoot != nil:
            // Screenshots (`-bikar-cam rocketclose`): standing out on the plain 110 m from the pad, looking up at the ship.
            // Square on to the flaps (they stand out along the ship's x), a little round, a little above the pad.
            let base = life!.timelineRoot!.simdWorldPosition
            cam = base + SIMD3(32, 9, 105)
            cam.y = max(cam.y, world.ground(cam.x, cam.z).h + 3)
            look = base + SIMD3(0, 22, 0)
        default:
            let halfTall = rideHalfTall
            let back = track(Double(RideCameraRig.indoorCloser * indoor.weight - RideFraming.chase(halfTall: halfTall).back))
            let ahead = track(7 + 0.35 * min(max(speed, 0), 16))
            let still = 1 - sstep(RideCameraRig.stillFor.lowerBound, RideCameraRig.stillFor.upperBound, ridden)
            // (Not off the line, nor indoors, where there's no room.)
            let drift = cameraRig.drift(speed: moving ? speed : 0, on: ctl.drifts, dt: dt) * (1 - still) * (1 - indoor.weight)
            (cam, look) = cameraRig.chase(rider: rider, behind: back.pos + back.right * youLane,
                                         ahead: ahead.pos + ahead.right * youLane, tangent: yf.forward,
                                         indoor: indoor.weight, held: still, back: drift, halfTall: halfTall, dt: dt)
            // The same filtered curve drives both turn anticipation and roll.
            let leanTarget = ctl.calm ? 0 : cameraRig.lead * 0.46 * sstep(1, 7, Float(speed))
            lean += (leanTarget - lean) * Float(1 - exp(-dt * 4))
        }
        // Free look: orbit round the rider, tilt, zoom.
        if ctl.yaw != 0 || ctl.pitch != 0 || ctl.zoom != 1 {
            let pivot = rider + SIMD3(0, 1.0, 0)
            let yawQ = simd_quatf(angle: ctl.yaw, axis: SIMD3(0, 1, 0))
            var v = yawQ.act(cam - pivot)
            var l = yawQ.act(look - pivot)
            let axis = simd_cross(SIMD3(0, 1, 0), v)
            if simd_length(axis) > 1e-4 {
                let pitchQ = simd_quatf(angle: -ctl.pitch, axis: simd_normalize(axis))
                v = pitchQ.act(v)
                if ctl.mode != .chase { l = pitchQ.act(l) }
            }
            v *= ctl.zoom
            cam = pivot + v
            look = pivot + l
        }
        // Every camera stays above the ground: the chase camera behind you in a cutting or over a crest, the side and
        // front cameras on a hillside, free look swung round on a bend.
        if !ctl.street {
            let ground = world.ground(cam.x, cam.z).h
            if cam.y < ground + 0.6 { cam.y = ground + 0.6 }
        }
        // Indoors every camera stays under the ceiling and between the walls (by how far inside the rider is).
        if indoor.weight > 0.001, !ctl.street {
            let k = indoor.weight
            let cap = yf.pos.y + indoor.ceiling - 0.6
            if cam.y > cap { cam.y += (cap - cam.y) * k }
            let half = max(indoor.width / 2 - 0.7, 1)
            let off = simd_dot(cam - yf.pos, yf.right)
            if abs(off) > half { cam -= yf.right * ((abs(off) - half) * (off > 0 ? 1 : -1) * k) }
            let lookCap = yf.pos.y + indoor.ceiling - 0.3
            if look.y > lookCap { look.y += (lookCap - look.y) * k }
        }
        return (cam, look)
    }
}

// MARK: - Warp gates

extension SceneRenderer {
    /// Each rider dressed for the world of the road they're on, by where they're drawn (`WarpGateRig`). Render thread.
    fileprivate func dressForWorlds(_ s: FrameState, placed: (line: Int, s: Double), now: Double) {
        // Screenshots (`-bikar-cam gate`, `gatefront`): close beside you, inside a warp tunnel's tube (the side cameras
        // stand outside it), to see a rider half way through a gate.
        if let c = LaunchFlags.camera, c == "gate" || c == "gatefront" {
            let p = you.root.simdPosition
            let f = simd_normalize(you.root.simdWorldFront * SIMD3(1, 0, 1))
            let r = SIMD3(-f.z, 0, f.x)
            let eye = c == "gate" ? p + r * 3.3 + SIMD3(0, 1.3, 0) + f * 0.2 : p + r * 2.4 + f * 3.2 + SIMD3(0, 1.5, 0)
            cameraNode.simdPosition = eye
            cameraNode.simdLook(at: p + SIMD3(0, 0.95, 0) + f * (c == "gate" ? 0.1 : -0.3), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        }
        guard let gates else { return }
        let route = world.route
        let explicit = s.you.line != nil
        gates.dressRiders(now: now, count: opponents.count + 1) { i in
            if i == 0 { return (you, placed.line, placed.s) }
            let k = i - 1
            guard k < s.bots.count, !opponents[k].root.isHidden else { return nil }
            if explicit {
                guard i < smoothS.count, !smoothS[i].isNaN else { return nil }
                return (opponents[k], smoothLine[i], smoothS[i])
            }
            guard i < smooth.count, !smooth[i].isNaN else { return nil }
            let p = route.place(smooth[i], in: s.course)
            return (opponents[k], p.line, p.s)
        }
        gates.tick(now: now)
    }
}

// MARK: - Bikar Maps

extension RideScene {
    /// The world's shared materials, for Bikar Maps' own marks drawn in the world's look (a model being placed).
    public var studioMaterials: WorldMaterials { mats }

    /// The world's root, for Bikar Maps' own marks drawn in it (the view's `scene` is nil while MetalFX draws it:
    /// `SceneUpscaler`).
    public var studioRoot: SCNNode { scene.rootNode }

    /// Bikar Maps: the sky before the theme's zones (its own time of day, or a theme changed in its editor), and what
    /// follows it: the zones' looks over it, the lights, the signs' and riders' fog and the lamps.
    public func studioSetSky(_ base: Atmosphere) {
        homeSky = base
        baseSky = countrySky?.over(base, minute: dayMinute, share: marsShare) ?? base
        sky = zones.map { $0.atmosphere(baseSky, zoneWeights) } ?? baseSky
        mats.setSky(sky)
        skyMoved()
    }

    /// Bikar Maps: the map's placed models built again from its props.json and scenes (changed in its editor), in place
    /// of the ones there, with their lamps and doors.
    public func studioRebuildPlacements() async {
        guard let old = scene.rootNode.childNode(withName: "#map-props", recursively: true), let parent = old.parent else { return }
        MapPlacements.release()
        let fresh = await MapPlacements.node(world, mats: mats)
        guard !Task.isCancelled else { return }
        if let v = view {
            await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in v.prepareKeepingAlive([fresh]) { _ in k.resume() } }
        }
        parent.replaceChildNode(old, with: fresh)
        mapLamps = MapPlacements.lamps(world)
        mapSmears = MapPlacements.smears(world)
        let doors = MapPlacements.takeDoors(world)
        renderer.hooks.withLock { $0.doors = doors }
    }
}

extension SCNNode {
    /// The geometry this node is drawn with seen from `eye` (world): its own, or the level of detail for that far off, as
    /// SceneKit picks it, by how far the middle of its bounding box is. Nil where nothing's drawn. For `-bikar-perf`'s count.
    func geometryDrawn(from eye: SIMD3<Float>) -> SCNGeometry? {
        guard let g = geometry, let levels = g.levelsOfDetail, !levels.isEmpty else { return geometry }
        let b = g.boundingBox
        let middle = SIMD3<Float>(Float(b.min.x + b.max.x), Float(b.min.y + b.max.y), Float(b.min.z + b.max.z)) / 2
        let away = CGFloat(simd_distance(simdConvertPosition(middle, to: nil), eye))
        guard let level = levels.filter({ $0.worldSpaceDistance > 0 && away >= $0.worldSpaceDistance })
            .max(by: { $0.worldSpaceDistance < $1.worldSpaceDistance }) else { return g }
        return level.geometry
    }
}
