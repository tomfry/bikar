import Foundation

/// A ride in progress, saved every so often (`interval`) so a crash, the app being closed or a flat battery doesn't
/// lose it. It holds what "End and save" would have saved at that moment: the record, what it's scored on,
/// and the per-second samples (for the chart, Strava and the .tcx file).
public struct RideCheckpoint: Codable, Sendable, Identifiable {
    var savedAt: Date
    var facts: ProgressStore.RideFacts
    var samples: [RideSample]

    public var id: UUID { facts.record.id }
    public var record: RideRecord { facts.record }

    /// The facts to score it on, with the record marked as recovered.
    var recoveredFacts: ProgressStore.RideFacts {
        var f = facts
        f.record.recovered = true
        return f
    }

    /// How long to leave between checkpoints this far into a ride. Each one writes the whole ride again, so a long ride's
    /// come less often: every 30 seconds for the first hour, up to every two minutes from the fourth.
    public static func interval(elapsed: Double) -> Duration { .seconds(min(max(elapsed / 120, 30), 120)) }

    /// The samples to a centimetre and a hundredth of a metre a second, as the exported files have them at best: full
    /// precision makes the file half as long again.
    private static func rounded(_ samples: [RideSample]) -> [RideSample] {
        func to(_ places: Double, _ x: Double) -> Double { (x * places).rounded() / places }
        return samples.map { s in
            var s = s
            s.t = to(1000, s.t)
            (s.v, s.d, s.e) = (to(100, s.v), to(100, s.d), to(100, s.e))
            (s.lat, s.lon) = (s.lat.map { to(1e7, $0) }, s.lon.map { to(1e7, $0) })
            return s
        }
    }

    /// Atomic: a crash mid-write leaves the previous checkpoint in place.
    @discardableResult
    static func write(_ cp: RideCheckpoint, to url: URL) -> Bool {
        var cp = cp
        cp.samples = rounded(cp.samples)
        guard let data = try? JSONEncoder().encode(cp) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    static func read(from url: URL) -> RideCheckpoint? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(RideCheckpoint.self, from: $0) }
    }
}

/// The checkpoint files. The ride in progress writes `current-ride.json`; at launch, one left behind
/// (its ride never ended) moves to "Interrupted rides", where it waits for you to save or discard it.
/// A new ride can then checkpoint without overwriting it.
///
/// Every write, move and delete runs in order on one serial queue, off the main thread (an hour's
/// samples are a few hundred KB of JSON), so a checkpoint written just before a ride ends can never
/// land after the ride's own "delete the checkpoint" and bring it back.
public final class RideCheckpoints: Sendable {
    let current: URL
    let folder: URL
    private let queue = DispatchQueue(label: "bikar.checkpoints", qos: .utility)

    init(base: URL? = nil) {
        let base = base ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        current = base.appendingPathComponent("current-ride.json")
        folder = base.appendingPathComponent("Interrupted rides", isDirectory: true)
    }

    /// Saves the ride in progress (in the background).
    func save(_ cp: RideCheckpoint) {
        let url = current
        queue.async { RideCheckpoint.write(cp, to: url) }
    }

    /// The ride ended but couldn't be saved to history: its checkpoint becomes an interrupted ride instead of
    /// going, so it can be saved from the home screen later.
    func setAside() {
        let (current, folder) = (current, folder)
        queue.async {
            let fm = FileManager.default
            guard let cp = RideCheckpoint.read(from: current) else { return }
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let dst = folder.appendingPathComponent("\(cp.id.uuidString).json")
            try? fm.removeItem(at: dst)
            try? fm.moveItem(at: current, to: dst)
        }
    }

    /// The ride ended normally, saved or discarded: its checkpoint goes.
    func clear() {
        let url = current
        queue.async { try? FileManager.default.removeItem(at: url) }
    }

    /// Rides that never ended, newest first, passed to `done` on the checkpoint queue. Call once at
    /// launch, before any new ride starts: a `current-ride.json` left behind is moved aside first.
    func interrupted(_ done: @escaping @Sendable ([RideCheckpoint]) -> Void) {
        let (current, folder) = (current, folder)
        queue.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            if fm.fileExists(atPath: current.path) {
                if let cp = RideCheckpoint.read(from: current) {
                    let dst = folder.appendingPathComponent("\(cp.id.uuidString).json")
                    try? fm.removeItem(at: dst)
                    try? fm.moveItem(at: current, to: dst)
                } else {
                    // Unreadable (an update changed a saved type, say): set aside, not deleted, like the others.
                    let dst = folder.appendingPathComponent("current-\(Int(Date().timeIntervalSince1970)).json.unreadable")
                    try? fm.moveItem(at: current, to: dst)
                }
            }
            var out: [RideCheckpoint] = []
            for url in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where url.pathExtension == "json" {
                if let cp = RideCheckpoint.read(from: url) {
                    out.append(cp)
                } else {
                    // Can't be saved; kept aside rather than read at every launch.
                    try? fm.moveItem(at: url, to: url.appendingPathExtension("unreadable"))
                }
            }
            done(out.sorted { $0.record.date > $1.record.date })
        }
    }

    func interrupted() async -> [RideCheckpoint] {
        await withCheckedContinuation { c in interrupted { c.resume(returning: $0) } }
    }

    /// An interrupted ride, saved or discarded.
    func remove(_ id: UUID) {
        let url = folder.appendingPathComponent("\(id.uuidString).json")
        queue.async { try? FileManager.default.removeItem(at: url) }
    }

    /// Waits for every queued write and delete (for tests).
    public func flush() { queue.sync {} }
}
