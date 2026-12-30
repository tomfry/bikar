import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Fetching a private race's map from the address its link gives (`RaceLink`, `?get=`), once the rider has said yes:
/// https only, never more than a `.bikarwad` may be (counted as it arrives, so a bigger file stops there, not after),
/// within a time limit, and then checked all the way through and refused unless it's the race's map.
///
/// The network is a `Fetcher`: the app's reads the body from URLSession a piece at a time; tests hand in their own.
public enum RaceMapDownload {
    /// A response, its body read a piece at a time.
    public struct Response: Sendable {
        public var status: Int
        /// What the server says the body's length is, if it says.
        public var declaredLength: Int64?
        /// The body's next piece, nil at its end. Pieces are fetched only as they're read, so a download that stops
        /// being read stops.
        public var next: @Sendable () async throws -> Data?
        /// Gives up on the rest of the body.
        public var cancel: @Sendable () -> Void

        public init(status: Int, declaredLength: Int64?, next: @escaping @Sendable () async throws -> Data?,
                    cancel: @escaping @Sendable () -> Void = {}) {
            self.status = status
            self.declaredLength = declaredLength
            self.next = next
            self.cancel = cancel
        }
    }

    public typealias Fetcher = @Sendable (URL) async throws -> Response

    public struct Failure: Error, Equatable, CustomStringConvertible, Sendable {
        public let message: String
        public init(_ m: String) { message = m }
        public var description: String { message }
    }

    /// A map downloaded and checked: ready for the rider's yes, and then to install (`CustomMaps.install`).
    public struct Fetched: Sendable {
        public var report: MapReport
        public var bytes: Int
        public var host: String
        public var url: URL
        /// The map's ID (64 hex digits).
        public var id: String { report.contentHash?.hex ?? "" }
    }

    /// The most a download may be: as big as a `.bikarwad` may be.
    public static var maxBytes: Int { MapZip.Limits.standard.fileBytes }
    /// How long a download may take, start to finish.
    public static let timeLimit: Duration = .seconds(120)

    /// The host to show the rider before they say yes ("maps.example.org").
    public static func host(_ url: URL) -> String { url.host?.lowercased() ?? url.absoluteString }

    /// Downloads, checks and returns the race's map. `wants` says whether a map ID is the race's (`RaceInvite.wants`).
    public static func fetch(_ url: URL, wants: @Sendable (String) -> Bool, limit: Int = maxBytes, timeLimit: Duration = timeLimit,
                             fetcher: @escaping Fetcher) async throws -> Fetched {
        guard url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty else {
            throw Failure(tr("The map's address isn't an https link, so Bikar won't download it.", comment: "A race's map download: the error. Keep https as it is."))
        }
        let data = try await withThrowingTaskGroup(of: Data?.self) { group in
            group.addTask { try await read(url, limit: limit, fetcher: fetcher) }
            group.addTask {
                try await Task.sleep(for: timeLimit)
                return nil
            }
            defer { group.cancelAll() }
            guard let first = try await group.next(), let data = first else {
                throw Failure(tr("The download took too long (over \(Int(timeLimit.components.seconds)) seconds), so Bikar stopped it.",
                                   comment: "A race's map download: the error. %lld is the time limit in seconds."))
            }
            return data
        }
        // Read and checked like any map file the rider opens (MapValidation), then compared with the race's.
        let report = await Task.detached(priority: .userInitiated) { MapValidation.check(wadData: data, stop: .within()) }.value
        guard let id = report.contentHash?.hex else {
            let why = report.errors.first.map { $0.path.isEmpty ? $0.message : "\($0.path): \($0.message)" }
                ?? tr("it can't be read", comment: "A race's map download: why it isn't a map (after a colon). Lower case.")
            throw Failure(tr("The download isn't a map Bikar can open: \(why)",
                             comment: "A race's map download: the error. %@ is the technical reason, in English (it describes the map file's format)."))
        }
        guard wants(id) else {
            throw Failure(tr("The download is a different map (\(String(id.prefix(12)))…) from the one this race is on, so it wasn't added. Ask whoever made the race for the right file.",
                             comment: "A race's map download: the error. %@ is the start of the map's ID (hex digits)."))
        }
        guard report.ok else {
            let first = report.errors.prefix(3).map { $0.path.isEmpty ? $0.message : "\($0.path): \($0.message)" }
            throw Failure(tr("The race's map doesn't check out: \(first.joined(separator: " · "))",
                             comment: "A race's map download: the error. %@ is the technical problems, in English (they describe the map file's format)."))
        }
        return Fetched(report: report, bytes: data.count, host: Self.host(url), url: url)
    }

    /// The body, never more than `limit` bytes: a declared length over it is refused before anything's read, and the
    /// count is kept as pieces arrive, so a body that runs on is stopped as soon as it passes the limit.
    private static func read(_ url: URL, limit: Int, fetcher: Fetcher) async throws -> Data {
        let response = try await fetcher(url)
        guard response.status == 200 else {
            response.cancel()
            throw Failure(tr("The map's address answered \(response.status), not the file. Check the link with whoever made the race.",
                             comment: "A race's map download: the error. %lld is the web server's status code (404)."))
        }
        let tooBig = Failure(tr("The download is over \(limit / (1 << 20)) MB, more than a map can be, so Bikar stopped it.",
                                comment: "A race's map download: the error. %lld is the size limit in megabytes."))
        if let declared = response.declaredLength, declared > Int64(limit) {
            response.cancel()
            throw tooBig
        }
        // Stopped by the time limit, the fetch gives up its body too.
        return try await withTaskCancellationHandler {
            var data = Data()
            do {
                while let piece = try await response.next() {
                    try Task.checkCancellation()
                    guard data.count + piece.count <= limit else { throw tooBig }
                    data.append(piece)
                }
                // A body cut short by the time limit isn't a whole map.
                try Task.checkCancellation()
            } catch {
                response.cancel()
                throw error
            }
            return data
        } onCancel: {
            response.cancel()
        }
    }
}
