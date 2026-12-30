import Foundation
#if canImport(simd)
import simd
#endif

/// theme.json's `times`: what each time of day's sky and light change of Bikar's own preset for it (`Atmosphere.make`),
/// by time of day. Base/theme.json gives Bikar's real country its dawns and dusks this way; a map's theme may give its
/// own, laid over those field by field. What `sky`, `sun`, `ambient` and `fog` say of every time alike goes over both.
extension MapTheme {
    /// How the sun is drawn: `plain`, a round sun; `retro`, the big striped one of the arcade worlds.
    public enum Disc: String, CaseIterable, Hashable, Sendable { case plain, retro }

    public struct TimePreset: Hashable, Sendable {
        public var zenith: UInt32?
        public var horizon: UInt32?
        /// The sky's colour between them, some 10 to 30 degrees up; halfway between the two without it.
        public var band: UInt32?
        /// The sky's glow round the sun.
        public var glow: UInt32?
        /// The sunlight's (the moonlight's, at night) colour and how many times over it's laid, 0–4.
        public var sunColor: UInt32?
        public var sunStrength: Double?
        /// Degrees across the sun's (or the moon's) disc, 0.2–20: the real ones are half a degree.
        public var sunSize: Double?
        /// (Not at night, whose disc is the moon.)
        public var disc: Disc?
        /// The light from the sky, on what faces up, and off the ground, on what faces down: colours and strengths, 0–4.
        /// An upright wall in the shade has half of each.
        public var skyLight: UInt32?
        public var skyStrength: Double?
        public var groundLight: UInt32?
        public var groundStrength: Double?
        /// The clouds' lit and shaded sides.
        public var cloudLit: UInt32?
        /// How much of the sky they cover, 0–1.
        public var cloudCover: Double?
        public var cloudDark: UInt32?
        /// How thick the air is near the ground, 0–0.02 a metre.
        public var haze: Double?
        /// The colour far country takes on its way into the horizon's, and how many metres of air are clear before it
        /// begins, 0–2,000.
        public var distance: UInt32?
        public var clear: Double?
        /// The sea's and the lakes' own colour.
        public var water: UInt32?

        public init() {}

        /// Puts it on `a`, the preset for `time` under a clear sky.
        public func apply(to a: inout Atmosphere, time: TimeOfDay) {
            let lin = { (c: UInt32) in Atmosphere.lin(c) }
            func light(_ was: SIMD3<Float>, _ color: UInt32?, _ strength: Double?) -> SIMD3<Float> {
                (color.map(lin) ?? was) * Float(strength ?? 1)
            }
            if let zenith { a.zenith = lin(zenith) }
            if let horizon { a.horizon = lin(horizon) }
            if let band { a.bow = lin(band) - (a.horizon + a.zenith) / 2 } else if zenith != nil || horizon != nil { a.bow = .zero }
            if let glow { a.glow = lin(glow) }
            a.sunColor = light(a.sunColor, sunColor, sunStrength)
            if let sunSize { a.discRadius = Float(sunSize / 2 * .pi / 180); a.discSized = true }
            if let disc, time != .night { a.discStyle = disc == .retro ? 1 : 0 }
            a.ambSky = light(a.ambSky, skyLight, skyStrength)
            a.ambGround = light(a.ambGround, groundLight, groundStrength)
            if let cloudCover { a.clouds = Float(cloudCover) }
            if let cloudLit { a.cloudLit = lin(cloudLit) }
            if let cloudDark { a.cloudDark = lin(cloudDark) }
            if let haze { a.fogDensity = Float(haze) }
            // A horizon of a map's own is its distance's colour too, unless it gives one.
            if let distance { a.distance = lin(distance) } else if horizon != nil { a.distance = nil }
            if let clear { a.fogNear = Float(clear) }
            if let water { a.water = lin(water) }
        }
    }

    /// `times`: any of sunrise, day, sunset and night.
    static func readSkies(_ o: inout JSONFields, into t: inout MapTheme, issues: inout [MapIssue]) throws {
        var inner: [MapIssue] = []
        var deeper: [MapIssue] = []
        try o.object("times", &issues) { times in
            for time in TimeOfDay.allCases {
                try times.object(time.rawValue, &inner) { f in
                    var p = TimePreset()
                    p.zenith = try f.colour("zenith")
                    p.horizon = try f.colour("horizon")
                    p.band = try f.colour("band")
                    p.glow = try f.colour("glow")
                    try f.object("sun", &deeper) { s in
                        p.sunColor = try s.colour("color")
                        p.sunStrength = try s.ranged("strength", 0, 4)
                        p.sunSize = try s.ranged("size", 0.2, 20)
                        p.disc = try readDisc(&s)
                    }
                    try f.object("ambient", &deeper) { s in
                        p.skyLight = try s.colour("sky")
                        p.skyStrength = try s.ranged("skyStrength", 0, 4)
                        p.groundLight = try s.colour("ground")
                        p.groundStrength = try s.ranged("groundStrength", 0, 4)
                    }
                    try f.object("clouds", &deeper) { s in
                        p.cloudLit = try s.colour("lit")
                        p.cloudCover = try s.ranged("cover", 0, 1)
                        p.cloudDark = try s.colour("dark")
                    }
                    p.haze = try f.ranged("haze", 0, 0.02)
                    p.distance = try f.colour("distance")
                    p.clear = try f.ranged("clear", 0, 2000)
                    p.water = try f.colour("water")
                    t.times.presets[time] = p
                }
            }
        }
        issues += inner + deeper
    }

    /// A sun's `disc`: plain or retro.
    static func readDisc(_ f: inout JSONFields) throws -> Disc? {
        guard let s = try f.optString("disc") else { return nil }
        guard let d = Disc(rawValue: s) else { throw MapDecodeError(path: f.at("disc"), message: "“\(s)” isn't plain or retro") }
        return d
    }
}

/// Which skies a world has: Bikar's real ones (Base/theme.json's `times` over the presets, and haze below the horizon),
/// or the arcade's (the presets as they are, with the striped sun), and the map's own `times` over either.
public struct SkyLook: Sendable {
    /// Laid over the presets in turn.
    let layers: [MapTheme.Times]
    /// Real country's: Bikar's own times of day over the presets.
    public let real: Bool
    /// What shows below the horizon, past the last of the land and the sea, is haze: everywhere but the arcade, Mars too.
    let hazy: Bool

    init(layers: [MapTheme.Times], real: Bool, hazy: Bool? = nil) {
        self.layers = layers
        self.real = real
        self.hazy = hazy ?? real
    }

    /// The presets as they are.
    public static let arcade = SkyLook(layers: [], real: false)

    /// A world's: the arcade's where its theme says so (`sun.disc`), or says nothing and is pixel art or all grid
    /// country; Mars has skies of its own; anywhere else is real.
    public init(biomes: [Biome], mars: Bool, theme: MapTheme?, base: MapTheme.Times? = SkyLook.base) {
        let own = theme.map { [$0.times] } ?? []
        let retro = theme?.sun.disc.map { $0 == .retro } ?? (theme?.pixelArt == true || (!biomes.isEmpty && biomes.allSatisfy { $0 == .grid }))
        let real = !mars && !retro
        self.init(layers: (real ? base.map { [$0] } ?? [] : []) + own, real: real, hazy: !retro)
    }

    /// Base/theme.json's `times`, read once; nil where the app hasn't got it.
    public static let base: MapTheme.Times? = {
        guard let res = Bundle.main.resourceURL, let data = try? Data(contentsOf: BaseFolder.book("theme.json", in: res)) else { return nil }
        let names = Set((try? FileManager.default.contentsOfDirectory(atPath: res.appendingPathComponent(BaseFolder.textures).path)) ?? [])
        return MapTheme.read(data, textures: names, path: "Base/theme.json").0?.times
    }()

    /// The sky for a time of day and weather in this world, before the theme's own look goes on it (`MapTheme.apply`, and
    /// after that `below`).
    public func sky(_ time: TimeOfDay, _ weather: Weather, azimuth: Float, snowy: Bool, mars: Bool) -> Atmosphere {
        var a = Atmosphere.make(time, .clear, azimuth: azimuth, snowy: snowy, mars: mars)
        // The stars come out as the night does: none while the sun is up, but over the arcade's dusk.
        if hazy, time != .night { a.stars = 0 }
        for l in layers { l.presets[time]?.apply(to: &a, time: time) }
        a.addWeather(weather, mars: mars)
        return a
    }

    /// Below the horizon, past the last of the land and the sea, there's nothing but haze: the horizon's own colour, which
    /// they've faded into, a touch darker, as the sky brightens it there. (A fog colour of a map's own already does this.)
    public func below(_ a: inout Atmosphere) {
        guard hazy, a.fogColor == nil else { return }
        a.ground = a.horizon * 0.94
    }
}
