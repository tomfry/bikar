import Foundation
#if canImport(simd)
import simd
#endif

/// The kinds of country a road can run through. Each has its own terrain, colours and roadside.
/// Blend weights, one lane per biome (SIMD16 leaves room to grow).
public typealias BiomeMix = SIMD16<Float>

public enum Biome: Int, Codable, CaseIterable, Sendable {
    case coast, village, forest, desert, alpine, snow, city, grid, mars
    public static let count = 9

    /// The English name: kept in saved progress (the countries you've ridden, for the Globetrotter badge), so never
    /// translated.
    public var name: String {
        switch self {
        case .coast: "Coast"
        case .village: "Countryside"
        case .forest: "Forest"
        case .desert: "Desert"
        case .alpine: "Alps"
        case .snow: "Snowfields"
        case .city: "City"
        case .grid: "Neon Grid"
        case .mars: "Mars"
        }
    }

    /// Its name on screen, in the rider's language.
    public var title: String {
        switch self {
        case .coast: tr("Coast", comment: "A kind of country the road runs through: by the sea. Short.")
        case .village: tr("Countryside", comment: "A kind of country the road runs through: farms and villages. Short.")
        case .forest: tr("Forest", comment: "A kind of country the road runs through. Short.")
        case .desert: tr("Desert", comment: "A kind of country the road runs through. Short.")
        case .alpine: tr("Alps", comment: "A kind of country the road runs through: high mountains. Short.")
        case .snow: tr("Snowfields", comment: "A kind of country the road runs through: snow-covered land. Short.")
        case .city: tr("City", comment: "A kind of country the road runs through. Short.")
        case .grid: tr("Neon Grid", comment: "A kind of country the road runs through: a glowing synthwave grid world. Short.")
        case .mars: tr("Mars", comment: "A kind of country the road runs through: the planet Mars. Short.")
        }
    }

    /// Whether the terrain can dip below the water line here (sea, lakes).
    public var hasWater: Bool { [.coast, .village, .forest, .alpine].contains(self) }
    /// Thin, dusty atmosphere: its own sky, no rain (dust storms instead), no crowds.
    public var isMars: Bool { self == .mars }
}

public enum TimeOfDay: String, Codable, CaseIterable, Identifiable, Sendable {
    case sunrise, day, sunset, night
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .sunrise: tr("Sunrise", comment: "Time of day in the world. Short.")
        case .day: tr("Day", comment: "Time of day in the world. Short.")
        case .sunset: tr("Sunset", comment: "Time of day in the world. Short.")
        case .night: tr("Night", comment: "Time of day in the world. Short.")
        }
    }
}

public enum Weather: String, Codable, CaseIterable, Identifiable, Sendable {
    case clear, rain
    public var id: String { rawValue }
    public var title: String {
        self == .clear ? tr("Clear", comment: "Weather in the world: no rain. Short.") : tr("Rain", comment: "Weather in the world. Short.")
    }
    /// On Mars, "rain" is a dust storm.
    public func title(mars: Bool) -> String {
        mars && self == .rain ? tr("Dust storm", comment: "Weather on Mars (instead of rain). Short.") : title
    }
}

/// What the rider picks on the setup screen.
public enum WorldChoice: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto, tour, coast, village, forest, desert, alpine, snow, city, grid, mars
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .auto: tr("Auto", comment: "The country to ride in: chosen for you. Short.")
        case .tour: tr("Grand Tour", comment: "The country to ride in: a long ride through every kind of country. Short.")
        default: biome?.title ?? rawValue
        }
    }

    public var symbol: String {
        switch self {
        case .auto: "sparkles"
        case .tour: "map.fill"
        case .coast: "beach.umbrella.fill"
        case .village: "house.lodge.fill"
        case .forest: "tree.fill"
        case .desert: "sun.dust.fill"
        case .alpine: "mountain.2.fill"
        case .snow: "snowflake"
        case .city: "building.2.fill"
        case .grid: "squareshape.split.3x3"
        case .mars: "circle.hexagonpath.fill"
        }
    }

    public var biome: Biome? {
        switch self {
        case .coast: .coast
        case .village: .village
        case .forest: .forest
        case .desert: .desert
        case .alpine: .alpine
        case .snow: .snow
        case .city: .city
        case .grid: .grid
        case .mars: .mars
        case .auto, .tour: nil
        }
    }
}

public enum TimeChoice: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto, sunrise, day, sunset, night
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    public var symbol: String {
        switch self {
        case .auto: "sparkles"
        case .sunrise: "sunrise.fill"
        case .day: "sun.max.fill"
        case .sunset: "sunset.fill"
        case .night: "moon.stars.fill"
        }
    }
    public var time: TimeOfDay? { TimeOfDay(rawValue: rawValue) }
}

public enum WeatherChoice: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto, clear, rain
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    public var symbol: String {
        switch self {
        case .auto: "sparkles"
        case .clear: "sun.min.fill"
        case .rain: "cloud.rain.fill"
        }
    }
    public var weather: Weather? { Weather(rawValue: rawValue) }
}

public struct SceneryChoice: Codable, Hashable, Sendable {
    public var world: WorldChoice = .auto
    public var time: TimeChoice = .auto
    public var weather: WeatherChoice = .auto
}

public struct BiomeZone: Codable, Hashable, Sendable {
    public var start: Double
    public var biome: Biome
}

/// The resolved scenery for one course: which biomes the road passes through, when, and in what weather.
public struct WorldPlan: Hashable, Sendable {
    public var zones: [BiomeZone]
    public var branchBiome: [Int: Biome]
    public var time: TimeOfDay
    public var weather: Weather
    public var isLoop: Bool
    public var seed: UInt64

    public static let blend = 700.0

    /// Point-to-point courses: you ride up a mountain or against the clock, not round in a circle.
    public static func isLoop(_ type: CourseType) -> Bool { ![.mountain, .timeTrial].contains(type) }

    public static func make(course: Course, choice: SceneryChoice) -> WorldPlan {
        var rng = SeededRNG(seed: course.request.seed &* 2_654_435_761 &+ 0x5EED)
        let type = course.request.type
        let design = course.request.design
        var biomes: [Biome]
        switch choice.world {
        case .auto: biomes = autoBiomes(type, course.totalLength, &rng)
        case .tour: biomes = tour(course.totalLength, &rng)
        default: biomes = [choice.world.biome ?? .village]
        }
        // A map that insists on its country gets it.
        if let lock = design.lockedTo.first, !biomes.allSatisfy({ design.allows($0) }) {
            biomes = [choice.world.biome.flatMap { design.allows($0) ? $0 : nil } ?? lock]
        }
        var zones: [BiomeZone] = []
        var branch: [Int: Biome] = [:]
        if design.followRegions {
            // The country is where the road goes (`world.followRegions`): zones are read off the map's regions, lap after lap.
            let lap = MapLap.of(design).length
            let laps = max(Int((course.totalLength / lap).rounded()), 1)
            let field = RegionField(regions: design.regions, lo: design.dataLo, size: design.dataSize)
            let lapZones = field.zones(of: design, lapLength: lap)
            for k in 0..<laps {
                for (i, z) in lapZones.enumerated() {
                    let start = Double(k) * lap + z.u * lap
                    if k == 0 && i == 0 { zones.append(BiomeZone(start: 0, biome: z.biome)) } else if zones.last?.biome != z.biome {
                        zones.append(BiomeZone(start: start, biome: z.biome))
                    }
                }
            }
            biomes = Array(Set(zones.map(\.biome))).sorted { $0.rawValue < $1.rawValue }
            for f in course.forks {
                let split = design.splits.first { abs($0.u0 - f.u0) < 1e-9 && abs($0.u1 - f.u1) < 1e-9 }
                branch[f.id] = split.flatMap(field.branchBiome) ?? Self.dominant(zones, at: f.start + f.mainLength / 2)
            }
        } else {
            // Zones split the road evenly, starting a little into the roll-out so the start has one look.
            let n = biomes.count
            for (i, b) in biomes.enumerated() {
                zones.append(BiomeZone(start: i == 0 ? 0 : course.totalLength * Double(i) / Double(n), biome: b))
            }
            for f in course.forks {
                let here = Self.dominant(zones, at: f.start + f.mainLength / 2)
                var b = here
                if f.altTitle == "HILLS" {
                    b = [.coast, .city, .village].contains(here) ? .forest : here
                } else {
                    b = [.alpine, .snow, .forest].contains(here) ? .village : here
                }
                if choice.world.biome != nil || !design.allows(b) { b = here }
                branch[f.id] = b
            }
        }

        let time: TimeOfDay
        // A map can keep to some times of day (its theme's `time`, or a route's own: one, or a list), and the weather.
        let times = design.allowedTimes
        if times.count == 1 {
            time = times[0]
        } else if let t = choice.time.time, times.isEmpty || times.contains(t) {
            time = t
        } else {
            // Auto, or a time the map doesn't allow: Auto's odds for the country, among the times the map allows.
            let r = Double.random(in: 0..<1, using: &rng)
            var odds: [(TimeOfDay, Double)]
            if type == .crit || biomes == [.city] {
                odds = [(.night, 0.55), (.sunset, 0.25), (.day, 0.2)]
            } else if biomes == [.grid] {
                odds = [(.night, 1)]   // the grid is light on darkness: always night unless you choose otherwise
            } else if biomes == [.mars] {
                odds = [(.sunset, 0.45), (.day, 0.35), (.night, 0.2)]
            } else {
                odds = [(.sunrise, 0.2), (.day, 0.3), (.sunset, 0.3), (.night, 0.2)]
            }
            if !times.isEmpty {
                odds = odds.filter { times.contains($0.0) }
                if odds.isEmpty { odds = times.map { ($0, 1) } }
            }
            var x = r * odds.reduce(0) { $0 + $1.1 }
            time = odds.first { x -= $0.1; return x < 0 }?.0 ?? odds[odds.count - 1].0
        }
        let weather: Weather
        let weathers = design.allowedWeather
        if weathers.count == 1 {
            weather = weathers[0]
        } else if let w = choice.weather.weather, weathers.isEmpty || weathers.contains(w) {
            weather = w
        } else {
            let wet = (biomes.contains(.desert) || biomes.contains(.mars)) && biomes.count == 1 ? 0.06 : 0.16
            weather = Double.random(in: 0..<1, using: &rng) < wet ? .rain : .clear
        }
        return WorldPlan(zones: zones, branchBiome: branch, time: time, weather: weather,
                         isLoop: design.isLoop, seed: course.request.seed)
    }

    private static func autoBiomes(_ type: CourseType, _ length: Double, _ rng: inout SeededRNG) -> [Biome] {
        func one(_ options: [Biome]) -> [Biome] { [options[Int.random(in: 0..<options.count, using: &rng)]] }
        switch type {
        case .flat: return one([.coast, .village, .desert, .city, .coast])
        case .rolling: return one([.village, .coast, .forest])
        case .hilly: return one([.forest, .village, .alpine])
        case .mountain: return length > 14000 ? [.forest, .alpine, .snow] : [.forest, .alpine]
        case .intervals: return one([.grid, .city, .desert, .grid, .mars])
        case .timeTrial: return one([.desert, .coast, .mars])
        case .crit: return [.city]
        case .hillRepeats: return one([.alpine, .forest, .snow])
        case .granFondo: return tour(length, &rng)
        case .recovery: return one([.village, .coast])
        }
    }

    private static func tour(_ length: Double, _ rng: inout SeededRNG) -> [Biome] {
        let routes: [[Biome]] = [
            [.coast, .village, .forest, .alpine, .snow],
            [.desert, .city, .coast, .village],
            [.city, .village, .forest, .alpine],
            [.coast, .desert, .alpine, .snow],
            [.village, .forest, .snow, .city],
        ]
        let r = routes[Int.random(in: 0..<routes.count, using: &rng)]
        let fit = max(2, min(r.count, Int(length / 4500)))
        return Array(r.prefix(fit))
    }

    public static func dominant(_ zones: [BiomeZone], at d: Double) -> Biome {
        zones.last { $0.start <= d }?.biome ?? zones.first?.biome ?? .village
    }

    public func dominant(at d: Double) -> Biome { Self.dominant(zones, at: d) }

    /// Biome weights at a main-road distance, blending across zone boundaries.
    public func weights(at d: Double) -> BiomeMix {
        var w = BiomeMix(repeating: 0)
        for (i, z) in zones.enumerated() {
            let end = i + 1 < zones.count ? zones[i + 1].start : .infinity
            let a = i == 0 ? 1.0 : smooth01((d - (z.start - Self.blend / 2)) / Self.blend)
            let b = end.isInfinite ? 1.0 : 1 - smooth01((d - (end - Self.blend / 2)) / Self.blend)
            w[z.biome.rawValue] += Float(a * b)
        }
        let sum = w.sum()
        if sum > 0 { return w / sum }
        var one = BiomeMix(repeating: 0)
        one[(zones.first?.biome ?? .village).rawValue] = 1
        return one
    }

    public var biomes: [Biome] { Array(Set(zones.map(\.biome) + branchBiome.values)).sorted { $0.rawValue < $1.rawValue } }
    public var hasWater: Bool { biomes.contains { $0.hasWater } }
    public var isMars: Bool { biomes == [.mars] }
    public var weatherTitle: String { weather.title(mars: isMars) }

    public var summary: String {
        let names = zones.map(\.biome.title)
        var unique: [String] = []
        for n in names where unique.last != n { unique.append(n) }
        return unique.joined(separator: " → ")
    }
}

@inlinable @inline(__always) public func smooth01(_ x: Double) -> Double {
    let t = min(max(x, 0), 1)
    return t * t * (3 - 2 * t)
}

/// Sky, light and fog for a time of day and weather. Colours are linear.
public struct Atmosphere: Sendable {
    public var zenith: SIMD3<Float>
    public var horizon: SIMD3<Float>
    public var ground: SIMD3<Float>
    public var glow: SIMD3<Float>
    public var sunDir: SIMD3<Float>
    public var sunColor: SIMD3<Float>
    public var disc: SIMD3<Float>
    public var discRadius: Float
    /// 0 plain sun, 1 striped synthwave sun, 2 moon.
    public var discStyle: Float
    public var ambSky: SIMD3<Float>
    public var ambGround: SIMD3<Float>
    public var fogDensity: Float
    public var fogFalloff: Float
    public var fogMax: Float
    public var stars: Float
    public var clouds: Float
    public var cloudLit: SIMD3<Float>
    public var cloudDark: SIMD3<Float>
    public var aurora: Float
    public var night: Float
    public var lampColor: SIMD3<Float>
    public var wet: Float
    public var rain: Float
    public var water: SIMD3<Float>
    public var bloomThreshold: Float
    public var bloomIntensity: Float
    public var headlight: Float
    public var lightning: Bool
    /// How the sky's colour part of the way up differs from halfway between the horizon's and the zenith's (theme.json's
    /// `times`, `band`): a deep blue by day, a rose over a sunset. Nothing: an even blend from one to the other.
    public var bow: SIMD3<Float> = .zero
    /// A second moon (Phobos), when there is one: colour and angular radius; radius 0 = none.
    public var disc2: SIMD3<Float> = .zero
    public var disc2Radius: Float = 0
    /// How far this is Mars's sky, 0 to 1: the sea under it, a plain of dust, shows no sun.
    public var mars: Float = 0
    public var disc2Dir: SIMD3<Float> = SIMD3(0, 1, 0)
    /// Blowing dust instead of rain.
    public var dust: Float = 0
    /// How much of the terrain's baked sun shadows to show: 1 when the light is where they were baked for.
    public var shadowBake: Float = 1
    /// How much the water gives light of its own (a map's theme.json `water.glow`: lava). 0 in the built-in worlds.
    public var waterGlow: Float = 0
    /// How fast the water's surface moves (a map's theme.json `water.flow`): 1 is the built-in worlds' water.
    public var waterFlow: Float = 1
    /// Metres of clear air before the fog begins (a map's theme.json `fog.near`). 0 in the built-in worlds.
    public var fogNear: Float = 0
    /// The fog's own colour, when a map's theme.json gives one apart from the sky's horizon; nil: the fog is the
    /// horizon's colour, as in the built-in worlds.
    public var fogColor: SIMD3<Float>? = nil
    /// The colour the country takes part of the way off, before it fades into the fog's (theme.json's `times`,
    /// `distance`): blue by day, so ridge stands behind ridge. Nil: `air` works it out.
    public var distance: SIMD3<Float>? = nil
    /// Whether the sun's (or the moon's) disc is drawn the size it's given here (theme.json's `times`, `sun.size`).
    public var discSized = false

    /// The colour of the air between here and the far country: `distance`, or, where that's not given, the fog's own
    /// colour, or halfway up the sky's.
    public var air: SIMD3<Float> { distance ?? fogColor ?? simd_max((horizon + zenith) / 2 + bow, .zero) }

    public static func lin(_ hex: UInt32, _ scale: Float = 1) -> SIMD3<Float> {
        func f(_ v: UInt32) -> Float {
            let x = Float(v & 0xFF) / 255
            return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        return SIMD3(f(hex >> 16), f(hex >> 8), f(hex)) * scale
    }

    public static func direction(azimuth: Float, elevation: Float) -> SIMD3<Float> {
        simd_normalize(SIMD3(cos(elevation) * sin(azimuth), sin(elevation), -cos(elevation) * cos(azimuth)))
    }

    /// Where the light falls from: the sun's own direction, but a low sun lights the world as if a few degrees higher than
    /// it's drawn (over 4 at sunset, none from 20 up). A rider's shadow is then some five lengths long and lies on the road,
    /// where at the drawn sun's height it would be ten, with the body's in the verge; and the road takes more of the
    /// sun.
    public var lightDir: SIMD3<Float> {
        let e = asin(min(max(sunDir.y, -1), 1)), k = min(max((e - 0.1) / 0.25, 0), 1)
        let level = simd_length(SIMD2(sunDir.x, sunDir.z))
        guard k < 1, level > 1e-4 else { return sunDir }
        let up = e + 0.08 * (1 - k * k * (3 - 2 * k)), out = cos(up) / level
        return SIMD3(sunDir.x * out, sin(up), sunDir.z * out)
    }

    /// `azimuth` is the compass angle (0 = -Z) the rider faces at the start, so the sun greets them.
    public static func make(_ time: TimeOfDay, _ weather: Weather, azimuth: Float, snowy: Bool, mars: Bool = false) -> Atmosphere {
        if mars { return makeMars(time, weather, azimuth: azimuth) }
        var a: Atmosphere
        switch time {
        case .sunset:
            a = Atmosphere(zenith: lin(0x170A3A), horizon: lin(0xFF6E5A), ground: lin(0x2A0F35), glow: lin(0xFFB04A),
                           sunDir: direction(azimuth: azimuth, elevation: 0.1), sunColor: lin(0xFF9A66, 1.55),
                           disc: lin(0xFFD77A, 3.2), discRadius: 0.095, discStyle: 1,
                           ambSky: lin(0x7A48B0, 0.55), ambGround: lin(0x4A2238, 0.42),
                           fogDensity: 0.00042, fogFalloff: 0.0035, fogMax: 0.97, stars: 0.35, clouds: 0.35,
                           cloudLit: lin(0xFF8FA0), cloudDark: lin(0x4A2050), aurora: 0, night: 0.55,
                           lampColor: lin(0xFFB46A, 1.6), wet: 0, rain: 0, water: lin(0x0E2A5A),
                           bloomThreshold: 0.92, bloomIntensity: 0.85, headlight: 0.25, lightning: false)
        case .sunrise:
            a = Atmosphere(zenith: lin(0x3E63B8), horizon: lin(0xFFC4A6), ground: lin(0x6A6E92), glow: lin(0xFFE2B8),
                           sunDir: direction(azimuth: azimuth + 0.25, elevation: 0.11), sunColor: lin(0xFFD2B4, 1.4),
                           disc: lin(0xFFF0CC, 3.4), discRadius: 0.08, discStyle: 1,
                           ambSky: lin(0x9AB4F0, 0.6), ambGround: lin(0x8A7480, 0.38),
                           // A ground mist: thick in the lowest country (the valley floors, over the lakes) and gone 40 m up, so a
                           // climb rides out of it; it burns off as the day moves on to `day`'s thin haze.
                           fogDensity: 0.0052, fogFalloff: 0.03, fogMax: 0.9, stars: 0.05, clouds: 0.4,
                           cloudLit: lin(0xFFD6C8), cloudDark: lin(0x8A86B8), aurora: 0, night: 0.25,
                           lampColor: lin(0xFFD7A0, 1.2), wet: 0, rain: 0, water: lin(0x2A5C8C),
                           bloomThreshold: 0.95, bloomIntensity: 0.6, headlight: 0.2, lightning: false)
        case .day:
            a = Atmosphere(zenith: lin(0x2C78E0), horizon: lin(0xCFE8FF), ground: lin(0x8A9AB0), glow: lin(0xFFF6E0),
                           sunDir: direction(azimuth: azimuth + 0.9, elevation: 0.85), sunColor: lin(0xFFF2DC, 1.58),
                           disc: lin(0xFFFFF4, 6), discRadius: 0.05, discStyle: 0,
                           // What sunlit ground throws back lights the shade: an upright wall out of the sun has about a
                           // quarter of what one in it has, and its own colour, not the sky's blue.
                           ambSky: lin(0xB4CCF4, 0.7), ambGround: lin(0xA79A80, 0.62),
                           fogDensity: 0.00052, fogFalloff: 0.0024, fogMax: 0.92, stars: 0, clouds: 0.55,
                           cloudLit: lin(0xFFFFFF), cloudDark: lin(0xB4C2DA), aurora: 0, night: 0,
                           lampColor: lin(0xFFFFFF), wet: 0, rain: 0, water: lin(0x0E6C9A),
                           bloomThreshold: 1.05, bloomIntensity: 0.45, headlight: 0, lightning: false)
        case .night:
            a = Atmosphere(zenith: lin(0x02030E), horizon: lin(0x16224E), ground: lin(0x05060F), glow: lin(0x7C92FF),
                           sunDir: direction(azimuth: azimuth - 0.45, elevation: 0.42), sunColor: lin(0x92A8FF, 0.55),
                           disc: lin(0xEEF2FF, 2.6), discRadius: 0.055, discStyle: 2,
                           ambSky: lin(0x30448A, 0.42), ambGround: lin(0x0C0C1E, 0.25),
                           fogDensity: 0.00045, fogFalloff: 0.0035, fogMax: 0.97, stars: 1, clouds: 0.2,
                           cloudLit: lin(0x5A6AA8), cloudDark: lin(0x0A0E22), aurora: snowy ? 1 : 0, night: 1,
                           lampColor: lin(0xFFB061, 2.0), wet: 0, rain: 0, water: lin(0x060A1E),
                           bloomThreshold: 0.8, bloomIntensity: 1.0, headlight: 1.4, lightning: false)
        }
        if weather == .rain { a.addRain() }
        return a
    }

    /// Puts weather on a clear sky: rain, or on Mars a dust storm.
    public mutating func addWeather(_ weather: Weather, mars: Bool) {
        guard weather == .rain else { return }
        if mars { addDustStorm() } else { addRain() }
    }

    /// Rain: grey skies (darker at night), wet roads, lamps on, and lightning from sunset on.
    public mutating func addRain() {
        let a = Self.lin(0x5E6678), b = Self.lin(0x0C1020)
        let grey = simd_mix(a, b, SIMD3(repeating: min(max((night - 0.55) / 0.45, 0), 1)))
        zenith = simd_mix(zenith, grey * 0.8, SIMD3(repeating: 0.75))
        horizon = simd_mix(horizon, grey * 1.25, SIMD3(repeating: 0.65))
        bow *= 0.3
        glow *= 0.35
        disc *= 0.12
        sunColor *= 0.42
        ambSky = simd_mix(ambSky, grey * 1.2, SIMD3(repeating: 0.5))
        // With the sun behind the cloud, the ground by day has little to throw back.
        ambGround *= 1 - 0.55 * max(1 - night * 4, 0)
        fogDensity *= 2.6
        fogNear *= 0.25
        if let d = distance { distance = simd_mix(d, grey * 1.1, SIMD3(repeating: 0.7)) }
        fogFalloff *= 0.6
        clouds = 1
        cloudLit = simd_mix(cloudLit, grey * 1.4, SIMD3(repeating: 0.7))
        cloudDark = grey * 0.55
        stars = 0
        aurora = 0
        wet = 1
        rain = 1
        lightning = night >= 0.5
        night = max(night, 0.6)
        headlight = max(headlight, 0.8)
        bloomThreshold = min(bloomThreshold, 0.9)
    }

    /// Mars: a butterscotch day sky, sunsets that glow blue around a small white sun, pitch-black
    /// starry nights with two little moons, and dust storms instead of rain.
    public static func makeMars(_ time: TimeOfDay, _ weather: Weather, azimuth: Float) -> Atmosphere {
        // (Its dust hangs in the air: far ridges and buildings fade into it more than Earth's distances do.)
        var a: Atmosphere
        switch time {
        case .day:
            // (The shade violet under the warm sky: in the sky's own orange the ground has no shape.)
            a = Atmosphere(zenith: lin(0x94706C), horizon: lin(0xE8BE9A), ground: lin(0x8A4A2C), glow: lin(0xFFE6C8),
                           sunDir: direction(azimuth: azimuth + 0.8, elevation: 0.8), sunColor: lin(0xFFF0DC, 1.45),
                           disc: lin(0xFFFFFF, 6), discRadius: 0.028, discStyle: 0,
                           ambSky: lin(0x9A84D0, 0.56), ambGround: lin(0x7A4448, 0.3),
                           fogDensity: 0.00055, fogFalloff: 0.003, fogMax: 0.93, stars: 0.12, clouds: 0.12,
                           cloudLit: lin(0xF2D6B8), cloudDark: lin(0xB08060), aurora: 0, night: 0,
                           lampColor: lin(0xFFC070), wet: 0, rain: 0, water: lin(0x4A2A1A),
                           bloomThreshold: 1.05, bloomIntensity: 0.45, headlight: 0, lightning: false)
        case .sunrise, .sunset:
            a = Atmosphere(zenith: lin(0x2A2232), horizon: lin(0xB08A72), ground: lin(0x4A2A1C), glow: lin(0x6A8ED8, 1.3),
                           sunDir: direction(azimuth: azimuth + (time == .sunrise ? 0.2 : 0), elevation: 0.08), sunColor: lin(0xE8D8C8, 1.1),
                           disc: lin(0xFFFFFF, 4), discRadius: 0.03, discStyle: 0,
                           ambSky: lin(0x7A6A80, 0.5), ambGround: lin(0x4A2A20, 0.35),
                           fogDensity: 0.0008, fogFalloff: 0.004, fogMax: 0.95, stars: 0.5, clouds: 0.1,
                           cloudLit: lin(0xC8B8C8), cloudDark: lin(0x4A3A48), aurora: 0, night: 0.5,
                           lampColor: lin(0xFFB070, 1.6), wet: 0, rain: 0, water: lin(0x2A1A20),
                           bloomThreshold: 0.92, bloomIntensity: 0.8, headlight: 0.5, lightning: false)
        case .night:
            a = Atmosphere(zenith: lin(0x010104), horizon: lin(0x100A10), ground: lin(0x060304), glow: lin(0x5A5A7A),
                           sunDir: direction(azimuth: azimuth - 0.4, elevation: 0.5), sunColor: lin(0xA0A8C0, 0.4),
                           disc: lin(0xC8C0B8, 2.2), discRadius: 0.012, discStyle: 2,
                           ambSky: lin(0x30304A, 0.35), ambGround: lin(0x0C0608, 0.25),
                           fogDensity: 0.0004, fogFalloff: 0.003, fogMax: 0.96, stars: 1.6, clouds: 0,
                           cloudLit: lin(0x303040), cloudDark: lin(0x080810), aurora: 0, night: 1,
                           lampColor: lin(0xFFB070, 2.2), wet: 0, rain: 0, water: lin(0x060406),
                           bloomThreshold: 0.8, bloomIntensity: 1.0, headlight: 1.5, lightning: false)
            a.disc2 = lin(0xD8D0C8, 2.4)
            a.disc2Radius = 0.02
            a.disc2Dir = direction(azimuth: azimuth + 1.1, elevation: 0.62)
        }
        a.mars = 1
        if weather == .rain { a.addDustStorm() }
        return a
    }

    /// Dust storm: everything goes orange and the view closes in.
    public mutating func addDustStorm() {
        let dust = Self.lin(0xC27A42)
        zenith = simd_mix(zenith, dust * 0.7, SIMD3(repeating: 0.85))
        horizon = simd_mix(horizon, dust * 1.1, SIMD3(repeating: 0.85))
        ground = dust * 0.5
        bow *= 0.15
        glow *= 0.3
        disc *= 0.25
        sunColor = simd_mix(sunColor, dust * 1.6, SIMD3(repeating: 0.5)) * 0.8
        ambSky = simd_mix(ambSky, dust * 1.2, SIMD3(repeating: 0.7))
        fogDensity *= 4.5
        fogNear = 0
        if let d = distance { distance = simd_mix(d, dust, SIMD3(repeating: 0.85)) }
        fogFalloff *= 0.5
        fogMax = 0.99
        stars = 0
        clouds = 0.6
        cloudLit = dust * 1.3
        cloudDark = dust * 0.6
        self.dust = 1
        night = max(night, 0.5)
        headlight = max(headlight, 0.7)
        disc2Radius = 0
    }
}
