import CryptoKit
import Foundation
import BikarCore

// bikar status — the signed parts of bikar.app's status file (docs/status-file.md), and a check of the whole thing.
//
//   bikar status check <status.json>
//       The specials as the calendar will ride them, and whether each signed part checks out.
//   bikar status hidelist <status.json>
//       Puts the hide list (~/.bikar/hidelist.json, from `bikar hide`) in the file as `hideList`.
//   bikar status network <status.json> [--routers host:port,…] [--nodes host:port,…]
//       Signs a new list of extra places to start finding riders (DHT routers, `bikar node`s) with the maintainer key
//       and puts it in the file as `network.start`. Both empty: a signed empty list, which adds nothing.
//   bikar status map <status.json> <file.bikarmap> --url <https://…> [--index route=128,…]
//       Offers a map: checks it's countersigned by the maintainer key and that the app can take it, then adds (or
//       replaces) it in `maps`. --index gives routes their network numbers (128 to 255, never reused).
//
// Each command changes only the part it writes; the rest of the file keeps its text and layout. Upload the file
// afterwards (`hs filemanager upload app/status.json bikar/app/status.json --account=<your-account>`, from
// website/hubspot: bikar.app's repository, checked out at website/).

func statusCommand(_ args: [String]) -> Int32 {
    var positional: [String] = [], options: [String: String] = [:]
    var i = 0
    while i < args.count {
        if args[i].hasPrefix("--"), i + 1 < args.count { options[args[i]] = args[i + 1]; i += 2 } else { positional.append(args[i]); i += 1 }
    }
    let usage = """
        usage: bikar status check <status.json>
               bikar status hidelist <status.json>
               bikar status network <status.json> [--routers host:port,…] [--nodes host:port,…]
               bikar status map <status.json> <file.bikarmap> --url <https://…> [--index route=128,…]
        """
    guard positional.count >= 2 else { return statusFail(usage) }
    let file = URL(fileURLWithPath: (positional[1] as NSString).expandingTildeInPath)
    guard let text = try? String(contentsOf: file, encoding: .utf8) else { return statusFail("Can't read \(file.path).") }
    do {
        switch positional[0] {
        case "check":
            return try statusCheck(text)
        case "hidelist":
            guard let list = loadHideList() else { return statusFail("No hide list yet: use `bikar hide` first.") }
            guard list.isValid(trusting: [list.maintainer]) else { return statusFail("The hide list's signature doesn't check out.") }
            try write(try JSONEdit.setting(["hideList"], to: JSONWire.encode(list), in: text), to: file)
            print("hideList: v\(list.version), \(list.entries.count) entries, \(list.maps?.count ?? 0) maps → \(file.path)")
            warnUntrusted(list.maintainer)
        case "network":
            // A misspelt option (`--router`) would otherwise sign a list without what it meant to add.
            let known: Set<String> = ["--routers", "--nodes"]
            if let odd = options.keys.sorted().first(where: { !known.contains($0) }) ?? positional.dropFirst(2).first {
                return statusFail("bikar status network: \"\(odd)\" isn't an option it takes (nothing written).\n\(usage)")
            }
            let key = loadMaintainer()
            let routers = list(options["--routers"]), nodes = list(options["--nodes"])
            for s in routers + nodes where !NetworkStart.isHostPort(s) { return statusFail("\"\(s)\" isn't host:port.") }
            let current = (try? JSONEdit.value(at: ["network", "start", "version"], in: text)).flatMap { Int($0) } ?? 0
            let identity = Identity(privateKey: key, nonce: 0)
            let start = NetworkStart.signed(version: current + 1, routers: routers, nodes: nodes, by: identity)
            try write(try JSONEdit.setting(["network", "start"], to: JSONWire.encode(start), in: text), to: file)
            print("network.start: v\(start.version), \(routers.count) router(s), \(nodes.count) node(s), signed by \(Identity.shortID(identity.publicKey)) → \(file.path)")
            warnUntrusted(identity.publicKey.hex)
        case "map":
            guard positional.count >= 3, let s = options["--url"], let url = URL(string: s), url.scheme == "https" else { return statusFail(usage) }
            let data = try Data(contentsOf: URL(fileURLWithPath: (positional[2] as NSString).expandingTildeInPath))
            let pkg = try MapPackage.decode(data)
            var indexes: [String: Int] = [:]
            for pair in list(options["--index"]) {
                let kv = pair.split(separator: "=")
                guard kv.count == 2, let n = Int(kv[1]), MapLibrary.downloadIndexes.contains(n) else {
                    return statusFail("--index takes route=number pairs, numbers \(MapLibrary.downloadIndexes.lowerBound) to \(MapLibrary.downloadIndexes.upperBound).")
                }
                indexes[String(kv[0])] = n
            }
            let offer = MapOffer(id: pkg.contentID, url: url, indexes: indexes)
            let maintainer = Identity(privateKey: loadMaintainer(), nonce: 0).publicKey.hex
            let checked: MapDownload.Checked
            do { checked = try MapDownload.check(data, offer: offer, trusting: [maintainer]) } catch {
                return statusFail("The app wouldn't take this map: \(error)")
            }
            let routes = checked.designs.map { String($0.id.prefix { $0 != "@" }) }
            for r in indexes.keys where !routes.contains(r) { return statusFail("The map has no route \"\(r)\" (it has \(routes.joined(separator: ", ")))." ) }
            // Keep the other offers, and every number they use, apart from this map's own entry.
            var entries = (try? JSONEdit.array(at: ["maps"], in: text)) ?? []
            entries.removeAll { ($0["id"] as? String)?.lowercased() == offer.id }
            let taken = entries.flatMap { (($0["indexes"] as? [String: Int]) ?? [:]).values }
            for (r, n) in indexes where taken.contains(n) { return statusFail("\(n) (for \(r)) is already another map's number; numbers are never reused.") }
            var entry: [String: Any] = ["id": offer.id, "url": url.absoluteString]
            if !indexes.isEmpty { entry["indexes"] = indexes }
            entries.append(entry)
            let json = try JSONSerialization.data(withJSONObject: entries, options: [.sortedKeys, .withoutEscapingSlashes])
            try write(try JSONEdit.setting(["maps"], to: json, in: text), to: file)
            print("maps: \(checked.file.name), \(routes.count) route(s): \(routes.map { r in indexes[r].map { "\(r) #\($0)" } ?? "\(r) (solo only)" }.joined(separator: ", "))")
            print("    id \(offer.id)")
            print("    upload the map to \(url.absoluteString) before the file")
            warnUntrusted(maintainer)
        default:
            return statusFail(usage)
        }
    } catch {
        return statusFail("\(error)")
    }
    return 0
}

private func statusFail(_ s: String) -> Int32 {
    FileHandle.standardError.write(Data((s + "\n").utf8))
    return 1
}

private func list(_ s: String?) -> [String] {
    (s ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
}

private func write(_ text: String, to file: URL) throws {
    // It must still be JSON the app can read.
    guard (try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil else { throw MapExportError("the edited file isn't JSON (nothing written)") }
    try text.write(to: file, atomically: true, encoding: .utf8)
}

private func warnUntrusted(_ key: String) {
    if !ModerationBook.maintainerKeys.contains(key) {
        print("    note: this build doesn't list \(Identity.shortID(Data(hex: key) ?? Data())) in ModerationBook.maintainerKeys, so apps built from it ignore what it signs")
    }
}

private func statusCheck(_ text: String) throws -> Int32 {
    let data = Data(text.utf8)
    guard let (specials, problems) = SpecialsFeed.read(data) else { return statusFail("Not a status file (format bikar-status, version 1).") }
    let f = DateFormatter()
    f.dateFormat = "EEE d MMM HH:mm zzz"
    print("specials: \(specials.count)")
    for s in specials {
        if let r = s.resolved {
            let e = r.event
            print("  \(f.string(from: s.start))  \(s.title)  ·  \(e.mode.title) · \(e.subtitle)  race \(e.raceID.hex.prefix(12))")
        } else {
            print("  \(f.string(from: s.start))  \(s.title)  ·  map \"\(s.mapID)\" isn't built in: only apps that have downloaded it ride this")
        }
    }
    for p in problems { print("  problem: \(p)") }
    let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    if let h = root["hideList"] {
        let list = (try? JSONSerialization.data(withJSONObject: h)).flatMap { JSONWire.decode(HideList.self, $0) }
        report("hideList", list.map { "v\($0.version), \($0.entries.count) entries, \($0.maps?.count ?? 0) maps" + ($0.maps == nil ? "" : $0.mapsAreSigned ? " (maps signed)" : " (maps signature DOESN'T CHECK OUT: apps ignore the maps)") },
               list?.maintainer, list?.isValid(trusting: [list?.maintainer ?? ""]))
    }
    if let s = (root["network"] as? [String: Any])?["start"] {
        let start = (try? JSONSerialization.data(withJSONObject: s)).flatMap { JSONWire.decode(NetworkStart.self, $0) }
        report("network.start", start.map { "v\($0.version), routers \($0.routers), nodes \($0.nodes)" }, start?.maintainer, start?.isValid(trusting: [start?.maintainer ?? ""]))
    }
    if let maps = root["maps"] as? [[String: Any]] {
        print("maps: \(maps.count) (each is checked when an app downloads it; `bikar status map` checks one before it goes in)")
        for m in maps { print("  \((m["id"] as? String)?.prefix(12) ?? "?")…  \(m["url"] as? String ?? "?")  \(m["indexes"] ?? [:])") }
    }
    return 0
}

private func report(_ name: String, _ summary: String?, _ key: String?, _ valid: Bool?) {
    guard let summary, let key else { print("\(name): unreadable"); return }
    let trusted = ModerationBook.maintainerKeys.contains(key)
    print("\(name): \(summary); signature \(valid == true ? "checks out" : "DOESN'T CHECK OUT") by \(Identity.shortID(Data(hex: key) ?? Data()))"
          + (trusted ? " (a maintainer key in this build)" : " (NOT a maintainer key in this build: apps ignore it)"))
}
