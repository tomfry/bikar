import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// bikar.app's map gallery as an archive server reads it for the ledger: whose tally records to believe (its
/// `tallies`, signed by the maintainer), and whose map is whose (a map's author's own rating doesn't count).
public enum GalleryFeed {
    private static let session = URLSession(configuration: .ephemeral)

    /// The live gallery, read and checked against the maintainers' keys; nil if it can't be had or doesn't check out.
    public static func fetch(_ url: URL = MapGallery.liveURL) async -> MapGallery? {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        guard let (data, response) = try? await session.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200,
              data.count <= MapGallery.maxBytes else { return nil }
        return try? MapGallery.read(data, trusting: ModerationBook.maintainerKeys)
    }

    /// Each listed map's author key, by the map's ID.
    public static func authors(_ g: MapGallery?) -> [String: String] {
        var out: [String: String] = [:]
        for e in g?.maps ?? [] { if let k = e.author.key { out[e.id] = k } }
        return out
    }

    /// Each listed map's name, by its ID.
    public static func names(_ g: MapGallery?) -> [String: String] {
        Dictionary((g?.maps ?? []).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
    }
}
