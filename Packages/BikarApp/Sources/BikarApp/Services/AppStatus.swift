import Foundation
import Observation
import BikarCore

// The status file on bikar.app: a welcome message, the latest and oldest supported versions, where each device
// downloads Bikar, the addresses of the helpers that finish sign-ins (Strava's, for now), special events for the
// calendar, the rules for riding with others (its own minimum version, a pause), the maintainers' signed lists (hidden
// names, extra places to start finding riders), maps to download and a featured workout. The app reads it at launch,
// in the background, and keeps the last good copy for when it's offline.
// The format, and how to change it, are in docs/status-file.md; bikar.app serves the file itself.
//
// The app never needs the file: every part is optional and adds to what's built in, and nothing waits for it.
// Nothing in the file can stop anyone riding by mistake: a file that's missing, unreachable, malformed or makes no
// sense (a minimum above the latest, the wrong format or version) is logged and ignored, and only a minimum read
// fresh from bikar.app this launch, with a download link for this device, blocks the app. Below a minimum, riding
// with others is off even on the saved copy, so a version with a known flaw stays off the network.

// MARK: - Versions

/// A version of the app: its marketing version (`CFBundleShortVersionString`, "1.10") and, if known, its build
/// (`CFBundleVersion`, "3").
public struct AppVersion: Equatable, Sendable, CustomStringConvertible {
    /// "1.10" as [1, 10].
    let numbers: [Int]
    /// The build as numbers, or nil when there isn't one.
    let build: [Int]?
    /// The version as written.
    public let text: String
    let buildText: String?

    /// Nil unless the version (and the build, if there is one) is made of whole numbers separated by dots.
    init?(_ version: String, build: String? = nil) {
        let version = version.trimmingCharacters(in: .whitespaces)
        guard let numbers = Self.parse(version) else { return nil }
        self.numbers = numbers
        text = version
        let build = build?.trimmingCharacters(in: .whitespaces)
        if let build, !build.isEmpty {
            guard let b = Self.parse(build) else { return nil }
            self.build = b
            buildText = build
        } else {
            self.build = nil
            buildText = nil
        }
    }

    /// "1.10.2" as [1, 10, 2]: one to four whole numbers, each a few digits at most.
    static func parse(_ s: String) -> [Int]? {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 4 else { return nil }
        var out: [Int] = []
        for p in parts {
            guard !p.isEmpty, p.count <= 9, p.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(p) else { return nil }
            out.append(n)
        }
        return out
    }

    /// Number by number, so 1.10 comes after 1.9, and missing numbers count as 0 (1.0 is 1.0.0).
    private static func compare(_ a: [Int], _ b: [Int]) -> ComparisonResult {
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x < y ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    /// The version first; then, for the same version, the build, but only if both have one: a version without a
    /// build stands for every build of it.
    func compare(_ other: AppVersion) -> ComparisonResult {
        let byVersion = Self.compare(numbers, other.numbers)
        guard byVersion == .orderedSame, let build, let otherBuild = other.build else { return byVersion }
        return Self.compare(build, otherBuild)
    }

    func isOlder(than other: AppVersion) -> Bool { compare(other) == .orderedAscending }

    /// The same marketing version, whatever the builds.
    func sameVersion(as other: AppVersion) -> Bool { Self.compare(numbers, other.numbers) == .orderedSame }

    /// "1.10(3)", with trailing zeros dropped, for remembering which update was offered.
    var key: String {
        func short(_ n: [Int]) -> String {
            var n = n
            while n.count > 1, n.last == 0 { n.removeLast() }
            return n.map(String.init).joined(separator: ".")
        }
        return short(numbers) + (build.map { "(\(short($0)))" } ?? "")
    }

    public var description: String { buildText.map { "\(text) (\($0))" } ?? text }
}

/// The devices the file has download links for.
public enum StatusDevice: String, CaseIterable, Sendable {
    case iphone, ipad, mac

    public var title: String {
        switch self {
        case .iphone: "iPhone"
        case .ipad: "iPad"
        case .mac: "Mac"
        }
    }

    /// The Mac build is the Mac; the iPad app run on a Mac came from the App Store, so it counts as an iPad.
    @MainActor static var current: StatusDevice {
        #if targetEnvironment(macCatalyst)
        return .mac
        #else
        return AppPlatform.isTablet() ? .ipad : .iphone
        #endif
    }
}

// MARK: - The file

public struct AppStatus: Equatable, Sendable {
    static let format = "bikar-status"
    static let formatVersion = 1
    static let liveURL = URL(string: "https://www.bikar.app/hubfs/bikar/app/status.json")!
    /// The file is a few hundred bytes; anything this big isn't it.
    static let maxBytes = 64 * 1024

    public struct Welcome: Equatable, Sendable {
        enum Show: String, Sendable { case once, everyLaunch }
        let id: String
        public let title: String
        public let body: String
        public let linkTitle: String
        public let link: URL?
        let show: Show
    }

    /// A version in the file: not given, given but unreadable, or a version.
    enum Field: Equatable, Sendable {
        case absent, unreadable, value(AppVersion)
        /// A device's own version, or else the file's.
        func or(_ fallback: Field) -> Field { self == .absent ? fallback : self }
    }

    /// What the file says for one device: its download link, and versions and notes if they differ from the file's.
    struct Device: Equatable, Sendable {
        var download: URL?
        var latest: Field = .absent
        var minimum: Field = .absent
        var whatsNew: [String]?
    }

    var welcome: Welcome?
    var latest: Field = .absent
    var minimum: Field = .absent
    var whatsNew: [String] = []
    var devices: [StatusDevice: Device] = [:]
    /// Sign-in helpers by service ("strava"): https addresses. A service that isn't here uses the app's own default.
    var helpers: [String: URL] = [:]
    /// Services whose helper address was in the file but unusable ("*": the whole `helpers` part). For these the app
    /// keeps the address it had, since the default may be the very host that's been left.
    var unreadableHelpers: Set<String> = []
    /// One-off events for the calendar (`EventCalendar.specials`).
    var specials: [SpecialEvent] = []
    /// Riding with others: its own minimum version, a pause, and the signed starting points.
    var network = Network()
    /// The maintainers' signed list of hidden names. Its signature is checked when it's adopted (`ModerationBook.adopt`).
    var hideList: HideList?
    /// Maps to download, each signed by a maintainer (checked when it's downloaded: `MapDownload.check`).
    var maps: [MapOffer] = []
    /// A workout to offer on the workouts page.
    var featuredWorkout: FeaturedWorkout?

    public struct Message: Equatable, Sendable {
        public let title: String
        public let body: String
    }

    struct Network: Equatable, Sendable {
        /// Below this, the app can still ride solo but not with others.
        var minimum: Field = .absent
        /// Riding with others is off for every version (a flaw found in the network code, say), with `message`.
        var paused = false
        var message: Message?
        /// Extra DHT routers and nodes, signed by a maintainer (checked when adopted: `NetworkStart.isValid`).
        var start: NetworkStart?
    }

    public struct FeaturedWorkout: Equatable, Sendable {
        /// The workout file's own id: the app checks the download is that workout.
        let id: String
        public let title: String
        public let about: String
        let url: URL
    }

    /// Why riding with others is off on this device, if it is.
    public enum NetworkGate: Equatable, Sendable {
        /// Below the app's own minimum: the update screen covers the app when the file is fresh, and riding with
        /// others stays off even when it isn't.
        case appTooOld(minimum: AppVersion, download: URL?)
        /// Below the minimum for riding with others.
        case tooOld(minimum: AppVersion, download: URL?)
        /// Paused for everyone, with what the file says.
        case paused(Message?)
    }

    enum HelperSetting: Equatable, Sendable {
        /// Use this address.
        case address(URL)
        /// The file names none: use the app's built-in address.
        case builtIn
        /// The file's address can't be used: keep the one the app had.
        case keep
    }

    /// What the file says about one service's sign-in helper.
    func helper(_ service: String) -> HelperSetting {
        if let url = helpers[service] { return .address(url) }
        return unreadableHelpers.contains(service) || unreadableHelpers.contains("*") ? .keep : .builtIn
    }
    /// What was wrong with parts of the file (each part is checked on its own, and a bad part is left out).
    var problems: [String] = []

    enum ReadError: Error, CustomStringConvertible, Equatable {
        case notJSON
        case wrongFormat(String?)
        case wrongVersion(Int?)
        case tooBig(Int)
        case http(Int)

        var description: String {
            switch self {
            case .notJSON: "not a JSON object"
            case .wrongFormat(let f): "format is \(f.map { "\"\($0)\"" } ?? "missing"), not \"\(AppStatus.format)\""
            case .wrongVersion(let v): "version is \(v.map { String($0) } ?? "missing"), and this app reads version \(AppStatus.formatVersion)"
            case .tooBig(let n): "\(n) bytes is too big for a status file"
            case .http(let code): "HTTP \(code)"
            }
        }
    }

    /// Reads a status file. The format and version must be right, or the whole file is refused; after that, each
    /// part is read on its own, and a part that's wrong is left out and noted in `problems`.
    static func decode(_ data: Data) throws -> AppStatus {
        guard data.count <= maxBytes else { throw ReadError.tooBig(data.count) }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else { throw ReadError.notJSON }
        guard raw.format == format else { throw ReadError.wrongFormat(raw.format) }
        guard raw.version == formatVersion else { throw ReadError.wrongVersion(raw.version) }
        var s = AppStatus()
        s.problems = raw.problems
        if let w = raw.welcome { s.welcome = s.makeWelcome(from: w) }
        s.latest = s.field(raw.latest, "latest")
        s.minimum = s.field(raw.minimum, "minimum")
        s.whatsNew = clean(raw.whatsNew ?? [])
        for (key, entry) in raw.devices ?? [:] {
            guard let device = StatusDevice(rawValue: key) else { s.problems.append("devices: \"\(key)\" isn't iphone, ipad or mac"); continue }
            var d = Device()
            d.download = s.link(entry.download, "devices.\(key).download", hosts: Self.linkHosts)
            d.latest = s.field(entry.latest, "devices.\(key).latest")
            d.minimum = s.field(entry.minimum, "devices.\(key).minimum")
            d.whatsNew = entry.whatsNew.map(clean)
            s.devices[device] = d
        }
        s.unreadableHelpers = raw.unreadableHelpers
        for (service, address) in raw.helpers ?? [:] {
            guard service.count <= 32, service.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") }) else {
                s.problems.append("helpers: \"\(service.prefix(32))\" isn't a service name; left out")
                continue
            }
            if address.trimmingCharacters(in: .whitespaces).isEmpty {
                // Empty: the built-in address, as if it weren't there.
            } else if let url = s.link(address, "helpers.\(service)") {
                // Only Bikar's own helpers, on bikar.app (`StravaService.helperAddress` says why: they're handed
                // riders' sign-in codes and refresh tokens, and this file isn't signed). Anything else is refused,
                // and the app keeps the address it had.
                if StravaService.helperAddress(url.absoluteString) != nil {
                    s.helpers[service] = url
                } else {
                    s.problems.append("helpers.\(service): \"\(address)\" isn't under \(StravaService.helperPrefix); refused")
                    print("[status] refused sign-in helper for \(service): \(address) (only \(StravaService.helperPrefix) is accepted)")
                    s.unreadableHelpers.insert(service)
                }
            } else {
                s.unreadableHelpers.insert(service)
            }
        }
        if let raws = raw.specials {
            let (list, problems) = SpecialEvent.read(raws)
            s.specials = list
            s.problems += problems
        }
        if let n = raw.network {
            s.network.minimum = s.field(n.minimum, "network.minimum")
            s.network.paused = n.paused ?? false
            if let m = n.message {
                let title = m.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let body = m.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if title.isEmpty || body.isEmpty { s.problems.append("network.message: needs a title and a body; not shown") } else { s.network.message = Message(title: title, body: body) }
            }
            if let start = n.start {
                if let start, start.isValid(trusting: start.maintainer.isEmpty ? [] : [start.maintainer]) { s.network.start = start } else { s.problems.append("network.start: unreadable, or its signature doesn't check out; left out") }
            }
        }
        if let list = raw.hideList {
            if let list, list.isPlausible { s.hideList = list } else { s.problems.append("hideList: unreadable; left out") }
        }
        if let raws = raw.maps {
            let (offers, problems) = MapOffer.read(raws)
            s.maps = offers
            s.problems += problems
        }
        if let w = raw.featuredWorkout { s.featuredWorkout = s.makeFeatured(from: w) }
        return s
    }

    private mutating func makeFeatured(from raw: RawFeatured?) -> FeaturedWorkout? {
        guard let raw else { problems.append("featuredWorkout: unreadable; not shown"); return nil }
        let id = raw.id?.trimmingCharacters(in: .whitespaces) ?? ""
        let title = raw.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let about = raw.about?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !id.isEmpty, id.count <= 60, id.range(of: #"^[a-z0-9]+(-[a-z0-9]+)*$"#, options: .regularExpression) != nil,
              !title.isEmpty, title.count <= 60, about.count <= 240 else {
            problems.append("featuredWorkout: needs the workout's id, a title of up to 60 characters and an about of up to 240; not shown")
            return nil
        }
        guard let url = link(raw.url, "featuredWorkout.url") else {
            if raw.url?.isEmpty ?? true { problems.append("featuredWorkout: needs a url; not shown") }
            return nil
        }
        return FeaturedWorkout(id: id, title: title, about: about, url: url)
    }

    private mutating func makeWelcome(from raw: RawWelcome) -> Welcome? {
        let id = raw.id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = raw.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let body = raw.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !id.isEmpty, !title.isEmpty, !body.isEmpty else {
            problems.append("welcome: needs an id, a title and a body; not shown")
            return nil
        }
        var show = Welcome.Show.once
        if let s = raw.show {
            if let known = Welcome.Show(rawValue: s) { show = known } else { problems.append("welcome.show: \"\(s)\" isn't once or everyLaunch; shown once") }
        }
        let link = self.link(raw.link?.url, "welcome.link.url", hosts: Self.linkHosts)
        let linkTitle = raw.link?.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Welcome(id: id, title: title, body: body, linkTitle: linkTitle.isEmpty ? tr("Read more") : linkTitle, link: link, show: show)
    }

    private mutating func field(_ raw: RawVersion??, _ name: String) -> Field {
        switch raw {
        case .none: return .absent
        case .some(.none):
            problems.append("\(name): not a version (\"1.2\", or {\"version\": \"1.2\", \"build\": 3})")
            return .unreadable
        case .some(.some(let v)):
            guard let version = AppVersion(v.version, build: v.build) else {
                problems.append("\(name): \(v.version)\(v.build.map { " build \($0)" } ?? "") isn't whole numbers and dots")
                return .unreadable
            }
            return .value(version)
        }
    }

    /// Where the file's download and welcome links may go: the App Store, TestFlight and bikar.app. The file isn't
    /// signed, so a link it gives (a button the rider is asked to press) goes nowhere else.
    static let linkHosts: Set<String> = ["apps.apple.com", "testflight.apple.com", "www.bikar.app"]

    /// An https link, or nil (empty means "none yet", and anything else is noted as a problem). With `hosts`, only to
    /// one of those.
    private mutating func link(_ s: String?, _ name: String, hosts: Set<String>? = nil) -> URL? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        guard let url = URL(string: s), url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), !host.isEmpty else {
            problems.append("\(name): \"\(s)\" isn't an https link; left out")
            return nil
        }
        if let hosts, !hosts.contains(host) || url.user != nil || url.port != nil {
            problems.append("\(name): \"\(s)\" isn't on \(hosts.sorted().joined(separator: ", ")); left out")
            return nil
        }
        return url
    }

    private static func clean(_ lines: [String]) -> [String] {
        Array(lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.prefix(12))
    }

    // MARK: Decisions

    /// The welcome to show, given the ids already shown: a `once` message only if it's new.
    func welcomeToShow(seen: Set<String>) -> Welcome? {
        guard let welcome else { return nil }
        return welcome.show == .everyLaunch || !seen.contains(welcome.id) ? welcome : nil
    }

    /// What to say about updates on this device, and why (for the log).
    /// - `fresh`: the file came from bikar.app just now, rather than the copy kept from before.
    /// - `dismissed`: the `key` of the latest version whose "update available" was last closed.
    func update(for device: StatusDevice, current: AppVersion?, fresh: Bool, dismissed: String?) -> (prompt: UpdatePrompt, why: String) {
        let entry = devices[device]
        guard let current else { return (.none, "this build's own version can't be read") }
        let latest: AppVersion
        switch (entry?.latest ?? .absent).or(self.latest) {
        case .absent: return (.none, "no latest version")
        case .unreadable: return (.none, "the latest version can't be read, so updates are ignored")
        case .value(let v): latest = v
        }
        var minimum: AppVersion?
        switch (entry?.minimum ?? .absent).or(self.minimum) {
        case .absent: break
        case .unreadable: return (.none, "the minimum version can't be read, so updates are ignored")
        case .value(let v): minimum = v
        }
        if let minimum, latest.isOlder(than: minimum) {
            return (.none, "the minimum (\(minimum)) is above the latest (\(latest)), which makes no sense, so updates are ignored")
        }
        // With the minimum at or below the latest, being below the minimum means being behind the latest too.
        guard current.isOlder(than: latest) else { return (.none, "\(current) is up to date (latest \(latest))") }
        // An update you can't download isn't worth a message, and a block without a way out would be a trap.
        guard let download = entry?.download else { return (.none, "\(current) is behind \(latest), but there's no download link for the \(device.title)") }
        let offer = UpdateOffer(current: current, latest: latest, minimum: minimum, whatsNew: entry?.whatsNew ?? whatsNew,
                                download: download, device: device)
        if let minimum, current.isOlder(than: minimum) {
            if fresh { return (.required(offer), "\(current) is below the minimum \(minimum): update required") }
            if dismissed == latest.key { return (.none, "\(latest) was already offered") }
            // Only the saved copy says so: it may be out of date, and the download can't work offline. Say so, but let them ride.
            return (.available(offer), "\(current) is below the minimum \(minimum), from the saved copy: offered, not required")
        }
        if dismissed == latest.key { return (.none, "\(latest) was already offered") }
        return (.available(offer), "\(current) is behind \(latest): update offered")
    }

    /// Whether this device may ride with others, and why not. Unlike the update screen, this holds on the saved copy
    /// too, and with no download link: it only keeps the app off the network, and solo rides go on.
    func networkGate(for device: StatusDevice, current: AppVersion?) -> (gate: NetworkGate?, why: String) {
        if network.paused { return (.paused(network.message), "riding with others is paused") }
        guard let current else { return (nil, "this build's own version can't be read") }
        let entry = devices[device]
        var latest: AppVersion?
        if case .value(let v) = (entry?.latest ?? .absent).or(self.latest) { latest = v }
        if case .value(let minimum) = (entry?.minimum ?? .absent).or(self.minimum), current.isOlder(than: minimum) {
            if let latest, latest.isOlder(than: minimum) {
                // A minimum above the latest makes no sense (`update` ignores it too).
            } else {
                return (.appTooOld(minimum: minimum, download: entry?.download), "\(current) is below the minimum \(minimum): no riding with others")
            }
        }
        if case .value(let minimum) = network.minimum, current.isOlder(than: minimum) {
            return (.tooOld(minimum: minimum, download: entry?.download), "\(current) is below the minimum for riding with others, \(minimum)")
        }
        return (nil, "riding with others is open")
    }
}

/// An update this device can download.
public struct UpdateOffer: Equatable, Sendable {
    public let current: AppVersion
    public let latest: AppVersion
    public let minimum: AppVersion?
    public let whatsNew: [String]
    public let download: URL
    public let device: StatusDevice

    public var belowMinimum: Bool { minimum.map { current.isOlder(than: $0) } ?? false }

    /// The download button: the browser on a Mac (it's the disk image), TestFlight or the App Store on iPhone and iPad.
    public var downloadTitle: String {
        if device == .mac { return tr("Download for Mac") }
        switch download.host?.lowercased() {
        case "testflight.apple.com": return tr("Open TestFlight", comment: "Update available: the button that opens Apple's TestFlight app (a name).")
        case "apps.apple.com", "itunes.apple.com": return tr("Open the App Store")
        default: return tr("Download")
        }
    }

    /// "Bikar 1.2 is out. You have 1.1.", naming builds when the versions are the same.
    public var versionLine: String {
        if latest.sameVersion(as: current), let lb = latest.buildText, let cb = current.buildText {
            return tr("Build \(lb) of Bikar \(latest.text) is out. You have build \(cb).",
                      comment: "Update available: %1$@ is the new build's number, %2$@ the version (0.9.2), %3$@ your build's number.")
        }
        return tr("Bikar \(latest.text) is out. You have \(current.text).", comment: "Update available: %1$@ is the new version, %2$@ yours.")
    }
}

enum UpdatePrompt: Equatable, Sendable {
    case none
    /// A newer version: say so, once per version, and let it be closed.
    case available(UpdateOffer)
    /// Below the minimum: the app asks you to update before you ride.
    case required(UpdateOffer)
}

// MARK: - Reading the JSON

/// The file as written, every part optional, so one bad part doesn't spoil the rest.
private struct Raw: Decodable {
    var format: String?
    var version: Int?
    var welcome: RawWelcome?
    /// Outer nil: not in the file. Inner nil: there, but not a version.
    var latest: RawVersion??
    var minimum: RawVersion??
    var whatsNew: [String]?
    var devices: [String: RawDevice]?
    var helpers: [String: String]?
    /// Helper entries that aren't strings ("*": `helpers` isn't an object).
    var unreadableHelpers: Set<String> = []
    var specials: [SpecialEvent.Raw?]?
    var network: RawNetwork?
    /// Outer nil: not in the file. Inner nil: there, but unreadable.
    var hideList: HideList??
    var maps: [MapOffer.Raw?]?
    var featuredWorkout: RawFeatured??
    var problems: [String] = []

    enum Keys: String, CodingKey { case format, version, welcome, latest, minimum, whatsNew, devices, helpers, specials, network, hideList, maps, featuredWorkout }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        format = try? c.decodeIfPresent(String.self, forKey: .format)
        version = try? c.decodeIfPresent(Int.self, forKey: .version)
        welcome = Self.part(c, .welcome, &problems)
        latest = RawVersion.part(c, .latest)
        minimum = RawVersion.part(c, .minimum)
        whatsNew = Self.part(c, .whatsNew, &problems)
        if c.contains(.specials) {
            if let list = try? c.decode([Lenient<SpecialEvent.Raw>].self, forKey: .specials) { specials = list.map(\.value) } else { problems.append("specials: not a list; left out") }
        }
        network = Self.part(c, .network, &problems)
        if c.contains(.hideList) { hideList = .some(try? c.decode(HideList.self, forKey: .hideList)) }
        if c.contains(.maps) {
            if let list = try? c.decode([Lenient<MapOffer.Raw>].self, forKey: .maps) { maps = list.map(\.value) } else { problems.append("maps: not a list; left out") }
        }
        if c.contains(.featuredWorkout) { featuredWorkout = .some(try? c.decode(RawFeatured.self, forKey: .featuredWorkout)) }
        if c.contains(.helpers) {
            if let h = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: .helpers) {
                var out: [String: String] = [:]
                for key in h.allKeys {
                    if let address = try? h.decode(String.self, forKey: key) {
                        out[key.stringValue] = address
                    } else {
                        unreadableHelpers.insert(key.stringValue)
                        problems.append("helpers.\(key.stringValue): not an address; the app keeps the one it had")
                    }
                }
                helpers = out
            } else {
                unreadableHelpers.insert("*")
                problems.append("helpers: not an object; the app keeps the addresses it had")
            }
        }
        if c.contains(.devices) {
            if let d = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: .devices) {
                var out: [String: RawDevice] = [:]
                for key in d.allKeys {
                    if let entry = try? d.decode(RawDevice.self, forKey: key) { out[key.stringValue] = entry } else { problems.append("devices.\(key.stringValue): unreadable; left out") }
                }
                devices = out
            } else {
                problems.append("devices: not an object; left out")
            }
        }
    }

    private static func part<T: Decodable>(_ c: KeyedDecodingContainer<Keys>, _ key: Keys, _ problems: inout [String]) -> T? {
        guard c.contains(key) else { return nil }
        if let v = try? c.decode(T.self, forKey: key) { return v }
        problems.append("\(key.stringValue): unreadable; left out")
        return nil
    }
}

private struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

private struct RawNetwork: Decodable {
    struct RawMessage: Decodable { var title: String?; var body: String? }
    var minimum: RawVersion??
    var paused: Bool?
    var message: RawMessage?
    /// Outer nil: not in the file. Inner nil: there, but unreadable.
    var start: NetworkStart??

    enum Keys: String, CodingKey { case minimum, paused, message, start }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        minimum = RawVersion.part(c, .minimum)
        paused = try? c.decodeIfPresent(Bool.self, forKey: .paused)
        message = try? c.decodeIfPresent(RawMessage.self, forKey: .message)
        if c.contains(.start) { start = .some(try? c.decode(NetworkStart.self, forKey: .start)) }
    }
}

private struct RawFeatured: Decodable {
    var id: String?
    var title: String?
    var about: String?
    var url: String?
}

private struct RawWelcome: Decodable {
    struct Link: Decodable { var title: String?; var url: String? }
    var id: String?
    var title: String?
    var body: String?
    var link: Link?
    var show: String?
}

/// "1.2", or {"version": "1.2", "build": 3} (the build a number or a string).
private struct RawVersion: Decodable {
    var version: String
    var build: String?

    enum Keys: String, CodingKey { case version, build }

    init(from decoder: Decoder) throws {
        if let s = try? decoder.singleValueContainer().decode(String.self) {
            version = s
            return
        }
        let c = try decoder.container(keyedBy: Keys.self)
        version = try c.decode(String.self, forKey: .version)
        if try !c.contains(.build) || c.decodeNil(forKey: .build) {
            build = nil
        } else if let s = try? c.decode(String.self, forKey: .build) {
            build = s
        } else {
            // A number, or else the version can't be read at all.
            build = String(try c.decode(Int.self, forKey: .build))
        }
    }

    /// Outer nil: not in the file (or null). Inner nil: there, but not a version.
    static func part<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> RawVersion?? {
        guard c.contains(key), (try? c.decodeNil(forKey: key)) == false else { return nil }
        return .some(try? c.decode(RawVersion.self, forKey: key))
    }
}

private struct RawDevice: Decodable {
    var download: String?
    var latest: RawVersion??
    var minimum: RawVersion??
    var whatsNew: [String]?

    enum Keys: String, CodingKey { case download, latest, minimum, whatsNew }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        download = try c.decodeIfPresent(String.self, forKey: .download)
        latest = RawVersion.part(c, .latest)
        minimum = RawVersion.part(c, .minimum)
        whatsNew = try c.decodeIfPresent([String].self, forKey: .whatsNew)
    }
}

// MARK: - Checking at launch

/// Reads the status file at launch, without holding anything up, and keeps what the home screen should show:
/// a welcome and an update notice to close, or a block until the app is updated.
@MainActor @Observable
public final class AppStatusService {
    public enum Prompt: Equatable, Identifiable {
        case welcome(AppStatus.Welcome)
        case update(UpdateOffer)

        public var id: String {
            switch self {
            case .welcome(let w): "welcome:\(w.id)"
            case .update(let o): "update:\(o.latest.key)"
            }
        }
    }

    /// Where the file comes from, which version this is, and on what.
    struct Setup: Sendable {
        /// Nil: don't check.
        var source: URL?
        var current: AppVersion?
        var device: StatusDevice
        /// Forget what was seen, and the saved copy, first.
        var reset = false

        /// From the bundle and the launch flags. Tests and scripted launches (any `-bikar-` flag) don't check unless
        /// `-bikar-status` says where, so the screenshot tour never meets a message from bikar.app.
        @MainActor static func fromLaunch() -> Setup {
            let info = Bundle.main.infoDictionary ?? [:]
            let version = LaunchFlags.appVersion ?? info["CFBundleShortVersionString"] as? String ?? ""
            let build = LaunchFlags.appBuild ?? info["CFBundleVersion"] as? String
            let env = ProcessInfo.processInfo.environment
            let underTest = env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil || env["XCTestSessionIdentifier"] != nil
            let source: URL?
            switch LaunchFlags.statusSource {
            case "off"?: source = nil
            case "live"?: source = AppStatus.liveURL
            case let s?: source = s.contains("://") ? URL(string: s) : URL(fileURLWithPath: (s as NSString).expandingTildeInPath)
            case nil: source = LaunchFlags.scripted || underTest ? nil : AppStatus.liveURL
            }
            return Setup(source: source, current: AppVersion(version, build: build), device: StatusDevice.current, reset: LaunchFlags.statusReset)
        }
    }

    enum Source: Equatable { case none, network, saved }

    /// Below the minimum version: the home screen asks you to update, and can't be closed.
    public private(set) var required: UpdateOffer?
    /// Messages to show on the home screen, one at a time: the welcome, then an update.
    public private(set) var prompts: [Prompt] = []
    /// Where the file the app last went by came from.
    private(set) var source: Source = .none

    let setup: Setup
    private let defaults: UserDefaults
    private let fetch: @Sendable (URL) async throws -> Data
    @ObservationIgnored private var started = false
    @ObservationIgnored private var checking = false
    /// A decision has been made this run: a later check that fails changes nothing.
    @ObservationIgnored private var decided = false
    @ObservationIgnored private var lastCheck: Date?
    /// "Every launch" welcomes shown this run, so a check later in the run doesn't repeat them.
    @ObservationIgnored private var welcomedThisRun: Set<String> = []
    /// Called with each file the app goes by, fresh or saved: the app model hands its parts (the sign-in helpers, the
    /// specials, the signed lists, the maps) to its services. At launch it's called with the saved copy straight away,
    /// before the check, so what the app learned last time holds while it's offline.
    @ObservationIgnored var onApply: ((AppStatus) -> Void)?

    /// Checking again after this long in the background (a Mac app can stay open for days).
    static let staleAfter: TimeInterval = 6 * 3600

    enum Keys {
        static let saved = "bikar.status.saved"
        static let seen = "bikar.status.welcomesSeen"
        static let dismissed = "bikar.status.updateDismissed"
    }

    init(setup: Setup? = nil, defaults: UserDefaults = .standard, fetch: (@Sendable (URL) async throws -> Data)? = nil) {
        self.setup = setup ?? .fromLaunch()
        self.defaults = defaults
        self.fetch = fetch ?? { try await AppStatusService.download($0) }
        if self.setup.reset {
            for key in [Keys.saved, Keys.seen, Keys.dismissed] { defaults.removeObject(forKey: key) }
        }
    }

    /// Starts the launch check, once; it runs in the background. The saved copy's parts are handed over first (no
    /// messages: those wait for the check).
    public func start() {
        guard !started else { return }
        started = true
        if setup.source != nil, let data = defaults.data(forKey: Keys.saved), let saved = try? AppStatus.decode(data) {
            onApply?(saved)
        }
        Task { await check() }
    }

    /// Reads the file again if the last check is older than `age`: when "With others" opens, so a special added since
    /// launch is on the calendar.
    func refresh(ifOlderThan age: TimeInterval) {
        guard started, !checking, Date().timeIntervalSince(lastCheck ?? .distantPast) > age else { return }
        Task { await check() }
    }

    /// Back in the foreground after a long time: check again.
    public func refreshIfStale() {
        guard started, !checking, let last = lastCheck, Date().timeIntervalSince(last) > Self.staleAfter else { return }
        Task { await check() }
    }

    /// "Check again" on the update screen: straight from bikar.app, past the CDN's copy.
    func checkAgain() {
        Task { await check(bypassCDN: true) }
    }

    public func check(bypassCDN: Bool = false) async {
        guard let url = setup.source else {
            log("not checking (a test or scripted launch; -bikar-status <file|url|live> turns it on)")
            return
        }
        guard !checking else { return }
        checking = true
        defer { checking = false }
        lastCheck = Date()
        let request = Self.requestURL(url, bypassCDN: bypassCDN)
        do {
            let data = try await fetch(request)
            let status = try AppStatus.decode(data)
            defaults.set(data, forKey: Keys.saved)
            log("read \(request.absoluteString)")
            apply(status, fresh: true)
        } catch {
            log("couldn't read \(request.absoluteString): \(error)")
            guard !decided else { return }
            if let data = defaults.data(forKey: Keys.saved), let saved = try? AppStatus.decode(data) {
                log("using the copy saved last time")
                apply(saved, fresh: false)
            } else {
                decided = true
            }
        }
    }

    /// Closes a message: a welcome shown once is remembered, and so is the version an update was offered for.
    public func dismiss(_ prompt: Prompt) {
        switch prompt {
        case .welcome(let w) where w.show == .once:
            var seen = defaults.stringArray(forKey: Keys.seen) ?? []
            if !seen.contains(w.id) { seen.append(w.id) }
            defaults.set(Array(seen.suffix(50)), forKey: Keys.seen)
        case .welcome: break
        case .update(let offer):
            defaults.set(offer.latest.key, forKey: Keys.dismissed)
        }
        prompts.removeAll { $0 == prompt }
    }

    private func apply(_ status: AppStatus, fresh: Bool) {
        decided = true
        source = fresh ? .network : .saved
        for p in status.problems { log("file: \(p)") }
        onApply?(status)
        let (update, why) = status.update(for: setup.device, current: setup.current, fresh: fresh,
                                          dismissed: defaults.string(forKey: Keys.dismissed))
        log(why)
        switch update {
        case .required(let offer):
            required = offer
            prompts = []
            return
        case .available(let offer):
            required = nil
            if !prompts.contains(.update(offer)) {
                prompts.removeAll { if case .update = $0 { return true }; return false }
                prompts.append(.update(offer))
            }
        case .none:
            required = nil
        }
        let seen = Set(defaults.stringArray(forKey: Keys.seen) ?? [])
        if let w = status.welcomeToShow(seen: seen), !welcomedThisRun.contains(w.id), !prompts.contains(.welcome(w)) {
            welcomedThisRun.insert(w.id)
            prompts.insert(.welcome(w), at: 0)
        }
    }

    /// The file's address with `?t=` and the quarter-hour: HubSpot's CDN keeps a file for up to 30 days, but takes
    /// the query as part of the address, so a change reaches the app within 15 minutes. "Check again" uses the second.
    nonisolated static func requestURL(_ url: URL, bypassCDN: Bool = false, now: Date = Date()) -> URL {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        let t = Int(now.timeIntervalSince1970) / (bypassCDN ? 1 : 900)
        parts.queryItems = (parts.queryItems ?? []) + [URLQueryItem(name: "t", value: String(t))]
        return parts.url ?? url
    }

    /// The file, from bikar.app (a short timeout, no cookies, nothing cached, nothing about you but the address any
    /// request comes from) or from a local file for testing.
    nonisolated static func download(_ url: URL) async throws -> Data {
        if url.isFileURL { return try Data(contentsOf: url) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        request.setValue("Bikar", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data, response: URLResponse
        do {
            // Given up on as soon as it's over the limit, rather than read whole first.
            (data, response) = try await session.data(for: request, limit: AppStatus.maxBytes)
        } catch let e as URLError where e.code == .dataLengthExceedsMaximum {
            throw AppStatus.ReadError.tooBig(AppStatus.maxBytes + 1)
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw AppStatus.ReadError.http(http.statusCode) }
        return data
    }

    private nonisolated static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 10
        config.waitsForConnectivity = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        return URLSession(configuration: config)
    }()

    private func log(_ line: String) { print("[status] \(line)") }
}
