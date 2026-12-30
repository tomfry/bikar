import Foundation
import BikarCore

/// The network for `RaceMapDownload`: a race's map from the address its maker gave, read a piece at a time so the
/// download stops as soon as it's over the limit or the time's up (the checks are `RaceMapDownload`'s). Nothing about
/// the rider goes with it: no cookies, nothing cached, a plain user agent.
public enum RaceMapFetcher {
    public static func make() -> RaceMapDownload.Fetcher {
        #if DEBUG
        // Tests only (`-bikar-test-map-download <file>`): every race map comes from this file instead of the network, so
        // a UI test can join a race on a map it hasn't got without going online. A name is one of the app's own files
        // (`inferno-run.bikarwad`); release builds don't have this.
        if let name = LaunchFlags.value("-bikar-test-map-download") {
            let file = name.hasPrefix("/") ? URL(fileURLWithPath: name)
                : Bundle.main.url(forResource: (name as NSString).deletingPathExtension, withExtension: (name as NSString).pathExtension)
            return { _ in try local(file) }
        }
        #endif
        return { url in try await fetch(url) }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 180
        config.waitsForConnectivity = false
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        return URLSession(configuration: config)
    }()

    /// The body as it streams, 64 KB at a time.
    private static func fetch(_ url: URL) async throws -> RaceMapDownload.Response {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("Bikar", forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        let declared = response.expectedContentLength >= 0 ? response.expectedContentLength : nil
        let reader = Reader(bytes)
        return RaceMapDownload.Response(status: status, declaredLength: declared, next: { try await reader.next() },
                                        cancel: { bytes.task.cancel() })
    }

    /// Reads the bytes in pieces, one reader at a time.
    private actor Reader {
        private var iterator: URLSession.AsyncBytes.AsyncIterator
        private var done = false
        init(_ bytes: URLSession.AsyncBytes) { iterator = bytes.makeAsyncIterator() }

        func next() async throws -> Data? {
            guard !done else { return nil }
            // Read through a copy, put back after: the bytes are read one piece at a time, never two at once.
            var bytes = iterator
            defer { iterator = bytes }
            var piece = Data()
            piece.reserveCapacity(64 * 1024)
            while piece.count < 64 * 1024 {
                guard let b = try await bytes.next() else {
                    done = true
                    break
                }
                piece.append(b)
            }
            return piece.isEmpty ? nil : piece
        }
    }

    #if DEBUG
    private static func local(_ file: URL?) throws -> RaceMapDownload.Response {
        // A map's folder (Content/community/maps/<name>, for the gallery's UI tests) is served zipped, as `bikar map pack` would.
        let folder = file.flatMap { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true ? try? MapWad.read(folder: $0).zipped() : nil }
        guard let file, let data = folder ?? (try? Data(contentsOf: file)) else {
            return RaceMapDownload.Response(status: 404, declaredLength: nil, next: { nil })
        }
        let pieces = stride(from: 0, to: data.count, by: 64 * 1024).map { data.subdata(in: $0..<min($0 + 64 * 1024, data.count)) }
        let box = LockedBox(pieces[...])
        return RaceMapDownload.Response(status: 200, declaredLength: Int64(data.count), next: {
            box.withLock { $0.popFirst() }
        })
    }
    #endif
}
