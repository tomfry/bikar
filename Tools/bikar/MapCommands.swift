import CryptoKit
import Foundation
import BikarCore

// bikar map — map files: `.bikarwad` (format 2, a zip of the map's folder: AGENTS.md) and `.bikarmap` (format 1,
// docs/map-format.md). Every command that takes a map takes a map's folder, a .bikarwad or a .bikarmap.
//
//   bikar map new <id> [--in <dir>]           A working one-route map to start from (a loop, a climb and a sprint),
//                                             as the folder <id>/.
//   bikar map from-gpx <file.gpx> <folder> [options]   A whole map from a GPX track, with real heights and OpenStreetMap
//                                             (Tools/bikar/FromGPXCommand.swift; `bikar map from-gpx help`).
//   bikar map check <map> [--bundled]         Validates a map and prints its routes, laps, files and hashes.
//   bikar map check --packs [--resources <Content>]
//       Bikar's own maps as they stand in Content/Maps, whose map.json are their source (the tools in Content/tools
//       write them): maps.json, every pack's folder checked as anyone's map is, each map.json laid out as Bikar writes
//       it, and every route's id, network number and physics hash.
//   bikar map hash <map>                      The map's ID, and what it's the hash of.
//   bikar map pack <dir> [<file>]             A folder as a .bikarwad (beside it, named after it), its files as they are;
//                                             or, for a format 1 map.json, a .bikarmap (re-saved canonically).
//   bikar map unpack <file> <dir> [--pretty]  The other way (--pretty for a .bikarmap's map.json).
//   bikar map preview <map> [--out <dir>] [--card]
//       preview-profile.png and preview-map.png (into the map's folder, or --out); --card also writes preview.png, a
//       512 px picture for the map's card.
//   bikar map sign <map> [--key <file>] [--out <file>] [--countersign]
//       Signs as the author (setting map.json's author key, which gives the map a new ID if it was another's),
//       or adds a curator's signature. The key file holds 64 hex characters, like the maintainer key.
//   bikar map keygen [--out <file>] [--force]  Makes an author key (~/.bikar/map-author.key).
//   bikar map export <dir> [--resources <Content>] [--key <file>] [--stored]
//       Every built-in pack as a .bikarmap (format 1): velora.bikarmap, london.bikarmap and richmond.bikarmap.
//   bikar map models [--resources <Content>]
//       Every base model a map can place as `base:<name>` (Content/Base/models): its triangles (full, and each lighter
//       version), its tint materials, its named parts and its size, and its name in the folder's catalogue.

/// Runs `bikar map …` and returns the exit status.
func mapCommand(_ argv: [String]) -> Int32 {
    var options: [String: String] = [:], flags = Set<String>(), positional: [String] = []
    let takesValue: Set<String> = ["--resources", "--key", "--out", "--in"]
    var i = 1
    while i < argv.count {
        let a = argv[i]
        if takesValue.contains(a), i + 1 < argv.count { options[a] = argv[i + 1]; i += 2; continue }
        if a.hasPrefix("--") { flags.insert(a) } else { positional.append(a) }
        i += 1
    }
    let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".bikar")
    func url(_ p: String) -> URL { URL(fileURLWithPath: (p as NSString).expandingTildeInPath) }
    func fail(_ s: String) -> Int32 {
        FileHandle.standardError.write(Data((s + "\n").utf8))
        return 1
    }

    do {
        switch argv.first {
        case "new":
            guard let id = positional.first else { return fail("usage: bikar map new <id> [--in <dir>]") }
            guard MapText.isIdentifier(id) else { return fail("“\(id)” isn't a map id: 2–40 of a–z, 0–9 and hyphens") }
            let dir = (options["--in"].map(url) ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).appendingPathComponent(id)
            guard !FileManager.default.fileExists(atPath: dir.path) else { return fail("\(dir.path) already exists") }
            let wad = try MapTemplate.make(id: id)
            try wad.writeFolder(dir)
            let report = MapValidation.check(wad: wad)
            print("\(dir.path)/  " + wad.files.keys.sorted().joined(separator: ", "))
            for r in report.routes { print(String(format: "    %@: %.2f km lap, %.0f m up · %@", r.name, r.lapLength / 1000, r.ascent, r.banners.joined(separator: " · "))) }
            print("    " + (report.ok ? "checks out. Next: change map.json, then `bikar map check \(id)/`" : "\(report.errors.count) error(s)!"))
            return report.ok ? 0 : 1

        case "check":
            if flags.contains("--packs") {
                let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                let exe = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
                guard let resources = options["--resources"].map(url) ?? MapFile.findResources(from: here) ?? MapFile.findResources(from: exe) else {
                    return fail("Can't find Content: run this inside the checkout, or pass --resources <path to Content>.")
                }
                return checkPacks(resources: resources)
            }
            guard let path = positional.first else { return fail("usage: bikar map check <map> [--bundled] | bikar map check --packs") }
            let (report, bytes) = try checkAny(url(path), bundled: flags.contains("--bundled"))
            printReport(report, name: url(path).lastPathComponent, bytes: bytes)
            return report.ok ? 0 : 1

        case "hash":
            guard let path = positional.first else { return fail("usage: bikar map hash <map>") }
            switch try loadAny(url(path)) {
            case .wad(let wad):
                print("\(wad.contentID)  \(path)")
                print("    the SHA-256 of these lines (path, size, SHA-256):")
                for line in String(decoding: wad.identityList, as: UTF8.self).split(separator: "\n") { print("    \(line)") }
            case .package(let pkg, _):
                print("\(pkg.contentID)  \(path)")
                for name in pkg.lumps.keys.sorted() { print("    \(name)  \(pkg.lumps[name]!.sha256().hex)") }
            }
            return 0

        case "sign":
            guard let path = positional.first else { return fail("usage: bikar map sign <map> [--key <file>] [--out <file>] [--countersign]") }
            let keyFile = options["--key"].map(url) ?? home.appendingPathComponent("map-author.key")
            guard FileManager.default.fileExists(atPath: keyFile.path) else {
                return fail("No key at \(keyFile.path): make one with `bikar map keygen`, or pass --key <file>.")
            }
            let id = try loadKey(keyFile)
            let source = url(path)
            switch try loadAny(source) {
            case .wad(var wad):
                let before = wad.contentID
                if !flags.contains("--countersign") {
                    // The author's key goes in map.json first (a new ID), then the signature covers it.
                    var v = try JSONValue.parse(wad.files[MapWad.mapEntry] ?? Data())
                    if case .object(var o) = v, case .object(var a)? = o["author"], a["key"] != .string(id.publicKey.hex) {
                        a["key"] = .string(id.publicKey.hex)
                        o["author"] = .object(a)
                        v = .object(o)
                        wad = wad.replacing(MapWad.mapEntry, with: v.prettyData)
                    }
                }
                let signed = wad.countersigned(by: id)
                let isFolder = (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                if let out = options["--out"].map(url) {
                    if out.pathExtension == MapWad.fileExtension { try signed.write(to: out) } else { try signed.writeFolder(out) }
                } else if isFolder {
                    try signed.writeFolder(source)
                } else {
                    try signed.write(to: source)
                }
                print("Signed by \(id.shortID) (\(id.publicKey.hex)) → \((options["--out"] ?? path))")
                print(signed.contentID == before ? "    id \(signed.contentID) (unchanged)"
                                                 : "    id \(signed.contentID) (new: map.json now names this key as the author's; was \(before.prefix(16))…)")
                let report = MapValidation.check(wad: signed)
                print("    " + (report.ok ? "checks out" : "\(report.errors.count) error(s): run `bikar map check`"))
            case .package(let pkg, _):
                let before = pkg.contentID
                let signed = flags.contains("--countersign") ? pkg.countersigned(by: id) : try pkg.signed(by: id)
                let out = options["--out"].map(url) ?? source
                try signed.write(to: out)
                print("Signed by \(id.shortID) (\(id.publicKey.hex)) → \(out.path)")
                print(signed.contentID == before ? "    id \(signed.contentID) (unchanged)"
                                                 : "    id \(signed.contentID) (new: map.json now names this key as the author's; was \(before.prefix(16))…)")
                let report = MapValidation.check(package: signed)
                print("    " + (report.ok ? "checks out" : "\(report.errors.count) error(s): run `bikar map check`"))
            }
            return 0

        case "keygen":
            let file = options["--out"].map(url) ?? home.appendingPathComponent("map-author.key")
            if FileManager.default.fileExists(atPath: file.path) && !flags.contains("--force") {
                return fail("\(file.path) already exists (use --force to replace it: maps signed with the old key would no longer be yours to update).")
            }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let (key, kept) = try KeyFile.make(at: file, replacing: true)
            if let kept { print("The old key:  \(kept.path)") }
            print("Private key: \(file.path) (keep it safe, never commit it)")
            print("Public key:  \(key.publicKey.rawRepresentation.hex)  (\(Identity.shortID(key.publicKey.rawRepresentation)))")
            return 0

        case "pack":
            guard (1...2).contains(positional.count) else { return fail("usage: bikar map pack <dir> [<file>]") }
            let dir = url(positional[0]).standardizedFileURL
            var warnings: [MapIssue] = []
            let file = try MapFile(data: Data(contentsOf: dir.appendingPathComponent(MapPackage.mapEntry)), warnings: &warnings)
            if file.format >= MapWad.format {
                let wad = try MapWad.read(folder: dir)
                let out = positional.count == 2 ? url(positional[1])
                    : dir.deletingLastPathComponent().appendingPathComponent(dir.lastPathComponent).appendingPathExtension(MapWad.fileExtension)
                let bytes = wad.zipped()
                try bytes.write(to: out, options: .atomic)
                let report = MapValidation.check(wad: wad)
                print("\(out.path)  \(bytes.count.formatted()) bytes, \(wad.files.count) files  id \(wad.contentID)  "
                      + (wad.files[MapWad.signaturesEntry] == nil ? "(unsigned; sign it with `bikar map sign`)" : "(signatures kept)"))
                for issue in report.issues where issue.isError { print("    \(issue)") }
                return report.ok ? 0 : 1
            }
            guard positional.count == 2 else { return fail("usage: bikar map pack <dir> <file.bikarmap> (a format 1 map.json)") }
            var lumps: [String: Data] = [:]
            for l in file.world.lumps {
                guard MapPackage.isEntryName(l.name) else { return fail("world.lumps: \"\(l.name)\" isn't an allowed lump name") }
                lumps[l.name] = try Data(contentsOf: dir.appendingPathComponent(l.name))
            }
            var pkg = try MapPackage(file: file, lumps: lumps)
            // Signatures from the folder still count if map.json came out the same.
            let sigFile = dir.appendingPathComponent(MapPackage.signaturesEntry)
            if let d = try? Data(contentsOf: sigFile) {
                let candidate = MapPackage(mapJSON: pkg.mapJSON, lumps: pkg.lumps, signatures: try MapPackage.parseSignatures(d))
                pkg = MapPackage(mapJSON: pkg.mapJSON, lumps: pkg.lumps, signatures: candidate.signatureCheck().good)
            }
            let out = url(positional[1])
            try pkg.write(to: out)
            print("\(out.lastPathComponent)  id \(pkg.contentID)  " + (pkg.signatures.isEmpty ? "(unsigned; sign it with `bikar map sign`)" : "(\(pkg.signatures.count) signature(s) kept)"))
            let report = MapValidation.check(package: pkg)
            for issue in report.issues where issue.isError { print("    \(issue)") }
            return report.ok ? 0 : 1

        case "unpack":
            guard positional.count == 2 else { return fail("usage: bikar map unpack <file> <dir> [--pretty]") }
            let dir = url(positional[1])
            switch try loadAny(url(positional[0])) {
            case .wad(let wad):
                try wad.writeFolder(dir)
                print("\(dir.path): " + wad.files.keys.sorted().joined(separator: ", ") + "  (id \(wad.contentID), the same unpacked)")
            case .package(let pkg, _):
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let json = flags.contains("--pretty") ? try JSONValue.parse(pkg.mapJSON).prettyData : pkg.mapJSON
                try json.write(to: dir.appendingPathComponent(MapPackage.mapEntry))
                for (name, data) in pkg.lumps where MapPackage.isEntryName(name) { try data.write(to: dir.appendingPathComponent(name)) }
                if !pkg.signatures.isEmpty { try pkg.signaturesJSON.write(to: dir.appendingPathComponent(MapPackage.signaturesEntry)) }
                print("\(dir.path): map.json\(flags.contains("--pretty") ? " (pretty: packing it again gives a new id unless nothing changed)" : "")"
                      + pkg.lumps.keys.sorted().map { ", \($0)" }.joined())
            }
            return 0

        case "preview":
            guard let path = positional.first else { return fail("usage: bikar map preview <map> [--out <dir>] [--card]") }
            let source = url(path)
            let isFolder = (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            let out = options["--out"].map(url) ?? (isFolder ? source : URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            let (report, _) = try checkAny(source, bundled: false)
            guard let file = report.file else {
                printReport(report, name: source.lastPathComponent, bytes: 0)
                return 1
            }
            let written = try MapPreview.write(file: file, report: report, to: out, card: flags.contains("--card"))
            for f in written { print(f.path) }
            if !report.ok { print("    (the map has \(report.errors.count) error(s): `bikar map check` lists them)") }
            return 0

        case "models":
            let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            let exe = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
            guard let resources = options["--resources"].map(url) ?? MapFile.findResources(from: here) ?? MapFile.findResources(from: exe) else {
                return fail("Can't find Content: run this inside the checkout, or pass --resources <path to Content>.")
            }
            let folder = BaseFolder.models(in: resources)
            let list = try ModelListing.list(folder: folder)
            print("\(list.count) base models (\(folder.path)): place one with \"model\": \"base:<name>\" (AGENTS.md)")
            print("  each: its triangles (full / far / mid / distant), its size (across × up × front to back), the tint materials")
            print("  a copy is coloured by (vary.tint, a scene piece's tint), its named parts, and what the catalogue calls it")
            for m in list { print("  " + m.line(library: "base")) }
            let broken = list.filter { $0.problem != nil }
            if !broken.isEmpty { print("  \(broken.count) don't read") }
            return broken.isEmpty ? 0 : 1

        case "export":
            let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            let exe = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
            guard let resources = options["--resources"].map(url) ?? MapFile.findResources(from: here) ?? MapFile.findResources(from: exe) else {
                return fail("Can't find Content: run this inside the checkout, or pass --resources <path to Content>.")
            }
            if flags.contains("--packs") {
                return fail("The built-in packs' map.json are their source now: change them with the tools in Content/tools (or by hand), "
                            + "and check them with `bikar map check --packs`.")
            }
            guard let dir = positional.first else { return fail("usage: bikar map export <dir> [--resources <Content>] [--key <file>] [--stored]") }
            let key = try options["--key"].map { try loadKey(url($0)) }
            let out = url(dir)
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            for e in try MapFile.builtIns(resources: resources) {
                var pkg = try e.package()
                if let key { pkg = try pkg.signed(by: key) }
                let file = out.appendingPathComponent("\(e.file.id).\(MapPackage.fileExtension)")
                let bytes = pkg.encoded(compress: !flags.contains("--stored"))
                try bytes.write(to: file, options: .atomic)
                let report = MapValidation.check(data: bytes, bundled: true)
                print("\(file.lastPathComponent)  \(bytes.count.formatted()) bytes  \(e.file.routes.count) route\(e.file.routes.count == 1 ? "" : "s")  id \(pkg.contentID)")
                print("    map.json \(pkg.mapJSON.count.formatted()) bytes" + pkg.lumps.keys.sorted().map { ", \($0) \(pkg.lumps[$0]!.count.formatted()) bytes" }.joined()
                      + (e.inexact > 0 ? "  (\(e.inexact) coordinates not exact)" : ""))
                for n in e.notes { print("    note: \(n)") }
                print("    " + (report.ok ? "checks out" : "\(report.errors.count) error(s): run `bikar map check \(file.path)`"))
            }
            return 0

        case "from-gpx":
            // Bikar Maps' map maker (BikarMaps/Create/Core): Tools/bikar/FromGPXCommand.swift.
            return fromGPXCommand(Array(argv.dropFirst()))

        default:
            print("""
            bikar map — map files: .bikarwad (a zip of a map's folder, AGENTS.md) and .bikarmap (format 1)
              new <id> [--in <dir>]             a working map to start from, as the folder <id>/
              from-gpx <file.gpx> <folder> […]  a whole map from a GPX track (and OpenStreetMap): `bikar map from-gpx help`
              check <map> [--bundled]           validate a folder, .bikarwad or .bikarmap; print its routes, laps and hashes
              check --packs                     Bikar's own maps (Content/Maps): every pack, the index, each route's id,
                                                network number and physics hash
              hash <map>                        the map's ID, and what it's the hash of
              pack <dir> [<file>]               a folder as a .bikarwad (or a format 1 folder as a .bikarmap: pack <dir> <file>)
              unpack <file> <dir> [--pretty]    the other way
              preview <map> [--out <dir>] [--card]   preview-profile.png and preview-map.png (--card: preview.png too)
              sign <map> [--key <file>] [--out <file>] [--countersign]
              keygen [--out <file>] [--force]   an author key (~/.bikar/map-author.key)
              export <dir> [--resources <Content>] [--key <file>] [--stored]   every built-in map as a .bikarmap
              models [--resources <Content>]   every base model a map can place (base:<name>): triangles, tints,
                                                named parts and size
            """)
            return argv.first == nil || argv.first == "help" ? 0 : 1
        }
    } catch {
        return fail("\(error)")
    }
}

/// A map from a path: a folder or a `.bikarwad` (format 2), or a `.bikarmap` (format 1), told apart by their first bytes.
private enum LoadedMap {
    case wad(MapWad)
    case package(MapPackage, Data)
}

private func loadAny(_ url: URL) throws -> LoadedMap {
    if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { return .wad(try MapWad.read(folder: url)) }
    let data = try Data(contentsOf: url)
    if MapZip.looksLikeZip(data) { return .wad(try MapWad.decode(data)) }
    return .package(try MapPackage.decode(data), data)
}

/// Checks any map, never throwing for what's wrong with it (that's the report's): only for a path that can't be read.
private func checkAny(_ url: URL, bundled: Bool) throws -> (MapReport, Int) {
    if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
        do {
            let wad = try MapWad.read(folder: url)
            return (MapValidation.check(wad: wad), wad.files.values.reduce(0) { $0 + $1.count })
        } catch {
            return (MapReport(failure: .error("", "\(error)")), 0)
        }
    }
    let data = try Data(contentsOf: url)
    if MapZip.looksLikeZip(data) { return (MapValidation.check(wadData: data), data.count) }
    return (MapValidation.check(data: data, bundled: bundled), data.count)
}

/// A key file: 64 hex characters of an Ed25519 private key (the same as `bikar keygen`'s maintainer key).
private func loadKey(_ file: URL) throws -> Identity {
    guard let hex = try? String(contentsOf: file, encoding: .utf8), let d = Data(hex: hex.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: d) else {
        throw MapExportError("\(file.path) isn't a key file (64 hex characters of an Ed25519 private key)")
    }
    return Identity(privateKey: key, nonce: 0)
}

private func printReport(_ r: MapReport, name: String, bytes: Int) {
    print("\(name)  \(bytes.formatted()) bytes")
    if let f = r.file {
        let who = r.signedBy.map { "signed by the author (\(Identity.shortID($0)))" } ?? "unsigned"
        print("  \(f.name) (\(f.id)) · format \(f.format) · version \(f.version) · by \(f.author.name) · \(who)" + (r.checkedByBikar ? " · checked by Bikar" : ""))
        for k in r.endorsedBy {
            print("  also signed by \(Identity.shortID(k))" + (ModerationBook.maintainerKeys.contains(k.hex) ? " (a maintainer)" : ""))
        }
    }
    if let h = r.contentHash { print("  map ID     \(h.hex)") }
    if let p = r.package {
        print("  map.json   \(p.mapJSON.count.formatted()) bytes\(r.canonical ? ", canonical" : ", not canonical")")
        for l in r.file?.world.lumps ?? [] { print("  lump       \(l.name) (\(l.kind)) \(l.bytes.formatted()) bytes, sha256 \(l.sha256.prefix(16))…") }
    }
    if let w = r.wad {
        print("  files      " + w.files.keys.sorted().map { "\($0) \(w.files[$0]!.count.formatted())" }.joined(separator: " · "))
        var parts: [String] = []
        if let t = r.theme {
            var bits: [String] = []
            if let time = t.time { bits.append(time.rawValue) }
            if let weather = t.weather { bits.append(weather.rawValue) }
            if let m = t.music { bits.append("\(m.rawValue) music") }
            if t.pixelArt { bits.append("pixel art") }
            if (t.water.glow ?? 0) > 0 { bits.append("glowing water") }
            if t.sky.texture != nil { bits.append("a sky picture") }
            if !t.zones.isEmpty {
                // Its zones: how many, how many indoors and with gates, and how much of each route's lap they cover.
                let inside = t.zones.filter { $0.indoors != nil }, gated = t.zones.filter { $0.gate != nil }
                var z = "\(t.zones.count) zone\(t.zones.count == 1 ? "" : "s")"
                if !inside.isEmpty { z += " (\(inside.count) indoors"  + (gated.isEmpty ? ")" : ", \(gated.count) with gates)") }
                else if !gated.isEmpty { z += " (\(gated.count) with gates)" }
                bits.append(z)
            }
            parts.append("theme: " + (bits.isEmpty ? "colours" : bits.joined(separator: ", ")))
        }
        if !r.skins.isEmpty { parts.append("\(r.skins.count) skin\(r.skins.count == 1 ? "" : "s")") }
        if !r.cast.isEmpty { parts.append("cast of \(r.cast.count): " + r.cast.map(\.name).joined(separator: ", ")) }
        if !r.models.isEmpty {
            // Each model once (its copies are props.json's), and its far versions: against 50,000 and 5,000 a model.
            let tris = r.triangles.values.reduce(0, +), far = r.farTriangles.values.reduce(0, +)
            let biggest = r.triangles.max { $0.value < $1.value }.map { " (largest \($0.key), \($0.value.formatted()) of 50,000)" } ?? ""
            // The limit counts a model with its lighter versions and its bakes for routes (`MapWad.family`).
            let lighter = r.lighterTriangles.isEmpty ? "" : ", \(r.lighterTriangles.count) mid and distant versions (\(r.lighterTriangles.values.reduce(0, +).formatted()))"
            parts.append("\(r.modelFamilies) models of \(MapWadLimits.standard.models) (\(r.models.count) counting their bakes for routes), \(tris.formatted()) triangles\(biggest)"
                         + (r.farTriangles.isEmpty ? "" : ", \(r.farTriangles.count) far versions (\(far.formatted()))") + lighter)
        }
        if !r.textures.isEmpty {
            // Each texture's own size (a sky picture is wider than it's tall).
            let bytes = r.textures.keys.reduce(0) { sum, name in
                sum + (r.wad?.files["textures/\(name)"].flatMap(PNGHeader.size).map { $0.0 * $0.1 * 4 } ?? 0)
            }
            let mb = Double(bytes) / 1_048_576
            parts.append("\(r.textures.count) textures (\(String(format: "%.1f", mb)) MB decoded of 64)")
        }
        if let p = r.preview { parts.append("preview \(p) px") }
        if let h = r.heights {
            parts.append(String(format: "heights %d × %d every %g m (%.1f MB in memory), up to %.1f m from the roads", h.width, h.height, h.cell,
                                Double(h.bytes) / 1_048_576, h.roadGap))
        }
        if !parts.isEmpty { print("  contents   " + parts.joined(separator: " · ")) }
    }
    if let w = r.file?.world {
        var parts = [String(format: "%.1f km box", w.box.size / 1000)]
        if let g = w.geo { parts.append(String(format: "at %.4f, %.4f", g.origin.x, g.origin.y)) }
        if let t = w.terrain { parts.append("\(t.hills.count) hills, \(t.coasts.count) coasts, \(t.lakes.count) lakes") }
        if !w.regions.isEmpty { parts.append("\(w.regions.count) regions (" + Set(w.regions.map(\.biome)).sorted().joined(separator: ", ") + ")") }
        if let n = w.network { parts.append("\(n.nodes.count) junctions, \(n.roads.count) roads") }
        if !w.rivers.isEmpty { parts.append("\(w.rivers.count) river") }
        if !w.landmarks.isEmpty { parts.append("\(w.landmarks.count) landmarks") }
        if !w.villages.isEmpty { parts.append("\(w.villages.count) villages") }
        if w.followRegions { parts.append("country follows the regions") }
        if let b = w.tightestBend { parts.append(String(format: "bends of %g m at the tightest", b)) }
        if w.oneRoadBothWays == true { parts.append("one road both ways") }
        print("  world      " + parts.joined(separator: " · "))
    }
    if !r.routes.isEmpty { print("  routes") }
    for s in r.routes {
        print(String(format: "    %-10@ %-18@ %6.2f km lap · %4.0f m up · %d fork%@ · physics %@%@", s.id as NSString, s.name as NSString,
                     s.lapLength / 1000, s.ascent, s.forks, s.forks == 1 ? "" : "s", s.physicsHash as NSString, s.multiplayer ? " · with others" : ""))
        if let route = r.file?.routes.first(where: { $0.id == s.id }) {
            let sum = route.legs.reduce(0) { $0 + $1.length }
            let rise = route.legs.reduce(0) { $0 + $1.grade / 100 * $1.length }
            let steepest = route.legs.map { abs($0.grade) }.max() ?? 0
            print(String(format: "               drawn %.2f km · legs %.2f km (%+.1f%%) · legs climb %+.1f m net · steepest leg %.1f%%",
                         s.lapLength / 1000, sum / 1000, (sum / max(s.lapLength, 1) - 1) * 100, rise, steepest))
        }
        if !s.banners.isEmpty { print("               " + s.banners.joined(separator: " · ")) }
        if r.wad == nil, let b = MapLibrary.find(s.id) {
            let mine = MapLap.of(b)
            print("               " + (mine.ridesLike(s.lap) ? "rides the same as the built-in \(b.id) (physics \(mine.physicsHash))"
                                                             : "rides differently from the built-in \(b.id)"))
        }
    }
    let errors = r.errors, warnings = r.warnings
    if !warnings.isEmpty {
        print("  \(warnings.count) warning\(warnings.count == 1 ? "" : "s")")
        for w in warnings.prefix(30) { print("    \(w)") }
    }
    if !errors.isEmpty {
        print("  \(errors.count) error\(errors.count == 1 ? "" : "s")")
        for e in errors.prefix(50) { print("    \(e)") }
    }
    print(r.ok ? "  OK" : "  NOT OK")
}

/// `bikar map check --packs`: Bikar's own maps as they stand (Content/Maps), whose map.json are their source. The index
/// reads (and every route's id and network number is its own: `BuiltInPacks.read`), every pack's folder checks out as
/// anyone's map does, each map.json is laid out as Bikar writes it (so the tools that change one route in place leave
/// every other line as it was), and every route's id, network number and physics hash is printed, the three riders race
/// by: compare them before and after a change (BuiltInPacksTests holds them).
private func checkPacks(resources: URL) -> Int32 {
    let maps = resources.appendingPathComponent("Maps")
    do {
        let (index, packs) = try BuiltInPacks.read(folder: maps)
        print("\(maps.path): \(packs.count) packs (\(index.packs.joined(separator: ", "))), \(packs.reduce(0) { $0 + $1.designs.count }) routes, "
              + "\(index.worlds.count) worlds, the calendar's \(index.calendarHome.count) home and \(index.calendarTour.count) tour maps")
        var bad = 0
        for p in packs {
            let report = MapValidation.check(wad: try MapWad.read(folder: p.folder))
            let data = try Data(contentsOf: p.folder.appendingPathComponent(MapWad.mapEntry))
            let laidOut = try JSONValue.parse(data).prettyData == data
            let errors = report.errors
            if !errors.isEmpty || !laidOut { bad += 1 }
            print("  \(p.name): \(p.designs.count) route\(p.designs.count == 1 ? "" : "s"), "
                  + (errors.isEmpty ? "checks out" : "\(errors.count) error(s): \(errors.prefix(3).map(\.description).joined(separator: "; "))")
                  + (laidOut ? "" : "; its map.json isn't laid out as Bikar writes it (`python3 tools/mapjson.py --write Maps/\(p.name)/map.json` lays it out)"))
            for d in p.designs {
                let lap = MapLap.of(d)
                func pad(_ t: String, _ n: Int) -> String { t.count >= n ? t : t + String(repeating: " ", count: n - t.count) }
                print(String(format: "    %3d  ", d.index) + pad(d.id, 10) + " " + pad(d.name, 22)
                      + String(format: " %7.2f km  physics ", lap.length / 1000) + lap.physicsHash)
            }
        }
        let ids = Set(packs.flatMap(\.designs).map(\.id))
        for id in index.calendarHome + index.calendarTour where !ids.contains(id) {
            bad += 1
            print("  the calendar names \(id), which no pack has")
        }
        print(bad == 0 ? "  OK" : "  NOT OK")
        return bad == 0 ? 0 : 1
    } catch {
        FileHandle.standardError.write(Data("\(error)\n".utf8))
        return 1
    }
}
