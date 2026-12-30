import Foundation
import Observation
import BikarCore

/// Star ratings for maps riders add, on this device (the rules are BikarCore's: Multiplayer/MapRatings.swift).
///
/// - After a saved ride of 5 km or more on an added map, a full lap included, the ride's summary offers one to five
///   stars (`offer`). With the node running, the rider's stars are signed by it and sent at once, and kept in the
///   ledger's outbox too (`PeerNode.publish`). With it off they're signed on the phone and kept, and the next time it
///   runs they're signed again and sent the same way (`sendUnsent`): nobody holds the first signature, so the newer
///   one simply replaces it. One whose ride is too old for a new signature to count goes as it was signed.
/// - Ratings that arrive from the network are kept (`RatingBook`: one per rider per map, for a year) and a few are
///   handed on whenever the node starts or a peer links, so they spread however rarely anyone is online together.
/// - What the device has seen of riders' identities (`RatingWitness`) decides how much each rating counts.
/// - What a map shows (`summary(for:)`) is a signed summary, plus the ratings held that were signed after it: the
///   gallery's, or the map's tally from a trusted tally server (`CourseTallies`) where that counts up to later.
@MainActor @Observable
public final class MapRatings {
    /// A ride long enough to rate its map, waiting for the rider's stars on its summary.
    public struct Offer: Equatable {
        /// The ride (`RideRecord.id`), so the offer shows on that ride's summary only.
        public let ride: UUID
        let mapID: String
        let route: String
        public let mapName: String
        let proof: RideProof
        /// The stars given, once they are.
        public var given: Int?
        /// A demo-bike ride (only with `-bikar-rate-demo`, for tests and screenshots): stars are shown, never signed.
        public var demo = false
    }

    private(set) var book: RatingBook
    private(set) var witness: RatingWitness
    /// The gallery's signed summary (gallery.json's `ratings`), the newest adopted.
    private(set) var gallery: GalleryRatings?
    /// This rider's qualifying rides on each map version, by map ID: what their rating says as `rides`.
    private(set) var myRides: [String: Int]
    /// Maps the rider rated while the node was off, by ID: their ratings haven't been sent yet.
    private(set) var unsent: Set<String>
    public var offer: Offer?
    /// Goes up whenever what a map shows may have changed: views showing `summary(for:)` read it, so they redraw.
    private(set) var revision = 0
    /// This rider's public key, once they have one (`NetworkService.identity`): their own rating counts in full here.
    @ObservationIgnored var ownKey: Data? { didSet { if ownKey != oldValue { changed() } } }
    /// A map's tally from a trusted tally server, by its ID (`CourseTallies.map`), if one has been fetched.
    @ObservationIgnored var tallied: ((String) -> MapTally?)?

    @ObservationIgnored private let folder: URL
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var figures: [String: GalleryRatings.Map?] = [:]
    @ObservationIgnored private var lastWitness: Double = 0
    /// Stars given on demo-bike rides (`-bikar-rate-demo` only): shown on the map's card for this launch, never signed,
    /// kept or sent.
    @ObservationIgnored private var demoStars: [String: Int] = [:]

    /// How often what's linked is noted as seen.
    static let witnessEvery = 60.0
    /// What's handed on: when the node starts, the rider's own ratings (as new) and a few others'; to a peer just
    /// linked, the rider's newest few and a couple of others'.
    static let shareOwnOnStart = 20, shareOthersOnStart = 10, shareOwnOnJoin = 3, shareOthersOnJoin = 2

    init(folder: URL? = nil) {
        let base = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ratings", isDirectory: true)
        self.folder = base
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        func load<T: Decodable>(_ name: String) -> T? {
            (try? Data(contentsOf: base.appendingPathComponent(name))).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
        }
        var b: RatingBook = load("book.json") ?? RatingBook()
        b.workBits = RatingBook.defaultWorkBits
        b.prune(now: Date().timeIntervalSince1970)
        book = b
        witness = load("witness.json") ?? RatingWitness()
        myRides = load("rides.json") ?? [:]
        unsent = load("unsent.json") ?? []
        gallery = (try? Data(contentsOf: base.appendingPathComponent("gallery.json"))).flatMap { try? JSONValue.parse($0) }
            .flatMap { try? GalleryRatings(json: $0) }
    }

    // MARK: What a map shows

    /// A map's stars and counts: the gallery's summary plus the ratings held that were signed after it, or this
    /// device's own tally with no summary. Nil when nobody's rating counts.
    public func summary(for mapID: String) -> GalleryRatings.Map? {
        _ = revision
        if let known = figures[mapID] { return known }
        let now = Date().timeIntervalSince1970
        let own = ownKey, seen = witness
        let signed = Self.summary(gallery: gallery, tally: tallied?(mapID), map: mapID)
        var merged = RatingTally.merged(summary: signed, book: book, map: mapID) { key in key == own ? 1 : seen.weight(of: key, now: now) }
        if merged == nil, let stars = demoStars[mapID] {
            var demo = RatingTally.MapFigures()
            demo.all.add(stars: stars, weight: 1, rides: 1)
            merged = demo
        }
        let f = merged.map(GalleryRatings.Map.init)
        figures[mapID] = f
        return f
    }

    /// The signed summary a map's figures start from: the gallery's, or the map's tally (its ratings, as a tally server
    /// added them up for a day) where that counts up to a later moment, or the gallery has nothing for the map. Both
    /// leave out the map's author's own rating; the ratings held that were signed after it are added on top.
    public static func summary(gallery: GalleryRatings?, tally: MapTally?, map: String) -> GalleryRatings? {
        let galleryHas = gallery?.maps[map] != nil
        guard let tally, let f = tally.ratings, f.count > 0, !galleryHas || Double(tally.issued) > gallery?.issued ?? -.infinity else { return gallery }
        let figures = GalleryRatings.Map(mean: f.mean, score: f.score, count: f.count, weight: f.weight, stars: f.stars, rides: f.rides)
        return GalleryRatings(issued: Double(tally.issued), maps: [map: figures])
    }

    /// Tallies arrived or changed: what maps show is worked out again.
    func talliesChanged() { changed() }

    /// This rider's own stars for a map, if they've rated it.
    func myStars(for mapID: String) -> Int? { ownKey.flatMap { book.rating(by: $0, map: mapID)?.rating.stars } }

    /// Takes the gallery's summary (its signature already checked by the gallery's reader), if it's newer than the one
    /// held.
    func adopt(_ r: GalleryRatings) {
        guard r.issued > (gallery?.issued ?? -.infinity) else { return }
        gallery = r
        changed()
        let data = r.json.canonicalData
        let url = folder.appendingPathComponent("gallery.json")
        Task.detached(priority: .utility) { try? data.write(to: url, options: .atomic) }
    }

    // MARK: Rating

    /// After a saved ride: offers the stars if it was on a map a rider added and long enough (`RideProof.qualifies`),
    /// and counts it among the rider's rides on that map. `samples` is the ride's samples file as saved.
    func rideEnded(_ record: RideRecord, design: RouteDesign?, samples: Data?, demo: Bool = false) {
        guard let design, let mapID = MapLibrary.customMapID(of: design.id), !demo || LaunchFlags.rateDemo else { return }
        let proof = RideProof.of(distance: record.distance, duration: record.movingTime, lapLength: MapLap.of(design).length,
                                 samples: samples ?? Data(), at: Date())
        guard proof.qualifies else { return }
        if !demo {
            myRides[mapID, default: 0] += 1
            scheduleSave()
        }
        offer = Offer(ride: record.id, mapID: mapID, route: String(design.id.prefix { $0 != "@" }), mapName: design.name, proof: proof,
                      demo: demo)
    }

    /// The rider gives the map stars: signed and sent by `publish` (the node, while it runs: nil when it doesn't), or
    /// signed here with their key, to send when the node next runs; kept either way. Returns the signed rating (nil for
    /// a demo ride, or if it couldn't be taken).
    @discardableResult
    public func rate(_ stars: Int, identity: Identity?, publish: ((RatingMsg) -> Data?)? = nil) -> Data? {
        guard var o = offer, o.given == nil, (1...5).contains(stars) else { return nil }
        o.given = stars
        offer = o
        if o.demo {
            demoStars[o.mapID] = stars
            changed(o.mapID)
            return nil
        }
        guard let identity else { return nil }
        let m = RatingMsg(map: o.mapID, route: o.route, stars: stars, rides: max(myRides[o.mapID] ?? 1, 1), pow: identity.nonce, proof: o.proof)
        let sent = publish?(m)
        let raw = sent ?? PeerNode.signed(m, identity: identity)
        guard book.take(raw: raw, now: Date().timeIntervalSince1970) else { return nil }
        if sent == nil { unsent.insert(o.mapID) } else { unsent.remove(o.mapID) }
        changed(o.mapID)
        scheduleSave()
        return raw
    }

    /// When the node starts: each rating the rider gave while it was off is signed again by the node (`publish`), so it
    /// goes out as new and into the ledger's outbox too. It was never sent, so nobody holds the first signature. One
    /// whose ride is too old for a rating signed now to count (`RatingBook.maxProofAge`, with an hour's room) stays as
    /// it was signed, and goes out with the rider's other ratings (`toShare`): an archive server that hears it keeps it.
    func sendUnsent(publish: (RatingMsg) -> Data) {
        guard let own = ownKey, !unsent.isEmpty else { return }
        let now = Date().timeIntervalSince1970
        for map in unsent.sorted() {
            guard let e = book.rating(by: own, map: map), now - e.rating.proof.at < RatingBook.maxProofAge - 3_600 else { continue }
            book.take(raw: publish(e.rating), now: now)
        }
        unsent = []
        changed()
        scheduleSave()
    }

    // MARK: The network

    /// A rating from the network (its signature and contents checked by the node).
    func received(from key: Data, msg: RatingMsg, raw: Data, signed: Double) {
        guard book.take(RatingBook.Entry(key: key, signed: signed, rating: msg, raw: raw), now: Date().timeIntervalSince1970) else { return }
        changed(msg.map)
        scheduleSave()
    }

    /// Notes the riders the node can see (once a minute at most): how old and how busy each identity is, as seen here.
    func saw(_ peers: [PeerSnapshot]) {
        let now = Date().timeIntervalSince1970
        guard now - lastWitness >= Self.witnessEvery else { return }
        lastWitness = now
        var w = witness
        for p in peers where p.card?.role == .rider { w.saw(p.key, bot: p.card?.isBot == true, at: now) }
        guard w != witness else { return }
        witness = w
        changed()
        scheduleSave()
    }

    /// Signed ratings to hand on, with the hops each goes: when the node starts (`joining` false), the rider's own (sent
    /// as new) and a few others'; to a peer just linked, the rider's newest few and a couple of others'.
    func toShare(joining: Bool) -> [(raw: Data, hops: UInt8)] {
        let now = Date().timeIntervalSince1970
        let own = ownKey.map { book.ratings(by: $0) } ?? []
        var rng = SystemRandomNumberGenerator()
        let others = book.picks(joining ? Self.shareOthersOnJoin : Self.shareOthersOnStart, now: now, excluding: ownKey, using: &rng)
        return own.prefix(joining ? Self.shareOwnOnJoin : Self.shareOwnOnStart).map { ($0.raw, joining ? 0 : 3) } + others.map { ($0.raw, 0) }
    }

    /// What a map shows may have changed: one map's, or (nil) every map's.
    private func changed(_ map: String? = nil) {
        if let map { figures[map] = nil } else { figures.removeAll() }
        revision &+= 1
    }

    // MARK: Saving

    /// Saves a few seconds from now, at most once in that time, encoding off the main actor: ratings can arrive many a
    /// second.
    private func scheduleSave() {
        guard pendingSave == nil else { return }
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled else { return }
            self.pendingSave = nil
            let book = self.book, witness = self.witness, rides = self.myRides, unsent = self.unsent, folder = self.folder
            await Task.detached(priority: .utility) {
                for (name, data) in [("book.json", try? JSONEncoder().encode(book)), ("witness.json", try? JSONEncoder().encode(witness)),
                                     ("rides.json", try? JSONEncoder().encode(rides)), ("unsent.json", try? JSONEncoder().encode(unsent))] {
                    if let data { try? data.write(to: folder.appendingPathComponent(name), options: .atomic) }
                }
            }.value
        }
    }
}
