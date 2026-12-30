import Foundation
import simd
import BikarCore

/// Where a ride is in the day: minutes into the 75-minute cycle, and whether everyone shares it.
public struct DayClock: Sendable, Equatable {
    public init(minute: Double, shared: Bool) {
        self.minute = minute
        self.shared = shared
    }

    public var minute: Double
    /// From wall-clock time, so every rider on a map sees the same sky.
    public var shared: Bool
}

/// The day as you ride: a 75-minute cycle of 60 minutes' daylight and 15 minutes of night. Minute 0 is sunrise,
/// minute 60 sunset. Sunrise and sunset are the hero looks, so they last:
///
/// - 0–12: sunrise. The sunrise palette holds for four minutes, then eases into a warm golden morning.
/// - 12–42: full day, the sun high at minute 27.
/// - 42–60: golden hour, long low warm light from 41, then the full sunset palette from about 50, lingering
///   while the sun sinks.
/// - 60.5–64: dusk, the sunset colours blending into night. 64–71.5: night, by moonlight.
/// - 71.5–75: dawn, the night blending back into the sunrise colours before the sun comes up.
///
/// The colours are the four `Atmosphere` presets blended by the clock, so it still looks like Bikar. The sun
/// and moon cross the sky on arcs that rise on one side and set on the other, the sun lingering near the
/// horizon. The world is lit by whichever is up; the handover happens with both below the horizon and the
/// sky's glow briefly faded, so nothing jumps.
public struct DayCycle: Sendable {
    static let length = 75.0
    static let daylight = 60.0
    /// The moon is up (and lights the world) between these minutes, while the sun is down.
    static let moonrise = 62.5
    static let moonset = 73.0
    static let moonHeight: Float = 0.5
    /// Shifts the shared clock so that 18:10 UTC on 8 Nov 2026 is a sunrise. A day is 19.2 cycles, so a given
    /// clock time moves on 15 minutes through the cycle each day and comes round again every five days:
    /// no evening is always dark.
    static let sharedOffset = 2100.0

    /// The sun's height (radians) against minutes since sunrise: low and slow through sunrise and the golden
    /// hour, high at minute 27, sinking out of sight a minute or so after sunset.
    static let sunHeight = Curve([(-7.5, -0.45), (-3, -0.17), (-1.5, -0.075), (0, 0), (3, 0.055), (7, 0.12), (12, 0.3),
                                  (19, 0.78), (27, 1.05), (35, 0.78), (42, 0.38), (48, 0.2), (53, 0.11), (57, 0.055),
                                  (60, 0), (61.5, -0.075), (63, -0.17), (67.5, -0.45)])
    /// How far round the sky the sun has come (in half-turns from where it rose): slow while it's low.
    static let sunTurn = Curve([(-7.5, -0.07), (0, 0), (12, 0.1), (27, 0.5), (42, 0.9), (60, 1), (67.5, 1.07)])

    /// Clear-sky presets: sunrise, day, sunset, night.
    let presets: [Atmosphere]
    let weather: Weather
    let mars: Bool
    /// The compass direction the sun and moon rise from (they set opposite).
    let rise: Float
    /// The sun direction the terrain's shadows were baked for.
    let bakedSun: SIMD3<Float>
    /// The world's skies: real country's, or the arcade's.
    let look: SkyLook

    public init(time: TimeOfDay, weather: Weather, azimuth: Float, snowy: Bool, mars: Bool, shared: Bool, bakedSun: SIMD3<Float>,
         theme: MapTheme? = nil, look: SkyLook = .arcade) {
        let times: [TimeOfDay] = [.sunrise, .day, .sunset, .night]
        // A map's theme.json colours every time of day alike (its sky, light, fog and water).
        presets = times.map { t in
            var a = look.sky(t, .clear, azimuth: azimuth, snowy: snowy, mars: mars)
            theme?.apply(to: &a)
            return a
        }
        self.weather = weather
        self.mars = mars
        self.bakedSun = bakedSun
        self.look = look
        if shared {
            // Riding with others: the sun sets straight up the road from the start line.
            rise = azimuth - .pi
        } else {
            // Solo: line the arcs up so the start looks like the preset you chose (its sun or moon where it was).
            let p = presets[times.firstIndex(of: time) ?? 1].sunDir
            rise = atan2(p.x, -p.z) - Self.arcAzimuth(Self.startMinute(time))
        }
    }

    /// Where a solo ride starts in the cycle for each choice.
    public static func startMinute(_ time: TimeOfDay) -> Double {
        switch time {
        case .sunrise: 74   // dawn: the sunrise colours coming out of the night, the sun a minute from rising
        case .day: 18       // mid-morning
        case .sunset: 53    // the sunset palette, the sun low; seven minutes before it touches the horizon
        case .night: 65     // early night, dusk just over
        }
    }

    public static func wrap(_ m: Double) -> Double {
        let r = m.truncatingRemainder(dividingBy: length)
        return r < 0 ? r + length : r
    }

    /// The shared clock for riding with others.
    public static func sharedMinute(unixTime: Double) -> Double { wrap((unixTime + sharedOffset) / 60) }

    static func moonUp(_ m: Double) -> Bool { m >= moonrise && m < moonset }

    /// Minutes since sunrise, from 7.5 minutes before it to 7.5 after sunset.
    private static func sunMinute(_ m: Double) -> Double { m < 67.5 ? m : m - length }
    /// How far through its arc the moon is (0 rising, 1 setting).
    private static func moonArc(_ m: Double) -> Double { ((m < 30 ? m + length : m) - moonrise) / (moonset - moonrise) }

    static func sunElevation(_ m: Double) -> Float { Float(sunHeight(sunMinute(m))) }

    static func moonElevation(_ m: Double, lag: Double = 0, height: Float = moonHeight) -> Float {
        let u = moonArc(m) - lag
        return u > -0.5 && u < 1.5 ? height * Float(sin(.pi * u)) : -1
    }

    /// The azimuth of the light (sun, or moon while it's up) relative to `rise`.
    private static func arcAzimuth(_ m: Double) -> Float {
        Float(.pi * (moonUp(m) ? moonArc(m) : sunTurn(sunMinute(m))))
    }

    /// How much of each preset (sunrise, day, sunset, night) the sky is at minute `m`.
    static func weights(_ m: Double) -> SIMD4<Float> {
        if m < 27 {
            let k = Float(smooth01((m - 4) / 9))
            return SIMD4(1 - k, k, 0, 0)
        }
        if m < 60.5 {
            let k = Float(smooth01((m - 41) / 11))
            return SIMD4(0, 1 - k, k, 0)
        }
        if m < 68 {
            let k = Float(smooth01((m - 60.5) / 3.5))
            return SIMD4(0, 0, 1 - k, k)
        }
        let k = Float(smooth01((m - 71.5) / 3.5))
        return SIMD4(k, 0, 0, 1 - k)
    }

    /// The sky's glow (and the light-and-shade of the clouds) dips for a minute or so around the sun/moon
    /// handover, so neither jumps across the sky.
    static func glowLevel(_ m: Double) -> Float {
        Float(smooth01(min(abs(m - moonrise), abs(m - moonset)) / 0.75))
    }

    /// Between day and sunrise or sunset, the warm colours (horizon, glow, sunlight, lit clouds) lead and the
    /// blue overhead lags: a golden hour is a blue sky over a warm horizon, not an even lilac wash.
    static func warmCool(_ w: SIMD4<Float>) -> (warm: SIMD4<Float>, cool: SIMD4<Float>) {
        let x = w.x + w.z
        guard w.w == 0, x > 1e-4, x < 1 - 1e-4 else { return (w, w) }
        func shifted(_ to: Float) -> SIMD4<Float> { SIMD4(w.x / x * to, 1 - to, w.z / x * to, 0) }
        return (shifted(pow(x, 0.7)), shifted(pow(x, 1.5)))
    }

    /// How strongly the sky shader draws the glow round a light at this height (as in `WorldShaders.sky`):
    /// full when it's low, a third when it's high.
    static func glowShade(_ y: Float) -> Float {
        let t = min(max((y - 0.15) / 0.55, 0), 1)
        return 0.35 + 0.65 * (1 - t * t * (3 - 2 * t))
    }

    /// The sky, light and fog at `minute` into the cycle, in this world's weather.
    public func atmosphere(at minute: Double) -> Atmosphere {
        let m = Self.wrap(minute)
        let w = Self.weights(m)
        var a = Atmosphere.blend(presets, w)
        let (warm, cool) = Self.warmCool(w)
        func mix(_ f: (Atmosphere) -> SIMD3<Float>, _ k: SIMD4<Float>) -> SIMD3<Float> {
            f(presets[0]) * k[0] + f(presets[1]) * k[1] + f(presets[2]) * k[2] + f(presets[3]) * k[3]
        }
        a.horizon = mix(\.horizon, warm)
        a.bow = mix(\.bow, warm)
        a.cloudLit = mix(\.cloudLit, warm)
        a.zenith = mix(\.zenith, cool)
        a.ambSky = mix(\.ambSky, cool)
        let night = presets[3]
        // How strongly the sun or moon lights the world: nothing at the horizon, where they hand over.
        let fade: Float
        if Self.moonUp(m) {
            let e = Self.moonElevation(m)
            fade = Float(smooth01(Double(e) / 0.15))
            a.sunDir = Atmosphere.direction(azimuth: rise + Self.arcAzimuth(m), elevation: e)
            a.sunColor = night.sunColor * fade
            a.disc = night.disc
            a.discRadius = night.discRadius
            a.discStyle = night.discStyle
        } else {
            let e = Self.sunElevation(m)
            fade = Float(smooth01((Double(e) + 0.03) / 0.12))
            a.sunDir = Atmosphere.direction(azimuth: rise + Self.arcAzimuth(m), elevation: e)
            // The sun's own colour and disc come from the daylight presets alone.
            let d = SIMD3(warm[0], warm[1], warm[2])
            let n = d / max(d.sum(), 1e-4)
            let p0 = presets[0], p1 = presets[1], p2 = presets[2]
            a.sunColor = (p0.sunColor * n.x + p1.sunColor * n.y + p2.sunColor * n.z) * fade
            a.disc = p0.disc * n.x + p1.disc * n.y + p2.disc * n.z
            a.discRadius = p0.discRadius * n.x + p1.discRadius * n.y + p2.discRadius * n.z
            a.discStyle = p0.discStyle * n.x + p1.discStyle * n.y + p2.discStyle * n.z
        }
        // Each preset's glow was drawn for its own sun height; keep the glow you see as their blend, so a low sun
        // with the day's bright glow doesn't wash the sky out white.
        var glow = SIMD3<Float>(repeating: 0)
        for i in 0..<4 { glow += presets[i].glow * (warm[i] * Self.glowShade(presets[i].sunDir.y)) }
        a.glow = glow / Self.glowShade(a.sunDir.y)
        let g = Self.glowLevel(m)
        a.glow *= g
        let flat = (a.cloudLit + a.cloudDark) / 2
        a.cloudLit = simd_mix(flat, a.cloudLit, SIMD3(repeating: g))
        a.cloudDark = simd_mix(flat, a.cloudDark, SIMD3(repeating: g))
        // Phobos follows the moon up a little later, higher and further round.
        if night.disc2Radius > 0 {
            let e2 = Self.moonElevation(m, lag: 0.12, height: Self.moonHeight * 1.25)
            a.disc2 = night.disc2
            a.disc2Radius = e2 > -0.04 ? night.disc2Radius : 0
            a.disc2Dir = Atmosphere.direction(azimuth: rise + Float(.pi * (Self.moonArc(m) - 0.12)) + 1.5, elevation: e2)
        }
        // Baked terrain shadows only hold while the light is close to where they were baked for.
        a.shadowBake = Float(smooth01(Double((simd_dot(a.sunDir, bakedSun) - 0.85) / 0.14)))
        a.addWeather(weather, mars: mars)
        // A dust storm tints the light orange; that tint goes too when the light does.
        if a.dust > 0 { a.sunColor *= fade }
        look.below(&a)
        return a
    }
}

extension DayCycle {
    public init(world: WorldModel, shared: Bool) {
        let dir = world.route.main.direction(0)
        let plan = world.plan
        self.init(time: plan.time, weather: plan.weather, azimuth: atan2(dir.x, -dir.y),
                  snowy: plan.biomes.contains(.snow) || plan.biomes.contains(.alpine), mars: plan.isMars,
                  shared: shared, bakedSun: world.atmosphere.sunDir, theme: world.design.theme,
                  look: SkyLook(biomes: plan.biomes, mars: plan.isMars, theme: world.design.theme))
    }
}

extension Atmosphere {
    /// A weighted mix of four atmospheres (weights summing to 1). The sun, disc and weather are left for
    /// the caller; `discStyle` and `lightning` come from the heaviest.
    static func blend(_ p: [Atmosphere], _ w: SIMD4<Float>) -> Atmosphere {
        func v(_ f: (Atmosphere) -> SIMD3<Float>) -> SIMD3<Float> { f(p[0]) * w[0] + f(p[1]) * w[1] + f(p[2]) * w[2] + f(p[3]) * w[3] }
        func s(_ f: (Atmosphere) -> Float) -> Float { f(p[0]) * w[0] + f(p[1]) * w[1] + f(p[2]) * w[2] + f(p[3]) * w[3] }
        var heaviest = 0
        for i in 1..<4 where w[i] > w[heaviest] { heaviest = i }
        var a = p[heaviest]
        a.zenith = v(\.zenith)
        a.bow = v(\.bow)
        a.horizon = v(\.horizon)
        a.ground = v(\.ground)
        a.glow = v(\.glow)
        a.sunColor = v(\.sunColor)
        a.disc = v(\.disc)
        a.discRadius = s(\.discRadius)
        a.ambSky = v(\.ambSky)
        a.ambGround = v(\.ambGround)
        a.fogDensity = s(\.fogDensity)
        a.fogFalloff = s(\.fogFalloff)
        a.fogMax = s(\.fogMax)
        a.fogNear = s(\.fogNear)
        a.distance = v(\.air)
        a.stars = s(\.stars)
        a.clouds = s(\.clouds)
        a.cloudLit = v(\.cloudLit)
        a.cloudDark = v(\.cloudDark)
        a.aurora = s(\.aurora)
        a.night = s(\.night)
        a.lampColor = v(\.lampColor)
        a.water = v(\.water)
        a.bloomThreshold = s(\.bloomThreshold)
        a.bloomIntensity = s(\.bloomIntensity)
        a.headlight = s(\.headlight)
        return a
    }
}

/// A smooth curve through keys (monotone cubic, Fritsch–Carlson): it never overshoots between them, and it
/// carries on in a straight line past the ends.
struct Curve: Sendable {
    private let x: [Double]
    private let y: [Double]
    private let t: [Double]

    init(_ keys: [(Double, Double)]) {
        x = keys.map(\.0)
        y = keys.map(\.1)
        let n = keys.count
        var d = [Double](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) { d[i] = (y[i + 1] - y[i]) / (x[i + 1] - x[i]) }
        var t = [Double](repeating: 0, count: n)
        t[0] = d[0]
        t[n - 1] = d[n - 2]
        for i in 1..<(n - 1) { t[i] = d[i - 1] * d[i] > 0 ? (d[i - 1] + d[i]) / 2 : 0 }
        for i in 0..<(n - 1) {
            if d[i] == 0 { t[i] = 0; t[i + 1] = 0; continue }
            let a = t[i] / d[i], b = t[i + 1] / d[i]
            let r = a * a + b * b
            if r > 9 {
                let k = 3 / r.squareRoot()
                t[i] = k * a * d[i]
                t[i + 1] = k * b * d[i]
            }
        }
        self.t = t
    }

    func callAsFunction(_ v: Double) -> Double {
        let n = x.count
        if v <= x[0] { return y[0] + (v - x[0]) * t[0] }
        if v >= x[n - 1] { return y[n - 1] + (v - x[n - 1]) * t[n - 1] }
        var i = 0
        while v > x[i + 1] { i += 1 }
        let h = x[i + 1] - x[i], s = (v - x[i]) / h
        let s2 = s * s, s3 = s2 * s
        return (2 * s3 - 3 * s2 + 1) * y[i] + (s3 - 2 * s2 + s) * h * t[i] + (-2 * s3 + 3 * s2) * y[i + 1] + (s3 - s2) * h * t[i + 1]
    }
}
