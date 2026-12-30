#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

// Star ratings for maps riders add (the map gallery), earned by riding them: a rider who has ridden 5 km or more on a
// map, a full lap included, may give it one to five stars. The rating is signed with the rider's key and travels the
// network as an item (topic 8, RATING; docs/protocol.md section 7.5), which every phone keeps and re-shares. Every
// phone adds up what it has seen, and a tally node signs a summary for bikar.app's gallery.json, so a new phone sees
// ratings at once. A rider counts for as much as their identity has shown it's real: its age and the days it's been
// seen out riding (`RatingWeight`), so a throwaway identity counts for little.

/// What a ride shows before its rider may rate the map: how far, how long, how many whole laps, a hash of the ride's
/// samples (they stay on the phone; the hash commits to them) and when it ended. All claims, like any power figure on
/// the network (section 10), checked for being possible and long enough.
public struct RideProof: Codable, Sendable, Hashable {
    /// Metres ridden on the map.
    public var distance: Double
    /// Moving time, seconds.
    public var duration: Double
    /// Whole laps of the route.
    public var laps: Int
    /// SHA-256 of the ride's samples as saved, 64 lower-case hex digits.
    public var samples: String
    /// When the ride ended, seconds since 1970.
    public var at: Double

    /// The minimum to rate: 5 km on the map, including a full lap.
    public static let minDistance = 5_000.0
    public static let minLaps = 1
    /// Faster on average than anyone rides 5 km (108 km/h): a proof that claims it is made up.
    public static let maxSpeed = 30.0

    public init(distance: Double, duration: Double, laps: Int, samples: String, at: Double) {
        self.distance = distance
        self.duration = duration
        self.laps = laps
        self.samples = samples
        self.at = at
    }

    /// A ride's proof from what was saved: the distance and moving time, the lap's length (for how many whole laps that
    /// was; a ride on a map's route starts at its line), the ride's samples file as saved, and when it ended. Rounded,
    /// so the message stays short.
    public static func of(distance: Double, duration: Double, lapLength: Double, samples: Data, at end: Date) -> RideProof {
        let d = distance.isFinite ? max(distance, 0) : 0
        // A metre's grace, so a lap ridden to the line counts however its last step fell.
        let laps = lapLength > 0 && lapLength.isFinite ? min(Int(((d + 1) / lapLength).rounded(.down)), 100_000) : 0
        return RideProof(distance: (d * 10).rounded() / 10, duration: duration.isFinite ? (max(duration, 0) * 10).rounded() / 10 : 0,
                         laps: laps, samples: hash(samples), at: end.timeIntervalSince1970.rounded())
    }

    /// The hash a proof carries: SHA-256 of the samples, in lower-case hex.
    public static func hash(_ samples: Data) -> String { Data(SHA256.hash(data: samples)).hex }

    /// Long enough to rate: 5 km or more, at least one whole lap, a minute or more, at a speed a rider could hold.
    public var qualifies: Bool {
        isPlausible && distance >= Self.minDistance && laps >= Self.minLaps && duration >= 60 && distance / duration <= Self.maxSpeed
    }
}

extension RideProof: Plausible {
    public var isPlausible: Bool {
        distance.isFinite && (0...1e7).contains(distance) && duration.isFinite && (0...1e7).contains(duration)
            && (0...100_000).contains(laps) && at.isFinite && (0...1e11).contains(at) && CustomMapNet.isMapID(samples)
    }
}

/// A rider's stars for one version of a map (topic 8, RATING): the map's whole ID, the route ridden, one to five stars,
/// how many qualifying rides the rider has had on that version, the proof of work of their key (so an identity costs
/// what a card's does) and the proof of their latest qualifying ride. Signed by the rider as a network item; one
/// counts per rider per map version, the latest they signed.
public struct RatingMsg: Codable, Sendable, Hashable {
    /// The map's ID: 64 lower-case hex digits (AGENTS.md). A new version of the map is a new ID, and starts unrated.
    public var map: String
    /// The route ridden: its id in the map's map.json.
    public var route: String
    public var stars: Int
    /// Qualifying rides this rider has had on this version (a claim; the tally caps it, `RatingTally.maxRides`).
    public var rides: Int
    /// The rider's proof-of-work nonce (section 1), checked against the key that signed the rating.
    public var pow: UInt64
    public var proof: RideProof

    public init(map: String, route: String, stars: Int, rides: Int, pow: UInt64, proof: RideProof) {
        self.map = map
        self.route = route
        self.stars = stars
        self.rides = rides
        self.pow = pow
        self.proof = proof
    }
}

extension RatingMsg: Plausible {
    public var isPlausible: Bool {
        CustomMapNet.isMapID(map) && MapText.isIdentifier(route) && (1...5).contains(stars) && (1...100_000).contains(rides)
            && proof.isPlausible
    }
}

// MARK: - The book

/// The ratings a device holds: one per rider per map, the latest each rider signed, each with the signed packet that
/// proves it (so it can be handed on, and anyone can check it). Bounded however many arrive: ratings older than a year
/// go, and past `maxEntries` the oldest go first. A pure value; the app keeps one, and so does a tally node.
public struct RatingBook: Sendable, Equatable {
    public struct Entry: Sendable, Hashable {
        /// The rider's public key (32 bytes): whoever signed it.
        public var key: Data
        /// When they signed it, seconds since 1970.
        public var signed: Double
        public var rating: RatingMsg
        /// The signed item, as it travels.
        public var raw: Data

        public init(key: Data, signed: Double, rating: RatingMsg, raw: Data) {
            self.key = key
            self.signed = signed
            self.rating = rating
            self.raw = raw
        }
    }

    private struct Slot: Hashable {
        var key: Data
        var map: String
    }

    /// Ratings are kept for a year from when they were signed.
    public static let maxAge = 365 * 86_400.0
    /// A rating dated further ahead of our clock than this isn't taken (its clock is wrong, or it's lying).
    public static let maxAhead = 600.0
    /// A rating is given just after its ride: the ride must have ended in the 30 days before it was signed.
    public static let maxProofAge = 30 * 86_400.0
    /// The biggest signed rating taken (a real one is about 450 bytes).
    public static let maxRaw = 1_200
    /// The proof of work a rating's key must have: the network's figure when ratings began. Fixed, so ratings signed
    /// before the figure is raised still count.
    public static let defaultWorkBits = 20

    public var maxEntries = 4_000
    /// The most maps one rider's ratings may take; past it their oldest go.
    public var maxPerRider = 200
    /// Proof of work asked of a rating's key (tests use less).
    public var workBits = RatingBook.defaultWorkBits

    private var slots: [Slot: Entry] = [:]
    private var perRider: [Data: Int] = [:]

    public init(maxEntries: Int = 4_000, workBits: Int = RatingBook.defaultWorkBits) {
        self.maxEntries = maxEntries
        self.workBits = workBits
    }

    public var count: Int { slots.count }
    public var entries: [Entry] { Array(slots.values) }
    /// Every map with a rating held.
    public var maps: Set<String> { Set(slots.keys.map(\.map)) }

    /// Whether a rating may be taken: plausible, a ride long enough to rate, the key's proof of work, the size of a
    /// real one, signed within the last year and not ahead of our clock, its ride ended shortly before.
    public static func admits(_ m: RatingMsg, writer: Data, signed: Double, raw: Data, now: Double, workBits: Int = defaultWorkBits) -> Bool {
        guard m.isPlausible, m.proof.qualifies, raw.count <= maxRaw, writer.count == 32, signed.isFinite, now.isFinite,
              signed <= now + maxAhead, signed > now - maxAge,
              m.proof.at <= signed + maxAhead, m.proof.at > signed - maxProofAge else { return false }
        return Identity.checkWork(key: writer, nonce: m.pow, bits: workBits)
    }

    /// A signed rating from anywhere (a file, another device), opened and its signature checked: nil unless genuine.
    /// Whether it may be kept is `take`'s to say.
    public static func open(_ raw: Data) -> Entry? {
        guard raw.count <= maxRaw, let (writer, time, item) = GossipItem.open(raw) else { return nil }
        return entry(writer: writer, time: time, item: item, raw: raw)
    }

    private static func entry(writer: Data, time: UInt64, item: GossipItem, raw: Data) -> Entry? {
        guard item.topic == GameTopic.rating.rawValue, let m = JSONWire.decode(RatingMsg.self, item.body) else { return nil }
        return Entry(key: writer, signed: Double(time) / 1000, rating: m, raw: raw)
    }

    /// Takes a rating whose signature has been checked (`NetEvent.rating`, or `open`): true if it's new, or newer than
    /// the one held for that rider and map. Older ones, and ones `admits` turns down, change nothing.
    @discardableResult
    public mutating func take(_ e: Entry, now: Double) -> Bool {
        guard Self.admits(e.rating, writer: e.key, signed: e.signed, raw: e.raw, now: now, workBits: workBits) else { return false }
        return place(e)
    }

    /// Opens a signed rating and takes it.
    @discardableResult
    public mutating func take(raw: Data, now: Double) -> Bool {
        guard let e = Self.open(raw) else { return false }
        return take(e, now: now)
    }

    private mutating func place(_ e: Entry) -> Bool {
        let slot = Slot(key: e.key, map: e.rating.map)
        if let held = slots[slot] {
            // The latest the rider signed; the same moment twice keeps the one held, so every device settles alike.
            guard e.signed > held.signed else { return false }
        } else {
            if perRider[e.key, default: 0] >= maxPerRider, let oldest = slots.values.filter({ $0.key == e.key }).min(by: Self.older) {
                remove(Slot(key: oldest.key, map: oldest.rating.map))
            }
            perRider[e.key, default: 0] += 1
        }
        slots[slot] = e
        while slots.count > maxEntries, let oldest = slots.values.min(by: Self.older) {
            remove(Slot(key: oldest.key, map: oldest.rating.map))
        }
        return slots[slot] != nil
    }

    /// Oldest first, then by key and map, so every device drops the same ones.
    private static func older(_ a: Entry, _ b: Entry) -> Bool {
        if a.signed != b.signed { return a.signed < b.signed }
        if a.key != b.key { return a.key.lexicographicallyPrecedes(b.key) }
        return a.rating.map < b.rating.map
    }

    private mutating func remove(_ slot: Slot) {
        guard slots.removeValue(forKey: slot) != nil else { return }
        perRider[slot.key, default: 1] -= 1
        if perRider[slot.key] == 0 { perRider[slot.key] = nil }
    }

    /// Lets go of ratings signed more than a year ago.
    public mutating func prune(now: Double) {
        for (slot, e) in slots where e.signed <= now - Self.maxAge { remove(slot) }
    }

    /// The ratings held for a map, oldest first.
    public func ratings(map: String) -> [Entry] { slots.values.filter { $0.rating.map == map }.sorted(by: Self.older) }

    /// One rider's ratings, newest first.
    public func ratings(by key: Data) -> [Entry] { slots.values.filter { $0.key == key }.sorted(by: Self.older).reversed() }

    /// One rider's rating of a map, if held.
    public func rating(by key: Data, map: String) -> Entry? { slots[Slot(key: key, map: map)] }

    /// A few ratings to hand on: chosen at random from those signed in the last `within` seconds, leaving out a key's
    /// (the device's own, sent apart).
    public func picks(_ n: Int, within: Double = 90 * 86_400, now: Double, excluding key: Data? = nil,
                      using rng: inout some RandomNumberGenerator) -> [Entry] {
        guard n > 0 else { return [] }
        let pool = slots.values.filter { $0.signed > now - within && $0.key != key }.sorted(by: Self.older)
        return Array(pool.shuffled(using: &rng).prefix(n))
    }
}

/// Saved as the signed ratings themselves (`{"format": 1, "ratings": [base64…]}`), which are what count. Read back
/// without checking signatures again (they were checked when they arrived); anything that doesn't read is left out.
extension RatingBook: Codable {
    private enum CodingKeys: String, CodingKey { case format, ratings }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        for raw in (try? c.decode([Data].self, forKey: .ratings)) ?? [] {
            guard raw.count <= Self.maxRaw, let (writer, time, item) = GossipItem.peek(raw),
                  let e = Self.entry(writer: writer, time: time, item: item, raw: raw), e.rating.isPlausible else { continue }
            _ = place(e)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(1, forKey: .format)
        try c.encode(slots.values.sorted(by: Self.older).map(\.raw), forKey: .ratings)
    }
}

// MARK: - Whose rating counts for how much

/// What a device has seen of riders' identities for itself: the day it first saw each key on the network, the last,
/// how many different days, and whether it was ever a bot. Nothing here is a rider's own claim, so nobody can make
/// their identity look older or busier than it is: the only way is to be seen, day after day.
public struct RatingWitness: Codable, Sendable, Equatable {
    public struct Seen: Codable, Sendable, Equatable {
        /// Days since 1970.
        public var first: Int
        public var last: Int
        /// Different days the key was seen.
        public var days: Int
        /// Its card said bot (once is enough).
        public var bot: Bool?

        public init(first: Int, last: Int, days: Int, bot: Bool? = nil) {
            self.first = first
            self.last = last
            self.days = days
            self.bot = bot
        }
    }

    /// By public key, lower-case hex.
    public private(set) var keys: [String: Seen] = [:]
    /// The most keys remembered (those seen least recently go first): a phone's few thousand, a tally node's more.
    public var maxKeys: Int

    public init(maxKeys: Int = 5_000) {
        self.maxKeys = maxKeys
    }

    public static func day(_ t: Double) -> Int {
        guard t.isFinite, abs(t) < 1e12 else { return 0 }
        return Int((t / 86_400).rounded(.down))
    }

    /// Notes a key seen on the network now (its card, riding or about to): a rider, or a bot.
    public mutating func saw(_ key: Data, bot: Bool, at now: Double) {
        guard key.count == 32 else { return }
        let d = Self.day(now), hex = key.hex
        var s = keys[hex] ?? Seen(first: d, last: d, days: 1)
        if d > s.last {
            s.days += 1
            s.last = d
        }
        if bot { s.bot = true }
        keys[hex] = s
        if keys.count > maxKeys {
            // Down to nine tenths, the least recently seen first (then by key, so it's the same everywhere).
            let drop = keys.count - maxKeys * 9 / 10
            for (k, _) in keys.sorted(by: { $0.value.last != $1.value.last ? $0.value.last < $1.value.last : $0.key < $1.key }).prefix(drop) {
                keys[k] = nil
            }
        }
    }

    public func seen(_ key: Data) -> Seen? { keys[key.hex] }

    public func weight(of key: Data, now: Double) -> Double { RatingWeight.of(seen(key), now: now) }

    /// Another witness's sightings folded in (a phone's two books, or a server's from before): the earliest first day,
    /// the most days.
    public mutating func merge(_ other: RatingWitness) {
        for (k, s) in other.keys {
            guard var mine = keys[k] else {
                keys[k] = s
                continue
            }
            mine.first = min(mine.first, s.first)
            mine.last = max(mine.last, s.last)
            mine.days = max(mine.days, s.days)
            if s.bot == true { mine.bot = true }
            keys[k] = mine
        }
    }
}

/// How much one rider's rating counts, from 0 to 1, by what a witness has seen of their identity:
/// - a bot's counts for nothing;
/// - an identity the witness has never seen, or saw first today, counts for `least` (a twentieth);
/// - it rises with the identity's age (full at 30 days since first seen) times its days seen out (full at 8 days).
public enum RatingWeight {
    public static let least = 0.05
    public static let fullAgeDays = 30.0
    public static let fullDays = 8.0

    public static func of(_ s: RatingWitness.Seen?, now: Double) -> Double {
        guard let s else { return least }
        if s.bot == true { return 0 }
        let age = min(max(Double(RatingWitness.day(now) - s.first) / fullAgeDays, 0), 1)
        let active = min(max(Double(s.days) / fullDays, 0), 1)
        return least + (1 - least) * age * active
    }
}

// MARK: - Adding up

/// Adding ratings up: a weighted mean, and for ranking a Bayesian average that starts from a few phantom 3-star votes,
/// so a map with one 5-star rating doesn't outrank one with forty 4.6s.
public enum RatingTally {
    /// The phantom votes every map starts with, and their stars.
    public static let phantomVotes = 3.0
    public static let phantomStars = 3.0
    /// The most qualifying rides one rider adds to a map's ride count.
    public static let maxRides = 20

    /// What a set of ratings adds up to. Figures add (`+`), so a signed summary and newer ratings combine.
    public struct Figures: Sendable, Equatable {
        /// The sum of the counted riders' weights.
        public var weight: Double = 0
        /// The sum of weight times stars.
        public var starWeight: Double = 0
        /// Riders whose rating counted (weight above 0).
        public var count = 0
        /// Riders per star, one to five.
        public var stars = [0, 0, 0, 0, 0]
        /// Qualifying rides (each rider's claim, capped at `maxRides`).
        public var rides = 0

        public init() {}

        public init(weight: Double, mean: Double, count: Int, stars: [Int], rides: Int) {
            let w = weight.isFinite ? max(weight, 0) : 0
            self.weight = w
            starWeight = mean.isFinite ? w * min(max(mean, 0), 5) : 0
            self.count = max(count, 0)
            self.stars = (0..<5).map { stars.indices.contains($0) ? max(stars[$0], 0) : 0 }
            self.rides = max(rides, 0)
        }

        /// The weighted mean, 0 with nothing counted.
        public var mean: Double { weight > 0 ? starWeight / weight : 0 }
        /// The Bayesian average the gallery ranks by.
        public var score: Double { (phantomVotes * phantomStars + starWeight) / (phantomVotes + weight) }

        public mutating func add(stars s: Int, weight w: Double, rides r: Int) {
            guard (1...5).contains(s), w.isFinite, w > 0 else { return }
            weight += w
            starWeight += w * Double(s)
            count += 1
            stars[s - 1] += 1
            rides += min(max(r, 0), maxRides)
        }

        public static func + (a: Figures, b: Figures) -> Figures {
            var f = a
            f.weight += b.weight
            f.starWeight += b.starWeight
            f.count += b.count
            f.stars = zip(a.stars, b.stars).map { $0 + $1 }
            f.rides += b.rides
            return f
        }
    }

    /// One map's figures, and each route's.
    public struct MapFigures: Sendable, Equatable {
        public var all = Figures()
        public var routes: [String: Figures] = [:]

        public init(all: Figures = Figures(), routes: [String: Figures] = [:]) {
            self.all = all
            self.routes = routes
        }

        public static func + (a: MapFigures, b: MapFigures) -> MapFigures {
            MapFigures(all: a.all + b.all, routes: a.routes.merging(b.routes) { $0 + $1 })
        }
    }

    /// Adds up one map's ratings (one per rider, as a book holds them), each counted at `weight` of its rider's key.
    public static func tally(_ entries: [RatingBook.Entry], weight: (Data) -> Double) -> MapFigures {
        var out = MapFigures()
        for e in entries {
            let w = min(max(weight(e.key), 0), 1)
            out.all.add(stars: e.rating.stars, weight: w, rides: e.rating.rides)
            out.routes[e.rating.route, default: Figures()].add(stars: e.rating.stars, weight: w, rides: e.rating.rides)
        }
        out.routes = out.routes.filter { $0.value.count > 0 }
        return out
    }

    /// Every map's figures from a book: only `maps` if given, and only ratings signed in `signed` (a summary counts
    /// those up to its time; a phone adds those after it).
    public static func tally(_ book: RatingBook, maps: Set<String>? = nil, signed: ClosedRange<Double> = -Double.infinity...Double.infinity,
                             weight: (Data) -> Double) -> [String: MapFigures] {
        var byMap: [String: [RatingBook.Entry]] = [:]
        for e in book.entries where signed.contains(e.signed) && (maps?.contains(e.rating.map) ?? true) {
            byMap[e.rating.map, default: []].append(e)
        }
        return byMap.mapValues { tally($0, weight: weight) }.filter { $0.value.all.count > 0 }
    }

    /// To two decimal places, as summaries carry figures.
    public static func rounded(_ x: Double) -> Double { x.isFinite ? (x * 100).rounded() / 100 : 0 }

    /// The summary a tally node signs for gallery.json (`GalleryRatings`): each of `maps` (the gallery's) that has a
    /// rating counted, from the ratings signed up to `issued` (whole seconds). A map's author doesn't rate it: `authors`
    /// gives a map's author key (hex), whose rating of it is left out.
    public static func summary(_ book: RatingBook, maps: Set<String>, issued: Double, authors: [String: String] = [:],
                               weight: (Data) -> Double) -> GalleryRatings {
        let at = issued.rounded(.down)
        var out: [String: GalleryRatings.Map] = [:]
        for map in maps {
            let author = authors[map]?.lowercased()
            let f = tally(book.ratings(map: map).filter { $0.signed <= at && $0.key.hex != author }, weight: weight)
            if f.all.count > 0 { out[map] = GalleryRatings.Map(f) }
        }
        return GalleryRatings(issued: at, maps: out)
    }

    /// What a phone shows for a map: the signed summary's figures (if it has the map) plus the ratings the phone holds
    /// that were signed after it; with no summary, the phone's own tally. Nil when nobody's rating counts.
    ///
    /// A rider who rates the map again after the summary is counted twice until the next summary (it has their old
    /// rating; the phone has the new one): one rider, and the summary is redone often.
    public static func merged(summary: GalleryRatings?, book: RatingBook, map: String, weight: (Data) -> Double) -> MapFigures? {
        let issued = summary?.issued ?? -Double.infinity
        let newer = tally(book.ratings(map: map).filter { $0.signed > issued }, weight: weight)
        let out = (summary?.maps[map].map(MapFigures.init) ?? MapFigures()) + newer
        return out.all.count > 0 ? out : nil
    }
}

// MARK: - The gallery's summary

extension RatingTally.MapFigures {
    /// A signed summary's figures for a map, to add newer ratings to.
    public init(_ m: GalleryRatings.Map) {
        self.init(all: RatingTally.Figures(weight: m.weight, mean: m.mean, count: m.count, stars: m.stars, rides: m.rides),
                  routes: m.routes.mapValues { RatingTally.Figures(weight: $0.weight, mean: $0.mean, count: $0.count, stars: [], rides: 0) })
    }
}

extension GalleryRatings.Map {
    /// A map's figures as a summary carries them, to two decimal places.
    public init(_ f: RatingTally.MapFigures) {
        let r = RatingTally.rounded
        self.init(mean: r(f.all.mean), score: r(f.all.score), count: f.all.count, weight: r(f.all.weight), stars: f.all.stars,
                  rides: f.all.rides, routes: f.routes.mapValues { .init(mean: r($0.mean), count: $0.count, weight: r($0.weight)) })
    }
}
