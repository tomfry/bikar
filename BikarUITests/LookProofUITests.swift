import CryptoKit
import XCTest

/// Fixed ride screenshots that prove a change to Bikar's look changed nothing: every generated world, six of the packs'
/// routes and the two community maps, at sunrise, day, sunset and night, clear and in rain, from the chase camera, and
/// day-clear from the side (153 shots); then the things a change to the look can move, one by one: the race's arches
/// and banners, a power-up gate, a fork's gantry, a hairpin board, the video board, the riders close up, the home
/// screen's map and the podium.
///
/// Each shot holds the world still (`-bikar-timescale 0`, `-bikar-shader-clock`, `-bikar-life-time`, a fixed seed and
/// the film grain off), so two runs of one build differ only where something still runs on its own: rain and its
/// lightning, the wind turbines' rotors and windmills' sails, the HUD's beating heart, the system's home indicator, the
/// bots' blinking lights and name tags, the podium's confetti, the home screen's map, the video board's slides (chosen
/// by the device's uptime, so the board shot rarely matches), and the bots in a race fast-forwarded to its end (they
/// race at random, so those shots prove less). Take the baseline twice
/// on the old build, which measures that spread, then once on the new one, and compare them with
/// Tools/proof/pixels.swift. Skipped unless given a folder:
///
///     TEST_RUNNER_BIKAR_LOOK_SHOTS=<folder> xcodebuild test -project Bikar.xcodeproj -scheme Bikar \
///       -destination 'platform=iOS Simulator,id=<udid>' -only-testing:BikarUITests/LookProofUITests
///
/// `BIKAR_LOOK_SET=quick` takes only day and night, clear, from the chase camera (a quick check while you work);
/// `BIKAR_LOOK_ONLY=coast,london,arch` only the shots whose names contain one of those words. Shots already in the
/// folder are kept, so a run that stopped carries on: give each run a folder of its own. PNGs come out sideways, as the
/// simulator captures a landscape screen (`sips -r 270` turns one upright). Baselines are per Mac and per
/// simulator (it renders on the Mac's GPU, and the rider's kit and companions are the simulator's saved ones), and the
/// simulator's clock should be held (`xcrun simctl status_bar <udid> override --time 9:41`).
final class LookProofUITests: XCTestCase {
    private static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    /// One picture: its file's name, the flags that frame it, and how to tell it's ready.
    struct Shot {
        enum Wait { case ride, home, podium }
        let name: String
        let args: [String]
        var wait = Wait.ride
    }

    /// What holds a ride still, the same at every launch. A shot's own flags go first: a flag given twice is read where
    /// it first appears (`LaunchFlags`), so the podium's race can run on the clock.
    static let still = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-status", "off", "-bikar-landscape",
                        "-bikar-seed", "7", "-bikar-graphics", "spectacular", "-bikar-off", "film", "-bikar-timescale", "0",
                        "-bikar-shader-clock", "1000", "-bikar-life-time", "1763200000"]

    static let times = ["sunrise", "day", "sunset", "night"]
    static let weathers = ["clear", "rain"]

    /// The places the full set looks at from every time and weather: the nine generated worlds (on the course Auto
    /// picks for each country), six of the packs' routes, and the community maps as a rider keeps them (`maps`: each
    /// map's route as the library names it).
    static func sights(maps: [String: String]) -> [(name: String, args: [String])] {
        let worlds = ["coast", "village", "forest", "desert", "alpine", "snow", "city", "grid", "mars"].map {
            ("world-\($0)", ["-bikar-map", "auto", "-bikar-course", "rolling", "-bikar-world", $0])
        }
        let packs = ["lakeside", "geant", "neon", "jezero", "london", "richmond"].map { ("pack-\($0)", ["-bikar-map", $0]) }
        let community = ["inferno-run", "blocklands"].compactMap { m in maps[m].map { ("map-\(m)", ["-bikar-map", $0]) } }
        return (worlds + packs + community).map { ($0.0, ["-bikar-mode", "justRide", "-bikar-skipfrac", "0.3"] + $0.1) }
    }

    /// The full set's shots (or the quick set's), then the things a look change can move (`features`).
    static func shots(maps: [String: String], quick: Bool) -> [Shot] {
        var out: [Shot] = []
        for (name, args) in sights(maps: maps) {
            for time in quick ? ["day", "night"] : times {
                for weather in quick ? ["clear"] : weathers {
                    out.append(Shot(name: "\(name)-\(time)-\(weather)-chase", args: args + ["-bikar-time", time, "-bikar-weather", weather]))
                }
            }
            if !quick { out.append(Shot(name: "\(name)-day-clear-side", args: args + ["-bikar-time", "day", "-bikar-weather", "clear", "-bikar-cam", "side"])) }
        }
        return out + (quick ? [] : features)
    }

    /// What a look change can move, each where a day's clear light shows it. Lakeside's lap is 7,222 m (the flamme
    /// rouge 1 km out); Cima Corona's sixth hairpin is 5,533 m round its lap; the sprint at the end of Corona's first
    /// lap has the barriers and their boards. (`-bikar-skipfrac` is a share of the whole ride, every lap.)
    static var features: [Shot] {
        let day = ["-bikar-time", "day", "-bikar-weather", "clear"]
        let ride = ["-bikar-mode", "justRide"] + day
        let race = ["-bikar-mode", "race", "-bikar-race-format", "road", "-bikar-laps", "1"] + day
        return [
            Shot(name: "feature-arch-start", args: race + ["-bikar-map", "lakeside", "-bikar-skipfrac", "0", "-bikar-cam", "back"]),
            Shot(name: "feature-arch-start-bunch", args: race + ["-bikar-map", "lakeside", "-bikar-skipfrac", "0"]),
            Shot(name: "feature-arch-finish", args: race + ["-bikar-map", "lakeside", "-bikar-skipfrac", "0.992"]),
            Shot(name: "feature-flamme-rouge", args: race + ["-bikar-map", "lakeside", "-bikar-skip", "6130"]),
            Shot(name: "feature-sprint", args: ride + ["-bikar-map", "lakeside", "-bikar-skipseg", "60"]),
            Shot(name: "feature-climb", args: ride + ["-bikar-map", "jezero", "-bikar-skipseg", "60"]),
            Shot(name: "feature-gate", args: ride + ["-bikar-map", "lakeside", "-bikar-skipgate", "50"]),
            Shot(name: "feature-fork", args: ride + ["-bikar-map", "trefoil", "-bikar-skipfork", "150"]),
            Shot(name: "feature-hairpin", args: ride + ["-bikar-map", "corona", "-bikar-skip", "5460"]),
            Shot(name: "feature-boards", args: ride + ["-bikar-map", "corona", "-bikar-skipfrac", "0.3455"]),
            Shot(name: "feature-screens", args: ride + ["-bikar-map", "london", "-bikar-skipfrac", "0.3", "-bikar-cam", "screens"]),
            Shot(name: "feature-riders-side", args: race + ["-bikar-map", "lakeside", "-bikar-skipfrac", "0.02", "-bikar-cam", "side"]),
            Shot(name: "feature-riders-front", args: race + ["-bikar-map", "lakeside", "-bikar-skipfrac", "0.02", "-bikar-cam", "front"]),
            Shot(name: "feature-riders-mars", args: ride + ["-bikar-map", "auto", "-bikar-course", "rolling", "-bikar-world", "mars",
                                                            "-bikar-skipfrac", "0.3", "-bikar-cam", "front"]),
            Shot(name: "feature-riders-grid", args: ride + ["-bikar-map", "auto", "-bikar-course", "rolling", "-bikar-world", "grid",
                                                            "-bikar-skipfrac", "0.3", "-bikar-cam", "front"]),
            Shot(name: "feature-home-map", args: ["-bikar-solo", "-bikar-mode", "justRide", "-bikar-map", "lakeside", "-bikar-scroll", "preview"],
                 wait: .home),
            // The podium after a one-lap race, ridden on the clock to its end; its confetti differs every time.
            Shot(name: "feature-podium", args: ["-bikar-timescale", "20", "-bikar-autoresults", "-bikar-skipfrac", "0.999", "-bikar-map", "lakeside"]
                 + race, wait: .podium),
        ]
    }

    func testLook() throws {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["BIKAR_LOOK_SHOTS"] else { throw XCTSkip("Set TEST_RUNNER_BIKAR_LOOK_SHOTS to take the look's proof shots.") }
        continueAfterFailure = true
        let folder = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var maps: [String: String] = [:]
        maps["inferno-run"] = try Self.install("inferno-run", route: "inferno-run")
        maps["blocklands"] = try Self.install("blocklands", route: "blocklands-loop")
        let only = env["BIKAR_LOOK_ONLY"].map { $0.split(separator: ",").map(String.init) }
        let shots = Self.shots(maps: maps, quick: env["BIKAR_LOOK_SET"] == "quick")
            .filter { s in only.map { $0.contains { s.name.contains($0) } } ?? true }
        let settle = env["BIKAR_LOOK_SETTLE"].flatMap(UInt32.init) ?? 9
        print("[look] \(shots.count) shots into \(folder.path)")
        for shot in shots {
            let file = folder.appendingPathComponent("\(shot.name).png")
            if FileManager.default.fileExists(atPath: file.path) { continue }
            XCUIDevice.shared.orientation = .landscapeLeft
            let app = XCUIApplication()
            app.launchArguments = shot.args + Self.still + (shot.wait == .home ? [] : ["-bikar-autoride"])
            let started = Date()
            app.launch()
            guard ready(app, shot) else {
                XCTFail("[look] \(shot.name): never ready")
                app.terminate()
                continue
            }
            // Long enough for the world round the rider to stream in and for the bots' first word to go (it's said as
            // the ride starts, at random, and shows for 7 s: RideEngine.show), and short of the frame-rate watchdog,
            // which may lower the render scale 11 s after the world is ready if it's under 50 fps
            // (RideSceneView.watchFrameRate). The next word, an idle one, comes 50 s into the ride at the soonest.
            sleep(settle)
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: file)
            print(String(format: "[look] %@ in %.0f s", shot.name, Date().timeIntervalSince(started)))
            app.terminate()
        }
        XCUIDevice.shared.orientation = .portrait
    }

    /// Waits for the shot's screen: the ride's world built (its camera button shows once it is), the home screen's map,
    /// or the summary after the race.
    private func ready(_ app: XCUIApplication, _ shot: Shot) -> Bool {
        switch shot.wait {
        case .ride:
            return app.buttons["cameraMode"].waitForExistence(timeout: 240)
        case .home:
            guard app.buttons["mapRow"].waitForExistence(timeout: 60) else { return false }
            sleep(6)
            return true
        case .podium:
            // `-bikar-autoresults` closes the ride at the line and opens its summary, headed by your place ("5TH OF 13").
            let place = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", " OF ")).firstMatch
            guard place.waitForExistence(timeout: 300) else { return false }
            sleep(2)
            return true
        }
    }

    // MARK: The community maps, kept as a rider's are

    /// Adds a community map (`Content/community/maps/<folder>`) to the app the way an added map is kept: its files as they are
    /// in Application Support/Maps/<its ID>/, read and checked again at every launch (CustomMaps). The simulator's apps
    /// share the Mac's disk, so the test finds the app's container beside its own. Returns the route's id in the
    /// library (`<route>@<the ID's first 12 hex digits>`, MapConversion.designID).
    static func install(_ name: String, route: String) throws -> String {
        let source = repo.appendingPathComponent("Content/community/maps/\(name)").resolvingSymlinksInPath()
        let files = try mapFiles(source)
        let id = mapID(files.filter { $0.path != "signatures.json" })
        let target = try appContainer().appendingPathComponent("Library/Application Support/Maps/\(id)")
        let fm = FileManager.default
        if !fm.fileExists(atPath: target.path) {
            for f in files {
                let to = target.appendingPathComponent(f.path)
                try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try f.data.write(to: to)
            }
        }
        return "\(route)@\(id.prefix(12))"
    }

    /// A map folder's files, as its ID counts them: not the pictures `bikar map preview` leaves, a Mac's extras or the
    /// maker's `tools/` (AGENTS.md, "The map's ID").
    static func mapFiles(_ folder: URL) throws -> [(path: String, data: Data)] {
        var out: [(String, Data)] = []
        guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        for case let url as URL in walk where (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            let path = String(url.resolvingSymlinksInPath().path.dropFirst(folder.path.count + 1))
            if ["preview-profile.png", "preview-map.png"].contains(path) || url.lastPathComponent == ".DS_Store"
                || path.hasPrefix("tools/") || path.hasPrefix("__MACOSX/") { continue }
            out.append((path, try Data(contentsOf: url)))
        }
        return out
    }

    /// The map's ID: the SHA-256 of a line per file (`<path> <size> <SHA-256>`), sorted by path.
    static func mapID(_ files: [(path: String, data: Data)]) -> String {
        let hex = { (d: SHA256.Digest) in d.map { String(format: "%02x", $0) }.joined() }
        let lines = files.map { (Array($0.path.utf8), "\($0.path) \($0.data.count) \(hex(SHA256.hash(data: $0.data)))\n") }
            .sorted { $0.0.lexicographicallyPrecedes($1.0) }
        return hex(SHA256.hash(data: Data(lines.map(\.1).joined().utf8)))
    }

    /// The app's data container: the sibling of the test runner's whose metadata names the app's bundle ID (the
    /// runner's, less `.uitests.xctrunner`). The app is launched once first if it has never run.
    static func appContainer() throws -> URL {
        let apps = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent()
        let bundle = (Bundle.main.bundleIdentifier ?? "").replacingOccurrences(of: ".uitests.xctrunner", with: "")
        func find() -> URL? {
            let dirs = (try? FileManager.default.contentsOfDirectory(at: apps, includingPropertiesForKeys: nil)) ?? []
            return dirs.first { dir in
                let meta = NSDictionary(contentsOf: dir.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist"))
                return meta?["MCMMetadataIdentifier"] as? String == bundle
            }
        }
        if let dir = find() { return dir }
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-solo", "-bikar-status", "off"]
        app.launch()
        sleep(3)
        app.terminate()
        guard let dir = find() else { throw XCTSkip("can't find the app's container (\(bundle)) beside \(apps.path)") }
        return dir
    }
}
