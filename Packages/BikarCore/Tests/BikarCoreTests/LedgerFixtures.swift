import Foundation
@testable import BikarCore

/// What the ledger's tests are made of: riders' keys, and their records signed as a device signs them.
enum LedgerFixtures {
    static let day = 20_406                                  // 14 November 2025
    static var dayEnd: Double { LedgerDay.start(day + 1) }
    static var noon: Double { LedgerDay.start(day) + 43_200 }
    static let samples = String(repeating: "5e", count: 32)
    static let version = "0123456789abcdef"
    static let mapFile = String(repeating: "a1", count: 32)

    static func id() -> Identity { Identity.generate(bits: 8) }

    static func proof(at: Double = noon, distance: Double = 12_000, laps: Int = 2) -> RideProof {
        RideProof(distance: distance, duration: 1_500, laps: laps, samples: samples, at: at)
    }

    static func ridden(map: String = "london", course: String = "city", version: String = version, rides: Int = 3, laps: Int = 6,
                       metres: Int = 36_000, days: [Int]? = nil, at: Double = noon) -> RiddenMsg {
        RiddenMsg(map: map, course: course, version: version, rides: rides, laps: laps, metres: metres,
                  days: days ?? [LedgerDay.of(at)], proof: proof(at: at, laps: min(2, max(laps, 1))))
    }

    static func result(race: UInt64 = 77, mode: RideMode = .scratch, time: Double? = 1_800, place: Int? = 1, points: Int = 0,
                       bot: Bool? = nil, category: String = "B") -> ResultMsg {
        ResultMsg(race: race, map: "city", mode: mode.wireName, name: "Rider", flag: "GB", category: category, time: time, laps: 3,
                  place: place, points: points, avgPower: 250, best20: 260, best5: 300, bot: bot)
    }

    static func rating(_ who: Identity, map: String = mapFile, stars: Int = 4, at: Double = noon) -> RatingMsg {
        RatingMsg(map: map, route: "inferno-run", stars: stars, rides: 2, pow: who.nonce,
                  proof: RideProof(distance: 6_000, duration: 900, laps: 3, samples: samples, at: at - 600))
    }

    static func lap(course: String = "city", time: Double = 300, best: Bool? = true) -> LapMsg {
        LapMsg(map: course, lapTime: time, at: noon, name: "Rider", flag: "GB", category: "B", avgPower: 250, best: best)
    }

    /// A record signed by `who` at `at` (seconds since 1970). A ride carries its key's proof of work, as a device's does
    /// (`PeerNode.record`), unless the test gave it one.
    static func signed<T: Encodable>(_ topic: GameTopic, _ body: T, by who: Identity, at: Double = noon) -> Data {
        signed(topic, JSONWire.encode(withPow(body, who)), by: who, at: at)
    }

    /// A ride with `who`'s proof of work filled in, if it hadn't one; anything else as it is.
    static func withPow<T: Encodable>(_ body: T, _ who: Identity) -> any Encodable {
        guard var m = body as? RiddenMsg, m.pow == nil else { return body }
        m.pow = who.nonce
        return m
    }

    static func signed(_ topic: GameTopic, _ body: Data, by who: Identity, at: Double = noon) -> Data {
        MeshNode.sign(GossipItem(topic: topic.rawValue, scope: topic.scope, channel: 0, body: body), identity: who, time: UInt64(at * 1000))
    }

    static func signed(_ tally: TallyMsg, by who: Identity, at: Double = dayEnd + 900) -> Data {
        signed(.tally, tally.encoded(), by: who, at: at)
    }

    /// A witness that has seen each key every day for a month (full weight), and these as bots.
    static func witness(full keys: [Identity], bots: [Identity] = []) -> RatingWitness {
        var w = RatingWitness(maxKeys: 10_000)
        for d in 0..<40 {
            let t = LedgerDay.start(day - 39 + d) + 3_600
            for k in keys { w.saw(k.publicKey, bot: false, at: t) }
            for k in bots { w.saw(k.publicKey, bot: true, at: t) }
        }
        return w
    }
}
