import Foundation
import SceneKit
import UIKit
import simd
import BikarCore
import BikarEngine
import BikarApp

/// How Street View moves.
enum StreetCameraMode: String, CaseIterable, Identifiable, Sendable {
    case ride, fly, orbit
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ride: "Ride Along"
        case .fly: "Fly"
        case .orbit: "Orbit"
        }
    }
    var symbol: String {
        switch self {
        case .ride: "bicycle"
        case .fly: "airplane"
        case .orbit: "rotate.3d"
        }
    }
    var help: String {
        switch self {
        case .ride: "See the road from the saddle, anywhere round the lap"
        case .fly: "Fly anywhere with W A S D and the mouse"
        case .orbit: "Look down on the map and go round it"
        }
    }
}

/// The time of day Street View shows: the map's own, or one you choose to look at it in.
enum StreetTime: String, CaseIterable, Identifiable, Sendable {
    case map, sunrise, day, sunset, night
    var id: String { rawValue }
    var title: String { self == .map ? "Map's Own Time" : rawValue.capitalized }
    var symbol: String {
        switch self {
        case .map: "clock"
        case .sunrise: "sunrise"
        case .day: "sun.max"
        case .sunset: "sunset"
        case .night: "moon.stars"
        }
    }
    var time: TimeOfDay? { TimeOfDay(rawValue: rawValue) }
}

/// The weather Street View shows.
enum StreetWeather: String, CaseIterable, Identifiable, Sendable {
    case map, clear, rain
    var id: String { rawValue }
    var title: String { self == .map ? "Map's Own Weather" : rawValue.capitalized }
    var symbol: String {
        switch self {
        case .map: "cloud.sun"
        case .clear: "sun.min"
        case .rain: "cloud.rain"
        }
    }
    var weather: Weather? { Weather(rawValue: rawValue) }
}

/// What a click in Street View can place: one of the map's models (or Bikar's, `base:<name>`), or one of its scenes.
enum StreetThing: Hashable, Sendable {
    case model(String)
    case scene(String)

    var name: String { switch self { case .model(let n), .scene(let n): n } }
    /// props.json's key for it.
    var key: String { switch self { case .model: "model" case .scene: "scene" } }
    var title: String {
        switch self {
        case .model(let n): n.hasPrefix("base:") ? String(n.dropFirst(5)) : n
        case .scene(let n): n + " (scene)"
        }
    }
}

// MARK: - The scene's rider

/// Feeds the ride's 3D scene a rider standing on the road where Street View's camera is (so the theme's zones and the
/// map's doors follow it): no bunch, no clock, the sky as Street View sets it.
@MainActor final class StudioFeed: SceneFeed {
    func sceneWorldBuilt() { FirstRun.builtAWorld() }
    let settings: AppSettings
    let kit = Kit()
    var crowdLevel = 0.0
    let course: Course
    /// Metres along the main road.
    var s: Double = 0

    init(course: Course, settings: AppSettings) {
        self.course = course
        self.settings = settings
    }

    var sceneRiders: [SceneRiderSpec] { [] }

    func sceneFrames() -> SceneFrames {
        SceneFrames(course: course,
                    you: RiderFrame(distance: s, speed: 0, cadence: 0, drafting: false, wrongWay: nil, line: -1, s: s),
                    others: [], tickUptime: ProcessInfo.processInfo.systemUptime, running: false)
    }

    func sceneJersey(_ slot: Int) -> JerseyPattern? { nil }
    func sceneSlotUpdates() -> [SceneSlotUpdate] { [] }
    /// None: Street View sets the sky itself (`RideScene.studioSetSky`).
    var dayClock: DayClock? { nil }
}

// MARK: - Finding placed copies

/// The map's placed copies as boxes in the world, to find which one a click points at and to draw round the selected
/// one. Made off the main thread from the world's placements (`MapPlacements.plan`).
struct StreetPicker: Sendable {
    struct Box: Sendable {
        /// Its placement's index in props.json.
        var placement: Int
        /// The copy's own frame into the world, and back.
        var transform: simd_float4x4
        var inverse: simd_float4x4
        var lo: SIMD3<Float>
        var hi: SIMD3<Float>
    }

    var boxes: [Box] = []

    static func make(_ w: WorldModel) -> StreetPicker {
        let plan = MapPlacements.plan(w)
        guard let content = plan.content else { return StreetPicker() }
        var out: [Box] = []
        func add(_ placement: Int, _ t: simd_float4x4, _ b: (lo: SIMD3<Float>, hi: SIMD3<Float>)) {
            var lo = b.lo, hi = b.hi
            if hi.x - lo.x < 0.4 { lo.x -= 0.2; hi.x += 0.2 }
            if hi.y - lo.y < 0.4 { hi.y += 0.4 }
            if hi.z - lo.z < 0.4 { lo.z -= 0.2; hi.z += 0.2 }
            out.append(Box(placement: placement, transform: t, inverse: t.inverse, lo: lo, hi: hi))
        }
        func bounds(_ ref: String) -> (lo: SIMD3<Float>, hi: SIMD3<Float>) {
            ModelLibrary.model(ref)?.bounds ?? (SIMD3(-0.5, 0, -0.5), SIMD3(0.5, 1, 0.5))
        }
        for c in plan.copies {
            switch c.thing {
            case .model(let name):
                let ref = MapPlacements.ref(name, content)
                let b = bounds(ref)
                if let bend = c.bend {
                    // A bent segment: the box round its corners laid along the road.
                    var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
                    for corner in StreetGeometry.corners(lo: b.lo, hi: b.hi) {
                        let p = bentPoint(corner, road: w.route.main, bend: bend, z: b.lo.z...max(b.hi.z, b.lo.z + 0.01), scale: c.scale, lift: c.lift)
                        lo = simd_min(lo, p)
                        hi = simd_max(hi, p)
                    }
                    if lo.x <= hi.x { add(c.placement, matrix_identity_float4x4, (lo, hi)) }
                } else {
                    let y = w.ground(c.at.x, c.at.y).h + c.lift
                    add(c.placement, .place(SIMD3(c.at.x, y, c.at.y), yaw: c.yaw, scale: c.scale), b)
                }
            case .scene(let name):
                guard let scene = content.scenes[name] else { continue }
                let base = w.ground(c.at.x, c.at.y).h + c.lift
                let cs = cos(c.yaw), sn = sin(c.yaw)
                for p in scene.pieces {
                    let lx = Float(p.at.x) * c.scale, lz = Float(p.at.y) * c.scale
                    let q = c.at + SIMD2<Float>(lx * cs + lz * sn, lz * cs - lx * sn)
                    let y = (p.flat ? base : w.ground(q.x, q.y).h + c.lift) + Float(p.lift) * c.scale
                    let t = simd_float4x4.place(SIMD3(q.x, y, q.y), yaw: c.yaw - Float(p.yaw * .pi / 180), scale: c.scale * Float(p.scale))
                    add(c.placement, t, bounds(MapPlacements.ref(p.model, content)))
                }
            case .billboard(let board):
                let y = w.ground(c.at.x, c.at.y).h
                let half = Float(board.size.x) / 2
                add(c.placement, .place(SIMD3(c.at.x, y, c.at.y), yaw: c.yaw, scale: c.scale),
                    (SIMD3(-half, 0, -0.6), SIMD3(half, c.lift + Float(board.size.y), 0.6)))
            }
        }
        return StreetPicker(boxes: out)
    }

    /// What a ray (world, unit direction) points at: the placements whose boxes it meets where the nearest one is (a
    /// sign inside a gateway's frame, as well as the gateway), smallest first, so a click picks the thing you see rather
    /// than the big box round it, and clicking again goes on to the next. Each with how far along the ray it starts.
    func candidates(origin: SIMD3<Float>, direction: SIMD3<Float>, within reach: Float = 3000) -> [(placement: Int, distance: Float)] {
        var hits: [(placement: Int, enter: Float, exit: Float, volume: Float)] = []
        for b in boxes {
            let o4 = b.inverse * SIMD4(origin, 1)
            let d4 = b.inverse * SIMD4(direction, 0)
            let o = SIMD3(o4.x, o4.y, o4.z), d = SIMD3(d4.x, d4.y, d4.z)
            let len = simd_length(d)
            guard len > 1e-6, let span = StreetGeometry.rayBoxSpan(origin: o, direction: d / len, lo: b.lo, hi: b.hi) else { continue }
            // Back into world metres (a copy can be scaled).
            let enter = span.enter / len, exit = span.exit / len
            guard enter < reach else { continue }
            let w = StreetGeometry.worldBox(lo: b.lo, hi: b.hi, b.transform)
            let size = w.hi - w.lo
            hits.append((b.placement, enter, exit, size.x * size.y * size.z))
        }
        guard let nearest = hits.min(by: { $0.enter < $1.enter }) else { return [] }
        var seen = Set<Int>()
        return hits.filter { $0.enter <= nearest.exit }
            .sorted { $0.volume < $1.volume }
            .filter { seen.insert($0.placement).inserted }
            .map { ($0.placement, $0.enter) }
    }

    /// The placement a ray points at (the smallest of `candidates`).
    func pick(origin: SIMD3<Float>, direction: SIMD3<Float>, within reach: Float = 3000) -> (placement: Int, distance: Float)? {
        candidates(origin: origin, direction: direction, within: reach).first
    }

    func boxes(of placement: Int) -> [Box] { boxes.filter { $0.placement == placement } }
}

// MARK: - One built world

/// One world built for Street View: a route of the map in 3D (Bikar's own world builder, from the map's working files),
/// its scene and the view that draws it.
@MainActor final class StreetStage {
    /// The 12 hex digits its designs' ids end in (its working copy's library is `map-<key>`); empty for Bikar's own maps.
    let key: String
    /// The working copy of the map's files it was built from (nil for Bikar's own maps, read from the app).
    let folder: URL?
    let designs: [RouteDesign]
    let design: RouteDesign
    /// map.json's id for the route.
    let routeID: String
    let world: WorldModel
    let frame: StreetMapFrame
    let feed: StudioFeed
    let status: SceneStatus
    let scene: RideScene
    let view: SCNView
    /// The library its models go by (`map-<key>`, or a built-in map's folder).
    let library: String?
    let weather: StreetWeather
    /// The files it shows (its placements and sky brought up to date since it was built).
    var files: [String: Data]
    var theme: MapTheme?
    /// The day's skies for this world and theme (the time of day is chosen apart from the world: `StreetSession.time`).
    var cycle: DayCycle
    var picker = StreetPicker()
    /// The marks drawn over the world (the selection's boxes, a model being placed).
    let marks = SCNNode()

    init(key: String, folder: URL?, designs: [RouteDesign], design: RouteDesign, routeID: String, world: WorldModel,
         files: [String: Data], weather: StreetWeather, settings: AppSettings) {
        self.key = key
        self.folder = folder
        self.designs = designs
        self.design = design
        self.routeID = routeID
        self.world = world
        self.files = files
        self.weather = weather
        theme = design.theme
        frame = StreetMapFrame(dataLo: design.dataLo, dataSize: design.dataSize, scale: world.route.scale, centre: world.route.centre)
        feed = StudioFeed(course: world.course, settings: settings)
        feed.s = 15
        status = SceneStatus()
        status.streetView = true
        cycle = DayCycle(world: world, shared: false)
        library = MapPlacements.library(design)
        // Something to look at from the first frame: the start of the road.
        let f = world.route.frame(line: -1, s: 15)
        status.freeCamera = FreeCamera(eye: f.pos + SIMD3(0, 1.55, 0), look: f.pos + f.forward * 20 + SIMD3(0, 1.55, 0))
        scene = RideScene(feed: feed, world: world, status: status)
        view = scene.makeView()
        // Street View handles the pointer itself (StreetCanvas).
        for g in view.gestureRecognizers ?? [] { view.removeGestureRecognizer(g) }
        marks.name = "#studio-marks"
        scene.studioRoot.addChildNode(marks)
    }

    /// The map's metres → the world's ground.
    func world(_ metres: SIMD2<Double>) -> SIMD3<Float> {
        let p = frame.world(metres)
        return SIMD3(p.x, world.ground(p.x, p.y).h, p.y)
    }

    func ground(_ x: Float, _ z: Float) -> Float { world.ground(x, z).h }

    /// The full reference of a model as the library has it (`map-<key>:gate`, `base:tractor`).
    func ref(_ name: String) -> String {
        name.contains(":") ? name : (library ?? "base") + ":" + name
    }

    func stop() {
        scene.stop()
        view.removeFromSuperview()
    }
}
