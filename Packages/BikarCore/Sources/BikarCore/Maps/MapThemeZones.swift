import Foundation
#if canImport(simd)
import simd
#endif

/// Theme zones (AGENTS.md, "theme.json", "Zones"): stretches of a route with a look of their own, indoor stretches, and
/// the portals at their edges. What a zone gives replaces the look outside it: the sky, the light and the fog round the
/// rider being watched as they ride into it (blended over `blend` metres, centred on each edge), the ground beside its
/// road and the lakes nearest it by place, and its road's surface from its edge exactly.
extension MapTheme {
    public struct Zone: Hashable, Sendable {
        /// The route it's on (map.json's id).
        public var route: String
        /// Fractions of the lap, 0–1; `to` below `from` runs on through the start line.
        public var from: Double
        public var to: Double
        /// Metres over which the world blends into it and back out, centred on each edge.
        public var blend: Double = 40
        /// What it changes: the same fields as the top level's sky, sun, ambient, fog, ground, road, water and music.
        public var look = MapTheme()
        /// Inside: no sky, sun or weather, its own light, the night's lamps lit.
        public var indoors: Indoors?
        /// A portal at its start, its end or both.
        public var gate: Gate?

        public init(route: String, from: Double, to: Double) {
            self.route = route
            self.from = from
            self.to = to
        }

        /// It gives the ground or the water (they're drawn by place: the ground beside its road, the lakes nearest it).
        public var placesGround: Bool { look.ground != Surface() || look.water != Water() }
        /// It gives the road (drawn from its edges exactly).
        public var placesRoad: Bool { look.road != Surface() }

        /// The share of the lap it covers.
        public var span: Double {
            if from == 0 && to == 1 { return 1 }
            return to >= from ? to - from : to + 1 - from
        }

        /// How much of it a point `s` metres into a lap of `length` metres is in: 1 inside, 0 outside, easing (smoothly)
        /// over `blend` metres centred on each edge.
        public func weight(at s: Double, lap length: Double) -> Double {
            guard length > 0 else { return 0 }
            if span >= 1 { return 1 }
            let len = metres(length)
            var x = (s - from * length).truncatingRemainder(dividingBy: length)
            if x < 0 { x += length }
            // Past the start (x) or, nearer the start than the end of what's outside it, before it (negative).
            let d1 = x <= len + (length - len) / 2 ? x : x - length
            let d2 = len - d1
            return Self.ramp(d1, blend) * Self.ramp(d2, blend)
        }

        /// Whether `s` is in it, its edges exact (`from` in, `to` out).
        public func contains(_ s: Double, lap length: Double) -> Bool {
            guard length > 0 else { return false }
            if span >= 1 { return true }
            var x = (s - from * length).truncatingRemainder(dividingBy: length)
            if x < 0 { x += length }
            return x < metres(length)
        }

        /// Its length in metres on a lap of `length` (worked out from its ends in metres, so an edge is exactly where
        /// `to × length` is).
        func metres(_ length: Double) -> Double {
            let a = from * length, b = to * length
            return b >= a ? b - a : b + length - a
        }

        static func ramp(_ d: Double, _ blend: Double) -> Double {
            guard blend > 0 else { return d >= 0 ? 1 : 0 }
            let t = min(max(d / blend + 0.5, 0), 1)
            return t * t * (3 - 2 * t)
        }

        /// Its look over `a` (an atmosphere made for the time of day and weather, with the theme's own look on it):
        /// indoors first (no sky, sun or weather; its own light; the lamps lit), then what it gives. The water is left
        /// as it was (the water is drawn by place: `ThemeZones.atmosphere`).
        public func apply(to a: inout Atmosphere) {
            if let indoors { indoors.apply(to: &a, fog: look.fog) }
            look.apply(to: &a)
        }
    }

    /// An indoor stretch: no sky, sun, stars, rain or lightning; ambient light of its own; the night's lamps on (a
    /// model's `lamplight` lights the road round it, `light` pools and glows show as at night).
    public struct Indoors: Hashable, Sendable {
        /// The ambient light's colour, and its strength (0–2).
        public var light: UInt32 = 0xB4B8BC
        public var strength: Double = 1
        /// The lamps' colour (its `lamplight`s and the riders' lights): a warm white without one.
        public var lamps: UInt32?
        /// Metres from the road up to the ceiling, and across from wall to wall: the camera keeps inside them.
        public var ceiling: Double = 6
        public var width: Double = 14
        /// Metres either side of the road kept clear of Bikar's own scenery (the crowd, boards, trees, rocks).
        public var clear: Double = 30

        public init() {}

        /// The inside's light over `a`: its fog (the zone's `fog`: its colour, or the light's in the dark, and `far`,
        /// 160 m without one) stands in for the sky.
        func apply(to a: inout Atmosphere, fog: Fog) {
            let light = Atmosphere.lin(self.light) * Float(strength)
            // A room inside another indoor stretch (a hall off a corridor) keeps its fog unless it gives its own.
            let inside = a.night >= 0.999 && simd_reduce_max(a.sunColor) == 0 && a.stars == 0
            let dark = fog.color.map { Atmosphere.lin($0) } ?? (inside ? (a.fogColor ?? a.horizon) : light * 0.06)
            a.zenith = dark
            a.bow = .zero
            a.horizon = dark
            a.ground = dark
            a.fogColor = dark
            a.distance = dark
            a.glow = .zero
            a.sunColor = .zero
            a.disc = .zero
            a.discRadius = 0
            a.disc2Radius = 0
            a.stars = 0
            a.clouds = 0
            a.cloudLit = dark
            a.cloudDark = dark
            a.aurora = 0
            a.rain = 0
            a.wet = 0
            a.dust = 0
            a.lightning = false
            a.ambSky = light
            a.ambGround = light * 0.7
            a.night = 1
            a.lampColor = Atmosphere.lin(lamps ?? 0xFFE6C4) * 2
            a.headlight = max(min(a.headlight, 0.8), 0.5)
            a.shadowBake = 0
            if !inside || fog.far != nil || fog.near != nil {
                let far = Float(fog.far ?? 160), near = Float(fog.near ?? 0)
                a.fogNear = near
                a.fogDensity = 3 / max(far - near, 10)
            }
            a.fogFalloff = 0.0002
            a.fogMax = 0.985
            a.bloomThreshold = 0.85
            a.bloomIntensity = 0.9
        }
    }

    /// A portal across the road at a zone's edges: a ring of light with a shimmering sheet, and a flash as the watched
    /// rider goes through.
    public struct Gate: Hashable, Sendable {
        public enum At: String, Sendable, CaseIterable { case start, end, both }
        public enum Look: String, Sendable, CaseIterable { case haze, grid }
        public var at: At = .start
        public var color: UInt32 = 0xFF6A20
        public var accent: UInt32 = 0xFFC040
        public var look: Look = .haze
        /// The ring's radius, metres (its centre 0.27 of it above the road).
        public var radius: Double = 6
        /// How bright the flash is, 0–1.
        public var flash: Double = 0.7

        public init() {}
    }

    public static let maxZones = 32
    /// Per route: zones that give the ground or the water (drawn by place), and different roads the zones give (zones
    /// giving the same road share it).
    public static let maxPlacingZones = 2
    public static let maxRoadZones = 3
}

// MARK: - Reading

extension MapTheme {
    /// theme.json's `zones`, into `t`.
    static func readZones(_ o: inout JSONFields, into t: inout MapTheme, textures: Set<String>, routes: Set<String>?,
                          issues: inout [MapIssue]) throws {
        guard let v = o.value("zones") else { return }
        let list = try JSONValue.array(v, o.at("zones"))
        guard list.count <= maxZones else { throw MapDecodeError(path: "zones", message: "at most \(maxZones) zones; this has \(list.count)") }
        for (i, item) in list.enumerated() {
            var f = try JSONFields(item, "zones[\(i)]")
            let route = try f.string("route")
            if let routes, !routes.contains(route) {
                throw MapDecodeError(path: f.at("route"), message: "“\(route)” isn't one of the map's routes (\(routes.sorted().joined(separator: ", ")))")
            }
            let from = try f.number("from", default: 0), to = try f.number("to", default: 1)
            guard (0...1).contains(from), (0...1).contains(to) else { throw MapDecodeError(path: f.at("from"), message: "from and to are fractions of the lap, 0–1") }
            guard from != to else { throw MapDecodeError(path: f.at("to"), message: "a zone from \(from) to \(to) is empty (0 to 1 is the whole lap)") }
            var z = Zone(route: route, from: from, to: to)
            z.blend = try f.ranged("blend", 0, 2000) ?? z.blend
            try readLook(&f, into: &z.look, textures: textures, issues: &issues)
            try f.object("indoors", &issues) { g in
                var d = Indoors()
                d.light = try g.colour("light") ?? d.light
                d.strength = try g.ranged("strength", 0, 2) ?? d.strength
                d.lamps = try g.colour("lamps")
                d.ceiling = try g.ranged("ceiling", 2.5, 40) ?? d.ceiling
                d.width = try g.ranged("width", 4, 100) ?? d.width
                d.clear = try g.ranged("clear", 0, 200) ?? d.clear
                z.indoors = d
            }
            try f.object("gate", &issues) { g in
                var d = Gate()
                if let s = try g.optString("at") {
                    guard let at = Gate.At(rawValue: s) else { throw MapDecodeError(path: g.at("at"), message: "“\(s)” isn't start, end or both") }
                    d.at = at
                }
                if let s = try g.optString("look") {
                    guard let look = Gate.Look(rawValue: s) else { throw MapDecodeError(path: g.at("look"), message: "“\(s)” isn't haze or grid") }
                    d.look = look
                }
                d.color = try g.colour("color") ?? d.color
                d.accent = try g.colour("accent") ?? d.accent
                d.radius = try g.ranged("radius", 3, 12) ?? d.radius
                d.flash = try g.ranged("flash", 0, 1) ?? d.flash
                z.gate = d
            }
            if z.gate != nil, z.span >= 1 { throw MapDecodeError(path: f.at("gate"), message: "a zone round the whole lap has no edge to stand a gate at") }
            for k in f.unknownKeys() { issues.append(.warning("theme.json \(f.at(k))", "isn't a field this version of Bikar knows; it's ignored")) }
            t.zones.append(z)
        }
        // Per route: how many zones are drawn by place, and how many give the road.
        for route in Set(t.zones.map(\.route)).sorted() {
            let mine = t.zones.filter { $0.route == route }
            let placing = mine.filter(\.placesGround).count, roads = Set(mine.filter(\.placesRoad).map(\.look.road)).count
            if placing > maxPlacingZones {
                throw MapDecodeError(path: "zones", message: "\(placing) zones on \(route) give the ground or the water; at most \(maxPlacingZones) a route")
            }
            if roads > maxRoadZones {
                throw MapDecodeError(path: "zones", message: "the zones on \(route) give \(roads) different roads; at most \(maxRoadZones) a route (zones giving the same road share it)")
            }
        }
    }
}

// MARK: - Blending atmospheres

extension Atmosphere {
    /// `t` of the way from `a` to `b`, every field (the sun's direction turned between them; a fog colour of its own
    /// blended with the other's horizon where only one has one; the switches from whichever is nearer).
    public static func mix(_ a: Atmosphere, _ b: Atmosphere, _ t: Float) -> Atmosphere {
        if t <= 0 { return a }
        if t >= 1 { return b }
        func v(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> SIMD3<Float> { x + (y - x) * t }
        func s(_ x: Float, _ y: Float) -> Float { x + (y - x) * t }
        var r = t < 0.5 ? a : b
        r.zenith = v(a.zenith, b.zenith)
        r.bow = v(a.bow, b.bow)
        r.horizon = v(a.horizon, b.horizon)
        r.ground = v(a.ground, b.ground)
        r.glow = v(a.glow, b.glow)
        let d = v(a.sunDir, b.sunDir)
        r.sunDir = simd_length(d) > 1e-4 ? simd_normalize(d) : b.sunDir
        r.sunColor = v(a.sunColor, b.sunColor)
        r.disc = v(a.disc, b.disc)
        r.discRadius = s(a.discRadius, b.discRadius)
        r.discStyle = s(a.discStyle, b.discStyle)
        r.ambSky = v(a.ambSky, b.ambSky)
        r.ambGround = v(a.ambGround, b.ambGround)
        r.fogDensity = s(a.fogDensity, b.fogDensity)
        r.fogFalloff = s(a.fogFalloff, b.fogFalloff)
        r.fogMax = s(a.fogMax, b.fogMax)
        r.stars = s(a.stars, b.stars)
        r.clouds = s(a.clouds, b.clouds)
        r.cloudLit = v(a.cloudLit, b.cloudLit)
        r.cloudDark = v(a.cloudDark, b.cloudDark)
        r.aurora = s(a.aurora, b.aurora)
        r.night = s(a.night, b.night)
        r.lampColor = v(a.lampColor, b.lampColor)
        r.wet = s(a.wet, b.wet)
        r.rain = s(a.rain, b.rain)
        r.water = v(a.water, b.water)
        r.bloomThreshold = s(a.bloomThreshold, b.bloomThreshold)
        r.bloomIntensity = s(a.bloomIntensity, b.bloomIntensity)
        r.headlight = s(a.headlight, b.headlight)
        r.disc2 = v(a.disc2, b.disc2)
        r.disc2Radius = s(a.disc2Radius, b.disc2Radius)
        r.dust = s(a.dust, b.dust)
        r.mars = s(a.mars, b.mars)
        r.shadowBake = s(a.shadowBake, b.shadowBake)
        r.waterGlow = s(a.waterGlow, b.waterGlow)
        r.waterFlow = s(a.waterFlow, b.waterFlow)
        r.fogNear = s(a.fogNear, b.fogNear)
        r.distance = v(a.air, b.air)
        if a.fogColor != nil || b.fogColor != nil { r.fogColor = v(a.fogColor ?? a.horizon, b.fogColor ?? b.horizon) }
        return r
    }
}

// MARK: - One route's zones, as a ride uses them

/// One route's zones over a lap of the drawn road (`length` metres, the start line at 0): how much of each a point is
/// in, the sky and light there, whether it's inside, the road's surface and the ground's by place, and the gates.
/// Everything is a function of the place on the lap, so it's the same on every phone.
public struct ThemeZones: Sendable {
    /// This route's zones, in the file's order (a later one wins where two overlap).
    public let zones: [MapTheme.Zone]
    public let length: Double
    /// The theme's own sky picture, if it has one.
    public let skyPicture: String?
    /// The zones drawn by place (they give the ground or the water), in order: slot 1 is the first.
    public let placing: [Int]
    /// The different roads the zones give (zones giving the same one share it), in order: road slot 1 is the first.
    public let roads: [MapTheme.Surface]
    /// Each zone's road slot (0: it gives none).
    public let roadSlots: [Int]

    /// nil when the theme has no zones on `route`.
    public init?(theme: MapTheme?, route: String, length: Double) {
        guard let theme, length > 0 else { return nil }
        let mine = theme.zones.filter { $0.route == route }
        guard !mine.isEmpty else { return nil }
        zones = mine
        self.length = length
        skyPicture = theme.sky.texture
        placing = mine.indices.filter { mine[$0].placesGround }.prefix(MapTheme.maxPlacingZones).map { $0 }
        var roads: [MapTheme.Surface] = []
        roadSlots = mine.map { z in
            guard z.placesRoad else { return 0 }
            if let k = roads.firstIndex(of: z.look.road) { return k + 1 }
            guard roads.count < MapTheme.maxRoadZones else { return 0 }
            roads.append(z.look.road)
            return roads.count
        }
        self.roads = roads
    }

    /// Wraps `s` into the lap.
    public func wrap(_ s: Double) -> Double {
        let x = s.truncatingRemainder(dividingBy: length)
        return x < 0 ? x + length : x
    }

    /// How much a point `s` metres round the lap is in each zone.
    public func weights(at s: Double) -> [Double] { zones.map { $0.weight(at: wrap(s), lap: length) } }

    /// The look at a point (its `weights`) over the look outside every zone (`base`): each zone's look laid over what
    /// the ones before it made, by its weight. The water is the base's (it's drawn by place, `placedWeights`).
    public func atmosphere(_ base: Atmosphere, _ w: [Double]) -> Atmosphere {
        var a = base
        for (k, z) in zones.enumerated() where k < w.count && w[k] > 0.0005 {
            var b = a
            z.apply(to: &b)
            a = Atmosphere.mix(a, b, Float(w[k]))
        }
        a.water = base.water
        a.waterGlow = base.waterGlow
        a.waterFlow = base.waterFlow
        return a
    }

    /// How far inside a point is (0 out, 1 in), and the ceiling's height and the width between the walls there: each
    /// indoor zone's laid over those before it by its weight, so a hall that opens off a corridor has the hall's.
    public func indoors(_ w: [Double]) -> (weight: Double, ceiling: Double, width: Double) {
        var weight = 0.0, ceiling = 6.0, width = 14.0
        for (k, z) in zones.enumerated() where k < w.count {
            if let d = z.indoors {
                guard w[k] > 0 else { continue }
                weight = weight + (1 - weight) * w[k]
                // (All of it, where there was no indoors before it.)
                let share = w[k] / weight
                ceiling += (d.ceiling - ceiling) * share
                width += (d.width - width) * share
            } else {
                weight *= 1 - w[k]
            }
        }
        return (weight, ceiling, width)
    }

    /// The music's mood at a point: the last zone (that gives one) it's more than half in, or nil for the theme's own.
    public func music(_ w: [Double]) -> MapTheme.Music? {
        var m: MapTheme.Music?
        for (k, z) in zones.enumerated() where k < w.count && w[k] > 0.5 { if let mood = z.look.music { m = mood } }
        return m
    }

    /// The sky pictures at a point and how much of each shows (by texture file name; "" is none: the sky's own
    /// colours). A zone with a picture lays it over what's before it by its weight; an indoor zone hides them all.
    public func skyPictures(_ w: [Double]) -> [String: Double] {
        var out: [String: Double] = [skyPicture ?? "": 1]
        for (k, z) in zones.enumerated() where k < w.count && w[k] > 0.0005 {
            let name: String? = z.indoors != nil ? "" : z.look.sky.texture
            guard let name else { continue }
            for key in out.keys { out[key]! *= 1 - w[k] }
            out[name, default: 0] += w[k]
        }
        return out.filter { $0.value > 0.0005 }
    }

    /// Every sky picture the route can show (the theme's and its zones').
    public var allSkyPictures: [String] {
        var out: [String] = skyPicture.map { [$0] } ?? []
        for z in zones { if let t = z.look.sky.texture, !out.contains(t) { out.append(t) } }
        return out
    }

    /// The ground and water by place at a point of the road: how much each zone drawn by place (`placing`, in order)
    /// shows there, the zones laid over each other in the file's order. The rest is the theme's own.
    public func placedWeights(at s: Double) -> [Float] {
        var out = [Float](repeating: 0, count: placing.count)
        guard !placing.isEmpty else { return out }
        let x = wrap(s)
        for (k, z) in zones.enumerated() where z.placesGround {
            let w = Float(z.weight(at: x, lap: length))
            guard w > 0 else { continue }
            for i in out.indices { out[i] *= 1 - w }
            if let slot = placing.firstIndex(of: k) { out[slot] += w }
        }
        return out
    }

    /// The road's slot at a point: 0 the theme's own, or the slot (1 + its place in `roads`) of the last zone giving a
    /// road that the point is in (its edges exact).
    public func roadSlot(at s: Double) -> Int {
        let x = wrap(s)
        var slot = 0
        for (k, z) in zones.enumerated() where roadSlots[k] > 0 && z.contains(x, lap: length) { slot = roadSlots[k] }
        return slot
    }

    /// Where along the lap the road changes (the edges of the zones that give one), metres.
    public var roadEdges: [Double] {
        zones.indices.filter { roadSlots[$0] > 0 }.flatMap { [zones[$0].from * length, zones[$0].to * length] }
    }

    /// Where the gates stand: metres round the lap, the zone, and whether riding through goes into it (its start) or
    /// out of it (its end).
    public var gates: [(s: Double, zone: Int, into: Bool)] {
        var out: [(s: Double, zone: Int, into: Bool)] = []
        for (k, z) in zones.enumerated() {
            guard let g = z.gate else { continue }
            if g.at != .end { out.append((wrap(z.from * length), k, true)) }
            if g.at != .start { out.append((wrap(z.to * length), k, false)) }
        }
        return out.sorted { $0.s < $1.s }
    }

    /// Metres either side of the road that a point's indoor zones keep clear of Bikar's own scenery (0 outside).
    public func clear(at s: Double) -> Double {
        let x = wrap(s)
        var r = 0.0
        for z in zones { if let d = z.indoors, z.weight(at: x, lap: length) > 0.02 { r = max(r, d.clear) } }
        return r
    }
}
