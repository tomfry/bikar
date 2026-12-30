import Foundation
import Observation
import SceneKit
import UIKit
import simd
import BikarCore
import BikarEngine

/// Street View's state for the open map: the world built from its working files (`StreetStage`), how you're looking
/// at it (ride along, fly, orbit), the time of day and weather to see it in, and the placement you've selected. One at a
/// time, kept while the map stays open, so switching modes and back doesn't build the world again; Look's live preview
/// (`MapPreview3D`) shows the same world.
///
/// The world is built by Bikar's own builder (`WorldModel`, `RideScene`) from a working copy of the map's files in this
/// app's caches, which `MapPlacements.shownFolders` lets the engine find as it finds an added map's folder. When the map
/// changes, only what changed is built again: its placements (props.json, scenes), its sky (a theme.json change to the
/// sky, sun, light, fog or time), or else the whole world, shown when it's ready in place of the old one.
@MainActor @Observable
final class StreetSession {
    // MARK: One per open map

    private(set) static var current: StreetSession?

    /// The session for a map, made (and the last one's world let go) when it's a different map.
    static func session(for project: MapProject) -> StreetSession {
        if let s = current, s.project === project { return s }
        current?.close()
        let s = StreetSession(project: project)
        current = s
        return s
    }

    let project: MapProject

    private init(project: MapProject) {
        self.project = project
        Self.clearCaches()
        applyLaunchFlags()
    }

    // MARK: What it shows

    /// The world on screen (nil until the first is built).
    private(set) var stage: StreetStage?
    /// Building a world (the first, or one to replace the one on screen).
    private(set) var building = false
    /// What the build is doing, in a few words.
    private(set) var buildStage = ""
    /// Why the map can't be shown, when it can't.
    private(set) var problem: String?
    /// Bumped whenever a new world goes on screen.
    private(set) var generation = 0

    /// The route shown (map.json's id); nil for the first.
    var routeID: String? {
        didSet {
            guard routeID != oldValue, let routeID else { return }
            // Another route: build its world (and if one's being built for another route, that one instead).
            if pending != nil || (building && stage == nil) {
                if routeID != buildRoute { rebuild() }
            } else if stage != nil, routeID != stage?.routeID {
                rebuild()
            }
        }
    }
    /// The route the world being built is for.
    @ObservationIgnored private var buildRoute: String?
    var time: StreetTime = .map {
        didSet { if time != oldValue { applySky() } }
    }
    var weather: StreetWeather = .map {
        didSet { if weather != oldValue, stage != nil { rebuild() } }
    }

    /// The routes the map has, for the picker: map.json's id and name.
    var routes: [(id: String, name: String)] {
        stage?.designs.map { (Self.routeID(of: $0), $0.name) } ?? []
    }

    // MARK: The camera

    var mode: StreetCameraMode = .ride {
        didSet { if mode != oldValue { modeChanged(from: oldValue) } }
    }
    /// Riding along: metres round the lap from the start line.
    var rideS: Double = 15
    /// Riding along: looking round, from up the road.
    @ObservationIgnored var rideYaw: Float = 0
    @ObservationIgnored var ridePitch: Float = -0.04
    var playing = false
    /// Riding along: how fast it rolls when playing (km/h).
    var speedKmh: Double = 30
    @ObservationIgnored var fly = StreetGeometry.Fly(eye: .zero, heading: 0, pitch: 0)
    @ObservationIgnored var orbit = StreetGeometry.Orbit(target: .zero, distance: 260, heading: 0, pitch: 0.6)
    /// The view's height in degrees.
    var fov: Float = 60
    /// Keys held (StreetCanvas).
    @ObservationIgnored var keys: StreetGeometry.Keys = []
    /// Look's preview: a rider's eye at a fraction of the lap, still, in place of Street View's own camera, in the map's
    /// own time of day.
    @ObservationIgnored var preview: (route: String?, lap: Double)? {
        didSet { if (preview == nil) != (oldValue == nil) { applySky() } }
    }
    /// Which preview set `preview` (a preview going away clears it only if it's still its own: SwiftUI can show the next
    /// one before the last one goes).
    @ObservationIgnored var previewOwner: UUID?

    /// The lap's length (metres) of the route shown.
    var lapLength: Double { stage.map { $0.world.route.main.length } ?? 0 }

    // MARK: Editing

    /// The placement selected (props.json's index), kept in step with `Studio.selectedPlacement` by the view.
    var selected: Int? {
        didSet { if selected != oldValue { drawMarks() } }
    }
    /// A model or scene to place with the next click on the ground ("Add Model Here").
    var placing: StreetThing? {
        didSet { if placing != oldValue { ghostThing = nil; drawMarks() } }
    }
    /// Where a placement is being dragged to or turned to (world x, z and the world's turn), shown by a ghost of it
    /// until the drag ends.
    @ObservationIgnored var dragGhost: (index: Int, at: SIMD2<Float>, yaw: Float, scale: Float)?
    /// Where the model being placed would go (world), under the pointer.
    @ObservationIgnored var placeAt: SIMD3<Float>?
    @ObservationIgnored var placeYaw: Float = 0

    var canEdit: Bool { !project.isReadOnly }

    /// Asked to show a spot in Plan (the map's metres), set by the view.
    @ObservationIgnored var showInPlan: ((SIMD2<Double>) -> Void)?

    // MARK: Building

    @ObservationIgnored private var buildTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var pending: StreetStage?
    @ObservationIgnored private var pendingFocus: StudioFocus?
    @ObservationIgnored private var placedCamera = false

    /// Bikar's look at its best on a Mac: the ride's own graphics settings.
    static let settings: AppSettings = {
        var s = AppSettings()
        s.graphics = .spectacular
        return s
    }()

    /// Where the working copies are written: this app's caches (its container), one folder a world.
    static var cacheRoot: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Street View", isDirectory: true)
    }

    /// Lets go of every working copy left from before.
    private static func clearCaches() {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: cacheRoot.path)) ?? [] {
            guard MapPlacements.shownFolders.withLock({ $0[name] }) == nil else { continue }
            try? fm.removeItem(at: cacheRoot.appendingPathComponent(name))
        }
    }

    /// `-maps-street-log YES`: what Street View builds and why, on standard error.
    nonisolated static func log(_ line: @autoclosure () -> String) {
        guard UserDefaults.standard.bool(forKey: "maps-street-log") else { return }
        FileHandle.standardError.write(Data(("[street] " + line() + "\n").utf8))
    }

    /// map.json's id for a design (`loop@3fa2c81b09d4` → `loop`).
    static func routeID(of d: RouteDesign) -> String { String(d.id.split(separator: "@").first ?? Substring(d.id)) }

    /// Shows the map: builds its world if there's none yet, or brings it up to date with the map's files.
    func appear() {
        if stage == nil && !building { rebuild() } else { refresh() }
    }

    /// The map changed: a moment later, build again what it needs.
    func refresh() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await self?.update()
        }
    }

    /// Builds the whole world again, from the map's files as they are now.
    func rebuild() {
        refreshTask?.cancel()
        buildTask?.cancel()
        pending?.stop()
        pending = nil
        building = true
        problem = nil
        buildStage = "Reading the map"
        let files = project.files
        let source = project.source
        let route = routeID ?? stage?.routeID
        buildRoute = route
        Self.log("rebuild: route \(route ?? "first"), weather \(weather.rawValue)")
        let weather = self.weather
        buildTask = Task { [weak self] in await self?.build(files: files, source: source, route: route, weather: weather) }
    }

    /// Stops building the world that was coming (the one on screen stays).
    func cancelBuild() {
        buildTask?.cancel()
        buildTask = nil
        pending?.stop()
        if let p = pending { forget(p) }
        pending = nil
        building = false
    }

    private func update() async {
        guard let stage, !building else {
            if stage == nil, !building { rebuild() }
            return
        }
        let files = project.files
        var changed = Set<String>()
        for (k, v) in files where stage.files[k] != v { changed.insert(k) }
        for k in stage.files.keys where files[k] == nil { changed.insert(k) }
        changed = changed.filter { !Self.notShown($0) }
        guard !changed.isEmpty else { stage.files = files; return }
        // Bikar's own maps never change here (they're read-only).
        guard let folder = stage.folder else { return }
        let placements = changed.allSatisfy { $0 == "props.json" || $0.hasPrefix("scenes/") }
        Self.log("changed: \(changed.sorted().joined(separator: ", "))")
        if placements {
            do { try Self.write(changed, from: files, to: folder) } catch { rebuild(); return }
            let revision = project.revision
            buildStage = "Placing the models"
            building = true
            await stage.scene.studioRebuildPlacements()
            stage.files = files
            await remakePicker(stage)
            building = false
            buildStage = ""
            // Changed again meanwhile: catch up.
            if project.revision != revision { refresh() }
            return
        }
        if changed == ["theme.json"], let data = files["theme.json"], let old = stage.theme {
            let textures = Set(files.keys.filter { $0.hasPrefix("textures/") }.map { String($0.dropFirst(9)) })
            let (theme, _) = MapTheme.read(data, textures: textures, routes: Set(stage.designs.map(Self.routeID)))
            if let theme, Self.onlySky(old, theme) {
                try? Self.write(changed, from: files, to: folder)
                stage.theme = theme
                stage.cycle = DayCycle(time: stage.world.plan.time, weather: stage.world.plan.weather, azimuth: Self.azimuth(stage.world),
                                       snowy: stage.world.plan.biomes.contains(.snow) || stage.world.plan.biomes.contains(.alpine),
                                       mars: stage.world.plan.isMars, shared: false, bakedSun: stage.world.atmosphere.sunDir, theme: theme,
                                       look: SkyLook(biomes: stage.world.plan.biomes, mars: stage.world.plan.isMars, theme: theme))
                stage.files = files
                applySky()
                return
            }
        }
        rebuild()
    }

    /// Files the 3D world doesn't show (the card, the drawn map, signatures, the riders, the maker's tools).
    static func notShown(_ path: String) -> Bool {
        ["preview.png", "preview-profile.png", "preview-map.png", "chart.json", "chart.png", "chart.jpg", "signatures.json", "cast.json"].contains(path)
            || path.hasPrefix("skins/") || path.hasPrefix("tools/")
    }

    /// Whether two themes differ only in what the sky shows (its colours and stars, the sun, the light, the fog, the
    /// time and the music), which Street View can change without building the world again.
    static func onlySky(_ a: MapTheme, _ b: MapTheme) -> Bool {
        var c = b
        c.sky.zenith = a.sky.zenith
        c.sky.horizon = a.sky.horizon
        c.sky.stars = a.sky.stars
        c.sun = a.sun
        c.ambient = a.ambient
        c.fog = a.fog
        c.time = a.time
        c.times = a.times
        c.music = a.music
        return c == a
    }

    /// A scenery choice (BikarCore's has no public initialiser, so it's read as the app reads its saved one).
    nonisolated static func scenery(time: TimeChoice, weather: WeatherChoice) -> SceneryChoice {
        let json = #"{"world":"auto","time":"\#(time.rawValue)","weather":"\#(weather.rawValue)"}"#
        // Every raw value is one of the enums' own, so this always reads.
        return try! JSONDecoder().decode(SceneryChoice.self, from: Data(json.utf8))
    }

    private static func azimuth(_ w: WorldModel) -> Float {
        let dir = w.route.main.direction(0)
        return atan2(dir.x, -dir.y)
    }

    private static func write(_ paths: Set<String>, from files: [String: Data], to folder: URL) throws {
        let fm = FileManager.default
        for p in paths {
            let u = folder.appendingPathComponent(p)
            if let d = files[p] {
                try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                try d.write(to: u, options: .atomic)
            } else {
                try? fm.removeItem(at: u)
            }
        }
    }

    /// What a build makes off the main thread before the scene: the routes as the app rides them.
    private struct Made: Sendable {
        var designs: [RouteDesign] = []
        var problem: String?
    }

    private func build(files: [String: Data], source: MapProject.Source, route: String?, weather: StreetWeather) async {
        var key = "", folder: URL?
        var made = Made()
        switch source {
        case .builtIn(let pack):
            made.designs = BuiltInPacks.packs.first { $0.name == pack }?.designs ?? []
            if made.designs.isEmpty { made.problem = "Bikar's map \(pack) isn't in this build." }
        case .folder, .file:
            key = (0..<6).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
            let dir = Self.cacheRoot.appendingPathComponent(key, isDirectory: true)
            folder = dir
            let keyData = Data((0..<6).map { i in UInt8(key.dropFirst(i * 2).prefix(2), radix: 16) ?? 0 })
            let making = Task.detached(priority: .userInitiated) {
                var out = Made()
                do {
                    try? FileManager.default.removeItem(at: dir)
                    try MapWad(files: files).writeFolder(dir)
                } catch {
                    out.problem = "The map's files couldn't be written for Street View: \(error.localizedDescription)"
                    return out
                }
                let report = MapValidation.check(wad: MapWad(files: files), stop: .within())
                guard !report.stopped else {
                    out.problem = "The map took too long to check, so it isn't shown."
                    return out
                }
                guard let file = report.file else {
                    let why = report.errors.first.map { "\($0)" } ?? "map.json doesn't read"
                    out.problem = "Street View can't show this map until map.json reads: \(why)"
                    return out
                }
                out.designs = file.rideDesigns(.added(contentHash: keyData), theme: report.theme,
                                               skins: report.skins.keys.sorted().compactMap { report.skins[$0] }, cast: report.cast)
                if out.designs.isEmpty { out.problem = "This map has no routes yet. Draw one in Plan, and it'll show here." }
                return out
            }
            // Cancelling the build stops the check too.
            made = await withTaskCancellationHandler { await making.value } onCancel: { making.cancel() }
        }
        guard !Task.isCancelled else { if let folder { try? FileManager.default.removeItem(at: folder) }; return }
        if let p = made.problem {
            problem = p
            building = false
            if let folder { try? FileManager.default.removeItem(at: folder) }
            return
        }
        var designs = made.designs
        // The weather chosen to look at it in, over the map's own.
        if let w = weather.weather, !key.isEmpty {
            for i in designs.indices where designs[i].theme != nil { designs[i].theme?.weather = w }
        }
        let design = designs.first { Self.routeID(of: $0) == route } ?? designs[0]
        let rid = Self.routeID(of: design)
        if !key.isEmpty, let folder {
            MapPlacements.shownFolders.withLock { $0[key] = folder }
            MapLibrary.addDownloaded(designs)
        }
        buildStage = "Laying the road"
        // The models and pictures read for the last world go (the new one reads its own, as they are now).
        if !key.isEmpty {
            ModelLibrary.release()
            MapTextures.release()
        }
        // A map that doesn't fix its time or weather is shown by day, in the dry, unless you choose otherwise (its own
        // time, if it sets one, is in its theme and wins).
        let choice = Self.scenery(time: .day, weather: weather == .rain ? .rain : .clear)
        let world = await Task.detached(priority: .userInitiated) {
            WorldModel(course: MapLap.of(design).course, choice: choice)
        }.value
        guard !Task.isCancelled else { forget(key: key, folder: folder, designs: designs); return }
        let t0 = Date()
        let stage = StreetStage(key: key, folder: folder, designs: designs, design: design, routeID: rid, world: world,
                                files: files, weather: weather, settings: Self.settings)
        Self.log(String(format: "scene for %@ made on the main thread in %.0f ms", rid, Date().timeIntervalSince(t0) * 1000))
        pending = stage
        while !stage.status.ready {
            buildStage = stage.status.stage
            try? await Task.sleep(for: .milliseconds(80))
            if Task.isCancelled {
                stage.stop()
                forget(stage)
                return
            }
        }
        await remakePicker(stage)
        guard !Task.isCancelled, pending === stage else { return }
        pending = nil
        show(stage)
    }

    /// Puts a finished world on screen in place of the old one.
    private func show(_ new: StreetStage) {
        Self.log("showing \(new.routeID) (asked for \(routeID ?? "any")) in canvas \(host.map { ObjectIdentifier($0).hashValue % 10000 } ?? -1)")
        let old = stage
        let sameRoute = old?.routeID == new.routeID
        let wanted = routeID
        stage = new
        generation += 1
        building = false
        buildStage = ""
        problem = nil
        host?.show(new.view)
        if let old {
            old.stop()
            // Its files a little later, once nothing streams from them.
            let o = old
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                self?.forget(o)
            }
        }
        if !placedCamera || !sameRoute { placeCamera(new) }
        if let f = pendingFocus { pendingFocus = nil; show(f) }
        applyLaunchCamera()
        applySky()
        drawMarks()
        if let wanted, wanted != new.routeID, new.designs.contains(where: { Self.routeID(of: $0) == wanted }) {
            // Another route was asked for while this one built: build that one now (this one shows meanwhile).
            rebuild()
        } else {
            routeID = new.routeID
            // The map changed while it built: catch up.
            refresh()
        }
    }

    private func forget(_ s: StreetStage) { forget(key: s.key, folder: s.folder, designs: s.designs) }

    private func forget(key: String, folder: URL?, designs: [RouteDesign]) {
        guard !key.isEmpty else { return }
        if stage?.key == key || pending?.key == key { return }
        MapPlacements.shownFolders.withLock { $0[key] = nil }
        MapLibrary.removeCustom(ids: designs.map(\.id))
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    /// Lets the world go (another map was opened).
    func close() {
        buildTask?.cancel()
        refreshTask?.cancel()
        pending?.stop()
        if let p = pending { pending = nil; forget(p) }
        if let s = stage {
            s.stop()
            stage = nil
            forget(s)
        }
        link?.invalidate()
        link = nil
        ModelLibrary.release()
        MapTextures.release()
    }

    private func remakePicker(_ s: StreetStage) async {
        let w = s.world
        s.picker = await Task.detached(priority: .userInitiated) { StreetPicker.make(w) }.value
        if committedDrag { committedDrag = false; dragGhost = nil }
        if s === stage { drawMarks() }
        if let i = selected, !StreetEdits.placements(project.json("props.json")).indices.contains(i) { selected = nil }
    }

    // MARK: The sky

    /// The sky for the time of day chosen (or the map's own), over the theme, on the world on screen.
    func applySky() {
        guard let stage else { return }
        let w = stage.world
        let a: Atmosphere
        if let t = (preview == nil ? time : .map).time {
            a = stage.cycle.atmosphere(at: DayCycle.startMinute(t))
        } else if let fixed = stage.theme?.time {
            // A map that fixes its time of day keeps its sky as the theme draws it, as a ride on it does.
            let look = SkyLook(biomes: w.plan.biomes, mars: w.plan.isMars, theme: stage.theme)
            var x = look.sky(fixed, w.plan.weather, azimuth: Self.azimuth(w),
                             snowy: w.plan.biomes.contains(.snow) || w.plan.biomes.contains(.alpine), mars: w.plan.isMars)
            if w.city != nil { x.water = x.water * SIMD3(0.55, 0.62, 0.72) }
            stage.theme?.apply(to: &x)
            look.below(&x)
            a = x
        } else {
            a = stage.cycle.atmosphere(at: DayCycle.startMinute(w.plan.time))
        }
        stage.scene.studioSetSky(a)
    }

    // MARK: Moving the camera

    private func placeCamera(_ s: StreetStage) {
        placedCamera = true
        let L = s.world.route.main.length
        rideS = min(15, L * 0.01)
        rideYaw = 0
        ridePitch = -0.04
        let f = s.world.route.frame(line: -1, s: rideS)
        let h = StreetGeometry.heading(of: SIMD2(f.forward.x, f.forward.z))
        fly = .looking(at: f.pos + f.forward * 30, heading: h, back: 70, up: 30)
        orbit = StreetGeometry.Orbit(target: f.pos, distance: 260, heading: h, pitch: 0.65)
    }

    /// Where a mode's camera is now.
    private func camera(_ mode: StreetCameraMode, _ stage: StreetStage) -> FreeCamera {
        switch mode {
        case .ride: rideCamera(stage, s: rideS, yaw: rideYaw, pitch: ridePitch)
        case .fly: FreeCamera(eye: fly.eye, look: fly.eye + fly.forward * 30, fov: fov)
        case .orbit: FreeCamera(eye: orbit.eye(ground: stage.ground), look: orbit.target, fov: fov)
        }
    }

    private func modeChanged(from old: StreetCameraMode) {
        guard let stage else { return }
        let cam: FreeCamera? = camera(old, stage)
        switch mode {
        case .fly:
            // From where the camera was.
            if let cam {
                let d = cam.look - cam.eye
                fly = StreetGeometry.Fly(eye: cam.eye, heading: StreetGeometry.heading(of: SIMD2(d.x, d.z)),
                                         pitch: atan2(d.y, max(simd_length(SIMD2(d.x, d.z)), 1e-3)))
            }
        case .orbit:
            if let cam {
                let d = simd_normalize(cam.look - cam.eye)
                let target = StreetGeometry.rayGround(origin: cam.eye, direction: d, reach: 600, ground: stage.ground)
                    ?? cam.eye + SIMD3(d.x, 0, d.z) * 60
                orbit.target = SIMD3(target.x, stage.ground(target.x, target.z), target.z)
                orbit.heading = StreetGeometry.heading(of: SIMD2(d.x, d.z))
                orbit.distance = old == .ride ? 160 : max(simd_distance(cam.eye, orbit.target), 40)
            }
        case .ride:
            // The road nearest where the camera was.
            if let cam {
                let line = stage.world.route.main
                rideS = StreetGeometry.nearest(SIMD2(cam.eye.x, cam.eye.z), length: line.length) { line.position($0) }
                rideYaw = 0
                ridePitch = -0.04
            }
        }
    }

    /// Another mode's "Show in Street View" (or Check's "Show"): rides along to a fraction of a lap, or flies to look at
    /// a spot.
    func show(_ focus: StudioFocus) {
        if let r = focus.route, r != stage?.routeID, stage?.designs.contains(where: { Self.routeID(of: $0) == r }) ?? true {
            pendingFocus = focus
            routeID = r
            if stage == nil, !building { rebuild() }
            return
        }
        guard let stage else { pendingFocus = focus; return }
        let L = stage.world.route.main.length
        if let lap = focus.lap {
            mode = .ride
            rideS = StreetGeometry.wrap(lap * L, L)
            rideYaw = 0
            ridePitch = -0.04
            if let h = focus.heading {
                let f = stage.world.route.frame(line: -1, s: rideS)
                rideYaw = Float(h * .pi / 180) - StreetGeometry.heading(of: SIMD2(f.forward.x, f.forward.z))
            }
        } else if let p = focus.point {
            let at = stage.world(p)
            let h = Float((focus.heading ?? 0) * .pi / 180)
            mode = .fly
            fly = .looking(at: at, heading: h)
        }
    }

    /// Rides along from the road nearest a spot in the world.
    func ride(from p: SIMD3<Float>) {
        guard let stage else { return }
        let line = stage.world.route.main
        mode = .ride
        rideS = StreetGeometry.nearest(SIMD2(p.x, p.z), length: line.length) { line.position($0) }
        rideYaw = 0
    }

    func orbit(around p: SIMD3<Float>) {
        let was = mode
        mode = .orbit
        orbit.target = p
        if was != .orbit { orbit.distance = 120 }
    }

    func flyTo(_ p: SIMD3<Float>) {
        let h = mode == .fly ? fly.heading : (stage?.status.freeCamera.map { c in
            let d = c.look - c.eye
            return StreetGeometry.heading(of: SIMD2(d.x, d.z))
        } ?? 0)
        mode = .fly
        fly = .looking(at: p, heading: h, back: 40, up: 18)
    }

    /// Flies to look at a placement: its copy nearest the camera, from far enough off to see all of it.
    func lookAt(placement i: Int) {
        guard let stage else { return }
        let boxes = stage.picker.boxes(of: i)
        guard !boxes.isEmpty else { return }
        let eye = stage.status.freeCamera?.eye ?? .zero
        var best: (centre: SIMD3<Float>, size: Float)?
        var bestD = Float.greatestFiniteMagnitude
        for b in boxes {
            let w = StreetGeometry.worldBox(lo: b.lo, hi: b.hi, b.transform)
            let c = (w.lo + w.hi) / 2
            let d = simd_distance(c, eye)
            if d < bestD { bestD = d; best = (c, simd_reduce_max(w.hi - w.lo)) }
        }
        guard let best else { return }
        let h = mode == .fly ? fly.heading : (stage.status.freeCamera.map { c in
            let d = c.look - c.eye
            return StreetGeometry.heading(of: SIMD2(d.x, d.z))
        } ?? 0)
        mode = .fly
        fly = .looking(at: best.centre, heading: h, back: max(18, best.size * 2.2), up: max(7, best.size * 0.8))
    }

    /// Steps along the road (riding along): ← and →.
    func step(_ metres: Double) {
        guard let stage else { return }
        let L = stage.world.route.main.length
        rideS = StreetGeometry.wrap(rideS + metres, L)
    }

    // MARK: The pointer

    /// A drag across the view: the world follows the pointer (riding along and flying, you look the other way; orbiting,
    /// you go round).
    func look(dx: Float, dy: Float) {
        let k = 0.0045 * fov / 60
        switch mode {
        case .ride:
            rideYaw -= dx * k
            ridePitch = min(max(ridePitch + dy * k, -1.3), 1.3)
        case .fly:
            fly.look(dx: -dx * k, dy: dy * k)
        case .orbit:
            orbit.turn(dx: -dx * k, dy: dy * k)
        }
    }

    /// The scroll wheel (or two fingers on a trackpad): along the road, forward and back, or nearer and further.
    func scroll(dy: Float) {
        guard let stage else { return }
        switch mode {
        case .ride: step(Double(dy) * 0.5)
        case .fly: fly.dolly(dy * 0.4, ground: stage.ground)
        case .orbit: orbit.zoom(exp(-dy * 0.004))
        }
    }

    /// A pinch: nearer and further orbiting, otherwise a narrower or wider view.
    func zoom(_ scale: Float) {
        guard scale > 0 else { return }
        if mode == .orbit { orbit.zoom(1 / scale) } else { fov = min(max(fov / scale, 20), 90) }
    }

    @ObservationIgnored private var committedDrag = false

    /// Ends a drag of a placement with the change it made; its ghost stays until the placements are built again.
    func commitDrag(_ write: (StreetSession) -> Void) {
        let before = project.revision
        write(self)
        guard project.revision != before else { dragGhost = nil; return }
        committedDrag = true
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if self?.committedDrag == true { self?.committedDrag = false; self?.dragGhost = nil }
        }
    }

    // MARK: Every frame

    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastTick: Double = 0
    @ObservationIgnored private var lastYou: Double = 0
    @ObservationIgnored private(set) weak var host: StreetCanvas?

    /// A view to draw in: Street View's own, or Look's preview. The world moves to the newest.
    func attach(_ canvas: StreetCanvas) {
        Self.log("attach canvas \(ObjectIdentifier(canvas).hashValue % 10000) (interactive \(canvas.interactive)), stage \(stage?.routeID ?? "none")")
        host = canvas
        if let s = stage { canvas.show(s.view) }
        if link == nil {
            let l = CADisplayLink(target: Ticker(self), selector: #selector(Ticker.tick(_:)))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            l.add(to: .main, forMode: .common)
            link = l
        }
    }

    func detach(_ canvas: StreetCanvas) {
        Self.log("detach canvas \(ObjectIdentifier(canvas).hashValue % 10000), host \(host === canvas)")
        guard host === canvas else { return }
        host = nil
        link?.invalidate()
        link = nil
        playing = false
        keys = []
    }

    /// Holds the session weakly for the display link (which keeps its target).
    private final class Ticker: NSObject {
        weak var session: StreetSession?
        init(_ s: StreetSession) { session = s }
        @MainActor @objc func tick(_ link: CADisplayLink) { session?.tick() }
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = Float(lastTick == 0 ? 1.0 / 60 : min(now - lastTick, 0.1))
        lastTick = now
        guard let stage else { return }
        let w = stage.world
        let line = w.route.main
        let L = line.length
        let ground = stage.ground
        var cam: FreeCamera
        if let p = preview {
            rideS = StreetGeometry.wrap(p.lap * L, L)
            cam = rideCamera(stage, s: rideS, yaw: 0, pitch: -0.04)
        } else {
            switch mode {
            case .ride:
                var v = 0.0
                if playing { v += speedKmh / 3.6 }
                let held: Double = keys.contains(.fast) ? 60 : 16
                if keys.contains(.forward) { v += held }
                if keys.contains(.back) { v -= held }
                if keys.contains(.turnRight) { v += held }
                if keys.contains(.turnLeft) { v -= held }
                if keys.contains(.left) { rideYaw -= 1.4 * dt }
                if keys.contains(.right) { rideYaw += 1.4 * dt }
                if v != 0 { rideS = StreetGeometry.wrap(rideS + v * Double(dt), L) }
                cam = rideCamera(stage, s: rideS, yaw: rideYaw, pitch: ridePitch)
            case .fly:
                fly.step(keys, dt: dt, ground: ground)
                cam = FreeCamera(eye: fly.eye, look: fly.eye + fly.forward * 30, fov: fov)
            case .orbit:
                orbit.pan(keys, dt: dt, ground: ground)
                cam = FreeCamera(eye: orbit.eye(ground: ground), look: orbit.target, fov: fov)
            }
        }
        cam.fov = fov
        stage.status.freeCamera = cam
        // The rider the zones and doors follow: where you ride, or the road nearest the camera.
        if preview != nil || mode == .ride {
            stage.feed.s = rideS
        } else if now - lastYou > 0.25 {
            lastYou = now
            stage.feed.s = StreetGeometry.nearest(SIMD2(cam.eye.x, cam.eye.z), length: L, step: 12) { line.position($0) }
        }
        updateGhost()
    }

    /// A rider's eye in the left of the road, looking up it (turned by `yaw`, tilted by `pitch` and part of the road's
    /// gradient, as Bikar's chase camera tilts).
    func rideCamera(_ stage: StreetStage, s: Double, yaw: Float, pitch: Float) -> FreeCamera {
        let w = stage.world
        let f = w.route.frame(line: -1, s: s)
        let ahead = w.route.frame(line: -1, s: s + 12)
        let eye = f.pos + f.right * -1.0 + SIMD3(0, 1.55, 0)
        var d2 = SIMD2(ahead.pos.x - f.pos.x, ahead.pos.z - f.pos.z)
        if simd_length(d2) < 1e-3 { d2 = SIMD2(f.forward.x, f.forward.z) }
        let grade = atan2(ahead.pos.y - f.pos.y, max(simd_length(d2), 1e-3))
        let dir = StreetGeometry.direction(heading: StreetGeometry.heading(of: d2) + yaw, pitch: pitch + grade * 0.35)
        return FreeCamera(eye: eye, look: eye + dir * 20, fov: fov)
    }

    // MARK: Marks over the world

    @ObservationIgnored private var ghostThing: StreetThing?
    @ObservationIgnored private var ghost: SCNNode?

    /// Boxes round every copy of the selected placement.
    func drawMarks() {
        guard let stage else { return }
        stage.marks.childNodes.forEach { $0.removeFromParentNode() }
        ghost = nil
        ghostThing = nil
        if let i = selected {
            let boxes = stage.picker.boxes(of: i).prefix(600)
            if let n = StreetMarks.boxes(boxes.map { ($0.transform, $0.lo, $0.hi) }, colour: StreetMarks.selection) {
                n.name = "selection"
                stage.marks.addChildNode(n)
            }
        }
    }

    /// The ghost of a placement being dragged or a model being placed.
    private func updateGhost() {
        guard let stage else { return }
        var want: (thing: StreetThing, t: simd_float4x4)?
        if let g = dragGhost, let thing = thing(of: g.index) {
            let y = stage.ground(g.at.x, g.at.y) + Float(StreetEdits.summary(project.json("props.json"), index: g.index)?.lift ?? 0)
            want = (thing, simd_float4x4.place(SIMD3(g.at.x, y, g.at.y), yaw: g.yaw, scale: g.scale))
        } else if let p = placing, let at = placeAt {
            want = (p, simd_float4x4.place(at, yaw: placeYaw))
        }
        guard let want else {
            if ghost != nil { ghost?.removeFromParentNode(); ghost = nil; ghostThing = nil }
            return
        }
        if ghostThing != want.thing || ghost == nil {
            ghost?.removeFromParentNode()
            ghost = StreetMarks.ghost(want.thing, stage: stage)
            ghostThing = want.thing
            if let ghost { stage.marks.addChildNode(ghost) }
        }
        ghost?.simdTransform = want.t
    }

    /// What a placement places, if it's a model or a scene.
    func thing(of index: Int) -> StreetThing? {
        guard let s = StreetEdits.summary(project.json("props.json"), index: index), !s.isBillboard else { return nil }
        return s.isScene ? .scene(s.thing) : .model(s.thing)
    }

    // MARK: Changes to the map

    /// The map's metres under a world point.
    func metres(_ p: SIMD2<Float>) -> SIMD2<Double>? { stage?.frame.metres(p) }

    @discardableResult
    private func writeProps(_ v: JSONValue?, action: String) -> Bool {
        guard canEdit, let v else { return false }
        return project.setJSON("props.json", v, action: action)
    }

    func move(_ index: Int, to world: SIMD2<Float>) {
        guard let m = metres(world), let s = StreetEdits.summary(project.json("props.json"), index: index) else { return }
        writeProps(StreetEdits.moved(project.json("props.json"), index: index, to: m), action: "Move \(StreetThing.model(s.thing).title)")
    }

    func turn(_ index: Int, to degrees: Double) {
        guard let s = StreetEdits.summary(project.json("props.json"), index: index) else { return }
        writeProps(StreetEdits.turned(project.json("props.json"), index: index, to: degrees), action: "Turn \(StreetThing.model(s.thing).title)")
    }

    func turn(_ index: Int, by degrees: Double) {
        guard let s = StreetEdits.summary(project.json("props.json"), index: index) else { return }
        turn(index, to: s.yaw + degrees)
    }

    func set(_ index: Int, _ key: String, to value: Double?) {
        guard let s = StreetEdits.summary(project.json("props.json"), index: index) else { return }
        let what = ["scale": "Resize", "lift": "Raise", "clear": "Clear Round"][key] ?? "Change"
        writeProps(StreetEdits.setting(project.json("props.json"), index: index, key, to: value), action: "\(what) \(StreetThing.model(s.thing).title)")
    }

    func setPosition(_ index: Int, metres: SIMD2<Double>) {
        guard let s = StreetEdits.summary(project.json("props.json"), index: index) else { return }
        writeProps(StreetEdits.moved(project.json("props.json"), index: index, to: metres), action: "Move \(StreetThing.model(s.thing).title)")
    }

    func delete(_ index: Int) {
        guard canEdit, let s = StreetEdits.summary(project.json("props.json"), index: index) else { return }
        writeProps(StreetEdits.removed(project.json("props.json"), index: index), action: "Delete \(StreetThing.model(s.thing).title)")
        if selected == index { selected = nil } else if let i = selected, i > index { selected = i - 1 }
    }

    func duplicate(_ index: Int) {
        guard canEdit, let s = StreetEdits.summary(project.json("props.json"), index: index),
              let (v, i) = StreetEdits.duplicated(project.json("props.json"), index: index, offset: SIMD2(4, 0)) else { return }
        if writeProps(v, action: "Duplicate \(StreetThing.model(s.thing).title)") { selected = i }
    }

    /// Places `thing` at a world point, facing `yaw` (the world's turn), and selects it.
    func add(_ thing: StreetThing, at p: SIMD3<Float>, yaw: Float = 0) {
        guard canEdit, let m = metres(SIMD2(p.x, p.z)) else { return }
        let made = StreetEdits.added(project.json("props.json"), model: thing.name, at: m, degrees: StreetGeometry.propsYaw(fromWorld: yaw))
        var v = made.0
        let i = made.1
        if case .scene = thing, case .object(var o) = v, case .array(var a)? = o["props"], case .object(var p) = a[i] {
            p["model"] = nil
            p["scene"] = .string(thing.name)
            a[i] = .object(p)
            o["props"] = .array(a)
            v = .object(o)
        }
        if writeProps(v, action: "Add \(thing.title)") { selected = i }
    }

    // MARK: Screenshots and checks

    /// `-maps-street-cam ride|fly|orbit`, `-maps-street-lap <0–1>`, `-maps-street-time <sunrise|day|sunset|night>`,
    /// `-maps-street-weather <clear|rain>`, `-maps-street-select <index>`, `-maps-street-place <model>`,
    /// `-maps-street-look <degrees>` (turn the view from up the road), `-maps-street-orbit <metres away>`.
    private func applyLaunchFlags() {
        let d = UserDefaults.standard
        if let t = d.string(forKey: "maps-street-time").flatMap(StreetTime.init(rawValue:)) { time = t }
        if let w = d.string(forKey: "maps-street-weather").flatMap(StreetWeather.init(rawValue:)) { weather = w }
        if let i = d.string(forKey: "maps-street-select").flatMap(Int.init) { selected = i; launchLookAt = true }
        if let p = d.string(forKey: "maps-street-place") { placing = .model(p) }
        var f = StudioFocus()
        var any = false
        if let lap = d.string(forKey: "maps-street-lap").flatMap(Double.init) { f.lap = lap; any = true }
        if any { pendingFocus = f }
        launchCam = d.string(forKey: "maps-street-cam").flatMap(StreetCameraMode.init(rawValue:))
        launchLook = d.string(forKey: "maps-street-look").flatMap(Float.init)
        launchOrbit = d.string(forKey: "maps-street-orbit").flatMap(Float.init)
    }
    @ObservationIgnored private var launchCam: StreetCameraMode?
    @ObservationIgnored private var launchLook: Float?
    @ObservationIgnored private var launchOrbit: Float?

    /// The launch flags' camera, once the first world is up.
    func applyLaunchCamera() {
        if let l = launchLook { rideYaw = l * .pi / 180; launchLook = nil }
        if let c = launchCam {
            launchCam = nil
            mode = c
            if c == .orbit, let o = launchOrbit { orbit.distance = o }
        }
        // A placement selected at launch: fly to look at it.
        if launchLookAt, let i = selected {
            launchLookAt = false
            lookAt(placement: i)
        }
    }
    @ObservationIgnored private var launchLookAt = false

    /// The placement `-maps-street-select` chose, once, for the view to give the studio.
    func takeLaunchSelection() -> Int? {
        defer { launchSelection = nil }
        return launchSelection
    }
    @ObservationIgnored private lazy var launchSelection: Int? = selected
}
