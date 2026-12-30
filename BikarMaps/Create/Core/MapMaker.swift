import Foundation
import simd
import BikarCore

/// Bikar Maps' map maker: a GPX track into a whole map (AGENTS.md's `.bikarwad`): the route and its way back, the real
/// heights (the GPX's own, or the terrain's from AWS Terrain Tiles with `heights.png`), the lap's legs with its climbs
/// named and sprints on flat straights, the country, OpenStreetMap's scenery (through `MapMakerOSM`), `theme.json` and
/// the card's picture. Foundation only: the app's wizard and `bikar map from-gpx` share it.
enum MapMaker {
    /// Where the heights come from.
    enum HeightSource: String, CaseIterable, Identifiable, Sendable {
        /// The terrain's (AWS Terrain Tiles, downloaded): the ground round the route too, as `heights.png`.
        case terrain
        /// The GPX file's own `ele`.
        case gpx
        var id: String { rawValue }
        var title: String { self == .terrain ? "From the terrain" : "From the GPX file" }
    }

    struct Options: Sendable {
        var name: String
        /// map.json's id (and the route's); nil: made from the name.
        var id: String?
        /// The author's name (a rider-style name, 2–16 characters).
        var author = "Map Maker"
        var wayBack: WayBack = .asRecorded
        var heights: HeightSource = .terrain
        /// Read OpenStreetMap's road names along the route: for its climbs and sprints, and the street you're on.
        var nameRoads = true
        /// OpenStreetMap's layers to bring in (`MapMakerOSM.layers`' ids). Empty: none.
        var layers: Set<String> = []
        /// theme.json.
        var theme: JSONValue = .object(["time": .string("any"), "weather": .string("any"), "music": .string("driving")])
        /// Where downloads are kept (terrain tiles, OpenStreetMap's answers).
        var cache: URL?
        /// map.json's `created` (today, if nil).
        var created: String?

        init(name: String) { self.name = name }
    }

    /// A made map: its files, as they'd be packed, and the check of them.
    struct Result: Sendable {
        var files: [String: Data]
        var report: MapReport
        /// What was made, in a line ("A 42.3 km loop, 650 m up, 2 climbs and 2 sprints").
        var summary: String
        /// Things the maker should know (a layer that couldn't be brought in, a road kept well off the real ground).
        var notes: [String] = []
        /// What OpenStreetMap brought in, a line each ("412 buildings in 18 squares").
        var brought: [String] = []
        /// When OpenStreetMap's data in it was OpenStreetMap's own (the oldest of it), if there's any.
        var osmDate: Date?
        var id: String
    }

    typealias Progress = @Sendable (Double, String) -> Void

    // MARK: Making

    /// Makes the map. `osm` answers OpenStreetMap's questions (nil: none are asked); `terrain` gives the ground's heights
    /// (nil: AWS Terrain Tiles, downloaded into the cache).
    static func make(_ a: TrackAnalysis, options o: Options, osm: (any MapMakerOSM)? = nil, terrain: (any TerrainSource)? = nil,
                     progress: @escaping Progress = { _, _ in }) async throws -> Result {
        let frame = a.frame
        var notes: [String] = a.track.notes, brought: [String] = []
        var usedOSM = false
        progress(0.02, "Reading the track…")
        let name = try title(o.name)
        let id = o.id ?? slug(name)
        guard MapText.isIdentifier(id) else { throw MapMakerError("“\(id)” can't be a map's id: 2–40 of a–z, 0–9 and hyphens.") }
        let author = authorProblem(o.author) == nil ? NameRules.tidy(o.author) : "Map Maker"

        // 1. The loop: the track and its way back.
        var roadsBack: [SIMD2<Double>]?
        if o.wayBack == .byRoads {
            guard let osm else { throw MapMakerError("Finding the way back by the roads needs OpenStreetMap, which isn't available here. Choose “A straight line back” or “Back the same way”.") }
            progress(0.05, "Finding the way back by the roads…")
            let end = a.path[a.path.count - 1], start = a.path[0]
            let apart = simd_distance(end, start)
            guard apart < 60_000 else { throw MapMakerError("The track ends \(km(apart)) from its start: too far to find a way back by the roads. Choose “Back the same way” or “A straight line back”.") }
            let margin = max(1500, apart * 0.4)
            let lo = simd_min(end, start) - margin, hi = simd_max(end, start) + margin
            let nw = frame.latLon(lo), se = frame.latLon(hi)
            let ways = try await osm.roads(south: se.x, west: nw.y, north: nw.x, east: se.y, frame: frame)
            usedOSM = true
            guard let r = RoadRouter.route(from: end, to: start, ways: ways), r.count >= 2 else {
                throw MapMakerError("No roads were found joining the track's end back to its start (\(km(apart)) apart). Choose “Back the same way” or “A straight line back”.")
            }
            roadsBack = r
        }
        try Task.checkCancellation()
        // The shortest way back is often the road you came by (one road up a mountain): then it's ridden back exactly
        // the same way, as one road.
        var wayBack = o.wayBack
        if wayBack == .byRoads, let r = roadsBack, LoopPath.retraces(r, a.path) {
            wayBack = .sameWay
            brought.append("The shortest way back is the road you came by, so it's ridden back the same way")
        }
        let loop = try LoopPath(a, wayBack: wayBack, roads: roadsBack)
        let start = loop.startIndex()
        let ringPts = (0..<loop.points.count).map { loop.points[(start + $0) % loop.points.count] }
        let ringEle = (0..<loop.ele.count).map { loop.ele[(start + $0) % loop.ele.count] }
        let control = loop.controlPoints(start: start)

        // 2. The box: a square round the loop with room for the country.
        var lo = SIMD2(repeating: Double.greatestFiniteMagnitude), hi = -lo
        for p in ringPts { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        let span = max(hi.x - lo.x, hi.y - lo.y)
        // Room round the route for the country you see from it (the ground beyond the grid only keeps its edge's height).
        let margin = max(2500, span * 0.3)
        let size = min(((span + 2 * margin) / 10).rounded(.up) * 10, 200_000)
        guard span + 2 * margin <= 200_000 else { throw MapMakerError("The track spans \(km(span)): a map is at most 200 km across.") }
        let mid = (lo + hi) / 2
        let origin = ((mid - size / 2) / 10).rounded(.down) * 10
        let box = (origin: origin, size: size)
        let tightest = loop.tightestBend()

        // 3. The road as the ride draws it, and the lap it makes.
        func routeJSON(legs: [JSONValue], startHeight: Double, streets: [(start: Double, name: String)]) -> JSONValue {
            var r: [String: JSONValue] = ["id": .string(String(id.prefix(40))), "name": .string(name), "points": .pts(control.map(tidy)),
                                          "legs": .array(legs)]
            if startHeight != 0 { r["startHeight"] = .number((startHeight * 10).rounded() / 10) }
            if !streets.isEmpty { r["streets"] = .array(streets.map { .object(["start": .number(($0.start * 10_000).rounded() / 10_000), "name": .string($0.name)]) }) }
            return .object(r)
        }
        var world: [String: JSONValue] = [
            "box": .object(["origin": .pt(box.origin), "size": .number(box.size)]),
            "geo": .object(["origin": .pt(frame.origin)]),
            "tightestBend": .number(tightest),
        ]
        if loop.bothWays { world["oneRoadBothWays"] = .bool(true) }
        func mapJSON(world: [String: JSONValue], route: JSONValue, blurb: String, license: String, credits: String?) -> JSONValue {
            var m: [String: JSONValue] = ["format": .number(2), "id": .string(id), "name": .string(name), "version": .number(1),
                                          "created": .string(o.created ?? today()), "author": .object(["name": .string(author)]),
                                          "license": .string(license), "world": .object(world), "routes": .array([route])]
            if !blurb.isEmpty { m["blurb"] = .string(blurb) }
            if let credits, !credits.isEmpty { m["credits"] = .string(credits) }
            return .object(m)
        }
        let probe = mapJSON(world: world, route: routeJSON(legs: [.object(["length": .number(1000), "grade": .number(0)])], startHeight: 0, streets: []),
                            blurb: "", license: "CC-BY-4.0", credits: nil)
        var warnings: [MapIssue] = []
        let probeFile = try MapFile(json: probe, warnings: &warnings)
        let design = RouteDesign(file: probeFile, route: probeFile.routes[0])
        let line = design.polyline()
        let drawn = (line.cum.last ?? 0) * box.size
        let target = (drawn / 10).rounded() * 10
        guard target >= 2000 else { throw MapMakerError("The lap would be only \(km(drawn)) round: a lap is 2 to 300 km. Choose a longer track, or “Back the same way” to double it.") }
        guard target <= 300_000 else { throw MapMakerError("The lap would be \(km(drawn)) round: a lap is at most 300 km.") }
        let count = max(Int((drawn / 10).rounded()), 16)
        let step = drawn / Double(count)
        let road: [SIMD2<Double>] = (0..<count).map { RouteDesign.point(line, at: Double($0) / Double(count)) * box.size + box.origin }
        try Task.checkCancellation()

        // 4. Heights: the terrain's grid, or the GPX's along the loop.
        var grid: HeightGrid?
        var gridSamples: [Float] = []
        var gridSize = (w: 0, h: 0, cell: 0.0)
        var raw: [Double]
        var offset = 0.0
        switch o.heights {
        case .terrain:
            progress(0.1, "Downloading the terrain's heights…")
            // 10 m between samples, coarser for big boxes: at most 2,400 a side (11.5 MB while ridden, as Velora's).
            let cell = max(10, (box.size / 2400 / 5).rounded(.up) * 5)
            let w = Int((box.size / cell).rounded(.up)) + 1
            let tiles = terrain ?? TerrainTiles(cache: o.cache.map { $0.appendingPathComponent("terrain", isDirectory: true) })
            let nw = frame.latLon(box.origin - cell * 2), se = frame.latLon(box.origin + box.size + cell * 2)
            let dem = try await tiles.dem(south: se.x, west: nw.y, north: nw.x, east: se.y, metresPerPixel: cell) { f in
                progress(0.1 + 0.3 * f, "Downloading the terrain's heights…")
            }
            progress(0.4, "Laying out the ground…")
            var s = [Float](repeating: 0, count: w * w)
            for j in 0..<w {
                for i in 0..<w {
                    let ll = frame.latLon(box.origin + SIMD2(Double(i), Double(j)) * cell)
                    s[j * w + i] = Float(dem.height(lat: ll.x, lon: ll.y))
                }
                if j % 64 == 0 { try Task.checkCancellation() }
            }
            gridSamples = s
            gridSize = (w, w, cell)
            let g0 = quantise(s, w: w, h: w, origin: box.origin, cell: cell, offset: 0, floor: nil)
            raw = road.map { g0.height(atMetres: $0) }
            // A road at or under the sea (a polder, a causeway) is lifted clear of it, with the ground round it.
            if let lowest = raw.min(), lowest < 1 { offset = 1 - lowest }
            grid = offset == 0 ? g0 : quantise(s, w: w, h: w, origin: box.origin, cell: cell, offset: offset, floor: nil)
            raw = raw.map { $0 + offset }
        case .gpx:
            guard ringEle.contains(where: { $0 != nil }) else {
                throw MapMakerError("This GPX file has no heights in it. Choose “From the terrain” for the heights.")
            }
            let filled = fillHeights(ringEle, ringPts)
            let at = ProfileFitter.follow(road, along: ringPts)
            raw = at.map { ProfileFitter.value(filled, at: $0) }
            if let lowest = raw.min(), lowest < 1 { offset = 1 - lowest; raw = raw.map { $0 + offset } }
        }
        try Task.checkCancellation()

        // 5. The profile and its legs.
        progress(0.45, "Fitting the lap's profile…")
        let sigma = (o.heights == .terrain ? 40 : 60) / step
        var prof = ProfileFitter.smooth(raw, sigma: sigma, circular: true)
        prof = ProfileFitter.limitSlopes(prof, step: step, maxGrade: ProfileFitter.roadGrade(surveyed: o.heights == .terrain))
        let tolerance = o.heights == .terrain ? 1.5 : 2.0, minLeg = target < 8000 ? 30.0 : 50.0
        var legs: [ProfileFitter.Leg]
        if let turn = loop.turn, let mirror = mirrorAxes(road: road, ring: ringPts, turn: turn, start: start, count: loop.points.count) {
            // There and back on one road: the profile is the way out's, mirrored, so both passes are at one height
            // wherever they are (as the ride draws them), and the ground can meet both.
            for k in 0..<count {
                let m = ((2 * mirror.turn - k) % count + count) % count
                if m > k { let avg = (prof[k] + prof[m]) / 2; prof[k] = avg; prof[m] = avg }
            }
            let span = ((mirror.turn - mirror.axis) % count + count) % count
            let half = (0...span).map { prof[(mirror.axis + $0) % count] }
            let out = ProfileFitter.joinBothWays(ProfileFitter.fit(half, step: step, tolerance: tolerance, minLeg: minLeg, closed: false))
            let whole = ProfileFitter.mirrored(out)
            let axisToStart = Double((count - mirror.axis) % count) * step * whole.reduce(0) { $0 + $1.length } / (2 * Double(span) * step)
            legs = ProfileFitter.finish(ProfileFitter.rotated(whole, by: axisToStart), target: target)
        } else {
            legs = ProfileFitter.finish(ProfileFitter.fit(prof, step: step, tolerance: tolerance, minLeg: minLeg), target: target)
            // A climb that eases for a hairpin is still one climb.
            legs = ProfileFitter.joinClimbs(legs).map { var l = $0; l.grade = (l.grade * 100).rounded() / 100; return l }
        }

        let startHeight = prof[0]

        // 6. The roads' names along the lap.
        var streets: [(start: Double, name: String)] = []
        var names: [String?] = []
        if o.nameRoads, let osm {
            progress(0.5, "Reading the roads' names…")
            do {
                let ways = try await corridorRoads(road, frame: frame, osm: osm)
                names = RoadNames.along(road, ways: ways)
                streets = RoadNames.streets(names, step: step)
                usedOSM = true
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                notes.append("The roads' names couldn't be read from OpenStreetMap (\(error)); the climbs have names of their own.")
            }
        }
        func nameAt(_ d: Double) -> String? {
            guard !names.isEmpty else { return nil }
            let i = Int((d / target * Double(names.count)).rounded(.down))
            return names[min(max(i, 0), names.count - 1)]
        }
        /// The road a stretch is mostly on.
        func nameOver(_ a: Double, _ b: Double) -> String? {
            guard !names.isEmpty, b > a else { return nil }
            let i0 = max(Int(a / target * Double(names.count)), 0), i1 = min(Int(b / target * Double(names.count)), names.count - 1)
            guard i1 >= i0 else { return nil }
            var count: [String: Int] = [:]
            for i in i0...i1 { if let n = names[i] { count[n, default: 0] += 1 } }
            return count.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key
        }

        // 7. Sprints on flat straights, then the climbs' names.
        let sprintCount = target < 4000 ? 1 : min(4, Int(target / 12_000) + 1)
        let sprintLength = target < 6000 ? 200.0 : (target > 40_000 ? 400 : 300)
        let spans = ProfileFitter.sprintSpans(legs: legs, drawn: road, step: step, count: sprintCount, length: sprintLength)
        // Names a map may carry (the word filter reads digits as letters, so no numbers): a second of the same is "II".
        var used = Set<String>()
        func unique(_ s: String, or fallback: String) -> String {
            let base = MapText.problem(s, .label) == nil ? s : fallback
            for suffix in ["", " II", " III", " IV", " V", " VI", " VII", " VIII", " IX", " X"] {
                let n = base + suffix
                if !used.contains(n), MapText.problem(n, .label) == nil { used.insert(n); return n }
            }
            return base
        }
        let ordinals = ["First", "Second", "Third", "Fourth", "Fifth"]
        let sprintNames = spans.enumerated().map { k, span -> String in
            let mid = (span.lowerBound + span.upperBound) / 2
            let plain = span.upperBound >= target - 1 ? "Finish Sprint" : "\(ordinals[min(k, ordinals.count - 1)]) Sprint"
            if let street = nameAt(mid), street.count <= 41 { return unique("\(street) Sprint", or: plain) }
            return unique(plain, or: "Sprint")
        }
        legs = ProfileFitter.insertSprints(legs, spans, names: sprintNames)
        let climbs = ProfileFitter.climbs(legs)
        let marks = a.track.waypoints.map { (frame.metres(lat: $0.lat, lon: $0.lon), $0.name) }
        for c in climbs {
            let top = road[min(Int(c.end / target * Double(road.count)), road.count - 1)]
            var n: String?
            let plain = c.grade >= 7 && c.length < 2500 ? "The Wall" : (c.length >= 4000 ? "The Long Climb" : (c.length < 1000 ? "The Ramp" : "The Climb"))
            if let m = marks.first(where: { simd_distance($0.0, top) < 300 }), let w = RoadNames.clean(m.1), w.count <= 39 { n = "Climb to \(w)" }
            if n == nil, let street = nameOver(c.start, c.end) { n = street }
            legs[c.leg].name = unique(n ?? plain, or: plain)
        }

        // 8. The country: by height (and OpenStreetMap's land use, below).
        let lat = frame.origin.x
        let flavour = OSMLand.feel(latitude: lat, longitude: frame.origin.y, altitude: nil).rawValue
        var regions = altitudeRegions(road: road, heights: prof, step: step, target: target, lat: lat, flavour: flavour, box: box)

        // 9. OpenStreetMap's scenery.
        var files: [String: Data] = [:]
        var lakes: [JSONValue] = [], coasts: [[SIMD2<Double>]] = [], rivers: [JSONValue] = [], villages: [JSONValue] = []
        var follow = Set(regions.map(\.biome)).count > 1
        var osmCredit: String?
        if !o.layers.isEmpty, let osm {
            try Task.checkCancellation()
            progress(0.55, "Bringing in OpenStreetMap…")
            let mean = line.pts.reduce(SIMD2<Double>.zero, +) / Double(max(line.pts.count, 1))
            let g = grid
            // Without a grid: the nearest road point's height.
            let nearest = NearestHeight(road: road, heights: prof)
            let ground: @Sendable (SIMD2<Double>) -> Double = { p in g?.height(atMetres: p) ?? nearest(p) }
            let req = SceneryRequest(name: name, routeNames: [name], geo: frame.origin, box: box,
                                     routes: [line.pts.map { $0 * box.size + box.origin }], worldOrigin: box.origin + mean * box.size,
                                     layers: o.layers, ground: ground, cache: o.cache)
            do {
                let s = try await osm.scenery(req) { f, what in progress(0.55 + 0.35 * f, what) }
                files.merge(s.files) { _, new in new }
                lakes = s.lakes
                coasts = s.coasts
                // (Its water falls with the ground, so only on the terrain's own heights.)
                rivers = grid == nil ? [] : Array(s.rivers.prefix(1))
                villages = s.villages
                if !s.regions.isEmpty {
                    regions = s.regions + regions.filter { $0.biome == "alpine" || $0.biome == "snow" }
                    follow = s.followRegions || follow
                }
                osmCredit = s.credit
                usedOSM = true
                brought += s.notes
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                notes.append("OpenStreetMap's scenery couldn't be brought in (\(error)). The map has its route, heights and country; add scenery later in Plan or Look.")
            }
        }
        try Task.checkCancellation()

        // 10. The ground's grid, now that the sea's known: without coasts nothing lies under the sea. Near the road the
        // ground is eased onto it (a cutting or an embankment), so it meets the road where the road can't follow the real
        // ground (a hairpin cut into a mountainside, a slope kept to what a road can be).
        if !gridSamples.isEmpty {
            // The road's heights as the ride will have them: the lap built from the finished legs, as every phone builds it.
            var rideHeights = prof
            var w: [MapIssue] = []
            let draft = mapJSON(world: world, route: routeJSON(legs: legs.map(\.json), startHeight: startHeight, streets: []), blurb: "", license: "CC-BY-4.0", credits: nil)
            if let f = try? MapFile(json: draft, warnings: &w), let r = f.routes.first {
                let lap = MapLap.of(RouteDesign(file: f, route: r, id: "maker-\(UUID().uuidString.prefix(12))"))
                let e0 = lap.course.elevation(at: 0)
                rideHeights = (0..<count).map { startHeight + lap.course.elevation(at: Double($0) / Double(count) * lap.length) - e0 }
            }
            easeOntoRoad(&gridSamples, w: gridSize.w, h: gridSize.h, origin: box.origin, cell: gridSize.cell, road: road, heights: rideHeights.map { $0 - offset })
            grid = quantise(gridSamples, w: gridSize.w, h: gridSize.h, origin: box.origin, cell: gridSize.cell, offset: offset, floor: coasts.isEmpty ? 0.3 : nil)
        }

        // 11. map.json.
        progress(0.92, "Writing the map…")
        var terrain: [String: JSONValue] = [:]
        if let grid {
            terrain["base"] = .object(["origin": .pt(grid.origin), "cell": .number(grid.cell), "low": .number(grid.low), "high": .number(grid.high)])
            files[HeightGrid.fileName] = HeightGrid.encodePNG(width: grid.width, height: grid.height, samples: grid.samples)
        }
        if !lakes.isEmpty { terrain["lakes"] = .array(lakes) }
        if !coasts.isEmpty { terrain["coasts"] = .array(coasts.map { .pts($0.map(tidy)) }) }
        if !terrain.isEmpty { world["terrain"] = .object(terrain) }
        world["regions"] = .array(regions.map(\.json))
        if follow { world["followRegions"] = .bool(true) }
        if !rivers.isEmpty { world["rivers"] = .array(rivers) }
        if !villages.isEmpty { world["villages"] = .array(villages) }

        let (_, hs) = ProfileFitter.heights(legs)
        let ascent = zip(hs, hs.dropFirst()).reduce(0) { $0 + max($1.1 - $1.0, 0) }
        let sprintTotal = legs.filter(\.sprint).count
        let kind = wayBack == .sameWay ? "out-and-back ride" : "loop"
        var blurb = String(format: "A %.1f km %@ with %.0f m of climbing", target / 1000, kind, ascent)
        var bits: [String] = []
        if !climbs.isEmpty { bits.append("\(climbs.count) timed climb\(climbs.count == 1 ? "" : "s")") }
        if sprintTotal > 0 { bits.append("\(sprintTotal) sprint\(sprintTotal == 1 ? "" : "s")") }
        if !bits.isEmpty { blurb += ", " + bits.joined(separator: " and ") }
        blurb += ". Made from a GPX track with Bikar Maps."
        if MapText.problem(blurb, .blurb) != nil { blurb = "" }
        var creditParts: [String] = []
        if usedOSM { creditParts.append("Map data © OpenStreetMap contributors (ODbL).") }
        if o.heights == .terrain { creditParts.append(TerrainTiles.credit) }
        if let c = osmCredit, !c.isEmpty, !creditParts.contains(c), !(c.contains("OpenStreetMap contributors") && c.count < 60) { creditParts.append(c) }
        var credits = creditParts.joined(separator: " ")
        while credits.count > 200 || MapText.problem(credits, .credits) != nil, creditParts.count > 1 {
            creditParts.removeLast()
            credits = creditParts.joined(separator: " ")
        }
        let routeLegs = legs.map(\.json)
        let map = mapJSON(world: world, route: routeJSON(legs: routeLegs, startHeight: startHeight, streets: streets.count <= 1_000 ? streets : []),
                          blurb: blurb, license: usedOSM ? "ODbL-1.0" : "CC-BY-4.0", credits: credits.isEmpty ? nil : credits)
        files[MapWad.mapEntry] = map.prettyData
        files["theme.json"] = o.theme.prettyData

        // 12. The card.
        progress(0.95, "Drawing the card…")
        let cardRegions = regions.map { (centre: $0.centre, radius: $0.radius, biome: $0.biome) }
        let lakePolys: [[SIMD2<Double>]] = lakes.compactMap { v in
            guard case .object(let l) = v, case .array(let pts)? = l["points"] else { return nil }
            return pts.compactMap { p -> SIMD2<Double>? in
                guard case .array(let xy) = p, xy.count == 2, case .number(let x) = xy[0], case .number(let y) = xy[1] else { return nil }
                return SIMD2(x, y)
            }
        }
        if let card = MapCard.png(MapCard.Input(name: name, road: road, legs: legs, grid: grid, regions: cardRegions, lakes: lakePolys, startHeight: startHeight)) {
            files["preview.png"] = card
        }

        // 13. The check, as Bikar makes it.
        progress(0.97, "Checking the map…")
        let report = MapValidation.check(wad: MapWad(files: files), stop: .within())
        try Task.checkCancellation()
        if !report.ok {
            let errs = report.errors.prefix(4).map(\.description).joined(separator: "\n")
            throw MapMakerError("The map didn't pass Bikar's check:\n\(errs)")
        }
        if let h = report.heights, h.roadGap > 30 {
            notes.append(String(format: "To keep every slope to %.0f%%, the road stands up to %.0f m off the real ground in places (%@); the ground beside it banks up or down to meet it.", ProfileFitter.roadGrade(surveyed: o.heights == .terrain), h.roadGap, h.roadGapAt))
        }
        progress(1, "Done")
        let summary = String(format: "%.1f km lap, %.0f m up", target / 1000, ascent)
            + (climbs.isEmpty ? "" : ", \(climbs.count) climb\(climbs.count == 1 ? "" : "s")")
            + (sprintTotal == 0 ? "" : ", \(sprintTotal) sprint\(sprintTotal == 1 ? "" : "s")")
        return Result(files: files, report: report, summary: summary, notes: notes, brought: brought, osmDate: usedOSM ? osm?.dataDate : nil, id: id)
    }

    /// Writes a made map's files into `folder` (made if need be; it must be empty or not exist).
    static func write(_ files: [String: Data], to folder: URL) throws {
        let fm = FileManager.default
        if let existing = try? fm.contentsOfDirectory(atPath: folder.path), !existing.filter({ !$0.hasPrefix(".") }).isEmpty {
            throw MapMakerError("\(folder.path) already has files in it: choose an empty folder or a new name.")
        }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for (path, data) in files {
            let u = folder.appendingPathComponent(path)
            try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: u, options: .atomic)
        }
    }

    // MARK: Pieces

    /// A map name as map.json allows it (2–40 Latin letters, digits and a little punctuation).
    static func title(_ raw: String) throws -> String {
        let s = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if let p = MapText.problem(s, .title) {
            if let cleaned = RoadNames.clean(s), cleaned.count >= 2, cleaned.count <= 40, MapText.problem(cleaned, .title) == nil { return cleaned }
            throw MapMakerError("The name “\(s)” won't do: \(p).")
        }
        return s
    }

    /// Why an author's name won't do (as Bikar's check reads it: a rider-style name), or nil.
    static func authorProblem(_ s: String) -> String? {
        switch NameRules.check(s) {
        case nil: return nil
        case .reserved?: return "that name is kept for Bikar's own maps"
        case let p?: return p.message
        }
    }

    /// An id from a name: "Box Hill Loop" → "box-hill-loop".
    static func slug(_ name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        let s = folded.map { ($0.isASCII && ($0.isLetter || $0.isNumber)) ? String($0) : "-" }.joined()
            .split(separator: "-").joined(separator: "-")
        var id = String(s.prefix(40))
        while id.hasSuffix("-") { id.removeLast() }
        return MapText.isIdentifier(id) ? id : "gpx-map"
    }

    static func today() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    static func km(_ m: Double) -> String { String(format: "%.1f km", m / 1000) }

    /// A point to the centimetre.
    static func tidy(_ p: SIMD2<Double>) -> SIMD2<Double> { (p * 100).rounded(.toNearestOrAwayFromZero) / 100 }

    /// Heights for every point of the loop: the GPX's where it has them, the rest (a way back) straight between the
    /// known heights either side, by distance round the loop.
    static func fillHeights(_ e: [Double?], _ pts: [SIMD2<Double>]) -> [Double] {
        let n = e.count
        guard n > 0, let anyKnown = e.firstIndex(where: { $0 != nil }) else { return [Double](repeating: 0, count: n) }
        if e.allSatisfy({ $0 != nil }) { return e.map { $0! } }
        var cum = [0.0]
        for i in 1..<n { cum.append(cum[i - 1] + simd_distance(pts[i - 1], pts[i])) }
        let ring = cum[n - 1] + simd_distance(pts[n - 1], pts[0])
        // The known point before and after each point, round the loop.
        var prev = [Int](repeating: anyKnown, count: n), next = [Int](repeating: anyKnown, count: n)
        var last = anyKnown
        for k in 0..<(2 * n) { let i = (anyKnown + k) % n; if e[i] != nil { last = i }; prev[i] = last }
        last = anyKnown
        for k in 0..<(2 * n) { let i = ((anyKnown - k) % n + n) % n; if e[i] != nil { last = i }; next[i] = last }
        func along(_ a: Int, _ b: Int) -> Double { let d = cum[b] - cum[a]; return d >= 0 ? d : d + ring }
        return (0..<n).map { i in
            if let h = e[i] { return h }
            let a = prev[i], b = next[i]
            let total = along(a, b)
            return total > 1e-9 ? e[a]! + (e[b]! - e[a]!) * along(a, i) / total : e[a]!
        }
    }

    /// For a lap ridden there and back on one road: the drawn samples where it turns, and where the way out began (the
    /// other end of the mirror), found by following the drawn road along the loop.
    static func mirrorAxes(road: [SIMD2<Double>], ring: [SIMD2<Double>], turn: Int, start: Int, count: Int) -> (turn: Int, axis: Int)? {
        let n = ring.count
        guard n == count, road.count > 4 else { return nil }
        let at = ProfileFitter.follow(road, along: ring)
        func nearest(_ q: Double) -> Int {
            var best = 0, bd = Double.infinity
            for (k, x) in at.enumerated() {
                let d = min(abs(x - q), Double(n) - abs(x - q))
                if d < bd { bd = d; best = k }
            }
            return best
        }
        let qTurn = Double(((turn - start) % n + n) % n), qAxis = Double((n - start) % n)
        let t = nearest(qTurn), a = nearest(qAxis)
        return t != a ? (t, a) : nil
    }

    /// Eases a height grid onto the road near it: within `inner` metres of the road the ground is the road's height (the
    /// road's nearby points weighed by distance, steeply, so ground between two passes of a hairpin slopes from one to the
    /// other but the road's own point rules on it), blending back to the grid's own by `outer` metres.
    static func easeOntoRoad(_ s: inout [Float], w: Int, h: Int, origin: SIMD2<Double>, cell: Double, road: [SIMD2<Double>], heights: [Double],
                             inner: Double = 10, outer: Double = 40) {
        guard road.count == heights.count, road.count > 1 else { return }
        let index = SpatialIndex(road, cell: outer)
        var lo = SIMD2(repeating: Double.greatestFiniteMagnitude), hi = -lo
        for p in road { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        let i0 = max(Int(((lo.x - outer - origin.x) / cell).rounded(.down)), 0), i1 = min(Int(((hi.x + outer - origin.x) / cell).rounded(.up)), w - 1)
        let j0 = max(Int(((lo.y - outer - origin.y) / cell).rounded(.down)), 0), j1 = min(Int(((hi.y + outer - origin.y) / cell).rounded(.up)), h - 1)
        guard i0 <= i1, j0 <= j1 else { return }
        for j in j0...j1 {
            for i in i0...i1 {
                let p = origin + SIMD2(Double(i), Double(j)) * cell
                let near = index.within(p, outer)
                guard !near.isEmpty else { continue }
                var dmin = Double.infinity, ws = 0.0, hs = 0.0
                for k in near {
                    let d = simd_distance(road[k], p)
                    dmin = min(dmin, d)
                    let wk = 1 / max(d * d * d * d, 1)
                    ws += wk
                    hs += wk * heights[k]
                }
                let t = min(max((dmin - inner) / (outer - inner), 0), 1)
                let blend = 1 - t * t * (3 - 2 * t)
                let k = j * w + i
                s[k] += Float((hs / ws - Double(s[k])) * blend)
            }
        }
    }

    /// The nearest road point's height, for places away from the road on a map without a height grid.
    struct NearestHeight: Sendable {
        let index: SpatialIndex
        let heights: [Double]
        init(road: [SIMD2<Double>], heights: [Double]) {
            // A point every 50 m or so is plenty.
            let every = max(road.count / max(Int(TrackAnalysis.pathLength(road) / 50), 1), 1)
            let picks = Array(stride(from: 0, to: min(road.count, heights.count), by: every))
            index = SpatialIndex(picks.map { road[$0] }, cell: 250)
            self.heights = picks.map { heights[$0] }
        }
        func callAsFunction(_ p: SIMD2<Double>) -> Double {
            guard !heights.isEmpty else { return 0 }
            if let i = index.nearest(p, within: 250) ?? index.nearest(p, within: 1000) { return heights[i] }
            var best = 0, bd = Double.infinity
            for (i, q) in index.points.enumerated() {
                let d = simd_distance_squared(q, p)
                if d < bd { bd = d; best = i }
            }
            return heights[best]
        }
    }

    /// Heights as heights.png's 16-bit samples (and the grid they make), `offset` added and, with `floor`, nothing under it.
    static func quantise(_ s: [Float], w: Int, h: Int, origin: SIMD2<Double>, cell: Double, offset: Double, floor: Double?) -> HeightGrid {
        var v = s.map { Double($0) + offset }
        if let floor { v = v.map { max($0, floor) } }
        let lo = ((v.min() ?? 0) - 1).rounded(.down), hi = max(((v.max() ?? 1) + 1).rounded(.up), lo + 2)
        let samples = v.map { UInt16(min(max(($0 - lo) / (hi - lo) * 65535, 0), 65535).rounded()) }
        return HeightGrid(width: w, height: h, origin: origin, cell: cell, low: lo, high: hi, samples: samples)
    }

    /// A region of the map's country.
    struct Region: Sendable {
        var name: String
        var biome: String
        var centre: SIMD2<Double>
        var radius: Double
        var flavour: String?
        var json: JSONValue {
            var o: [String: JSONValue] = ["name": .string(name), "biome": .string(biome), "centre": .pt(tidy(centre)), "radius": .number(radius.rounded())]
            if let flavour { o["flavour"] = .string(flavour) }
            return .object(o)
        }
    }

    /// The country by height along the road: countryside low down, mountains higher up (lower nearer the poles), snow
    /// at the top. One region if it's all the same; otherwise one every stretch, so the country follows the road.
    static func altitudeRegions(road: [SIMD2<Double>], heights: [Double], step: Double, target: Double, lat: Double, flavour: String,
                                box: (origin: SIMD2<Double>, size: Double)) -> [Region] {
        let alpineAt = abs(lat) > 58 ? 500.0 : (abs(lat) > 50 ? 900 : 1300)
        let snowAt = abs(lat) > 58 ? 1100.0 : (abs(lat) > 50 ? 1900 : 2500)
        func biome(_ h: Double) -> String { h >= snowAt ? "snow" : (h >= alpineAt ? "alpine" : "village") }
        let every = max(1500, target / 16)
        var picks: [(p: SIMD2<Double>, b: String)] = []
        var d = 0.0
        while d < target {
            let i = min(Int(d / step), road.count - 1)
            picks.append((road[i], biome(heights[min(i, heights.count - 1)])))
            d += every
        }
        let kinds = Set(picks.map(\.b))
        if kinds.count <= 1 {
            let b = kinds.first ?? "village"
            return [Region(name: b == "village" ? "Countryside" : (b == "alpine" ? "Mountains" : "Snowfields"), biome: b,
                           centre: box.origin + box.size / 2, radius: box.size * 0.75, flavour: b == "village" ? flavour : "alpine")]
        }
        return picks.map { p in
            Region(name: p.b == "village" ? "Countryside" : (p.b == "alpine" ? "Mountains" : "Snowfields"), biome: p.b, centre: p.p,
                   radius: every * 0.9, flavour: p.b == "village" ? flavour : "alpine")
        }
    }

    /// OpenStreetMap's roads along the lap: the route in stretches of about 8 km, each stretch's bounds and 150 m round
    /// it, so a long route doesn't ask for a whole county's roads.
    static func corridorRoads(_ road: [SIMD2<Double>], frame: GeoFrame, osm: any MapMakerOSM) async throws -> [RoadWay] {
        var out: [Int64: RoadWay] = [:]
        let per = max(Int(8000 / 10), 1)
        var i = 0
        while i < road.count {
            let chunk = road[i..<min(i + per + 1, road.count)]
            var lo = chunk.first!, hi = lo
            for p in chunk { lo = simd_min(lo, p); hi = simd_max(hi, p) }
            let nw = frame.latLon(lo - 150), se = frame.latLon(hi + 150)
            for w in try await osm.roads(south: se.x, west: nw.y, north: nw.x, east: se.y, frame: frame) { out[w.id] = w }
            i += per
        }
        return Array(out.values)
    }
}

// MARK: - OpenStreetMap, as the maker asks of it

/// What the map maker asks of OpenStreetMap: roads (for the way back and the roads' names) and scenery. `OSMBridge`
/// (beside Create/OSM's code) answers it; tests can answer it from fixtures.
protocol MapMakerOSM: Sendable {
    /// The rideable roads in the bounds (degrees), in the map's metres.
    func roads(south: Double, west: Double, north: Double, east: Double, frame: GeoFrame) async throws -> [RoadWay]
    /// The scenery for a map: its files and its world's parts.
    func scenery(_ request: SceneryRequest, progress: @escaping MapMaker.Progress) async throws -> SceneryResult
    /// When the oldest data it has answered with was OpenStreetMap's own; nil if it hasn't answered, or can't say.
    var dataDate: Date? { get }
}

extension MapMakerOSM {
    var dataDate: Date? { nil }
}

/// What scenery is asked for: the map's place, its box, its routes' drawn roads and the layers wanted.
struct SceneryRequest: Sendable {
    var name: String
    var routeNames: [String]
    /// world.geo.origin: latitude, longitude.
    var geo: SIMD2<Double>
    var box: (origin: SIMD2<Double>, size: Double)
    /// Each route's drawn road (metres), dense and closed.
    var routes: [[SIMD2<Double>]]
    /// The map point at the ride's world origin for the first route.
    var worldOrigin: SIMD2<Double>
    var layers: Set<String>
    /// The ground's height at a map point (metres above the sea).
    var ground: @Sendable (SIMD2<Double>) -> Double
    var cache: URL?
}

/// What scenery comes back: files to add, and map.json's world parts (as JSON, in map.json's own shapes).
struct SceneryResult: Sendable {
    var files: [String: Data] = [:]
    var lakes: [JSONValue] = []
    var coasts: [[SIMD2<Double>]] = []
    var rivers: [JSONValue] = []
    var regions: [MapMaker.Region] = []
    var villages: [JSONValue] = []
    var followRegions = false
    var credit = ""
    var notes: [String] = []
}
