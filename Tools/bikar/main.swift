import CryptoKit
import Foundation
import BikarCore
@_spi(Simulation) import BikarNet

// bikar — command-line tools for the Bikar network.
//
//   bikar swarm [--riders 40] [--network test|main] [--maps lakeside,london] [--wkg 2.0-4.2] [--mix climber=2,pace=1]
//               [--every-category] [--women 0.3] [--ages 20-75] [--race] [--fill [24]] [--dht] [--no-lan] [--minutes 0]
//       Bots on real UDP sockets, run by the shared bot engine (Packages/BikarCore/Sources/BikarCore/Bots), the same as the Mac app's Bots pane.
//       Each has its own identity (kept in ~/.bikar/bots), card marked as a bot, style and W/kg, gender and age
//       band. They ride laps, draft, join group rides, with --race join the calendar's races (each its own
//       category's), and give the odd thumbs up. --every-category shares them evenly over the categories (with
//       2.0-4.6 W/kg unless --wkg says otherwise); --women is the share of women (0-1) and --ages the range of
//       racing ages. With --fill, also fills calendar races' empty places when someone is in the pen (FieldFill).
//       Found on your Wi-Fi (Bonjour) and, with --dht, on the Mainline DHT. Defaults to the test network.
//   bikar node [--port 6881] [--relay-kbps 256] [--no-ledger]
//       A volunteer node: stable DHT presence, relay for phones behind strict NATs, gossip spreader. It keeps every map
//       rating it hears in ~/.bikar/ratings, for `bikar gallery ratings` (Tools/bikar/RatingsCommands.swift), and is an
//       archive server: it keeps the ledger (docs/ledger.md) in ~/.bikar/ledger, copies other servers', and if its key
//       is a tally key (`bikar ledger key`), adds the day up at 00:15 UTC and checks other tally keys' days.
//   bikar scale [--riders 2000] [--seconds 60] [--maps 2]
//       Thousands of riders on an in-memory network: bandwidth per rider, links, and whether riders can see
//       the riders around them.
//   bikar maps                       Every map: lap, climbing, forks, banners, physics hash.
//   bikar map new|check|hash|pack|unpack|preview|sign|keygen|models|export …   Map files (.bikarwad, .bikarmap): see
//                                    Tools/bikar/MapCommands.swift (`bikar map help`).
//   bikar events [--hours 4] [--status live|<file>|off]
//       The public calendar, with each race's category race IDs, and the specials from bikar.app's status file
//       (live by default; a local status.json to try one out; off for the clock's calendar alone).
//   bikar status check|hidelist|network|map …   The status file's signed parts: see Tools/bikar/StatusCommands.swift.
//   bikar ledger status|tally|verify|publish|key|seed …   A ledger folder, its tallies, and ridden.json for bikar.app:
//                                    see Tools/bikar/LedgerCommands.swift (`bikar ledger help`).
//   bikar gallery review|add|remove|curator|countersign|tallies|publish|check|site|ratings …   bikar.app's map gallery
//                                    (gallery.json): see Tools/bikar/GalleryCommands.swift (`bikar gallery help`).
//   bikar code <mode> <map> <laps> <minutes-from-now> [A|B|C|D]    A private race code (for one category).
//   bikar keygen                     Makes the maintainers' moderation key (~/.bikar/maintainer.key). --force replaces it and keeps the old one beside it.
//   bikar hide --key <hex> [--name <name>] [--bar] [--note <text>]    Adds a rider to the signed hide list.
//   bikar hide --map <map ID>        Adds a map (its 64-hex ID) to the hide list: refused and taken off every phone.
//   bikar publish-hidelist [--seconds 120]   Joins the network and spreads the hide list.
//   bikar race-sim [--map london] [--mode scratch] [--km 20] [--cat C] [--bots 12] [--races 1] [--seed 1]
//                  [--people 3.0,2.8] [--trace]
//       Fill bots race each other (and scripted riders standing in for people, at those W/kg) with no network and
//       no screen, for tuning the race brain: each race's result and tactics, or with --races N the averages.

setvbuf(stdout, nil, _IOLBF, 0)
let args = Array(CommandLine.arguments.dropFirst())
func opt(_ name: String) -> String? { args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
func flag(_ name: String) -> Bool { args.contains(name) }
// BIKAR_HOME moves it (two nodes on one machine, each with its own identity and ledger).
let home = ProcessInfo.processInfo.environment["BIKAR_HOME"].map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
    ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".bikar")
// Keys live here: only this user may read the folder (and each key file, `writePrivate`).
try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
chmod(home.path, 0o700)

func fail(_ s: String) -> Never {
    FileHandle.standardError.write(Data((s + "\n").utf8))
    exit(1)
}

/// A clock the simulator can move by hand.
final class Clock: @unchecked Sendable { var t: Double = 1_000 }

// MARK: - swarm

/// Identities from `swarm-ids-<strength>.txt`, a file earlier versions kept (one per proof-of-work strength), reused for
/// bots so nobody waits for them to be made twice.
func oldSwarmIdentities() -> [Identity] {
    let file = home.appendingPathComponent("swarm-ids-\(Identity.powBits).txt")
    // Private keys, written by older versions readable by anyone: made this user's only. (The bots' own file,
    // `bots/bots.json`, is written that way from the start: `BotRoster.save`.)
    chmod(file.path, 0o600)
    return ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n")
        .compactMap { Data(base64Encoded: String($0)) }.compactMap(Identity.init(exported:))
}

/// This machine's operator ID: the short ID of `~/.bikar/node-identity`, made the first time. One that can't be read stops
/// the command, and a damaged one is moved aside (`IdentityFile`), never written over: it may be a tally key.
func operatorIdentity() -> Identity {
    do {
        let loaded = try IdentityFile.load(home.appendingPathComponent("node-identity"))
        if let aside = loaded.setAside {
            FileHandle.standardError.write(Data(("This machine's identity file was damaged. It's kept at \(aside.path), and a new identity (\(loaded.identity.shortID)) was made. "
                + "If the old one was a tally key, put a good copy back, or have the maintainer add the new key (`bikar ledger key`).\n").utf8))
        }
        return loaded.identity
    } catch { fail("\(error)") }
}

/// Bots on real UDP sockets, run by the shared bot engine (the same one as the Mac app's Bots pane).
func swarm() {
    var s = FleetSettings()
    s.count = min(Int(opt("--riders") ?? "40") ?? 40, FleetSettings.maxBots)
    s.network = opt("--network") == "main" ? BikarNetwork.main : BikarNetwork.test
    s.maps = (opt("--maps")?.split(separator: ",").map(String.init) ?? MapLibrary.multiplayerIDs).filter(MapLibrary.isMultiplayer)
    guard !s.maps.isEmpty else { fail("No such maps (riding with others uses \(MapLibrary.multiplayerIDs.joined(separator: ", ")))") }
    if flag("--every-category") {
        s.evenCategories = true
        s.wkgLow = FleetSettings.everyCategory.low
        s.wkgHigh = FleetSettings.everyCategory.high
    }
    if let w = opt("--wkg") {
        let parts = w.split(separator: "-").compactMap { Double($0) }
        guard parts.count == 2 else { fail("--wkg takes a range, e.g. 2.0-4.2") }
        s.wkgLow = parts[0]
        s.wkgHigh = parts[1]
    }
    if let mix = opt("--mix") {
        // e.g. climber=3,sprinter=1,pace=0
        for part in mix.split(separator: ",") {
            let kv = part.split(separator: "=")
            guard kv.count == 2, let style = BotStyle(rawValue: String(kv[0])), let w = Double(kv[1]) else { fail("--mix takes style=weight pairs, e.g. climber=3,pace=1") }
            s.mix[style.rawValue] = w
        }
    }
    if let w = opt("--women") {
        guard let share = Double(w), (0...1).contains(share) else { fail("--women takes a share from 0 to 1, e.g. 0.3") }
        s.womenShare = share
    }
    if let a = opt("--ages") {
        let parts = a.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, parts.allSatisfy(FleetSettings.ages.contains) else {
            fail("--ages takes a range of ages from \(FleetSettings.ages.lowerBound) to \(FleetSettings.ages.upperBound), e.g. 20-75")
        }
        s.ageLow = parts[0]
        s.ageHigh = parts[1]
    }
    s.racing = flag("--race")
    s.useDHT = flag("--dht")
    s.useLAN = !flag("--no-lan")
    let minutes = Double(opt("--minutes") ?? "0") ?? 0
    if s.network == BikarNetwork.main { print("⚠️  Riding on the MAIN network: real riders will see these bots (as bots).") }
    for m in s.mapIDs {
        let p = s.categoryPreview(map: m)
        print("\(MapLibrary.find(m)?.name ?? m): " + RiderCategory.allCases.map { "Cat \($0.rawValue) \(p[$0] ?? 0)" }.joined(separator: " · ")
              + (s.spreadsCategories ? " (shared evenly)" : " (about)"))
    }
    let ages = s.agePreview()
    print("Women \(s.women().filter { $0 }.count) of \(min(s.count, FleetSettings.maxBots)) · ages \(s.youngest)–\(s.oldest): "
          + AgeBand.allCases.map { "\($0.title) \(ages[$0] ?? 0)" }.joined(separator: " · ") + " (about)")
    let op = operatorIdentity().shortID
    var opts = BotEngine.Options(settings: s, operatorID: op, directory: home.appendingPathComponent("bots"), spare: oldSwarmIdentities())
    // --fill [N]: fill races' empty places as a server does (up to N fill bots at once, 24 by default).
    if flag("--fill") { opts.fill = .server(max: Int(opt("--fill") ?? "") ?? 24) }
    let engine = BotEngine(opts)
    engine.onLog = { print($0) }
    engine.start()
    var lastState = ""
    let started = Date()
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now() + 1, repeating: 1)
    var lastPrint = -100.0
    timer.setEventHandler {
        let st = engine.state
        if case .preparing(let what) = st, what != lastState { lastState = what; print(what + "…") }
        if case .failed(let why) = st { fail("Couldn't start the bots: \(why)") }
        let t = Date().timeIntervalSince(started)
        if case .running = st, t - lastPrint >= 10 {
            lastPrint = t
            let bots = engine.statuses()
            var by: [BotActivity: Int] = [:]
            for b in bots { by[b.activity, default: 0] += 1 }
            let doing = [BotActivity.freeRide, .group, .pen, .racing, .finished].compactMap { a in by[a].map { "\($0) \(a.rawValue.lowercased())" } }
            let links = bots.map(\.links).reduce(0, +) / max(bots.count, 1)
            print(String(format: "[%4.0fs] %d bots (operator %@) · %@ · avg %d links", t, bots.count, op, doing.joined(separator: ", "), links))
            // Who's racing which category's race.
            let racing = bots.filter { $0.activity == .racing || $0.activity == .pen || $0.activity == .finished }
            if !racing.isEmpty {
                let byRace = Dictionary(grouping: racing) { "\($0.event ?? "?") on \($0.mapName)" }
                for (race, list) in byRace.sorted(by: { $0.key < $1.key }) {
                    print("         \(race): " + list.sorted { ($0.place ?? 99) < ($1.place ?? 99) }
                        .map { "\($0.name) \($0.category)" + ($0.gender == .woman ? " W" : "") + ($0.ageBand.map { " \($0.title)" } ?? "")
                            + ($0.place.map { " P\($0)" } ?? "") }.joined(separator: ", "))
                }
            }
        }
        if minutes > 0 && t > minutes * 60 {
            engine.stop(wait: true)
            exit(0)
        }
    }
    timer.resume()
    // Each bot says goodbye. While their IDs are still being made there's nobody to tell, and waiting could take minutes.
    let stopping = whenStopped { engine.stop(wait: engine.state == .running) }
    withExtendedLifetime(stopping) { dispatchMain() }
}

// MARK: - scale

func scale() {
    let count = Int(opt("--riders") ?? "2000") ?? 2000
    let seconds = Double(opt("--seconds") ?? "60") ?? 60
    let mapCount = Int(opt("--maps") ?? "2") ?? 2
    guard NetSimulation.skipCrypto() else { fatalError("the scale test runs before anything opens a socket") }
    let clock = Clock()
    let q = DispatchQueue(label: "scale")
    let net = MemorySwitch(latency: 0.04, jitter: 0.02, loss: 0.01)
    let maps = Array(MapLibrary.multiplayer.prefix(mapCount))
    print("Scale test: \(count) riders, \(maps.count) maps, \(Int(seconds)) s simulated, 40 ms ± 20 ms latency, 1% loss.")
    var nodes: [(PeerNode, MemoryTransport, LapRider, MapLap, Double)] = []
    var seedEPs: [Endpoint] = []
    let gen = Date()
    for i in 0..<count {
        let t = net.makeTransport()
        t.now = { clock.t }
        let id = Identity.generate(bits: 2)
        var cfg = PeerNode.Config()
        cfg.network = BikarNetwork.test
        cfg.useDHT = false
        cfg.useLAN = false
        cfg.autoTick = false
        cfg.powBits = 2
        cfg.maxConnections = 40
        // Each rider starts knowing a few others (as the DHT would hand out).
        cfg.seeds = seedEPs.isEmpty ? [] : (0..<3).map { _ in seedEPs.randomElement()! }
        cfg.lapLength = { MapLap.of(index: Int($0)).map { Float($0.length) } }
        let m = MapLap.of(maps[i % maps.count])
        var c = PeerCard.observer(name: "r\(i)", network: BikarNetwork.test, pow: id.nonce)
        c.role = .rider
        let node = try! PeerNode(identity: id, card: c, config: cfg, transport: t, queue: q, clock: { clock.t }, wall: { clock.t })
        var r = LapRider()
        // Bunched like real riding: groups round the lap.
        let group = Double(Int.random(in: 0..<8))
        r.s = (group / 8 * m.length + Double.random(in: 0...120)).truncatingRemainder(dividingBy: m.length)
        nodes.append((node, t, r, m, Double.random(in: 2.4...3.6)))
        seedEPs.append(t.endpoint)
        if seedEPs.count > 200 { seedEPs.removeFirst() }
    }
    for n in nodes { n.0.start() }
    q.sync {}
    print(String(format: "Built in %.1f s. Running…", Date().timeIntervalSince(gen)))
    let wall = Date()
    var t = 0.0
    var nextReport = 10.0
    while t < seconds {
        clock.t += 0.05
        t += 0.05
        q.sync {
            net.deliver(upTo: clock.t)
            if Int(t * 20) % 2 == 0 {
                for i in nodes.indices {
                    var n = nodes[i]
                    n.2.step(n.3, power: n.4 * 75, mass: 84, dt: 0.1)
                    var st = RiderState()
                    st.map = UInt8(n.3.design.index)
                    st.s = Float(n.2.s)
                    st.progress = Float(n.2.progress(n.3))
                    st.speed = Float(n.2.speed)
                    st.lap = UInt16(clamping: max(n.2.lap, 0))
                    nodes[i] = n
                    n.0.setLocal(st)
                }
            }
            for n in nodes { n.0.tick() }
        }
        if t >= nextReport || t >= seconds {
            nextReport += 10
            q.sync {}
            var outB = 0, inB = 0, links = 0, maxOut = 0
            var visible = 0, nearby = 0, visibleClose = 0, close = 0, linkedClose = 0, knownClose = 0
            for n in nodes {
                let s = n.0.snapshot()
                outB += s.bytesOutPerSec; inB += s.bytesInPerSec; links += s.connected; maxOut = max(maxOut, s.bytesOutPerSec)
                let me = n.2.progress(n.3)
                let L = n.3.length
                let fresh = Set(s.peers.filter { $0.stateAge < 2.5 }.map(\.key))
                let linked = Set(s.peers.filter(\.connected).map(\.key))
                let known = Set(s.peers.map(\.key))
                for o in nodes where o.0 !== n.0 && o.3.design.id == n.3.design.id {
                    var g = abs(o.2.progress(o.3) - me).truncatingRemainder(dividingBy: L)
                    g = min(g, L - g)
                    if g < 400 {
                        nearby += 1
                        let seen = fresh.contains(o.0.identity.publicKey)
                        if seen { visible += 1 }
                        if g < 60 {
                            close += 1
                            if seen { visibleClose += 1 }
                            if linked.contains(o.0.identity.publicKey) { linkedClose += 1 }
                            if known.contains(o.0.identity.publicKey) { knownClose += 1 }
                        }
                    }
                }
            }
            let c = Double(nodes.count)
            print(String(format: "[sim %3.0fs, wall %4.0fs] avg out %.1f KB/s (max %.1f) · avg in %.1f KB/s · avg %.1f links · sees %.1f%% within 60 m, %.1f%% within 400 m",
                         t, Date().timeIntervalSince(wall), Double(outB) / c / 1024, Double(maxOut) / 1024, Double(inB) / c / 1024,
                         Double(links) / c, close > 0 ? Double(visibleClose) / Double(close) * 100 : 100,
                         nearby > 0 ? Double(visible) / Double(nearby) * 100 : 100))
            print(String(format: "            within 60 m: %.1f%% linked, %.1f%% known (card), avg %.1f riders within 60 m",
                         close > 0 ? Double(linkedClose) / Double(close) * 100 : 100, close > 0 ? Double(knownClose) / Double(close) * 100 : 100,
                         Double(close) / c))
        }
    }
}

// MARK: - maps, events, codes

func maps() {
    print("index  id           name               lap km  ascent  forks  banners                 hash")
    for d in MapLibrary.all {
        let m = MapLap.of(d)
        let banners = m.segments.map { "\($0.kind == .kom ? "KOM" : "S")@\(String(format: "%.1f", $0.end / 1000))" }.joined(separator: " ")
        print(String(format: "%5d  %-12@ %-18@ %6.2f  %5.0f m  %5d  %-22@  %@", d.index, d.id as NSString, d.name as NSString, m.length / 1000,
                     m.course.ascent, m.forks.count, banners as NSString, m.physicsHash as NSString))
    }
}

/// Puts the status file's specials on the calendar (`--status live|<file>|off`, live by default), waiting for it.
func loadSpecials(_ source: String) {
    guard source != "off" else { return }
    let done = DispatchSemaphore(value: 0)
    Task {
        print("specials: \(await SpecialsFeed.refresh(from: source))")
        done.signal()
    }
    done.wait()
}

func events() {
    let hours = Double(opt("--hours") ?? "4") ?? 4
    let n = Int(hours * 2)
    loadSpecials(opt("--status") ?? "live")
    let f = DateFormatter()
    f.dateFormat = "EEE HH:mm"
    for e in EventCalendar.events(around: Date(), before: 0, after: n) {
        print("\(f.string(from: e.start))\(e.special != nil ? "*" : " ") \(e.title.padding(toLength: 34, withPad: " ", startingAt: 0)) \(e.subtitle.padding(toLength: 36, withPad: " ", startingAt: 0)) \(e.raceID.hex.prefix(12))")
        // A race runs one race per category, each with its own ID.
        if e.splitsByCategory {
            print("            " + e.categoryRaces.map { "Cat \($0.category?.rawValue ?? "?") \($0.raceID.hex.prefix(12))" }.joined(separator: "  "))
        } else if e.mode == .chase {
            print("            one open race, head start by category")
        }
    }
}

func code() {
    let rest = args.dropFirst()
    guard rest.count >= 4, let mode = RideMode.allCases.first(where: { $0.title.lowercased().hasPrefix(rest[rest.startIndex].lowercased()) }),
          let map = MapLibrary.find(rest[rest.startIndex + 1]), let laps = Int(rest[rest.startIndex + 2]) else {
        fail("usage: bikar code <scratch|points|elimination|crit|chase|time|hill|group> <map-id> <laps> <minutes-from-now | ready | riders:N>")
    }
    // A code holds up to 63 laps (6 bits): more would quietly become 63.
    guard (0...63).contains(laps) else { fail("A race code holds 0 to 63 laps, not \(laps).") }
    let when = rest[rest.startIndex + 3].lowercased()
    let mins = Double(when) ?? 0
    // "ready": starts when everyone in the pen is ready; "riders:6": when six are in (or everyone's ready sooner).
    let waitFor: Int? = when == "ready" ? 0 : when.hasPrefix("riders:") ? Int(when.dropFirst(7)) : nil
    // 1 isn't a number of riders in a code: it marks a race its organiser starts (`PrivateCode.makeOrganiserStarts`),
    // which this code wouldn't carry the organiser for, so nobody could start it. And the code holds up to 63.
    if when.hasPrefix("riders:"), !(waitFor.map { (2...63).contains($0) } ?? false) {
        fail("riders:N takes 2 to 63 riders (\"ready\" waits for everyone in the pen to be ready).")
    }
    let start = waitFor != nil ? Date() : Date(timeIntervalSince1970: ((Date().timeIntervalSince1970 + mins * 60) / 60).rounded(.up) * 60)
    let c = PrivateCode.make(mode: mode, mapIndex: map.index, laps: laps, start: start, waitFor: waitFor)
    let starts = waitFor.map { $0 == 0 ? "when everyone's ready" : "when \($0) riders are in" } ?? start.formatted(date: .omitted, time: .shortened)
    print("\(c)  \(mode.title) · \(map.name) · \(laps) laps · starts \(starts)  bikar://race/\(c)")
}

// MARK: - moderation keys

let maintainerKeyFile = home.appendingPathComponent("maintainer.key")
let hideListFile = home.appendingPathComponent("hidelist.json")

func keygen() {
    let key: Curve25519.Signing.PrivateKey, kept: URL?
    do {
        let o = try Options(Array(args.dropFirst()), flags: ["--force"])
        if FileManager.default.fileExists(atPath: maintainerKeyFile.path) && !o.has("--force") {
            fail("\(maintainerKeyFile.path) already exists (use --force to replace it — every app build trusting the old key would stop trusting your lists).")
        }
        (key, kept) = try KeyFile.make(at: maintainerKeyFile, replacing: true)
    } catch { fail("\(error)") }
    if let kept { print("The old key:  \(kept.path)") }
    print("Private key: \(maintainerKeyFile.path) (keep it safe, never commit it)")
    print("Public key:  \(key.publicKey.rawRepresentation.hex)")
    print("Add the public key to ModerationBook.maintainerKeys in Packages/BikarCore/Sources/BikarCore/Multiplayer/Names.swift and ship a build.")
}

func loadMaintainer() -> Curve25519.Signing.PrivateKey {
    guard let hex = try? String(contentsOf: maintainerKeyFile, encoding: .utf8), let d = Data(hex: hex.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: d) else { fail("No maintainer key: run `bikar keygen` first.") }
    return key
}

func loadHideList() -> HideList? { (try? Data(contentsOf: hideListFile)).flatMap { JSONWire.decode(HideList.self, $0) } }

func hide() {
    do {
        let request = try HideRequest(Array(args.dropFirst()))
        let (list, bytes) = try request.add(to: hideListFile, by: Identity(privateKey: loadMaintainer(), nonce: 0))
        print("Hide list v\(list.version): \(list.entries.count) entries, \(list.maps?.count ?? 0) maps → \(hideListFile.path). Run `bikar publish-hidelist` to spread it.")
        if bytes > 8 * 1024 {
            print("  note: it's \(bytes) bytes, over the network's 8 KB for a hide list, so it can't travel between riders; the status file still carries it")
        }
    } catch { fail("\(error)") }
}

func publishHideList() {
    let seconds: Double
    do { seconds = try Options(Array(args.dropFirst()), values: ["--seconds"]).number("--seconds") ?? 120 } catch { fail("\(error)") }
    guard let list = loadHideList() else { fail("No hide list yet: use `bikar hide` first.") }
    guard list.isValid(trusting: [list.maintainer]) else { fail("The hide list's signature doesn't check out.") }
    guard list.maps == nil || list.mapsAreSigned else { fail("The hide list's maps signature doesn't check out.") }
    let id = Identity.generate()
    var c = PeerCard.observer(name: "Bikar moderation", network: BikarNetwork.main, pow: id.nonce)
    c.role = .node
    let node = try! PeerNode(identity: id, card: c, config: PeerNode.Config())
    node.start()
    print("Spreading hide list v\(list.version) for \(Int(seconds)) s…")
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        Thread.sleep(forTimeInterval: 15)
        node.publish(list)
        print("  sent to \(node.snapshot().connected) linked peers")
    }
    node.stop()
}

// MARK: - node

/// A volunteer node: a stable DHT presence, a relay for phones that can't reach each other directly, and a
/// spreader of gossip. Run it on a spare machine with a forwarded UDP port for best effect.
func volunteerNode() {
    // Read before anything joins the network: a misspelt `--network test` would put a trial node among real riders.
    let o: Options, network: String, port: Int, links: Int, kbps: Int, seeds: [Endpoint], clockAhead: Double, settleFor: Double
    do {
        o = try Options(Array(args.dropFirst()), values: ["--network", "--port", "--links", "--relay-kbps", "--seed", "--trust", "--tally-clock-ahead", "--tally-settle"],
                        flags: ["--no-ledger"])
        network = try o.network()
        port = try o.whole("--port", in: 0...65_535) ?? 0
        links = try o.whole("--links", in: 1...100_000) ?? 1000
        kbps = try o.whole("--relay-kbps", in: 0...10_000_000) ?? 1024
        seeds = try o.seeds()
        clockAhead = try o.number("--tally-clock-ahead") ?? 0
        settleFor = try o.number("--tally-settle") ?? 600
    } catch { fail("\(error)") }
    // One node to a folder: two would write over each other's records, and share an identity on the network.
    let ledgerFolder = ArchiveLog.folder(base: LedgerFolder.defaultBase, network: network)
    let claim: LedgerClaim
    do { claim = try LedgerClaim(ledgerFolder) } catch {
        fail("\(error). Stop that one first, or give this one a home of its own: BIKAR_HOME=~/.bikar-2 bikar node …")
    }
    // The machine's identity, made or brought up to today's proof of work (an older one's card would be refused).
    let id = operatorIdentity()
    var c = PeerCard.observer(name: "Bikar node \(id.shortID)", network: network, pow: id.nonce)
    c.role = .node
    c.node = "tool"
    var cfg = PeerNode.Config()
    cfg.network = network
    cfg.port = UInt16(port)
    cfg.maxConnections = links
    cfg.relays = true
    cfg.relayBudget = kbps * 1024 / 8
    cfg.cache = NetCacheStore.load("node.netCache")
    cfg.seeds = seeds
    cfg.lapLength = { MapLap.of(index: Int($0)).map { Float($0.length) } }
    // The ledger: an archive server keeping everyone's records, with the tally keys the gallery names exempt from the
    // usual allowance (they write a slot per course, map and rider).
    let test = network == BikarNetwork.test
    let extra = LedgerFolder.extraTrust(o["--trust"], test: test)
    let keys = TallyKeys(LedgerFolder.trust("none", extra: extra))
    let keepsLedger = !o.has("--no-ledger")
    if keepsLedger {
        cfg.archive = keys.policy()
        cfg.archives = true
        cfg.archiveDirectory = LedgerFolder.defaultBase
    }
    guard let node = try? PeerNode(identity: id, card: c, config: cfg) else { fail("Couldn't open the UDP port") }
    node.onCache = { NetCacheStore.save($0, "node.netCache") }
    // Every map rating it hears, and what it sees of riders, for `bikar gallery ratings` (RatingsCommands.swift); the
    // same witness weighs riders in the tally.
    let ratings = RatingsCollector(folder: network == BikarNetwork.main ? RatingsCollector.defaultFolder
                                   : home.appendingPathComponent("ratings-test", isDirectory: true))
    let authors = LockedBox<[String: String]>([:])
    // Test network only: a clock moved on (hours) so a day can be added up now, and how long to catch up first.
    let ahead = test ? clockAhead * 3600 : 0
    let settle = test ? settleFor : 600
    let ledger = keepsLedger ? LedgerServer(node: node, keys: keys, folder: ledgerFolder,
                                            witness: { ratings.snapshot.witness }, authors: { authors.withLock { $0 } }, settle: settle,
                                            clock: { Date().timeIntervalSince1970 + ahead }) : nil
    node.onEvent = { e in
        ratings.handle(e)
        ledger?.take(e)
    }
    node.start()
    print("Bikar node \(id.shortID) on \(network), UDP \(node.port).")
    var ledgerTick: DispatchSourceTimer?
    if let ledger {
        print("Keeping the ledger in \(ledgerFolder.path).")
        // The gallery says who else may sign totals, and whose maps are whose: now, then every hour.
        Task.detached {
            while true {
                if let g = await GalleryFeed.fetch() {
                    keys.trust = TallyTrust(maintainers: ModerationBook.maintainerKeys, tallies: g.tallies + extra)
                    authors.withLock { $0 = GalleryFeed.authors(g) }
                }
                let me = keys.trusts(id.publicKey)
                print("Tally keys: \(keys.trust.keys.count); this node's (\(id.shortID)) is \(me ? "one of them: it adds each day up at 00:15 UTC" : "not one: it keeps and copies records, and signs no totals").")
                try? await Task.sleep(for: .seconds(3600))
            }
        }
        let tick = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        tick.schedule(deadline: .now() + 5, repeating: 10)
        tick.setEventHandler { ledger.tick() }
        tick.resume()
        ledgerTick = tick
    }
    print("It relays for riders who can't link directly, so it must be reachable: forward UDP \(node.port) on your router to this machine.")
    print("Once it says \"reachable from the internet\", riders can use it, and `seedHosts` in BikarNetwork can name it.")
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now() + 15, repeating: 30)
    timer.setEventHandler {
        let s = node.snapshot()
        let riders = s.peers.filter { $0.card?.role == .rider && $0.stateAge < 30 }.count
        ratings.saw(s.peers)
        ratings.save()
        print(String(format: "%@ · %d linked · %d riders · carrying %d of %d · DHT %@ · relayed %d KB · %@ · %@", Date().formatted(date: .omitted, time: .standard), s.connected, riders,
                     s.relay.taken, s.relay.seats,
                     s.dht.bootstrapped ? "\(s.dht.nodes) nodes" : "joining", s.relayedBytes / 1024, s.publicEndpoint.map { "public \($0)" } ?? "public address unknown",
                     s.health.nat == .open ? "reachable from the internet" : "NOT reachable yet (forward the port)"))
        if let ledger { print("  " + ledgerLine(node.archiveStatus, ledger.status)) }
    }
    timer.resume()
    let stopping = whenStopped {
        ratings.save(all: true)
        node.stop()
    }
    withExtendedLifetime((stopping, claim, ledgerTick)) { dispatchMain() }
}

/// One line on the node's ledger for its log.
func ledgerLine(_ a: ArchiveStatus, _ t: LedgerServer.Status) -> String {
    var parts = ["ledger \(a.stored) records (\(a.writers) writers, \(a.diskBytes / 1024) KB on disk)", "\(a.archivePeers) archive server(s) linked",
                 "\(a.received) in, \(a.refused) refused, \(a.served) served"]
    if a.syncing { parts.append("catching up: \(a.syncInFlight) asked, \(a.syncPulled) pulled") }
    if a.busySent + a.busyReceived > 0 { parts.append("busy \(a.busySent) sent, \(a.busyReceived) heard") }
    if a.diskError { parts.append("CAN'T WRITE TO DISK") }
    if t.trusted {
        parts.append(t.settling ? "tally key, catching up first" : (t.lastDay.map { "tallied \(LedgerDay.name($0))" } ?? "tally key"))
        if !t.agreedBy.isEmpty { parts.append("agreed by \(t.agreedBy.joined(separator: ", "))") }
        if !t.disagreedBy.isEmpty { parts.append("disputed by \(t.disagreedBy.joined(separator: ", "))") }
        if let p = t.problem { parts.append(p) }
    }
    return parts.joined(separator: " · ")
}

// MARK: - doctor

/// Joins the network for half a minute and says what it finds: what kind of network this machine is on, whether
/// riders can be reached, and what to do if not. The first thing to run when riding with others isn't working.
func doctor() {
    let network = opt("--network") == "test" ? BikarNetwork.test : BikarNetwork.main
    let seconds = Double(opt("--seconds") ?? "40") ?? 40
    print("Checking the \(network) network for \(Int(seconds)) seconds…")
    let id = Identity.generate()
    var c = PeerCard.observer(name: "Bikar doctor", network: network, pow: id.nonce)
    c.role = .node
    var cfg = PeerNode.Config()
    cfg.network = network
    cfg.relays = false
    if let seeds = opt("--seed") { cfg.seeds = seeds.split(separator: ",").compactMap { Endpoint(String($0)) } }
    guard let node = try? PeerNode(identity: id, card: c, config: cfg) else { fail("Couldn't open a UDP socket") }
    node.start()
    let end = Date().addingTimeInterval(seconds)
    var last = ""
    while Date() < end {
        Thread.sleep(forTimeInterval: 5)
        let s = node.snapshot()
        let line = "  \(s.health.headline) · \(s.health.facts) · DHT \(s.dht.bootstrapped ? "\(s.dht.nodes) nodes" : "no answer yet")"
        if line != last { print(line); last = line }
    }
    let s = node.snapshot()
    let h = s.health
    print("")
    print("Result: \(h.headline)")
    print("  \(h.advice)")
    print("  Addresses: " + (s.publicEndpoint.map { "seen from outside as \($0)" } ?? "nobody has reported your address yet")
          + " · local " + (HostLookup.localEndpoints(port: node.port).map(\.description).joined(separator: ", ")))
    print("  IPv4 \(h.ipv4 ? "yes" : (h.gateway ? "through the carrier's gateway" : "no")) · IPv6 \(h.ipv6 ? "yes" : "no") · DHT \(h.dht ? "answers" : "no answer")")
    print("  Router: " + { switch h.nat {
        case .open: "open (riders can reach this machine unasked)"
        case .easy: "ordinary (links are made by both sides sending at once)"
        case .strict: "strict (a different port for every rider: links go through relays)"
        case .unknown: "not known (fewer than two riders or nodes reported your address)"
    } }())
    print("  Links: \(h.directLinks) direct, \(h.relayedLinks) through relays, \(h.anchors) relay(s) on hand, \(s.peers.count) peers known")
    node.stop()
    exit(h.state == .connected ? 0 : (h.isProblem ? 2 : 1))
}

// MARK: - race-sim

func raceSim() {
    let map = opt("--map") ?? "london"
    guard MapLibrary.find(map) != nil else { fail("No map \(map): try bikar maps") }
    let mode = RideMode.allCases.first { $0.title.lowercased().hasPrefix((opt("--mode") ?? "scratch").lowercased()) } ?? .scratch
    let km = Double(opt("--km") ?? "20") ?? 20
    let cat = RiderCategory(rawValue: (opt("--cat") ?? "C").uppercased()) ?? .c
    let bots = Int(opt("--bots") ?? "12") ?? 12
    let races = max(Int(opt("--races") ?? "1") ?? 1, 1)
    let seed = UInt64(opt("--seed") ?? "1") ?? 1
    let people = (opt("--people") ?? "").split(separator: ",").enumerated().compactMap { i, w in
        Double(w).map { RaceSim.Person(name: "Person \(i + 1)", wkg: $0) }
    }
    print("\(races) × \(mode.title) on \(map), \(km) km, Cat \(cat.rawValue): \(bots) bots\(people.isEmpty ? "" : " and \(people.count) people")")
    var attacks = 0, alone = 0, strongest = 0, groups = 0
    var tactics: [RaceTactic: Int] = [:]
    var personPlaces: [String: [Int]] = [:], personAlone: [String: Double] = [:]
    for i in 0..<races {
        let started = Date()
        let r = RaceSim.run(map: map, mode: mode, km: km, category: cat, seed: seed + UInt64(i), bots: bots, people: people,
                            trace: flag("--trace") ? { print("    " + $0) } : nil)
        attacks += r.attacks
        alone += r.wonAlone ? 1 : 0
        strongest += r.strongestWon ? 1 : 0
        groups += r.finishGroups
        for (k, v) in r.tactics { tactics[k, default: 0] += v }
        for f in r.finishers where f.isPerson { personPlaces[f.name, default: []].append(f.place) }
        for (k, v) in r.aloneSeconds { personAlone[k, default: 0] += v }
        if races == 1 {
            print("Race \(seed): \(Format.clock(r.seconds)) of racing, simulated in \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
            print(r.summary)
        } else {
            let w = r.finishers.first
            print("  race \(seed + UInt64(i)): won by \(w?.name ?? "-") (\(String(format: "%.2f", w?.wkg ?? 0)) W/kg\(w?.isPerson == true ? ", a person" : "")), \(r.attacks) attacks, \(r.finishGroups) groups\(r.wonAlone ? ", alone" : "")")
        }
    }
    if races > 1 {
        let n = Double(races)
        print(String(format: "Per race: %.1f attacks · %.1f groups at the finish · won alone %.0f%% · strongest bot won %.0f%%",
                     Double(attacks) / n, Double(groups) / n, Double(alone) / n * 100, Double(strongest) / n * 100))
        print("Tactics per race: " + tactics.sorted { $0.value > $1.value }.map { "\($0.key.rawValue) \(String(format: "%.1f", Double($0.value) / n))" }.joined(separator: ", "))
        for (name, places) in personPlaces.sorted(by: { $0.key < $1.key }) {
            let avg = Double(places.reduce(0, +)) / Double(places.count)
            print(String(format: "%@: average place %.1f, best %d, worst %d, alone %.0f s a race", name, avg, places.min() ?? 0, places.max() ?? 0, (personAlone[name] ?? 0) / n))
        }
    }
}

// MARK: - main

switch args.first {
case "swarm": swarm()
case "node": volunteerNode()
case "doctor": doctor()
case "scale": scale()
case "maps": maps()
case "map": exit(mapCommand(Array(args.dropFirst())))
case "events": events()
case "status": exit(statusCommand(Array(args.dropFirst())))
case "gallery": exit(galleryCommand(Array(args.dropFirst())))
case "ledger": exit(ledgerCommand(Array(args.dropFirst())))
case "code": code()
case "keygen": keygen()
case "hide": hide()
case "publish-hidelist": publishHideList()
case "race-sim": raceSim()
default:
    print("""
    bikar — tools for the Bikar network
      swarm [--riders 40] [--network test|main] [--maps a,b] [--wkg 2.0-4.2] [--mix climber=2,...] [--every-category] [--women 0.3] [--ages 20-75] [--race] [--fill [24]] [--dht] [--no-lan] [--minutes N]
      node [--port 6881] [--network main|test] [--relay-kbps 1024] [--seed host:port,…] [--no-ledger]   a volunteer relay, meeting point and archive server
      ledger status | tally --day yyyy-mm-dd [--sign] | verify | publish --out ridden.json | key   the ledger (bikar ledger help)
      doctor [--network main|test] [--seconds 40] [--seed host:port,…]   check this machine's connection to the network
      scale [--riders 2000] [--seconds 60] [--maps 2]
      maps | events [--hours 4] | code <mode> <map> <laps> <minutes> [A|B|C|D]
      map export <dir> | map check <file> | map hash <file> | map sign <file> --key <file> | map pack/unpack   (bikar map help)
      gallery review | add <map> | publish | check | curator | countersign | site   bikar.app's map gallery (bikar gallery help)
      keygen | hide --key <hex> [--name n] [--bar] [--note t] | hide --map <map ID> | publish-hidelist [--seconds 120]
      race-sim [--map london] [--mode scratch] [--km 20] [--cat C] [--bots 12] [--races 1] [--seed 1] [--people 3.0,2.8]
    """)
}
