import Foundation
import BikarCore

/// The workout bikar.app's status file features (`featuredWorkout`): offered on the workouts page, downloaded only when
/// you ask for it, read like any workout file (docs/workout-format.md), and kept in your workouts folder.
extension WorkoutStore {
    /// Whether the featured workout is already one of yours.
    public func has(_ featured: AppStatus.FeaturedWorkout) -> Workout? { files.first { $0.id == featured.id } }

    /// Downloads the featured workout and keeps it in the workouts folder. The file must be the workout it says it is.
    @discardableResult
    public func add(_ featured: AppStatus.FeaturedWorkout,
             fetch: @Sendable (URL) async throws -> Data = { try await WorkoutStore.download($0) }) async throws -> Workout {
        let data = try await fetch(featured.url)
        let read = try WorkoutFile.decode(data, origin: .imported).workout
        guard read.id == featured.id else {
            throw WorkoutFile.Problem(tr("The download is the workout \"\(read.id)\", not \"\(featured.id)\".", comment: "The featured workout's download: %1$@ and %2$@ are workouts' ids."))
        }
        return try addFile(data)
    }

    /// A workout file from bikar.app (or wherever the file says, over https): small, no cookies, nothing about you.
    public nonisolated static func download(_ url: URL) async throws -> Data {
        guard url.scheme?.lowercased() == "https" else { throw WorkoutFile.Problem(tr("The workout's link isn't https.")) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Bikar", forHTTPHeaderField: "User-Agent")
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession(configuration: config).data(for: request, limit: 256 * 1024)
        } catch let e as URLError where e.code == .dataLengthExceedsMaximum {
            throw WorkoutFile.Problem(tr("The download is too big to be a workout."))
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw WorkoutFile.Problem(tr("bikar.app answered \(http.statusCode); try again later.", comment: "The featured workout's download: %lld is the HTTP status."))
        }
        return data
    }
}

extension URLSession {
    /// The body of a request, read as it streams and given up on as soon as it passes `limit` bytes (a declared length
    /// over it is refused before any is read), so a link to something huge can't fill the phone's memory first.
    /// Throws `URLError(.dataLengthExceedsMaximum)` past the limit.
    func data(for request: URLRequest, limit: Int) async throws -> (Data, URLResponse) {
        let (bytes, response) = try await self.bytes(for: request)
        let declared = response.expectedContentLength
        guard declared <= Int64(limit) else {
            bytes.task.cancel()
            throw URLError(.dataLengthExceedsMaximum)
        }
        var data = Data()
        if declared > 0 { data.reserveCapacity(Int(declared)) }
        var chunk = [UInt8]()
        chunk.reserveCapacity(64 * 1024)
        for try await b in bytes {
            chunk.append(b)
            if chunk.count == 64 * 1024 {
                data.append(contentsOf: chunk)
                chunk.removeAll(keepingCapacity: true)
                if data.count > limit {
                    bytes.task.cancel()
                    throw URLError(.dataLengthExceedsMaximum)
                }
            }
        }
        data.append(contentsOf: chunk)
        guard data.count <= limit else { throw URLError(.dataLengthExceedsMaximum) }
        return (data, response)
    }
}
