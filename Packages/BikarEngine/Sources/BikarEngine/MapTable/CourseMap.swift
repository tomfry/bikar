import ImageIO
import Metal
import SceneKit
import SpriteKit
import SwiftUI
import UIKit
import simd
import BikarCore
import BikarModelKit

/// Debug, for measuring what the map costs in memory (with `-bikar-memlog`): `-bikar-mapoff city,trees,hdr,msaa,floor,
/// fabric,labels,detail` leaves those parts of it out; `pack` keeps the full map's city as SceneKit data, and `texload`
/// hands SceneKit the drawn map as an image; `touchfix` lets the map pan along with the rider you carry out of his
/// button (for MapGestureUITests to show the difference).
public enum MapDebug {
    public static let off: Set<String> = Set((LaunchFlags.value("-bikar-mapoff") ?? "").split(separator: ",").map(String.init))
    /// `-bikar-mapcard3d`: the home card as the whole 3D table (streaming, 4× MSAA) rather than flat, to measure
    /// against.
    public static let card3D = LaunchFlags.arguments.contains("-bikar-mapcard3d")
}

extension MapMemory {
    /// The drawn map's largest side, in texels.
    static var fabricSide: Int { tight ? 2048 : 4096 }
}

/// The whole course as a 3D table-top map: the circuit (or point-to-point road) across its own terrain,
/// sea and all, with the route glowing in the colour of each stretch's effort and every fork's
/// alternative drawn dashed beside it. It spins slowly until you touch it: drag to turn and tilt, pinch
/// (or scroll) to zoom, two fingers to pan, double-tap to go back. The closer you look the more is built
/// under the glass — finer ground, the road itself with its kerbs and crowds, the trees, the buildings.
public struct MapData: Sendable {
    var terrain = MeshData()
    /// The earth down the table's four sides.
    var plinth = MeshData()
    /// The map's drawn map (its chart.json: a picture, or the world painted as a chart), laid over the ground: which
    /// drawing it is (its picture's path, or the painter's), and the world → image mapping (u = (x + unitShift.x) ·
    /// unitScale). Nil for a map without one.
    public var fabric: String?
    /// The picture's file (chart.png or chart.jpg in the map's folder).
    var fabricFile: URL?
    /// The world painted as a chart by `MapChart`, used instead of the picture.
    var fabricImage: CGImage?
    /// The drawn map on the GPU (mipmapped), loaded once off the main thread and shared by the card and the full map.
    var fabricTexture: TextureBox?
    /// How bright the flat map is drawn (chart.json's `brightness`, the card's or the full map's).
    var fabricIntensity: Float = 0.92
    /// How much more colour the drawn map is given than it has (chart.json's `saturation`): a city's map drawn quiet to sit
    /// under its 3D city is brought up on the flat card, with nothing over it (1: as drawn).
    var fabricSaturation: Float = 1
    /// The world drawn as a chart (`MapChart`, for a painted chart.json): the painter of its far image, and of every
    /// close-up patch of it.
    var chart: MapChart?
    /// The sea and the lake drawn flat at their levels (the drawn map paints the water and its depths), rather than
    /// a sheet of water over the sea bed, which fought the shallows for the same pixels.
    var flatWater = false
    var lakeLevel: Float?
    var unitShift = SIMD2<Float>.zero
    var unitScale: Float = 1
    var route = MeshData()
    var branches = MeshData()
    var markers = MeshData()
    /// The island's other roads, drawn dim in the overview (hidden close in, where the real roads stream in).
    var extras = MeshData()
    /// How far along the lap each point of `routeLine` is (0-1), for the light that runs round it.
    var routeAt: [Double] = []
    /// The route's centreline on the table (true height, no lift) with each stretch's colour, and the fork branches,
    /// so the tubes can be rebuilt thinner as the view comes in close.
    public var routeLine: [(p: SIMD3<Float>, color: SIMD3<Float>)] = []
    var branchLines: [[SIMD3<Float>]] = []
    /// Names on the map.
    struct Label: Sendable {
        /// A region's big sign (the overview), a fork's choice, a village's name, or a landmark's badge and name.
        enum Kind: Int, Sendable { case fork, landmark, village, region }
        var text: String
        /// Where it stands (table units, true height), and how far above that.
        var position: SIMD3<Float>
        var lift: Float
        var color: UInt32
        var kind: Kind
        /// A landmark's badge: its symbol (SF Symbols' names, the first the system has).
        var badge: [String] = []
    }
    var labels: [Label] = []
    public var waterY: Float?
    public var key = ""
    /// A real city's buildings, bridges, trees and landmarks (built in world metres) and the transform that lays
    /// the world onto the table: world → table is scale(k) after a shift by `worldShift`.
    var city: Landmarks.Built?
    var worldShift = SIMD3<Float>.zero
    var worldScale = SIMD3<Float>(repeating: 1)
    /// The world's name, shown over the map (chart.json's `title` and `subtitle`).
    public var title: String?
    public var subtitle: String?
    /// Whose data the map is drawn from, shown in a corner of the full map: a real place's map is OpenStreetMap's,
    /// whose licence asks for the credit wherever the map is shown (MAP-DATA-LICENSE.md).
    public var credit: String?
    /// Heights are drawn this many times taller than true (`relief`): on the card always, on the full map in the overview,
    /// easing back to true scale as it zooms in.
    public var exaggeration: Float = 1
    /// World → table: ((x − centre.x)·k, (y − base)·k, (z − centre.y)·k).
    public var k: Float = 1
    var centre = SIMD2<Float>.zero
    public var base: Float = 0
    /// The coarse ground grid, kept so a zoomed view can cut a hole in it for finer ground: n cells a side, n+1
    /// heights a row, and the first `cellIndexCount` indices of `terrain` are its cells (the plinth follows).
    var gridN = 0
    var gridHeights: [Float] = []
    var cellIndexCount = 0
    /// Every road (or a real city's every street), drawn as sharp ribbons on the ground when the map is zoomed in.
    var roadLines: [MapRoads.Line] = []
    /// The home screen's card: the drawn map over the ground's relief with the route on it, and nothing else (no city,
    /// nothing streamed in, no glow), so it's light enough to sit on the home screen. The full map is built separately.
    public var card = false

    /// How many times taller than true the ground is drawn, on every map (the card and the full map, cities too); the full
    /// map eases back to the ride's own scale (`RouteMap.relief`) as you zoom right in. 1 is true scale.
    static let relief: Float = 2.0

    public static let extent: Float = 24
    /// Half the table's side, in world metres.
    var worldHalf: Float { Self.extent / (2 * k) }
    var metresPerUnit: Float { 1 / k }

    public func map(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> {
        SIMD3((x - centre.x) * k, (y - base) * k, (z - centre.y) * k)
    }
    func worldXZ(ofTable p: SIMD2<Float>) -> SIMD2<Float> { p / k + centre }
    /// Texture coordinate of a world point on the city's flat map (unused, (1, 1), where there is none).
    func fabricUV(_ x: Float, _ z: Float) -> SIMD2<Float> {
        guard fabric != nil else { return SIMD2(1, 1) }
        return SIMD2((x + unitShift.x) * unitScale, (z + unitShift.y) * unitScale)
    }
    func table(ofWorldXZ p: SIMD2<Float>) -> SIMD2<Float> { (p - centre) * k }

    /// The height the table is drawn at (world metres): the ground's, or the water's surface over the sea and the lake
    /// where the drawn map paints the water.
    func tableHeight(_ w: WorldModel, _ p: SIMD2<Float>, _ h: Float) -> Float {
        guard flatWater else { return h }
        var out = max(h, w.waterLevel ?? h)
        if let lake = lakeLevel, out < lake, w.lakes.signedDistance(p, band: 60) < 30 { out = lake }
        return out
    }

    /// Height of the coarse grid at fractional cell coordinates (bilinear), in world metres.
    func coarseHeight(_ gi: Float, _ gj: Float) -> Float {
        let n = gridN
        guard n > 0 else { return base }
        let x = min(max(gi, 0), Float(n)), y = min(max(gj, 0), Float(n))
        let i = min(Int(x), n - 1), j = min(Int(y), n - 1)
        let fx = x - Float(i), fy = y - Float(j)
        let s = n + 1
        let h00 = gridHeights[j * s + i], h10 = gridHeights[j * s + i + 1]
        let h01 = gridHeights[(j + 1) * s + i], h11 = gridHeights[(j + 1) * s + i + 1]
        return (h00 * (1 - fx) + h10 * fx) * (1 - fy) + (h01 * (1 - fx) + h11 * fx) * fy
    }

    /// Ground height (world metres) under a table point, from the coarse grid.
    public func groundHeight(atTable p: SIMD2<Float>) -> Float {
        let cell = Self.extent / Float(max(gridN, 1))
        return coarseHeight((p.x + Self.extent / 2) / cell, (p.y + Self.extent / 2) / cell)
    }

    /// The home screen's card (the drawn map over the relief, and the route, as `card` says), or with `full` the whole 3D
    /// table the full-screen map shows: a real city's every building and tree too, and the roads for close in.
    /// `card`: the card's data for the same world, whose drawn map the full map reuses on the GPU rather than loading a
    /// second copy of the same image (up to 64 MB on an iPad).
    public static func build(_ w: WorldModel, full: Bool = MapDebug.card3D, card: MapData? = nil) -> MapData {
        var m = MapData()
        m.key = w.key
        m.card = !full
        let r = w.route
        // The whole country: the course's roads, or the whole island when the map is one.
        let lo = r.boundsLo, hi = r.boundsHi
        let whole = w.hasNetwork || w.city != nil   // the island group, or the city's box
        let pad = max((hi - lo).x, (hi - lo).y) * (whole ? 0.02 : 0.09) + (whole ? 0 : 300)
        let centre = (lo + hi) / 2
        let half = max((hi - lo).x, (hi - lo).y) / 2 + pad
        let k = extent / (half * 2)
        // The relief exaggerated in the overview, by a scale on the table that eases back to 1 as the full map zooms in.
        // The world's heights are already drawn `r.relief` times true (as the ride sees them), so the table adds the
        // rest, and close in the full map shows the ground as the ride does.
        m.exaggeration = max(relief / Float(r.relief), 1)
        m.k = k
        m.centre = centre
        m.base = r.minHeight
        let map = m.map
        m.worldShift = SIMD3(-centre.x, -m.base, -centre.y)
        m.worldScale = SIMD3(repeating: k)
        // The drawn map, as the map's chart.json says (AGENTS.md, "chart.json: the drawn map"): its picture, or the world
        // painted as a chart; the name over it; how bright and colourful it's drawn, here or on the card.
        let design = w.design
        let chartBook = MapChart.book(design)
        if w.city != nil { m.credit = MapCredits.openStreetMap }
        if MapLibrary.isDownloaded(design.id), w.city != nil {
            m.title = design.name.uppercased()
        } else if let chartBook {
            m.title = chartBook.title
            m.subtitle = chartBook.subtitle(route: design.name)
        }
        if let chartBook {
            // The picture covers the map's box (its unit box). (Looked for, not loaded: it's decoded once, onto the GPU.)
            if let file = MapChart.picture(design, chartBook) {
                m.fabric = file.path
                m.fabricFile = file
                m.unitShift = SIMD2(Float(r.centre.x), Float(r.centre.y))
                m.unitScale = Float(1 / r.scale)
            }
            // A painted chart: the landmarks are placed once per world (the ride reuses the plan), and drawn on the map.
            if let painter = MapChart(w, book: chartBook, landmarks: SetPieces.plan(w)) {
                m.chart = painter
                // The far image from the same painter as the close-ups, drawn over the whole table. (The picture covers
                // only the map's box, so its edge would smear out to the table's: it's only a fallback.)
                let box = centre - SIMD2(repeating: half)
                if let image = MapChart.farImage(painter, lo: box, size: 2 * half) {
                    m.fabric = m.fabric ?? "painted"
                    m.fabricImage = image
                    m.unitShift = -box
                    m.unitScale = 1 / (2 * half)
                }
            }
            let tone = full ? chartBook.tone : chartBook.card
            m.fabricIntensity = Float(tone.brightness)
            m.fabricSaturation = Float(tone.saturation)
            // The sea and the lakes (a city's river too) laid flat at their levels where the drawn map paints the water:
            // always when it's painted, and on the card (on the full map a city's own water is drawn over its picture).
            // With the relief exaggerated, a river down in the channel the ride carves for it would look like a trench.
            m.flatWater = m.fabric != nil && (m.chart != nil || !full)
            m.lakeLevel = w.land?.lakeInfo.first?.level
        }
        // The real city on the table: every building, the bridges, the trees and the landmarks, kept to the table.
        if full, w.city != nil, !MapDebug.off.contains("city") {
            m.city = Landmarks.build(w, clip: (centre - SIMD2(repeating: half), centre + SIMD2(repeating: half)),
                                     trees: MapDebug.off.contains("trees") ? 0 : 1)
            if LaunchFlags.arguments.contains("-bikar-memlog"), let city = m.city {
                // What the city's geometry weighs, by material (road, glow, props, animated, windows, pools, halos, neon, boards).
                var bytes = [Int](repeating: 0, count: 9), verts = [Int](repeating: 0, count: 9)
                for c in city.chunks {
                    for (i, box) in c.geos.enumerated() where i < 9 {
                        guard let g = box?.geometry else { continue }
                        bytes[i] += g.sources.reduce(0) { $0 + $1.vectorCount * $1.componentsPerVector * $1.bytesPerComponent } + g.elements.reduce(0) { $0 + $1.primitiveCount * 3 * $1.bytesPerIndex }
                        verts[i] += g.sources.first?.vectorCount ?? 0
                    }
                }
                let names = ["road", "glow", "props", "animated", "windows", "pools", "halos", "neon", "boards"]
                print("[map-mem] city: \(city.chunks.count) chunks; " + names.indices.map {
                    String(format: "%@ %.1f MB (%dk verts)", names[$0], Double(bytes[$0]) / 1_048_576, verts[$0] / 1000)
                }.joined(separator: ", "))
            }
            m.city = m.city.map(TableGeometry.pack)
        }
        if full { m.roadLines = MapRoads.lines(w) }

        // Terrain grid (finer for the whole island, coarser on the card: it's never seen close).
        let n = full ? (w.hasNetwork || w.city != nil ? 170 : 120) : 120
        let step = half * 2 / Float(n)
        var hs = [Float](repeating: 0, count: (n + 1) * (n + 1))
        var gs: [WorldModel.Ground] = []
        gs.reserveCapacity((n + 1) * (n + 1))
        for j in 0...n {
            for i in 0...n {
                let x = centre.x - half + Float(i) * step, z = centre.y - half + Float(j) * step
                let g = w.ground(x, z)
                hs[j * (n + 1) + i] = m.tableHeight(w, SIMD2(x, z), g.h)
                gs.append(g)
            }
        }
        // On the card a flat picture (unlit, with no shading of its own: chart.json's card `shade`) is shaded for its
        // slopes as they're drawn, so the hills read; flat ground keeps its colours as they are.
        let hillshade = !full && m.fabric != nil && (chartBook?.card.shade ?? false)
        let sun = simd_normalize(SIMD3<Float>(0.45, 0.75, 0.35))
        m.gridN = n
        m.gridHeights = hs
        for j in 0...n {
            for i in 0...n {
                let x = centre.x - half + Float(i) * step, z = centre.y - half + Float(j) * step
                let h = hs[j * (n + 1) + i]
                let hx = hs[j * (n + 1) + min(i + 1, n)] - hs[j * (n + 1) + max(i - 1, 0)]
                let hz = hs[min(j + 1, n) * (n + 1) + i] - hs[max(j - 1, 0) * (n + 1) + i]
                let ny = 1 / sqrt((hx * hx + hz * hz) / (4 * step * step) + 1)
                // Under a drawn map the vertices are white (SceneKit multiplies their colour into the texture, which has
                // the ground's colours already); without one they're the ground's colour.
                var col = m.fabric != nil ? SIMD3<Float>(repeating: 1) : w.groundColor(gs[j * (n + 1) + i], x: x, z: z, slope: 1 - ny, footprint: step)
                if hillshade {
                    let e = m.exaggeration
                    let drawn = simd_normalize(SIMD3(-hx * e / (2 * step), 1, -hz * e / (2 * step)))
                    col *= min(max(1 + 1.6 * (simd_dot(drawn, sun) - sun.y), 0.55), 1.15)
                }
                m.terrain.normals.append(simd_normalize(SIMD3(-hx / (2 * step), 1, -hz / (2 * step))))
                m.terrain.vertex(map(x, h, z), col, uv: m.fabricUV(x, z))
            }
        }
        for j in 0..<n {
            for i in 0..<n {
                let a = UInt32(j * (n + 1) + i), b = a + 1, c = a + UInt32(n + 1), d = c + 1
                m.terrain.tri(a, c, b); m.terrain.tri(b, c, d)
            }
        }
        m.cellIndexCount = m.terrain.indices.count
        // Plinth: earth layers down the four sides, deep enough to reach below the floor at any exaggeration.
        let floorY: Float = -3.2
        let earth = Atmosphere.lin(0x3A2A4A), deep = Atmosphere.lin(0x150C22)
        func wall(_ idx: [Int]) {
            var prev: (UInt32, UInt32)?
            for i in idx {
                let top = m.terrain.positions[i]
                m.plinth.normals.append(SIMD3(0, 1, 0))
                let t = m.plinth.vertex(top, earth, uv: SIMD2(1, 1))
                m.plinth.normals.append(SIMD3(0, 1, 0))
                let b = m.plinth.vertex(SIMD3(top.x, floorY, top.z), deep, uv: SIMD2(1, 1))
                if let (pt, pb) = prev { m.plinth.quad(pt, t, pb, b) }
                prev = (t, b)
            }
        }
        wall((0...n).map { $0 })
        wall((0...n).map { n * (n + 1) + $0 })
        wall((0...n).map { $0 * (n + 1) })
        wall((0...n).map { $0 * (n + 1) + n })
        if let wl = w.waterLevel { m.waterY = (wl - m.base) * k }

        // The map's other roads, dim, so you see where today's route sits in the whole map (unless the drawn map has
        // them already).
        if w.hasNetwork {
            for line in r.extras where m.chart == nil {
                var t = 0.0
                var last: SIMD3<Float>?
                while t <= line.length {
                    let p = line.point(t)
                    let q = map(p.x, p.y, p.z) + SIMD3(0, 0.05, 0)
                    if let l = last { m.extras.beam(l, q, width: 0.09, Atmosphere.lin(0xB8B0C8, 0.55)) }
                    last = q
                    t += 60
                }
            }
        }
        // The names chart.json gives the map: its regions' and villages' (in its colours, less those it hides), and its
        // landmarks' badges.
        if let chartBook {
            let hidden = Set(chartBook.hide)
            if let colour = chartBook.regions, let land = w.land {
                for region in land.regions where !hidden.contains(region.name) {
                    let g = w.ground(region.centre.x, region.centre.y).h
                    m.labels.append(Label(text: region.name.uppercased(), position: map(region.centre.x, g, region.centre.y), lift: 1.1,
                                          color: colour, kind: .region))
                }
            }
            if let colour = chartBook.villages, let land = w.land {
                for v in land.villages where !hidden.contains(v.name) {
                    let h = m.tableHeight(w, v.centre, w.ground(v.centre.x, v.centre.y).h)
                    m.labels.append(Label(text: v.name, position: map(v.centre.x, h, v.centre.y), lift: 0.004, color: colour, kind: .village))
                }
            }
            if !chartBook.landmarks.isEmpty {
                let plan = SetPieces.plan(w)
                for p in plan.pieces {
                    guard let lm = chartBook.landmarks[p.name], let name = lm.name else { continue }
                    var at = p.origin
                    // A landmark with a rope (a cable car) has its badge halfway along it.
                    if let rope = lm.rope {
                        let line = plan.path(rope)
                        if line.count > 1 { at = line[line.count / 2] }
                    }
                    at.y = max(at.y, w.waterLevel ?? at.y)
                    m.labels.append(Label(text: name, position: map(at.x, at.y, at.z), lift: 0.004, color: lm.color, kind: .landmark, badge: lm.badge))
                }
            }
        }

        // The route: neon tubes in each stretch's zone colour (built by `tubes`, rebuilt thinner when zoomed).
        // (The lap's very end too, so the line closes on its start.)
        for s in Array(stride(from: 0, to: r.main.length, by: 20)) + [r.main.length] {
            let p = r.main.point(s)
            let q = map(p.x, p.y, p.z)
            let pct = w.course.segment(at: min(s, w.course.totalLength - 0.1)).targetPct
            m.routeLine.append((q, Atmosphere.lin(Zone(pct: pct).hex, full ? 1.7 : 1)))
            m.routeAt.append(s / max(r.main.length, 1))
        }
        for f in r.lapForks(of: w.course) {
            guard let line = r.branches[f.id] else { continue }
            var t = 0.0
            var pts: [SIMD3<Float>] = []
            while t <= line.length {
                let p = line.point(t)
                pts.append(map(p.x, p.y, p.z))
                t += 40
            }
            m.branchLines.append(pts)
            let alt = line.point(line.length / 2)
            let altHilly = f.altTitle == "HILLS" || (f.altTitle != "FLATS" && f.altAscent > f.mainAscent)
            m.labels.append(Label(text: f.altTitle, position: map(alt.x, alt.y, alt.z), lift: 0.7, color: altHilly ? 0xFF8A3D : 0x22E4FF, kind: .fork))
            let main = r.main.point(f.start + f.mainLength / 2)
            m.labels.append(Label(text: f.mainTitle, position: map(main.x, main.y, main.z), lift: 0.7, color: altHilly ? 0x22E4FF : 0xFF8A3D, kind: .fork))
        }

        // Start, finish and the tops of the climbs.
        func pole(_ d: Double, _ hex: UInt32, height: Float) {
            let p = r.main.point(d)
            let q = map(p.x, p.y, p.z)
            m.markers.beam(q, q + SIMD3(0, height, 0), width: 0.05, Atmosphere.lin(hex, full ? 2 : 1))
            m.markers.box(q + SIMD3(0.18, height - 0.22, 0), SIMD3(0.36, 0.22, 0.03), Atmosphere.lin(hex, full ? 2.4 : 1))
        }
        pole(max(w.course.raceStart, 1), 0xFFE45E, height: 1.1)
        pole(w.course.raceFinish, 0xFF2E88, height: 1.4)
        for f in w.course.features where f.kind == .climb && f.length >= 500 {
            let p = r.main.point(f.end)
            let q = map(p.x, p.y, p.z) + SIMD3(0, 0.2, 0)
            m.markers.prism(q, r0: 0.16, r1: 0, height: 0.32, sides: 3, Atmosphere.lin(0xFF8A3D, full ? 2 : 1))
        }
        let (route, branches) = m.tubes(scale: 1, vert: m.exaggeration)
        m.route = route
        m.branches = branches
        // The drawn map straight onto the GPU; a painted chart's image isn't needed once it's there, and on the card
        // nor is its painter (it paints the close-ups, which the card never shows).
        if let card, card.key == m.key, card.fabric == m.fabric, m.fabric != nil, let shared = card.fabricTexture {
            m.fabricTexture = shared
        } else if m.fabric != nil {
            m.fabricTexture = MapScene.loadFabric(m.fabricFile, image: m.fabricImage)
        }
        if m.fabricTexture != nil { m.fabricImage = nil }
        if !full { m.chart = nil }
        return m
    }

    /// The route's tubes (with their dark underlay) and the forks' dashes at a scale: 1 for the overview, smaller as
    /// the view comes in, so the road underneath isn't buried.
    /// `vert`: the height scale they'll be drawn under, which they're built squashed against, so the tubes keep their
    /// shape and their height off the ground on an exaggerated table (stretched, the dark underlay would stand up as a
    /// wall).
    func tubes(scale: Float, vert: Float = 1) -> (route: MeshData, branches: MeshData) {
        var route = MeshData(), branches = MeshData()
        let squash = 1 / max(vert, 1)
        let lift = Self.tubeLift(scale, vert: vert), width = 0.12 * scale, under = 0.19 * scale
        let line = routeLine.map { $0.p + SIMD3(0, lift, 0) }
        route.ribbon(line, width: width, height: width * squash) { routeLine[$0].color }
        route.ribbon(line.map { $0 - SIMD3(0, lift * 0.6, 0) }, width: under, height: under * squash) { _ in SIMD3(repeating: 0.02) }
        for line in branchLines {
            var last: SIMD3<Float>?, dash = 0
            for q in line {
                let b = q + SIMD3(0, lift, 0)
                if let lp = last, dash % 2 == 0 { branches.bar(lp, b, width: 0.1 * scale, height: 0.1 * scale * squash, Atmosphere.lin(0xFFFFFF, 2)) }
                last = b
                dash += 1
            }
        }
        return (route, branches)
    }

    /// How far above the road's own line the route's tube runs at a thickness: the light that runs round it too.
    static func tubeLift(_ scale: Float, vert: Float) -> Float { max(0.07 * scale, 0.004) / max(vert, 1) }
}

extension MeshData {
    /// One unbroken bar along a line of points, `width` across and `height` up, its sides meeting at each bend (separate
    /// bars left a slit open on the outside of every one). `colour` is each stretch's, by the point it ends at.
    mutating func ribbon(_ line: [SIMD3<Float>], width: Float, height: Float, colour: (Int) -> SIMD3<Float>) {
        var pts: [(p: SIMD3<Float>, i: Int)] = []
        for (i, p) in line.enumerated() where pts.last.map({ simd_distance($0.p, p) > 1e-5 }) ?? true { pts.append((p, i)) }
        guard pts.count > 1 else { return }
        let closed = pts.count > 3 && simd_distance(pts[0].p, pts[pts.count - 1].p) < width
        func way(_ a: Int, _ b: Int) -> SIMD2<Float> {
            let d = SIMD2(pts[b].p.x - pts[a].p.x, pts[b].p.z - pts[a].p.z), l = simd_length(d)
            return l > 1e-6 ? d / l : SIMD2(0, -1)
        }
        let last = pts.count - 1
        func ring(_ k: Int, _ colour: SIMD3<Float>) -> [UInt32] {
            let into = k > 0 ? way(k - 1, k) : closed ? way(last - 1, last) : way(0, 1)
            let out = k < last ? way(k, k + 1) : closed ? way(0, 1) : way(last - 1, last)
            var mid = into + out
            mid = simd_length(mid) > 1e-3 ? simd_normalize(mid) : into
            // Wider across a bend, so it keeps its width either side of it (never more than twice, at a hairpin).
            let half = width / 2 / max(simd_dot(mid, out), 0.5)
            let side = SIMD3(-mid.y, 0, mid.x) * half, up = SIMD3<Float>(0, height / 2, 0)
            let p = pts[k].p
            return [side + up, -side + up, -side - up, side - up, side + up].map { vertex(p + $0, colour) }
        }
        var from = ring(0, colour(pts[1].i))
        for k in 1...last {
            let to = ring(k, colour(pts[k].i))
            for e in 0..<4 { quad(from[e], from[e + 1], to[e], to[e + 1]) }
            guard k < last else { break }
            from = colour(pts[k + 1].i) == colour(pts[k].i) ? to : ring(k, colour(pts[k + 1].i))
        }
    }
}

private extension MeshData {
    /// A beam from `a` to `b` (as `beam`) with a section `width` across and `height` up rather than square.
    mutating func bar(_ a: SIMD3<Float>, _ b: SIMD3<Float>, width: Float, height: Float, _ color: SIMD3<Float>) {
        let dir = b - a
        let len = simd_length(dir)
        guard len > 1e-4 else { return }
        let f = dir / len
        var side = simd_cross(f, SIMD3(0, 1, 0))
        if simd_length(side) < 0.1 { side = simd_cross(f, SIMD3(1, 0, 0)) }
        side = simd_normalize(side)
        let up = simd_normalize(simd_cross(side, f)) * (height / 2)
        side *= width / 2
        let offs = [side + up, -side + up, -side - up, side - up]
        var r0: [UInt32] = [], r1: [UInt32] = []
        for o in offs + [offs[0]] {
            r0.append(vertex(a + o, color))
            r1.append(vertex(b + o, color))
        }
        for k in 0..<4 { quad(r0[k], r0[k + 1], r1[k], r1[k + 1]) }
    }
}

/// What streams in under the glass as the map is zoomed: a finer patch of ground where you're looking (the
/// coarse grid loses those cells), the roads and their roadside from the ride's own dressing, and the trees
/// and rocks of the ride's terrain tiles. All of it is built in world metres under the table's scale, off the
/// main thread, and dropped again as you zoom out.
@MainActor
public final class MapDetail {
    private struct PatchSpec: Equatable {
        let i0: Int, i1: Int, j0: Int, j1: Int
        let sub: Int
        var cells: Int { i1 - i0 }
    }

    private let world: WorldModel
    private let data: MapData
    private let built: MapScene.Built
    private weak var view: SCNView?
    private var dressing: DressingStreamer?
    private var dressingOn = false
    private var patchSpec: PatchSpec?
    private var patchNode: SCNNode?
    private var patchGeneration = 0
    private var patchBuilding = false
    private var patchProcedural = false
    /// Below this zoom a city's fine patch is drawn as the country itself rather than its drawn map. (A painted chart's is
    /// always its drawn map, painted afresh for the patch by `MapChart`.)
    nonisolated private static let proceduralZoom: Float = 0.1
    /// Below this zoom every road on the fine patch is drawn as a ribbon (above it the drawn map's roads are sharp
    /// enough at that size).
    public static let roadsZoom: Float = 0.42
    /// Each layer of detail comes in below one zoom and goes again only above a higher one, so a view resting near the
    /// line doesn't drop and rebuild it over and over (each rebuild is a flash: the buildings gone, then back).
    private static let patchIn: Float = 0.55, patchOut: Float = 0.62
    private static let dressingIn: Float = 0.42, dressingOut: Float = 0.5
    private static let treesIn: Float = 0.2, treesOut: Float = 0.25
    private static let landmarksIn: Float = 0.3, landmarksOut: Float = 0.36
    private var tiles: [TileKey: (node: SCNNode, lod: Int)] = [:]
    private var tilesInFlight = Set<TileKey>()
    private var tileLOD = 1
    private var treesOn = false
    private let tileRoot = SCNNode()
    /// The road ribbons (one node per layer, lowest first) and whether the patch showing was built with them.
    private let roadRoot = SCNNode()
    private var roadNodes: [SCNNode] = []
    private var patchRoads = false
    /// How far off the camera was when the patch's roads were made.
    private var patchDist: Float = 1
    private var lastDist: Float = 30
    /// The island's landmarks in 3D, built the first time the map comes in close.
    private var landmarkRoot: SCNNode?
    private var landmarksBuilding = false
    /// How far the roadside is streamed (metres), how far the trees and rocks are, and how close the camera comes (table
    /// units) before they're drawn in full rather than as their far, lighter versions, by graphics level.
    private let dressingReach: Float
    private let treeReach: Float
    private let treeDetailDist: Float
    /// The GPU, for the patch's texture: uploaded and mipmapped off the main thread, so it's whole the first frame it shows.
    private let metal: MetalBox?
    /// Texels a side of the island's close-up texture (smaller on a phone with less memory).
    nonisolated private static let chartSide = MapMemory.tight ? 1536 : 2048
    private lazy var roadMaterial: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor.white
        m.isDoubleSided = true
        return m
    }()

    /// Whether anything streams in: not on the setup screen's card, which only turns and is too small to show it (the
    /// ride's roadside a kilometre and a half round, a painted patch of ground, the road ribbons), and only the route's
    /// tubes thin there as on the full map.
    private let streams: Bool

    public init(world: WorldModel, data: MapData, built: MapScene.Built, view: SCNView, graphics: GraphicsQuality = .spectacular,
         streams: Bool = true) {
        self.world = world
        self.data = data
        self.built = built
        self.view = view
        self.streams = streams
        switch graphics {
        case .ultra: treeReach = 1500; treeDetailDist = 1.3; dressingReach = 2000
        case .spectacular: treeReach = 1150; treeDetailDist = 1; dressingReach = 1500
        case .balanced: treeReach = 850; treeDetailDist = 0.6; dressingReach = 1200
        case .smooth: treeReach = 600; treeDetailDist = 0.3; dressingReach = 900
        }
        metal = view.device.flatMap { d in d.makeCommandQueue().map { MetalBox(device: d, queue: $0) } }
        built.shifted.addChildNode(tileRoot)
        built.exag.addChildNode(roadRoot)
    }

    /// Every frame: what's streamed in (roadside, trees, landmarks) rides a hair above the drawn ground, and the road
    /// ribbons a step above that, each layer (verge, tarmac; pavement, kerb, tarmac) a step above the one under it, by
    /// amounts that grow with the camera's distance so the depth buffer always tells them apart: flat things laid on
    /// the ground (a square's paving, a road's surface) don't fight it for the same pixels as the view moves.
    public func frame(zoom: Float, dist: Float, vert: Float) {
        let lift = dist * 0.0002
        built.shifted.simdPosition = data.worldShift + SIMD3(0, lift / max(data.k, 1e-6), 0)
        updateTubes(zoom: zoom, vert: vert)
        roadRoot.isHidden = zoom >= Self.roadsZoom
        // The island's other roads give way to the real ones close in, once those are there.
        built.extrasNode?.isHidden = zoom < Self.roadsZoom && (patchRoads || !streams)
        guard !roadRoot.isHidden else { return }
        let step = dist * 0.00035
        for (i, n) in roadNodes.enumerated() { n.simdPosition.y = lift + step * Float(i + 1) }
    }

    /// `targetTable`: where the camera looks (table x, z); `zoom`: 1 is the overview; `dist` in table units.
    public func update(targetTable: SIMD2<Float>, zoom: Float, dist: Float, vert: Float, now: Double) {
        let worldXZ = data.worldXZ(ofTable: targetTable)
        let radiusUnits = min(max(dist * 0.95, 0.35), 7)
        lastZoom = zoom
        lastDist = dist
        if streams {
            updatePatch(targetTable: targetTable, zoom: zoom, radius: radiusUnits)
            updateDressing(worldXZ: worldXZ, zoom: zoom, now: now)
            updateTiles(worldXZ: worldXZ, zoom: zoom, radius: radiusUnits, dist: dist)
            updateLandmarks(zoom: zoom)
        }
        if LaunchFlags.perf, now - lastReport > 3 {
            lastReport = now
            let patch = patchSpec.map { "\($0.cells)x\($0.sub)" } ?? "none"
            // Triangles drawn: the whole table, and the road ribbons' share.
            func triangles(_ n: SCNNode) -> Int {
                guard !n.isHidden else { return 0 }
                let own = n.geometry?.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0
                return n.childNodes.reduce(own) { $0 + triangles($1) }
            }
            print(String(format: "[map] zoom %.3f dist %.2f patch %@ chunks %d tiles %d triangles %d (roads %d)", zoom, dist, patch,
                         dressing?.count ?? 0, tiles.count, triangles(built.scene.rootNode), triangles(roadRoot)))
        }
    }

    private var lastReport: Double = 0
    private var tubeScale: Float = 1
    private var tubeVert: Float = 1
    private var tubesBuilding = false
    private var lastZoom: Float = 1

    /// The route's tubes thin as the view comes in, so the real road shows under the highlight.
    private func updateTubes(zoom: Float, vert: Float) {
        let want = min(max(zoom * 1.6, 0.06), 1)
        // In small steps, so its width on screen is seen to stay the same; made off the main thread (a long lap is a hundred
        // thousand corners), one at a time.
        guard !tubesBuilding, abs(want - tubeScale) > tubeScale * 0.06 || abs(vert - tubeVert) > 0.02 else { return }
        tubesBuilding = true
        let data = self.data
        Task.detached(priority: .userInitiated) { [weak self] in
            let (route, branches) = data.tubes(scale: want, vert: vert)
            let made = (route: route.makeGeometry(), branches: branches.makeGeometry())
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.tubesBuilding = false
                self.tubeScale = want
                self.tubeVert = vert
                let dot = max(want, 0.08)
                self.built.lapDot?.simdScale = SIMD3(dot, dot / max(vert, 1), dot)
                self.built.lapDot?.simdPosition.y = MapData.tubeLift(want, vert: vert)
                if let g = made.route { g.geometry.materials = [self.built.glow]; self.built.routeNode.geometry = g.geometry }
                if let g = made.branches { g.geometry.materials = [self.built.glow]; self.built.branchNode.geometry = g.geometry }
            }
        }
    }

    // MARK: Finer ground

    private func planPatch(targetTable: SIMD2<Float>, zoom: Float, radius: Float) -> PatchSpec? {
        let n = data.gridN
        guard n > 0, zoom < (patchSpec == nil ? Self.patchIn : Self.patchOut) else { return nil }
        let cellTable = MapData.extent / Float(n)
        let cells = min(max(2, Int(ceil(2 * radius / cellTable))), n)
        let ci = Int(((targetTable.x + MapData.extent / 2) / cellTable).rounded())
        let cj = Int(((targetTable.y + MapData.extent / 2) / cellTable).rounded())
        var i0 = min(max(ci - cells / 2, 0), n - cells), j0 = min(max(cj - cells / 2, 0), n - cells)
        i0 = max(i0, 0); j0 = max(j0, 0)
        // Up to about 220 samples a side, and always at least twice as fine as the coarse grid.
        let sub = min(max(2, Int(ceil(220.0 / Double(cells)))), 24)
        return PatchSpec(i0: i0, i1: min(i0 + cells, n), j0: j0, j1: min(j0 + cells, n), sub: sub)
    }

    private func updatePatch(targetTable: SIMD2<Float>, zoom: Float, radius: Float) {
        let want = planPatch(targetTable: targetTable, zoom: zoom, radius: radius)
        guard !patchBuilding else { return }
        if let want {
            if let cur = patchSpec {
                let moved = max(abs(want.i0 - cur.i0), abs(want.j0 - cur.j0))
                // A city's patch changes its look below `proceduralZoom`; the island's never does.
                let sameLook = data.chart != nil || (lastZoom < Self.proceduralZoom) == patchProcedural
                let roadsReady = patchRoads || zoom >= Self.roadsZoom
                // Rebuilt when it has moved a quarter of its width, or the zoom has changed its size by a fifth: not at
                // every step of a pinch.
                let sameSize = abs(want.cells - cur.cells) <= max(1, cur.cells / 5)
                // The roads' least width on screen is made for one zoom: made again before it's seen to change.
                let sameWidth = zoom >= Self.roadsZoom || abs(log(max(lastDist, 1e-4) / max(patchDist, 1e-4))) < 0.3
                if sameSize, moved <= max(1, cur.cells / 4), sameLook, roadsReady, sameWidth { return }
            }
            patchProcedural = data.chart == nil && lastZoom < Self.proceduralZoom
            startPatch(want)
        } else if patchSpec != nil {
            // Back to the whole coarse grid.
            patchGeneration += 1
            patchSpec = nil
            patchNode?.removeFromParentNode()
            patchNode = nil
            setRoads([])
            patchRoads = false
            if let geo = data.terrain.makeGeometry() {
                built.terrainNode.geometry = geo.geometry
                built.terrainNode.geometry?.materials = [built.terrainMaterial]
            }
        }
    }

    private func setRoads(_ layers: [GeometryBox?]) {
        for n in roadNodes { n.removeFromParentNode() }
        roadNodes = layers.map { box in
            let n = box?.node(roadMaterial) ?? SCNNode()
            roadRoot.addChildNode(n)
            return n
        }
        frame(zoom: lastZoom, dist: lastDist, vert: tubeVert)
    }

    private func startPatch(_ spec: PatchSpec) {
        patchBuilding = true
        patchGeneration += 1
        let gen = patchGeneration
        let world = self.world, data = self.data
        let procedural = patchProcedural
        let sun = built.sunDir
        // The roads, a little ahead of the zoom where they show; never thinner on screen than about a pixel and a half.
        let roads = lastZoom < Self.roadsZoom * 1.15
        patchDist = lastDist
        let minHalf = lastDist / data.k * (data.chart != nil ? 0.0008 : 0.0005)
        // The drawn houses give way to the ride's own as the map comes right in (they stream in close).
        let houses = sstep(0.03, 0.12, lastZoom)
        let metal = self.metal
        Task.detached(priority: .userInitiated) { [weak self] in
            let t0 = Date()
            let out = MapDetail.buildPatch(world, data, spec, textured: procedural, sun: sun, roads: roads, minHalf: minHalf,
                                           houses: houses, metal: metal)
            if LaunchFlags.perf {
                print(String(format: "[map] patch %dx%d built in %.2f s", spec.cells, spec.sub, Date().timeIntervalSince(t0)))
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                guard gen == self.patchGeneration else { self.patchBuilding = false; return }
                // The new patch's texture is uploaded before it's shown, so it never appears for a frame without one.
                var material: SCNMaterial = self.built.terrainMaterial
                if out.texture != nil || out.metalTexture != nil {
                    let m = SCNMaterial()
                    m.lightingModel = .constant
                    m.diffuse.contents = out.metalTexture?.texture ?? out.texture.map { UIImage(cgImage: $0) }
                    m.diffuse.mipFilter = .linear
                    m.diffuse.minificationFilter = .linear
                    m.diffuse.magnificationFilter = .linear
                    m.diffuse.maxAnisotropy = 8
                    m.diffuse.wrapS = .clamp
                    m.diffuse.wrapT = .clamp
                    material = m
                }
                let box = out.patch.map { NodeBox(node: $0.node(material)) }
                let roadGeos = out.roads, coarse = out.coarse
                guard let box, let view = self.view else {
                    self.installPatch(gen: gen, spec: spec, roads: roads, roadGeos: roadGeos, coarse: coarse, node: box)
                    return
                }
                view.prepareKeepingAlive([box.node]) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.installPatch(gen: gen, spec: spec, roads: roads, roadGeos: roadGeos, coarse: coarse, node: box)
                    }
                }
            }
        }
    }

    /// Swaps a finished patch in, all in one frame: the coarse grid with its hole, the patch, its roads.
    private func installPatch(gen: Int, spec: PatchSpec, roads: Bool, roadGeos: [GeometryBox?], coarse: GeometryBox?, node: NodeBox?) {
        patchBuilding = false
        guard gen == patchGeneration else { return }
        patchSpec = spec
        patchRoads = roads
        setRoads(roadGeos)
        if let coarse {
            built.terrainNode.geometry = coarse.geometry
            built.terrainNode.geometry?.materials = [built.terrainMaterial]
        }
        patchNode?.removeFromParentNode()
        patchNode = nil
        if let node {
            built.exag.addChildNode(node.node)
            patchNode = node.node
        }
    }

    nonisolated private static func buildPatch(_ w: WorldModel, _ d: MapData, _ s: PatchSpec, textured: Bool, sun: SIMD3<Float>,
                                               roads: Bool, minHalf: Float, houses: Float, metal: MetalBox?)
        -> (patch: GeometryBox?, coarse: GeometryBox?, texture: CGImage?, metalTexture: TextureBox?, roads: [GeometryBox?]) {
        let n = d.gridN
        let stepW = 2 * d.worldHalf / Float(n)
        let lo = d.centre - SIMD2(repeating: d.worldHalf)
        let cellsI = s.i1 - s.i0, cellsJ = s.j1 - s.j0
        let S = cellsI * s.sub, T = cellsJ * s.sub
        var hs = [Float](repeating: 0, count: (S + 1) * (T + 1))
        var gs: [WorldModel.Ground] = []
        gs.reserveCapacity((S + 1) * (T + 1))
        for j in 0...T {
            for i in 0...S {
                let gi = Float(s.i0) + Float(i) / Float(s.sub), gj = Float(s.j0) + Float(j) / Float(s.sub)
                let x = lo.x + gi * stepW, z = lo.y + gj * stepW
                let g = w.ground(x, z)
                // The rim takes the coarse grid's height, so the seam with it is tight.
                let edge = i == 0 || i == S || j == 0 || j == T
                hs[j * (S + 1) + i] = edge ? d.coarseHeight(gi, gj) : d.tableHeight(w, SIMD2(x, z), g.h)
                gs.append(g)
            }
        }
        var mesh = MeshData()
        let fs = stepW / Float(s.sub)
        let chart = d.chart
        let painted = textured || chart != nil
        var normals = [SIMD3<Float>](repeating: SIMD3(0, 1, 0), count: (S + 1) * (T + 1))
        for j in 0...T {
            for i in 0...S {
                let gi = Float(s.i0) + Float(i) / Float(s.sub), gj = Float(s.j0) + Float(j) / Float(s.sub)
                let x = lo.x + gi * stepW, z = lo.y + gj * stepW
                let h = hs[j * (S + 1) + i]
                let hx = hs[j * (S + 1) + min(i + 1, S)] - hs[j * (S + 1) + max(i - 1, 0)]
                let hz = hs[min(j + 1, T) * (S + 1) + i] - hs[max(j - 1, 0) * (S + 1) + i]
                let ny = 1 / sqrt((hx * hx + hz * hz) / (4 * fs * fs) + 1)
                let nrm = simd_normalize(SIMD3(-hx / (2 * fs), 1, -hz / (2 * fs)))
                normals[j * (S + 1) + i] = nrm
                // Drawn with a texture (the painted country, or the drawn map), the vertices are white: SceneKit multiplies
                // their colour into the texture.
                let col = painted || d.fabric != nil ? SIMD3<Float>(repeating: 1)
                    : w.groundColor(gs[j * (S + 1) + i], x: x, z: z, slope: 1 - ny, footprint: fs)
                mesh.normals.append(nrm)
                let uv = painted ? SIMD2(Float(i) / Float(S), Float(j) / Float(T)) : d.fabricUV(x, z)
                // At the ground's true height: what streams in on top (the roadside, the trees) stands on it.
                mesh.vertex(d.map(x, h, z), col, uv: uv)
            }
        }
        for j in 0..<T {
            for i in 0..<S {
                let a = UInt32(j * (S + 1) + i), b = a + 1, c = a + UInt32(S + 1), dd = c + 1
                mesh.tri(a, c, b); mesh.tri(b, c, dd)
            }
        }
        // The coarse grid without the cells under the patch.
        var coarse = d.terrain
        var idx: [UInt32] = []
        idx.reserveCapacity(coarse.indices.count)
        for c in 0..<(n * n) {
            let i = c % n, j = c / n
            if i >= s.i0 && i < s.i1 && j >= s.j0 && j < s.j1 { continue }
            idx.append(contentsOf: coarse.indices[c * 6..<c * 6 + 6])
        }
        coarse.indices = idx
        let shade = Self.shade(w, d, sun: sun)
        let x0 = lo.x + Float(s.i0) * stepW, z0 = lo.y + Float(s.j0) * stepW
        var texture: CGImage?
        var metalTexture: TextureBox?
        if let chart {
            // The island's drawn map over the patch, painted afresh at the patch's own resolution: the same painter as the
            // far image, so it meets it without a seam and shows the same thing at every zoom.
            let side = Self.chartSide
            let width = cellsI >= cellsJ ? side : max(64, side * cellsI / max(cellsJ, 1))
            let height = cellsJ >= cellsI ? side : max(64, side * cellsJ / max(cellsI, 1))
            if let ctx = chart.paint(lo: SIMD2(x0, z0), size: SIMD2(Float(S) * fs, Float(T) * fs), width: width, height: height,
                                     grid: 4, ss: 1, houses: houses) {
                if let metal, let tex = metal.texture(from: ctx) {
                    metalTexture = TextureBox(texture: tex)
                } else {
                    texture = ctx.makeImage()
                }
            }
        } else if textured {
            texture = paint(w, lo: lo, stepW: stepW, spec: s, S: S, T: T, grounds: gs, normals: normals, light: shade)
        }
        var roadGeos: [GeometryBox?] = []
        if roads {
            // Laid on this patch exactly as it's drawn: the same samples, split into the same two triangles a cell.
            let heights = hs, nrms = normals
            func cell(_ q: SIMD2<Float>) -> (Int, Int, Float, Float) {
                let gx = min(max((q.x - x0) / fs, 0), Float(S)), gz = min(max((q.y - z0) / fs, 0), Float(T))
                let i = min(Int(gx), S - 1), j = min(Int(gz), T - 1)
                return (i, j, gx - Float(i), gz - Float(j))
            }
            let ground = MapRoads.Ground(height: { q in
                let (i, j, fx, fz) = cell(q)
                let k = j * (S + 1) + i
                let a = heights[k], b = heights[k + 1], c = heights[k + S + 1], e = heights[k + S + 2]
                return fx + fz <= 1 ? a + (b - a) * fx + (c - a) * fz : e + (c - e) * (1 - fx) + (b - e) * (1 - fz)
            }, normal: { q in
                let (i, j, fx, fz) = cell(q)
                let k = j * (S + 1) + i
                let top: SIMD3<Float> = nrms[k] * ((1 - fx) * (1 - fz)) + nrms[k + 1] * (fx * (1 - fz))
                let bottom: SIMD3<Float> = nrms[k + S + 1] * ((1 - fx) * fz) + nrms[k + S + 2] * (fx * fz)
                return simd_normalize(top + bottom)
            })
            // Lit as the ground under them is (a city's flat drawn map isn't lit at all, nor are the island's map roads).
            let city = w.city != nil && d.fabric != nil
            let look: MapRoads.Look = chart != nil ? .chart : (city ? (textured ? .cityStreets : .mapStreets) : .country)
            let flat: @Sendable (SIMD3<Float>) -> Float = { _ in 1 }
            let light = (city && !textured) || chart != nil ? flat : shade
            // The patch, kept a step inside the table's edge: there the ground turns down into the plinth, and a street
            // laid on it would hang off the table.
            let tableLo = d.centre - SIMD2(repeating: d.worldHalf - stepW), tableHi = d.centre + SIMD2(repeating: d.worldHalf - stepW)
            let box = (simd_max(SIMD2(x0, z0), tableLo), simd_min(SIMD2(x0 + Float(S) * fs, z0 + Float(T) * fs), tableHi))
            // A road follows the ground's folds; a city's streets lie on nearly flat ground, so they're cut less often.
            let spacing = city ? min(max(fs * 1.5, 6), 60) : min(max(fs * 0.6, 4), 40)
            let layers = MapRoads.build(d.roadLines, look: look, world: w, d: d, box: box, spacing: spacing,
                                        minHalf: minHalf, ground: ground, light: light)
            roadGeos = layers.map { $0.makeGeometry() }
        }
        return (mesh.makeGeometry(), coarse.makeGeometry(), texture, metalTexture, roadGeos)
    }

    /// How bright the ground is drawn for its slope: under a painted chart as the chart is (lit from the north-west), so
    /// the painted close ground meets the drawn map round it without a seam; elsewhere by the table's sun.
    nonisolated private static func shade(_ w: WorldModel, _ d: MapData, sun: SIMD3<Float>) -> @Sendable (SIMD3<Float>) -> Float {
        if d.chart != nil {
            let mapSun = simd_normalize(SIMD3<Float>(-0.55, 0.75, -0.4))
            return { n in 0.6 + 0.55 * max(simd_dot(n, mapSun), 0) }
        }
        return { n in 0.62 + 0.5 * max(simd_dot(n, sun), 0) }
    }

    /// A city's close ground painted per texel over the patch: the ground's colour at every point (streets, parks,
    /// the river's foreshore) with the slopes shaded, so the close view is a picture, not a mosaic. The ground's slow
    /// values (height, biome, distance to the road) are read between the mesh's samples; the colour's own detail
    /// (kerbs, paving) is worked out at every texel.
    nonisolated private static func paint(_ w: WorldModel, lo: SIMD2<Float>, stepW: Float, spec s: PatchSpec, S: Int, T: Int,
                                          grounds: [WorldModel.Ground], normals: [SIMD3<Float>],
                                          light shade: @Sendable (SIMD3<Float>) -> Float) -> CGImage? {
        let metres = Float(S) * stepW / Float(s.sub)
        let side = min(max(Int((metres / 0.75 / 64).rounded()) * 64, 768), 1024)
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        let x0 = lo.x + Float(s.i0) * stepW, z0 = lo.y + Float(s.j0) * stepW
        let fs = stepW / Float(s.sub)
        let texel = metres / Float(side)
        let rows = 32
        pixels.withUnsafeMutableBufferPointer { buf in
            let base = buf.baseAddress!
            DispatchQueue.concurrentPerform(iterations: (side + rows - 1) / rows) { block in
                for py in (block * rows)..<min((block + 1) * rows, side) {
                    let v = (Float(py) + 0.5) / Float(side)
                    let gz = v * Float(T)
                    let j = min(Int(gz), T - 1), fz = gz - Float(j)
                    for px in 0..<side {
                        let u = (Float(px) + 0.5) / Float(side)
                        let gx = u * Float(S)
                        let i = min(Int(gx), S - 1), fx = gx - Float(i)
                        let k00 = j * (S + 1) + i, k10 = k00 + 1, k01 = k00 + S + 1, k11 = k01 + 1
                        let g00 = grounds[k00], g10 = grounds[k10], g01 = grounds[k01], g11 = grounds[k11]
                        let w00 = (1 - fx) * (1 - fz), w10 = fx * (1 - fz), w01 = (1 - fx) * fz, w11 = fx * fz
                        var g = g00
                        g.h = g00.h * w00 + g10.h * w10 + g01.h * w01 + g11.h * w11
                        g.weights = g00.weights * w00 + g10.weights * w10 + g01.weights * w01 + g11.weights * w11
                        g.roadDist = g00.roadDist * w00 + g10.roadDist * w10 + g01.roadDist * w01 + g11.roadDist * w11
                        g.sea = g00.sea * w00 + g10.sea * w10 + g01.sea * w01 + g11.sea * w11
                        g.nearLine = (fx < 0.5 ? (fz < 0.5 ? g00 : g01) : (fz < 0.5 ? g10 : g11)).nearLine
                        let nrm = simd_normalize(normals[k00] * w00 + normals[k10] * w10 + normals[k01] * w01 + normals[k11] * w11)
                        let x = x0 + gx * fs, z = z0 + gz * fs
                        var c = w.groundColor(g, x: x, z: z, slope: 1 - nrm.y, footprint: texel)
                        // Daylight on the slopes.
                        c = simd_clamp(c * shade(nrm), SIMD3(repeating: 0), SIMD3(repeating: 1))
                        let o = (py * side + px) * 4
                        base[o] = UInt8(pow(c.x, 1 / 2.2) * 255)
                        base[o + 1] = UInt8(pow(c.y, 1 / 2.2) * 255)
                        base[o + 2] = UInt8(pow(c.z, 1 / 2.2) * 255)
                    }
                }
            }
        }
        let data = Data(pixels)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    // MARK: The roads and the roadside

    /// One streamer for the map's whole life, at one reach: rebuilt whenever the reach changed as you zoomed, each
    /// rebuild would empty the map of its houses and roadside for a moment.
    private func updateDressing(worldXZ: SIMD2<Float>, zoom: Float, now: Double) {
        if dressingOn, zoom > Self.dressingOut {
            dressingOn = false
            dressing?.clear()
        } else if !dressingOn, zoom < Self.dressingIn {
            dressingOn = true
        }
        guard dressingOn, let mats = built.mats else { return }
        if dressing == nil {
            // Dressed as the course is with no one riding it: a solo race's arches, or a lap's free ride's.
            let shown = world
            let d = DressingStreamer(world: world, units: .metric, race: RouteDressing.Race.preview(world.course), reach: dressingReach) { c in
                let n = SCNNode()
                let materials = [mats.road, mats.glow, mats.props, mats.animated, mats.windows, mats.pools, mats.halos, mats.neon, mats.boards]
                for (i, box) in c.geos.enumerated() {
                    // No lamp halos on the table, and no road surface: the map lays its own roads (the ribbons), which the
                    // ride's road under them could only fight.
                    guard let box, i < materials.count, i != 6, i != 0 else { continue }
                    let g = box.node(materials[i])
                    if i >= 5 && i != 8 { g.renderingOrder = 5 }
                    n.addChildNode(g)
                }
                if let people = CrowdMesh.table(c, mats) { n.addChildNode(people) }
                for t in ModelTextureShader.nodes(c, world: shown, mats: mats) { n.addChildNode(t) }
                for v in c.village.nodes(world: shown, mats: mats, levels: false) { n.addChildNode(v) }
                for b in c.banners { n.addChildNode(MapScene.bannerNode(b, mats: mats)) }
                return n
            }
            d.view = view
            built.shifted.addChildNode(d.root)
            dressing = d
        }
        let h = data.groundHeight(atTable: data.table(ofWorldXZ: worldXZ))
        dressing?.update(camera: SIMD3(worldXZ.x, h, worldXZ.y), now: now)
    }

    // MARK: Trees and rocks

    private func updateTiles(worldXZ: SIMD2<Float>, zoom: Float, radius: Float, dist: Float) {
        // A real city's trees come with its buildings; open country gets the ride's own tiles when close.
        if treesOn, zoom > Self.treesOut || world.city != nil {
            treesOn = false
        } else if !treesOn, zoom < Self.treesIn, world.city == nil {
            treesOn = true
        }
        guard treesOn else {
            if !tiles.isEmpty {
                for (_, t) in tiles { t.node.removeFromParentNode() }
                tiles.removeAll()
            }
            return
        }
        // Full trees close in, their lighter far versions further out: each tile is swapped for the other kind only once
        // its replacement is built, never all of them dropped at once (or the wood would vanish and grow back).
        if dist < treeDetailDist * 0.85 { tileLOD = 0 } else if dist > treeDetailDist * 1.15 { tileLOD = 1 }
        let size = TileBuilder.size
        let reach = min(radius * data.metresPerUnit, treeReach)
        let ci = Int32((worldXZ.x / size).rounded(.down)), cj = Int32((worldXZ.y / size).rounded(.down))
        let span = Int32(ceil(reach / size))
        var wanted = Set<TileKey>()
        for j in (cj - span)...(cj + span) {
            for i in (ci - span)...(ci + span) {
                let key = TileKey(i: i, j: j, level: 0)
                if key.distance(to: worldXZ) < reach { wanted.insert(key) }
            }
        }
        // Gone a little beyond reach (not the moment it's crossed).
        for (key, t) in tiles where !wanted.contains(key) && key.distance(to: worldXZ) > reach + size * 0.5 {
            t.node.removeFromParentNode()
            tiles[key] = nil
        }
        let missing = wanted.filter { (tiles[$0]?.lod != tileLOD) && !tilesInFlight.contains($0) }
            .sorted { $0.distance(to: worldXZ) < $1.distance(to: worldXZ) }
        for key in missing.prefix(max(0, 4 - tilesInFlight.count)) {
            tilesInFlight.insert(key)
            let world = self.world, lod = tileLOD
            Task.detached(priority: .utility) { [weak self] in
                // Built already baked; only its trees and rocks are wanted (baking again would empty them).
                var out = TileBuilder.build(world, key, lod: lod, props: true)
                out.groundGeo = nil
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.tilesInFlight.remove(key)
                    guard self.treesOn, lod == self.tileLOD, self.tiles[key]?.lod != lod else { return }
                    let node = SCNNode()
                    guard let mats = self.built.mats else { return }
                    if let p = out.propsGeo { node.addChildNode(p.node(mats.props)) }
                    if let f = out.foliageGeo { node.addChildNode(f.node(mats.animated)) }
                    if let q = out.quietPropsGeo { node.addChildNode(q.node(mats.props)) }
                    if let q = out.quietFoliageGeo { node.addChildNode(q.node(mats.animated)) }
                    self.tiles[key]?.node.removeFromParentNode()
                    self.tileRoot.addChildNode(node)
                    self.tiles[key] = (node, lod)
                }
            }
        }
    }

    // MARK: Landmarks

    /// The island's landmarks as the ride builds them (the castle, the lighthouse, the telescope…), standing on the
    /// map once you come in close; built once, then only shown and hidden.
    private func updateLandmarks(zoom: Float) {
        guard world.hasNetwork else { return }
        if let root = landmarkRoot {
            if root.isHidden, zoom < Self.landmarksIn { root.isHidden = false } else if !root.isHidden, zoom > Self.landmarksOut { root.isHidden = true }
            return
        }
        guard zoom < Self.landmarksIn, !landmarksBuilding, let mats = built.mats else { return }
        landmarksBuilding = true
        let world = self.world
        Task { @MainActor [weak self] in
            let root = await SetPieces.node(world, mats: mats)
            guard let self else { return }
            root.isHidden = self.lastZoom > Self.landmarksOut
            self.built.shifted.addChildNode(root)
            self.landmarkRoot = root
        }
    }
}

/// The GPU and a queue, for building a texture off the main thread.
struct MetalBox: @unchecked Sendable {
    let device: MTLDevice
    let queue: MTLCommandQueue

    /// A bitmap as a mipmapped texture, uploaded and its mipmaps made before it's handed over.
    func texture(from ctx: CGContext) -> MTLTexture? {
        let w = ctx.width, h = ctx.height
        guard let data = ctx.data else { return nil }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: w, height: h, mipmapped: true)
        desc.usage = .shaderRead
        desc.storageMode = .private
        guard let tex = device.makeTexture(descriptor: desc),
              let buffer = device.makeBuffer(bytes: data, length: ctx.bytesPerRow * h, options: .storageModeShared),
              let cmd = queue.makeCommandBuffer(), let blit = cmd.makeBlitCommandEncoder() else { return nil }
        blit.copy(from: buffer, sourceOffset: 0, sourceBytesPerRow: ctx.bytesPerRow, sourceBytesPerImage: ctx.bytesPerRow * h,
                  sourceSize: MTLSize(width: w, height: h, depth: 1), to: tex, destinationSlice: 0, destinationLevel: 0,
                  destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        blit.generateMipmaps(for: tex)
        blit.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        return cmd.status == .completed ? tex : nil
    }
}

/// A texture handed from the thread that built it to the main thread.
struct TextureBox: @unchecked Sendable {
    let texture: MTLTexture
}

/// The table's city packed tighter still than `MeshData.makeGeometry` packs it (one Metal buffer the GPU draws from):
/// colours as half floats, since the whole real city is on the card at once.
enum TableGeometry {
    nonisolated(unsafe) static let device: MTLDevice? = MTLCreateSystemDefaultDevice()

    /// The city with every piece repacked (left alone without a GPU, or with `-bikar-mapoff pack`).
    static func pack(_ city: Landmarks.Built) -> Landmarks.Built {
        guard let device, !MapDebug.off.contains("pack") else { return city }
        var out = city
        for i in out.chunks.indices {
            out.chunks[i].geos = out.chunks[i].geos.map { $0.map { pack($0, device) } }
        }
        out.water = out.water.map { pack($0, device) }
        for i in out.wheels.indices {
            out.wheels[i].props = out.wheels[i].props.map { pack($0, device) }
            out.wheels[i].glow = out.wheels[i].glow.map { pack($0, device) }
        }
        return out
    }

    /// One geometry as `MeshData.makeGeometry` builds it (positions, colours, texture coordinates, maybe normals; one
    /// element of 32-bit triangles), interleaved into one buffer; the geometry itself if it's anything else.
    private static func pack(_ box: GeometryBox, _ device: MTLDevice) -> GeometryBox {
        let g = box.geometry
        guard g.elements.count == 1, let e = g.elements.first, e.primitiveType == .triangles,
              let pos = g.sources(for: .vertex).first, pos.usesFloatComponents, pos.bytesPerComponent == 4, pos.componentsPerVector == 3
        else { return box }
        let n = pos.vectorCount
        let col = g.sources(for: .color).first, uv = g.sources(for: .texcoord).first, nrm = g.sources(for: .normal).first
        for s in [col, uv, nrm].compactMap({ $0 }) where !s.usesFloatComponents || s.bytesPerComponent != 4 || s.vectorCount != n {
            return box
        }
        // position float3 · colour half4 · uv float2 · normal float3, each where the geometry has it.
        let colOff = 12, uvOff = colOff + (col != nil ? 8 : 0), nrmOff = uvOff + (uv != nil ? 8 : 0)
        let stride = nrmOff + (nrm != nil ? 12 : 0)
        let small = n <= Int(UInt16.max)
        let indexCount = e.primitiveCount * 3
        guard n > 0, let vbuf = device.makeBuffer(length: n * stride, options: .storageModeShared),
              let ibuf = device.makeBuffer(length: indexCount * (small ? 2 : 4), options: .storageModeShared) else { return box }
        let dst = vbuf.contents()
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        func floats(_ s: SCNGeometrySource, _ count: Int, _ body: (Int, SIMD4<Float>) -> Void) {
            s.data.withUnsafeBytes { raw in
                for i in 0..<n {
                    let o = s.dataOffset + i * s.dataStride
                    var v = SIMD4<Float>(0, 0, 0, 1)
                    for c in 0..<count { v[c] = raw.loadUnaligned(fromByteOffset: o + 4 * c, as: Float.self) }
                    body(i, v)
                }
            }
        }
        floats(pos, 3) { i, v in
            let p = SIMD3(v.x, v.y, v.z)
            lo = simd_min(lo, p); hi = simd_max(hi, p)
            dst.storeBytes(of: p.x, toByteOffset: i * stride, as: Float.self)
            dst.storeBytes(of: p.y, toByteOffset: i * stride + 4, as: Float.self)
            dst.storeBytes(of: p.z, toByteOffset: i * stride + 8, as: Float.self)
        }
        if let col {
            floats(col, min(col.componentsPerVector, 4)) { i, v in
                for c in 0..<4 { dst.storeBytes(of: half(v[c]), toByteOffset: i * stride + colOff + 2 * c, as: UInt16.self) }
            }
        }
        if let uv {
            floats(uv, 2) { i, v in
                dst.storeBytes(of: v.x, toByteOffset: i * stride + uvOff, as: Float.self)
                dst.storeBytes(of: v.y, toByteOffset: i * stride + uvOff + 4, as: Float.self)
            }
        }
        if let nrm {
            floats(nrm, 3) { i, v in
                for c in 0..<3 { dst.storeBytes(of: v[c], toByteOffset: i * stride + nrmOff + 4 * c, as: Float.self) }
            }
        }
        box.indices.withUnsafeBufferPointer { from in
            let out = ibuf.contents()
            for k in 0..<min(indexCount, from.count) {
                let v = from[k]
                if small { out.storeBytes(of: UInt16(truncatingIfNeeded: v), toByteOffset: 2 * k, as: UInt16.self) } else { out.storeBytes(of: v, toByteOffset: 4 * k, as: UInt32.self) }
            }
        }
        var sources = [SCNGeometrySource(buffer: vbuf, vertexFormat: .float3, semantic: .vertex, vertexCount: n, dataOffset: 0, dataStride: stride)]
        if col != nil { sources.append(SCNGeometrySource(buffer: vbuf, vertexFormat: .half4, semantic: .color, vertexCount: n, dataOffset: colOff, dataStride: stride)) }
        if uv != nil { sources.append(SCNGeometrySource(buffer: vbuf, vertexFormat: .float2, semantic: .texcoord, vertexCount: n, dataOffset: uvOff, dataStride: stride)) }
        if nrm != nil { sources.append(SCNGeometrySource(buffer: vbuf, vertexFormat: .float3, semantic: .normal, vertexCount: n, dataOffset: nrmOff, dataStride: stride)) }
        let element = SCNGeometryElement(buffer: ibuf, primitiveType: .triangles, primitiveCount: e.primitiveCount, bytesPerIndex: small ? 2 : 4)
        let out = SCNGeometry(sources: sources, elements: [element])
        // SceneKit can't read the bounds out of a Metal buffer: they're given, so the city is still culled.
        out.boundingBox = (SCNVector3(lo.x, lo.y, lo.z), SCNVector3(hi.x, hi.y, hi.z))
        return GeometryBox(geometry: out, indices: ibuf, bytes: small ? 2 : 4)
    }

    /// A float as a half float's bits (rounded; tiny values to zero, huge ones to the largest half), for colours.
    @inline(__always) static func half(_ f: Float) -> UInt16 {
        let b = f.bitPattern
        let sign = UInt16((b >> 16) & 0x8000)
        var exp = Int((b >> 23) & 0xFF) - 112
        var mant = b & 0x7F_FFFF
        guard exp > 0 else { return sign }
        mant += 0x1000
        if mant & 0x80_0000 != 0 { mant = 0; exp += 1 }
        guard exp < 31 else { return sign | 0x7BFF }
        return sign | UInt16(exp << 10) | UInt16(mant >> 13)
    }
}

@MainActor
public enum MapScene {
    public struct Built {
        public let scene: SCNScene
        public let camera: SCNNode
        /// The model: `exag` scales its heights; `shifted` is world metres under the table's scale.
        let table: SCNNode
        public let exag: SCNNode
        let shifted: SCNNode
        let terrainNode: SCNNode
        /// What the ground is drawn with: the world's terrain shader, or a city's flat map as a texture.
        let terrainMaterial: SCNMaterial
        let routeNode: SCNNode
        let branchNode: SCNNode
        public let extrasNode: SCNNode?
        public let markersNode: SCNNode?
        /// Names, kept outside the height scale so they aren't stretched (MapLabels.swift).
        public let labels: [MapLabel]
        /// The ride's materials, for the 3D table and what streams onto it; none on the flat card, which has its own few.
        let mats: WorldMaterials?
        /// What the route's tubes are drawn with.
        let glow: SCNMaterial
        /// Where the table's daylight comes from (for painting the close ground).
        let sunDir: SIMD3<Float>
        /// The light that runs round the route; it shrinks with the tubes as the view comes in.
        let lapDot: SCNNode?
        /// The floor round the table, which mirrors it on the full map.
        public let floorNode: SCNNode
    }

    /// The drawn map as a mipmapped texture, no bigger than `MapMemory.fabricSide` a side: from a painted chart's image,
    /// or the map's picture (its file). Off the main thread; nil without a GPU (the map then hands SceneKit the image).
    nonisolated static func loadFabric(_ file: URL?, image: CGImage?) -> TextureBox? {
        guard !MapDebug.off.contains("texload"), let device = TableGeometry.device else { return nil }
        var cg = image
        if cg == nil, let file, let src = CGImageSourceCreateWithURL(file as CFURL, nil) {
            // Decoded straight to the size wanted (a 4 GB iPad's is 2048 a side), and dropped once it's uploaded.
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: MapMemory.fabricSide,
                                         kCGImageSourceShouldCacheImmediately: true]
            cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
        }
        // Drawn into an opaque sRGB bitmap first: a JPEG decodes with its fourth byte undefined, and the GPU would read that
        // as alpha (the map would come out see-through, the floor's grid showing through the streets).
        guard let cg, let space = CGColorSpace(name: CGColorSpace.sRGB), let queue = device.makeCommandQueue(),
              let ctx = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return MetalBox(device: device, queue: queue).texture(from: ctx).map { TextureBox(texture: $0) }
    }

    /// A sign or gantry as a textured plane, as the ride draws it.
    static func bannerNode(_ b: RouteDressing.Banner, mats: WorldMaterials) -> SCNNode {
        let image: UIImage
        switch b.art {
        case let .neon(title, sub, color, checker):
            image = RetroTextures.sign(title, sub: sub, color: UIColor(hex: color),
                                       size: b.width < 3 ? CGSize(width: 384, height: 160) : CGSize(width: 768, height: 200), checker: checker)
        case let .words(title, under, color, underColor, glow):
            return ArchWords.node(b, ArchWords.material(RetroTextures.archWords(title, under, color: color, underColor: underColor), glow: glow, mats))
        case let .flat(title, sub, fill, text): image = RetroTextures.flatBanner(title, sub: sub, fill: fill, text: text)
        case let .fork(l, ls, r, rs, hl): image = RetroTextures.forkSign(left: l, leftSub: ls, right: r, rightSub: rs, highlightLeft: hl)
        case let .sign(library, style, text): image = MapSigns.picture(library: library, style: style, text: text)
        case let .bend(number, sub): image = RetroTextures.bendSign(number, sub: sub)
        }
        let plane = SCNPlane(width: CGFloat(b.width), height: CGFloat(b.height))
        let material = mats.sign(image, glow: 0.4)
        // The lit sign shader draws every pixel opaque: a sign's clear parts are cut out, not black.
        var mods = material.shaderModifiers ?? [:]
        mods[.surface] = "if (_surface.diffuse.a < 0.5) { discard_fragment(); }"
        material.shaderModifiers = mods
        plane.materials = [material]
        let node = SCNNode(geometry: plane)
        node.simdPosition = b.position
        node.eulerAngles.y = b.yaw
        return node
    }

    public static func make(_ d: MapData, world: WorldModel) -> Built {
        let scene = SCNScene()
        // A clear daylight table-top (moonlit at night), so the route reads at a glance.
        let source = world.atmosphere
        let night = world.plan.time == .night
        var a = Atmosphere.make(night ? .night : .day, .clear, azimuth: 0.6, snowy: false)
        a.fogDensity = 0
        a.sunDir = simd_normalize(SIMD3(0.45, night ? 0.6 : 0.75, 0.35))
        if night {
            a.ambSky *= 3.4
            a.ambGround *= 3.4
            a.sunColor *= 2.2
        } else {
            a.sunColor *= 0.95
        }
        a.night = source.night
        // The flat card is all vertex colours and the drawn map, unlit: it needs none of the ride's materials (their
        // shaders and atlases), only plain ones.
        let mats = d.card ? nil : WorldMaterials(a, fogBase: 0, grid: world.plan.biomes == [.grid])
        let plain = Materials.unlit(UIColor.white)
        let glow = mats?.glow ?? plain
        let ground = mats?.terrain ?? plain

        let table = SCNNode()
        let exag = SCNNode()
        exag.simdScale = SIMD3(1, d.exaggeration, 1)
        table.addChildNode(exag)
        let terrainMaterial: SCNMaterial
        // The texture loaded with the data; failing that, the image itself.
        let fabricContents: Any? = d.fabricTexture.map { $0.texture as Any }
            ?? d.fabricImage.map { UIImage(cgImage: $0) as Any }
            ?? d.fabricFile.flatMap { UIImage(contentsOfFile: $0.path) }
        if d.fabric != nil, !MapDebug.off.contains("fabric"), let image = fabricContents {
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = image
            m.diffuse.mipFilter = .linear
            m.diffuse.minificationFilter = .linear
            m.diffuse.magnificationFilter = .linear
            // Sharp where the tilted table runs away from the camera, not smeared.
            m.diffuse.maxAnisotropy = 8
            m.diffuse.wrapS = .clamp
            m.diffuse.wrapT = .clamp
            m.diffuse.intensity = CGFloat(d.fabricIntensity)
            if d.fabricSaturation != 1 {
                // More colour (in linear light, about the grey of the same brightness), never below black.
                m.shaderModifiers = [.surface: """
                    #pragma body
                    float3 c = _surface.diffuse.rgb;
                    float grey = dot(c, float3(0.2126, 0.7152, 0.0722));
                    _surface.diffuse.rgb = max(mix(float3(grey), c, \(d.fabricSaturation)), float3(0.0));
                    """]
            }
            terrainMaterial = m
        } else {
            terrainMaterial = ground
        }
        let terrainNode = d.terrain.node(terrainMaterial) ?? SCNNode()
        exag.addChildNode(terrainNode)
        if let plinth = d.plinth.node(ground) { exag.addChildNode(plinth) }
        let routeNode = d.route.node(glow) ?? SCNNode()
        exag.addChildNode(routeNode)
        let branchNode = d.branches.node(glow) ?? SCNNode()
        exag.addChildNode(branchNode)
        let markersNode = d.markers.node(glow)
        if let markersNode { exag.addChildNode(markersNode) }
        let extrasNode = d.extras.node(glow)
        if let extrasNode { exag.addChildNode(extrasNode) }
        // World metres → the table: shift, then scale. The real city lives here, and so does streamed detail.
        let scaled = SCNNode()
        scaled.simdScale = d.worldScale
        let shifted = SCNNode()
        shifted.simdPosition = d.worldShift
        scaled.addChildNode(shifted)
        exag.addChildNode(scaled)
        if let city = d.city, let mats {
            let materials = [mats.road, mats.glow, mats.props, mats.animated, mats.windows, mats.pools, mats.halos, mats.neon, mats.boards]
            for c in city.chunks {
                for (i, box) in c.geos.enumerated() {
                    guard let box, i < materials.count, i != 6 else { continue }   // no lamp halos on the table
                    shifted.addChildNode(box.node(materials[i]))
                }
            }
            for c in city.chunks { for b in c.banners { shifted.addChildNode(bannerNode(b, mats: mats)) } }
            if let water = city.water { shifted.addChildNode(water.node(mats.water)) }
            for wheel in city.wheels {
                let holder = SCNNode()
                holder.simdPosition = wheel.hub
                holder.eulerAngles.y = wheel.yaw
                if let g = wheel.props { holder.addChildNode(g.node(mats.props)) }
                if let g = wheel.glow { holder.addChildNode(g.node(mats.glow)) }
                shifted.addChildNode(holder)
            }
        }
        // A sheet of water over the sea bed, where the drawn map doesn't paint the sea flat itself.
        if let wy = d.waterY, !d.flatWater {
            let plane = SCNPlane(width: CGFloat(MapData.extent), height: CGFloat(MapData.extent))
            let wm = SCNMaterial()
            wm.lightingModel = .constant
            // A drawn map paints its own sea (shelf, sandbars, deep water), so the sheet over it is only a glaze.
            wm.diffuse.contents = UIColor(hex: a.night > 0.8 ? 0x123A6A : 0x2A86C8).withAlphaComponent(world.hasSeaFloor && d.fabric != nil ? 0.22 : 0.82)
            wm.isDoubleSided = true
            plane.materials = [wm]
            let water = SCNNode(geometry: plane)
            water.eulerAngles.x = -.pi / 2
            water.simdPosition = SIMD3(0, wy, 0)
            exag.addChildNode(water)
        }
        var labels: [MapLabel] = []
        for (i, l) in d.labels.enumerated() where !MapDebug.off.contains("labels") {
            let label = MapLabels.make(l, order: i * 2)
            label.node.isHidden = true
            table.addChildNode(label.node)
            labels.append(label)
        }
        // A light that runs round the route.
        var lapDot: SCNNode?
        if d.routeLine.count > 2 {
            // It runs along the tube's own line (`runner`), at the tube's height above it (`MapDetail.updateTubes`).
            let runner = SCNNode()
            let dot = SCNNode(geometry: SCNSphere(radius: 0.17))
            dot.simdScale = SIMD3(1, 1 / max(d.exaggeration, 1), 1)   // round, under the table's height scale
            dot.simdPosition.y = MapData.tubeLift(1, vert: d.exaggeration)
            lapDot = dot
            dot.geometry?.materials = [Materials.glow(UIColor(hex: 0x22E4FF))]
            dot.geometry?.firstMaterial?.emission.intensity = 3
            let anim = CAKeyframeAnimation(keyPath: "position")
            anim.values = d.routeLine.map { NSValue(scnVector3: SCNVector3($0.p.x, $0.p.y, $0.p.z)) }
            anim.keyTimes = d.routeAt.map { NSNumber(value: $0) }
            anim.duration = 22
            anim.repeatCount = .infinity
            anim.calculationMode = .linear
            runner.addAnimation(anim, forKey: "lap")
            runner.addChildNode(dot)
            exag.addChildNode(runner)
        }
        scene.rootNode.addChildNode(table)

        let floor = SCNFloor()
        // The card doesn't mirror the table in the floor: that's the whole scene drawn twice, for an edge you rarely see.
        floor.reflectivity = d.card || MapDebug.off.contains("floor") ? 0 : 0.25
        floor.reflectionFalloffEnd = 6
        let floorMat = Materials.unlit(RetroTextures.floorGrid, repeatTexture: true)
        floorMat.diffuse.contentsTransform = SCNMatrix4MakeScale(40, 40, 1)
        floor.materials = [floorMat]
        let floorNode = SCNNode(geometry: floor)
        floorNode.simdPosition = SIMD3(0, floorY, 0)
        scene.rootNode.addChildNode(floorNode)

        let cam = SCNCamera()
        cam.fieldOfView = 36
        cam.zNear = 0.05
        cam.zFar = 200
        // The full map glows (HDR, bloom, a vignette); the card is drawn plainly, without the render targets those need.
        cam.wantsHDR = !d.card && !MapDebug.off.contains("hdr")
        if cam.wantsHDR {
            // One exposure at every zoom: adapting to the dark room round the table would wash the whole map out when
            // you're zoomed right out, and darken it as you come in.
            cam.wantsExposureAdaptation = false
            cam.bloomIntensity = 0.8
            cam.bloomThreshold = 0.9
            cam.bloomBlurRadius = 6
            cam.vignettingIntensity = 0.5
            cam.vignettingPower = 0.8
        }
        let camNode = SCNNode()
        camNode.name = "camera"
        camNode.camera = cam
        camNode.simdPosition = SIMD3(0, 31, 19)
        camNode.simdLook(at: SIMD3(0, 0, 0))
        scene.rootNode.addChildNode(camNode)
        scene.background.contents = UIColor(hex: 0x0A0618)
        return Built(scene: scene, camera: camNode, table: table, exag: exag, shifted: shifted, terrainNode: terrainNode, terrainMaterial: terrainMaterial,
                     routeNode: routeNode, branchNode: branchNode, extrasNode: extrasNode, markersNode: markersNode, labels: labels, mats: mats, glow: glow, sunDir: a.sunDir, lapDot: lapDot, floorNode: floorNode)
    }
}
