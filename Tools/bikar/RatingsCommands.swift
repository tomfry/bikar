import CryptoKit
import Foundation
import BikarCore

// bikar gallery ratings — adds up the map ratings riders have given, and signs the summary for gallery.json.
//
//   bikar gallery ratings [--gallery website/hubspot/app/gallery.json] [--key <key file>] [--listen <minutes>]
//                         [--network main|test] [--folder ~/.bikar/ratings] [--add <book.json>]…
//       Ratings (topic 8; docs/protocol.md section 7.5) are kept in --folder: every one heard (book.json) and what this
//       machine has seen of riders' identities (witness.json), which decides how much each counts (`RatingWeight`).
//       `bikar node` fills the same folder as it runs; --listen joins the network as an observer for that long first;
//       --add takes the ratings in another book (a phone's, or another node's). Then each map in gallery.json's `maps`
//       is added up (its author's own rating left out) and printed. With --key (64 hex characters of an Ed25519 private
//       key: a tally key the gallery's `tallies` names, or the maintainer's), the summary is signed and written into
//       the gallery file as `ratings`, leaving the rest of the file, and the index's signature, as they are.

/// What a tally node keeps between runs: every rating heard, and what it has seen of riders' identities.
final class RatingsCollector: @unchecked Sendable {
    let folder: URL
    private let lock = NSLock()
    private var book: RatingBook
    private var witness: RatingWitness
    /// What has changed since it was last saved, and when the witness was.
    private var bookDirty = false
    private var witnessDirty = false
    private var witnessSavedAt = Date.distantPast

    static var defaultFolder: URL { home.appendingPathComponent("ratings", isDirectory: true) }

    init(folder: URL = RatingsCollector.defaultFolder) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func load<T: Decodable>(_ name: String) -> T? {
            (try? Data(contentsOf: folder.appendingPathComponent(name))).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
        }
        // A tally node hears everyone: room for far more than a phone keeps.
        var b: RatingBook = load("book.json") ?? RatingBook()
        b.maxEntries = 100_000
        b.workBits = RatingBook.defaultWorkBits
        b.prune(now: Date().timeIntervalSince1970)
        book = b
        var w: RatingWitness = load("witness.json") ?? RatingWitness()
        w.maxKeys = 200_000
        witness = w
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    var snapshot: (book: RatingBook, witness: RatingWitness) { locked { (book, witness) } }

    /// Takes the node's ratings as they arrive. (The node's other events aren't this collector's business.)
    func attach(to node: PeerNode) {
        node.onEvent = { [weak self] e in self?.handle(e) }
    }

    /// One of a node's events: a rating is taken, anything else ignored (for a node whose events go elsewhere too).
    func handle(_ e: NetEvent) {
        guard case .rating(let from, let m, let raw, let time) = e else { return }
        take(RatingBook.Entry(key: from, signed: time, rating: m, raw: raw))
    }

    @discardableResult
    func take(_ e: RatingBook.Entry) -> Bool {
        locked {
            let taken = book.take(e, now: Date().timeIntervalSince1970)
            bookDirty = bookDirty || taken
            return taken
        }
    }

    /// Every rating in another saved book that this one takes (signatures checked again: it came from elsewhere).
    func add(bookAt url: URL) throws -> Int {
        let other = try JSONDecoder().decode(RatingBook.self, from: Data(contentsOf: url))
        return other.entries.filter { e in RatingBook.open(e.raw).map { take($0) } ?? false }.count
    }

    /// The riders the node can see now.
    func saw(_ peers: [PeerSnapshot]) {
        let now = Date().timeIntervalSince1970
        locked {
            for p in peers where p.card?.role == .rider {
                if witness.note(p.key, bot: p.card?.isBot == true, at: now) { witnessDirty = true }
            }
        }
    }

    /// Saves what has changed: the ratings straight away, what it has seen of riders every ten minutes, or now with `all`
    /// (on stopping). What couldn't be written is tried again next time.
    func save(all: Bool = false) {
        func write<T: Encodable>(_ value: T, _ name: String) -> Bool {
            (try? writePrivate(JSONEncoder().encode(value), to: folder.appendingPathComponent(name))) != nil
        }
        let b: RatingBook? = locked {
            defer { bookDirty = false }
            return bookDirty ? book : nil
        }
        if let b, !write(b, "book.json") { locked { bookDirty = true } }
        let w: RatingWitness? = locked {
            guard witnessDirty, all || Date().timeIntervalSince(witnessSavedAt) >= RatingWitness.savedEvery else { return nil }
            witnessDirty = false
            witnessSavedAt = Date()
            return witness
        }
        if let w, !write(w, "witness.json") { locked { witnessDirty = true } }
    }
}

func galleryRatingsCommand(_ args: [String]) -> Int32 {
    func value(_ name: String) -> String? { args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
    func path(_ s: String) -> URL { URL(fileURLWithPath: (s as NSString).expandingTildeInPath) }
    let known: Set<String> = ["--gallery", "--key", "--listen", "--network", "--folder", "--add"]
    for a in args where a.hasPrefix("--") && !known.contains(a) {
        FileHandle.standardError.write(Data("Unknown option \(a). bikar gallery ratings [--gallery <file>] [--key <file>] [--listen <minutes>] [--network main|test] [--folder <dir>] [--add <book.json>]\n".utf8))
        return 1
    }
    let collector = RatingsCollector(folder: value("--folder").map(path) ?? RatingsCollector.defaultFolder)

    // Others' books, then the network.
    for (i, a) in args.enumerated() where a == "--add" && i + 1 < args.count {
        do { print("\(try collector.add(bookAt: path(args[i + 1]))) rating(s) taken from \(args[i + 1])") } catch {
            FileHandle.standardError.write(Data("Couldn't read \(args[i + 1]): \(error)\n".utf8))
            return 1
        }
    }
    if let m = value("--listen").flatMap(Double.init), m > 0 {
        let network = value("--network") == "test" ? BikarNetwork.test : BikarNetwork.main
        let id = operatorIdentity()
        var c = PeerCard.observer(name: "Bikar ratings \(id.shortID)", network: network, pow: id.nonce)
        c.role = .observer
        var cfg = PeerNode.Config()
        cfg.network = network
        cfg.relays = false
        guard let node = try? PeerNode(identity: id, card: c, config: cfg) else { fail("Couldn't open a UDP socket") }
        collector.attach(to: node)
        node.start()
        print("Listening for ratings on \(network) for \(Int(m)) min…")
        let end = Date().addingTimeInterval(m * 60)
        while Date() < end {
            Thread.sleep(forTimeInterval: min(30, max(end.timeIntervalSinceNow, 0.1)))
            let s = node.snapshot()
            collector.saw(s.peers)
            collector.save()
            print("  \(s.connected) linked · \(collector.snapshot.book.count) ratings held")
        }
        node.stop()
    }
    collector.save(all: true)

    // The gallery's maps, and their authors (whose own ratings don't count).
    let galleryPath = value("--gallery") ?? "website/hubspot/app/gallery.json"
    let galleryURL = path(galleryPath)
    let text = (try? String(contentsOf: galleryURL, encoding: .utf8))
    let entries = text.flatMap { try? JSONEdit.array(at: ["maps"], in: $0) } ?? []
    var names: [String: String] = [:], authors: [String: String] = [:]
    for e in entries {
        guard let id = (e["id"] as? String)?.lowercased(), CustomMapNet.isMapID(id) else { continue }
        names[id] = e["name"] as? String ?? id
        if let key = (e["author"] as? [String: Any])?["key"] as? String { authors[id] = key.lowercased() }
    }
    let (book, witness) = collector.snapshot
    let now = Date().timeIntervalSince1970
    let summary = RatingTally.summary(book, maps: Set(names.keys), issued: now, authors: authors) { witness.weight(of: $0, now: now) }
    print("\(book.count) ratings held, of \(book.maps.count) map(s); \(witness.keys.count) riders seen.")
    if text == nil { print("No gallery file at \(galleryURL.path): nothing to add up (pass --gallery).") }
    for (id, name) in names.sorted(by: { $0.value < $1.value }) {
        guard let m = summary.maps[id] else {
            print("  \(name) (\(id.prefix(12))): not rated yet")
            continue
        }
        print(String(format: "  %@ (%@): ★ %.2f · score %.2f · %d rider(s), weight %.2f · %d ride(s) · %@", name, String(id.prefix(12)), m.mean,
                     m.score, m.count, m.weight, m.rides, m.stars.map(String.init).joined(separator: "/")))
    }

    guard let keyFile = value("--key") else {
        print("Not signed (no --key): gallery.json is unchanged.")
        return 0
    }
    guard let text else { fail("--key writes into the gallery file, and there's none at \(galleryURL.path).") }
    guard let hex = try? String(contentsOf: path(keyFile), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
          let raw = Data(hex: hex), raw.count == 32, let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
        fail("\(keyFile) isn't a key file (64 hex characters).")
    }
    let signed = summary.signed(by: Identity(privateKey: key, nonce: 0))
    do {
        let out = try JSONEdit.setting(["ratings"], to: Data(signed.json.canonicalData), in: text)
        try Data(out.utf8).write(to: galleryURL, options: .atomic)
    } catch { fail("Couldn't write \(galleryURL.path): \(error)") }
    let trusted = ModerationBook.maintainerKeys.contains(signed.by)
        || ((try? JSONEdit.value(at: ["tallies"], in: text))?.contains(signed.by) ?? false)
    print("ratings: \(signed.maps.count) map(s), issued \(Int(signed.issued)), signed by \(Identity.shortID(Data(hex: signed.by) ?? Data())) → \(galleryURL.path)"
          + (trusted ? "" : " (NOT a maintainer key, nor one in the gallery's tallies: apps ignore it)"))
    return 0
}
