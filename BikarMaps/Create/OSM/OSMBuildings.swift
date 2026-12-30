import Foundation
import simd

/// OpenStreetMap's buildings as shapes to draw: each footprint, its height (from its `height` or `building:levels`
/// tags, or guessed from its kind and the land round it), its roof (`roof:shape`, or gabled or hipped over a house's
/// footprint, one over each wing where it isn't a rectangle, flat otherwise) and its colours (`building:colour`, `roof:colour`, `building:material`,
/// or the country's own palette), then drawn as a part of a square's model: a house's walls in brick, stone, render or
/// boards with its own windows and door (OSMHouse.swift), a bigger building's in the world's window texture, roofs in its
/// building materials, standing on its own ground.
enum OSMBuildings {
    /// `winged`: a house of several wings (an L, a T, one with an extension), a gabled roof over each (OSMWings.swift).
    /// `mono`: a hut's, falling one way (OSMHut.swift).
    enum Roof: Sendable { case flat, gabled, hipped, pyramidal, winged, mono }

    struct Shape: Sendable {
        var id: Int64
        /// The footprint, anticlockwise on a north-up map (the oriented box for a pitched roof over a rectangle).
        var ring: [P2]
        var centre: P2
        var box: Geo2.OrientedBox
        /// Eaves height and the roof's rise above them, metres.
        var wall: Double
        var rise: Double
        var roof: Roof
        var wallColour: SIMD3<Double>
        var roofColour: SIMD3<Double>
        var roofMaterial: String
        var glass: Bool
        /// How far its base reaches down below its floor (to meet the ground on a slope).
        var skirt: Double
        /// From the nearest route's road, metres.
        var distance: Double
        var area: Double
        var name: String?
        /// How far its floor is over the ground at its middle, and how much of its base shows at the most (`Seat`).
        var raise = 0.0
        var shows = 0.0
        /// What's on its walls, what a house's are built of, and the nearest point of the road its door faces.
        var front: Front = .facade
        var wallMaterial = "windows"
        var street: P2? = nil
        /// A `winged` roof's wings, the main one first.
        var wings: [Wing] = []
        /// A hut (OSMHut.swift): its roof has eaves.
        var hut = false

        /// Triangles drawn in full.
        var triangles: Int {
            (hut ? (roof == .gabled ? 10 : 8) + OSMBuildings.hutRoofTriangles(roof) : shell) + OSMBuildings.dressing(self)
        }

        /// Triangles in its walls and its roof alone, without eaves: its far version.
        var shell: Int {
            switch roof {
            case .flat: ring.count * 2 + max(ring.count - 2, 0)
            case .gabled: 8 + 2 + 4
            case .hipped: 8 + 6
            case .pyramidal: 8 + 4
            case .mono: 8 + 2
            case .winged: ring.count * 3 - 2 + wings.reduce(0) { $0 + 4 + $1.gables }
            }
        }
    }

    /// The feel of the country, for the palettes: map.json's flavours.
    enum Feel: String, Sendable { case temperate, mediterranean, alpine, other }

    static func metres(_ s: String?) -> Double? {
        guard var t = s?.trimmingCharacters(in: .whitespaces).lowercased(), !t.isEmpty else { return nil }
        var factor = 1.0
        if t.hasSuffix("ft") || t.hasSuffix("'") { factor = 0.3048; t = t.replacingOccurrences(of: "ft", with: "").replacingOccurrences(of: "'", with: "") }
        t = t.replacingOccurrences(of: "m", with: "").replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let v = Double(t), v.isFinite, v > 0 else { return nil }
        return v * factor
    }

    static let houseKinds: Set<String> = ["house", "detached", "semidetached_house", "terrace", "bungalow", "farm", "cottage", "villa", "residential", "chalet"]
    static let smallKinds: Set<String> = ["shed", "garage", "garages", "carport", "hut", "cabin", "kiosk", "toilets", "roof", "service", "transformer_tower", "bunker", "static_caravan", "shelter", "allotment_house"]
    static let farmKinds: Set<String> = ["barn", "farm_auxiliary", "stable", "cowshed", "sty", "silo", "slurry_tank", "agricultural"]

    /// A building's shape, or nil for one that isn't drawn (a roof without walls, a ruin, a tiny scrap, one across a cliff).
    /// `street`: the nearest point of the nearest road, for its front door.
    static func shape(_ b: OSMWorld.Building, feel: Feel, landuse: OSMWorld.AreaKind?, distance: Double, street: P2? = nil,
                      ground: (P2) -> Double?, rng: inout OSMRandom) -> Shape? {
        let t = b.tags
        let kind = t["building"] ?? "yes"
        if ["roof", "ruins", "construction", "collapsed", "no", "proposed", "disused", "carport"].contains(kind) { return nil }
        if t["location"] == "underground" || t["building:levels:underground"] != nil && t["building:levels"] == "0" { return nil }
        var ring = Geo2.simplifyRing(b.ring, tolerance: 0.35)
        ring = Geo2.anticlockwise(ring)
        guard ring.count >= 3 else { return nil }
        let area = Geo2.area(ring)
        guard area >= 6 else { return nil }
        let box = Geo2.orientedBox(ring)
        let levels = Double(t["building:levels"]?.replacingOccurrences(of: ",", with: ".") ?? "")
        let roofLevels = Double(t["roof:levels"] ?? "") ?? 0
        let glass = kind == "greenhouse" || t["building:material"] == "glass" && area < 400

        // How tall: the tags, or a guess by kind (a house two storeys, a shed one, a barn a tall one, a block by the land
        // it stands in).
        var storeys: Double
        var storey = 3.0
        if houseKinds.contains(kind) { storeys = kind == "bungalow" ? 1 : 2; storey = 2.8 }
        else if smallKinds.contains(kind) { storeys = 1; storey = area < 30 ? 2.5 : 2.8 }
        else if farmKinds.contains(kind) { storeys = 1; storey = area > 150 ? 6.5 : 4.5 }
        else if kind == "greenhouse" { storeys = 1; storey = 3.2 }
        else if ["apartments", "dormitory"].contains(kind) { storeys = 4 }
        else if ["industrial", "warehouse", "manufacture", "factory", "hangar", "storage_tank"].contains(kind) { storeys = 1; storey = area > 1500 ? 10 : 7.5 }
        else if ["church", "chapel", "cathedral", "mosque", "temple", "synagogue"].contains(kind) { storeys = 1; storey = area > 500 ? 15 : 9 }
        else if ["commercial", "retail", "office", "supermarket", "shop", "hotel", "civic", "public", "government", "school", "college", "university", "hospital", "train_station", "fire_station", "sports_hall"].contains(kind) {
            storeys = ["hospital", "hotel", "office"].contains(kind) ? 4 : (["supermarket", "retail", "sports_hall", "train_station"].contains(kind) ? 1 : 2)
            if storeys == 1 { storey = 6 }
        } else {
            // "yes": by its size and the land round it.
            switch landuse {
            case .industrial?: storeys = 1; storey = area > 800 ? 9 : 6
            case .commercial?: storeys = area < 60 ? 2 : 3
            case .farmland?, .meadow?: storeys = area < 40 ? 1 : (area > 300 ? 1 : 2); if area > 300 { storey = 6 }
            default:
                if area < 25 { storeys = 1; storey = 2.5 } else if area < 45 { storeys = 1; storey = 3 }
                else if area < 260 { storeys = 2; storey = 2.8 } else if area < 1200 { storeys = 3 } else { storeys = 1; storey = 8 }
            }
        }
        if let l = levels, l > 0, l < 200 { storeys = l; if storey > 4 { storey = 3 } }
        var wall = storeys * storey + (storeys > 1 ? 0.4 : 0.2)
        var tagged = false
        if let h = metres(t["height"]), h > 1.5, h < 900 {
            wall = h
            tagged = true
        }
        if let m = metres(t["min_height"]), m > 0, m < wall - 1 { /* raised parts are drawn from the ground */ }

        // The roof.
        let rect = area / max(box.area, 1e-6) >= 0.78
        let narrow = box.half.y
        let shapeTag = t["roof:shape"] ?? ""
        var roof: Roof
        switch shapeTag {
        case "flat", "skillion", "lean_to": roof = .flat
        case "gabled", "round", "saltbox", "gambrel", "sawtooth": roof = .gabled
        case "hipped", "half-hipped", "side_hipped", "mansard": roof = .hipped
        case "pyramidal", "dome", "onion", "cone", "conical": roof = .pyramidal
        default:
            let pitchedKind = houseKinds.contains(kind) || farmKinds.contains(kind) || ["church", "chapel", "cabin", "hut", "garage", "shed"].contains(kind)
            let pitchedYes = kind == "yes" && area < 320 && storeys <= 3 && landuse != .industrial
                && (landuse != .commercial || area < 200 && (feel == .temperate || feel == .alpine))
            if (pitchedKind || pitchedYes) && feel != .other {
                roof = feel == .mediterranean ? .hipped : .gabled
                if feel == .temperate, area > 90, box.half.x < box.half.y * 1.25 { roof = .hipped }
            } else {
                roof = .flat
            }
        }
        let pitch: Double = feel == .mediterranean ? 0.42 : (feel == .alpine ? 0.55 : 0.75)
        var wings: [Wing] = []
        if roof != .flat, !rect, narrow >= 1.2, box.half.x <= 40 { wings = Self.wings(ring, box: box, pitch: pitch) }
        if !wings.isEmpty { roof = .winged }
        else if roof != .flat && (!rect || narrow < 1.2 || box.half.x > 40) { roof = .flat }
        if roof == .gabled || roof == .hipped, box.half.x < box.half.y * 1.08 { roof = .pyramidal }
        var rise = 0.0
        if roof == .winged {
            rise = wings[0].rise
            if tagged { wall = max(wall - rise, 2.2) }
        } else if roof != .flat {
            rise = min(narrow * pitch, 6)
            if let rh = metres(t["roof:height"]), rh < 15 { rise = rh }
            if roofLevels > 0, rise < roofLevels * 2.5 { rise = min(roofLevels * 2.5, narrow * 1.2) }
            if tagged { wall = max(wall - rise, 2.2) }
            ring = box.corners
        }
        if kind == "church" || kind == "chapel" || kind == "cathedral", roof == .gabled { rise = min(narrow * 1.1, 10) }

        // Colours: the tags, else the country's palette by kind.
        let wallColour: SIMD3<Double>
        if let c = OSMColour.parse(t["building:colour"] ?? t["colour"]) {
            wallColour = c
        } else if let mat = t["building:material"], let c = materialColour(mat, &rng) {
            wallColour = c
        } else {
            wallColour = OSMColour.rgb(palette(kind: kind, landuse: landuse, feel: feel, tall: wall > 30).randomElement(using: &rng)!)
        }
        var roofColour: SIMD3<Double>
        var roofMaterial: String
        if roof == .flat {
            roofMaterial = glass ? "osm-glass" : "osm-roof-flat"
            roofColour = OSMColour.rgb([0x8A8884, 0x7C7A76, 0x96928A, 0x6E7074].randomElement(using: &rng)!)
        } else {
            switch feel {
            case .mediterranean:
                roofMaterial = "osm-roof-pantile"
                roofColour = OSMColour.rgb([0xB4613F, 0xC0704E, 0xA85A3C, 0xBC6A48].randomElement(using: &rng)!)
            case .alpine:
                roofMaterial = "osm-roof-shingle"
                roofColour = OSMColour.rgb([0x6A5A50, 0x5C5450, 0x7A6A5C, 0x606468].randomElement(using: &rng)!)
            case .temperate:
                if rng.unit() < 0.55 {
                    roofMaterial = "osm-roof-slate"
                    roofColour = OSMColour.rgb([0x4E555E, 0x5A5E66, 0x464C54].randomElement(using: &rng)!)
                } else {
                    roofMaterial = "osm-roof-tile"
                    roofColour = OSMColour.rgb([0x8C4A3A, 0x9A5844, 0x7E4636, 0xA0604A].randomElement(using: &rng)!)
                }
            case .other:
                roofMaterial = "osm-roof-slate"
                roofColour = OSMColour.rgb([0x5A5E66, 0x6A6460].randomElement(using: &rng)!)
            }
            if farmKinds.contains(kind) && rng.unit() < 0.5 {
                roofMaterial = "osm-roof-flat"
                roofColour = OSMColour.rgb([0x7A8086, 0x8A6A58, 0x6A7068].randomElement(using: &rng)!)
            }
        }
        if let c = OSMColour.parse(t["roof:colour"]) { roofColour = c }
        if glass {
            roofMaterial = "osm-glass"
            roofColour = OSMColour.rgb(0xD8E6E4)
        }

        // Its floor over the ground behind it and its base down to the lowest under it (drawn twice as tall as it is, as the
        // ride draws hills).
        let centre = Geo2.centroid(ring)
        guard let seat = Self.seat(ring, centre: centre, distance: distance, ground: ground) else { return nil }
        let front = Self.front(kind: kind, landuse: landuse, area: area, wall: max(wall, 2), glass: glass)
        var shape = Shape(id: b.id, ring: ring, centre: centre, box: box, wall: max(wall, 2), rise: rise, roof: roof,
                         wallColour: glass ? OSMColour.rgb(0xDCE8E6) : wallColour, roofColour: roofColour, roofMaterial: roofMaterial,
                         glass: glass, skirt: seat.skirt, distance: distance, area: area, name: t["name"], raise: seat.raise, shows: seat.shows,
                         front: front, wallMaterial: glass ? "osm-glass" : front == .facade ? "windows" : Self.wallMaterial(wallColour, tags: t, kind: kind, feel: feel),
                         street: street, wings: wings)
        if isHut(kind: kind, tags: t, landuse: landuse, area: area, fill: roof == .winged ? 0 : area / max(box.area, 1e-6), glass: glass) {
            shape.hut = true
            makeHut(&shape, tags: t, feel: feel)
        }
        return shape
    }

    static func materialColour(_ m: String, _ rng: inout OSMRandom) -> SIMD3<Double>? {
        let options: [UInt32]
        switch m {
        case "brick": options = [0xA65A46, 0xB06A52, 0x9A5444, 0xB87A5E]
        case "stone", "sandstone", "limestone", "granite": options = [0xD8C8A8, 0xC8B898, 0xBCB0A0, 0xE0D4B8]
        case "wood", "timber_framing": options = [0x9A7A5A, 0x8A6A4C, 0xB89A78]
        case "concrete", "cement_block": options = [0xB8B6B0, 0xA8A6A0]
        case "plaster", "render", "stucco": options = [0xEEE6D6, 0xE8DCC4, 0xF2ECE0]
        case "metal", "steel": options = [0xA0A8B0, 0x8E969E]
        case "glass", "mirror": options = [0x9AB4C4]
        default: return nil
        }
        return OSMColour.rgb(options.randomElement(using: &rng)!)
    }

    static func palette(kind: String, landuse: OSMWorld.AreaKind?, feel: Feel, tall: Bool) -> [UInt32] {
        if tall { return [0xA8B8C4, 0xB8C0C4, 0xC8C4BC, 0x98A8B8] }
        if ["industrial", "warehouse", "manufacture", "factory", "hangar"].contains(kind) || landuse == .industrial {
            return [0xA8ACB0, 0x9AA0A6, 0xB8B4A8, 0x8A9096, 0xA49C90]
        }
        if farmKinds.contains(kind) { return [0x8A6A50, 0x9A7A58, 0xA89880, 0x7E6A5A] }
        if ["commercial", "retail", "office", "supermarket", "apartments", "hotel", "hospital", "school"].contains(kind) || landuse == .commercial {
            switch feel {
            case .mediterranean: return [0xEDE4D2, 0xE6D6B8, 0xF0E8D8, 0xD8C4A4, 0xE8D8C0]
            default: return [0xC8C4BC, 0xB8B0A4, 0xD4CFC4, 0xB0A898, 0xC09A80, 0xA8664E]
            }
        }
        switch feel {
        case .temperate: return [0xA65A46, 0xB06A52, 0x9A5444, 0xC4A882, 0xEAE2D2, 0xD8CBB0, 0xB89070, 0xE6DCC8]
        case .mediterranean: return [0xF2EDE2, 0xE8DCC4, 0xF0E2C8, 0xE6CFA8, 0xD9B98C, 0xF4EFE6, 0xE8C8A0]
        case .alpine: return [0xF0ECE4, 0xE8E0D4, 0xD8C8B0, 0xC8A880, 0xEDE6DA]
        case .other: return [0xD8D4CC, 0xC8C4BC, 0xB8B4AC, 0xE0DCD4]
        }
    }

    // MARK: Stock blocks, for squares past the limit on models

    /// A stock building: a box 10 m wide (z), `length` long (x) and `height` to its eaves, flat-roofed or gabled, its
    /// walls in the world's windows; placed turned and sized for a building whose square couldn't have a model of its
    /// own (a map's models run out long before a city's squares do).
    struct Stock: Sendable {
        var name: String
        var length: Double
        var height: Double
        var gabled: Bool
    }

    static let stock: [Stock] = {
        var out: [Stock] = []
        for (a, length) in [(1, 10.0), (2, 16.0), (3, 25.0)] {
            for (h, height) in [(1, 3.5), (2, 7.0), (3, 12.0), (4, 22.0)] { out.append(Stock(name: "osm-block-\(a)-\(h)", length: length, height: height, gabled: false)) }
        }
        out.append(Stock(name: "osm-house-1", length: 13, height: 5.8, gabled: true))
        out.append(Stock(name: "osm-house-2", length: 20, height: 5.8, gabled: true))
        return out
    }()

    /// A stock building's model (its far version is itself: it's a box).
    static func stockModel(_ s: Stock, feel: Feel) -> Data {
        var obj = OBJText(header: ["A stock building for OpenStreetMap's buildings past the map's limit on models (Bikar Maps)."])
        let ring = Geo2.anticlockwise([P2(-s.length / 2, -5), P2(s.length / 2, -5), P2(s.length / 2, 5), P2(-s.length / 2, 5)])
        let box = Geo2.OrientedBox(centre: .zero, axis: P2(1, 0), half: P2(s.length / 2, 5))
        let wall = s.gabled ? (feel == .mediterranean ? 0xEDE4D2 : 0xC8907A) : (feel == .mediterranean ? 0xE8DCC4 : 0xD2CAC0)
        let roof = s.gabled ? (feel == .mediterranean ? 0xB4613F : 0x5A5E66) : 0x8A8884
        let shape = Shape(id: 0, ring: ring, centre: .zero, box: box, wall: s.height, rise: s.gabled ? 3.5 : 0, roof: s.gabled ? .gabled : .flat,
                          wallColour: OSMColour.rgb(UInt32(wall)), roofColour: OSMColour.rgb(UInt32(roof)),
                          roofMaterial: s.gabled ? (feel == .mediterranean ? "osm-roof-pantile" : "osm-roof-slate") : "osm-roof-flat",
                          glass: false, skirt: 2.5, distance: 0, area: s.length * 10, name: nil)
        draw(shape, index: 0, origin: .zero, far: false, into: &obj)
        return obj.data
    }

    /// The stock building that best stands in for a shape, turned (degrees clockwise) and sized.
    static func stockPiece(_ s: Shape) -> (name: String, yaw: Double, scale: Double) {
        let width = max(2 * s.box.half.y, 3), length = 2 * s.box.half.x
        let pitched = s.roof != .flat
        let candidates = stock.filter { $0.gabled == pitched }
        func cost(_ c: Stock) -> Double {
            let k = width / 10
            return abs(log(c.length * k / max(length, 1))) + abs(log(c.height * k / max(s.wall, 1))) * 1.3
        }
        let best = candidates.min { cost($0) < cost($1) } ?? stock[0]
        let yaw = atan2(s.box.axis.y, s.box.axis.x) * 180 / .pi
        return (best.name, (yaw * 10).rounded() / 10, min(max((width / 10 * 100).rounded() / 100, 0.2), 6))
    }

    // MARK: Drawing

    /// One building as a `stand-<n>` part of a model whose origin is `origin` (map metres), its floor `raise` over the
    /// ground at its middle: its walls (a house's in its own material with its windows, door and chimney; a bigger one's in
    /// the world's windows, a facade texture of 16 × 16 windows each about 2.2 by 3 m, a row starting at the floor), its
    /// roof, and a stone base reaching `skirt` below the floor. `far`: its walls and its roof alone; or, `plain` too, a
    /// block (its box, or its footprint simplified) with a flat top at half its roof's height.
    static func draw(_ s: Shape, index: Int, origin: P2, far: Bool, plain: Bool = false, into obj: inout OBJText) {
        let pivot = s.centre - origin
        obj.part("stand-\(index)", pivot: SIMD3(pivot.x, 0, pivot.y))
        func local(_ p: P2) -> P2 { p - s.centre }
        var ring = s.ring
        var roof = s.roof
        var top = s.raise + s.wall
        if far, plain || roof == .flat {
            if s.area / max(s.box.area, 1e-6) >= 0.7 || s.ring.count > 10 { ring = s.box.corners }
            else { ring = Geo2.anticlockwise(Geo2.simplifyRing(s.ring, tolerance: 1.5)) }
            if ring.count < 3 { ring = s.box.corners }
            top = s.raise + s.wall + s.rise * 0.45
            roof = .flat
        }
        let pts = ring.map(local)
        // From the floor up; where a facade's base would show a storey or more, whole lower storeys of it too.
        let foot = s.raise - s.skirt
        let below = s.front == .facade && !s.glass && s.shows > 2.8 ? (s.shows / 3).rounded(.down) * 3 : 0
        let y0 = far ? foot : s.raise - below
        if !far { drawBase(s, pts, from: foot, to: y0, into: &obj) }
        // Walls.
        var wp: [SIMD3<Double>] = [], wc: [SIMD3<Double>] = [], wu: [SIMD2<Double>] = [], wt: [Int] = []
        var u = 0.0
        let cellU = 35.2, cellV = 48.0
        let wallMat = s.wallMaterial
        /// A height on the facade: its rows counted from the floor.
        func row(_ y: Double) -> Double { (y - s.raise) / cellV }
        let gableTop: [Double]
        if roof == .gabled, pts.count == 4 {
            // The box's corners run anticlockwise from (−long, −short): edges 0 and 2 are the long sides.
            gableTop = [0, s.rise, 0, s.rise]
        } else { gableTop = [0, 0, 0, 0] }
        let lift = roof == .mono ? monoRise(s) : Array(repeating: 0, count: pts.count)
        for i in pts.indices {
            let a = pts[i], b = pts[(i + 1) % pts.count]
            let len = simd_distance(a, b)
            guard len > 0.05 else { continue }
            let k = wp.count, ta = top + lift[i], tb = top + lift[(i + 1) % pts.count]
            wp += [SIMD3(a.x, y0, a.y), SIMD3(b.x, y0, b.y), SIMD3(b.x, tb, b.y), SIMD3(a.x, ta, a.y)]
            wu += [SIMD2(u / cellU, row(y0)), SIMD2((u + len) / cellU, row(y0)), SIMD2((u + len) / cellU, row(tb)), SIMD2(u / cellU, row(ta))]
            wc += Array(repeating: s.wallColour, count: 4)
            wt += [k, k + 1, k + 2, k, k + 2, k + 3]
            // A gable end: the triangle over the short side, up to the ridge.
            if pts.count == 4, roof == .gabled, i < gableTop.count, gableTop[i] > 0 {
                let m = (a + b) / 2
                let g = wp.count
                wp += [SIMD3(a.x, top, a.y), SIMD3(b.x, top, b.y), SIMD3(m.x, top + s.rise, m.y)]
                wu += [SIMD2(u / cellU, row(top)), SIMD2((u + len) / cellU, row(top)), SIMD2((u + len / 2) / cellU, row(top + s.rise))]
                wc += Array(repeating: s.wallColour, count: 3)
                wt += [g, g + 1, g + 2]
            }
            u += len
        }
        obj.mesh(wallMat, positions: wp, colours: wc, uvs: wu, triangles: wt)
        if !far {
            drawOpenings(s, pts, floor: s.raise, into: &obj)
            drawLanding(s, pts, from: foot, to: s.raise, into: &obj)
            drawChimney(s, pts, top: top, into: &obj)
            if s.hut { return drawHutRoof(s, pts, top: top, into: &obj) }
        }

        // The roof.
        var rp: [SIMD3<Double>] = [], rt: [Int] = []
        switch roof {
        case .flat:
            rp = pts.map { SIMD3($0.x, top, $0.y) }
            rt = Geo2.triangulate(pts)
        case .mono:
            rp = pts.indices.map { SIMD3(pts[$0].x, top + lift[$0], pts[$0].y) }
            rt = [0, 1, 2, 0, 2, 3]
        case .winged:
            // A lid over the walls, for what its wings don't quite cover.
            rp = pts.map { SIMD3($0.x, top, $0.y) }
            rt = Geo2.triangulate(pts)
            drawWings(s, top: top, positions: &rp, triangles: &rt, into: &obj)
        case .gabled where pts.count == 4:
            // Corners 0..3; the ridge runs along the long sides' middles (edges 1 and 3 are the short ends).
            let m1 = (pts[1] + pts[2]) / 2, m3 = (pts[3] + pts[0]) / 2
            let r1 = SIMD3(m1.x, top + s.rise, m1.y), r3 = SIMD3(m3.x, top + s.rise, m3.y)
            let c = pts.map { SIMD3($0.x, top, $0.y) }
            rp = [c[0], c[1], r1, r3, c[2], c[3], r3, r1]
            rt = [0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7]
        case .hipped where pts.count == 4:
            let ctr = (pts[0] + pts[1] + pts[2] + pts[3]) / 4
            let along = simd_normalize(pts[1] - pts[0])
            let inset = max(simd_distance(pts[0], pts[1]) / 2 - simd_distance(pts[1], pts[2]) / 2, 0)
            let ra = ctr - along * inset, rb = ctr + along * inset
            let c = pts.map { SIMD3($0.x, top, $0.y) }
            let A = SIMD3(ra.x, top + s.rise, ra.y), B = SIMD3(rb.x, top + s.rise, rb.y)
            rp = [c[0], c[1], B, A, c[1], c[2], B, c[2], c[3], A, B, c[3], c[0], A]
            rt = [0, 1, 2, 0, 2, 3, 4, 5, 6, 7, 8, 9, 7, 9, 10, 11, 12, 13]
        default:
            // Pyramidal (or a pitched roof that lost its box): every side up to a point over the middle.
            let apex = SIMD3(0, top + s.rise, 0)
            for i in pts.indices {
                let a = pts[i], b = pts[(i + 1) % pts.count]
                let k = rp.count
                rp += [SIMD3(a.x, top, a.y), SIMD3(b.x, top, b.y), apex]
                rt += [k, k + 1, k + 2]
            }
        }
        obj.mesh(s.roofMaterial, positions: rp, colours: Array(repeating: s.roofColour, count: rp.count),
                 uvs: [], triangles: rt)
    }
}
