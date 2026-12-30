import XCTest

/// Screenshots of every main screen, in portrait and landscape, for checking layouts on each device size.
///
/// Skipped unless you ask for it, because it takes a few minutes:
///
///     TEST_RUNNER_BIKAR_SHOTS=/tmp/shots TEST_RUNNER_BIKAR_TOUR=home,ride \
///       xcodebuild test -project Bikar.xcodeproj -scheme Bikar \
///       -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M5)' \
///       -only-testing:BikarUITests/ScreenshotTourUITests
///
/// `BIKAR_SHOTS` is the folder for the PNGs; `BIKAR_TOUR` (optional) picks stops by name, and
/// `BIKAR_ORIENT` (optional) is `portrait`, `landscape` or both (the default). `BIKAR_LANG` (optional) is a language's
/// code, and `BIKAR_TEXT` (optional) a text size (`AccessibilityXXXL` is the largest).
/// `BIKAR_ARGS` (optional) is more launch arguments, `|` between them. `BIKAR_SCROLL` (optional) is how many more pictures
/// to take of each stop, a screen further down each. `BIKAR_AUDIT=1` also runs Xcode's accessibility audit at each and
/// prints what it finds.
final class ScreenshotTourUITests: XCTestCase {
    private struct Stop {
        let name: String
        let args: [String]
        let wait: TimeInterval
        /// Scroll until the element with this accessibility identifier is on screen (on a phone, the "with others"
        /// home screen's cards are below the fold).
        var scrollTo: String? = nil
        /// Buttons to tap once it's up (by label or identifier), one after another: a page only another page opens.
        var tap: [String] = []
    }

    private let mp = ["-bikar-mp", "-bikar-mp-name", "Sam", "-bikar-mp-testnet"]

    private var stops: [Stop] {
        [
            Stop(name: "home", args: ["-bikar-demo", "-bikar-solo"], wait: 6),
            Stop(name: "home-course", args: ["-bikar-demo", "-bikar-solo", "-bikar-scroll", "preview"], wait: 8),
            Stop(name: "map-full", args: ["-bikar-demo", "-bikar-solo", "-bikar-mapfull"], wait: 25),
            Stop(name: "home-together", args: ["-bikar-demo"] + mp, wait: 6),
            // Your racing category and what moves you up, then the event cards ("Your race: Cat C", race up).
            Stop(name: "home-category", args: ["-bikar-demo"] + mp, wait: 6, scrollTo: "categoryProgress"),
            Stop(name: "home-events", args: ["-bikar-demo"] + mp, wait: 6, scrollTo: "raceUp"),
            Stop(name: "settings", args: ["-bikar-demo", "-bikar-solo", "-bikar-sheet", "settings"], wait: 5),
            Stop(name: "devices", args: ["-bikar-demo", "-bikar-solo", "-bikar-sheet", "devices"], wait: 5),
            Stop(name: "trophies", args: ["-bikar-demo", "-bikar-solo", "-bikar-sheet", "trophies"], wait: 5),
            Stop(name: "history", args: ["-bikar-demo", "-bikar-solo", "-bikar-fitness-demo", "-bikar-sheet", "history"], wait: 5),
            Stop(name: "fitness", args: ["-bikar-demo", "-bikar-solo", "-bikar-fitness-demo", "-bikar-sheet", "fitness"], wait: 6),
            Stop(name: "kit", args: ["-bikar-demo", "-bikar-solo", "-bikar-sheet", "kit"], wait: 6),
            Stop(name: "profile", args: ["-bikar-demo", "-bikar-solo", "-bikar-sheet", "profile"], wait: 4),
            Stop(name: "voices", args: ["-bikar-demo", "-bikar-solo", "-bikar-sheet", "voices"], wait: 4),
            Stop(name: "strava", args: ["-bikar-demo", "-bikar-solo", "-bikar-sheet", "strava"], wait: 4),
            Stop(name: "language", args: ["-bikar-demo", "-bikar-solo", "-bikar-sheet", "language"], wait: 4),
            // Pairing for real: no demo bike.
            Stop(name: "pairing", args: ["-bikar-no-demo", "-bikar-solo", "-bikar-sheet", "devices"], wait: 7),
            Stop(name: "race-make", args: ["-bikar-demo"] + mp, wait: 5, scrollTo: "Private race with friends", tap: ["Private race with friends"]),
            Stop(name: "race-join", args: ["-bikar-demo"] + mp, wait: 5, scrollTo: "Private race with friends", tap: ["Private race with friends", "privateTab_join"]),
            Stop(name: "home-race", args: ["-bikar-demo", "-bikar-solo", "-bikar-mode", "race", "-bikar-race-format", "points", "-bikar-scroll", "mode"], wait: 6),
            Stop(name: "home-workout", args: ["-bikar-demo", "-bikar-solo", "-bikar-workout", "ou-60", "-bikar-scroll", "mode"], wait: 6),
            Stop(name: "ride", args: ["-bikar-demo", "-bikar-autoride", "-bikar-mode", "justRide", "-bikar-skip", "3000"], wait: 30),
            Stop(name: "ride-race", args: ["-bikar-demo", "-bikar-autoride", "-bikar-mode", "race", "-bikar-race-format", "road", "-bikar-skipfrac", "0.5"], wait: 30),
            Stop(name: "ride-points", args: ["-bikar-demo", "-bikar-autoride", "-bikar-mode", "race", "-bikar-race-format", "points", "-bikar-laps", "3", "-bikar-map", "neon", "-bikar-skipfrac", "0.6"], wait: 30),
            Stop(name: "ride-workout", args: ["-bikar-demo", "-bikar-autoride", "-bikar-workout", "ou-60", "-bikar-skiptime", "655"], wait: 30),
            Stop(name: "results", args: ["-bikar-demo", "-bikar-autoride", "-bikar-mode", "race", "-bikar-race-format", "road", "-bikar-laps", "1", "-bikar-skipfrac", "0.999", "-bikar-timescale", "20", "-bikar-autoresults"], wait: 45),
            Stop(name: "mp-free", args: ["-bikar-demo"] + mp + ["-bikar-mp-free", "-bikar-mp-map", "london", "-bikar-mp-skip", "1500"], wait: 40),
            Stop(name: "mp-race", args: ["-bikar-demo"] + mp + ["-bikar-mp-quickrace", "-bikar-mp-map", "lakeside"], wait: 30),
        ]
    }

    func testTour() throws {
        let env = ProcessInfo.processInfo.environment
        guard let folder = env["BIKAR_SHOTS"] else { throw XCTSkip("Set TEST_RUNNER_BIKAR_SHOTS to take the screenshot tour.") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let wanted = env["BIKAR_TOUR"].map { Set($0.split(separator: ",").map(String.init)) }
        let orients: [(String, UIDeviceOrientation)] = switch env["BIKAR_ORIENT"] {
        case "portrait": [("portrait", .portrait)]
        case "landscape": [("landscape", .landscapeLeft)]
        default: [("portrait", .portrait), ("landscape", .landscapeLeft)]
        }
        for stop in stops where wanted?.contains(stop.name) ?? true {
            for (label, orientation) in orients {
                XCUIDevice.shared.orientation = orientation
                let app = XCUIApplication()
                app.launchArguments = ["-bikar-language", env["BIKAR_LANG"] ?? "en", "-bikar-mute"] + stop.args
                if let text = env["BIKAR_TEXT"] { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategory\(text)"] }
                app.launchArguments += (env["BIKAR_ARGS"] ?? "").split(separator: "|").map(String.init)
                app.launch()
                sleep(UInt32(stop.wait))
                if let id = stop.scrollTo {
                    let english = env["BIKAR_LANG"].map { $0 == "en" } ?? true
                    let target = app.descendants(matching: .any)[!english && id == "Private race with friends" ? "privateRace" : id].firstMatch
                    var swipes = 0
                    while swipes < 10, !(target.exists && target.isHittable && target.frame.midY < app.frame.height * 0.55) {
                        app.swipeUp(velocity: .slow)
                        swipes += 1
                    }
                    sleep(1)
                }
                for id in stop.tap {
                    // By its label in English, or by `privateRace` in another language.
                    let named = app.buttons[id].firstMatch
                    (named.exists ? named : app.buttons["privateRace"].firstMatch).tap()
                    sleep(3)
                }
                for page in 0...(env["BIKAR_SCROLL"].flatMap(Int.init) ?? 0) {
                    if page > 0 {
                        app.swipeUp(velocity: .slow)
                        sleep(1)
                    }
                    let png = XCUIScreen.main.screenshot().pngRepresentation
                    let path = "\(folder)/\(stop.name)-\(label)\(page > 0 ? "-\(page)" : "").png"
                    try png.write(to: URL(fileURLWithPath: path))
                    print("[tour] \(path)")
                    guard env["BIKAR_AUDIT"] == "1" else { continue }
                    // An audit that runs out of time doesn't stop the tour.
                    try? app.performAccessibilityAudit { issue in
                        print("[audit] \(stop.name) \(page): \(issue.compactDescription) | \(issue.element?.label ?? "") | \(issue.element?.frame ?? .zero)")
                        return true
                    }
                }
                app.terminate()
            }
        }
        XCUIDevice.shared.orientation = .portrait
    }

    /// A whole calendar race with others, for checking category races end to end against bots on the test network:
    /// the pen, the race, the results, saving it, and your category card afterwards. Skipped unless asked:
    ///
    ///     TEST_RUNNER_BIKAR_RACE_SHOTS=/tmp/race TEST_RUNNER_BIKAR_RACE_START=<the race's start, Unix seconds> \
    ///       xcodebuild test … -only-testing:BikarUITests/ScreenshotTourUITests/testCategoryRace
    func testCategoryRace() throws {
        let env = ProcessInfo.processInfo.environment
        guard let folder = env["BIKAR_RACE_SHOTS"], let start = env["BIKAR_RACE_START"].flatMap(Double.init) else {
            throw XCTSkip("Set TEST_RUNNER_BIKAR_RACE_SHOTS and TEST_RUNNER_BIKAR_RACE_START to ride a race.")
        }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        func shot(_ name: String) {
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
            print("[race] \(name) at \(Int(Date().timeIntervalSince1970 - start)) s")
        }
        func waitUntil(_ t: Double) { while Date().timeIntervalSince1970 < t { sleep(2) } }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        // `BIKAR_RACE_QUICK=1`: a one-lap private race starting 40 s after launch, instead of the calendar's next.
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo"] + mp + [env["BIKAR_RACE_QUICK"] == "1" ? "-bikar-mp-quickrace" : "-bikar-mp-event"]
        app.launch()
        sleep(25)
        shot("1-pen")
        // Optionally ride harder than the declared FTP (`BIKAR_RACE_HARDER` taps of the + button, 2% each), as a rider
        // who's stronger than their category would.
        if let taps = env["BIKAR_RACE_HARDER"].flatMap(Int.init), taps > 0 {
            let harder = app.buttons["Harder"].firstMatch
            for _ in 0..<taps where harder.exists { harder.tap() }
            shot("1-pen-harder")
        }
        waitUntil(start - 30)
        shot("2-pen-full")
        waitUntil(start + 60)
        shot("3-racing")
        waitUntil(start + 360)
        shot("4-racing-6min")
        // The results come up at the finish (or when you're eliminated).
        let save = app.buttons["End and save"]
        var minutes = 0
        while !save.exists && minutes < 45 {
            sleep(60)
            minutes += 1
            if minutes % 5 == 0 { shot("5-racing-\(minutes + 6)min") }
        }
        sleep(4)
        shot("6-results")
        if save.exists {
            print("[race] End and save at \(save.frame), hittable \(save.isHittable)")
            save.tap()
            sleep(6)
            if save.exists {
                print("[race] still on the results after tapping End and save")
                shot("7-still-results")
                save.tap()
                sleep(6)
            }
            shot("7-summary")
            app.swipeUp(velocity: .slow)
            sleep(1)
            shot("8-summary-rewards")
        }
        app.terminate()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo"] + mp
        app.launch()
        sleep(6)
        let card = app.descendants(matching: .any)["categoryProgress"].firstMatch
        var swipes = 0
        while swipes < 10, !(card.exists && card.isHittable && card.frame.midY < app.frame.height * 0.55) {
            app.swipeUp(velocity: .slow)
            swipes += 1
        }
        sleep(1)
        shot("9-home-category-after")
        app.terminate()
    }

    /// A calendar race against bots on the test network, for checking the age rankings: the live
    /// standings switched to Women and to your age band, then the results in each ranking and the saved ride.
    /// Give the simulator's rider a year of birth (and a gender) in Rider first. Skipped unless asked (`bikar events`
    /// gives the start; run it in the 10 minutes before):
    ///
    ///     TEST_RUNNER_BIKAR_RANK_SHOTS=/tmp/rank TEST_RUNNER_BIKAR_RACE_START=<start, Unix seconds> xcodebuild test \
    ///       -project Bikar.xcodeproj -scheme Bikar -destination 'platform=iOS Simulator,name=iPhone 17e' \
    ///       -only-testing:BikarUITests/ScreenshotTourUITests/testRankingsInARace
    ///
    /// `BIKAR_RACE_QUICK=1` rides a one-lap private race starting 40 s after launch instead (no start needed; bots
    /// don't ride private races). `BIKAR_RANK_LIVE_ONLY=1` stops after the live standings.
    func testRankingsInARace() throws {
        let env = ProcessInfo.processInfo.environment
        let quick = env["BIKAR_RACE_QUICK"] == "1"
        guard let folder = env["BIKAR_RANK_SHOTS"], let start = quick ? Date().timeIntervalSince1970 + 45 : env["BIKAR_RACE_START"].flatMap(Double.init) else {
            throw XCTSkip("Set TEST_RUNNER_BIKAR_RANK_SHOTS and TEST_RUNNER_BIKAR_RACE_START to ride a race.")
        }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        func shot(_ name: String) {
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
            print("[rank] \(name) at \(Int(Date().timeIntervalSince1970 - start)) s")
        }
        func waitUntil(_ t: Double) { while Date().timeIntervalSince1970 < t { sleep(2) } }
        // A notice coming or going moves the standings, so a tap can miss: tap until the chip says it's selected.
        func tap(_ id: String) {
            let b = XCUIApplication().buttons[id].firstMatch
            guard b.waitForExistence(timeout: 10) else { print("[rank] no \(id)"); return }
            for _ in 0..<4 where !b.isSelected {
                b.tap()
                sleep(2)
            }
            print("[rank] \(id) selected: \(b.isSelected)")
            sleep(1)
        }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo"] + mp + (quick ? ["-bikar-mp-quickrace", "-bikar-mp-map", "lakeside"] : ["-bikar-mp-event"])
            + (env["BIKAR_RANK_PRESELECT"].map { ["-bikar-mp-ranking", $0] } ?? [])
        app.launch()
        sleep(25)
        shot("1-pen")
        waitUntil(start + (quick ? 60 : 150))
        shot("2-standings-first")
        tap("ranking-age")
        shot("4-standings-age")
        tap("ranking-race")
        if env["BIKAR_RANK_LIVE_ONLY"] == "1" {
            app.terminate()
            return
        }
        // The results come up at the finish.
        let save = app.buttons["End and save"]
        var minutes = 0
        while !save.exists && minutes < 45 {
            sleep(60)
            minutes += 1
        }
        sleep(4)
        shot("5-results")
        tap("resultsRanking-age")
        shot("7-results-age")
        tap("resultsRanking-race")
        guard save.exists else { return }
        save.tap()
        sleep(6)
        shot("8-summary")
        let picker = app.segmentedControls["summaryRanking"].firstMatch
        var swipes = 0
        while swipes < 12, !(picker.exists && picker.isHittable && picker.frame.midY < app.frame.height * 0.4) {
            app.swipeUp(velocity: .slow)
            swipes += 1
        }
        if picker.exists {
            picker.buttons["Women"].tap()
            sleep(2)
            shot("9-summary-results-women")
            picker.buttons.element(boundBy: picker.buttons.count - 1).tap()
            sleep(2)
            shot("10-summary-results-age")
        }
        app.terminate()
    }

    /// The latest saved ride from history (a race with others, after `testRankingsInARace`): its places in each
    /// ranking and its results in each. Skipped unless `TEST_RUNNER_BIKAR_RANK_SHOTS` is set.
    func testRankingsInASavedRide() throws {
        guard let folder = ProcessInfo.processInfo.environment["BIKAR_RANK_SHOTS"] else { throw XCTSkip("Set TEST_RUNNER_BIKAR_RANK_SHOTS.") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        func shot(_ name: String) {
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
        }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-sheet", "history"]
        app.launch()
        sleep(5)
        let first = app.cells.firstMatch
        guard first.waitForExistence(timeout: 10) else { return }
        first.tap()
        sleep(4)
        shot("11-saved-summary")
        let picker = app.segmentedControls["summaryRanking"].firstMatch
        var swipes = 0
        while swipes < 12, !(picker.exists && picker.isHittable && picker.frame.midY < app.frame.height * 0.4) {
            app.swipeUp(velocity: .slow)
            swipes += 1
        }
        guard picker.exists else { return }
        shot("12-saved-results-race")
        picker.buttons["Women"].tap()
        sleep(2)
        shot("13-saved-results-women")
        picker.buttons.element(boundBy: picker.buttons.count - 1).tap()
        sleep(2)
        shot("14-saved-results-age")
        app.terminate()
    }
}
