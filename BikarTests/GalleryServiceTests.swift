import CryptoKit
import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The Map gallery on the app's side (docs/map-gallery.md): reading bikar.app's signed index and keeping the last good
/// copy, never going back to an older one, handing the ratings on, the cards' pictures, and downloading a map through
/// the checked path, from the first address that works. The network is the test's own; every key is a throwaway.
@MainActor
@Suite(.serialized)
struct GalleryServiceTests {
    private let signer = Identity(privateKey: Curve25519.Signing.PrivateKey(), nonce: 0)
    private let address = URL(string: "https://www.bikar.app/hubfs/bikar/app/gallery.json")!

    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("gallery-\(UUID().uuidString)", isDirectory: true)
    }

    private var example: URL? { Bundle.main.urls(forResourcesWithExtension: MapWad.fileExtension, subdirectory: nil)?.first }

    /// The example map as a gallery entry (listed as checked: the maintainer signed it), at these addresses.
    private func entry(urls: [URL], preview: Data? = nil) throws -> MapGallery.Entry {
        let exampleFile = try #require(example)
        let report = MapValidation.check(wadData: try Data(contentsOf: exampleFile))
        let p = preview.map { MapGallery.Entry.Preview(url: URL(string: "https://www.bikar.app/hubfs/bikar/gallery/p.png")!, sha256: $0.sha256().hex) }
        return try MapGallery.Entry.make(report: report, bytes: 1000, urls: urls, preview: p, maintainerKeys: ModerationBook.maintainerKeys, curators: [])
    }

    private func gallery(_ entries: [MapGallery.Entry], serial: Int = 0, ratings: GalleryRatings? = nil, by key: Identity? = nil) -> Data {
        var doc = MapGallery.emptyDocument()
        doc["maps"] = .array(entries.map(\.json))
        doc["serial"] = .number(Double(serial))
        var signed = MapGallery.published(doc, by: key ?? signer)
        if let ratings { signed["ratings"] = ratings.signed(by: key ?? signer).json }
        return JSONValue.object(signed).prettyData
    }

    private func service(_ dir: URL, _ answer: @escaping @Sendable (URL) throws -> Data, maps: RaceMapDownload.Fetcher? = nil) -> GalleryService {
        GalleryService(url: address, keys: [signer.publicKey.hex], folder: dir, fetch: { try answer($0) },
                       mapFetcher: maps ?? { _ in RaceMapDownload.Response(status: 404, declaredLength: nil, next: { nil }) })
    }

    @Test func readsTheSignedGalleryAndKeepsACopyForOffline() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let e = try entry(urls: [URL(string: "https://www.bikar.app/hubfs/bikar/downloads/inferno-run-4.bikarwad")!])
        let file = gallery([e])
        let asked = LockedBox<[URL]>([])
        let s = service(dir) { url in asked.withLock { $0.append(url) }; return file }
        await s.refresh()
        #expect(s.gallery?.maps.map(\.id) == [e.id])
        #expect(s.source == .network)
        #expect(s.problem == nil)
        // Past the CDN's copy, as the status file is read.
        #expect(asked.withLock { $0.first?.query?.hasPrefix("t=") } == true)

        // Offline next time: the copy saved last time shows at once.
        let offline = service(dir) { _ in throw URLError(.notConnectedToInternet) }
        offline.open()
        #expect(offline.gallery?.maps.map(\.id) == [e.id])
        #expect(offline.source == .saved)
        await offline.refresh()
        #expect(offline.gallery?.maps.count == 1, "a failed read keeps what it has")
        #expect(offline.problem != nil)
    }

    @Test func aBadSignatureOrAnOlderSerialIsIgnored() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let e = try entry(urls: [URL(string: "https://maps.example.org/a.bikarwad")!])
        let stranger = Identity(privateKey: Curve25519.Signing.PrivateKey(), nonce: 0)
        let unsigned = gallery([e], by: stranger)
        let untrusted = service(dir) { _ in unsigned }
        await untrusted.refresh()
        #expect(untrusted.gallery == nil)
        #expect(untrusted.problem != nil)

        let newer = gallery([e], serial: 5), older = gallery([], serial: 2)
        let files = LockedBox([newer, older])
        let s = service(dir) { _ in files.withLock { $0.removeFirst() } }
        await s.refresh()
        #expect(s.gallery?.serial == 6)
        await s.refresh()
        #expect(s.gallery?.serial == 6, "an older index someone put back doesn't replace the newer one")
        #expect(s.gallery?.maps.count == 1)
    }

    @Test func handsTheRatingsOnOnceTheyCheckOut() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let e = try entry(urls: [URL(string: "https://maps.example.org/a.bikarwad")!])
        let r = GalleryRatings(issued: 1_794_600_000, maps: [e.id: .init(mean: 4.3, score: 4, count: 21, weight: 15, stars: [0, 1, 2, 8, 10], rides: 99)])
        let file = gallery([e], ratings: r)
        let s = service(dir) { _ in file }
        var handed: [GalleryRatings] = []
        s.onRatings = { handed.append($0) }
        await s.refresh()
        #expect(handed.count == 1)
        #expect(handed.first?.maps[e.id]?.mean == 4.3)
    }

    @Test func downloadsFromTheFirstAddressThatWorksAndOnlyThisMap() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let exampleFile = try #require(example)
        let map = try Data(contentsOf: exampleFile)
        let dead = URL(string: "https://dead.example.org/a.bikarwad")!, good = URL(string: "https://www.bikar.app/hubfs/bikar/downloads/a.bikarwad")!
        let e = try entry(urls: [dead, good])
        let fetcher: RaceMapDownload.Fetcher = { url in
            guard url == good else { return RaceMapDownload.Response(status: 404, declaredLength: nil, next: { nil }) }
            let box = LockedBox<Data?>(map)
            return RaceMapDownload.Response(status: 200, declaredLength: Int64(map.count), next: { box.withLock { d in defer { d = nil }; return d } })
        }
        let file = gallery([e])
        let s = service(dir, { _ in file }, maps: fetcher)
        s.download(e)
        try await waitUntil { s.fetched != nil || s.failure != nil }
        #expect(s.fetched?.download.id == e.id)
        #expect(s.fetched?.download.url == good)
        #expect(s.fetched?.download.report.checkedByBikar == true)

        // An entry naming another ID than the file's: refused, whatever the host.
        var wrong = e
        wrong.id = String(repeating: "ab", count: 32)
        wrong.urls = [good]
        s.fetched = nil
        s.download(wrong)
        try await waitUntil { s.fetched != nil || s.failure != nil }
        #expect(s.fetched == nil)
        #expect(s.failure?.contains("different map") == true)
    }

    @Test func aCardsPictureMustBeTheOneTheEntryNames() async throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let exampleFile = try #require(example)
        let png = try #require(try MapWad.decode(Data(contentsOf: exampleFile)).files["preview.png"])
        // A gallery read from a file finds its pictures beside it.
        let local = dir.appendingPathComponent("site", isDirectory: true)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        try png.write(to: local.appendingPathComponent("p.png"))
        let e = try entry(urls: [URL(string: "https://maps.example.org/a.bikarwad")!], preview: png)
        let galleryFile = local.appendingPathComponent("gallery.json")
        try gallery([e]).write(to: galleryFile)
        let s = GalleryService(url: galleryFile, keys: [signer.publicKey.hex], folder: dir.appendingPathComponent("cache"))
        await s.refresh()
        let listed = try #require(s.gallery?.maps.first)
        #expect(s.preview(for: listed) == nil)
        await s.loadPreview(for: listed)
        #expect(s.preview(for: listed) == png)

        // Another picture at the address: not shown.
        try Data(png.reversed()).write(to: local.appendingPathComponent("p.png"))
        let other = GalleryService(url: galleryFile, keys: [signer.publicKey.hex], folder: dir.appendingPathComponent("cache2"))
        await other.refresh()
        await other.loadPreview(for: listed)
        #expect(other.preview(for: listed) == nil)
    }

    private func waitUntil(_ done: @escaping () -> Bool) async throws {
        for _ in 0..<200 where !done() { try await Task.sleep(for: .milliseconds(25)) }
        #expect(done())
    }
}
