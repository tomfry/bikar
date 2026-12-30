import Foundation
import Observation
import BikarCore

public struct RideSample: Codable, Sendable {
    public var t: Double       // moving time, s
    public var p: Int          // power, W
    var c: Int          // cadence, rpm
    public var hr: Int?
    var v: Double       // virtual speed, m/s
    var d: Double       // distance, m
    public var e: Double       // elevation, m
    public var tw: Int         // ERG target, W
    /// Where you were on the map as a place on the Earth (`RideTrack`), for the track Strava draws. Rides from before
    /// 12 November 2026, and the first second or two of a ride while its map is laid out, have none.
    var lat: Double? = nil
    var lon: Double? = nil
}

extension RideSample {
    /// Each sample's time as whole seconds into the ride, one after another. A sample is a second of riding, but its `t` is
    /// the tick that completed it, up to a couple of tenths late (more after a slow one), so rounding each on its own
    /// repeats some seconds in a file and misses others. Counted instead, from the earliest second the times allow. If the
    /// count and the times part company, there are seconds missing: then the times, each later than the last.
    static func seconds(_ samples: [RideSample]) -> [Int] {
        // A hair over, for a `t` summed to just short of the second it completed.
        let floors = samples.map { Int(($0.t + 0.001).rounded(.down)) }
        guard let last = floors.last, let first = zip(floors, floors.indices).map({ $0 - $1 }).min() else { return [] }
        if abs(last - (first + floors.count - 1)) <= 2 { return floors.indices.map { first + $0 } }
        var out: [Int] = []
        for f in floors { out.append(max(f, (out.last ?? f - 1) + 1)) }
        return out
    }
}

public struct ResultRow: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var emoji: String
    public var colorHex: UInt32
    public var isUser: Bool
    public var time: Double?
    public var position: Int
    /// The shape of helmet they raced in (`HelmetShape`), for the podium: a bot's goes by its style, which nothing else here
    /// says. Results saved before 0.9.11 have none.
    public var helmet: String?
}

public struct RideRecord: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID
    public var date: Date
    public var courseName: String
    public var courseSubtitle: String
    var courseType: CourseType
    public var movingTime: Double
    public var distance: Double
    public var ascent: Double
    public var avgPower: Double
    public var normalizedPower: Double
    public var maxPower: Double
    public var avgCadence: Double
    public var avgHR: Double?
    public var maxHR: Double?
    public var kilojoules: Double
    public var tss: Double
    public var intensityFactor: Double
    public var ftp: Double
    public var placing: Int?
    public var fieldSize: Int
    var raceTime: Double?
    public var results: [ResultRow]
    public var completed: Bool
    var stravaActivityID: Int?
    // Added later; older saved rides decode without them.
    public var rewards: RideRewards?
    public var segments: [SegmentResult]?
    public var intervals: [IntervalScore]?
    public var powerBests: [Int: Double]?
    public var scenery: String?
    public var timeOfDay: TimeOfDay?
    public var weather: Weather?
    public var biomes: [Biome]?
    var forksTakenAlt: Int?
    var powerUpsUsed: Int?
    var courseKey: String?
    var isGrandTour: Bool?
    /// Saved from a checkpoint after the app closed mid-ride (see `RideCheckpoint`).
    public var recovered: Bool?
    /// The workout it was (`Workout.id`), and a ramp test's result: the threshold it measured.
    public var workoutID: String?
    public var ftpEstimate: Double?
    /// The activity it became on intervals.icu ("i12345678"), once uploaded (Services/IntervalsService.swift).
    var intervalsActivityID: String?
    /// Ridden on the demo bike: never saved, so its results have nothing to share (`RideSummaryView`).
    public var demo: Bool?
    /// Set once the ride is on TrainingPeaks (Services/TrainingPeaksService.swift): the workout it became, or empty when
    /// TrainingPeaks took the file without saying which workout yet (or had it already).
    var trainingPeaksWorkoutID: String?

    /// Notes how many countries the ride went through (its plan's zones): more than one earns the Grand Tourist badge
    /// (`isGrandTour`, the name it's saved under).
    mutating func rodeThrough(countries: Int) { isGrandTour = countries > 1 }
}

extension ProgressStore.RideFacts {
    /// A ride's facts, with whether it went through more than one country taken from its record (`rodeThrough`).
    init(record: RideRecord, segmentKeys: [Int: String], courseKey: String, biomes: [Biome], timeOfDay: TimeOfDay, weather: Weather,
         forksTakenAlt: Int, powerUpsUsed: Int, powerBests: [Int: Double], segments: [SegmentResult], intervals: [IntervalScore]) {
        self.init(record: record, segmentKeys: segmentKeys, courseKey: courseKey, biomes: biomes, timeOfDay: timeOfDay, weather: weather,
                  isGrandTour: record.isGrandTour ?? false, forksTakenAlt: forksTakenAlt, powerUpsUsed: powerUpsUsed,
                  powerBests: powerBests, segments: segments, intervals: intervals)
    }
}

/// Saved rides, one JSON file per ride plus a separate file of per-second samples.
/// They follow you to your other devices, without their heart rate, through iCloud Drive (`RideSync`,
/// RideHistorySync.swift).
@MainActor @Observable
public final class RideHistory {
    public private(set) var rides: [RideRecord] = []
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private var sync: RideSync?

    /// The app uses Application Support and iCloud Drive; tests pass their own folder and sync.
    init(folder: URL? = nil, sync: RideSync? = nil) {
        if let folder {
            self.folder = folder
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            self.folder = base.appendingPathComponent("Rides", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        load()
        self.sync = sync ?? (folder == nil ? RideSync(cloud: ICloudRides()) : nil)
        self.sync?.start(self)
    }

    private func load() {
        let decoder = JSONDecoder()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        rides = files
            .filter { $0.pathExtension == "json" && !$0.lastPathComponent.contains(".samples") }
            .compactMap { try? decoder.decode(RideRecord.self, from: Data(contentsOf: $0)) }
            .sorted { $0.date > $1.date }
    }

    /// Writes a ride and its samples. False if either couldn't be written (a full disk): the ride is then not in
    /// history, so the caller can keep it some other way. `sync: false` leaves the iCloud copy to a later `update`.
    @discardableResult
    func add(_ record: RideRecord, samples: [RideSample], sync shouldSync: Bool = true) -> Bool {
        let encoder = JSONEncoder()
        do {
            try encoder.encode(samples).write(to: samplesURL(record.id), options: .atomic)
            try encoder.encode(record).write(to: url(record.id), options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: samplesURL(record.id))
            return false
        }
        rides.removeAll { $0.id == record.id }
        // By date: a recovered ride can be older than one ridden since.
        rides.insert(record, at: rides.firstIndex { $0.date < record.date } ?? rides.endIndex)
        if shouldSync { sync?.upload(record.id) }
        return true
    }

    /// Rewrites a saved ride's record (its rewards, say) and passes it on to the other devices.
    func update(_ record: RideRecord) {
        guard let i = rides.firstIndex(where: { $0.id == record.id }) else { return }
        rides[i] = record
        try? JSONEncoder().encode(record).write(to: url(record.id), options: .atomic)
        sync?.upload(record.id)
    }

    func setStravaActivity(_ id: UUID, activity: Int) {
        guard let i = rides.firstIndex(where: { $0.id == id }) else { return }
        rides[i].stravaActivityID = activity
        try? JSONEncoder().encode(rides[i]).write(to: url(id), options: .atomic)
        sync?.upload(id)
    }

    func setIntervalsActivity(_ id: UUID, activity: String) {
        guard let i = rides.firstIndex(where: { $0.id == id }) else { return }
        rides[i].intervalsActivityID = activity
        try? JSONEncoder().encode(rides[i]).write(to: url(id), options: .atomic)
        sync?.upload(id)
    }

    func setTrainingPeaksWorkout(_ id: UUID, workout: String) {
        guard let i = rides.firstIndex(where: { $0.id == id }) else { return }
        rides[i].trainingPeaksWorkoutID = workout
        try? JSONEncoder().encode(rides[i]).write(to: url(id), options: .atomic)
        sync?.upload(id)
    }

    public func samples(for id: UUID) -> [RideSample] {
        guard let data = try? Data(contentsOf: samplesURL(id)) else { return [] }
        return (try? JSONDecoder().decode([RideSample].self, from: data)) ?? []
    }

    public func delete(_ id: UUID) {
        removeLocally(id)
        sync?.deleted(id)
    }

    // MARK: Sync (RideHistorySync.swift)

    public func has(_ id: UUID) -> Bool { rides.contains { $0.id == id } }

    public func hasSamples(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: samplesURL(id).path) }

    /// Where a ride's samples are kept, to read them away from the main thread (`FitnessStore` works through old rides).
    func samplesFile(_ id: UUID) -> URL { samplesURL(id) }

    /// The ride's two files as they are on this device, to copy up.
    func localFiles(_ id: UUID) -> (record: Data?, samples: Data?) {
        (try? Data(contentsOf: url(id)), try? Data(contentsOf: samplesURL(id)))
    }

    /// A ride from another device, or a newer copy of one this device has. Not copied back up. Copies come without heart
    /// rate (`RideSync.Shared`), so what this device has of it stays, and so do its samples, which never change.
    func receive(_ copy: RideRecord, samples: Data?) {
        var record = copy
        if let own = rides.first(where: { $0.id == copy.id }) {
            record.avgHR = copy.avgHR ?? own.avgHR
            record.maxHR = copy.maxHR ?? own.maxHR
        }
        try? JSONEncoder().encode(record).write(to: url(record.id), options: .atomic)
        if let samples, !hasSamples(record.id) { receiveSamples(samples, for: record.id) }
        rides.removeAll { $0.id == record.id }
        rides.insert(record, at: rides.firstIndex { $0.date < record.date } ?? rides.endIndex)
    }

    func receiveSamples(_ data: Data, for id: UUID) {
        try? data.write(to: samplesURL(id), options: .atomic)
    }

    /// Deletes the ride on this device only (it was deleted on another device, or `delete` passes it on).
    func removeLocally(_ id: UUID) {
        try? FileManager.default.removeItem(at: url(id))
        try? FileManager.default.removeItem(at: samplesURL(id))
        RideShotStore.remove(id)
        rides.removeAll { $0.id == id }
    }

    /// Writes a TCX file (Strava, Garmin and TrainingPeaks all import it) and returns its URL.
    public func exportTCX(_ record: RideRecord) -> URL? {
        write(Data(TCX.document(record, samples: samples(for: record.id)).utf8), for: record, ext: "tcx")
    }

    /// Writes a FIT file, what Bikar sends to Strava (`FIT`), and returns its URL.
    public func exportFIT(_ record: RideRecord) -> URL? {
        write(FIT.activity(record, samples: samples(for: record.id)), for: record, ext: "fit")
    }

    private func write(_ data: Data, for record: RideRecord, ext: String) -> URL? {
        // Letters, digits and dashes only: some file providers reject ":" and the like.
        let safe = String(record.courseName.map { $0.isLetter || $0.isNumber ? $0 : "-" })
            .split(separator: "-").joined(separator: "-")
        let name = "Bikar-\(safe)-\(Int(record.date.timeIntervalSince1970)).\(ext)"
        // A folder of its own each time: the Mac's save panel moves the file, which mustn't pull it out from under
        // a Strava upload of the same ride.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let out = dir.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: out, options: .atomic)
            return out
        } catch { return nil }
    }

    private func url(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }
    private func samplesURL(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).samples.json") }
}

enum TCX {
    static func xmlEscaped(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func document(_ r: RideRecord, samples: [RideSample]) -> String {
        let iso = ISO8601DateFormatter()
        // The start on a whole second, and each sample whole seconds after it (`RideSample.seconds`).
        let from = Date(timeIntervalSince1970: r.date.timeIntervalSince1970.rounded(.down))
        let start = iso.string(from: from)
        var points = ""
        points.reserveCapacity(samples.count * 260)
        for (s, second) in zip(samples, RideSample.seconds(samples)) {
            let time = iso.string(from: from.addingTimeInterval(Double(second)))
            var pt = "<Trackpoint><Time>\(time)</Time>"
            if let lat = s.lat, let lon = s.lon {
                pt += String(format: "<Position><LatitudeDegrees>%.6f</LatitudeDegrees><LongitudeDegrees>%.6f</LongitudeDegrees></Position>", lat, lon)
            }
            pt += String(format: "<AltitudeMeters>%.1f</AltitudeMeters><DistanceMeters>%.1f</DistanceMeters>", s.e, s.d)
            if let hr = s.hr, hr > 0 { pt += "<HeartRateBpm><Value>\(hr)</Value></HeartRateBpm>" }
            pt += "<Cadence>\(min(max(s.c, 0), 254))</Cadence>"
            pt += String(format: "<Extensions><ns3:TPX><ns3:Speed>%.2f</ns3:Speed><ns3:Watts>%d</ns3:Watts></ns3:TPX></Extensions>", s.v, s.p)
            pt += "</Trackpoint>\n"
            points += pt
        }
        let notes = "Bikar: \(r.courseName) (\(r.courseSubtitle))"
            + (r.placing.map { ", finished \(Format.ordinal($0)) of \(r.fieldSize)" } ?? "")
        // A track needs at least one point, so a ride without samples has none rather than an empty one.
        let track = samples.isEmpty ? "" : "<Track>\n\(points)</Track>"
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2" xmlns:ns3="http://www.garmin.com/xmlschemas/ActivityExtension/v2">
        <Activities><Activity Sport="Biking"><Id>\(start)</Id>
        <Lap StartTime="\(start)"><TotalTimeSeconds>\(Int(r.movingTime))</TotalTimeSeconds><DistanceMeters>\(String(format: "%.1f", r.distance))</DistanceMeters><Calories>\(Int(r.kilojoules))</Calories><Intensity>Active</Intensity><TriggerMethod>Manual</TriggerMethod>
        \(track)</Lap>
        <Notes>\(xmlEscaped(notes))</Notes>
        </Activity></Activities>
        </TrainingCenterDatabase>
        """
    }
}
