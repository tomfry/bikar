import Foundation
import Observation
import BikarCore

/// Maps offered by bikar.app's status file (`maps`): downloaded in the background, checked (the right map, sound,
/// signed by a maintainer: `MapDownload.check`), kept in Application Support/Maps, and added to the map library.
///
/// The app never needs them: the built-in maps are always there, and a map kept from before loads at launch from
/// disk, with no file and no network. Each launch checks the kept maps again, so a map whose maintainer's key a later
/// build no longer trusts stops loading. Downloads only happen on Wi-Fi or a wired network (not on mobile data or in
/// Low Data Mode); a map that couldn't be fetched is tried again at the next launch.
@MainActor @Observable
public final class MapDownloads {
    /// Maps in the library from here: map ID → its route names.
    public private(set) var installed: [String: [String]] = [:]
    /// What went wrong with an offer, by map ID (for the log and the tests).
    private(set) var failures: [String: String] = [:]

    let folder: URL
    @ObservationIgnored private let fetch: @Sendable (URL) async throws -> Data
    @ObservationIgnored private let trusted: [String]
    @ObservationIgnored private var busy: Set<String> = []
    @ObservationIgnored private(set) var loaded = false
    /// The maps the maintainers' signed hide list names: never fetched, never loaded, and taken off if they're here.
    @ObservationIgnored private var hidden: Set<String> = []
    /// Each map in the library's routes' ids, to take it out again.
    @ObservationIgnored private var routes: [String: [String]] = [:]

    init(folder: URL? = nil, trusting keys: [String] = ModerationBook.maintainerKeys,
         fetch: (@Sendable (URL) async throws -> Data)? = nil) {
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Maps", isDirectory: true)
        trusted = keys
        self.fetch = fetch ?? { try await MapDownloads.download($0) }
    }

    /// Loads the maps kept from before, off the main thread, and adds them to the library.
    func loadInstalled() async {
        guard !loaded else { return }
        loaded = true
        let folder = folder, keys = trusted
        for id in hidden { deleteFiles(id) }
        let found = await Task.detached(priority: .utility) { () -> [(MapOffer, MapDownload.Checked?, String?)] in
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
            return names.filter { $0.hasSuffix(".offer.json") }.sorted().compactMap { name in
                guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)),
                      let kept = try? JSONDecoder().decode(Kept.self, from: data), let offer = kept.offer else { return nil }
                let pkg = folder.appendingPathComponent("\(offer.id).\(MapPackage.fileExtension)")
                do {
                    return (offer, try MapDownload.check(try Data(contentsOf: pkg), offer: offer, trusting: keys), nil)
                } catch {
                    return (offer, nil, "\(error)")
                }
            }
        }.value
        for (offer, checked, why) in found {
            // (A list taken while they were being read names it: it goes.)
            if hidden.contains(offer.id) { deleteFiles(offer.id); continue }
            if let checked { register(checked, id: offer.id) } else { failures[offer.id] = why; log("kept map \(offer.id.prefix(12)) no longer loads: \(why ?? "")") }
        }
    }

    /// The status file's offers: anything not kept yet is downloaded; a kept map whose network numbers changed is
    /// added again with the new ones. Maps no longer offered stay (riders may have rides and records on them).
    func offer(_ offers: [MapOffer]) {
        Task {
            await loadInstalled()
            for offer in offers where !busy.contains(offer.id) {
                busy.insert(offer.id)
                defer { busy.remove(offer.id) }
                await take(offer)
            }
        }
    }

    /// The hide list as it is now (at launch, before the kept maps load, and each time a newer one is taken). A map it names
    /// goes from the library and from this device. Returns the routes that went.
    @discardableResult
    func adoptHidden(_ ids: Set<String>) -> [String] {
        hidden = ids
        var gone: [String] = []
        for id in ids {
            if let ids = routes.removeValue(forKey: id) {
                MapLibrary.removeCustom(ids: ids)
                gone += ids
                log("map \(id.prefix(12)) taken off: it's on the hide list")
            }
            installed[id] = nil
            deleteFiles(id)
        }
        return gone
    }

    /// Deletes a map's package, its offer and its data (in a folder named by the ID's first 12 digits, `MapDownload.check`).
    /// Only ever for a map's own ID, which is all hex digits.
    private func deleteFiles(_ id: String) {
        guard id.count == 64, id.allSatisfy(\.isHexDigit) else { return }
        for name in ["\(id).\(MapPackage.fileExtension)", "\(id).offer.json", String(id.prefix(12))] {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    private func take(_ offer: MapOffer) async {
        guard !hidden.contains(offer.id) else {
            failures[offer.id] = "it's on the hide list"
            return
        }
        let pkgURL = folder.appendingPathComponent("\(offer.id).\(MapPackage.fileExtension)")
        let offerURL = folder.appendingPathComponent("\(offer.id).offer.json")
        let keptOffer = (try? Data(contentsOf: offerURL)).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) }?.offer
        if installed[offer.id] != nil, keptOffer == offer { return }
        let haveFile = FileManager.default.fileExists(atPath: pkgURL.path)
        // A build that trusts no maintainer key can't take any map (none would pass the check): nothing is fetched.
        guard haveFile || !trusted.isEmpty else {
            failures[offer.id] = "this build trusts no maintainer key, so no map is fetched"
            return
        }
        do {
            let data = haveFile ? try Data(contentsOf: pkgURL) : try await fetch(offer.url)
            let keys = trusted
            let checked = try await Task.detached(priority: .utility) { try MapDownload.check(data, offer: offer, trusting: keys) }.value
            // A list taken while it was coming names it.
            guard !hidden.contains(offer.id) else { throw MapDownload.Failure("it's on the hide list") }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if !haveFile { try data.write(to: pkgURL, options: .atomic) }
            try writeLumps(checked)
            try JSONEncoder().encode(Kept(offer: offer)).write(to: offerURL, options: .atomic)
            register(checked, id: offer.id)
            failures[offer.id] = nil
            log("map \(offer.id.prefix(12)) \(haveFile ? "updated" : "downloaded"): \(checked.designs.map(\.name).joined(separator: ", "))")
        } catch {
            failures[offer.id] = "\(error)"
            log("map \(offer.id.prefix(12)) from \(offer.url.absoluteString): \(error)")
        }
    }

    /// The lumps as files, where the routes' `dataFile`s point (`MapLibrary.dataURL`).
    private func writeLumps(_ c: MapDownload.Checked) throws {
        guard !c.package.lumps.isEmpty else { return }
        let dir = folder.appendingPathComponent(c.dataKey, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, data) in c.package.lumps where !name.contains("/") && !name.hasPrefix(".") {
            let url = dir.appendingPathComponent(name)
            if (try? Data(contentsOf: url)) != data { try data.write(to: url, options: .atomic) }
        }
    }

    private func register(_ c: MapDownload.Checked, id: String) {
        MapLibrary.addDownloaded(c.designs, dataKey: c.dataKey, dataFolder: folder.appendingPathComponent(c.dataKey, isDirectory: true))
        installed[id] = c.designs.map(\.name)
        routes[id] = c.designs.map(\.id)
    }

    /// What's kept beside each package: the offer it came with (its network numbers).
    private struct Kept: Codable {
        var id: String
        var url: String
        var indexes: [String: Int]
        init(offer: MapOffer) { id = offer.id; url = offer.url.absoluteString; indexes = offer.indexes }
        var offer: MapOffer? { URL(string: url).map { MapOffer(id: id, url: $0, indexes: indexes) } }
    }

    // MARK: Fetching

    /// A map from bikar.app (or wherever the file says, over https): no cookies, nothing cached, nothing about you,
    /// and never over mobile data or in Low Data Mode.
    nonisolated static func download(_ url: URL) async throws -> Data {
        guard url.scheme?.lowercased() == "https" else { throw MapDownload.Failure("not an https link") }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("Bikar", forHTTPHeaderField: "User-Agent")
        // Read as it streams and given up on past the cap, rather than the whole body first.
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request, limit: MapDownload.maxBytes)
        } catch let e as URLError where e.code == .dataLengthExceedsMaximum {
            throw MapDownload.Failure("over \(MapDownload.maxBytes) bytes is too big for a map")
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw MapDownload.Failure("HTTP \(http.statusCode)") }
        return data
    }

    private nonisolated static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 300
        config.waitsForConnectivity = false
        config.allowsExpensiveNetworkAccess = false
        config.allowsConstrainedNetworkAccess = false
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        return URLSession(configuration: config)
    }()

    private func log(_ line: String) { print("[maps] \(line)") }
}
