import Foundation
import Observation
import BikarCore
#if canImport(HealthKit) && !targetEnvironment(macCatalyst)
import HealthKit
#endif

/// Apple Health, on iPhone and iPad: each ride saved as an indoor cycling workout (its energy, distance, and heart
/// rate, power, cadence and speed through it), and the rider's weight read back to offer to their profile.
///
/// HealthKit has no store on a Mac, so the Mac Catalyst build leaves it out altogether: `isAvailable` is false there and
/// nothing is linked. What to write is worked out in BikarCore (`HealthRide`), where it's tested.
///
/// Bikar asks only when the rider taps Connect on the Apple Health page. Health never says whether it may read
/// (only whether it may write), so a weight that doesn't come back may just mean the rider said no to that.
@MainActor @Observable
public final class HealthService {
    public enum State: Equatable { case working, done, failed(String) }

    /// Health is on this device.
    public let isAvailable: Bool
    /// The rider has seen Health's sheet (after that, changes are made in the Health app's own settings).
    public private(set) var asked = false
    /// Bikar may save workouts.
    public private(set) var canSave = false
    /// The latest body weight in Health, and when it was measured.
    public private(set) var weight: (kg: Double, date: Date)?
    /// Each ride's save this session.
    public var saves: [UUID: State] = [:]

    @ObservationIgnored private let defaults: UserDefaults
    enum Keys {
        /// The weight reading the rider said no to (its date), so it isn't offered again.
        static let declinedWeight = "bikar.health.declinedWeight"
        /// Rides saved from this device, so their row says so (Health itself is checked before every save).
        static let saved = "bikar.health.saved"
    }

    #if canImport(HealthKit) && !targetEnvironment(macCatalyst)
    @ObservationIgnored private let store = HKHealthStore()
    #endif

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        #if canImport(HealthKit) && !targetEnvironment(macCatalyst)
        isAvailable = HKHealthStore.isHealthDataAvailable()
        #else
        isAvailable = false
        #endif
        refreshStatus()
    }

    // MARK: Asking

    #if canImport(HealthKit) && !targetEnvironment(macCatalyst)
    /// What Bikar writes: the workout, and the readings that go with it.
    private static let writes: Set<HKSampleType> = [
        HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned), HKQuantityType(.distanceCycling),
        HKQuantityType(.heartRate), HKQuantityType(.cyclingPower), HKQuantityType(.cyclingCadence), HKQuantityType(.cyclingSpeed),
    ]
    /// What it reads: weight for the profile, and workouts so a ride already in Health (from the rider's other device)
    /// isn't saved twice.
    private static let reads: Set<HKObjectType> = [HKQuantityType(.bodyMass), HKObjectType.workoutType()]
    #endif

    /// Whether the rider has been asked, and whether Bikar may save workouts.
    func refreshStatus() {
        #if canImport(HealthKit) && !targetEnvironment(macCatalyst)
        guard isAvailable else { return }
        canSave = store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
        Task {
            let status = try? await store.statusForAuthorizationRequest(toShare: Self.writes, read: Self.reads)
            asked = status == .unnecessary
        }
        #endif
    }

    /// Shows Health's sheet (once: after that it's the Health app's settings), then reads the weight.
    public func requestAccess() async throws {
        #if canImport(HealthKit) && !targetEnvironment(macCatalyst)
        guard isAvailable else { return }
        try await store.requestAuthorization(toShare: Self.writes, read: Self.reads)
        asked = true
        canSave = store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
        await readWeight()
        #endif
    }

    // MARK: Rides

    /// Whether this device saved the ride to Health (this session or before).
    public func isSaved(_ id: UUID) -> Bool {
        if saves[id] == .done { return true }
        return (defaults.stringArray(forKey: Keys.saved) ?? []).contains(id.uuidString)
    }

    /// Saves a ride as an indoor cycling workout. False if Health already has it (saved from this or another device).
    @discardableResult
    func save(_ record: RideRecord, samples: [RideSample]) async throws -> Bool {
        #if canImport(HealthKit) && !targetEnvironment(macCatalyst)
        guard isAvailable, canSave else { throw Failure.notAllowed }
        guard record.movingTime > 0 else { throw Failure.empty }
        if try await alreadyThere(record.id) {
            markSaved(record.id)
            return false
        }
        let start = record.date, end = record.date.addingTimeInterval(record.movingTime)
        let config = HKWorkoutConfiguration()
        config.activityType = .cycling
        config.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        // Nothing half-made is left behind if a step fails.
        do {
            try await fill(builder, record, samples: samples, start: start, end: end)
        } catch {
            builder.discardWorkout()
            throw error
        }
        markSaved(record.id)
        return true
        #else
        throw Failure.notAllowed
        #endif
    }

    #if canImport(HealthKit) && !targetEnvironment(macCatalyst)
    /// Only the readings the rider lets Bikar write: Health turns down the whole batch if it holds one it doesn't.
    nonisolated static func allowed(_ readings: [HKSample], canWrite: (HKSampleType) -> Bool) -> [HKSample] {
        var known: [HKSampleType: Bool] = [:]
        return readings.filter { r in
            if let ok = known[r.sampleType] { return ok }
            let ok = canWrite(r.sampleType)
            known[r.sampleType] = ok
            return ok
        }
    }

    /// The workout's readings, what it was, and its end.
    private func fill(_ builder: HKWorkoutBuilder, _ record: RideRecord, samples: [RideSample], start: Date, end: Date) async throws {
        try await builder.beginCollection(at: start)
        var quantities: [HKSample] = []
        let kcal = HealthRide.kilocalories(workKJ: record.kilojoules)
        if kcal > 0 {
            quantities.append(HKQuantitySample(type: HKQuantityType(.activeEnergyBurned), quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal),
                                               start: start, end: end))
        }
        if record.distance > 0 {
            quantities.append(HKQuantitySample(type: HKQuantityType(.distanceCycling), quantity: HKQuantity(unit: .meter(), doubleValue: record.distance),
                                               start: start, end: end))
        }
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        let traces: [(HKQuantityType, HKUnit, [(t: Double, value: Double?)])] = [
            (HKQuantityType(.heartRate), perMinute, samples.map { ($0.t, $0.hr.map(Double.init)) }),
            (HKQuantityType(.cyclingPower), .watt(), samples.map { ($0.t, Double($0.p)) }),
            (HKQuantityType(.cyclingCadence), perMinute, samples.map { ($0.t, Double($0.c)) }),
            (HKQuantityType(.cyclingSpeed), HKUnit.meter().unitDivided(by: .second()), samples.map { ($0.t, $0.v) }),
        ]
        for (type, unit, points) in traces {
            for r in HealthRide.readings(points, duration: record.movingTime) {
                quantities.append(HKQuantitySample(type: type, quantity: HKQuantity(unit: unit, doubleValue: r.value),
                                                   start: start.addingTimeInterval(r.start), end: start.addingTimeInterval(r.end)))
            }
        }
        let writable = Self.allowed(quantities) { store.authorizationStatus(for: $0) == .sharingAuthorized }
        if !writable.isEmpty { try await builder.addSamples(writable) }
        try await builder.addMetadata([
            HKMetadataKeyIndoorWorkout: true,
            HKMetadataKeyExternalUUID: record.id.uuidString,
            HKMetadataKeyWorkoutBrandName: "Bikar",
        ])
        try await builder.endCollection(at: end)
        _ = try await builder.finishWorkout()
    }
    #endif

    private func markSaved(_ id: UUID) {
        var list = defaults.stringArray(forKey: Keys.saved) ?? []
        if !list.contains(id.uuidString) { list.append(id.uuidString) }
        defaults.set(Array(list.suffix(2000)), forKey: Keys.saved)
    }

    #if canImport(HealthKit) && !targetEnvironment(macCatalyst)
    /// A workout with this ride's ID is in Health already.
    private func alreadyThere(_ id: UUID) async throws -> Bool {
        let match = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [id.uuidString])
        let query = HKSampleQueryDescriptor(predicates: [.workout(match)], sortDescriptors: [], limit: 1)
        return !(try await query.result(for: store)).isEmpty
    }
    #endif

    // MARK: Weight

    /// Reads the latest body weight from Health.
    func readWeight() async {
        #if canImport(HealthKit) && !targetEnvironment(macCatalyst)
        guard isAvailable else { return }
        // Never before the rider has been asked: reading would come back empty anyway.
        asked = (try? await store.statusForAuthorizationRequest(toShare: Self.writes, read: Self.reads)) == .unnecessary
        guard asked else { return }
        let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.bodyMass))],
                                            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        guard let s = try? await query.result(for: store).first else { return }
        weight = (s.quantity.doubleValue(for: .gramUnit(with: .kilo)), s.endDate)
        #endif
    }

    /// The weight to offer the profile, if Health has a recent one that differs and the rider hasn't said no to it.
    public func weightOffer(profileKg: Double) -> Double? {
        guard let w = weight, defaults.double(forKey: Keys.declinedWeight) != w.date.timeIntervalSince1970 else { return nil }
        return HealthRide.weightOffer(profileKg: profileKg, healthKg: w.kg, measured: w.date)
    }

    /// The rider said no to this reading.
    public func declineWeight() {
        guard let w = weight else { return }
        defaults.set(w.date.timeIntervalSince1970, forKey: Keys.declinedWeight)
        weight = w   // tell observers
    }

    enum Failure: LocalizedError {
        case notAllowed, empty
        var errorDescription: String? {
            switch self {
            case .notAllowed:
                tr("Bikar isn't allowed to save workouts to Health. Connect on the Apple Health page in Settings, or allow it in the Health app.",
                   comment: "Apple Health: error when saving a ride without permission. 'Apple Health page' is Bikar's own Settings page.")
            case .empty:
                tr("This ride is too short to save to Health.", comment: "Apple Health: error for a ride with no moving time.")
            }
        }
    }
}

#if DEBUG
extension HealthService {
    /// Tests and screenshots only: as if Health had this weight (`-bikar-test-health-weight 76.4`).
    func pretendWeight(_ kg: Double, measured: Date = Date().addingTimeInterval(-86_400)) {
        weight = (kg, measured)
    }
}
#endif
