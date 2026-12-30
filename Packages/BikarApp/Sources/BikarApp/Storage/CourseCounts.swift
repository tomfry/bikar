import Foundation
import BikarCore

// How often each course is ridden (docs/ledger.md). Every saved ride with a whole lap of a map's course goes into the
// rider's course log (`Progress.courses`), which syncs with the rest of their progress and is where "You've ridden it
// 14 times" comes from, with or without a network. The ledger's `ridden` records are written from it whenever the node
// runs (`LedgerFeed`), and everyone's totals come back as tally records (`CourseTallies`).

enum CourseCounting {
    /// A saved ride as the course log takes it: the course, its whole laps, the metres ridden and the ride's proof
    /// (made as a rating's is, protocol 7.5). Nil for a ride that isn't on a map's course or has no whole lap.
    /// `samples` is the ride's samples file as saved; `end` when it ended.
    static func ride(_ facts: ProgressStore.RideFacts, design: RouteDesign?, samples: Data?, end: Date) -> CourseRide? {
        guard let design, let whole = facts.wholeLaps, whole >= 1 else { return nil }
        let record = facts.record
        var proof = RideProof.of(distance: record.distance, duration: record.movingTime, lapLength: MapLap.of(design).length,
                                 samples: samples ?? Data(), at: end)
        // A proof's laps come from the distance, as a rating's do. The ride's own count of lap lines can be fewer (a
        // workout that started part way round), and the proof never claims more laps than the ride rode.
        let laps = min(whole, proof.laps)
        guard laps >= 1 else { return nil }
        proof.laps = laps
        return CourseRide(design: design, laps: laps, metres: record.distance, proof: proof, date: end)
    }

    /// The whole laps, lap line to lap line, between two distances along a course that starts on its line. A metre's
    /// grace at each end, as a proof's laps have, so a lap ridden to the line counts however its last step fell.
    static func wholeLaps(from start: Double, to end: Double, lapLength: Double) -> Int {
        guard lapLength > 0, lapLength.isFinite, start.isFinite, end.isFinite, end > start else { return 0 }
        let first = max(Int(((max(start, 0) - 1) / lapLength).rounded(.up)), 0)
        let last = Int(((end + 1) / lapLength).rounded(.down))
        return min(max(last - first, 0), 100_000)
    }
}

/// What a course's card says about how much it's ridden: the rider's own rides on it (every version of the course,
/// from their log) and, once a trusted tally server has published them, everyone's riders and laps on the version of it
/// this device rides. Nothing network-wide without a tally: no server, no numbers, and nothing broken.
public struct CourseCount: Equatable {
    /// The rider's own rides with a whole lap.
    public var rides = 0
    /// Everyone's: riders (weighted as ratings weigh them, so throwaway keys count for little) and laps.
    public var riders: Int?
    var laps: Int?

    public init(rides: Int = 0, riders: Int? = nil, laps: Int? = nil) {
        self.rides = rides
        self.riders = riders
        self.laps = laps
    }

    static func of(_ design: RouteDesign, log: CourseLog, tally: CourseTally?) -> CourseCount {
        let (map, course) = RiddenMsg.names(of: design)
        return of(rides: log.totals(map: map, course: course).rides, tally: tally)
    }

    static func of(rides: Int, tally: CourseTally?) -> CourseCount {
        var c = CourseCount(rides: max(rides, 0))
        // A crowd of new keys can weigh less than one rider: under half a rider, there's nobody to speak of yet.
        if let t = tally, t.riders.isFinite, t.riders >= 0.5 {
            c.riders = Int(t.riders.rounded())
            c.laps = t.laps > 0 ? t.laps : nil
        }
        return c
    }

    public var isEmpty: Bool { rides == 0 && riders == nil }

    /// "You've ridden it 14 times · Ridden by 312 riders · 1,204 laps": the rider's own count, then everyone's, or nil
    /// with nothing to say.
    public var sentence: String? {
        var parts: [String] = []
        if rides > 0 {
            parts.append(tr("You've ridden it \(rides) times",
                            comment: "A course's card: how many times you've ridden it with a whole lap. %lld is the number."))
        }
        if let riders {
            let by = tr("Ridden by \(riders) riders",
                        comment: "A course's card: how many riders have ridden it, from the network's daily totals. %lld is the number.")
            parts.append(laps.map { tr("\(by) · \($0) laps", comment: "Private race: the kind of race (%@) and its number of laps.") } ?? by)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension CourseLog {
    /// The log with only the `count` courses ridden most recently: iCloud's copy of a device's share, when it's over
    /// the room each device has there. (Built through the log's own coding, which is all it has to make one from
    /// entries.)
    func keepingNewest(_ count: Int) -> CourseLog {
        guard entries.count > count else { return self }
        let kept = entries.values.sorted { $0.proof.at != $1.proof.at ? $0.proof.at > $1.proof.at : $0.key < $1.key }.prefix(max(count, 0))
        struct Coded: Codable { var entries: [String: CourseLog.Entry] }
        guard let data = try? JSONEncoder().encode(Coded(entries: Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0) }))),
              let log = try? JSONDecoder().decode(CourseLog.self, from: data) else { return self }
        return log
    }
}

