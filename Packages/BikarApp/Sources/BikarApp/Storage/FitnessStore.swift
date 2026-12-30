import Foundation
import Observation
import BikarCore

/// Your fitness, worked out on this device from your rides (BikarCore's Training folder does the maths):
///
/// - each ride's analysis (time in zones, best efforts, and its stress from heart rate when it had no power), worked
///   out from its samples once and kept in `fitness-analyses.json`; rides saved before it was kept are worked through
///   in the background (`catchUp`);
/// - fitness, fatigue and form (`model`), the power curve, your threshold's history and a rise in it to confirm.
///
/// Nothing here needs syncing of its own: rides (with their samples) follow you through iCloud (RideHistorySync), and
/// so do threshold changes (`Progress.ftpChanges`, in the progress ledger); each device works the rest out again.
@MainActor @Observable
public final class FitnessStore {
    /// Each saved ride's analysis, by ride id.
    private(set) var analyses: [UUID: RideAnalysis] = [:]
    /// Rides are being worked through in the background.
    private(set) var catchingUp = false
    /// A rise in threshold you turned down: none is suggested again unless it's 2% above it.
    private(set) var declinedRise: Double?

    /// Your profile now, for your threshold and maximum heart rate. The app's model sets it; tests set their own.
    @ObservationIgnored var profile: () -> RiderProfile = { ProgressStore.savedProfile() ?? RiderProfile() }
    @ObservationIgnored private let history: RideHistory
    @ObservationIgnored private let progress: ProgressStore
    @ObservationIgnored private let url: URL
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var job: Task<Void, Never>?

    private static let declinedKey = "bikar.ftpRiseDeclined"

    /// `folder` holds the analyses (Application Support in the app; tests pass their own).
    init(history: RideHistory, progress: ProgressStore, folder: URL? = nil, defaults: UserDefaults = .standard) {
        self.history = history
        self.progress = progress
        self.defaults = defaults
        let base = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("fitness-analyses.json")
        declinedRise = defaults.object(forKey: Self.declinedKey) as? Double
        if let file = SafeFile.read(AnalysisFile.self, from: url), file.version == RideAnalysis.version {
            analyses = Dictionary(file.analyses.compactMap { k, v in UUID(uuidString: k).map { ($0, v) } }) { a, _ in a }
        }
    }

    // MARK: Rides

    /// A ride's analysis, if it's been worked out.
    public func analysis(for id: UUID) -> RideAnalysis? { analyses[id] }

    /// A ride's stress: from power as the ride worked it out (its record), or from heart rate if it had no power.
    public func stress(_ r: RideRecord) -> RideStress {
        if r.tss > 0 || r.normalizedPower > 0 {
            return RideStress(seconds: r.movingTime, normalizedPower: r.normalizedPower, intensity: r.intensityFactor,
                              tss: r.tss, kilojoules: r.kilojoules, source: .power)
        }
        if let a = analyses[r.id], a.stress.source == .heart { return a.stress }
        return RideStress(seconds: r.movingTime, normalizedPower: 0, intensity: 0, tss: 0, kilojoules: r.kilojoules, source: .none)
    }

    /// Your rides as training load sees them, newest first: what WorkoutAdvisor and training plans read.
    var trainingRides: [TrainingRide] {
        history.rides.map { r in
            let s = stress(r)
            return TrainingRide(date: r.date, tss: s.tss, workoutID: r.workoutID, minutes: Int(r.movingTime / 60),
                                isRace: r.placing != nil || (r.courseKey?.hasPrefix("solo|race|") ?? false),
                                courseKey: r.courseKey, heartBased: s.source == .heart, distance: r.distance,
                                id: r.id.uuidString)
        }
    }

    /// Each ride's best efforts: from its analysis (every length on the curve), or the few the ride itself kept.
    var rideBests: [RideBests] {
        history.rides.compactMap { r in
            let bests = analyses[r.id]?.bests ?? r.powerBests ?? [:]
            return bests.isEmpty ? nil : RideBests(date: r.date, bests: bests, id: r.id.uuidString)
        }
    }

    /// Your best power at each length: of all time (`days` nil), or over the last `days` days.
    public func curve(days: Int? = nil, now: Date = Date()) -> [Int: PowerCurve.Point] {
        PowerCurve.best(rideBests, since: days.map { now.addingTimeInterval(-Double($0) * 86_400) })
    }

    // MARK: The model

    /// Your threshold's history: the changes kept, and what rides from before they were kept say about the rest.
    var ftpHistory: FTPHistory {
        FTPHistory(set: Array(progress.progress.ftpChanges.values),
                   rides: history.rides.map { r in
                       FTPRideFact(date: r.date, ftp: r.ftp,
                                   rampEstimate: r.ftpEstimate ?? FTPTest.estimate(workoutID: r.workoutID, intervals: r.intervals))
                   })
    }

    /// Fitness, fatigue and form, and your threshold: what the Fitness page and training plans read.
    public var model: FitnessModel { FitnessModel(rides: trainingRides, ftp: profile().ftp, ftpHistory: ftpHistory) }

    /// The training weeks, newest first: this one and the `count - 1` before.
    func weeks(_ count: Int) -> [WeekSummary] { WeekSummary.recent(count, model: model) }

    // MARK: The threshold

    /// A higher threshold your efforts since it was last set suggest, to confirm.
    var rise: FTPRise? {
        FTPDetector.rise(ftp: profile().ftp, rides: rideBests, since: ftpHistory.lastSet?.date, declined: declinedRise)
    }

    /// The threshold changed (the app's model calls this whenever your profile's does): kept in your history.
    func ftpChanged(to watts: Double, source: FTPSource, at date: Date = Date()) {
        var kept = FTPHistory(Array(progress.progress.ftpChanges.values))
        let change = FTPChange(date: date, watts: watts, source: source)
        let replaced = kept.add(change)
        progress.recordFTP(change, replacing: replaced)
        if source == .detected || source == .test { setDeclined(nil) }
    }

    /// "Not now" on a suggested rise: it isn't suggested again unless your efforts go 2% above it.
    public func decline(_ rise: FTPRise) { setDeclined(rise.watts) }

    private func setDeclined(_ watts: Double?) {
        declinedRise = watts
        if let watts { defaults.set(watts, forKey: Self.declinedKey) } else { defaults.removeObject(forKey: Self.declinedKey) }
    }

    // MARK: After a ride

    /// Works out a ride just saved, from the samples in hand.
    func analyse(_ record: RideRecord, samples: [RideSample]) {
        guard !samples.isEmpty else { return }
        analyses[record.id] = Self.analysis(samples, ftp: record.ftp, maxHR: profile().maxHR)
        save()
    }

    public nonisolated static func analysis(_ samples: [RideSample], ftp: Double, maxHR: Double) -> RideAnalysis {
        RideAnalysis.of(power: samples.map { Double($0.p) }, heart: samples.map(\.hr), ftp: ftp, maxHR: maxHR)
    }

    /// What a ride set: for each length of effort it beat, whether it's your best ever or of the 90 days before it.
    public struct NewBest: Hashable, Identifiable {
        public var duration: Int
        public var watts: Double
        /// The best before it (nil: the first at this length).
        public var previous: Double?
        public var allTime: Bool
        public var id: Int { duration }
    }

    /// The bests a ride set, against every ride before it (`bests` from its analysis, or worked out from its samples).
    public func newBests(_ record: RideRecord, bests: [Int: Double]) -> [NewBest] {
        let before = rideBests.filter { $0.date < record.date }
        let ever = PowerCurve.best(before)
        let recent = PowerCurve.best(before, since: record.date.addingTimeInterval(-90 * 86_400))
        return PowerCurve.durations.compactMap { d in
            guard let w = bests[d], w > 0 else { return nil }
            if let e = ever[d]?.watts, w < e + 1 {
                guard let r = recent[d]?.watts, w >= r + 1 else { return nil }
                return NewBest(duration: d, watts: w, previous: r, allTime: false)
            }
            // A first ever effort at a length counts only once there are rides before it to beat.
            if ever[d] == nil && before.isEmpty { return nil }
            return NewBest(duration: d, watts: w, previous: ever[d]?.watts, allTime: true)
        }
    }

    // MARK: Catching up

    /// Works through saved rides with no analysis (or one made at another threshold or maximum heart rate), a few at a
    /// time in the background, reading each ride's samples from disk. Rides whose samples are still on their way from
    /// iCloud are left for next time. Does nothing if it's already running.
    public func catchUp() {
        guard job == nil else { return }
        let maxHR = profile().maxHR
        let todo: [(id: UUID, file: URL, ftp: Double)] = history.rides.compactMap { r in
            if let a = analyses[r.id], abs(a.maxHR - maxHR) < 0.5, abs(a.ftp - r.ftp) < 0.5 { return nil }
            guard history.hasSamples(r.id) else { return nil }
            return (r.id, history.samplesFile(r.id), r.ftp)
        }
        guard !todo.isEmpty else { prune(); return }
        catchingUp = true
        job = Task { [weak self] in
            for batch in stride(from: 0, to: todo.count, by: 10).map({ Array(todo[$0..<min($0 + 10, todo.count)]) }) {
                let done = await Task.detached(priority: .utility) { () -> [(UUID, RideAnalysis)] in
                    batch.compactMap { item in
                        guard let data = try? Data(contentsOf: item.file),
                              let samples = try? JSONDecoder().decode([RideSample].self, from: data), !samples.isEmpty else { return nil }
                        return (item.id, FitnessStore.analysis(samples, ftp: item.ftp, maxHR: maxHR))
                    }
                }.value
                guard let self, !Task.isCancelled else { return }
                for (id, a) in done { self.analyses[id] = a }
            }
            guard let self else { return }
            self.prune()
            self.save()
            self.catchingUp = false
            self.job = nil
            // Your maximum heart rate was changed meanwhile (a few taps on its stepper): once more at what it is now.
            if abs(self.profile().maxHR - maxHR) >= 0.5 { self.catchUp() }
        }
    }

    /// Analyses of rides no longer in history go.
    private func prune() {
        let ids = Set(history.rides.map(\.id))
        let gone = analyses.keys.filter { !ids.contains($0) }
        guard !gone.isEmpty else { return }
        for id in gone { analyses[id] = nil }
        save()
    }

    private struct AnalysisFile: Codable {
        var version: Int
        var analyses: [String: RideAnalysis]
    }

    private func save() {
        let file = AnalysisFile(version: RideAnalysis.version,
                                analyses: Dictionary(uniqueKeysWithValues: analyses.map { ($0.key.uuidString, $0.value) }))
        guard let data = try? JSONEncoder().encode(file) else { return }
        SafeFile.write(data, to: url, backup: false)
    }
}
