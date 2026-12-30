import Foundation
import BikarCore

// bikar ledger: what an archive server keeps for good (docs/ledger.md): its ledger folder, the day's tally, the day
// chain, and the totals for bikar.app.
//
//   bikar ledger status [--folder <dir>] [--network main|test] [--gallery live|none|<file>]
//       What a ledger folder holds: records by topic, writers, bytes, and the latest day record and who checked it.
//   bikar ledger tally --day yyyy-mm-dd [--folder …] [--sign] [--witness <witness.json>]
//       Adds a day up from the folder and prints its totals. With --sign, and this machine's key a tally key (the
//       maintainers' or the gallery's `tallies`), signs them, the day record and any attestations of others' days into
//       the folder, as a server does at 00:15 UTC. Not while a node is keeping the folder: it tallies by itself.
//   bikar ledger verify [--folder …] [--witness <witness.json>]
//       Checks every day chain (each day names the one before), counts each tally key's days again and compares their
//       roots, and lists the attestations. Exits 1 if a chain is broken or a tally record is forged.
//   bikar ledger publish [--folder …] --out ridden.json
//       The tally keys' latest totals as a small file for bikar.app (per map and course: riders, rides, laps, metres,
//       riders in the last 30 days; the day and whether it's attested), and the command that uploads it.
//   bikar ledger key
//       This machine's public key (the one `bikar node` and `--sign` sign with), for the gallery's `tallies`.
//   bikar ledger seed --network test [--riders 3] [--minutes 3] [--seed host:port,…]
//       Test riders, each with a ride and a best lap on one of Bikar's courses, recorded as the app records them and
//       offered to the archive servers they find, until two have taken them: for trying servers out end to end.
//
// --folder is a ledger folder: `bikar node`'s ~/.bikar/ledger by default, or Bikar Server's (its container's
// Application Support/Ledger), with the network's folder inside it (or the network's folder itself). The witness (how
// much each rider counts) is the one `bikar node` keeps in ~/.bikar/ratings (ratings-test on the test network).

func ledgerCommand(_ argv: [String]) -> Int32 {
    // Read strictly: a misspelt `--folder` or `--network` would sign into another ledger.
    let options: Options, network: String
    do {
        options = try Options(argv, values: ["--folder", "--network", "--gallery", "--trust", "--day", "--witness", "--out", "--identity", "--riders", "--minutes", "--seed"],
                              flags: ["--sign"], positional: 1)
        network = try options.network()
    } catch { return ledgerFail("\(error) (bikar ledger help)") }
    func value(_ name: String) -> String? { options[name] }
    func path(_ s: String) -> URL { URL(fileURLWithPath: (s as NSString).expandingTildeInPath) }
    let test = network == BikarNetwork.test
    let base = value("--folder").map(path) ?? LedgerFolder.defaultBase
    let folder = LedgerFolder.resolve(base, network: network)
    let extra = LedgerFolder.extraTrust(value("--trust"), test: test)
    func trust() -> TallyTrust { LedgerFolder.trust(value("--gallery"), extra: extra) }

    switch options.positional.first {
    case "status": return ledgerStatus(folder, trust: trust())
    case "tally":
        guard let s = value("--day"), let day = s == "today" ? LedgerDay.of(Date().timeIntervalSince1970) : LedgerDay.parse(s) else {
            return ledgerFail("bikar ledger tally --day yyyy-mm-dd [--sign]")
        }
        return ledgerTally(folder, day: day, sign: options.has("--sign"), trust: trust(), witness: LedgerFolder.witness(value("--witness").map(path), test: test),
                           network: network)
    case "verify":
        return ledgerVerify(folder, trust: trust(), witness: LedgerFolder.witness(value("--witness").map(path), test: test))
    case "publish":
        guard let out = value("--out").map(path) else { return ledgerFail("bikar ledger publish [--folder <dir>] --out ridden.json") }
        return ledgerPublish(folder, out: out, gallery: value("--gallery"), extra: extra)
    case "seed":
        guard test else { return ledgerFail("bikar ledger seed is for the test network only (--network test).") }
        let seeds = value("--seed").map { $0.split(separator: ",").compactMap { Endpoint(String($0)) } } ?? []
        return ledgerSeed(riders: Int(value("--riders") ?? "3") ?? 3, seeds: seeds, minutes: Double(value("--minutes") ?? "3") ?? 3)
    case "key":
        // Another identity file (an exported identity, as `bikar node` and Bikar Server keep theirs), or this machine's.
        let file = value("--identity").map(path)
        guard let id = file.map({ (try? Data(contentsOf: $0)).flatMap(Identity.init(exported:)) }) ?? operatorIdentity() else {
            return ledgerFail("\(file?.path ?? "") isn't an identity file.")
        }
        print(id.publicKey.hex)
        print("This machine's tally key (\(id.shortID)): `bikar node` and `bikar ledger tally --sign` sign with it.")
        print("To let it sign totals, the maintainer adds it to the gallery: bikar gallery tallies --add \(id.publicKey.hex), then bikar gallery publish.")
        return 0
    default:
        print("""
        bikar ledger: what archive servers keep for good (docs/ledger.md)
          status [--folder <dir>] [--network main|test]          what a ledger folder holds
          tally --day yyyy-mm-dd [--folder …] [--sign]           a day's totals; --sign writes them into the folder (a tally key only)
          verify [--folder …]                                    the day chains, their roots and attestations
          publish [--folder …] --out ridden.json                 the latest trusted totals for bikar.app
          key [--identity <file>]                                this machine's public key, for the gallery's tallies
          seed --network test [--riders 3] [--seed host:port,…]  test riders who write records, to try servers out
          (--folder defaults to ~/.bikar/ledger; --gallery live|none|<file> says whose tallies to trust; --witness <file>;
           on the test network, --trust <hex,…> trusts more tally keys)
        """)
        return options.positional.first == nil || options.positional.first == "help" ? 0 : 1
    }
}

func ledgerFail(_ s: String) -> Int32 {
    FileHandle.standardError.write(Data((s + "\n").utf8))
    return 1
}

/// Where ledgers live, and what to read them with.
enum LedgerFolder {
    static var defaultBase: URL { home.appendingPathComponent("ledger", isDirectory: true) }

    /// A folder holding `records.log` as it is, or the network's folder inside it.
    static func resolve(_ dir: URL, network: String) -> URL {
        FileManager.default.fileExists(atPath: dir.appendingPathComponent("records.log").path) ? dir : ArchiveLog.folder(base: dir, network: network)
    }

    /// Whose tally records to believe: the maintainers', and the gallery's `tallies` (live unless told otherwise),
    /// and on the test network any `--trust` keys (for trying servers out; never on the main network).
    static func trust(_ source: String?, extra: [String] = []) -> TallyTrust {
        TallyTrust(maintainers: ModerationBook.maintainerKeys, tallies: (gallery(source)?.tallies ?? []) + extra)
    }

    /// `--trust <hex,…>`: tally keys to believe besides the gallery's, on the test network only.
    static func extraTrust(_ value: String?, test: Bool) -> [String] {
        guard let value else { return [] }
        guard test else {
            FileHandle.standardError.write(Data("--trust is for the test network only: ignored.\n".utf8))
            return []
        }
        return value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { Data(hex: $0)?.count == 32 }
    }

    static func gallery(_ source: String?) -> MapGallery? {
        switch source ?? "live" {
        case "none": return nil
        case "live":
            let box = LockedBox<MapGallery?>(nil)
            let done = DispatchSemaphore(value: 0)
            Task.detached {
                let g = await GalleryFeed.fetch()
                box.withLock { $0 = g }
                done.signal()
            }
            let timedOut = done.wait(timeout: .now() + 40) == .timedOut
            let g = box.withLock { $0 }
            if timedOut || g == nil {
                FileHandle.standardError.write(Data("Couldn't read bikar.app's gallery: trusting the maintainers' keys only.\n".utf8))
            }
            return g
        case let file:
            let url = URL(fileURLWithPath: (file as NSString).expandingTildeInPath)
            guard let data = try? Data(contentsOf: url), let g = try? MapGallery.read(data, trusting: ModerationBook.maintainerKeys) else {
                FileHandle.standardError.write(Data("\(file) isn't a gallery this build trusts: trusting the maintainers' keys only.\n".utf8))
                return nil
            }
            return g
        }
    }

    /// What this machine has seen of riders (`bikar node` keeps it), or a file.
    static func witness(_ file: URL?, test: Bool) -> RatingWitness {
        let url = file ?? home.appendingPathComponent(test ? "ratings-test" : "ratings", isDirectory: true).appendingPathComponent("witness.json")
        guard let data = try? Data(contentsOf: url), let w = try? JSONDecoder().decode(RatingWitness.self, from: data) else {
            if file != nil { FileHandle.standardError.write(Data("Couldn't read the witness at \(url.path).\n".utf8)) }
            return RatingWitness()
        }
        return w
    }

    /// The folder's ledger: the newest record of each slot, each checked.
    static func load(_ folder: URL) -> (live: [LedgerRecord], fileBytes: Int)? {
        let (raws, bytes) = ArchiveLog.read(folder: folder)
        guard bytes > 0 else { return nil }
        return (LedgerRecord.live(raws), bytes)
    }
}

/// "1.2 MB".
private func size(_ n: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }

private func dayLine(_ s: LedgerSurvey, _ d: TallyRecord) -> String {
    guard case .day(let t) = d.msg else { return "" }
    let checks = s.attestations(of: d)
    let agreed = checks.filter(\.attest.agrees).map { Identity.shortID($0.record.writer) + (s.trust.trusts($0.record.writer) ? "" : " (not a tally key)") }
    let not = checks.filter { !$0.attest.agrees }.map { Identity.shortID($0.record.writer) }
    return "\(LedgerDay.name(t.day)) by \(Identity.shortID(d.writer))\(s.trust.trusts(d.writer) ? "" : " (not a tally key)"): "
        + "\(t.records) records counted, \(t.tallies) totals, id \(d.id.hex)"
        + (agreed.isEmpty ? "" : " · agreed by \(agreed.joined(separator: ", "))") + (not.isEmpty ? "" : " · disputed by \(not.joined(separator: ", "))")
        + (checks.isEmpty ? " · not checked by anyone yet" : "")
}

func ledgerStatus(_ folder: URL, trust: TallyTrust) -> Int32 {
    guard let (live, fileBytes) = LedgerFolder.load(folder) else { return ledgerFail("No ledger at \(folder.path).") }
    let s = LedgerSurvey(live.map(\.raw), trust: trust, verify: false)
    print("Ledger at \(folder.path)\(LedgerClaim.isTaken(folder) ? " (a node is keeping it now)" : "")")
    print("  \(s.records) records from \(s.writers) writers · \(size(s.bytes)) live · \(size(fileBytes)) on disk")
    for (t, n) in s.byTopic.sorted(by: { $0.key < $1.key }) { print("    \(LedgerSurvey.topicName(t)): \(n)") }
    print("  Tally keys trusted: \(trust.keys.count) (\(trust.keys.map(Identity.shortID).joined(separator: ", ")))")
    if let d = s.latestDay { print("  Latest day: " + dayLine(s, d)) } else { print("  No tally key has added a day up here yet.") }
    let untrusted = Set(s.days.filter { !trust.trusts($0.writer) }.map(\.writer))
    if !untrusted.isEmpty { print("  Day records by keys nobody trusts: \(untrusted.map(Identity.shortID).sorted().joined(separator: ", "))") }
    return 0
}

func ledgerTally(_ folder: URL, day: Int, sign: Bool, trust: TallyTrust, witness: RatingWitness, network: String) -> Int32 {
    guard let (live, _) = LedgerFolder.load(folder) else { return ledgerFail("No ledger at \(folder.path).") }
    let raws = live.map(\.raw)
    let r = LedgerTally.tally(raws, witness: witness, day: day, checkSignatures: false)
    print("\(LedgerDay.name(day)): \(r.counted.count) records counted · \(r.tallies.count) totals · root \(r.root.hex.prefix(16))… · totals \(r.totals.hex.prefix(16))…")
    if witness.keys.isEmpty { print("  (no witness: every rider counts for a twentieth, as a key first seen today does)") }
    printTotals(r.tallies)
    guard sign else { return 0 }

    let id = operatorIdentity()
    guard trust.trusts(id.publicKey) else {
        return ledgerFail("This machine's key (\(id.shortID)) isn't a tally key: nothing signed. `bikar ledger key` says how to add it.")
    }
    // Held until the records are in, so no server starts on the folder meanwhile.
    guard let claim = try? LedgerClaim(folder) else {
        return ledgerFail("A node is keeping \(folder.path) and tallies it by itself at 00:15 UTC. Stop it to sign here.")
    }
    defer { withExtendedLifetime(claim) {} }
    let now = Date().timeIntervalSince1970
    // A day's totals are signed once it's over (on the test network, any day, for trying servers out).
    guard LedgerDay.start(day + 1) <= now || network == BikarNetwork.test else {
        return ledgerFail("\(LedgerDay.name(day)) isn't over yet: its totals can be signed from 00:00 UTC the day after.")
    }
    let w = TallyDuty.work(records: raws, me: id.publicKey, trust: trust, now: now, witness: witness, day: day)
    guard !w.isEmpty else {
        print("Nothing to sign: \(id.shortID) has added \(LedgerDay.name(day)) (or a later day) up already, and checked the other keys' days.")
        return 0
    }
    let written: Int
    do { written = try LedgerSigning.write(w.records, to: folder, by: id, now: now) } catch { return ledgerFail("\(error)") }
    for a in w.attested { print("  checked \(Identity.shortID(a.signer))'s \(LedgerDay.name(a.day)): \(a.agrees ? "agrees" : "doesn't agree")") }
    print("Signed \(written) record(s) as \(id.shortID) into \(folder.path).")
    return 0
}

/// A day's course and map totals, map by map.
private func printTotals(_ tallies: [TallyMsg]) {
    var courses: [String: [CourseTally]] = [:], maps: [String: MapTally] = [:]
    var riders = 0
    for t in tallies {
        switch t {
        case .course(let c): courses[c.map, default: []].append(c)
        case .map(let m): maps[m.map] = m
        case .rider: riders += 1
        default: break
        }
    }
    for id in Set(courses.keys).union(maps.keys).sorted() {
        let m = maps[id]
        print(String(format: "  %@: %.2f riders (%d keys), %d rides, %d laps, %.0f km", RiddenSummary.mapName(id), m?.riders ?? 0, m?.keys ?? 0,
                     m?.rides ?? 0, m?.laps ?? 0, Double(m?.metres ?? 0) / 1000)
              + (m?.ratings.map { String(format: " · ★ %.2f from %d", $0.mean, $0.count) } ?? ""))
        for c in (courses[id] ?? []).sorted(by: { $0.riders > $1.riders }) {
            print(String(format: "    %@ (%@): %.2f riders, %d rides, %d laps, %.0f km, %.2f in the last 30 days",
                         RiddenSummary.courseName(map: id, course: c.course), c.version, c.riders, c.rides, c.laps, Double(c.metres) / 1000, c.riders30))
        }
    }
    if riders > 0 { print("  \(riders) rider(s) with race results") }
}

func ledgerVerify(_ folder: URL, trust: TallyTrust, witness: RatingWitness) -> Int32 {
    let (raws, _) = ArchiveLog.read(folder: folder)
    guard !raws.isEmpty else { return ledgerFail("No ledger at \(folder.path).") }
    let live = LedgerRecord.live(raws)
    let s = LedgerSurvey(live.map(\.raw), trust: trust, verify: false)
    // Forgeries are dropped by `live`: count the tally records that didn't open.
    let forged = LedgerSurvey(raws, trust: trust, verify: true).forged
    var broken = 0
    print("Ledger at \(folder.path): \(s.records) records, \(s.days.count) day records, \(s.attests.count) attestations")
    if forged > 0 { print("  \(forged) tally record(s) whose signature doesn't check out") }
    for (writer, links) in s.chains() {
        let ok = links.allSatisfy(\.holds)
        if !ok { broken += 1 }
        print("  \(Identity.shortID(writer))\(trust.trusts(writer) ? "" : " (not a tally key)"): \(links.count) day(s), "
              + (ok ? "the chain holds" : "the chain is broken"))
        for l in links where !l.holds { print("    \(LedgerDay.name(l.day)): \(l.problem ?? "")") }
    }
    // Each tally key's days counted again from this copy.
    let others = live.filter { $0.topic != GameTopic.tally.rawValue }
    for d in s.days where trust.trusts(d.writer) {
        guard case .day(let t) = d.msg else { continue }
        let r = LedgerTally.tally(live.map(\.raw), witness: witness, day: t.day, checkSignatures: false)
        let since = others.filter { Double($0.time) / 1000 >= LedgerDay.start(t.day + 1) }.count
        let rootSame = r.root.hex == t.root && r.counted.count == t.records
        var line = "  \(LedgerDay.name(t.day)) by \(Identity.shortID(d.writer)): "
        if rootSame {
            line += "the same \(t.records) records counted"
            line += r.totals.hex == t.totals ? ", and the same totals" : ", other totals (this witness weighs riders differently)"
        } else {
            line += "\(r.counted.count) records counted here, \(t.records) there"
            if since > 0 { line += " (\(since) record(s) here were replaced after that day, so it can't be counted again exactly)" }
        }
        let checks = s.attestations(of: d)
        if !checks.isEmpty {
            line += " · " + checks.map { "\(Identity.shortID($0.record.writer)) \($0.attest.agrees ? "agrees" : "disagrees")" }.joined(separator: ", ")
        }
        print(line)
    }
    return broken > 0 || forged > 0 ? 1 : 0
}

func ledgerPublish(_ folder: URL, out: URL, gallery source: String?, extra: [String]) -> Int32 {
    guard let (live, _) = LedgerFolder.load(folder) else { return ledgerFail("No ledger at \(folder.path).") }
    let g = LedgerFolder.gallery(source)
    let names = GalleryFeed.names(g)
    let routes = Dictionary((g?.maps ?? []).flatMap { m in m.routes.map { ("\(m.id):\($0.id)", $0.name) } }, uniquingKeysWith: { a, _ in a })
    let s = LedgerSurvey(live.map(\.raw), trust: TallyTrust(maintainers: ModerationBook.maintainerKeys, tallies: (g?.tallies ?? []) + extra),
                         verify: false)
    let summary = RiddenSummary(s, mapName: { names[$0] }, courseName: { routes["\($0):\($1)"] })
    guard summary.day != nil else { return ledgerFail("No tally key has added a day up in \(folder.path): nothing to publish.") }
    do { try summary.encoded().write(to: out, options: .atomic) } catch { return ledgerFail("Couldn't write \(out.path): \(error)") }
    print("\(out.path): \(summary.maps.count) map(s), \(summary.maps.map(\.courses.count).reduce(0, +)) course(s), "
          + "\(summary.day ?? "") by \(summary.signer ?? "?")\(summary.attested ? ", attested" : ", not attested yet")")
    print("To put it on bikar.app (from the folder it's in):")
    print("  hs filemanager upload \(out.lastPathComponent) bikar/app/ridden.json --account=<your-account>")
    return 0
}

/// Test riders who write records as the app does (`CourseLog`, `PeerNode.record`), linked until servers take them.
func ledgerSeed(riders n: Int, seeds: [Endpoint], minutes: Double) -> Int32 {
    let courses = MapLibrary.multiplayer
    guard !courses.isEmpty else { return ledgerFail("No courses in this build.") }
    let now = Date().timeIntervalSince1970
    final class Taken: @unchecked Sendable {
        let lock = NSLock()
        var by: [Data: Set<Data>] = [:]
        func add(_ ids: [Data], by server: Data) { lock.lock(); for id in ids { by[id, default: []].insert(server) }; lock.unlock() }
        func count(_ ids: [Data], copies: Int) -> Int { lock.lock(); defer { lock.unlock() }; return ids.filter { (by[$0]?.count ?? 0) >= copies }.count }
    }
    let taken = Taken()
    var nodes: [PeerNode] = [], written: [Data] = []
    print("Making \(n) test rider(s) (each a second or so of proof of work)…")
    for i in 0..<max(1, min(n, 50)) {
        let id = Identity.generate()
        var card = PeerCard.observer(name: "Ledger Test \(i + 1)", network: BikarNetwork.test, pow: id.nonce)
        card.role = .rider
        var cfg = PeerNode.Config()
        cfg.network = BikarNetwork.test
        cfg.relays = false
        cfg.seeds = seeds
        cfg.archive = LedgerRules.policy()
        guard let node = try? PeerNode(identity: id, card: card, config: cfg) else { return ledgerFail("Couldn't open a UDP socket") }
        node.onEvent = { e in if case .delivered(let ids, let by) = e { taken.add(ids, by: by) } }
        node.start()
        // A ride or a few on a course, as the rider's log counts them, then the record the app writes.
        let design = courses[(i * 7) % courses.count]
        let lap = MapLap.of(design).length
        var log = CourseLog()
        var msg: RiddenMsg?
        for r in 0...(i % 3) {
            let laps = 1 + (i + r) % 3, at = now - Double(600 * (r + 1))
            let proof = RideProof(distance: Double(laps) * lap, duration: Double(laps) * lap / 9, laps: laps,
                                  samples: Data((0..<32).map { _ in UInt8.random(in: 0...255) }).hex, at: at)
            msg = log.apply(ride: CourseRide(design: design, laps: laps, metres: Double(laps) * lap, proof: proof, date: Date(timeIntervalSince1970: at)))?.1 ?? msg
        }
        if let msg, let raw = node.record(msg) { written.append(GossipStore.id(of: raw)) }
        let best = LapMsg(map: design.id, lapTime: max(lap / 9, 60), at: now - 300, name: card.name, flag: "GB", category: "C", avgPower: 230)
        if let raw = node.publish(best, best: true) { written.append(GossipStore.id(of: raw)) }
        nodes.append(node)
        print("  \(card.name) (\(id.shortID)) on \(design.name): \(msg.map { "\($0.rides) ride(s), \($0.laps) lap(s)" } ?? "no ride")")
    }
    let end = Date().addingTimeInterval(minutes * 60)
    print("Offering \(written.count) record(s) to the archive servers they find (servers wait 10–90 s before taking them)…")
    while Date() < end {
        Thread.sleep(forTimeInterval: 5)
        let servers = Set(nodes.flatMap { $0.snapshot().peers.filter { $0.connected && $0.card?.role == .node }.map(\.key) }).count
        let one = taken.count(written, copies: 1), two = taken.count(written, copies: 2)
        print("  \(servers) server(s) linked · \(one) of \(written.count) taken by one · \(two) by two")
        if two == written.count { break }
    }
    for node in nodes { node.stop() }
    let two = taken.count(written, copies: 2)
    print(two == written.count ? "Every record is with two servers." : "\(two) of \(written.count) records reached two servers.")
    return two == written.count ? 0 : 1
}
