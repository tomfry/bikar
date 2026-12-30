import Foundation
import os
#if canImport(Metal)
import Metal
#endif
#if canImport(UIKit)
import UIKit
#endif

public struct RiderProfile: Codable, Equatable, Sendable {
    /// Empty until the rider gives one (Settings > Name, weight & heart rate): the ride calls them "You".
    public var name: String = ""
    public var ftp: Double = 250
    public var weightKg: Double = 78
    public var maxHR: Double = 185
    /// Year of birth (optional), for your age band in races. Only the band goes on the network, never the year.
    public var birthYear: Int? = nil
    /// Optional: nil is "Prefer not to say", and then nothing goes on the network.
    public var gender: RiderGender? = nil

    /// Rider plus a virtual road bike.
    public var systemMass: Double { weightKg + 9 }
    public var wattsPerKg: Double { ftp / max(weightKg, 1) }

    public static var currentYear: Int { Calendar(identifier: .gregorian).component(.year, from: Date()) }

    /// The years of birth the profile takes: 1920 to ten years ago.
    public static func birthYears(in year: Int = currentYear) -> ClosedRange<Int> { 1920...(year - 10) }

    /// The age you turn this year (racing age), if you've given a year of birth.
    public func racingAge(in year: Int = currentYear) -> Int? {
        guard let b = birthYear, Self.birthYears(in: year).contains(b) else { return nil }
        return AgeBand.racingAge(birthYear: b, in: year)
    }

    /// Your age band this year: it moves on by itself on 1 January.
    public func ageBand(in year: Int = currentYear) -> AgeBand? { racingAge(in: year).map(AgeBand.of(age:)) }

    public init(
        name: String = "", ftp: Double = 250, weightKg: Double = 78, maxHR: Double = 185, birthYear: Int? = nil,
        gender: RiderGender? = nil) {
        self.name = name
        self.ftp = ftp
        self.weightKg = weightKg
        self.maxHR = maxHR
        self.birthYear = birthYear
        self.gender = gender
    }
}

extension RiderProfile {
    /// Tolerates profiles saved by older builds: missing keys take their defaults, and a year of birth out of range
    /// or a gender this version doesn't know counts as not given.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = RiderProfile()
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? d.name
        ftp = (try? c.decodeIfPresent(Double.self, forKey: .ftp)) ?? d.ftp
        weightKg = (try? c.decodeIfPresent(Double.self, forKey: .weightKg)) ?? d.weightKg
        maxHR = (try? c.decodeIfPresent(Double.self, forKey: .maxHR)) ?? d.maxHR
        birthYear = ((try? c.decodeIfPresent(Int.self, forKey: .birthYear)) ?? nil).flatMap { Self.birthYears().contains($0) ? $0 : nil }
        gender = (try? c.decodeIfPresent(RiderGender.self, forKey: .gender)) ?? nil
    }
}

public enum Units: String, Codable, CaseIterable, Identifiable, Sendable {
    case metric, imperial
    public var id: String { rawValue }
    public var title: String {
        self == .metric ? tr("Kilometres", comment: "Settings › Units: distances in kilometres. Short.")
            : tr("Miles", comment: "Settings › Units: distances in miles. Short.")
    }
}

public enum ChatFrequency: String, Codable, CaseIterable, Identifiable, Sendable {
    case quiet, normal, chatty
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .quiet: tr("Quiet", comment: "Settings › Banter: how often the riders talk: rarely. Short.")
        case .normal: tr("Normal", comment: "Settings › Banter: how often the riders talk. Short.")
        case .chatty: tr("Chatty", comment: "Settings › Banter: how often the riders talk: a lot. Short.")
        }
    }
}

public enum MusicSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case soundtrack, spotify, off
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .soundtrack: tr("Bikar soundtrack", comment: "Settings › Music: Bikar's own music, made as you ride. Short.")
        case .spotify: "Spotify"
        case .off: tr("Off", comment: "Settings › Music: no music. Short.")
        }
    }
}

/// How much the 3D ride draws. The numbers each level sets are in `GraphicsProfile` (BikarEngine's Ride3D).
public enum GraphicsQuality: String, Codable, CaseIterable, Identifiable, Sendable {
    /// For the newest chips (A17 Pro, A18, M3 and later, with 8 GB): Spectacular's look with more pixels,
    /// the longest view, trees and rocks further out, and the most detailed models (`.hi.obj`).
    case ultra
    /// Everything: full resolution, anti-aliasing, bloom and film effects, the longest view.
    case spectacular
    /// Bloom kept, film effects and anti-aliasing off, a shorter view, fewer roadside extras.
    case balanced = "batterySaver"
    /// For older iPhones and iPads: no post-processing, a lower resolution and a short, foggy view, so the frame rate
    /// holds up.
    case smooth
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .ultra: tr("Ultra", comment: "Settings › Graphics: the top level, for the newest chips. Short.")
        case .spectacular: tr("Detailed", comment: "Settings › Graphics: the highest level. Short.")
        case .balanced: tr("Moderate", comment: "Settings › Graphics: the middle level. Short.")
        case .smooth: tr("Basic", comment: "Settings › Graphics: the lowest level, for older devices. Short.")
        }
    }

    /// What the level draws, in plain facts (from GraphicsProfile).
    public var facts: String {
        switch self {
        case .ultra: tr("Detailed's look with more pixels, sharper edges, scenery out to 4 km, trees further out and the most detailed models",
                        comment: "Settings › Graphics: what the Ultra level draws, after its name and a colon. Detailed is the next level's name. Lower case.")
        case .spectacular: tr("full resolution, anti-aliasing, sun shadows, glow and film effects, scenery out to 2.7 km",
                              comment: "Settings › Graphics: what the Detailed level draws, after its name and a colon. Lower case.")
        case .balanced: tr("about half the pixels, glow and lighter sun shadows kept, no anti-aliasing or film effects, scenery to 1.9 km, two-thirds of the trees and roadside extras",
                           comment: "Settings › Graphics: what the Moderate level draws, after its name and a colon. Lower case.")
        case .smooth: tr("about a third of the pixels, no glow or effects, scenery to 1.4 km with fog beyond, under half the trees and roadside extras",
                         comment: "Settings › Graphics: what the Basic level draws, after its name and a colon. Lower case.")
        }
    }

    /// "this iPad (Apple A14)": the device and its chip, for the recommendation.
    @MainActor public static var deviceDescription: String {
        #if !canImport(Darwin)
        let kind = tr("this device", comment: "Settings › Graphics: 'Recommended for this device' (not an Apple one). Lower case.")
        #elseif targetEnvironment(macCatalyst) || !canImport(UIKit)
        let kind = tr("this Mac", comment: "Settings › Graphics: 'Recommended for this Mac'. Lower case.")
        #else
        let kind = UIDevice.current.userInterfaceIdiom == .pad ? tr("this iPad", comment: "Settings › Graphics: 'Recommended for this iPad'. Lower case.")
            : tr("this iPhone", comment: "Settings › Graphics: 'Recommended for this iPhone'. Lower case.")
        #endif
        #if canImport(Metal)
        guard let gpu = MTLCreateSystemDefaultDevice()?.name else { return kind }
        let chip = gpu.replacingOccurrences(of: " GPU", with: "")
        return "\(kind) (\(chip))"
        #else
        return kind
        #endif
    }

    /// Why `recommended` is what it is, in a sentence.
    public static var recommendationReason: String {
        switch recommended {
        case .ultra: tr("Its chip is one of the newest: it draws the most detail at a steady frame rate.",
                        comment: "Settings › Graphics: why the Ultra level is recommended for this device.")
        case .spectacular: tr("Its chip draws everything at a steady frame rate.", comment: "Settings › Graphics: why the Detailed level is recommended for this device.")
        case .balanced: tr("Detailed needs an A15, M1 or newer chip to hold a steady frame rate.",
                           comment: "Settings › Graphics: why Moderate is recommended. Detailed is the highest level's name; A15 and M1 are chips.")
        case .smooth: tr("Its chip is from before the A14: Basic keeps the frame rate steady.",
                         comment: "Settings › Graphics: why Basic is recommended. Basic is the lowest level's name; A14 is a chip.")
        }
    }

    /// One level down (Smooth stays Smooth).
    public var lower: GraphicsQuality {
        switch self {
        case .ultra: .spectacular
        case .spectacular: .balanced
        case .balanced, .smooth: .smooth
        }
    }

    /// Whether this device's chip can draw Ultra (Apple9: A17 Pro, A18, M3 and later). Settings offers it only there,
    /// and a ride on another device draws Detailed in its place.
    /// Without Metal (Linux, Android, Windows) the chip isn't known here: no Ultra, and the middle level recommended,
    /// until the engine there says what it draws on.
    #if canImport(Metal)
    public static let ultraCapable: Bool = MTLCreateSystemDefaultDevice()?.supportsFamily(.apple9) ?? false
    #else
    public static let ultraCapable = false
    #endif

    /// The levels Settings offers on this device.
    public static var offered: [GraphicsQuality] { ultraCapable ? allCases : allCases.filter { $0 != .ultra } }

    /// The level for this device's graphics chip: the newest (Apple9's A17 Pro, A18, M3 and later) with 8 GB get Ultra,
    /// Apple-designed GPUs from the A15/M1 up everything else, the A14, A12X and A12Z the middle level, and the rest (the A10,
    /// the oldest iOS 18 runs on, to the A13) the smooth one. An Intel Mac with a graphics card of its own gets the middle level; one with
    /// only the processor's built-in graphics the smooth one.
    public static let recommended: GraphicsQuality = {
        #if canImport(Metal)
        guard let gpu = MTLCreateSystemDefaultDevice() else { return .balanced }
        if gpu.supportsFamily(.apple9) && ProcessInfo.processInfo.physicalMemory >= 7_500_000_000 { return .ultra }
        if gpu.name.contains(" M") || gpu.supportsFamily(.apple8) { return .spectacular }
        // (The 2018 and 2020 iPad Pros' chips are older, but have most of an A14's graphics.)
        if gpu.supportsFamily(.apple7) || gpu.name.contains("A12X") || gpu.name.contains("A12Z") { return .balanced }
        #if targetEnvironment(macCatalyst) || os(macOS)
        if !gpu.isLowPower { return .balanced }
        #endif
        return .smooth
        #else
        return .balanced
        #endif
    }()
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var units: Units = .metric
    /// Riders (and the workout coach) speak out loud, in Kokoro's on-device voices. Off until you turn it on, so
    /// nothing is downloaded unless you want it.
    public var voiceEnabled = false
    /// Whose voices they are, saved beside `voiceEnabled`: settings without it (or with another) come from a
    /// version with other voices, and theirs are off.
    private(set) var voiceProvider = Self.kokoro
    private static let kokoro = "kokoro"
    public var voiceVolume: Double = 0.9
    public var aiBanter = true
    public var chat: ChatFrequency = .normal
    public var biasStep: Double = 0.02
    public var autoPause = true
    public var demoBike = false
    /// Ride on the power meter's watts rather than the trainer's, while one is connected.
    public var prefersPowerMeter = false
    /// What the demo bike rides at when it isn't following a target, and whether it follows the course's targets.
    public var demoPower: Double = 180
    public var demoFollowsTargets = true
    public var soundtrack = true
    public var musicVolume: Double = 0.55
    public var tempoFollowsCadence = true
    public var stravaAutoUpload = false
    /// Add each ride's three screenshots to Photos (`RideShots`), to put on the Strava activity from Strava's app.
    public var saveRideShots = true
    public var music: MusicSource = .soundtrack
    public var graphics: GraphicsQuality = .recommended
    /// Graphics on Automatic: the level recommended for this device, a level lower in Low Power Mode or when it's hot,
    /// and a lower resolution while frames are slow. Off: `graphics` exactly as chosen, whatever happens.
    public var graphicsAutomatic = true
    /// The time of day moves on as you ride (a 75-minute day); off keeps the one chosen for the ride.
    public var dayCycle = true
    /// On a map that dresses its rider (theme.json's `youWear`), ride in its kit; off keeps your own.
    public var mapKit = true
    /// The camera behind you drifts back a little as you speed up and closes in as you slow; off keeps it at one distance.
    public var cameraDrift = true
    /// Save every ride to Apple Health as a cycling workout, once the rider has let Bikar (iPhone and iPad only).
    public var healthAutoSave = true
    /// Upload every ride to intervals.icu, once the rider has connected it with their API key.
    public var intervalsAutoUpload = true
    /// Upload every ride to TrainingPeaks, once the rider has signed in to it.
    public var trainingPeaksAutoUpload = true

    public init() {}

    /// Tolerates settings saved by older builds: missing keys fall back to defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        units = try c.decodeIfPresent(Units.self, forKey: .units) ?? d.units
        // Voices are Kokoro's only: settings that chose another provider's have them off.
        let provider = (try? c.decodeIfPresent(String.self, forKey: .voiceProvider)) ?? nil
        voiceEnabled = (try c.decodeIfPresent(Bool.self, forKey: .voiceEnabled) ?? d.voiceEnabled) && provider == Self.kokoro
        voiceVolume = try c.decodeIfPresent(Double.self, forKey: .voiceVolume) ?? d.voiceVolume
        aiBanter = try c.decodeIfPresent(Bool.self, forKey: .aiBanter) ?? d.aiBanter
        chat = try c.decodeIfPresent(ChatFrequency.self, forKey: .chat) ?? d.chat
        biasStep = try c.decodeIfPresent(Double.self, forKey: .biasStep) ?? d.biasStep
        autoPause = try c.decodeIfPresent(Bool.self, forKey: .autoPause) ?? d.autoPause
        demoBike = try c.decodeIfPresent(Bool.self, forKey: .demoBike) ?? d.demoBike
        prefersPowerMeter = try c.decodeIfPresent(Bool.self, forKey: .prefersPowerMeter) ?? d.prefersPowerMeter
        demoPower = try c.decodeIfPresent(Double.self, forKey: .demoPower) ?? d.demoPower
        demoFollowsTargets = try c.decodeIfPresent(Bool.self, forKey: .demoFollowsTargets) ?? d.demoFollowsTargets
        soundtrack = try c.decodeIfPresent(Bool.self, forKey: .soundtrack) ?? d.soundtrack
        musicVolume = try c.decodeIfPresent(Double.self, forKey: .musicVolume) ?? d.musicVolume
        tempoFollowsCadence = try c.decodeIfPresent(Bool.self, forKey: .tempoFollowsCadence) ?? d.tempoFollowsCadence
        stravaAutoUpload = try c.decodeIfPresent(Bool.self, forKey: .stravaAutoUpload) ?? d.stravaAutoUpload
        saveRideShots = try c.decodeIfPresent(Bool.self, forKey: .saveRideShots) ?? d.saveRideShots
        music = try c.decodeIfPresent(MusicSource.self, forKey: .music) ?? (soundtrack ? .soundtrack : .off)
        graphics = (try? c.decodeIfPresent(GraphicsQuality.self, forKey: .graphics)) ?? d.graphics
        // Settings from before Automatic: a level someone chose (not the one recommended) stays theirs.
        graphicsAutomatic = try c.decodeIfPresent(Bool.self, forKey: .graphicsAutomatic) ?? (graphics == GraphicsQuality.recommended)
        dayCycle = try c.decodeIfPresent(Bool.self, forKey: .dayCycle) ?? d.dayCycle
        mapKit = try c.decodeIfPresent(Bool.self, forKey: .mapKit) ?? d.mapKit
        cameraDrift = try c.decodeIfPresent(Bool.self, forKey: .cameraDrift) ?? d.cameraDrift
        healthAutoSave = try c.decodeIfPresent(Bool.self, forKey: .healthAutoSave) ?? d.healthAutoSave
        intervalsAutoUpload = try c.decodeIfPresent(Bool.self, forKey: .intervalsAutoUpload) ?? d.intervalsAutoUpload
        trainingPeaksAutoUpload = try c.decodeIfPresent(Bool.self, forKey: .trainingPeaksAutoUpload) ?? d.trainingPeaksAutoUpload
    }
}

public enum Difficulty: String, Codable, CaseIterable, Identifiable, Sendable {
    case chill, matched, spicy, brutal
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .chill: tr("Chill", comment: "How strong the computer riders are: the easiest. Short.")
        case .matched: tr("Matched", comment: "How strong the computer riders are: your match. Short.")
        case .spicy: tr("Spicy", comment: "How strong the computer riders are: harder than you. Short.")
        case .brutal: tr("Brutal", comment: "How strong the computer riders are: the hardest. Short.")
        }
    }
    public var scale: Double {
        switch self {
        case .chill: 0.92
        case .matched: 0.98
        case .spicy: 1.03
        case .brutal: 1.08
        }
    }
    public var blurb: String {
        switch self {
        case .chill: tr("They'll let you win if you ride the plan", comment: "How strong the computer riders are: the easiest. 'They' are the rivals.")
        case .matched: tr("Ride your targets for mid-pack; use Harder to win", comment: "How strong the computer riders are. Harder is the ride screen's button that raises your effort.")
        case .spicy: tr("You'll need a few taps of Harder", comment: "How strong the computer riders are. Harder is the ride screen's button that raises your effort.")
        case .brutal: tr("No mercy, and they don't wait for you", comment: "How strong the computer riders are: the hardest.")
        }
    }
}

public struct RideSetup: Codable, Equatable, Sendable {
    /// The solo ride: its map and its mode (`request.solo`, always set here).
    public var request: CourseRequest = { var r = CourseRequest(); r.solo = SoloPlan(); return r }()
    /// Who you race, and ride with: all twelve of Bikar's riders unless you choose fewer.
    public var opponentIDs: [String] = RideSetup.everyone
    public var difficulty: Difficulty = .matched

    /// Every rider of Bikar's own, in the roster's order: the default field.
    public static var everyone: [String] { BotProfile.roster.map(\.id) }
    /// The default before 0.9.3 (four riders): a setup still on it is taken as never chosen, and gets everyone.
    static let oldDefault = ["mara", "sven", "rocco", "camille"]
    public var scenery = SceneryChoice()

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = RideSetup()
        request = try c.decodeIfPresent(CourseRequest.self, forKey: .request) ?? d.request
        // A setup saved before the modes had a road type instead: it starts as Just ride.
        if request.solo == nil { request.solo = SoloPlan() }
        opponentIDs = try c.decodeIfPresent([String].self, forKey: .opponentIDs) ?? d.opponentIDs
        if opponentIDs == Self.oldDefault { opponentIDs = d.opponentIDs }
        difficulty = try c.decodeIfPresent(Difficulty.self, forKey: .difficulty) ?? d.difficulty
        scenery = (try? c.decodeIfPresent(SceneryChoice.self, forKey: .scenery)) ?? d.scenery
    }
}

/// Debug launch arguments used for simulator testing and screenshots.
public enum LaunchFlags {
    public static let arguments = ProcessInfo.processInfo.arguments
    public static let demoBike = arguments.contains("-bikar-demo")
    /// The demo bike off, on a simulator an earlier test left it on.
    public static let noDemoBike = arguments.contains("-bikar-no-demo")
    /// Start in "Ride with others".
    public static let multiplayer = arguments.contains("-bikar-mp")
    /// Start in "Solo" (the choice is remembered between launches).
    public static let solo = arguments.contains("-bikar-solo")
    /// Multiplayer test hooks: a map for the free ride, a name, and auto-start a free ride or the next event.
    public static let mpMap = value("-bikar-mp-map")
    public static let mpName = value("-bikar-mp-name")
    public static let mpAutoFree = arguments.contains("-bikar-mp-free")
    public static let mpAutoEvent = arguments.contains("-bikar-mp-event")
    /// Start a free ride this many metres round the lap.
    public static let mpSkip = value("-bikar-mp-skip").flatMap(Double.init)
    /// Ride on the test network (with `bikar swarm`) instead of the real one.
    public static let mpTestNetwork = arguments.contains("-bikar-mp-testnet")
    /// A one-lap private scratch race on the free-ride map, starting 40 seconds after launch.
    public static let mpQuickRace = arguments.contains("-bikar-mp-quickrace")
    /// A practice race against fill bots, with the coach (`EventSpec.practice`), on launch.
    public static let mpPractice = arguments.contains("-bikar-mp-practice")
    /// No sound at all: no soundtrack or crowd, no riders' voices, no coach. For testing: every test run is muted.
    public static let mute = arguments.contains("-bikar-mute")
    /// Testing and screenshots: the practice race's length in km (`-bikar-practice-km 3`).
    public static var practiceKm: Double? {
        guard let i = arguments.firstIndex(of: "-bikar-practice-km"), i + 1 < arguments.count else { return nil }
        return Double(arguments[i + 1])
    }
    /// Testing and screenshots: in a race, the demo bike rides like a person following wheels (holds the wheel ahead,
    /// closes gaps, sprints from 250 m), so it stays in the bunch.
    public static let mpAutopilot = arguments.contains("-bikar-mp-autopilot")
    /// Testing and screenshots: opens the nearest bot's rider sheet this many seconds into the ride.
    public static var mpBotSheet: Double? {
        guard let i = arguments.firstIndex(of: "-bikar-mp-botsheet"), i + 1 < arguments.count else { return nil }
        return Double(arguments[i + 1])
    }
    /// Show the race's standings and results as this ranking to begin with: `age` (your age band).
    public static var mpRanking: String? { value("-bikar-mp-ranking") }
    public static let autoRide = arguments.contains("-bikar-autoride")
    /// Solo mode for testing: `justRide`, `race` or `workout`; a workout by id; a race's format and laps.
    public static var soloMode: SoloMode? { value("-bikar-mode").flatMap(SoloMode.init(rawValue:)) }
    public static var workoutID: String? { value("-bikar-workout") }
    /// A workout's heart-rate hold, in bpm, for testing.
    public static var heartCap: Int? { value("-bikar-hrcap").flatMap(Int.init) }
    public static var raceFormat: RaceFormat? { value("-bikar-race-format").flatMap(RaceFormat.init(rawValue:)) }
    public static var raceLaps: Int? { value("-bikar-laps").flatMap(Int.init) }
    /// Just ride: how long, in minutes (`-bikar-ride-minutes 180`: room for a screenshot far round a long lap).
    public static var rideMinutes: Int? { value("-bikar-ride-minutes").flatMap(Int.init) }
    public static let landscape = arguments.contains("-bikar-landscape")
    public static let autoResults = arguments.contains("-bikar-autoresults")
    /// Testing: the ride's screenshots (`RideShots`) this many riding seconds apart rather than every four minutes,
    /// each also written to the app's tmp/RideShots as it's taken (`-bikar-shots 30`).
    public static let shotsEvery = value("-bikar-shots").flatMap(Double.init)
    /// A demo-bike ride long enough to rate its map offers the stars too (tests and screenshots); they're never signed.
    public static let rateDemo = arguments.contains("-bikar-rate-demo")
    /// Screenshots: just riding, a bunch this big on the road ahead of you (`-bikar-bunch 24`; 64 at most), Bikar's own bots.
    public static let bunch = value("-bikar-bunch").flatMap(Int.init).map { min(max($0, 1), BotCast.all.count) }
    public static let demoIdle = arguments.contains("-bikar-demo-idle")
    /// Screenshots (the website's): the ride's picture alone, none of its panels over it (`-bikar-clean`).
    public static let clean = arguments.contains("-bikar-clean")
    /// Screenshots with words over them (the App Store's): the ride without its bottom row, the buttons and the road's profile
    /// (`-bikar-no-controls`).
    public static let noControls = arguments.contains("-bikar-no-controls")
    /// Screenshots: the demo bike's frame-rate readout (bottom right) left off (`-bikar-no-fps`).
    public static let noFPS = arguments.contains("-bikar-no-fps")
    /// Screenshots, with the clock held (`-bikar-timescale 0`): everyone's been sprinting this many seconds (`-bikar-sprint 5`: down on the
    /// drops; a part of a second, on the way there).
    public static let sprint = value("-bikar-sprint").flatMap(Double.init)
    public static var timeScale: Double {
        guard let i = arguments.firstIndex(of: "-bikar-timescale"), i + 1 < arguments.count,
              let v = Double(arguments[i + 1]) else { return 1 }
        return v
    }
    public static var skipTo: Double? {
        guard let i = arguments.firstIndex(of: "-bikar-skip"), i + 1 < arguments.count else { return nil }
        return Double(arguments[i + 1])
    }
    /// Fast-forward this many seconds of riding (a workout runs on the clock).
    public static var skipTime: Double? { value("-bikar-skiptime").flatMap(Double.init) }
    public static var skipFraction: Double? {
        guard let i = arguments.firstIndex(of: "-bikar-skipfrac"), i + 1 < arguments.count else { return nil }
        return Double(arguments[i + 1])
    }
    public static var sheet: String? {
        guard let i = arguments.firstIndex(of: "-bikar-sheet"), i + 1 < arguments.count else { return nil }
        return arguments[i + 1]
    }
    public static var scrollTo: String? {
        guard let i = arguments.firstIndex(of: "-bikar-scroll"), i + 1 < arguments.count else { return nil }
        return arguments[i + 1]
    }
    public static var world: WorldChoice? { value("-bikar-world").flatMap(WorldChoice.init(rawValue:)) }
    public static var time: TimeChoice? { value("-bikar-time").flatMap(TimeChoice.init(rawValue:)) }
    /// Start this many minutes into the 75-minute day (0 sunrise, 27 noon, 60 sunset, 67 midnight).
    public static var dayClock: Double? { value("-bikar-dayclock").flatMap(Double.init) }
    public static var weather: WeatherChoice? { value("-bikar-weather").flatMap(WeatherChoice.init(rawValue:)) }
    public static var seed: UInt64? { value("-bikar-seed").flatMap { UInt64($0) } }
    /// `-bikar-message <text>`: a rider's message held on the ride screen, to see how its words fit.
    public static var message: String? { value("-bikar-message") }
    public static var forkAlt: Bool { arguments.contains("-bikar-fork-alt") }
    /// `-bikar-voices on|off`: riders speak (Kokoro) or not.
    public static var voices: Bool? { value("-bikar-voices").map { ["on", "kokoro", "yes", "true"].contains($0.lowercased()) } }
    public static var map: String? { value("-bikar-map") }
    /// Fast-forward to this many metres before the first fork.
    public static var skipToFork: Double? { value("-bikar-skipfork").flatMap(Double.init) }
    /// Fast-forward to this many metres before the first power-up gate / timed segment.
    public static var skipToGate: Double? { value("-bikar-skipgate").flatMap(Double.init) }
    public static var skipToSegment: Double? { value("-bikar-skipseg").flatMap(Double.init) }
    /// Fast-forward to this many metres before the first bridge (where the road flies over itself).
    public static var skipToBridge: Double? { value("-bikar-skipbridge").flatMap(Double.init) }
    /// Logs main-thread stalls over 40 ms and the scene's node count, for checking smoothness.
    public static let perf = arguments.contains("-bikar-perf")
    /// Logs, every ride second, the gradient the physics, the HUD and the 3D road have, the trainer's target and what was
    /// sent to it, the power and the speed (`RideEngine.logClimb`).
    public static let climbLog = arguments.contains("-bikar-climblog")
    /// `-bikar-graphics spectacular|balanced|smooth`: the graphics level for this launch, whatever Settings says.
    public static var graphics: GraphicsQuality? {
        value("-bikar-graphics").flatMap { $0 == "balanced" ? .balanced : GraphicsQuality(rawValue: $0) }
    }
    /// `-bikar-stats`: SceneKit's own counters on the ride view (frame rate, draw calls, triangles).
    public static let stats = arguments.contains("-bikar-stats")
    /// `-bikar-metalfx on|off`: the ride view's picture brought up to the screen's resolution with MetalFX
    /// (`SceneUpscaler`) wherever the GPU can, even at a level that renders at the screen's own; or never, so SceneKit
    /// draws at the render scale and Core Animation stretches it, as before. nil (no flag): where the level renders
    /// below the screen's resolution.
    public static var metalFX: Bool? {
        switch value("-bikar-metalfx") {
        case "on": true
        case "off": false
        default: nil
        }
    }
    /// `-bikar-aa 1|2|4`: samples a pixel, whatever the level's own, to compare (`GraphicsProfile.antialiasing`).
    public static let samples = value("-bikar-aa").flatMap(Int.init)
    /// `-bikar-wide off`: the ride in sRGB whatever the screen shows (it's in Display P3 where the screen is: `WideColour`).
    public static let wideColour = value("-bikar-wide") != "off"
    /// `-bikar-rocket pad|ignition|liftoff|climb|landing`: the Mars starship held at that moment (for screenshots).
    public static var rocket: String? { value("-bikar-rocket") }
    /// Debug camera: "high" (aerial chase), "side" (looking across the road), "back" (looking behind).
    public static var camera: String? { surveyCamera.withLock { $0 } ?? value("-bikar-cam") }
    /// The survey's camera at its stop (`-bikar-survey`): one of `-bikar-cam`'s names, or `view:r,u,f,r,u,f` (metres right
    /// of the road's middle, up and forward of the rider: the eye, then what it looks at).
    public static let surveyCamera = OSAllocatedUnfairLock<String?>(initialState: nil)
    /// `-bikar-survey <json>`: a tour of the course for reviewing a map: rides to each stop and writes a picture of it
    /// (`MapSurvey`). `-bikar-survey-map <folder or .bikarwad>`: on this map, added first (`-bikar-map` its route).
    public static var survey: String? { value("-bikar-survey") }
    public static var surveyMap: String? { value("-bikar-survey-map") }
    /// Lay the app out in a window this many points wide (see `debugWindow()`).
    public static var windowWidth: CGFloat? { value("-bikar-window").flatMap(Double.init).map { CGFloat($0) } }
    /// Mac: size the window, and optionally place it, in Mac points: `-bikar-mac-window 1280x800` or `1280x800+40+60`.
    public static var macWindow: [Double]? {
        guard let parts = value("-bikar-mac-window")?.split(whereSeparator: { $0 == "x" || $0 == "+" }).compactMap({ Double($0) }),
              parts.count == 2 || parts.count == 4 else { return nil }
        return parts
    }
    /// Write the window to a PNG this many seconds after launch: `-bikar-snapshot <png> <seconds>`, repeatable.
    public static var snapshots: [(path: String, delay: Double)] {
        arguments.indices.compactMap { i in
            guard arguments[i] == "-bikar-snapshot", i + 2 < arguments.count, let delay = Double(arguments[i + 2]) else { return nil }
            return (arguments[i + 1], delay)
        }
    }

    public static func value(_ flag: String) -> String? {
        guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
        return arguments[i + 1]
    }

    public static var courseType: CourseType? {
        guard let i = arguments.firstIndex(of: "-bikar-course"), i + 1 < arguments.count else { return nil }
        return CourseType(rawValue: arguments[i + 1])
    }

    // MARK: The status file from bikar.app (BikarApp's Services/AppStatus.swift, docs/status-file.md)

    /// `-bikar-status <path|url|live|off>`: read the status file from a local file or another URL, from bikar.app
    /// (`live`), or not at all (`off`). Launches with other `-bikar-` flags (tests, the screenshot tour) skip the check
    /// unless this is given, so a message on bikar.app never gets in their way.
    public static var statusSource: String? { value("-bikar-status") }
    /// `-bikar-status-reset`: forget which welcome messages and updates were seen, and the saved copy of the file.
    public static let statusReset = arguments.contains("-bikar-status-reset")
    /// `-bikar-app-version 1.0` and `-bikar-app-build 3`: pretend to be this version, to test the update prompts.
    public static var appVersion: String? { value("-bikar-app-version") }
    public static var appBuild: String? { value("-bikar-app-build") }
    /// Launched with any `-bikar-` flag: a test, a screenshot or a debugging run.
    public static let scripted = arguments.contains { $0.hasPrefix("-bikar-") }

    /// `-bikar-startup`: show the startup screen (App/Startup.swift) as a launch without flags does, though a launch with
    /// test flags skips it; `-bikar-startup hold` keeps it up, for screenshots of it.
    public static let startup: String? = arguments.contains("-bikar-startup")
        ? (value("-bikar-startup").flatMap { $0.hasPrefix("-") ? nil : $0 } ?? "show") : nil
}
