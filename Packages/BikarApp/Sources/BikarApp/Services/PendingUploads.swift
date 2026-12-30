import Foundation
import BikarCore

/// Uploads that may not have got there: a ride whose upload was under way when the app closed, or that found no signal.
/// Kept on this device (which ride, which service, when it was last tried) and tried again when Bikar opens or comes
/// back to the front (`AppModel.retryUploads`), further apart each time, for a week at most.
///
/// Never one that could put the ride up twice: Strava and TrainingPeaks say when they have a ride already, so an upload
/// whose answer was lost is safe to send again there. How intervals.icu treats a second copy isn't known, so its
/// uploads are only kept when the request never left the device.
@MainActor
final class PendingUploads {
    enum Service: String, Codable, Sendable { case strava, intervals, trainingPeaks }

    struct Entry: Codable, Equatable, Sendable {
        var ride: UUID
        var service: Service
        /// How many times it's been tried, and when it first and last was (seconds since 1970).
        var tries: Int
        var first: Double
        var last: Double
    }

    static let shared = PendingUploads()
    nonisolated static let key = "bikar.uploads.pending"
    /// After this many tries, or this long, the rider is left to upload it from the ride's results.
    nonisolated static let mostTries = 8
    nonisolated static let longest: Double = 7 * 86_400

    private let defaults: UserDefaults
    private let now: () -> Double

    init(defaults: UserDefaults = .standard, now: @escaping () -> Double = { Date().timeIntervalSince1970 }) {
        self.defaults = defaults
        self.now = now
    }

    private(set) var entries: [Entry] {
        get { defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? [] }
        set {
            if newValue.isEmpty { defaults.removeObject(forKey: Self.key) } else { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.key) }
        }
    }

    /// An upload was tried (or is about to be): it's kept until it's `done`.
    func tried(_ ride: UUID, _ service: Service) {
        var list = entries
        if let i = list.firstIndex(where: { $0.ride == ride && $0.service == service }) {
            list[i].tries += 1
            list[i].last = now()
        } else {
            list.append(Entry(ride: ride, service: service, tries: 1, first: now(), last: now()))
        }
        entries = list
    }

    /// It's there, or it was refused: nothing more to try.
    func done(_ ride: UUID, _ service: Service) { entries.removeAll { $0.ride == ride && $0.service == service } }

    /// The rider disconnected the service: none of its uploads are tried again.
    func forget(_ service: Service) { entries.removeAll { $0.service == service } }

    /// How long to wait after so many tries: two minutes, then twice as long each time, six hours at most.
    nonisolated static func wait(after tries: Int) -> Double { min(120 * pow(2, Double(max(tries, 1) - 1)), 6 * 3600) }

    /// What to try again now; those tried too often, or for too long, are dropped.
    func due() -> [Entry] {
        let t = now()
        entries.removeAll { $0.tries >= Self.mostTries || t - $0.first > Self.longest }
        // (A clock set back doesn't hold one up for ever.)
        return entries.filter { t - $0.last >= Self.wait(after: $0.tries) || t < $0.last }
    }

    /// Runs an upload the service recognises a second time (Strava, TrainingPeaks): kept from before it starts, in case
    /// the app closes on the way, until it's there or it's refused. `again` says which failures are worth another try.
    func run<T: Sendable>(_ ride: UUID, _ service: Service, again: (Error) -> Bool, _ upload: () async throws -> T) async throws -> T {
        tried(ride, service)
        do {
            let result = try await BackgroundTime.hold("Uploading a ride", upload)
            done(ride, service)
            return result
        } catch {
            if !again(error) { done(ride, service) }
            throw error
        }
    }

    /// The request never left the device: there was no connection to send it on.
    nonisolated static func neverSent(_ error: Error) -> Bool {
        guard let e = error as? URLError else { return false }
        return [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .dataNotAllowed,
                .internationalRoamingOff, .callIsActive].contains(e.code)
    }

    /// A server that's busy or in trouble, rather than one that has said no.
    nonisolated static func busy(_ status: Int) -> Bool { status == 429 || (500...599).contains(status) }
}

/// Asks iOS for a little longer while something finishes (an upload), if the rider locks the phone or switches app.
enum BackgroundTime {
    static func hold<T: Sendable>(_ reason: String, isolation: isolated (any Actor)? = #isolation,
                                  _ work: () async throws -> T) async rethrows -> T {
        #if os(iOS)
        // The time lasts as long as this block does, so it waits for the work, or for iOS to say time's up.
        let finished = DispatchSemaphore(value: 0)
        ProcessInfo.processInfo.performExpiringActivity(withReason: reason) { @Sendable expired in
            if expired { finished.signal() } else { finished.wait() }
        }
        defer { finished.signal() }
        #endif
        return try await work()
    }
}

extension AppModel {
    /// Tries again the uploads that may not have got there (`PendingUploads`): when Bikar opens, and when it comes back
    /// to the front.
    public func retryUploads() {
        let pending = PendingUploads.shared
        for e in pending.due() {
            // Not here (yet), or its data is still on its way from iCloud: next time.
            guard let record = history.rides.first(where: { $0.id == e.ride }), history.hasSamples(e.ride) else { continue }
            switch e.service {
            // Already there, from this device or another: nothing to do.
            case .strava where stravaActivity(for: e.ride) != nil, .intervals where intervalsActivity(for: e.ride) != nil,
                 .trainingPeaks where isOnTrainingPeaks(e.ride):
                pending.done(e.ride, e.service)
            case .strava: uploadToStrava(record)
            case .intervals: uploadToIntervals(record)
            case .trainingPeaks: uploadToTrainingPeaks(record)
            }
        }
    }
}
