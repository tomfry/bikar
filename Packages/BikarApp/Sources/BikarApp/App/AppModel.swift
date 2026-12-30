import Foundation
import Observation
import BikarCore
import BikarTrainers
import BikarWorld

/// Riding on your own against the computer, or with other people over the network.
public enum PlayMode: String, Codable, Sendable { case solo, together }

@MainActor @Observable
public final class AppModel {
    public var profile: RiderProfile {
        didSet {
            persist(profile, "profile")
            hub.demoFTP = profile.ftp
            hub.riderWeightKg = profile.weightKg
            // Every change of threshold goes into its history (as set by hand, unless `setFTP` says otherwise).
            if profile.ftp != oldValue.ftp { fitness.ftpChanged(to: profile.ftp, source: ftpSource ?? .manual) }
            ftpSource = nil
            // Heart-rate zones move with the maximum: the rides' analyses are worked out again.
            if profile.maxHR != oldValue.maxHR { fitness.catchUp() }
        }
    }
    /// Where the next change of threshold comes from (`setFTP`).
    @ObservationIgnored private var ftpSource: FTPSource?
    public var settings: AppSettings {
        didSet {
            persist(settings, "settings")
            hub.configureDemo(power: settings.demoPower, followsTargets: settings.demoFollowsTargets)
            hub.useDemo = settings.demoBike
            hub.prefersMeter = settings.prefersPowerMeter
        }
    }
    public var setup: RideSetup { didSet { persist(setup, "setup") } }
    public var playMode: PlayMode { didSet { persist(playMode, "playMode"); playModeChanged() } }
    public var mp: MultiplayerProfile { didSet { persist(mp, "mp"); refreshCard() } }
    /// The map the "free ride" button rides.
    public var mpMapID: String { didSet { UserDefaults.standard.set(mpMapID, forKey: "bikar.mpMap") } }

    public let hub = TrainerHub()
    public let history = RideHistory()
    public let progress = ProgressStore()
    /// Fitness, fatigue and form, the power curve and your threshold's history, from your rides (Storage/FitnessStore.swift).
    public let fitness: FitnessStore
    public let strava = StravaService()
    /// Apple Health (iPhone and iPad) and intervals.icu: rides out, weight and planned workouts in (AppModel+Links.swift).
    public let health = HealthService()
    public let intervals = IntervalsService()
    /// TrainingPeaks, while the status file names its sign-in helper: rides out, planned workouts in (AppModel+Links.swift).
    public let trainingPeaks = TrainingPeaksService()
    public let spotify = SpotifyService()
    public let net = NetworkService()
    public let checkpoints = RideCheckpoints()
    /// Workouts of your own: imported from files, or built here.
    public let workouts = WorkoutStore()
    /// The training plan you're on, and the plans to choose from (Storage/PlanStore.swift; the calendar is `planSchedule`).
    public let plans = PlanStore()
    /// The welcome message and update notices from bikar.app's status file (Services/AppStatus.swift). The home
    /// screen starts the check and shows what it finds (`appStatusPrompts`).
    public let status = AppStatusService()
    /// Maps the status file offers, downloaded and checked in the background (Services/MapDownloads.swift).
    public let mapDownloads = MapDownloads()
    /// The rider's own maps (.bikarwad files they add, and the maps that come with Bikar) (Services/CustomMaps.swift).
    public let customMaps = CustomMaps()
    /// Star ratings for added maps: offered after a long enough ride, kept from the network, shown on maps' cards
    /// (Multiplayer/MapRatings.swift).
    public let mapRatings = MapRatings()
    /// bikar.app's map gallery: its signed index, the cards' pictures, downloads and submissions (Services/GalleryService.swift).
    public let gallery = GalleryService()
    /// Everyone's totals for the courses on screen, from tally records the ledger's trusted servers sign
    /// (Multiplayer/CourseTallies.swift). Empty, and nothing shows, until a server has published some.
    public let tallies = CourseTallies()
    /// The map screen is open (full screen, over the home screen): from the home screen's map row, or a map file opened.
    public var mapsOpen = false
    /// The workout the status file features, if any (shown at the top of For you).
    public var featuredWorkout: AppStatus.FeaturedWorkout?
    public var mpRide: MultiplayerSession? { didSet { if (mpRide == nil) != (oldValue == nil) { rideStartedOrEnded() } } }

    public enum UploadState: Equatable { case uploading, done(Int), failed(String) }
    public var stravaUploads: [UUID: UploadState] = [:]
    /// The ride's screenshots, taken as it goes (`RideShots`), and what became of each ride's: kept, then added to
    /// Photos (or not allowed to be).
    public let shots = RideShots()
    public enum ShotsState: Equatable { case saving, kept, inPhotos, notAllowed, failed }
    public var rideShots: [UUID: ShotsState] = [:]
    public var ride: RideEngine? { didSet { if (ride == nil) != (oldValue == nil) { rideStartedOrEnded() } } }
    /// The workouts page is open (full screen, over the home screen).
    public var workoutsOpen = false
    /// The private race page, full screen: from its button, or from a `bikar://race/<code>` link (`open(_:)`).
    public var privateRace: PrivateRaceRequest?
    /// Something full screen is over the home screen: a ride, its results, the workouts. On a Mac the home screen
    /// stays in the window underneath, and its 3D view would go on drawing there, so it's put away meanwhile.
    public var homeIsCovered: Bool { ride != nil || mpRide != nil || summary != nil || workoutsOpen || privateRace != nil || mapsOpen }

    /// A link that opens the app. `bikar://race/<code>` (a friend's QR code, scanned with the camera, or the link
    /// they sent) opens the private race page on Join, with the code in. Not in the middle of a ride. A race on a map a
    /// rider added carries the map's ID and where to download it (`?map=…&get=…`, `RaceLink`), and so does its web
    /// link (`https://www.bikar.app/race/<code>…`); a code from a newer Bikar opens the page to say so.
    ///
    /// A map file (a .bikarwad from Files, AirDrop, Mail or Safari's "Open in Bikar") is read and checked, and the map
    /// screen opens to ask before it's added; in the middle of a ride it waits there for the next time it's opened.
    /// (With the private race page open, the page asks: a friend's map, AirDropped while you wait to join their race.)
    public func open(_ url: URL) {
        if url.isFileURL {
            customMaps.offer(fileAt: url)
            if ride == nil, mpRide == nil, privateRace == nil {
                summary = nil
                mapsOpen = true
            }
            return
        }
        guard let link = RaceLink.parse(url), ride == nil, mpRide == nil, PrivateCode.read(link: link) != .invalid else { return }
        summary = nil
        privateRace = PrivateRaceRequest(code: link.code, link: link)
    }

    /// "Race friends on it" (the Map gallery): the map screen closes and the private race page opens on that route.
    public func raceFriends(on designID: String) {
        mapsOpen = false
        // One full-screen page goes before the next comes, or the second never shows.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            privateRace = PrivateRaceRequest(mapID: designID)
        }
    }
    public var summary: RideRecord?
    /// The per-second samples of the ride whose summary is showing, for a ride that isn't in history (a demo-bike
    /// ride, or one that couldn't be written), so its charts still draw.
    @ObservationIgnored public private(set) var summarySamples: (id: UUID, samples: [RideSample])?
    /// Rides the app closed during (a crash, the app being closed, a flat battery), waiting to be saved
    /// or discarded from the home screen.
    public var interrupted: [RideCheckpoint] = []

    @ObservationIgnored private var cachedCourse: (key: String, course: Course)?
    @ObservationIgnored private var worlds: [String: WorldModel] = [:]
    @ObservationIgnored private var worldJobs: [String: Task<WorldModel, Never>] = [:]
    @ObservationIgnored private var checkpointTask: Task<Void, Never>?
    /// The ride that just ended couldn't be written to history: keep its checkpoint as an interrupted ride.
    @ObservationIgnored private var keepCheckpoint = false
    /// Scripted test rides (the UI tests, the screenshot tour) don't checkpoint, so they never leave a
    /// recovery card behind; `-bikar-checkpoints` turns it on for them.
    @ObservationIgnored private let checkpointsOn = !(LaunchFlags.autoRide || LaunchFlags.mpAutoFree || LaunchFlags.mpQuickRace
                                                      || LaunchFlags.mpAutoEvent || LaunchFlags.mpPractice) || LaunchFlags.arguments.contains("-bikar-checkpoints")
    /// How long till the next checkpoint: longer as the ride goes on (`RideCheckpoint.interval`).
    private var checkpointInterval: Duration { RideCheckpoint.interval(elapsed: ride?.elapsed ?? mpRide?.elapsed ?? 0) }

    public init() {
        // The services above (rides, progress, workouts and the rest) are made by now; the launch log times them.
        fitness = FitnessStore(history: history, progress: progress)
        LaunchClock.mark("AppModel: services made")
        profile = Self.load("profile") ?? RiderProfile()
        settings = Self.load("settings") ?? AppSettings()
        // The scenery comes with the course (each map sets its own); only time of day and weather are chosen.
        // An older saved choice is cleared so it can't override the map. (`-bikar-world` still overrides, for testing.)
        var savedSetup: RideSetup = Self.load("setup") ?? RideSetup()
        savedSetup.scenery.world = .auto
        setup = savedSetup
        playMode = Self.load("playMode") ?? .solo
        mp = Self.load("mp") ?? MultiplayerProfile()
        // Riding with others only uses the multiplayer maps. The saved choice is kept until the maps kept on this device
        // have loaded (a downloaded map with a network number may be it), then checked (`checkMultiplayerMap`).
        let savedMap = UserDefaults.standard.string(forKey: "bikar.mpMap") ?? ""
        mpMapID = savedMap.isEmpty ? MapLibrary.multiplayerIDs[0] : savedMap
        if LaunchFlags.multiplayer { playMode = .together } else if LaunchFlags.solo { playMode = .solo }
        if let m = LaunchFlags.mpMap { mpMapID = m }
        if let n = LaunchFlags.mpName { mp.name = n; if mp.flag.isEmpty { mp.flag = "GB" } }
        if LaunchFlags.demoBike { settings.demoBike = true } else if LaunchFlags.noDemoBike { settings.demoBike = false }
        hub.configureDemo(power: settings.demoPower, followsTargets: settings.demoFollowsTargets)
        if let t = LaunchFlags.courseType { setup.request.type = t }
        if let w = LaunchFlags.world { setup.scenery.world = w }
        if let t = LaunchFlags.time { setup.scenery.time = t }
        if let w = LaunchFlags.weather { setup.scenery.weather = w }
        if let s = LaunchFlags.seed { setup.request.seed = s }
        if let v = LaunchFlags.voices { settings.voiceEnabled = v }
        if let m = LaunchFlags.map { setup.request.mapID = m }
        if let m = LaunchFlags.soloMode { setup.request.solo?.mode = m }
        if let w = LaunchFlags.workoutID { setup.request.solo?.workoutID = w; setup.request.solo?.custom = nil; setup.request.solo?.mode = .workout }
        if let cap = LaunchFlags.heartCap { setup.request.solo?.hrCap = cap > 0 ? cap : nil }
        if let f = LaunchFlags.raceFormat { setup.request.solo?.raceFormat = f }
        if let n = LaunchFlags.raceLaps { setup.request.solo?.raceLaps = n }
        if let n = LaunchFlags.rideMinutes { setup.request.solo?.rideMinutes = n }
        hub.demoFTP = profile.ftp
        hub.riderWeightKg = profile.weightKg
        hub.useDemo = settings.demoBike
        hub.prefersMeter = settings.prefersPowerMeter
        hub.start()
        // The status file's parts go to the services that use them, from the saved copy at launch and from bikar.app
        // when it's read. None of it is needed: with no file, every service keeps what's built in.
        status.onApply = { [weak self] file in self?.applyStatus(file) }
        // Maps downloaded before load from disk, with no file and no network. (Not in test and scripted launches, which
        // don't read the file either, so their screens are always the same.)
        // Maps the rider added are read in the background (below), the one the ride is set up on first: `course` is on it as
        // soon as it's ready.
        // (`-bikar-forget-maps` deletes them first, for tests that add one.)
        if LaunchFlags.arguments.contains("-bikar-forget-maps") { customMaps.removeAll() }
        // The maps the maintainers' hide list names (kept from before) never load, and a newer list takes them off.
        customMaps.adoptMaintainersHidden(net.moderation.hiddenMaps)
        mapDownloads.adoptHidden(net.moderation.hiddenMaps)
        net.onHideList = { [weak self] ids in self?.maintainersHidMaps(ids) }
        net.ratings = mapRatings
        // The gallery's ratings summary, once its signature checks out, goes to the ratings (which keep the newest).
        gallery.onRatings = { [weak self] r in self?.mapRatings.adopt(r) }
        // The ledger: the rider's records come from their course log (and stop while Count my rides is off); the
        // gallery's tally keys are trusted for everyone's totals, and a map file's tally can carry its stars.
        net.ledger.log = { [weak self] in self?.progress.progress.courses ?? CourseLog() }
        net.ledger.counting = { [weak self] in self?.mp.countsRides ?? true }
        net.tallies = tallies
        gallery.onGallery = { [weak self] g in
            guard let self else { return }
            self.tallies.adopt(gallery: g, keys: self.gallery.keys)
        }
        tallies.onChange = { [weak self] in self?.mapRatings.talliesChanged() }
        mapRatings.tallied = { [weak self] id in self?.tallies.map(id) }
        // The maps that come with Bikar join them, once (`CustomMaps.addBundled`: not one the rider deleted or hid; a
        // newer version replaces theirs, and a ride set up on it moves with it). Not in Bikar Maps, whose maps are the
        // maker's (`AppConfiguration.addsBundledMaps`), nor with `-bikar-no-bundled-maps` (a device without them, for a
        // test that downloads one).
        let addsBundled = AppConfiguration.addsBundledMaps && !LaunchFlags.arguments.contains("-bikar-no-bundled-maps")
        Task { [weak self] in
            guard let self else { return }
            await customMaps.loadInstalled(first: setup.request.mapID)
            if addsBundled {
                let moved = await customMaps.addBundled()
                if let to = moved[setup.request.mapID] { setup.request.mapID = to }
            }
        }
        if status.setup.source != nil {
            Task { [savedMap] in
                await mapDownloads.loadInstalled()
                checkMultiplayerMap(saved: savedMap)
            }
        } else {
            checkMultiplayerMap(saved: savedMap)
        }
        fitness.profile = { [weak self] in self?.profile ?? RiderProfile() }
        #if DEBUG
        FitnessDemo.apply(self)
        #endif
        // Rides saved before their analyses were kept are worked through in the background, once launch has settled.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            self?.fitness.catchUp()
        }
        // Queued before any new ride can checkpoint, so a ride left over from last time is set aside first.
        checkpoints.interrupted { [weak self] found in
            Task { @MainActor in self?.adoptInterrupted(found) }
        }
    }

    /// The saved free-ride map, once the maps kept on this device have loaded: one that isn't for riding with others (any
    /// more) falls back to the first that is. A launch flag's choice stands.
    private func checkMultiplayerMap(saved: String) {
        guard mpMapID == saved, !MapLibrary.isMultiplayer(mpMapID) else { return }
        mpMapID = MapLibrary.multiplayerIDs[0]
    }

    /// The course the setup screen is showing, regenerated only when its inputs change. The map the request resolves
    /// to is part of the key: a map that registers (or goes) after a course was made for its id makes a new one.
    public var course: Course {
        // A map the rider added joins the library when it's been read, a moment after launch: this asks again then.
        _ = customMaps.installed.count
        var req = setup.request
        if req.mapID == "auto" { req.mapID = MapLibrary.auto(for: req.type, world: setup.scenery.world, seed: req.seed).id }
        let key = "\(req)|\(req.design.id)|\(profile.ftp)|\(profile.weightKg)"
        if let c = cachedCourse, c.key == key { return c.course }
        let c = CourseGenerator.make(req, ftp: profile.ftp, mass: profile.systemMass)
        cachedCourse = (key, c)
        return c
    }

    /// Your racing category and what moves you up, from your declared FTP and weight and what you've earned on
    /// every device.
    public var racing: CategoryStatus { progress.progress.category(ftp: profile.ftp, weightKg: profile.weightKg) }

    /// The map today's course is laid out on.
    public var design: RouteDesign { course.request.design }

    var opponents: [BotProfile] { setup.opponentIDs.compactMap(BotProfile.find) }
    /// The solo ride's mode and options.
    public var solo: SoloPlan {
        get { setup.request.solo ?? SoloPlan() }
        set { setup.request.solo = newValue }
    }
    /// Who rides with you. Only a race asks who: just riding, you're with the riders you last raced (or all twelve if you
    /// raced no one). A workout is ridden with three of them, who do the efforts with you, unless you've chosen to ride it
    /// alone; the ramp test is always ridden alone.
    public var rideOpponents: [BotProfile] {
        let usual = opponents.isEmpty ? RideSetup().opponentIDs.compactMap(BotProfile.find) : opponents
        let riders: [BotProfile]
        switch solo.mode {
        case .race: riders = opponents
        case .justRide: riders = usual
        case .workout: riders = solo.company && !solo.chosenWorkout.isTest ? Array(usual.prefix(3)) : []
        }
        if let n = LaunchFlags.bunch, solo.mode == .justRide {
            return Array((BotProfile.roster + BotCast.all.filter { $0.profile == nil }.map(\.voice)).prefix(n))
        }
        // On a map with a cast (cast.json), the bots are its riders: as many as there would have been.
        let cast = design.castBots(count: riders.count)
        return cast.isEmpty ? riders : cast
    }

    // MARK: Workouts

    /// Every workout there is to choose from: the library, then your own.
    public var allWorkouts: [Workout] { Workout.library + workouts.saved.map(\.workout) + workouts.files }

    /// Your rides as training load sees them: stress from power, or from heart rate for a ride without (`FitnessStore`).
    public var trainingRides: [TrainingRide] { fitness.trainingRides }

    /// Today's suggestion, from the last few weeks' riding, at about the length you last chose.
    public var workoutAdvice: WorkoutAdvice {
        let chosen = solo.chosenWorkout
        return WorkoutAdvisor.advise(trainingRides, minutes: chosen.isTest ? 45 : chosen.minutes)
    }

    /// The last time you rode a workout, and how it went.
    public func lastResult(for workoutID: String) -> RideRecord? { history.rides.first { $0.workoutID == workoutID } }

    /// How many times you've finished a workout: saved rides only, so never a ride on the demo bike (those aren't
    /// kept, and any from before that rule carry "demo bike" in their subtitle).
    public func completions(of workoutID: String) -> Int {
        history.rides.reduce(0) { n, r in
            n + (r.workoutID == workoutID && r.completed && !r.courseSubtitle.contains("demo bike") ? 1 : 0)
        }
    }

    /// A higher threshold, if your hard efforts since it was last set (in the last 90 days) say you have one, and you
    /// haven't turned it down (`FTPDetector`).
    public var ftpSuggestion: FTPRise? { fitness.rise }

    /// Sets your threshold, noting where it came from: a ramp test, or a rise you confirmed. (Set by hand, it's just
    /// `profile.ftp`.)
    public func setFTP(_ watts: Double, source: FTPSource) {
        guard watts != profile.ftp else { return }
        ftpSource = source
        profile.ftp = watts
    }

    /// Changes the solo ride's options in one go.
    public func updateSolo(_ change: (inout SoloPlan) -> Void) {
        var plan = solo
        change(&plan)
        solo = plan
    }

    /// Chooses a workout and switches the solo ride to Workout mode.
    public func chooseWorkout(_ w: Workout) {
        var plan = solo
        plan.choose(w)
        plan.mode = .workout
        solo = plan
    }

    /// The world as the ride draws it (`WorldModel.ridden`): the setup screen's own, but on a ride that's Mars all the way
    /// round a map with other countries too, whose land beyond Mars it leaves out.
    public func riddenWorld(for course: Course, scenery: SceneryChoice) async -> WorldModel {
        let whole = await world(for: course, scenery: scenery)
        return await Task.detached(priority: .userInitiated) { whole.ridden() }.value
    }

    /// The 3D world for a course and scenery, built once in the background and shared by the setup
    /// screen's map and the ride.
    public func world(for course: Course, scenery: SceneryChoice) async -> WorldModel {
        let key = WorldModel.cacheKey(course, scenery)
        if let w = worlds[key] { return w }
        let job: Task<WorldModel, Never>
        if let running = worldJobs[key] {
            job = running
        } else {
            job = Task.detached(priority: .userInitiated) { WorldModel(course: course, choice: scenery) }
            worldJobs[key] = job
        }
        let w = await job.value
        worldJobs[key] = nil
        if let kept = worlds[key] { return kept }
        // A build nobody waits for any more (the screen that asked has gone) isn't kept; nor, on a 4 GB device, is
        // any world but the ride's while a ride is on: either would sit in memory beside the one being ridden.
        guard Self.keepsWorld(key, rideKey: rideWorldKey, tight: MapMemory.tight, cancelled: Task.isCancelled) else { return w }
        // A few worlds kept, so going back to a course is instant; on a 4 GB device just the last one besides this.
        // The models their maps read go with them (read again by the next world that wants them).
        if worlds.count > (MapMemory.tight ? 1 : 3) {
            worlds.removeAll()
            AppPlatform.releaseModels()
        }
        worlds[key] = w
        return w
    }

    /// The cache key of the world a ride in progress rides in, if one is.
    private var rideWorldKey: String? {
        if let r = ride { return WorldModel.cacheKey(r.baseCourse, setup.scenery) }
        if let s = mpRide { return WorldModel.cacheKey(s.course, setup.scenery) }
        return nil
    }

    /// On a 4 GB device a ride keeps only its own world: the others the setup screen built go (and are built again
    /// when they're next wanted).
    private func keepOnlyTheRidesWorld() {
        let kept = Self.worldsDuringRide(worlds, rideKey: rideWorldKey, tight: MapMemory.tight)
        guard kept.count < worlds.count else { return }
        worlds = kept
        AppPlatform.releaseModels()
    }

    /// Whether a world just built (`key`) goes in the cache: not if nobody waits for it any more (`cancelled`), nor, on a
    /// 4 GB device (`tight`), while a ride is on in another world (`rideKey`).
    nonisolated static func keepsWorld(_ key: String, rideKey: String?, tight: Bool, cancelled: Bool) -> Bool {
        !cancelled && !(tight && rideKey.map { $0 != key } ?? false)
    }

    /// The cached worlds a ride keeps: on a 4 GB device (`tight`) only its own, otherwise all of them.
    nonisolated static func worldsDuringRide<W>(_ worlds: [String: W], rideKey: String?, tight: Bool) -> [String: W] {
        guard tight, let rideKey else { return worlds }
        return worlds.filter { $0.key == rideKey }
    }

    /// What the world will be for the current setup, without building it.
    public var plan: WorldPlan { WorldPlan.make(course: course, choice: setup.scenery) }

    func shuffleCourse() { setup.request.seed = UInt64.random(in: 1...9_999_999) }

    public func toggleOpponent(_ id: String) {
        if let i = setup.opponentIDs.firstIndex(of: id) {
            setup.opponentIDs.remove(at: i)
        } else {
            setup.opponentIDs.append(id)
        }
    }

    // MARK: The status file

    /// Hands the status file's parts to the services: where Strava's sign-in helper is (so it can move hosts without
    /// an app update), the specials, the signed lists, the maps, the featured workout, and whether riding with others
    /// is open on this version.
    private func applyStatus(_ file: AppStatus) {
        switch file.helper("strava") {
        case .address(let url): strava.useHelper(url)
        case .builtIn: strava.useHelper(nil)
        case .keep: break
        }
        // TrainingPeaks is offered only while the file names its sign-in helper (`helpers.trainingpeaks`): no built-in one.
        switch file.helper("trainingpeaks") {
        case .address(let url): trainingPeaks.useHelper(url)
        case .builtIn: trainingPeaks.useHelper(nil)
        case .keep: break
        }
        // The gallery's submission function can move within bikar.app's functions too (`helpers.gallery`).
        switch file.helper("gallery") {
        case .address(let url): gallery.submitURL = url
        case .builtIn: gallery.submitURL = MapSubmission.defaultHelper
        case .keep: break
        }
        EventCalendar.specials = file.specials
        if let list = file.hideList, net.adoptHideList(list) { log("adopted hide list v\(list.version)") }
        if let start = file.network.start, net.adoptNetworkStart(start) {
            log("adopted network starting points v\(start.version): \(start.routers.count) routers, \(start.nodes.count) nodes")
        }
        if !file.maps.isEmpty { mapDownloads.offer(file.maps) }
        featuredWorkout = file.featuredWorkout
        let (gate, why) = file.networkGate(for: status.setup.device, current: status.setup.current)
        log(why)
        let wasGated = net.gate != nil
        net.gate = gate
        // Off the network straight away, unless a ride with others is under way: it finishes first (a ride is never
        // interrupted), and the next one can't start. Back on when the file opens it again.
        if gate != nil, mpRide == nil { net.stop() }
        if gate == nil, wasGated { goOnline() }
    }

    private func log(_ line: String) { print("[status] \(line)") }

    // MARK: Riding with others

    private func playModeChanged() {
        if playMode == .together { goOnline() } else { net.stop() }
    }

    /// Joins the network (making your rider key first, if this is the first time).
    public func goOnline() {
        guard playMode == .together else { return }
        // A special added since launch should be on the calendar: read the file again if it's been a while.
        status.refresh(ifOlderThan: 15 * 60)
        guard net.gate == nil else { return }
        // The saved gallery (from disk, nothing fetched): its tally keys say whose totals to believe.
        gallery.loadSaved()
        Task {
            await net.ensureIdentity()
            guard playMode == .together, !net.isRunning, net.gate == nil, let card = net.card(profile: profile, mp: mp, kit: progress.progress.kit) else { return }
            net.start(card: card)
        }
    }

    /// Changes your kit, and tells riders you're with straight away.
    public func setKit(_ kit: Kit) {
        progress.setKit(kit)
        refreshCard()
    }

    private func refreshCard() {
        if let card = net.card(profile: profile, mp: mp, kit: progress.progress.kit) { net.update(card: card) }
    }

    /// A newer hide list names maps: they go from this device, and a ride set up on one of them moves to Auto.
    private func maintainersHidMaps(_ ids: Set<String>) {
        let gone = customMaps.adoptMaintainersHidden(ids) + mapDownloads.adoptHidden(ids)
        if gone.contains(setup.request.mapID) { setup.request.mapID = "auto" }
        if gone.contains(mpMapID) { mpMapID = MapLibrary.multiplayerIDs[0] }
    }

    public func startMultiplayer(_ event: EventSpec) {
        // Riding with others is off on this version (the home screen says why).
        guard net.gate == nil else { return }
        var event = event
        // A race already under way that no person is racing: a heat of it for you, starting in a minute or so, which
        // the servers (or your device) fill with bots. With someone racing it, you ride along.
        let now = Date()
        if event.allowsHeat(at: now) {
            let races = Set(event.categoryRaces.map(\.race64) + [event.race64, event.open.race64])
            let racing = net.snapshot.peers.contains { p in
                p.card?.role == .rider && p.card?.isBot != true && p.stateAge < 20 && races.contains(p.state?.race ?? 0)
            }
            if !racing { event = event.heat(at: EventSpec.heatStart(joining: now)) }
        }
        // Never on a map that's hidden (by the rider, or by the maintainers' list).
        if let map = event.mapWad, customMaps.isHidden(map) { return }
        // Riding with others is being online. A friend's race link can be opened in Solo, where the network is off and
        // `goOnline` does nothing: joining switches to With others (which goes online), or the rider waited in the pen
        // with nobody able to see them.
        if playMode != .together { playMode = .together }
        goOnline()
        let s = MultiplayerSession(event: event, profile: profile, settings: settings, kit: progress.progress.kit, mp: mp, hub: hub, net: net)
        s.onProfileChange = { [weak self] p in
            guard let self else { return }
            var m = self.mp
            m.thumbsGiven = p.thumbsGiven; m.thumbsReceived = p.thumbsReceived; m.races = p.races
            m.podiums = p.podiums; m.wins = p.wins; m.seriesPoints = p.seriesPoints; m.ridden.formUnion(p.ridden)
            self.mp = m
        }
        mpRide = s
        keepOnlyTheRidesWorld()
        shots.begin(s)
        s.start()
    }

    /// A free ride (or ghost race) on a map, starting now.
    public func freeRide(_ mapID: String, ghost: Bool = false) {
        startMultiplayer(EventSpec(mode: ghost ? .ghost : .freeRide, mapID: mapID, laps: 0, start: Date()))
    }

    public func closeMultiplayer(save: Bool) {
        guard let s = mpRide else { return }
        s.end()
        s.shutdown()
        summarySamples = (s.id, s.samples)
        if save && s.elapsed > 60 && (s.demoRide || settings.demoBike) {
            // As solo: a demo-bike ride shows its summary, marked, and is never kept.
            shots.discard()
            var record = s.makeRecord()
            record.courseSubtitle += " · " + tr("demo bike, not saved", comment: "Ride results: added after what the ride was, for a ride on the demo bike.")
            record.demo = true
            mapRatings.rideEnded(record, design: s.design, samples: nil, demo: true)
            mpRide = nil
            summary = record
        } else if save && s.elapsed > 60 {
            var record = s.makeRecord()
            let facts = s.rideFacts(record)
            // Written first, then scored: a ride that can't be written (a full disk) earns nothing yet and is kept
            // as an interrupted ride to save later, rather than lost with its checkpoint.
            if history.add(record, samples: s.samples, sync: false) {
                keepShots(for: record.id)
                fitness.analyse(record, samples: s.samples)
                record.rewards = progress.apply(facts)
                history.update(record)
                let samples = history.localFiles(record.id).samples
                countCourse(facts, samples: samples)
                mapRatings.rideEnded(record, design: s.design, samples: samples)
                mpRide = nil
                summary = record
                if settings.stravaAutoUpload && strava.isConnected { uploadToStrava(record) }
                sendToLinks(record)
            } else {
                shots.discard()
                keepUnsavedRide()
                mpRide = nil
                record.courseSubtitle += " · " + tr("couldn't be saved (is storage full?). It's kept to save from the home screen", comment: "Ride results: added after what the ride was, when it couldn't be saved.")
                summary = record
            }
        } else {
            shots.discard()
            mpRide = nil
        }
    }

    public func startRide() {
        // Set up on an added map that's still being read, just after launch: the ride starts once it's ready.
        if !customMaps.loaded, setup.request.mapID != "auto", MapLibrary.find(setup.request.mapID) == nil {
            Task {
                while !customMaps.loaded, MapLibrary.find(setup.request.mapID) == nil { try? await Task.sleep(for: .milliseconds(50)) }
                if ride == nil { startRide() }
            }
            return
        }
        let c = course
        let riders = rideOpponents
        let forms = Dictionary(uniqueKeysWithValues: riders.map { ($0.id, progress.form(for: $0.id)) })
        // Every segment best on this course, by place (`Course.segmentRecordKey`): those on a fork's other road too, which
        // aren't among the course's segments until the fork is taken.
        let segmentPrefix = "\(c.recordKey)|seg@"
        let priorSegments = progress.progress.segmentBests.filter { $0.key.hasPrefix(segmentPrefix) }.mapValues(\.time)
        let priorPower = Dictionary(uniqueKeysWithValues: Progress.powerWindows.compactMap { w in progress.powerRecord(w).map { (w, $0) } })
        let engine = RideEngine(course: c, profile: profile, settings: settings, difficulty: setup.difficulty,
                                opponents: riders, hub: hub, plan: plan, kit: JerseyTesting.ridden(progress.progress.kit),
                                forms: forms, priorPower: priorPower, priorSegments: priorSegments)
        ride = engine
        keepOnlyTheRidesWorld()
        shots.begin(engine)
        engine.start()
    }

    /// Leaves the ride screen. Rides over a minute are saved and their summary shown.
    public func closeRide(save: Bool) {
        guard let engine = ride else { return }
        engine.end()
        engine.shutdown()
        summarySamples = (engine.id, engine.samples)
        if save && engine.elapsed > 60 && (engine.demoRide || settings.demoBike) {
            // A demo-bike ride is never kept: no history, no XP, no form or records against the rivals. Its summary
            // still shows, marked as such.
            shots.discard()
            var record = engine.makeRecord()
            record.courseSubtitle += " · " + tr("demo bike, not saved", comment: "Ride results: added after what the ride was, for a ride on the demo bike.")
            record.demo = true
            mapRatings.rideEnded(record, design: engine.course.request.design, samples: nil, demo: true)
            ride = nil
            summary = record
        } else if save && engine.elapsed > 60 {
            var record = engine.makeRecord()
            let facts = engine.rideFacts(record)
            // Written first, then scored: see closeMultiplayer.
            if history.add(record, samples: engine.samples, sync: false) {
                keepShots(for: record.id)
                fitness.analyse(record, samples: engine.samples)
                record.rewards = progress.apply(facts)
                history.update(record)
                let samples = history.localFiles(record.id).samples
                countCourse(facts, samples: samples)
                mapRatings.rideEnded(record, design: engine.course.request.design, samples: samples)
                ride = nil
                summary = record
                if settings.stravaAutoUpload && strava.isConnected { uploadToStrava(record) }
                sendToLinks(record)
            } else {
                shots.discard()
                keepUnsavedRide()
                ride = nil
                record.courseSubtitle += " · " + tr("couldn't be saved (is storage full?). It's kept to save from the home screen", comment: "Ride results: added after what the ride was, when it couldn't be saved.")
                summary = record
            }
        } else {
            shots.discard()
            ride = nil
        }
    }

    /// Keeps the ride's screenshots (each taken as you rode: none now, when you've stopped) and, with the setting on,
    /// adds them to Photos.
    private func keepShots(for id: UUID) {
        let taking = shots.finish()
        rideShots[id] = .saving
        let toPhotos = settings.saveRideShots
        Task {
            let kept = await taking.value
            let urls = RideShotStore.save(kept, for: id)
            guard !urls.isEmpty else { rideShots[id] = nil; return }
            guard toPhotos else { rideShots[id] = .kept; return }
            rideShots[id] = switch await PhotoSaver.add(urls) {
            case .saved: .inPhotos
            case .notAllowed: .notAllowed
            case .failed: .failed
            }
        }
    }

    /// Adds a kept ride's screenshots to Photos (from its results).
    public func addShotsToPhotos(_ id: UUID) {
        let urls = RideShotStore.urls(for: id)
        guard !urls.isEmpty else { return }
        rideShots[id] = .saving
        Task {
            rideShots[id] = switch await PhotoSaver.add(urls) {
            case .saved: .inPhotos
            case .notAllowed: .notAllowed
            case .failed: .failed
            }
        }
    }

    // MARK: Checkpoints and interrupted rides

    /// A ride started (checkpoint it every 30 seconds) or ended normally (its checkpoint goes: it was
    /// saved to history or discarded).
    private func rideStartedOrEnded() {
        MacApp.riding(ride != nil || mpRide != nil)
        checkpointTask?.cancel()
        checkpointTask = nil
        if ride == nil && mpRide == nil {
            if keepCheckpoint {
                keepCheckpoint = false
                checkpoints.setAside()
            } else {
                checkpoints.clear()
            }
        } else if checkpointsOn {
            checkpointTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: self?.checkpointInterval ?? .seconds(30))
                    guard !Task.isCancelled else { return }
                    self?.checkpoint()
                }
            }
        }
    }

    /// Saves the ride so far, as if you'd pressed "End and save" now: if the app closes, it can be saved
    /// from the home screen next time. Like `closeRide`, a ride of a minute or less isn't kept, and nor is a ride on
    /// the demo bike (it would come back as a real ride, with its XP).
    public func checkpoint() {
        guard checkpointsOn, let cp = currentCheckpoint() else { return }
        checkpoints.save(cp)
    }

    private func currentCheckpoint() -> RideCheckpoint? {
        guard !settings.demoBike else { return nil }
        if let engine = ride, engine.elapsed > 60, !engine.demoRide {
            var record = engine.makeRecord()
            // "End and save" mid-ride marks it unfinished; a ride that reached the end keeps its result.
            record.completed = engine.reachedTheEnd
            return RideCheckpoint(savedAt: Date(), facts: engine.rideFacts(record), samples: engine.samples)
        } else if let s = mpRide, s.elapsed > 60, !s.demoRide {
            let record = s.makeRecord()
            return RideCheckpoint(savedAt: Date(), facts: s.rideFacts(record), samples: s.samples)
        }
        return nil
    }

    /// The ride being closed couldn't be written to history: checkpoint it now and keep that checkpoint as an
    /// interrupted ride (offered on the home screen), instead of deleting it when the ride closes.
    private func keepUnsavedRide() {
        guard checkpointsOn, let cp = currentCheckpoint() else { return }
        checkpoints.save(cp)
        keepCheckpoint = true
        interrupted.removeAll { $0.id == cp.id }
        interrupted.insert(cp, at: 0)
    }

    private func adoptInterrupted(_ found: [RideCheckpoint]) {
        // Saved, but the app closed before its checkpoint was deleted: nothing to recover.
        let saved = Set(history.rides.map(\.id))
        for cp in found where saved.contains(cp.id) { checkpoints.remove(cp.id) }
        interrupted = found.filter { !saved.contains($0.id) }
    }

    /// Saves an interrupted ride exactly as "End and save" would have: its rewards, history, the summary,
    /// and Strava if automatic upload is on. It's marked as recovered.
    public func saveInterrupted(_ cp: RideCheckpoint) {
        guard interrupted.contains(where: { $0.id == cp.id }) else { return }
        interrupted.removeAll { $0.id == cp.id }
        let facts = cp.recoveredFacts
        var record = facts.record
        guard history.add(record, samples: cp.samples, sync: false) else {
            // Still can't be written: it stays where it is, to try again.
            interrupted.append(cp)
            return
        }
        fitness.analyse(record, samples: cp.samples)
        record.rewards = progress.apply(facts)
        history.update(record)
        // It ended when it was last checkpointed.
        countCourse(facts, samples: history.localFiles(record.id).samples, end: cp.savedAt)
        checkpoints.remove(cp.id)
        summary = record
        if settings.stravaAutoUpload && strava.isConnected { uploadToStrava(record) }
        sendToLinks(record)
    }

    /// A saved ride with a whole lap of a map's course goes into the course log (`CourseCounting`), so its count goes up
    /// on every device, and to the ledger at once if the node is running (otherwise the next time it starts). Never a
    /// bot's: only the rider's own rides are saved here.
    private func countCourse(_ facts: ProgressStore.RideFacts, samples: Data?, end: Date = Date()) {
        let design = facts.designID.flatMap(MapLibrary.find)
        guard let ride = CourseCounting.ride(facts, design: design, samples: samples, end: end), progress.count(ride) != nil else { return }
        net.catchUpLedger()
    }

    /// How much a course is ridden, for its card: the rider's own rides on it, and everyone's from trusted tallies.
    public func courseCount(_ design: RouteDesign) -> CourseCount {
        CourseCount.of(design, log: progress.progress.courses, tally: tallies.course(design))
    }

    /// Count my rides (Settings › Privacy) was turned on or off: on, what's been ridden since goes to the ledger now if
    /// the node is running.
    public func setCountRides(_ on: Bool) {
        mp.countRides = on
        net.catchUpLedger()
    }

    public func discardInterrupted(_ cp: RideCheckpoint) {
        interrupted.removeAll { $0.id == cp.id }
        checkpoints.remove(cp.id)
    }

    public func uploadToStrava(_ record: RideRecord) {
        guard strava.isConnected, stravaUploads[record.id] != .uploading else { return }
        // A ride from another device whose samples haven't arrived would go up as an empty activity.
        guard history.has(record.id), history.hasSamples(record.id) else {
            stravaUploads[record.id] = .failed(tr("This ride's data is still downloading from iCloud. Try again shortly."))
            return
        }
        guard let fit = history.exportFIT(record) else {
            stravaUploads[record.id] = .failed(tr("Couldn't write the ride file."))
            return
        }
        stravaUploads[record.id] = .uploading
        Task {
            do {
                let activity = try await strava.upload(fit: fit, record: record)
                history.setStravaActivity(record.id, activity: activity)
                stravaUploads[record.id] = .done(activity)
            } catch {
                stravaUploads[record.id] = .failed(error.localizedDescription)
            }
        }
    }

    /// Strava activity for a ride, if it has been uploaded (this session or before).
    public func stravaActivity(for id: UUID) -> Int? {
        if case .done(let a) = stravaUploads[id] { return a }
        return history.rides.first { $0.id == id }?.stravaActivityID
    }

    private func persist<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: "bikar.\(key)") }
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: "bikar.\(key)") else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
