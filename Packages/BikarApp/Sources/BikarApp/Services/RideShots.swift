import Foundation
import Photos
import BikarCore
import BikarWorld

/// Screenshots of the 3D ride (the world and the riders, with the figures the ride screen showed drawn along the top),
/// for putting on the Strava activity and sharing.
///
/// Strava's API only lets its partners add photos, so Bikar can't send them with the ride. Instead it takes them as
/// you go, keeps three with the ride (the first, one from the middle and the last; `RideShotStore`), and with
/// Settings › Strava › "Save ride screenshots to Photos" on adds them to Photos, dated when they were taken, to add to
/// the activity in Strava's app.
///
/// Each catches you riding: one comes due two minutes in, then every four minutes, and waits for a moment when you're
/// moving and turning the pedals with the clock running, never stopped at the roadside, paused or in the pen. The last
/// is never taken as the ride ends (by then you've stopped, a foot down, past the line or at the pause screen): in a
/// race it's the last seconds before the line, sprinting for it; otherwise the latest of the pictures taken as you ride,
/// kept fresh, a minute old at most. Each carries what the ride screen showed at that moment (`SceneCaption`), in your
/// units.
@MainActor
public final class RideShots: SceneShots {
    struct Shot: Sendable {
        let jpeg: Data
        let at: Date
    }

    /// Riding seconds to the first shot, and between shots. `-bikar-shots <seconds>` (testing) takes them that often.
    static let firstAfter: Double = LaunchFlags.shotsEvery ?? 120
    static let every: Double = LaunchFlags.shotsEvery ?? 240
    /// The longest a picture kept for the end (`latest`) goes without a newer one, in riding seconds.
    static let fresh: Double = min(LaunchFlags.shotsEvery ?? 60, 60)
    /// A race's last shot: this many seconds from the line at your speed, and never further out than `lineFurthest`
    /// metres nor nearer than `lineNearest`.
    nonisolated static let lineSeconds = 5.0
    nonisolated static let lineNearest = 25.0
    nonisolated static let lineFurthest = 90.0
    /// Most kept in memory during a ride; past it every other one goes and the gap doubles.
    static let held = 24
    /// The longest side of a kept shot, in pixels.
    nonisolated static let longestSide: Double = 2048

    /// The ride's 3D view, while it's on screen (the engine's, as `SceneCamera`).
    private weak var camera: (any SceneCamera)?
    /// The ride, for whether you're riding, how far the line is, and its figures.
    private weak var subject: (any ShotSubject)?
    private var taking: [Task<Shot?, Never>] = []
    /// A picture taken as you rode lately, for the end of a ride that isn't a race (or a race left before the line).
    private var latest: Task<Shot?, Never>?
    /// A race's last seconds before the line: the end's picture, and no more after it.
    private var finale: Task<Shot?, Never>?
    private var riding = 0.0
    /// Riding time at the last picture taken.
    private var lastShot = 0.0
    private var lastTick: Double?
    private var next = firstAfter
    private var gap = every

    /// A new ride: forget the last one's.
    func begin(_ subject: any ShotSubject) {
        self.subject = subject
        taking = []
        latest = nil
        finale = nil
        riding = 0
        lastShot = 0
        lastTick = nil
        next = Self.firstAfter
        gap = Self.every
    }

    public func attach(_ camera: any SceneCamera) { self.camera = camera }

    /// Each frame: counts riding time (not paused, nor waiting for the world) and, while you're riding, takes a shot
    /// when one is due, when a race's line is a few seconds off, or when the picture kept for the end is a minute old.
    public func tick(now: Double, running: Bool) {
        defer { lastTick = now }
        guard running, let lastTick else { return }
        riding += min(max(now - lastTick, 0), 0.5)
        guard finale == nil, let subject, subject.shotRiding else { return }
        if let left = subject.shotToLine, left > 0, left <= Self.lineWindow(speed: subject.shotSpeed) {
            finale = take()
        } else if riding >= next {
            next = riding + gap
            if let shot = take() {
                taking.append(shot)
                // The newest now: the one kept for the end is older.
                latest = nil
            }
            if taking.count > Self.held {
                taking = taking.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)
                gap *= 2
            }
        } else if riding - lastShot >= Self.fresh {
            latest = take() ?? latest
        }
    }

    /// The ride's three to keep, in order (the first, the middle one and the last), once they're encoded: the race's
    /// last seconds before the line last, or else the latest picture of you riding. Takes nothing new: by now you've
    /// stopped.
    func finish() -> Task<[Shot], Never> {
        // In the order they were taken: the one kept for the end is newer than every other, and the line's newer still.
        let all = taking + [latest, finale].compactMap { $0 }
        taking = []
        latest = nil
        finale = nil
        return Task {
            var shots: [Shot] = []
            for t in all { if let s = await t.value { shots.append(s) } }
            return Self.pick(shots)
        }
    }

    /// Drops a ride's shots unsaved (a ride too short to keep, or the demo bike).
    func discard() {
        taking = []
        latest = nil
        finale = nil
    }

    nonisolated static func pick<T>(_ shots: [T]) -> [T] {
        guard shots.count > 3 else { return shots }
        return [shots[0], shots[shots.count / 2], shots[shots.count - 1]]
    }

    /// How far from a race's line its last shot is taken, in metres: the last few seconds at your speed.
    nonisolated static func lineWindow(speed: Double) -> Double {
        min(max(speed * lineSeconds, lineNearest), lineFurthest)
    }

    /// Whether a moment shows you riding: moving, and turning the pedals (a cadence, or power from a trainer that
    /// sends no cadence at all). Not freewheeling, braking to a stop or stopped with a foot down.
    nonisolated static func isRiding(speed: Double, cadence: Double, watts: Double) -> Bool {
        speed >= 2.5 && (cadence >= 30 || (cadence < 1 && watts >= 40))
    }

    /// The picture as the view has it now, with the ride's figures drawn over it as the screen draws them
    /// (`AppPlatform.caption`), encoded away from the main thread.
    private func take() -> Task<Shot?, Never>? {
        guard let picture = camera?.picture() else { return nil }
        let size = picture.size(longestSide: Self.longestSide)
        let overlay = subject.flatMap { AppPlatform.caption($0.shotCaption, size.width, size.height) }
        let at = Date()
        lastShot = riding
        let task = Task.detached(priority: .utility) { () -> Shot? in
            guard let jpeg = picture.jpeg(longestSide: Self.longestSide, overlay: overlay) else { return nil }
            return Shot(jpeg: jpeg, at: at)
        }
        if let dir = Self.testFolder {
            Task {
                guard let shot = await task.value else { return }
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let n = (try? FileManager.default.contentsOfDirectory(atPath: dir.path).count) ?? 0
                try? shot.jpeg.write(to: dir.appendingPathComponent(String(format: "shot-%03d.jpg", n + 1)))
            }
        }
        return task
    }

    /// Testing (`-bikar-shots`): every picture taken is written here too as it's taken (tmp/RideShots), whatever
    /// becomes of the ride.
    private static let testFolder: URL? = LaunchFlags.shotsEvery == nil ? nil
        : FileManager.default.temporaryDirectory.appendingPathComponent("RideShots", isDirectory: true)
}

/// A ride as its screenshots see it (`RideShots`): on your own (`RideEngine`) or with others (`MultiplayerSession`).
@MainActor
protocol ShotSubject: AnyObject {
    /// Moving and turning the pedals with the clock running (`RideShots.isRiding`): a picture now catches you riding.
    var shotRiding: Bool { get }
    /// Your speed, metres a second.
    var shotSpeed: Double { get }
    /// In a race, the metres to its line until you cross it; nil otherwise.
    var shotToLine: Double? { get }
    /// What the ride screen shows now, to draw on the picture.
    var shotCaption: SceneCaption { get }
}

extension SceneCaption {
    /// The figures the ride screen shows, as a screenshot carries them: the clock and the distance at the left, your
    /// power (in its zone) in the middle, then your cadence and heart rate (each only when the bike or a strap sends it)
    /// and your speed, and in a race your place, all in the rider's units and language, each in the tone the ride
    /// screen gives it.
    static func ride(watts: Double, ftp: Double, speed: Double, cadence: Double, heartRate: Double?, distance: Double, clock: Double,
                     place: (at: Int, of: Int)?, units: Units, language: AppLanguage = Localizer.shared.language) -> SceneCaption {
        let w = Int(watts.rounded()), rpm = Int(cadence.rounded())
        let zone = Zone(pct: Double(w) / max(ftp, 1))
        var right: [Figure] = []
        if rpm > 0 {
            right.append(Figure(Format.integer(rpm), tr("RPM", comment: "Unit: pedal turns a minute (cadence). Very short."),
                                tone: rpm < 70 ? .lowCadence : .cadence))
        }
        if let hr = heartRate, hr > 0 {
            right.append(Figure(Format.integer(Int(hr.rounded())), tr("BPM", comment: "Unit: heartbeats a minute. Very short."), tone: .heart))
        }
        right.append(Figure(Format.speed(speed, units), Format.speedUnit(units).uppercased(), tone: .speed))
        return SceneCaption(
            power: Figure(Format.integer(w), tr("W", comment: "Unit: watts, after your power. Very short."), tone: .zone(zone)),
            left: [Figure(Format.clock(max(clock, 0)), tr("TIME", comment: "Ride screen: the label under the time ridden. Very short.")),
                   Figure(Format.distance(max(distance, 0), units), Format.distanceUnit(units).uppercased())],
            right: right,
            place: place.map { p in
                Figure(tr("P\(max(p.at, 1))", comment: "Ride screen badge: your place in the race, P for position (P3). Two or three characters."),
                       tr("OF \(max(p.of, 1))", comment: "Ride screen badge, under your place (P3): out of how many riders. Very short."),
                       tone: p.at == 1 ? .leader : .plain)
            },
            plainFace: language.isRightToLeft, spaced: language.spacesLetters)
    }
}

extension RideEngine: ShotSubject {
    var shotRiding: Bool { isRunning && RideShots.isRiding(speed: speed, cadence: cadence, watts: power3s) }
    var shotSpeed: Double { speed }
    var shotToLine: Double? { isRace && phase == .racing ? course.raceFinish - distance : nil }
    var shotCaption: SceneCaption {
        .ride(watts: power3s, ftp: profile.ftp, speed: speed, cadence: cadence, heartRate: heartRate, distance: ridden, clock: elapsed,
              place: isRace && phase != .neutral ? (at: position, of: fieldSize) : nil, units: settings.units)
    }
}

extension MultiplayerSession: ShotSubject {
    var shotRiding: Bool {
        phase != .waiting && !isPaused && RideShots.isRiding(speed: speed, cadence: cadence, watts: power3s)
    }
    var shotSpeed: Double { speed }
    var shotToLine: Double? {
        guard phase == .racing, finishTime == nil, let total = raceDistance else { return nil }
        return total - you.progress(lap)
    }
    var shotCaption: SceneCaption {
        // As the top bar has them: a race's clock from its start, and your place in it.
        let racing = isRace && phase != .waiting
        return .ride(watts: power3s, ftp: profile.ftp, speed: speed, cadence: cadence, heartRate: heartRate, distance: distance,
                     clock: racing ? raceTime : elapsed, place: racing ? (at: myPosition, of: standings.count) : nil, units: settings.units)
    }
}

/// A ride's kept screenshots, on this device only (Application Support/RideShots/<ride id>-<n>.jpg): they don't go to
/// iCloud with the ride.
public enum RideShotStore {
    public static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RideShots", isDirectory: true)
    }

    @discardableResult
    static func save(_ shots: [RideShots.Shot], for id: UUID, in folder: URL = folder) -> [URL] {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        remove(id, in: folder)
        var out: [URL] = []
        for (i, s) in shots.enumerated() {
            let url = folder.appendingPathComponent("\(id.uuidString)-\(i + 1).jpg")
            if (try? s.jpeg.write(to: url, options: .atomic)) != nil {
                // Dated when it was taken, for Photos.
                try? FileManager.default.setAttributes([.creationDate: s.at, .modificationDate: s.at], ofItemAtPath: url.path)
                out.append(url)
            }
        }
        return out
    }

    public static func urls(for id: UUID, in folder: URL = folder) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasPrefix(id.uuidString + "-") && $0.hasSuffix(".jpg") }.sorted()
            .map { folder.appendingPathComponent($0) }
    }

    static func remove(_ id: UUID, in folder: URL = folder) {
        for url in urls(for: id, in: folder) { try? FileManager.default.removeItem(at: url) }
    }
}

/// Adds images to Photos. Bikar only asks to add, never to see the library.
enum PhotoSaver {
    enum Outcome: Equatable { case saved, notAllowed, failed }

    static func add(_ urls: [URL]) async -> Outcome {
        guard !urls.isEmpty else { return .saved }
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .addOnly) }
        guard status == .authorized || status == .limited else { return .notAllowed }
        let dated = urls.map { url in
            (url, (try? FileManager.default.attributesOfItem(atPath: url.path)[.creationDate] as? Date) ?? Date())
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                for (url, date) in dated {
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, fileURL: url, options: nil)
                    request.creationDate = date
                }
            }
            return .saved
        } catch {
            return .failed
        }
    }
}
