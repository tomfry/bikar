import SwiftUI
import UIKit
import SceneKit
import BikarCore
import BikarTrainers
import BikarEngine
import BikarApp

/// What a test ride is set up to be. Remembered between rides and launches.
struct TestRideOptions: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case justRide, race
        var id: String { rawValue }
        var title: String { self == .justRide ? "Just ride" : "Race" }
    }

    enum Power: String, Codable, CaseIterable, Identifiable {
        case simulated, trainer
        var id: String { rawValue }
        var title: String { self == .simulated ? "Simulated rider" : "Smart trainer" }
    }

    /// How the simulated rider rides.
    enum Style: String, Codable, CaseIterable, Identifiable {
        case autopilot, steady
        var id: String { rawValue }
        var title: String { self == .autopilot ? "Autopilot" : "Steady watts" }
    }

    var kind: Kind = .justRide
    /// Just ride: how long, in minutes of ride time.
    var minutes = 30
    /// Race: laps and how it's won.
    var laps = 1
    var format: RaceFormat = .road
    /// How many bots ride with you (the map's cast first, if it has one): all twelve of Bikar's riders unless you choose
    /// fewer, as in Bikar.
    var bots = 12
    var power: Power = .simulated
    var style: Style = .autopilot
    /// Steady: the power held, in watts.
    var watts = 200.0
    /// Your threshold: the autopilot's targets and the bots' pace are worked out from it.
    var threshold = 250.0
    /// Ride time against the clock: 1, 2 or 4.
    var speed = 1.0
    /// Where round the lap the ride starts, as a fraction (0 is the start line).
    var startAt = 0.0
    var time: TimeChoice = .auto
    var weather: WeatherChoice = .auto
    /// The soundtrack and the crowd.
    var sound = true

    static let speeds: [Double] = [1, 2, 4]
    static let wattsRange: ClosedRange<Double> = 50...800
    static let wattsStep = 10.0
    static let thresholdRange: ClosedRange<Double> = 100...500
    /// Bikar's own riders: all of them (a map's cast can have more, `TestRide.maxBots`).
    static let maxBots = BotProfile.roster.count

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TestRideOptions()
        kind = (try? c.decodeIfPresent(Kind.self, forKey: .kind)) ?? d.kind
        minutes = (try? c.decodeIfPresent(Int.self, forKey: .minutes)) ?? d.minutes
        laps = (try? c.decodeIfPresent(Int.self, forKey: .laps)) ?? d.laps
        format = (try? c.decodeIfPresent(RaceFormat.self, forKey: .format)) ?? d.format
        bots = (try? c.decodeIfPresent(Int.self, forKey: .bots)) ?? d.bots
        // Settings saved when the default was four bots: taken as never chosen.
        if bots == 4 { bots = d.bots }
        power = (try? c.decodeIfPresent(Power.self, forKey: .power)) ?? d.power
        style = (try? c.decodeIfPresent(Style.self, forKey: .style)) ?? d.style
        watts = (try? c.decodeIfPresent(Double.self, forKey: .watts)) ?? d.watts
        threshold = (try? c.decodeIfPresent(Double.self, forKey: .threshold)) ?? d.threshold
        speed = (try? c.decodeIfPresent(Double.self, forKey: .speed)) ?? d.speed
        startAt = (try? c.decodeIfPresent(Double.self, forKey: .startAt)) ?? d.startAt
        time = (try? c.decodeIfPresent(TimeChoice.self, forKey: .time)) ?? d.time
        weather = (try? c.decodeIfPresent(WeatherChoice.self, forKey: .weather)) ?? d.weather
        sound = (try? c.decodeIfPresent(Bool.self, forKey: .sound)) ?? d.sound
        clamp()
    }

    /// Everything inside the ranges the controls offer.
    mutating func clamp() {
        minutes = min(max(minutes, 5), 240)
        laps = min(max(laps, 1), 40)
        bots = min(max(bots, 0), Self.maxBots)
        watts = min(max(watts, Self.wattsRange.lowerBound), Self.wattsRange.upperBound)
        threshold = min(max(threshold, Self.thresholdRange.lowerBound), Self.thresholdRange.upperBound)
        if !Self.speeds.contains(speed) { speed = 1 }
        startAt = min(max(startAt, 0), 0.95)
    }

    /// The steady watts after a press of ↑ (step > 0) or ↓: 10 W at a time, within the range.
    static func nudged(_ watts: Double, step: Double) -> Double {
        let next = watts + (step > 0 ? wattsStep : -wattsStep)
        return min(max(next, wattsRange.lowerBound), wattsRange.upperBound)
    }

    /// The solo ride Bikar rides for these options.
    var soloPlan: SoloPlan {
        var p = SoloPlan()
        p.mode = kind == .race ? .race : .justRide
        p.rideMinutes = minutes
        p.raceLaps = laps
        p.raceFormat = format
        p.powerUps = true
        return p
    }

    // MARK: Kept

    private static let key = "maps.ride.options"

    static func load() -> TestRideOptions {
        guard let d = UserDefaults.standard.data(forKey: key), let o = try? JSONDecoder().decode(TestRideOptions.self, from: d) else {
            return TestRideOptions()
        }
        return o
    }

    func save() {
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: Self.key) }
    }
}

/// How a test ride went, for the card under the setup.
struct TestRideResult: Equatable {
    var mapName: String
    var routeName: String
    /// Ride time, and how long it took on the clock (shorter when sped up).
    var rideSeconds: Double
    var clockSeconds: Double
    var metres: Double
    var averageWatts: Double
    var position: Int?
    var field: Int
    var finished: Bool
    var frames: FrameStats?
}

/// The 3D view's frame rate over a ride, from `SceneFrameMeter`'s readings once the world was built.
struct FrameStats: Equatable {
    private(set) var readings = 0
    private var fpsSum = 0
    private(set) var lowestFPS = Int.max
    private(set) var worstMs = 0.0
    private var meanMsSum = 0.0

    mutating func add(_ r: SceneFrameMeter.Reading) {
        readings += 1
        fpsSum += r.fps
        lowestFPS = min(lowestFPS, r.fps)
        worstMs = max(worstMs, r.worstMs)
        meanMsSum += r.meanMs
    }

    var averageFPS: Double { readings > 0 ? Double(fpsSum) / Double(readings) : 0 }
    var averageMs: Double { readings > 0 ? meanMsSum / Double(readings) : 0 }
    var isEmpty: Bool { readings == 0 }
}

/// Test rides: the map you're working on, ridden in Bikar's own ride screen with its cast as the bots.
///
/// It's ridden the app's way. The map is checked, then installed into this app's own maps (`CustomMaps`, in its
/// container, never Bikar's), as a rider's added map is; the ride is set up on its route and started as Bikar starts a
/// solo ride (`RideEngine`), with the power from a smart trainer or the demo bike as a simulated rider. Test rides are
/// never kept: they end without saving.
@MainActor @Observable
final class TestRide {
    static let shared = TestRide()

    enum Phase: Equatable {
        case idle
        case preparing(String)
        case riding
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    var options = TestRideOptions.load() {
        didSet {
            guard options != oldValue else { return }
            options.clamp()
            options.save()
            applyLive(from: oldValue)
        }
    }
    /// Bikar's app model, made the first time it's needed: its trainer hub, its added maps, its world builder.
    private(set) var app: AppModel?
    /// The ride under way, and which map and route it's on.
    private(set) var engine: RideEngine?
    private(set) var ridingProject: MapProject.ID?
    private(set) var ridingName = ""
    private(set) var routeName = ""
    /// The latest second of the 3D view's frames, and the ride's so far.
    private(set) var meter: SceneFrameMeter.Reading?
    private(set) var frames = FrameStats()
    private(set) var last: TestRideResult?
    /// SceneKit's own counters over the 3D view.
    var showsStatistics = false { didSet { applyStatistics() } }

    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var startedAt = Date()
    @ObservationIgnored private var preparing: Task<Void, Never>?

    var isRiding: Bool { phase == .riding }
    var isPreparing: Bool { if case .preparing = phase { true } else { false } }

    /// Bikar's model, made now if it isn't yet.
    @discardableResult
    func makeApp() -> AppModel {
        if let app { return app }
        let a = AppModel()
        // A maker's tool: the riders' voices stay off (they'd download a voice model), and nothing goes to Strava,
        // Health or intervals.icu.
        var s = a.settings
        s.voiceEnabled = false
        s.stravaAutoUpload = false
        s.healthAutoSave = false
        s.intervalsAutoUpload = false
        s.saveRideShots = false
        a.settings = s
        app = a
        return a
    }

    // MARK: Starting

    /// Starts a test ride on `routeID` (the first route if nil) of `project`'s map as it is now.
    func start(_ project: MapProject, routeID: String?) {
        guard !isRiding, !isPreparing else { return }
        preparing = Task { await prepareAndRide(project, routeID: routeID) }
    }

    func cancelPreparing() {
        preparing?.cancel()
        preparing = nil
        if isPreparing { phase = .idle }
    }

    func dismissFailure() { if case .failed = phase { phase = .idle } }

    private func prepareAndRide(_ project: MapProject, routeID: String?) async {
        let app = makeApp()
        if options.power == .trainer, !app.hub.ble.trainerReady {
            phase = .failed("Your trainer isn't connected. Connect it under Power (Find Trainers), or ride the simulated rider.")
            return
        }
        phase = .preparing("Checking the map…")
        let wad = project.wad
        let report: MapReport
        if let r = project.report, !project.checking, r.contentHash != nil {
            report = r
        } else {
            report = await MapValidation.checkInBackground(wad)
        }
        guard !Task.isCancelled else { return }
        guard !report.stopped else {
            phase = .failed("The map took too long to check, so it wasn't ridden. Bikar would give up on it too: make it smaller (Check's budgets say what's big).")
            return
        }
        guard report.ok, let mapID = report.contentHash?.hex else {
            let n = report.errors.count
            phase = .failed(n == 1 ? "The map has an error, so Bikar won't ride it. Fix it in Check first."
                            : "The map has \(n) errors, so Bikar won't ride it. Fix them in Check first.")
            return
        }
        guard let route = report.routes.first(where: { $0.id == routeID }) ?? report.routes.first else {
            phase = .failed("The map has no route to ride.")
            return
        }
        // Bikar's own maps are ridden as the app rides them, from its bundle; any other is added to this app's maps.
        var designID = route.designID
        if case .builtIn = project.source, let d = MapLibrary.find(route.id) {
            designID = d.id
        } else {
            phase = .preparing("Adding the map to the test rides…")
            do {
                try await Self.writeInstalled(wad, id: mapID, into: app.customMaps.folder)
                guard !Task.isCancelled else { return }
                try app.customMaps.install(report)
            } catch {
                phase = .failed("The map couldn't be set up for riding: \(error)")
                return
            }
            // Only the version being ridden is kept: each edit is a new map, and the old ones would pile up.
            for m in app.customMaps.installed where m.id != mapID { app.customMaps.remove(m.id) }
            installedID = mapID
        }
        guard !Task.isCancelled else { return }
        guard let design = MapLibrary.find(designID) else {
            phase = .failed("Bikar couldn't find the route \(route.name) in the map.")
            return
        }
        phase = .preparing("Starting…")
        configure(app, designID: designID)
        let riders = Self.riders(design, count: options.bots)
        let engine = RideEngine(course: app.course, profile: app.profile, settings: app.settings, difficulty: app.setup.difficulty,
                                opponents: riders, hub: app.hub, plan: app.plan, kit: app.progress.progress.kit)
        engine.timeScale = options.speed
        app.hub.demoTimeScale = options.speed
        engine.takesNudge = { [weak self] step in self?.takeNudge(step) ?? false }
        self.engine = engine
        ridingProject = project.id
        ridingName = project.name
        routeName = route.name
        frames = FrameStats()
        meter = nil
        countFrom = nil
        lastCounted = nil
        startedAt = Date()
        app.summary = nil
        app.ride = engine
        engine.start()
        skipped = (0, 0)
        if options.startAt > 0, let lap = engine.lapLength { skip(engine) { $0.fastForward(to: lap * self.options.startAt) } }
        phase = .riding
        watch()
    }

    /// Writes the map's folder in this app's maps (Application Support/Maps/<ID>/), off the main thread, so adding it
    /// (`CustomMaps.install`) only has to register it. A new folder is moved into place, so a half-written map is never
    /// read; a folder already there is the same map (its name is its ID).
    nonisolated static func writeInstalled(_ wad: MapWad, id: String, into folder: URL) async throws {
        try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let dir = folder.appendingPathComponent(id, isDirectory: true)
            guard !fm.fileExists(atPath: dir.path) else { return }
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let incoming = folder.appendingPathComponent(".incoming-\(UUID().uuidString)", isDirectory: true)
            do {
                try wad.writeFolder(incoming)
                try fm.moveItem(at: incoming, to: dir)
            } catch {
                try? fm.removeItem(at: incoming)
                throw error
            }
        }.value
    }

    /// The bots: the map's cast in its order (as Bikar's solo rides have them), or without a cast Bikar's own riders.
    static func riders(_ design: RouteDesign, count: Int) -> [BotProfile] {
        guard count > 0 else { return [] }
        let cast = design.castBots(count: count)
        if !cast.isEmpty { return cast }
        let usual = RideSetup().opponentIDs.compactMap(BotProfile.find)
        let rest = BotProfile.roster.filter { b in !usual.contains { $0.id == b.id } }
        return Array((usual + rest).prefix(count))
    }

    /// The most bots a ride on this route can have: the whole cast, or Bikar's riders.
    static func maxBots(_ castCount: Int) -> Int { castCount > 0 ? min(castCount, 32) : TestRideOptions.maxBots }

    /// Sets Bikar's model up for the ride: the route, the kind of ride, the scenery and the power.
    private func configure(_ app: AppModel, designID: String) {
        var setup = app.setup
        setup.request.mapID = designID
        setup.request.solo = options.soloPlan
        setup.scenery.time = options.time
        setup.scenery.weather = options.weather
        app.setup = setup
        if app.profile.ftp != options.threshold { app.profile.ftp = options.threshold }
        var s = app.settings
        s.demoBike = options.power == .simulated
        s.demoPower = options.watts
        s.demoFollowsTargets = options.style == .autopilot
        s.music = options.sound ? .soundtrack : .off
        s.voiceEnabled = false
        app.settings = s
        app.hub.demoFTP = options.threshold
    }

    /// ↑ and ↓ (and the ride screen's Harder and Easier): on the simulated rider holding steady watts, they set the
    /// watts; otherwise they're Bikar's own harder and easier.
    private func takeNudge(_ step: Double) -> Bool {
        guard isRiding, options.power == .simulated, options.style == .steady else { return false }
        options.watts = TestRideOptions.nudged(options.watts, step: step)
        return true
    }

    /// Changes made while riding take effect at once: the speed, the simulated rider's power and style.
    private func applyLive(from old: TestRideOptions) {
        guard isRiding, let app, let engine else { return }
        if options.speed != old.speed {
            engine.timeScale = options.speed
            app.hub.demoTimeScale = options.speed
        }
        if options.watts != old.watts || options.style != old.style || options.power != old.power {
            var s = app.settings
            s.demoBike = options.power == .simulated
            s.demoPower = options.watts
            s.demoFollowsTargets = options.style == .autopilot
            app.settings = s
        }
    }

    /// Steady watts up or down from the panel's buttons.
    func nudgeWatts(_ up: Bool) { options.watts = TestRideOptions.nudged(options.watts, step: up ? 1 : -1) }

    /// Harder or easier, on the autopilot or a trainer: Bikar's own.
    func harder(_ up: Bool) { up ? engine?.harder() : engine?.easier() }

    /// Rides on, as fast as the ride can, to `metres` further round.
    func skipAhead(_ metres: Double) {
        guard let engine, isRiding else { return }
        skip(engine) { $0.fastForward(to: $0.distance + metres) }
    }

    /// The distance and ride time skipped (the start partway round, Skip Ahead), left out of the ride's figures.
    @ObservationIgnored private var skipped: (metres: Double, seconds: Double) = (0, 0)

    private func skip(_ engine: RideEngine, _ jump: (RideEngine) -> Void) {
        let d = engine.distance, t = engine.elapsed
        jump(engine)
        skipped.metres += engine.distance - d
        skipped.seconds += engine.elapsed - t
    }

    // MARK: Ending

    /// Ends the test ride. It isn't saved.
    func end() {
        guard isRiding, let app else { return }
        app.closeRide(save: false)
        finished()
    }

    /// Watches the ride: the frame meter twice a second, and the ride closing from Bikar's own ride screen.
    private func watch() {
        watcher?.cancel()
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, self.isRiding else { return }
                if self.app?.ride == nil { self.finished(); return }
                let r = SceneFrameMeter.latest
                if r != self.meter { self.meter = r }
                // The ride's figures leave out the first seconds of drawing, while the world is still settling in.
                if let r {
                    let from = self.countFrom ?? r.at + 5
                    self.countFrom = from
                    if r.at >= from, r.at > (self.lastCounted ?? 0) {
                        self.lastCounted = r.at
                        self.frames.add(r)
                    }
                }
                if self.showsStatistics { self.applyStatistics() }
            }
        }
    }

    @ObservationIgnored private var lastCounted: Double?
    @ObservationIgnored private var countFrom: Double?
    /// The map added for the ride under way, taken out again after it (Bikar's model checks every added map when it's
    /// made, and a big map would hold up the next launch).
    @ObservationIgnored private var installedID: String?

    private func finished() {
        guard isRiding else { return }
        watcher?.cancel()
        watcher = nil
        if let engine {
            last = TestRideResult(mapName: ridingName, routeName: routeName, rideSeconds: max(engine.elapsed - skipped.seconds, 0),
                                  clockSeconds: Date().timeIntervalSince(startedAt), metres: max(engine.ridden - skipped.metres, 0),
                                  averageWatts: engine.stats.avgPower, position: engine.isRace ? engine.position : nil,
                                  field: engine.fieldSize, finished: engine.phase == .finished && !engine.endedEarly,
                                  frames: frames.isEmpty ? nil : frames)
        }
        // A ride ended from Bikar's own screen shows its results there; here the card under the setup does.
        app?.summary = nil
        app?.hub.demoTimeScale = nil
        engine = nil
        ridingProject = nil
        meter = nil
        phase = .idle
        if let id = installedID {
            installedID = nil
            // Once the ride's 3D view has stopped reading its files.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard let self, !self.isRiding, !self.isPreparing else { return }
                self.app?.customMaps.remove(id)
            }
        }
    }

    // MARK: SceneKit's counters

    private func applyStatistics() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for w in scene.windows { Self.sceneViews(in: w).forEach { $0.showsStatistics = showsStatistics } }
        }
    }

    private static func sceneViews(in view: UIView) -> [SCNView] {
        (view as? SCNView).map { [$0] } ?? view.subviews.flatMap(sceneViews)
    }
}
