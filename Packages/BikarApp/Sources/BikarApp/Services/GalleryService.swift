import CryptoKit
import Foundation
import Observation
import BikarCore

/// bikar.app's map gallery in the app (docs/map-gallery.md): reads `gallery.json` (`MapGallery`), checks its signature
/// against the maintainers' keys, keeps the last good copy for offline, fetches the cards' pictures, and downloads a map
/// the rider chooses through the same checked path as a race's map (`RaceMapDownload`: https, size and time limits, the
/// right ID), before the same yes as any map file (`CustomMaps`, with its warning for a map Bikar hasn't checked).
///
/// The app never needs the gallery. With no file (offline, bikar.app down, a bad signature, an older serial than the copy
/// already held) the screen shows the saved copy, or says it can't reach the gallery; every map a rider has keeps working.
/// Nothing is read until the Map gallery opens. Requests carry nothing about the rider: no cookies, a plain user agent.
@MainActor @Observable
public final class GalleryService {
    enum Source: Equatable { case none, network, saved }

    /// The gallery as last read and checked.
    public private(set) var gallery: MapGallery?
    private(set) var source: Source = .none
    public private(set) var loading = false
    /// Why the gallery couldn't be read just now (the saved copy, if any, still shows).
    public private(set) var problem: String?
    /// Maps being downloaded, by ID.
    public private(set) var downloading: Set<String> = []
    /// A map downloaded and checked, waiting for the rider's yes.
    public var fetched: Fetched?
    /// Why the last download didn't work, for the rider.
    public var failure: String?
    /// The cards' pictures, by the picture's SHA-256 (checked against the entry's).
    private(set) var previews: [String: Data] = [:]
    /// The submission function's address (status.json's `helpers.gallery`, or the built-in one).
    public var submitURL = MapSubmission.defaultHelper

    public struct Fetched: Identifiable {
        public let entry: MapGallery.Entry
        public let download: RaceMapDownload.Fetched
        public var id: String { entry.id }
    }

    /// Where it's read from (nil: not at all), and which keys it trusts.
    public let url: URL?
    let keys: [String]
    /// Called with the ratings part once its signature has checked out (the ratings' own service keeps the newest).
    @ObservationIgnored var onRatings: ((GalleryRatings) -> Void)?
    /// Called with the index once its signature has checked out (its `tallies` say whose ledger totals to believe).
    @ObservationIgnored var onGallery: ((MapGallery) -> Void)?
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let fetch: @Sendable (URL) async throws -> Data
    @ObservationIgnored private let mapFetcher: RaceMapDownload.Fetcher
    @ObservationIgnored private var lastRead: Date?
    @ObservationIgnored private var previewJobs: Set<String> = []

    /// Read again when the screen opens after this long.
    static let staleAfter: TimeInterval = 15 * 60
    static let maxPreviewBytes = 2 << 20

    init(url: URL? = GalleryService.launchSource(), keys: [String] = GalleryService.launchKeys(), folder: URL? = nil,
         fetch: (@Sendable (URL) async throws -> Data)? = nil, mapFetcher: RaceMapDownload.Fetcher? = nil) {
        self.url = url
        self.keys = keys
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Gallery", isDirectory: true)
        self.fetch = fetch ?? { try await GalleryService.download($0, limit: MapGallery.maxBytes) }
        self.mapFetcher = mapFetcher ?? RaceMapFetcher.make()
        if LaunchFlags.arguments.contains("-bikar-gallery-reset") { try? FileManager.default.removeItem(at: self.folder) }
    }

    // MARK: Where from

    /// `-bikar-gallery <file|url|live|off>`; otherwise bikar.app's, except in tests and scripted launches (any `-bikar-`
    /// flag), which read nothing unless told where, so their screens never change with what's live.
    nonisolated static func launchSource() -> URL? {
        let env = ProcessInfo.processInfo.environment
        let underTest = env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil || env["XCTestSessionIdentifier"] != nil
        switch LaunchFlags.value("-bikar-gallery") {
        case "off"?: return nil
        case "live"?: return MapGallery.liveURL
        case let s?: return s.contains("://") ? URL(string: s) : URL(fileURLWithPath: (s as NSString).expandingTildeInPath)
        case nil: return LaunchFlags.scripted || underTest ? nil : MapGallery.liveURL
        }
    }

    /// The maintainers' keys; in a debug build, also `-bikar-gallery-key <hex>` (a throwaway key the UI tests sign their
    /// gallery with). Release builds trust only the maintainers.
    nonisolated static func launchKeys() -> [String] {
        var keys = ModerationBook.maintainerKeys
        #if DEBUG
        if let k = LaunchFlags.value("-bikar-gallery-key")?.lowercased(), Data(hex: k)?.count == 32 { keys.append(k) }
        #endif
        return keys
    }

    private var savedFile: URL { folder.appendingPathComponent("gallery.json") }
    private var previewFolder: URL { folder.appendingPathComponent("previews", isDirectory: true) }

    // MARK: Reading

    /// The saved copy straight away, then bikar.app's if it's been a while (or `force`, pulling to refresh).
    public func open(force: Bool = false) {
        loadSaved()
        guard force || Date().timeIntervalSince(lastRead ?? .distantPast) > Self.staleAfter else { return }
        Task { await refresh() }
    }

    /// The copy saved last time, if nothing newer is here yet (the map screen asks, to know which of your maps are listed).
    public func loadSaved() {
        guard gallery == nil, url != nil, let saved = try? Data(contentsOf: savedFile), let g = try? MapGallery.read(saved, trusting: keys) else { return }
        gallery = g
        source = .saved
        onGallery?(g)
        if let r = g.ratings { onRatings?(r) }
    }

    public func refresh() async {
        guard let url, !loading else {
            if url == nil { log("not reading the gallery (a test or scripted launch; -bikar-gallery <file|url|live> turns it on)") }
            return
        }
        loading = true
        defer { loading = false }
        lastRead = Date()
        let request = AppStatusService.requestURL(url)
        do {
            let data = try await fetch(request)
            let keys = keys
            let g = try await Task.detached(priority: .userInitiated) { try MapGallery.read(data, trusting: keys) }.value
            // An older index than the one held is someone putting an old file back: the one held stands.
            if let have = gallery, g.serial < have.serial {
                log("ignored gallery v\(g.serial): v\(have.serial) is newer")
                return
            }
            gallery = g
            source = .network
            problem = nil
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: savedFile, options: .atomic)
            for p in g.problems { log("gallery: \(p)") }
            log("read gallery v\(g.serial): \(g.maps.count) maps")
            onGallery?(g)
            if let r = g.ratings { onRatings?(r) }
        } catch {
            log("couldn't read the gallery: \(error)")
            problem = gallery == nil
                ? tr("Bikar couldn't reach the map gallery. Check your connection and try again.", comment: "Map gallery: shown when the gallery can't be read and there's no saved copy.")
                : tr("Showing the gallery as it was last time: bikar.app couldn't be reached.", comment: "Map gallery: shown over the saved copy when it can't be refreshed.")
        }
    }

    /// The maps to show, without the hidden ones, and with the ratings the phone knows (`rating`).
    public func browse(tag: MapGallery.Tag?, search: String, sort: MapGallery.Sort, hidden: Set<String>,
                rating: @escaping (String) -> GalleryRatings.Map?) -> [MapGallery.Entry] {
        gallery?.browse(tag: tag, search: search, sort: sort, hidden: hidden, rating: rating) ?? []
    }

    // MARK: Pictures

    /// A card's picture, if it's here (`loadPreview` fetches it).
    public func preview(for entry: MapGallery.Entry) -> Data? { entry.preview.flatMap { previews[$0.sha256] } }

    /// Fetches a card's picture once: from the cache on disk, or from its address (2 MB at most, a PNG, and the very
    /// picture the entry names, by its SHA-256).
    public func loadPreview(for entry: MapGallery.Entry) async {
        guard let p = entry.preview, previews[p.sha256] == nil, !previewJobs.contains(p.sha256) else { return }
        previewJobs.insert(p.sha256)
        defer { previewJobs.remove(p.sha256) }
        let file = previewFolder.appendingPathComponent("\(p.sha256).png")
        var data = try? Data(contentsOf: file)
        if data?.sha256().hex != p.sha256 {
            if let local = url, local.isFileURL {
                // A gallery read from a file (tests, trying one out): its pictures beside it, as `bikar gallery add` leaves them.
                let dir = local.deletingLastPathComponent()
                data = [dir.appendingPathComponent(p.url.lastPathComponent),
                        dir.deletingLastPathComponent().appendingPathComponent("gallery").appendingPathComponent(p.url.lastPathComponent)]
                    .lazy.compactMap { try? Data(contentsOf: $0) }.first
            } else {
                data = try? await Self.download(p.url, limit: Self.maxPreviewBytes)
            }
            guard let d = data, d.sha256().hex == p.sha256, PNGHeader.size(d) != nil else { return }
            try? FileManager.default.createDirectory(at: previewFolder, withIntermediateDirectories: true)
            try? d.write(to: file, options: .atomic)
        }
        previews[p.sha256] = data
    }

    // MARK: Getting a map

    /// Downloads a map from the first of its addresses that works, checks it's this entry's (and sound), and leaves it in
    /// `fetched` for the rider's yes.
    public func download(_ entry: MapGallery.Entry) {
        guard !downloading.contains(entry.id) else { return }
        downloading.insert(entry.id)
        failure = nil
        let fetcher = mapFetcher
        Task {
            defer { downloading.remove(entry.id) }
            var last: String?
            for url in entry.urls {
                do {
                    let f = try await RaceMapDownload.fetch(url, wants: { $0 == entry.id }, fetcher: fetcher)
                    fetched = Fetched(entry: entry, download: f)
                    log("downloaded \(entry.id.prefix(12)) from \(f.host)")
                    return
                } catch let f as RaceMapDownload.Failure {
                    last = f.message
                } catch {
                    last = error.localizedDescription
                }
                log("couldn't download \(entry.id.prefix(12)) from \(RaceMapDownload.host(url)): \(last ?? "")")
            }
            failure = last ?? tr("The map couldn't be downloaded.", comment: "Map gallery: a download failed with no reason given.")
        }
    }

    // MARK: The network

    /// A file from bikar.app (or a local file, for testing), never more than `limit` bytes.
    public nonisolated static func download(_ url: URL, limit: Int) async throws -> Data {
        if url.isFileURL { return try Data(contentsOf: url) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Bikar", forHTTPHeaderField: "User-Agent")
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request, limit: limit)
        } catch let e as URLError where e.code == .dataLengthExceedsMaximum {
            throw MapGallery.Failure("more than \(limit) bytes is too big")
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw MapGallery.Failure("HTTP \(http.statusCode)") }
        return data
    }

    private nonisolated static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.waitsForConnectivity = false
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        return URLSession(configuration: config)
    }()

    private func log(_ line: String) { print("[gallery] \(line)") }
}

// MARK: - Submitting

/// "Submit to gallery": a map's file and a note, to the gallery's review queue (`MapSubmission`).
public enum GallerySubmit {
    /// Posts it and reads the reply. In a debug build, `-bikar-test-submit <queued|already|busy|big>` answers without the
    /// network, for the UI tests.
    public static func send(file: Data, id: String, name: String, author: String, version: Int, note: String, to url: URL) async -> Result<MapSubmission.Receipt, MapSubmission.Failure> {
        let info = Bundle.main.infoDictionary ?? [:]
        let app = "\(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))"
        #if DEBUG
        if let answer = LaunchFlags.value("-bikar-test-submit") {
            try? await Task.sleep(for: .milliseconds(400))
            let (status, body) = switch answer {
            case "already": (200, #"{"status":"already","ticket":"20261114-120000-test"}"#)
            case "busy": (429, #"{"from":"helper","message":"Too many maps from here today."}"#)
            case "big": (413, #"{"from":"helper","message":"Too big."}"#)
            default: (200, #"{"status":"queued","ticket":"20261114-120000-test"}"#)
            }
            return MapSubmission.read(status: status, body: Data(body.utf8))
        }
        #endif
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bikar", forHTTPHeaderField: "User-Agent")
        let body = MapSubmission.body(file: file, id: id, name: name, author: author, version: version, note: note, app: app)
        do {
            let (data, response) = try await URLSession(configuration: .ephemeral).upload(for: request, from: body)
            return MapSubmission.read(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data)
        } catch {
            return .failure(MapSubmission.Failure(tr("Couldn't reach bikar.app: \(error.localizedDescription)", comment: "Submit to gallery: the upload failed. %@ is the system's reason."),
                                                  tryEmail: true))
        }
    }
}
