import Foundation
import simd
import Testing
import BikarCore
@testable import Bikar_Maps
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// New maps from GPX tracks (BikarMaps/Create/Core): real tracks made from OpenStreetMap's roads with AWS Terrain
/// Tiles' heights (`Fixtures/`: a flat loop in the Fens, out and back up Cheddar Gorge, a hilly loop over Box Hill, and
/// one way up to Alpe d'Huez). Every map made must pass Bikar's own check with no errors. Nothing here uses the
/// network: the terrain and OpenStreetMap are stood in for.
struct MapMakerTests {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")

    static func track(_ name: String) throws -> GPXTrack { try GPXTrack(contentsOf: fixtures.appendingPathComponent(name + ".gpx")) }

    /// Makes a map offline: the GPX's heights (or `terrain`'s), no OpenStreetMap unless `osm` is given.
    static func make(_ name: String, back: WayBack? = nil, heights: MapMaker.HeightSource = .gpx, terrain: (any TerrainSource)? = nil,
                     osm: (any MapMakerOSM)? = nil, layers: Set<String> = []) async throws -> (TrackAnalysis, MapMaker.Result) {
        let t = try track(name)
        let a = try TrackAnalysis(t)
        var o = MapMaker.Options(name: t.name ?? "Test Map")
        o.wayBack = back ?? a.recommended
        o.heights = heights
        o.nameRoads = osm != nil
        o.layers = layers
        o.author = "Test Rider"
        o.created = "2026-11-14"
        return (a, try await MapMaker.make(a, options: o, osm: osm, terrain: terrain))
    }

    static func file(_ r: MapMaker.Result) throws -> MapFile {
        var w: [MapIssue] = []
        return try MapFile(data: r.files[MapWad.mapEntry]!, warnings: &w)
    }

    /// What every made map must be: no errors in Bikar's check, one route whose legs add up to its lap and come back to
    /// their start height, every gradient under 16.5%, a card, its place on the Earth, and the riding the check worked out.
    static func expectSound(_ r: MapMaker.Result, _ label: String) throws {
        let report = MapValidation.check(wad: MapWad(files: r.files))
        #expect(report.ok, "\(label): \(report.errors)")
        #expect(report.errors.isEmpty)
        let f = try file(r)
        #expect(f.format == 2)
        #expect(f.world.geo != nil, "\(label) is placed on the Earth")
        #expect(f.routes.count == 1)
        let route = f.routes[0]
        let sum = route.legs.reduce(0) { $0 + $1.length }
        let lap = report.routes.first?.lapLength ?? 0
        #expect(abs(sum - lap) < 0.5, "\(label): the legs add up to \(sum), the lap is \(lap)")
        let rise = route.legs.reduce(0) { $0 + $1.grade / 100 * $1.length }
        #expect(abs(rise) < 2, "\(label): the lap climbs \(rise) m net")
        #expect(route.legs.allSatisfy { abs($0.grade) < 16.5 }, "\(label): a leg is steeper than a road")
        #expect(PNGHeader.size(r.files["preview.png"] ?? Data()).map { $0.width == 512 && $0.height == 512 } == true, "\(label) has a 512 px card")
        #expect(r.files["theme.json"] != nil)
        // Only the one warning a new map has: it isn't signed yet (and the ground straying from a road kept to what one can be).
        let others = report.warnings.filter { !$0.message.hasPrefix("unsigned") && $0.path != HeightGrid.fileName }
        #expect(others.isEmpty, "\(label): \(others)")
    }

    // MARK: Reading GPX

    @Test func readsTheFixtures() throws {
        for (name, title, min) in [("fens-loop", "Fens Loop", 3000), ("cheddar-out-and-back", "Cheddar Gorge", 1500),
                                   ("box-hill-loop", "Box Hill Loop", 2500), ("alpe-climb", "Alpe Climb", 1500)] {
            let t = try Self.track(name)
            #expect(t.name == title)
            #expect(t.points.count >= min)
            #expect(t.hasHeights)
        }
    }

    @Test func readsRoutesAndWaypointsAndSaysWhatsWrong() throws {
        let route = """
        <?xml version="1.0"?><gpx version="1.0" creator="x"><wpt lat="51.25" lon="-0.31"><name>Summit Café</name></wpt>
        <rte><name>Planned</name><rtept lat="51.250" lon="-0.310"/><rtept lat="51.252" lon="-0.312"/><rtept lat="51.254" lon="-0.309"/>
        <rtept lat="51.251" lon="-0.305"><ele>120</ele></rtept></rte></gpx>
        """
        let t = try GPXTrack(data: Data(route.utf8))
        #expect(t.name == "Planned")
        #expect(t.points.count == 4)
        #expect(t.points[3].ele == 120)
        #expect(!t.hasHeights)
        #expect(t.waypoints.first?.name == "Summit Café")
        #expect(throws: GPXError.self) { try GPXTrack(data: Data("<html><body>no</body></html>".utf8)) }
        #expect(throws: GPXError.self) { try GPXTrack(data: Data(#"<gpx><wpt lat="1" lon="1"><name>A</name></wpt></gpx>"#.utf8)) }
        #expect(throws: GPXError.self) { try GPXTrack(data: Data()) }
        // A track recorded in two segments (paused and restarted) is one ride; a second track is left out.
        let paused = """
        <gpx xmlns="http://www.topografix.com/GPX/1/1"><metadata><name>File</name></metadata>
        <trk><name>Morning Ride</name><trkseg><trkpt lat="51.25" lon="-0.31"><ele>50</ele></trkpt><trkpt lat="51.251" lon="-0.31"><ele>51</ele></trkpt></trkseg>
        <trkseg><trkpt lat="51.252" lon="-0.31"><ele>52</ele></trkpt><trkpt lat="51.253" lon="-0.31"><ele>53</ele></trkpt></trkseg></trk>
        <trk><name>Other</name><trkseg><trkpt lat="52" lon="0"/></trkseg></trk></gpx>
        """
        let p = try GPXTrack(data: Data(paused.utf8))
        #expect(p.name == "Morning Ride")
        #expect(p.points.map(\.ele) == [50, 51, 52, 53])
        // And back out as GPX.
        let again = try GPXTrack(data: t.gpxData())
        #expect(again.points.count == 4)
        #expect(again.waypoints.count == 1)
    }

    // MARK: Shapes and geometry

    @Test func readsEachTracksShape() throws {
        #expect(try TrackAnalysis(Self.track("fens-loop")).shape == .loop)
        #expect(try TrackAnalysis(Self.track("box-hill-loop")).shape == .loop)
        let out = try TrackAnalysis(Self.track("cheddar-out-and-back"))
        #expect(out.shape == .outAndBack)
        #expect(out.recommended == .sameWay)
        // It turns about half way.
        #expect(abs(Double(out.turn ?? 0) / Double(out.path.count) - 0.5) < 0.1)
        let one = try TrackAnalysis(Self.track("alpe-climb"))
        #expect(one.shape == .oneWay)
        #expect(one.gap > 3000)
        #expect(one.choices.contains(.byRoads))
        #expect((one.ascent ?? 0) > 900)
    }

    @Test func cutsALoopRiddenOnPastItsStart() throws {
        var t = try Self.track("fens-loop")
        let plain = try TrackAnalysis(t)
        // The recording left running for another 50 points (about 400 m) round the start of the loop again.
        t.points += t.points.prefix(50)
        let a = try TrackAnalysis(t)
        #expect(a.shape == .loop)
        #expect(abs(a.length - plain.length) < 60)
    }

    @Test func projectsAsBikarDoes() throws {
        let f = GeoFrame(origin: SIMD2(51.25, -0.31))
        var w: [MapIssue] = []
        let map = JSONValue.object([
            "format": .number(2), "id": .string("probe"), "name": .string("Probe"), "version": .number(1), "author": .object(["name": .string("Test Rider")]),
            "world": .object(["box": .object(["origin": .pt(SIMD2(-1000, -1000)), "size": .number(2000)]), "geo": .object(["origin": .pt(f.origin)])]),
            "routes": .array([.object(["id": .string("r"), "name": .string("Route"), "points": .pts([SIMD2(-500, -500), SIMD2(500, -500), SIMD2(500, 500), SIMD2(-500, 500)]),
                                       "legs": .array([.object(["length": .number(4000), "grade": .number(0)])])])]),
        ])
        let file = try MapFile(json: map, warnings: &w)
        let d = RouteDesign(file: file, route: file.routes[0])
        for (lat, lon) in [(51.26, -0.30), (51.2, -0.4), (51.25, -0.31)] {
            #expect(f.metres(lat: lat, lon: lon) == d.metres(latitude: lat, longitude: lon))
            let back = f.latLon(f.metres(lat: lat, lon: lon))
            #expect(abs(back.x - lat) < 1e-9 && abs(back.y - lon) < 1e-9)
        }
    }

    @Test func simplifiesKeepingTheBends() throws {
        let a = try TrackAnalysis(Self.track("alpe-climb"))
        let loop = try LoopPath(a, wayBack: .sameWay)
        #expect(loop.bothWays)
        let pts = loop.controlPoints()
        #expect(pts.count >= 50 && pts.count < loop.points.count / 3)
        // Every point of the loop is within a few metres of the simplified line.
        var worst = 0.0
        let ring = pts + [pts[0]]
        for (i, p) in loop.points.enumerated() where i % 7 == 0 {
            worst = max(worst, zip(ring, ring.dropFirst()).map { LoopPath.segmentDistance(p, $0.0, $0.1) }.min() ?? 0)
        }
        #expect(worst < 4)
        // Its hairpins are tight: the drawn road may turn tighter than the 16 m default.
        #expect(loop.tightestBend() < 16)
    }

    // MARK: Whole maps

    @Test func makesAFlatLoop() async throws {
        let (_, r) = try await Self.make("fens-loop")
        try Self.expectSound(r, "Fens loop")
        let f = try Self.file(r)
        #expect(f.license == "CC-BY-4.0", "no OpenStreetMap data, so the maker's own licence")
        #expect(f.world.oneRoadBothWays == true, "its stem out to Witchford and back is one road")
        #expect(f.routes[0].legs.contains { $0.kind == "sprint" }, "a flat loop gets sprints")
        // Every name the maker gives passes the word filter (which reads digits as letters).
        #expect(f.routes[0].legs.compactMap(\.name).allSatisfy { MapText.problem($0, .label) == nil && !$0.contains(where: \.isNumber) })
        #expect(abs(f.routes[0].legs.reduce(0) { $0 + $1.length } - 25_500) < 300)
    }

    @Test func makesAnOutAndBack() async throws {
        let (a, r) = try await Self.make("cheddar-out-and-back")
        try Self.expectSound(r, "Cheddar")
        let f = try Self.file(r)
        #expect(f.world.oneRoadBothWays == true)
        // The out-and-back's own return is replaced by the way out, ridden back: the lap is the track's length.
        let lap = r.report.routes[0].lapLength
        #expect(abs(lap - a.length) / a.length < 0.03)
        // The file's own heights stray up the cliffs: the legs are kept to what they can be trusted for.
        #expect((9..<12).contains(f.routes[0].legs.map { abs($0.grade) }.max()!))
        #expect(!r.report.routes[0].banners.filter { $0.hasPrefix("KOM") }.isEmpty)
    }

    @Test func makesAHillyLoop() async throws {
        let (_, r) = try await Self.make("box-hill-loop")
        try Self.expectSound(r, "Box Hill")
        #expect(r.report.routes[0].banners.filter { $0.hasPrefix("KOM") }.count >= 2, "Zig Zag Road and the climb from Mickleham")
        #expect(r.report.routes[0].ascent > 250)
    }

    @Test func makesAOneWayClimbEveryWayBack() async throws {
        for back in [WayBack.sameWay, .straight] {
            let (a, r) = try await Self.make("alpe-climb", back: back)
            try Self.expectSound(r, "Alpe \(back)")
            let lap = r.report.routes[0].lapLength
            if back == .sameWay {
                #expect(abs(lap - 2 * a.length) / lap < 0.03)
                // Its 21 bends ease the climb at each turn, but it's timed as one climb.
                #expect(r.report.routes[0].banners.filter { $0.hasPrefix("KOM") }.count == 1)
            } else {
                #expect(abs(lap - (a.length + a.gap)) / lap < 0.05)
            }
        }
    }

    @Test func makesHeightsPNGFromTheTerrain() async throws {
        let (_, r) = try await Self.make("box-hill-loop", heights: .terrain, terrain: Rolling())
        try Self.expectSound(r, "Box Hill (terrain)")
        let f = try Self.file(r)
        let base = try #require(f.world.terrain?.grid)
        let grid = try HeightGrid(base, png: try #require(r.files[HeightGrid.fileName]))
        #expect(grid.width >= 2 && grid.width <= 2400)
        // The grid covers the box, and the road keeps close to it.
        #expect(grid.lo == f.world.box.origin)
        #expect(grid.hi.x >= f.world.box.origin.x + f.world.box.size - base.cell)
        #expect((r.report.heights?.roadGap ?? 99) < 12)
        // Its heights are Rolling's at the samples.
        let frame = GeoFrame(origin: f.world.geo!.origin)
        let p = f.world.box.origin + SIMD2(f.world.box.size / 3, f.world.box.size / 2)
        let ll = frame.latLon(p)
        #expect(abs(grid.height(atMetres: p) - Rolling.height(lat: ll.x, lon: ll.y)) < 0.5)
        #expect(f.credits?.contains("Terrain Tiles") == true)
    }

    @Test func readsTerrainTiles() throws {
        let px = try TerrainTiles.decode(Data(contentsOf: Self.fixtures.appendingPathComponent("terrarium-14-8466-5889.png")))
        #expect(px.count == 256 * 256)
        #expect(abs(px[0] - 720.6953) < 0.01)
        #expect(abs(px[128 * 256 + 128] - 717.0195) < 0.01)
        #expect(abs(px[201 * 256 + 37] - 721.9219) < 0.01)
        #expect(px.max()! > 1100 && px.min()! > 700)
        // The tile is where Web Mercator says: just above Le Bourg-d'Oisans, zoom 14.
        let t = TerrainTiles.pixel(lat: 45.065, lon: 6.0300, zoom: 14) / 256
        #expect(Int(t.x) == 8466 && Int(t.y) == 5889)
    }

    // MARK: OpenStreetMap, stood in for

    @Test func comesBackByTheRoadsAndCreditsOpenStreetMap() async throws {
        let osm = FakeOSM(track: try Self.track("alpe-climb"))
        let (_, r) = try await Self.make("alpe-climb", back: .byRoads, osm: osm, layers: ["water"])
        try Self.expectSound(r, "Alpe by the roads")
        let f = try Self.file(r)
        #expect(f.license == "ODbL-1.0")
        #expect(f.credits?.contains("© OpenStreetMap contributors") == true)
        // The fake's only road back is the climb's own road: so it's ridden both ways, as one road.
        #expect(f.world.oneRoadBothWays == true)
        // Its road names name the climb and the streets, and its lake and region came in.
        #expect(f.routes[0].legs.contains { $0.name == "Route de l'Alpe" })
        #expect(f.routes[0].streets.first?.name == "Route de l'Alpe")
        #expect(f.world.terrain?.lakes.first?.name == "Lac Test")
        #expect(f.world.regions.contains { $0.name == "Bois Test" })
        #expect(r.files["props.json"] != nil)
    }

    @Test func refusesWhatCantBeAMap() async throws {
        // Too short a lap, however it comes back.
        let short = GPXTrack(name: "Tiny", points: (0..<20).map { GPXTrack.Point(lat: 51.25 + Double($0) * 0.00005, lon: -0.31, ele: 50) })
        let a = try TrackAnalysis(short)
        var o = MapMaker.Options(name: "Tiny")
        o.wayBack = .sameWay
        o.heights = .gpx
        await #expect(throws: MapMakerError.self) { try await MapMaker.make(a, options: o) }
        // Heights from a file that has none.
        let flat = GPXTrack(name: "Flat", points: (0..<400).map { k in
            let t = Double(k) / 400 * 2 * .pi
            return GPXTrack.Point(lat: 51.25 + 0.01 * sin(t), lon: -0.31 + 0.015 * cos(t), ele: nil)
        })
        var o2 = MapMaker.Options(name: "Flat")
        o2.heights = .gpx
        await #expect(throws: MapMakerError.self) { try await MapMaker.make(try TrackAnalysis(flat), options: o2) }
        // A name a map can't carry.
        #expect(throws: MapMakerError.self) { try MapMaker.title("x") }
        #expect(MapMaker.slug("Côte de Box Hill!") == "cote-de-box-hill")
    }

    @Test func aTrackWithoutHeightsTakesTheTerrains() async throws {
        let ring = GPXTrack(name: "Ring Road", points: (0..<600).map { k in
            let t = Double(k) / 600 * 2 * .pi
            return GPXTrack.Point(lat: 45.07 + 0.012 * sin(t), lon: 6.05 + 0.018 * cos(t), ele: nil)
        })
        var o = MapMaker.Options(name: "Ring Road")
        o.heights = .terrain
        let r = try await MapMaker.make(try TrackAnalysis(ring), options: o, terrain: Rolling())
        try Self.expectSound(r, "Ring")
        #expect(r.report.routes[0].ascent > 20)
        // Hills four times as high have slopes past 12% (a real 1 in 7), which the lap climbs rather than having them levelled.
        let steep = try await MapMaker.make(try TrackAnalysis(ring), options: o, terrain: Rolling(times: 4))
        try Self.expectSound(steep, "Steep ring")
        #expect(try Self.file(steep).routes[0].legs.map { abs($0.grade) }.max()! > 12.5)
        // New York is on Naples' latitude, but it isn't olive country.
        let newYork = GPXTrack(name: "Harbour Ring", points: (0..<600).map { k in
            let t = Double(k) / 600 * 2 * .pi
            return GPXTrack.Point(lat: 40.75 + 0.012 * sin(t), lon: -74 + 0.018 * cos(t), ele: nil)
        })
        let ny = try Self.file(try await MapMaker.make(try TrackAnalysis(newYork), options: o, terrain: Rolling()))
        #expect(!ny.world.regions.isEmpty && ny.world.regions.allSatisfy { $0.flavour != "mediterranean" })
    }
}

/// Made-up rolling country for a box: no downloads.
struct Rolling: TerrainSource {
    /// How many times as high (and as steep).
    var times = 1.0

    static func height(lat: Double, lon: Double) -> Double {
        // Hills about 3 km apart, a few per cent steep.
        120 + 20 * sin(lat * 200) + 15 * cos(lon * 150) + 4 * sin((lat + lon) * 600)
    }

    func dem(south: Double, west: Double, north: Double, east: Double, metresPerPixel: Double,
             progress: @escaping @Sendable (Double) -> Void) async throws -> TerrainDEM {
        let z = 13
        let a = TerrainTiles.pixel(lat: north, lon: west, zoom: z), b = TerrainTiles.pixel(lat: south, lon: east, zoom: z)
        let x0 = Int(a.x) - 2, y0 = Int(a.y) - 2, w = Int(b.x) - x0 + 3, h = Int(b.y) - y0 + 3
        var s = [Float](repeating: 0, count: w * h)
        let n = Double(1 << z) * 256
        for j in 0..<h {
            for i in 0..<w {
                // The pixel's centre back to latitude and longitude.
                let px = Double(x0 + i) + 0.5, py = Double(y0 + j) + 0.5
                let lon = px / n * 360 - 180
                let lat = atan(sinh(.pi * (1 - 2 * py / n))) * 180 / .pi
                s[j * w + i] = Float(times * Self.height(lat: lat, lon: lon))
            }
        }
        progress(1)
        return TerrainDEM(zoom: z, px0: x0, py0: y0, width: w, height: h, samples: s)
    }
}

/// OpenStreetMap stood in for: one road, the track's own (named), and a little scenery.
struct FakeOSM: MapMakerOSM {
    let track: GPXTrack

    func roads(south: Double, west: Double, north: Double, east: Double, frame: GeoFrame) async throws -> [RoadWay] {
        let pts = track.points.enumerated().filter { $0.offset % 3 == 0 }.map { frame.metres(lat: $0.element.lat, lon: $0.element.lon) }
        return [RoadWay(id: 1, tags: ["highway": "secondary", "name": "Route de l'Alpe", "ref": "D 211"],
                        nodes: pts.indices.map { Int64($0 + 1) }, points: pts)]
    }

    func scenery(_ r: SceneryRequest, progress: @escaping MapMaker.Progress) async throws -> SceneryResult {
        progress(1, "Done")
        // A pond 400 m off the road's start, and a wood round the middle of the box.
        let c = r.routes[0][0] + SIMD2(0, 400)
        let pond = (0..<8).map { k -> SIMD2<Double> in let t = Double(k) / 8 * 2 * .pi; return c + SIMD2(cos(t), sin(t)) * 40 }
        var out = SceneryResult()
        out.lakes = [.object(["name": .string("Lac Test"), "points": .pts(pond), "level": .number(r.ground(c) - 2)])]
        out.regions = [MapMaker.Region(name: "Bois Test", biome: "forest", centre: r.box.origin + r.box.size / 2, radius: 3000, flavour: "alpine")]
        out.followRegions = true
        out.files["props.json"] = Data(#"{"props":[{"model":"base:pine","at":[0,0]}]}"#.utf8)
        out.credit = "Map data © OpenStreetMap contributors (ODbL)."
        return out
    }
}
