import Foundation
import Testing
@testable import BikarApp
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The status file from bikar.app (docs/status-file.md): reading it, comparing versions, and what the app decides,
/// above all that a bad or missing file never stops anyone riding.
struct AppStatusTests {
    private static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    private static let mac = "https://www.bikar.app/hubfs/bikar/downloads/Bikar-1.2-mac.dmg"
    private static let testFlight = "https://testflight.apple.com/join/EXAMPLE"
    /// The file bikar.app serves. It's kept with the site, a repository of its own that maintainers check out at
    /// `website/`; without it, the checks of the live file are skipped.
    private static let liveFile = repo.appending(path: "website/hubspot/app/status.json")
    static var hasLiveFile: Bool { FileManager.default.fileExists(atPath: liveFile.path) }

    /// A status file with these versions, the Mac download, and an iPhone link only if given.
    private static func file(latest: String = #"{"version": "1.2", "build": 7}"#, minimum: String? = #""1.0""#,
                             iphone: String = "", whatsNew: [String] = ["Faster maps"], welcome: String? = nil) -> Data {
        var parts = [#""format": "bikar-status""#, #""version": 1"#, #""latest": \#(latest)"#]
        if let minimum { parts.append(#""minimum": \#(minimum)"#) }
        parts.append(#""whatsNew": [\#(whatsNew.map { "\"\($0)\"" }.joined(separator: ", "))]"#)
        parts.append(#""devices": {"iphone": {"download": "\#(iphone)"}, "ipad": {"download": ""}, "mac": {"download": "\#(mac)"}}"#)
        if let welcome { parts.append(#""welcome": \#(welcome)"#) }
        return Data("{\(parts.joined(separator: ", "))}".utf8)
    }

    private static func v(_ s: String, _ b: String? = nil) -> AppVersion { AppVersion(s, build: b)! }

    // MARK: Reading the file

    @Test(.enabled(if: AppStatusTests.hasLiveFile, "bikar.app's status file is checked out at website/"))
    func theFileForBikarAppReads() throws {
        let data = try Data(contentsOf: Self.liveFile)
        let s = try AppStatus.decode(data)
        #expect(s.problems.isEmpty, "\(s.problems)")
        let w = try #require(s.welcome)
        #expect(w.id == "welcome-2026-11")
        #expect(w.show == .once)
        #expect(w.link?.host == "www.bikar.app")
        // Whichever release is live, the file agrees with itself (the version on offer is the one its download is of) and
        // offers nothing newer than this source tree makes.
        guard case .value(let latest) = s.latest else { Issue.record("no latest version"); return }
        #expect(latest.build != nil, "the live build is named")
        let project = try String(contentsOf: Self.repo.appending(path: "project.yml"), encoding: .utf8)
        let ours = try #require(project.firstMatch(of: /MARKETING_VERSION: "([0-9.]+)"/).flatMap { AppVersion(String($0.1)) })
        #expect(!ours.isOlder(than: Self.v(latest.text)), "the site offers \(latest.text), and this tree makes \(ours.text)")
        #expect(s.minimum == .value(Self.v("0.9.4", "11")))
        #expect(s.network.minimum == .value(Self.v("0.9.4", "11")))
        #expect(s.devices[.mac]?.download?.absoluteString == "https://www.bikar.app/hubfs/bikar/downloads/Bikar-\(latest.text)-mac.dmg")
        // No TestFlight or App Store link on the site yet: iPhone and iPad have none, so they're never prompted.
        #expect(s.devices[.iphone]?.download == nil)
        #expect(s.devices[.ipad]?.download == nil)
        // An app of that release is up to date on every device.
        for d in StatusDevice.allCases {
            #expect(s.update(for: d, current: latest, fresh: true, dismissed: nil).prompt == .none)
        }
        // The map and racing rules are compatible back to 0.9.4.
        if case .available = s.update(for: .mac, current: Self.v("0.9.4", "11"), fresh: true, dismissed: nil).prompt {} else {
            Issue.record("a 0.9.4 Mac isn't offered \(latest.text)")
        }
        // 0.9.4 changed built-in courses and the calendar (Velora's Mars became Jezero crater), so every rider is on it: a
        // 0.9.3 Mac has to update, and an iPhone, with no download link yet, isn't trapped (it rides solo; riding with
        // others is off below the minimum).
        if case .required = s.update(for: .mac, current: Self.v("0.9.3", "9"), fresh: true, dismissed: nil).prompt {} else {
            Issue.record("a 0.9.3 Mac isn't required to update")
        }
        #expect(s.update(for: .iphone, current: Self.v("0.9.3", "9"), fresh: true, dismissed: nil).prompt == .none)
        // Strava's sign-in helper is where the app looks by default.
        #expect(s.helper("strava") == .address(StravaService.defaultHelper))
    }

    @Test func helperAddressesAreReadOrKept() throws {
        func read(_ helpers: String) throws -> AppStatus {
            try AppStatus.decode(Data(#"{"format": "bikar-status", "version": 1, "helpers": \#(helpers)}"#.utf8))
        }
        let moved = try read(#"{"strava": "https://www.bikar.app/hs/serverless/bikar-strava-2", "intervals": "https://www.bikar.app/hs/serverless/bikar-icu"}"#)
        #expect(moved.helper("strava") == .address(URL(string: "https://www.bikar.app/hs/serverless/bikar-strava-2")!))
        #expect(moved.helper("intervals") == .address(URL(string: "https://www.bikar.app/hs/serverless/bikar-icu")!))
        #expect(moved.problems.isEmpty, "\(moved.problems)")
        // None given, or empty: the app's built-in address.
        #expect(try AppStatus.decode(Self.file()).helper("strava") == .builtIn)
        #expect(try read(#"{"strava": ""}"#).helper("strava") == .builtIn)
        #expect(try read(#"{}"#).helper("strava") == .builtIn)
        // Given but unusable: the app keeps the address it had, because the default may be the host that's been left.
        for bad in [#"{"strava": "http://www.bikar.app/hs/serverless/bikar-strava"}"#, #"{"strava": 5}"#, #"{"strava": "not a link"}"#,
                    #""everywhere""#, #"[1]"#] {
            let s = try read(bad)
            #expect(s.helper("strava") == .keep, "\(bad)")
            #expect(s.problems.count == 1, "\(bad): \(s.problems)")
        }
        // A name that isn't a service is left out, and says nothing about Strava's.
        let odd = try read(#"{"Strava!": "https://www.bikar.app/hs/serverless/bikar-strava"}"#)
        #expect(odd.helper("strava") == .builtIn)
        #expect(odd.problems.count == 1)
    }

    /// The status file isn't signed, and the Strava helper is handed riders' sign-in codes and refresh tokens: it's
    /// only ever on bikar.app. Any other address is refused (the app keeps the one it had), and one saved by an older
    /// version is dropped for the built-in one.
    @MainActor @Test func theStravaHelperIsOnlyEverOnBikarApp() throws {
        func read(_ address: String) throws -> AppStatus {
            try AppStatus.decode(Data(#"{"format": "bikar-status", "version": 1, "helpers": {"strava": "\#(address)"}}"#.utf8))
        }
        for evil in ["https://helper.example/strava", "https://www.bikar.app.evil.example/hs/serverless/bikar-strava",
                     "https://www.bikar.app/hubfs/bikar-strava", "https://evil@www.bikar.app/hs/serverless/bikar-strava",
                     "https://www.bikar.app:8443/hs/serverless/bikar-strava", "https://bikar.app/hs/serverless/bikar-strava",
                     "https://www.bikar.app/hs/serverless/../../hubfs/x"] {
            let s = try read(evil)
            #expect(s.helper("strava") == .keep, "\(evil)")
            #expect(s.problems.count == 1, "\(evil): \(s.problems)")
            #expect(StravaService.helperAddress(evil) == nil, "\(evil)")
        }
        #expect(StravaService.helperAddress(StravaService.defaultHelper.absoluteString) == StravaService.defaultHelper)
        // An address an older version saved from the file goes too: the built-in one is used.
        let defaults = try #require(UserDefaults(suiteName: "strava-helper-\(UUID().uuidString)"))
        defaults.set("https://helper.example/strava", forKey: StravaService.Keys.helper)
        let strava = StravaService(defaults: defaults)
        #expect(strava.helper == StravaService.defaultHelper)
        strava.useHelper(URL(string: "https://helper.example/strava"))
        #expect(strava.helper == StravaService.defaultHelper)
        strava.useHelper(URL(string: "https://www.bikar.app/hs/serverless/bikar-strava-2"))
        #expect(strava.helper.absoluteString == "https://www.bikar.app/hs/serverless/bikar-strava-2")
        // The download and welcome links: the App Store, TestFlight and bikar.app only.
        let links = try AppStatus.decode(Self.file(iphone: "https://evil.example/bikar.ipa",
                                                   welcome: #"{"id": "w", "title": "Hi", "body": "Hello", "link": {"url": "https://evil.example/"}}"#))
        #expect(links.devices[.iphone]?.download == nil)
        #expect(links.devices[.mac]?.download?.host == "www.bikar.app")
        #expect(links.welcome?.link == nil)
        #expect(links.problems.count == 2, "\(links.problems)")
    }

    @MainActor @Test func theAppIsToldWhereTheHelpersAre() async {
        let data = Data(#"{"format": "bikar-status", "version": 1, "helpers": {"strava": "https://www.bikar.app/hs/serverless/bikar-strava-2"}}"#.utf8)
        let s = Self.service(Self.defaults()) { _ in data }
        var told: AppStatus.HelperSetting?
        s.onApply = { told = $0.helper("strava") }
        await s.check()
        #expect(told == .address(URL(string: "https://www.bikar.app/hs/serverless/bikar-strava-2")!))
        // Offline, the saved copy says the same.
        let defaults = Self.defaults()
        await Self.service(defaults) { _ in data }.check()
        let offline = Self.service(defaults, fetch: Self.offline)
        told = nil
        offline.onApply = { told = $0.helper("strava") }
        await offline.check()
        #expect(told == .address(URL(string: "https://www.bikar.app/hs/serverless/bikar-strava-2")!))
    }

    @Test func theExamplesInTheDocsRead() throws {
        let doc = try String(contentsOf: Self.repo.appending(path: "docs/status-file.md"), encoding: .utf8)
        let blocks = doc.components(separatedBy: "```json\n").dropFirst().compactMap { $0.components(separatedBy: "```").first }
        #expect(blocks.count == 5)
        for block in blocks {
            let s = try AppStatus.decode(Data(block.utf8))
            #expect(s.problems.isEmpty, "\(s.problems)")
        }
        // The specials example: two specials, both readable.
        #expect(try AppStatus.decode(Data(blocks[1].utf8)).specials.map(\.id) == ["london-gp-2026-11", "sunday-social-2026-11"])
    }

    @Test func versionsAreWrittenEitherWay() throws {
        for (json, build) in [(#""1.2""#, nil), (#"{"version": "1.2", "build": 7}"#, "7"), (#"{"version": "1.2", "build": "7"}"#, "7"),
                              (#"{"version": "1.2", "build": null}"#, nil)] {
            let s = try AppStatus.decode(Self.file(latest: json))
            #expect(s.latest == .value(Self.v("1.2", build)), "\(json)")
            #expect(s.problems.isEmpty, "\(json): \(s.problems)")
        }
    }

    @Test func theWrongFormatOrVersionIsRefused() {
        #expect(throws: AppStatus.ReadError.notJSON) { try AppStatus.decode(Data("<html>Not found</html>".utf8)) }
        #expect(throws: AppStatus.ReadError.notJSON) { try AppStatus.decode(Data("[1, 2]".utf8)) }
        #expect(throws: AppStatus.ReadError.wrongFormat(nil)) { try AppStatus.decode(Data(#"{"version": 1}"#.utf8)) }
        #expect(throws: AppStatus.ReadError.wrongFormat("something-else")) {
            try AppStatus.decode(Data(#"{"format": "something-else", "version": 1}"#.utf8))
        }
        #expect(throws: AppStatus.ReadError.wrongVersion(2)) { try AppStatus.decode(Data(#"{"format": "bikar-status", "version": 2}"#.utf8)) }
        #expect(throws: AppStatus.ReadError.wrongVersion(nil)) { try AppStatus.decode(Data(#"{"format": "bikar-status"}"#.utf8)) }
        #expect(throws: AppStatus.ReadError.tooBig(AppStatus.maxBytes + 1)) { try AppStatus.decode(Data(count: AppStatus.maxBytes + 1)) }
    }

    @Test func aBadPartIsLeftOutAndTheRestKept() throws {
        let json = #"""
        {"format": "bikar-status", "version": 1, "extra": "ignored",
         "welcome": {"id": "w1", "title": "Hello", "body": "", "show": "sometimes"},
         "latest": "1.x", "minimum": {"build": 3},
         "devices": {"mac": {"download": "http://insecure.example/b.dmg"}, "watch": {"download": "https://x.example"},
                     "iphone": {"download": 5}, "ipad": {"download": "https://apps.apple.com/app/id1"}}}
        """#
        let s = try AppStatus.decode(Data(json.utf8))
        #expect(s.welcome == nil)
        #expect(s.latest == .unreadable)
        #expect(s.minimum == .unreadable)
        #expect(s.devices[.mac]?.download == nil)
        #expect(s.devices[.iphone] == nil)
        #expect(s.devices[.ipad]?.download?.host == "apps.apple.com")
        #expect(s.problems.count == 6, "\(s.problems)")
        // And none of it gets in anyone's way.
        for d in StatusDevice.allCases {
            #expect(s.update(for: d, current: Self.v("0.1"), fresh: true, dismissed: nil).prompt == .none)
        }
        // A welcome with everything it needs, and a show it doesn't know: shown once.
        let ok = try AppStatus.decode(Self.file(welcome: #"{"id": "w2", "title": "Hi", "body": "Ride on", "show": "hourly"}"#))
        #expect(ok.welcome?.show == .once)
        #expect(ok.welcome?.linkTitle == "Read more")
        #expect(ok.welcome?.link == nil)
    }

    // MARK: Versions

    @Test func versionsCompareNumberByNumber() {
        #expect(Self.v("1.9").isOlder(than: Self.v("1.10")))
        #expect(!Self.v("1.10").isOlder(than: Self.v("1.9")))
        #expect(Self.v("1.99").isOlder(than: Self.v("2")))
        #expect(Self.v("1.0").compare(Self.v("1.0.0")) == .orderedSame)
        #expect(Self.v("1.0.1").compare(Self.v("1.0")) == .orderedDescending)
        #expect(Self.v("1.10.0").key == "1.10")
        #expect(Self.v("1.2", "7").key == "1.2(7)")
        #expect(Self.v(" 1.2 ").text == "1.2")
        for bad in ["", "1.x", "1..2", "v1.0", "1.0-beta", "1.2.3.4.5", "-1", "١.٢", "1,2"] {
            #expect(AppVersion(bad) == nil, "\(bad)")
        }
        #expect(AppVersion("1.2", build: "abc") == nil)
    }

    @Test func theSameVersionComparesByBuild() {
        #expect(Self.v("1.0", "1").isOlder(than: Self.v("1.0", "2")))
        #expect(Self.v("1.0", "9").isOlder(than: Self.v("1.0", "10")))
        #expect(Self.v("1.0", "2").compare(Self.v("1.0", "2.0")) == .orderedSame)
        // A newer version wins whatever the builds.
        #expect(Self.v("1.0", "50").isOlder(than: Self.v("1.1", "1")))
    }

    @Test func aMissingBuildMeansAnyBuild() {
        #expect(Self.v("1.0").compare(Self.v("1.0", "5")) == .orderedSame)
        #expect(Self.v("1.0", "5").compare(Self.v("1.0")) == .orderedSame)
        #expect(Self.v("1.0", "5").isOlder(than: Self.v("1.1")))
    }

    // MARK: Decisions

    @Test func belowTheMinimumIsRequired() throws {
        let s = try AppStatus.decode(Self.file(minimum: #""1.1""#))
        let (prompt, _) = s.update(for: .mac, current: Self.v("1.0", "3"), fresh: true, dismissed: "1.2(7)")
        guard case .required(let offer) = prompt else { Issue.record("expected required, got \(prompt)"); return }
        #expect(offer.download.absoluteString == Self.mac)
        #expect(offer.downloadTitle == "Download for Mac")
        #expect(offer.whatsNew == ["Faster maps"])
        #expect(offer.belowMinimum)
    }

    @Test func behindTheLatestIsOfferedOncePerVersion() throws {
        let s = try AppStatus.decode(Self.file(iphone: Self.testFlight))
        guard case .available(let offer) = s.update(for: .iphone, current: Self.v("1.1", "4"), fresh: true, dismissed: nil).prompt else {
            Issue.record("expected an update offer"); return
        }
        #expect(offer.downloadTitle == "Open TestFlight")
        #expect(offer.versionLine == "Bikar 1.2 is out. You have 1.1.")
        #expect(!offer.belowMinimum)
        // Closed once for 1.2 build 7: not again for it.
        #expect(s.update(for: .iphone, current: Self.v("1.1", "4"), fresh: true, dismissed: "1.2(7)").prompt == .none)
        // A new build of the same version is offered by build.
        guard case .available(let build) = s.update(for: .iphone, current: Self.v("1.2", "6"), fresh: true, dismissed: "1.1").prompt else {
            Issue.record("expected an update offer for a newer build"); return
        }
        #expect(build.versionLine == "Build 7 of Bikar 1.2 is out. You have build 6.")
    }

    @Test func upToDateSaysNothing() throws {
        let s = try AppStatus.decode(Self.file(iphone: Self.testFlight))
        for current in [Self.v("1.2", "7"), Self.v("1.2"), Self.v("1.3", "1"), Self.v("1.2", "8")] {
            #expect(s.update(for: .iphone, current: current, fresh: true, dismissed: nil).prompt == .none, "\(current)")
        }
    }

    @Test func aBadFileNeverBlocks() throws {
        let old = Self.v("0.9", "1")
        // A minimum above the latest makes no sense: no prompt of any kind.
        let upsideDown = try AppStatus.decode(Self.file(minimum: #""1.5""#))
        #expect(upsideDown.update(for: .mac, current: old, fresh: true, dismissed: nil).prompt == .none)
        // An unreadable latest or minimum.
        let badLatest = try AppStatus.decode(Self.file(latest: #""soon""#))
        #expect(badLatest.update(for: .mac, current: old, fresh: true, dismissed: nil).prompt == .none)
        let badMinimum = try AppStatus.decode(Self.file(minimum: #""1.x""#))
        #expect(badMinimum.update(for: .mac, current: old, fresh: true, dismissed: nil).prompt == .none)
        // No latest at all: a minimum alone doesn't block.
        let noLatest = try AppStatus.decode(Data(#"{"format": "bikar-status", "version": 1, "minimum": "2.0", "devices": {"mac": {"download": "\#(Self.mac)"}}}"#.utf8))
        #expect(noLatest.update(for: .mac, current: old, fresh: true, dismissed: nil).prompt == .none)
        // Below the minimum on an iPhone with no download link: nowhere to go, so no block (and no notice).
        let noLink = try AppStatus.decode(Self.file(minimum: #""1.1""#))
        #expect(noLink.update(for: .iphone, current: old, fresh: true, dismissed: nil).prompt == .none)
        // This build's own version can't be read.
        #expect(noLink.update(for: .mac, current: nil, fresh: true, dismissed: nil).prompt == .none)
    }

    @Test func aDeviceCanHaveItsOwnVersions() throws {
        let json = #"""
        {"format": "bikar-status", "version": 1, "latest": "1.2", "minimum": "1.0", "whatsNew": ["Everywhere"],
         "devices": {"mac": {"download": "\#(Self.mac)", "latest": "1.3", "minimum": "1.3", "whatsNew": ["Mac only"]},
                     "iphone": {"download": "\#(Self.testFlight)"}}}
        """#
        let s = try AppStatus.decode(Data(json.utf8))
        guard case .required(let mac) = s.update(for: .mac, current: Self.v("1.2"), fresh: true, dismissed: nil).prompt else {
            Issue.record("the Mac's own minimum should apply"); return
        }
        #expect(mac.latest == Self.v("1.3"))
        #expect(mac.whatsNew == ["Mac only"])
        #expect(s.update(for: .iphone, current: Self.v("1.2"), fresh: true, dismissed: nil).prompt == .none)
        guard case .available(let phone) = s.update(for: .iphone, current: Self.v("1.1"), fresh: true, dismissed: nil).prompt else {
            Issue.record("the iPhone should use the file's versions"); return
        }
        #expect(phone.whatsNew == ["Everywhere"])
    }

    @Test func theWelcomeIsShownOncePerID() throws {
        let once = try AppStatus.decode(Self.file(welcome: #"{"id": "w1", "title": "Hi", "body": "Ride on"}"#))
        #expect(once.welcomeToShow(seen: [])?.id == "w1")
        #expect(once.welcomeToShow(seen: ["w0", "w1"]) == nil)
        #expect(once.welcomeToShow(seen: ["w0"])?.id == "w1")
        let every = try AppStatus.decode(Self.file(welcome: #"{"id": "w1", "title": "Hi", "body": "Ride on", "show": "everyLaunch"}"#))
        #expect(every.welcomeToShow(seen: ["w1"])?.id == "w1")
    }

    // MARK: The check at launch

    private static func defaults() -> UserDefaults {
        let name = "bikar.tests.status.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @MainActor private static func service(_ defaults: UserDefaults, version: AppVersion = AppStatusTests.v("1.0", "1"), device: StatusDevice = .mac,
                                fetch: @escaping @Sendable (URL) async throws -> Data) -> AppStatusService {
        let setup = AppStatusService.Setup(source: URL(string: "https://status.example/status.json"), current: version, device: device)
        return AppStatusService(setup: setup, defaults: defaults, fetch: fetch)
    }

    private static let offline: @Sendable (URL) async throws -> Data = { _ in throw URLError(.notConnectedToInternet) }

    @MainActor @Test func freshlyBelowTheMinimumBlocks() async throws {
        let data = Self.file(minimum: #""1.1""#)
        let s = Self.service(Self.defaults()) { _ in data }
        await s.check()
        #expect(s.source == .network)
        #expect(s.required?.latest == Self.v("1.2", "7"))
        #expect(s.prompts.isEmpty)
    }

    @MainActor @Test func offlineTheSavedCopyIsUsedButNeverBlocks() async throws {
        let defaults = Self.defaults()
        let data = Self.file(minimum: #""1.1""#)
        let online = Self.service(defaults) { _ in data }
        await online.check()
        #expect(online.required != nil)
        // Next launch, offline: the saved copy says below the minimum, so it's offered, not required.
        let offline = Self.service(defaults, fetch: Self.offline)
        await offline.check()
        #expect(offline.source == .saved)
        #expect(offline.required == nil)
        guard case .update(let offer)? = offline.prompts.first else { Issue.record("expected an update notice"); return }
        #expect(offer.belowMinimum)
        // A broken file online is no better than being offline: the last good copy is used.
        let broken = Self.service(defaults) { _ in Data("{\"format\": \"bikar-status\", \"version\": 7}".utf8) }
        await broken.check()
        #expect(broken.source == .saved)
        #expect(broken.required == nil)
    }

    @MainActor @Test func offlineWithNothingSavedSaysNothing() async {
        let s = Self.service(Self.defaults(), fetch: Self.offline)
        await s.check()
        #expect(s.source == .none)
        #expect(s.required == nil)
        #expect(s.prompts.isEmpty)
        let garbage = Self.service(Self.defaults()) { _ in Data("<html>500</html>".utf8) }
        await garbage.check()
        #expect(garbage.required == nil)
        #expect(garbage.prompts.isEmpty)
    }

    @MainActor @Test func aFailedCheckLaterChangesNothing() async throws {
        // Blocked this run; then "Check again" fails (offline): still blocked, rather than let through by the saved copy.
        let defaults = Self.defaults()
        let data = Self.file(minimum: #""1.1""#)
        let calls = Counter()
        let s = Self.service(defaults) { _ in
            if calls.next() == 0 { return data }
            throw URLError(.notConnectedToInternet)
        }
        await s.check()
        #expect(s.required != nil)
        await s.check(bypassCDN: true)
        #expect(s.required != nil)
    }

    @MainActor @Test func theWelcomeComesOnceThenTheUpdate() async throws {
        let defaults = Self.defaults()
        let data = Self.file(welcome: #"{"id": "w1", "title": "Hi", "body": "Ride on"}"#)
        let first = Self.service(defaults, version: Self.v("1.1")) { _ in data }
        await first.check()
        #expect(first.prompts.map(\.id) == ["welcome:w1", "update:1.2(7)"])
        first.dismiss(first.prompts[0])
        #expect(first.prompts.map(\.id) == ["update:1.2(7)"])
        // Checked again in the same run: nothing comes back.
        await first.check()
        #expect(first.prompts.map(\.id) == ["update:1.2(7)"])
        first.dismiss(first.prompts[0])
        // The next launch: both have been seen.
        let second = Self.service(defaults, version: Self.v("1.1")) { _ in data }
        await second.check()
        #expect(second.prompts.isEmpty)
        // A new message, and a new version: both shown.
        let newer = Self.file(latest: #""1.3""#, welcome: #"{"id": "w2", "title": "News", "body": "A new map"}"#)
        let third = Self.service(defaults, version: Self.v("1.1")) { _ in newer }
        await third.check()
        #expect(third.prompts.map(\.id) == ["welcome:w2", "update:1.3"])
    }

    @MainActor @Test func anEveryLaunchWelcomeComesBackNextLaunch() async throws {
        let defaults = Self.defaults()
        let data = Self.file(welcome: #"{"id": "w1", "title": "Hi", "body": "Ride on", "show": "everyLaunch"}"#)
        let first = Self.service(defaults, version: Self.v("1.2", "7")) { _ in data }
        await first.check()
        first.dismiss(first.prompts[0])
        await first.check()
        #expect(first.prompts.isEmpty, "once per launch")
        let second = Self.service(defaults, version: Self.v("1.2", "7")) { _ in data }
        await second.check()
        #expect(second.prompts.map(\.id) == ["welcome:w1"])
    }

    @MainActor @Test func noSourceMeansNoCheck() async {
        let calls = Counter()
        let setup = AppStatusService.Setup(source: nil, current: Self.v("0.1"), device: .mac)
        let s = AppStatusService(setup: setup, defaults: Self.defaults()) { _ in _ = calls.next(); return Self.file(minimum: #""1.1""#) }
        await s.check()
        #expect(calls.count == 0)
        #expect(s.required == nil)
    }

    @MainActor @Test func resetForgetsWhatWasSeen() async throws {
        let defaults = Self.defaults()
        let data = Self.file(welcome: #"{"id": "w1", "title": "Hi", "body": "Ride on"}"#)
        let first = Self.service(defaults, version: Self.v("1.2", "7")) { _ in data }
        await first.check()
        first.dismiss(first.prompts[0])
        let setup = AppStatusService.Setup(source: URL(string: "https://status.example/s.json"), current: Self.v("1.2", "7"), device: .mac, reset: true)
        let again = AppStatusService(setup: setup, defaults: defaults, fetch: Self.offline)
        await again.check()
        #expect(again.source == .none, "the saved copy went too")
        #expect(defaults.stringArray(forKey: AppStatusService.Keys.seen) == nil)
    }

    @Test func requestsSkipTheCDNsOldCopy() {
        let url = URL(string: "https://www.bikar.app/hubfs/bikar/app/status.json")!
        let now = Date(timeIntervalSince1970: 1_800_000_123)
        #expect(AppStatusService.requestURL(url, now: now).absoluteString == "\(url.absoluteString)?t=\(1_800_000_123 / 900)")
        #expect(AppStatusService.requestURL(url, bypassCDN: true, now: now).absoluteString == "\(url.absoluteString)?t=1800000123")
        let local = URL(fileURLWithPath: "/tmp/status.json")
        #expect(AppStatusService.requestURL(local, now: now) == local)
    }
}

/// Counts calls from the fetch closure, which may run off the main actor.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    var count: Int { lock.withLock { n } }
    func next() -> Int { lock.withLock { defer { n += 1 }; return n } }
}
