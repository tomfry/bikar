import CryptoKit
import Foundation
import BikarCore

// bikar gallery — bikar.app's map gallery (docs/map-gallery.md): gallery.json, the maintainer-signed index of community
// maps that the app's Map gallery and bikar.app/maps are made from. The file is website/hubspot/app/gallery.json
// (bikar.app's repository, checked out at website/), or --gallery <file>; it's uploaded to File Manager's bikar/app/
// beside the status file.
//
//   bikar gallery review [<queue>]           The review queue (default ~/.bikar/gallery-queue: submissions downloaded from
//                                            File Manager's bikar/submissions/, emailed files, pull requests' maps). Runs
//                                            `bikar map check`, the content rules and the gallery's rules on each, with its
//                                            note, and says what it needs before it can be added.
//   bikar gallery add <map> [--url <https://…>]… [--preview-url <https://…>] [--tags climbing,crit,…] [--key <file>]
//       Lists a map (a folder or a .bikarwad): signed by a maintainer ("checked"), or countersigned by a curator the
//       gallery vouches for ("community"). A newer version of a listed map replaces it, keeping the old one's rating as
//       `previous`. --url defaults to bikar.app's downloads folder (<id>-<version>.bikarwad); the preview goes to
//       website/hubspot/gallery/<first 12 of the ID>.png for upload. --key is the key that will sign the index (its
//       curators count).
//   bikar gallery remove <map ID>            Takes a map out.
//   bikar gallery curator <public key> --name <name> [--remove] [--key <file>]
//       The maintainer vouches for a curator: a certificate signed with --key (default ~/.bikar/maintainer.key) in the
//       index's `curators`. A curator's countersignature then lists a map as a community map.
//   bikar gallery countersign <map> --key <curator key file> [--out <file>]
//       A curator's signature on a map they've reviewed (it must pass every check and the 5 km rule first).
//   bikar gallery tallies [--add <public key>] [--remove <public key>]
//       Keys besides the maintainers' allowed to sign the ratings summary (volunteer nodes).
//   bikar gallery publish [--key <file>]     Signs the index (one serial up, dated now) for upload. --key defaults to
//                                            ~/.bikar/maintainer.key.
//   bikar gallery check [<gallery.json>] [--download]
//       Whose signature it carries and whether this build trusts it, its maps, curators and ratings; --download fetches
//       every map and preview and checks each is the one the index names.
//   bikar gallery site [<gallery.json>] [--out <file>]
//       bikar.app/maps' cards from the index (an HTML partial for templates/maps.html; default
//       website/hubspot/bikar-site/templates/partials/gallery-maps.html).
//   bikar gallery ratings …                  The signed ratings summary (Tools/bikar/RatingsCommands.swift).

func galleryCommand(_ argv: [String]) -> Int32 {
    var options: [String: [String]] = [:], flags = Set<String>(), positional: [String] = []
    let takesValue: Set<String> = ["--gallery", "--url", "--preview-url", "--tags", "--key", "--name", "--out", "--add", "--remove-key", "--previews"]
    var i = 1
    while i < argv.count {
        let a = argv[i]
        if takesValue.contains(a), i + 1 < argv.count { options[a, default: []].append(argv[i + 1]); i += 2; continue }
        // `--remove <key>` for tallies, `--remove` alone for a curator.
        if a == "--remove", argv.first == "tallies", i + 1 < argv.count { options["--remove-key", default: []].append(argv[i + 1]); i += 2; continue }
        if a.hasPrefix("--") { flags.insert(a) } else { positional.append(a) }
        i += 1
    }
    func one(_ k: String) -> String? { options[k]?.last }
    let galleryFile = one("--gallery").map(galleryURL) ?? galleryURL("website/hubspot/app/gallery.json")

    do {
        switch argv.first {
        case "review":
            return try galleryReview(queue: positional.first.map(galleryURL) ?? galleryHome.appendingPathComponent("gallery-queue"), gallery: galleryFile)
        case "add":
            guard let map = positional.first else { return galleryFail("usage: bikar gallery add <map> [--url <https://…>]… [--preview-url <https://…>] [--tags a,b] [--key <file>]") }
            return try galleryAdd(map: galleryURL(map), gallery: galleryFile, urls: options["--url"] ?? [], previewURL: one("--preview-url"),
                                  tags: one("--tags"), signer: one("--key").map(galleryURL), previews: one("--previews").map(galleryURL))
        case "remove":
            guard let id = positional.first?.lowercased(), CustomMapNet.isMapID(id) else { return galleryFail("usage: bikar gallery remove <map ID (64 hex)>") }
            var doc = try galleryLoad(galleryFile, creating: false)
            var maps = galleryArray(doc["maps"])
            let before = maps.count
            maps.removeAll { galleryString($0, "id") == id }
            guard maps.count < before else { return galleryFail("\(id.prefix(12))… isn't in \(galleryFile.path).") }
            doc["maps"] = .array(maps)
            try gallerySave(doc, to: galleryFile)
            print("removed \(id.prefix(12))…; \(maps.count) map(s) left. Run `bikar gallery publish` to sign it.")
        case "curator":
            guard let key = positional.first?.lowercased(), Data(hex: key)?.count == 32 else {
                return galleryFail("usage: bikar gallery curator <public key: 64 hex> --name <name> [--remove] [--key <file>]")
            }
            var doc = try galleryLoad(galleryFile, creating: true)
            var curators = galleryArray(doc["curators"]).filter { galleryString($0, "key") != key }
            if flags.contains("--remove") {
                doc["curators"] = .array(curators)
                try gallerySave(doc, to: galleryFile)
                print("curator \(Identity.shortID(Data(hex: key)!)) removed. Their community maps stay listed until you remove them; `publish` refuses any whose reviewer isn't vouched for.")
                return 0
            }
            guard let name = one("--name"), MapText.problem(name, .label) == nil else { return galleryFail("--name: the curator's name, 1–48 characters (the map text rules).") }
            let signer = try galleryKey(one("--key").map(galleryURL) ?? galleryHome.appendingPathComponent("maintainer.key"))
            let cert = MapGallery.Curator.signed(key: key, name: name, by: signer)
            curators.append(cert.json)
            doc["curators"] = .array(curators)
            try gallerySave(doc, to: galleryFile)
            print("curator \(name) (\(Identity.shortID(Data(hex: key)!))) vouched for by \(Identity.shortID(signer.publicKey)) → \(galleryFile.path)")
            print("    their certificate: \(String(decoding: cert.json.canonicalData, as: UTF8.self))")
            galleryWarnUntrusted(signer.publicKey.hex)
        case "countersign":
            guard let path = positional.first, let keyFile = one("--key") else {
                return galleryFail("usage: bikar gallery countersign <map> --key <curator key file> [--out <file>]")
            }
            let curator = try galleryKey(galleryURL(keyFile))
            let source = galleryURL(path)
            let (wad, isFolder) = try galleryLoadMap(source)
            let report = MapValidation.check(wad: wad)
            guard report.ok else { return galleryFail("It doesn't check out: \(report.errors.prefix(3).map(\.description).joined(separator: "; ")). Run `bikar map check`.") }
            if let why = MapGallery.listingProblem(lapLengths: report.routes.map(\.lapLength)) { return galleryFail(why) }
            let signed = wad.countersigned(by: curator)
            if let out = one("--out").map(galleryURL) {
                if out.pathExtension == MapWad.fileExtension { try signed.write(to: out) } else { try signed.writeFolder(out) }
            } else if isFolder { try signed.writeFolder(source) } else { try signed.write(to: source) }
            print("countersigned by \(Identity.shortID(curator.publicKey)) → \(one("--out") ?? path)  (id \(signed.contentID), unchanged)")
            let doc = try? galleryLoad(galleryFile, creating: false)
            let vouched = galleryArray(doc?["curators"]).contains { galleryString($0, "key") == curator.publicKey.hex }
            print(vouched ? "    a curator the gallery vouches for: `bikar gallery add` lists it as a community map"
                          : "    note: \(galleryFile.lastPathComponent) doesn't vouch for this key yet (`bikar gallery curator \(curator.publicKey.hex) --name …`)")
        case "tallies":
            var doc = try galleryLoad(galleryFile, creating: true)
            var keys = galleryArray(doc["tallies"]).compactMap { v -> String? in
                if case .string(let s) = v { return s.lowercased() }
                return nil
            }
            for k in options["--add"] ?? [] {
                guard Data(hex: k)?.count == 32 else { return galleryFail("\"\(k)\" isn't a public key (64 hex).") }
                if !keys.contains(k.lowercased()) { keys.append(k.lowercased()) }
            }
            for k in options["--remove-key"] ?? [] { keys.removeAll { $0 == k.lowercased() } }
            if options["--add"] != nil || options["--remove-key"] != nil {
                doc["tallies"] = .array(keys.map { .string($0) })
                try gallerySave(doc, to: galleryFile)
            }
            print("tallies: " + (keys.isEmpty ? "none (only maintainers sign the ratings)" : keys.map { Identity.shortID(Data(hex: $0)!) }.joined(separator: ", ")))
        case "publish":
            return try galleryPublish(galleryFile, signer: try galleryKey(one("--key").map(galleryURL) ?? galleryHome.appendingPathComponent("maintainer.key")))
        case "check":
            return try galleryCheck(positional.first.map(galleryURL) ?? galleryFile, download: flags.contains("--download"))
        case "site":
            let file = positional.first.map(galleryURL) ?? galleryFile
            let out = one("--out").map(galleryURL) ?? galleryURL("website/hubspot/bikar-site/templates/partials/gallery-maps.html")
            return try gallerySite(file, out: out)
        case "ratings":
            // The ratings helper's summary (docs/map-gallery.md, "Ratings"): its own file, Tools/bikar/RatingsCommands.swift.
            return galleryRatingsCommand(Array(argv.dropFirst()))
        default:
            print("""
            bikar gallery — bikar.app's map gallery (gallery.json; docs/map-gallery.md)
              review [<queue>]                     check every map waiting for review (default ~/.bikar/gallery-queue)
              add <map> [--url <https://…>]… [--preview-url <https://…>] [--tags a,b] [--key <file>]
              remove <map ID>
              curator <public key> --name <name> [--remove] [--key <file>]   vouch for a curator
              countersign <map> --key <curator key file> [--out <file>]       a curator's signature on a map
              tallies [--add <key>] [--remove <key>]                          who may sign the ratings
              publish [--key <file>]               sign the index for upload
              check [<gallery.json>] [--download]
              site [<gallery.json>] [--out <file>] bikar.app/maps' cards
              ratings …                            the signed ratings summary
              (every command takes --gallery <file>; the default is website/hubspot/app/gallery.json)
            """)
            return argv.first == nil || argv.first == "help" ? 0 : 1
        }
    } catch {
        return galleryFail("\(error)")
    }
    return 0
}

// MARK: - review

private func galleryReview(queue: URL, gallery: URL) throws -> Int32 {
    let fm = FileManager.default
    guard let names = try? fm.contentsOfDirectory(atPath: queue.path) else {
        return galleryFail("No queue at \(queue.path). Download the submissions there first (`hs filemanager fetch bikar/submissions \(queue.path) --account=<your-account>`), or name a folder.")
    }
    let doc = try? galleryLoad(gallery, creating: false)
    let listed = galleryArray(doc?["maps"])
    let hidden = loadHideList()?.hiddenMaps ?? []
    let maps = names.sorted().filter { n in
        n.hasSuffix(".\(MapWad.fileExtension)") || fm.fileExists(atPath: queue.appendingPathComponent(n).appendingPathComponent(MapWad.mapEntry).path)
    }
    print("\(maps.count) map(s) in \(queue.path)")
    // Everything from here on may hold a stranger's words: none of it goes to the terminal as it came.
    func say(_ line: String) { print(ReviewText.line(line)) }
    for name in maps {
        let url = queue.appendingPathComponent(name)
        print()
        say(name)
        // The note the app sent with it (`<same name>.json`), if there is one.
        let noteFile = url.deletingPathExtension().appendingPathExtension("json")
        if let d = try? Data(contentsOf: noteFile) { ReviewText.note(d).forEach { say($0) } }
        let wad: MapWad, bytes: Int
        do {
            (wad, _) = try galleryLoadMap(url)
            bytes = (try? Data(contentsOf: url).count) ?? wad.zipped().count
        } catch {
            say("  ✗ can't be read: \(error)")
            continue
        }
        let report = MapValidation.check(wad: wad)
        var needs: [String] = []
        if let f = report.file {
            say("  \(f.name) v\(f.version) by \(f.author.name) · \(f.license ?? "no licence") · id \(wad.contentID)")
            if let c = f.credits, !c.isEmpty { say("  credits: \(c)") }
        }
        for r in report.routes {
            say("  route \(r.name): " + String(format: "%.2f km, %.0f m up", r.lapLength / 1000, r.ascent) + (r.banners.isEmpty ? "" : " · " + r.banners.joined(separator: " · ")))
        }
        say("  \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)), \(wad.files.count) files: \(report.models.count) models, \(report.textures.count) textures, \(report.skins.count) skins, cast of \(report.cast.count)")
        if !report.ok { needs.append("fixing \(report.errors.count) error(s): " + report.errors.prefix(3).map(\.description).joined(separator: "; ")) }
        if let why = MapGallery.listingProblem(lapLengths: report.routes.map(\.lapLength)) { needs.append(why) }
        if hidden.contains(wad.contentID) { needs.append("nothing: the maintainers' hide list names it, so it can't be listed") }
        if listed.contains(where: { galleryString($0, "id") == wad.contentID }) {
            say("  already listed (this exact version)")
        } else if let slug = report.file?.id, let old = listed.first(where: { galleryString($0, "slug") == slug }) {
            say("  a new version of the listed \(galleryString(old, "name") ?? slug) (v\(galleryNumber(old, "version").map { String(Int($0)) } ?? "?"))")
        }
        let good = wad.signatureCheck().good.map(\.key.hex)
        let who = report.signedBy.map { "signed by its author (\(Identity.shortID($0)))" } ?? "not signed by its author"
        let maintainer = good.contains(where: ModerationBook.maintainerKeys.contains)
        let curators = Set(galleryArray(doc?["curators"]).compactMap { galleryString($0, "key") })
        let others = good.filter { $0 != report.signedBy?.hex && !ModerationBook.maintainerKeys.contains($0) }
            .map { Identity.shortID(Data(hex: $0) ?? Data()) + (curators.contains($0) ? " (a curator the gallery vouches for)" : "") }
        say("  \(who)" + (maintainer ? " · signed by a maintainer" : "") + (others.isEmpty ? "" : " · countersigned by " + others.joined(separator: ", ")))
        // What a person must look at: software can't judge pictures, and copies of others' work need a human eye.
        say("  look at: preview.png, \(report.textures.count) texture(s), the models in Bikar Models, the names and lines; nothing copied from other games, films or brands; the licence and credits")
        if needs.isEmpty {
            say("  ✓ passes the checks. To list it: ride it, then `bikar map sign \(name) --key ~/.bikar/maintainer.key --countersign` (checked) or `bikar gallery countersign \(name) --key <curator key>` (community), then `bikar gallery add \(name)`")
        } else {
            for n in needs { say("  ✗ needs \(n)") }
        }
    }
    return 0
}

// MARK: - add

private func galleryAdd(map: URL, gallery: URL, urls: [String], previewURL: String?, tags: String?, signer: URL?, previews: URL?) throws -> Int32 {
    var doc = try galleryLoad(gallery, creating: true)
    let (wad, isFolder) = try galleryLoadMap(map)
    let data = isFolder ? wad.zipped() : try Data(contentsOf: map)
    let report = MapValidation.check(wad: wad)
    let id = wad.contentID
    if loadHideList()?.hiddenMaps.contains(id) == true { return galleryFail("The maintainers' hide list names \(id.prefix(12))…, so it can't be listed.") }
    guard let file = report.file else { return galleryFail("It doesn't read: \(report.errors.first.map(\.description) ?? "")") }

    // Keys whose curators count: the maintainers', the key that signed the index so far, and the one that will.
    var trusted = ModerationBook.maintainerKeys
    if let s = galleryString(.object(doc), "maintainer") { trusted.append(s) }
    if let signer { trusted.append(try galleryKey(signer).publicKey.hex) }
    let curators = galleryArray(doc["curators"]).compactMap { try? MapGallery.Curator(json: $0, "curator") }.filter { $0.isValid(trusting: trusted) }

    var parsedTags: [MapGallery.Tag]?
    if let tags {
        parsedTags = []
        for t in tags.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) where !t.isEmpty {
            guard let tag = MapGallery.Tag(rawValue: t) else { return galleryFail("\"\(t)\" isn't a tag: \(MapGallery.Tag.allCases.map(\.rawValue).joined(separator: ", "))") }
            parsedTags?.append(tag)
        }
    }
    let fileName = "\(file.id)-\(file.version).\(MapWad.fileExtension)"
    let downloadURLs = (urls.isEmpty ? [MapGallery.downloadsURL.appendingPathComponent(fileName).absoluteString] : urls).compactMap { s -> URL? in
        guard let u = URL(string: s), u.scheme == "https", u.host != nil else { return nil }
        return u
    }
    guard downloadURLs.count == max(urls.count, 1) else { return galleryFail("--url takes https addresses.") }

    // The preview: a copy for upload, named by the map's ID (a new version is a new picture at a new address). It's a
    // PNG named `.preview`, not `.png`: bikar.app's file host re-encodes images as it serves them (different bytes on
    // every request), which would never match the entry's SHA-256, and it serves other files byte for byte.
    var preview: MapGallery.Entry.Preview?
    if let png = wad.files["preview.png"] {
        let name = "\(id.prefix(12)).preview"
        let dir = previews ?? gallery.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("gallery")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try png.write(to: dir.appendingPathComponent(name), options: .atomic)
        let url = previewURL.flatMap(URL.init(string:)) ?? MapGallery.previewsURL.appendingPathComponent(name)
        preview = .init(url: url, sha256: png.sha256().hex)
        print("preview → \(dir.appendingPathComponent(name).path) (upload it to \(url.absoluteString))")
    }

    var entry = try MapGallery.Entry.make(report: report, bytes: data.count, urls: downloadURLs, preview: preview, tags: parsedTags,
                                          maintainerKeys: ModerationBook.maintainerKeys, curators: curators)
    // The same map again: keep when it was first listed. Another version of it (the same map.json id by the same author):
    // it goes, and its rating is kept as `previous`.
    var maps = galleryArray(doc["maps"])
    let ratings = (doc["ratings"]).flatMap { try? GalleryRatings(json: $0) }
    if let same = maps.first(where: { galleryString($0, "id") == id }), let e = try? galleryEntry(same) {
        entry.added = e.added
        entry.previous = e.previous
    }
    let older = maps.compactMap { try? galleryEntry($0) }.filter { $0.id != id && $0.slug == entry.slug && $0.author.page == entry.author.page }
    if let prev = older.max(by: { $0.version < $1.version }) {
        let r = ratings?.maps[prev.id]
        entry.previous = .init(id: prev.id, version: prev.version, mean: r?.mean, count: r?.count)
        print("replaces v\(prev.version) (\(prev.id.prefix(12))…)" + (r.map { ", rated \(String(format: "%.1f", $0.mean)) by \($0.count)" } ?? ""))
    }
    let gone = Set(older.map(\.id) + [id])
    maps.removeAll { gone.contains(galleryString($0, "id") ?? "") }
    maps.insert(entry.json, at: 0)
    doc["maps"] = .array(maps)
    try gallerySave(doc, to: gallery)

    print("\(entry.name) v\(entry.version) by \(entry.author.name) · \(entry.status.rawValue)"
          + (entry.reviewer.map { r in " (reviewed by \(curators.first { $0.key == r }?.name ?? Identity.shortID(Data(hex: r)!)))" } ?? "")
          + " · \(entry.tags.map(\.rawValue).joined(separator: ", "))")
    for r in entry.routes {
        let segs = r.segments.map { "\($0.kind == .kom ? "KOM" : "sprint") \($0.name)" }.joined(separator: ", ")
        print("    \(r.name): " + String(format: "%.2f km, %.0f m up", r.length / 1000, r.climb) + (segs.isEmpty ? "" : " · " + segs))
    }
    print("    id \(id) · \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))")
    print("    upload the map to \(downloadURLs[0].absoluteString)" + (isFolder ? " (pack it: `bikar map pack`; any zip of these files has this ID)" : ""))
    print("    then `bikar gallery publish` to sign \(gallery.lastPathComponent) (\(maps.count) map(s))")
    return 0
}

// MARK: - check

private func galleryCheck(_ file: URL, download: Bool) throws -> Int32 {
    let data = try Data(contentsOf: file)
    let (_, check) = try MapGallery.inspect(data)
    let trusted = ModerationBook.maintainerKeys.contains(check.maintainer)
    let short = Data(hex: check.maintainer).map(Identity.shortID) ?? "nobody"
    print("\(file.lastPathComponent): signed by \(short) · signature \(check.signed ? "checks out" : "DOESN'T CHECK OUT (run `bikar gallery publish`)")"
          + (trusted ? " · a maintainer key in this build" : " · NOT a maintainer key in this build: apps ignore it"))
    guard check.signed else { return 1 }
    let g = try MapGallery.read(data, trusting: [check.maintainer] + ModerationBook.maintainerKeys)
    print("serial \(g.serial), issued \(Date(timeIntervalSince1970: g.issued).formatted(date: .abbreviated, time: .shortened)), \(g.maps.count) map(s), \(g.curators.count) curator(s), \(g.tallies.count) tally key(s)")
    for c in g.curators { print("  curator \(c.name) (\(Identity.shortID(Data(hex: c.key) ?? Data())))") }
    var bad = 0
    for e in g.maps {
        let main = e.main.map { String(format: "%.1f km, %.0f m up", $0.length / 1000, $0.climb) } ?? ""
        let rated = g.ratings?.maps[e.id].map { String(format: " · %.1f★ (%d), %d rides", $0.mean, $0.count, $0.rides) } ?? ""
        print("  \(e.name) v\(e.version) by \(e.author.name) · \(e.status.rawValue) · \(main) · \(e.tags.map(\.rawValue).joined(separator: ", "))\(rated)")
        print("      \(e.id) · \(e.urls.map(\.absoluteString).joined(separator: " · "))")
        guard download else { continue }
        for url in e.urls {
            let (status, body) = galleryGet(url, limit: MapZip.Limits.standard.fileBytes)
            guard status == 200, let body else { print("      ✗ \(url.lastPathComponent): HTTP \(status)"); bad += 1; continue }
            let report = MapValidation.check(wadData: body)
            let id = report.contentHash?.hex ?? "?"
            let ok = id == e.id && report.ok
            print("      \(ok ? "✓" : "✗") \(url.lastPathComponent): \(body.count) bytes, id \(id.prefix(12))…" + (id == e.id ? "" : " (NOT the entry's)")
                  + (report.ok ? "" : " (doesn't check out)") + (report.checkedByBikar ? ", checked by Bikar" : ""))
            if !ok { bad += 1 }
        }
        if let p = e.preview {
            let (status, body) = galleryGet(p.url, limit: 2 << 20)
            let ok = status == 200 && body?.sha256().hex == p.sha256
            print("      \(ok ? "✓" : "✗") preview: " + (ok ? "matches" : status == 200 ? "a different picture" : "HTTP \(status)"))
            if !ok { bad += 1 }
        }
    }
    if let r = g.ratings {
        print("ratings: \(r.maps.count) map(s), issued \(Date(timeIntervalSince1970: r.issued).formatted(date: .abbreviated, time: .shortened)), by \(Identity.shortID(Data(hex: r.by) ?? Data()))")
    }
    for p in g.problems { print("  problem: \(p)") }
    return bad == 0 && g.problems.isEmpty ? 0 : 1
}

private func galleryGet(_ url: URL, limit: Int) -> (Int, Data?) {
    let box = LockedBox<(Int, Data?)>((0, nil))
    let done = DispatchSemaphore(value: 0)
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
    request.setValue("Bikar", forHTTPHeaderField: "User-Agent")
    URLSession.shared.dataTask(with: request) { d, r, _ in
        box.withLock { $0 = ((r as? HTTPURLResponse)?.statusCode ?? 0, d.flatMap { $0.count <= limit ? $0 : nil }) }
        done.signal()
    }.resume()
    done.wait()
    return box.withLock { $0 }
}

// MARK: - site

/// bikar.app/maps' cards: one `mp-card` per map (templates/maps.html's markup and css/maps.css), newest first, for
/// the page to `{% include %}`. Only a gallery whose signature checks out is turned into a page.
private func gallerySite(_ file: URL, out: URL) throws -> Int32 {
    let data = try Data(contentsOf: file)
    let (_, check) = try MapGallery.inspect(data)
    guard check.signed else { return galleryFail("\(file.lastPathComponent)'s signature doesn't check out: `bikar gallery publish` first.") }
    let g = try MapGallery.read(data, trusting: [check.maintainer])
    let html = GallerySite.cards(g)
    try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(html.utf8).write(to: out, options: .atomic)
    print("\(out.path): \(g.maps.count) card(s) from gallery v\(g.serial). In templates/maps.html: {% include \"./partials/\(out.lastPathComponent)\" %}")
    return 0
}

enum GallerySite {
    static func cards(_ g: MapGallery) -> String {
        var s = "{# Made by `bikar gallery site` from gallery.json v\(g.serial): don't edit by hand. #}\n<div class=\"mp-grid\">\n"
        for e in g.browse(sort: .newest) {
            let anchor = "map-" + e.id.prefix(12)
            let main = e.main
            let r = g.ratings?.maps[e.id]
            let status = e.status == .checked ? "Checked by Bikar" : "Reviewed by " + (e.reviewer.flatMap { g.curator($0)?.name } ?? "a curator")
            s += "  <article class=\"mp-card\" aria-labelledby=\"\(anchor)\">\n"
            if let p = e.preview {
                s += "    <img class=\"mp-card__pic\" src=\"\(esc(p.url.absoluteString))\" width=\"512\" height=\"512\" alt=\"\(esc(e.name)): the map's picture.\" loading=\"lazy\">\n"
            }
            s += "    <div class=\"mp-card__body\">\n"
            s += "      <h3 id=\"\(anchor)\" class=\"mp-card__name\">\(esc(e.name))</h3>\n"
            s += "      <p class=\"mp-card__by\">By \(esc(e.author.name)) · \(status)" + (e.license.map { " · \(esc($0))" } ?? "") + " · version \(e.version)</p>\n"
            s += "      <dl class=\"mp-stats\">\n"
            if let main {
                s += "        <div><dt>Lap</dt><dd>\(km(main.length))</dd></div>\n"
                s += "        <div><dt>Climbing</dt><dd>\(Int(main.climb.rounded())) m</dd></div>\n"
            }
            for x in e.routes where x.id != main?.id {
                s += "        <div><dt>\(esc(x.name))</dt><dd>\(km(x.length)), \(Int(x.climb.rounded())) m</dd></div>\n"
            }
            s += "        <div><dt>Routes</dt><dd>\(e.routes.count)</dd></div>\n"
            if let r, r.count > 0 { s += "        <div><dt>Rating</dt><dd>\(String(format: "%.1f", r.mean)) ★ (\(r.count))</dd></div>\n" }
            s += "      </dl>\n"
            if !e.blurb.isEmpty { s += "      <p>\(esc(e.blurb))</p>\n" }
            let chips = e.tags.map(\.title) + e.koms.prefix(2).map { "KOM: \($0)" } + e.sprints.prefix(1).map { "Sprint: \($0)" }
            if !chips.isEmpty { s += "      <ul class=\"bk-chips\">" + chips.map { "<li>\(esc($0))</li>" }.joined() + "</ul>\n" }
            s += "      <div class=\"mp-card__actions\">\n"
            s += "        <a class=\"bk-btn bk-btn--sun\" href=\"\(esc(e.urls[0].absoluteString))\" download>Download the map</a>\n"
            s += "        <span class=\"mp-card__meta\">.bikarwad · \(String(format: "%.1f", Double(e.bytes) / 1_048_576)) MB</span>\n"
            s += "      </div>\n    </div>\n  </article>\n"
        }
        return s + "</div>\n"
    }

    static func km(_ m: Double) -> String { String(format: "%.1f km", m / 1000) }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "{", with: "&#123;").replacingOccurrences(of: "}", with: "&#125;")
    }
}

// MARK: - The file

/// Where the bikar tool keeps its keys and lists (~/.bikar).
private let galleryHome = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".bikar")

private func galleryURL(_ p: String) -> URL { URL(fileURLWithPath: (p as NSString).expandingTildeInPath) }

/// A key file: 64 hex characters of an Ed25519 private key.
private func galleryKey(_ file: URL) throws -> Identity {
    guard let hex = try? String(contentsOf: file, encoding: .utf8), let d = Data(hex: hex.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: d) else {
        throw MapGallery.Failure("\(file.path) isn't a key file (64 hex characters of an Ed25519 private key)")
    }
    return Identity(privateKey: key, nonce: 0)
}

/// A map from a folder or a `.bikarwad`.
private func galleryLoadMap(_ url: URL) throws -> (MapWad, isFolder: Bool) {
    if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { return (try MapWad.read(folder: url), true) }
    return (try MapWad.decode(Data(contentsOf: url)), false)
}
