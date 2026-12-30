import Foundation
import BikarCore

// bikar map from-gpx — a whole map from a GPX track: the route and its way back, real heights (the terrain's, from AWS
// Terrain Tiles, or the GPX's own), the lap's legs with named climbs and sprints, the country, OpenStreetMap's scenery,
// theme.json and preview.png. The same maker as Bikar Maps' "New Map from GPX" (BikarMaps/Create/Core/MapMaker.swift).
//
//   bikar map from-gpx <file.gpx> <folder> [--name <name>] [--author <name>] [--back loop|same|roads|straight]
//                      [--heights terrain|gpx] [--osm all|none|<layer,layer…>] [--no-names] [--time any|sunrise|day|sunset|night]
//                      [--weather any|clear|rain] [--music bright|driving|dark|spacey] [--pack] [--offline]
//
// Downloads (terrain tiles, OpenStreetMap's answers) are kept in ~/.bikar/cache. --offline uses the GPX's heights and
// nothing from OpenStreetMap.

/// Runs `bikar map from-gpx …` and returns the exit status.
func fromGPXCommand(_ argv: [String]) -> Int32 {
    let takesValue: Set<String> = ["--name", "--author", "--back", "--heights", "--osm", "--time", "--weather", "--music"]
    var options: [String: String] = [:], flags = Set<String>(), positional: [String] = []
    var i = 0
    while i < argv.count {
        let a = argv[i]
        if takesValue.contains(a), i + 1 < argv.count { options[a] = argv[i + 1]; i += 2; continue }
        if a.hasPrefix("--") { flags.insert(a) } else { positional.append(a) }
        i += 1
    }
    let layerIDs = OSMBridge.layers.map(\.id)
    let usage = """
    usage: bikar map from-gpx <file.gpx> <folder> [options]
      --name <name>          the map's name (default: the track's, or the file's)
      --author <name>        your name as the map's author (a rider-style name)
      --back <way>           how the lap gets back to its start: loop (it's already a loop), same (back the same way),
                             roads (the shortest way on OpenStreetMap's roads), straight (a straight line).
                             Default: what suits the track
      --heights <source>     terrain (AWS Terrain Tiles, with heights.png: the default) or gpx (the file's own)
      --osm <layers>         all, none, or some of: \(layerIDs.joined(separator: ",")) (default: all)
      --no-names             don't read the roads' names from OpenStreetMap (for climbs, sprints and streets)
      --time <t>             any (the rider chooses: default), sunrise, day, sunset or night
      --weather <w>          any (default), clear or rain
      --music <m>            bright, driving (default), dark or spacey
      --pack                 also write <folder>.bikarwad beside the folder
      --offline              nothing downloaded: the GPX's heights, no OpenStreetMap
    """
    func fail(_ s: String) -> Int32 {
        FileHandle.standardError.write(Data((s + "\n").utf8))
        return 1
    }
    if positional.first == "help" || flags.contains("--help") { print(usage); return 0 }
    if let bad = flags.subtracting(["--no-names", "--pack", "--offline"]).min() {
        return fail(takesValue.contains(bad) ? "\(bad) needs a value\n\(usage)" : "\(bad) isn't an option\n\(usage)")
    }
    guard positional.count == 2 else { return fail(usage) }
    func url(_ p: String) -> URL { URL(fileURLWithPath: (p as NSString).expandingTildeInPath) }
    let gpx = url(positional[0]), out = url(positional[1]).standardizedFileURL

    let track: GPXTrack, analysis: TrackAnalysis
    do {
        track = try GPXTrack(contentsOf: gpx)
        analysis = try TrackAnalysis(track)
    } catch {
        return fail("\(gpx.lastPathComponent): \(error)")
    }
    let offline = flags.contains("--offline")
    var o = MapMaker.Options(name: options["--name"] ?? track.name ?? gpx.deletingPathExtension().lastPathComponent
        .replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " "))
    if let a = options["--author"] {
        if let p = MapMaker.authorProblem(a) { return fail("--author “\(a)”: \(p)") }
        o.author = a
    }
    if let b = options["--back"] {
        guard let w = WayBack(rawValue: b) else { return fail("--back is one of loop, same, roads or straight") }
        o.wayBack = w
    } else {
        o.wayBack = analysis.recommended
        if offline && o.wayBack == .byRoads { o.wayBack = .straight }
    }
    if let h = options["--heights"] {
        guard let s = MapMaker.HeightSource(rawValue: h) else { return fail("--heights is terrain or gpx") }
        o.heights = s
    } else {
        o.heights = offline ? .gpx : .terrain
    }
    if offline && (o.heights == .terrain || o.wayBack == .byRoads) { return fail("--offline can't download the terrain or OpenStreetMap's roads") }
    switch options["--osm"] ?? (offline ? "none" : "all") {
    case "all": o.layers = Set(layerIDs)
    case "none": o.layers = []
    case let list:
        let ids = list.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
        if let bad = ids.first(where: { !layerIDs.contains($0) }) { return fail("--osm: “\(bad)” isn't a layer (\(layerIDs.joined(separator: ", ")))") }
        o.layers = Set(ids)
    }
    o.nameRoads = !flags.contains("--no-names") && !offline
    var theme: [String: JSONValue] = ["time": .string("any"), "weather": .string("any"), "music": .string("driving")]
    for (flag, key, allowed) in [("--time", "time", ["any", "sunrise", "day", "sunset", "night"]), ("--weather", "weather", ["any", "clear", "rain"]),
                                 ("--music", "music", ["bright", "driving", "dark", "spacey"])] {
        if let v = options[flag] {
            guard allowed.contains(v) else { return fail("\(flag) is one of \(allowed.joined(separator: ", "))") }
            theme[key] = .string(v)
        }
    }
    o.theme = .object(theme)
    o.cache = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".bikar/cache", isDirectory: true)
    if let existing = try? FileManager.default.contentsOfDirectory(atPath: out.path), !existing.isEmpty {
        return fail("\(out.path) already has files in it: give a new folder")
    }

    print(String(format: "%@: %@, %.1f km, %d points%@", gpx.lastPathComponent, analysis.shape.title, analysis.length / 1000, track.points.count,
                 track.hasHeights ? " with heights" : ""))
    print("    way back: \(o.wayBack.title.lowercased()) · heights: \(o.heights == .terrain ? "the terrain's" : "the GPX's")"
          + " · OpenStreetMap: \(o.layers.isEmpty ? "none" : o.layers.sorted().joined(separator: ", "))")

    // The maker is async; the CLI waits for it.
    final class Box: @unchecked Sendable { var result: Result<MapMaker.Result, Error>? }
    let box = Box()
    let done = DispatchSemaphore(value: 0)
    let made = o
    let osm: (any MapMakerOSM)? = offline ? nil : OSMBridge(cache: o.cache)
    final class Last: @unchecked Sendable { var step = "" }
    let last = Last()
    Task.detached {
        do {
            box.result = .success(try await MapMaker.make(analysis, options: made, osm: osm) { _, step in
                if step != last.step {
                    last.step = step
                    FileHandle.standardError.write(Data("    \(step)\n".utf8))
                }
            })
        } catch {
            box.result = .failure(error)
        }
        done.signal()
    }
    done.wait()
    switch box.result! {
    case .failure(let e):
        return fail("Couldn't make the map: \(e)")
    case .success(let r):
        do {
            try MapMaker.write(r.files, to: out)
        } catch {
            return fail("\(error)")
        }
        print("\(out.path)/  \(r.summary)")
        print("    " + r.files.keys.sorted().prefix(12).joined(separator: ", ") + (r.files.count > 12 ? " … (\(r.files.count) files)" : ""))
        for route in r.report.routes {
            print(String(format: "    %@: %.2f km lap, %.0f m up · %@", route.name, route.lapLength / 1000, route.ascent, route.banners.joined(separator: " · ")))
        }
        for b in r.brought { print("    from OpenStreetMap: \(b)") }
        if let d = r.osmDate { print("    \(OSMAge.words(d))") }
        for n in r.notes { print("    note: \(n)") }
        let warnings = r.report.warnings.filter { !$0.message.hasPrefix("unsigned") }
        for w in warnings.prefix(8) { print("    \(w)") }
        print("    checks out: \(r.report.errors.count) errors, \(warnings.count) warnings (besides being unsigned)")
        if flags.contains("--pack") {
            let file = out.deletingLastPathComponent().appendingPathComponent(out.lastPathComponent).appendingPathExtension(MapWad.fileExtension)
            do {
                try MapWad(files: r.files).write(to: file)
                print("\(file.path)  id \(MapWad(files: r.files).contentID)")
            } catch {
                return fail("\(error)")
            }
        }
        return 0
    }
}
