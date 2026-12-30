import Foundation
import BikarCore

/// Rides out to Apple Health, intervals.icu and TrainingPeaks, and the rider's weight and planned workouts back in
/// (Services/AppleHealth.swift, Services/IntervalsService.swift, Services/TrainingPeaksService.swift). Strava has its
/// own (`uploadToStrava`).
extension AppModel {
    /// A ride was just saved: to Health, intervals.icu and TrainingPeaks, if the rider has set them up to take every ride.
    func sendToLinks(_ record: RideRecord) {
        if settings.healthAutoSave && health.canSave { saveToHealth(record) }
        if settings.intervalsAutoUpload && intervals.isConnected { uploadToIntervals(record) }
        if settings.trainingPeaksAutoUpload && trainingPeaks.isConnected { uploadToTrainingPeaks(record) }
    }

    /// Reads what the links know when a page that shows it opens: whether Health may be written to, and its weight.
    public func refreshLinks() async {
        #if DEBUG
        // Tests and screenshots only: as if Health had this weight.
        if let kg = LaunchFlags.value("-bikar-test-health-weight").flatMap(Double.init) {
            health.pretendWeight(kg)
            return
        }
        #endif
        health.refreshStatus()
        await health.readWeight()
    }

    // MARK: Apple Health

    public func saveToHealth(_ record: RideRecord) {
        guard health.isAvailable, health.saves[record.id] != .working else { return }
        guard history.has(record.id), history.hasSamples(record.id) else {
            health.saves[record.id] = .failed(tr("This ride's data is still downloading from iCloud. Try again shortly.",
                                                 comment: "Ride results: error when sending a ride whose data hasn't synced yet."))
            return
        }
        health.saves[record.id] = .working
        let samples = history.samples(for: record.id)
        Task {
            do {
                try await health.save(record, samples: samples)
                health.saves[record.id] = .done
            } catch {
                health.saves[record.id] = .failed(error.localizedDescription)
            }
        }
    }

    /// The profile takes Health's weight.
    public func useHealthWeight(_ kg: Double) {
        profile.weightKg = kg
    }

    // MARK: intervals.icu

    public func uploadToIntervals(_ record: RideRecord) {
        guard intervals.isConnected, intervals.uploads[record.id] != .working else { return }
        guard history.has(record.id), history.hasSamples(record.id) else {
            intervals.uploads[record.id] = .failed(tr("This ride's data is still downloading from iCloud. Try again shortly.",
                                                      comment: "Ride results: error when sending a ride whose data hasn't synced yet."))
            return
        }
        guard let fit = history.exportFIT(record) else {
            intervals.uploads[record.id] = .failed(tr("Couldn't write the ride file.", comment: "Ride results: error when the FIT file can't be written."))
            return
        }
        intervals.uploads[record.id] = .working
        Task {
            do {
                let activity = try await intervals.upload(fit: fit, record: record)
                history.setIntervalsActivity(record.id, activity: activity)
                intervals.uploads[record.id] = .done(activity)
            } catch {
                intervals.uploads[record.id] = .failed(error.localizedDescription)
            }
        }
    }

    /// The ride's activity on intervals.icu, if it's been uploaded (this session or before, from any device).
    public func intervalsActivity(for id: UUID) -> String? {
        if case .done(let a) = intervals.uploads[id] { return a }
        return history.rides.first { $0.id == id }?.intervalsActivityID
    }

    /// Forgets the rider's key, and the planned workouts fetched with it: they mirror a calendar Bikar no longer sees.
    /// Rides already uploaded stay on intervals.icu.
    public func disconnectIntervals() {
        intervals.disconnect()
        for w in workouts.saved where w.id.hasPrefix(IntervalsICU.workoutPrefix) { workouts.delete(w.id) }
    }

    /// Fetches the next two weeks' planned workouts into Your workouts, replacing those fetched before (a workout
    /// moved or deleted on the calendar goes from Bikar too). Returns how many came and how many couldn't be read.
    @discardableResult
    public func fetchPlannedWorkouts() async throws -> (added: Int, skipped: Int) {
        let got = try await intervals.fetchPlanned(ftp: profile.ftp)
        keepPlanned(got.workouts.map(\.workout), source: .intervals)
        return (got.workouts.count, got.skipped)
    }

    // MARK: TrainingPeaks

    public func uploadToTrainingPeaks(_ record: RideRecord) {
        let tp = trainingPeaks
        guard tp.isConnected, tp.uploads[record.id] != .working else { return }
        guard history.has(record.id), history.hasSamples(record.id) else {
            tp.uploads[record.id] = .failed(tr("This ride's data is still downloading from iCloud. Try again shortly.",
                                               comment: "Ride results: error when sending a ride whose data hasn't synced yet."))
            return
        }
        guard let fit = history.exportFIT(record) else {
            tp.uploads[record.id] = .failed(tr("Couldn't write the ride file.", comment: "Ride results: error when the FIT file can't be written."))
            return
        }
        tp.uploads[record.id] = .working
        Task {
            do {
                let workout = try await tp.upload(fit: fit, record: record)
                history.setTrainingPeaksWorkout(record.id, workout: workout)
                tp.uploads[record.id] = .done(workout)
            } catch {
                tp.uploads[record.id] = .failed(error.localizedDescription)
            }
        }
    }

    /// Whether the ride is on TrainingPeaks (this session or before, from any device).
    public func isOnTrainingPeaks(_ id: UUID) -> Bool {
        if case .done = trainingPeaks.uploads[id] { return true }
        return history.rides.first { $0.id == id }?.trainingPeaksWorkoutID != nil
    }

    /// Takes Bikar off the rider's TrainingPeaks account, and drops the planned workouts fetched from it. Rides already
    /// uploaded stay on TrainingPeaks.
    public func disconnectTrainingPeaks() {
        trainingPeaks.disconnect()
        for w in workouts.saved where w.id.hasPrefix(TrainingPeaks.workoutPrefix) { workouts.delete(w.id) }
    }

    /// Fetches the next two weeks' planned workouts from TrainingPeaks into Your workouts, replacing those fetched
    /// before. Returns how many came, how many couldn't be read at all, and how many steps were left out of those kept.
    @discardableResult
    public func fetchTrainingPeaksWorkouts() async throws -> (added: Int, skipped: Int, unreadSteps: Int) {
        let got = try await trainingPeaks.fetchPlanned(ftp: profile.ftp)
        keepPlanned(got.workouts.map(\.workout), source: .trainingPeaks)
        return (got.workouts.count, got.skipped, got.unreadSteps)
    }

    // MARK: Planned workouts, from every calendar

    /// A calendar's workouts in Your workouts, in place of those it gave before: one moved or deleted there goes from
    /// Bikar too. The other calendar's are left alone.
    private func keepPlanned(_ fresh: [Workout], source: PlannedSource) {
        let ids = Set(fresh.map(\.id))
        for old in workouts.saved where old.id.hasPrefix(source.prefix) && !ids.contains(old.id) { workouts.delete(old.id) }
        for w in fresh.reversed() { workouts.save(w) }
    }

    /// Every workout fetched from the rider's calendars (intervals.icu and TrainingPeaks), in date order, each with where
    /// it came from and its day: what Workouts › My workouts and the services' pages list.
    public var plannedWorkouts: [PlannedWorkout] {
        PlannedWorkout.list(workouts.saved.map(\.workout)) { source, id in
            switch source {
            case .intervals: intervals.day(of: id)
            case .trainingPeaks: trainingPeaks.day(of: id)
            }
        }
    }
}

/// A training calendar Bikar fetches planned workouts from.
public enum PlannedSource: String, CaseIterable, Sendable {
    case intervals, trainingPeaks

    /// The ID its workouts start with.
    var prefix: String {
        switch self {
        case .intervals: IntervalsICU.workoutPrefix
        case .trainingPeaks: TrainingPeaks.workoutPrefix
        }
    }

    /// Its name, as it writes it (not translated).
    public var name: String {
        switch self {
        case .intervals: "intervals.icu"
        case .trainingPeaks: "TrainingPeaks"
        }
    }

    /// Where a workout came from, by its ID.
    public static func of(_ workoutID: String) -> PlannedSource? { allCases.first { workoutID.hasPrefix($0.prefix) } }
}

/// A workout planned on one of the rider's calendars, with where it came from and its day ("2026-11-18").
public struct PlannedWorkout: Identifiable, Sendable {
    public let source: PlannedSource
    public let day: String
    public let workout: Workout
    public var id: String { workout.id }

    /// The calendars' workouts among `workouts`, in date order (a workout whose day isn't known last), then by
    /// calendar. `day` gives a workout's day from its calendar.
    static func list(_ workouts: [Workout], day: (PlannedSource, String) -> String?) -> [PlannedWorkout] {
        workouts.compactMap { w -> PlannedWorkout? in
            guard let source = PlannedSource.of(w.id) else { return nil }
            return PlannedWorkout(source: source, day: day(source, w.id) ?? "", workout: w)
        }
        .sorted { ($0.day.isEmpty ? "~" : $0.day, $0.source.rawValue, $0.workout.id) < ($1.day.isEmpty ? "~" : $1.day, $1.source.rawValue, $1.workout.id) }
    }
}
