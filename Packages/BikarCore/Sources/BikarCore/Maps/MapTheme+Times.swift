import Foundation

/// The sky, light and fog Bikar draws when a map says nothing of them: each time of day's preset (`times`: sunrise,
/// day, sunset, night), what rain does to it (`rain`), the other worlds' own skies (`worlds`: Mars's day, dusk and
/// night, its dust storm and second moon), and the camera's post-processing (`post`: the picture's
/// finish by time of day, `grade`, and the `vignette`). Base/theme.json fills them in place of `Atmosphere.make`'s numbers. `times` is read and drawn
/// (MapTheme+Skies.swift), and so is `post`; the rest are empty blocks for now: nothing draws from them yet, and
/// every other field in them is a warning, as any field this version doesn't know is.
extension MapTheme {
    public struct Times: Hashable, Sendable {
        /// What each time of day changes of its preset (MapTheme+Skies.swift).
        public var presets: [TimeOfDay: TimePreset] = [:]
        public init() {}
    }

    public struct Rain: Hashable, Sendable {
        public init() {}
    }

    /// (Not `Worlds`: that's the multiplayer worlds' name.)
    public struct WorldPresets: Hashable, Sendable {
        public init() {}
    }

    public struct Post: Hashable, Sendable {
        /// The camera's colour grade through the day (`post.grade`); nil, the engine's one grade all day.
        public var grade: Grade?
        /// How much darker the picture's corners are on the higher levels (`post.vignette`, 0–1); nil, the engine's own.
        public var vignette: Double?
        public init() {}
    }

    /// The colour grade of each time of day, blended as the day goes from one to the next, and rain's, blended over it by
    /// how wet it is. A time left out keeps the engine's own grade.
    public struct Grade: Hashable, Sendable {
        public struct Look: Hashable, Sendable {
            /// How strong the colours are (0.5–1.5; 1 as drawn), and how much the darks and lights are drawn apart about a
            /// middling grey (0–0.5: the slope it adds there, in stops).
            public var saturation = 1.115
            public var contrast = 0.085
            /// Towards amber (above 0) or blue (below), −1 to 1.
            public var warmth = 0.0
            /// How much stronger dull colours are drawn (0–3), over `saturation`: strong ones and greys hardly, skin half as much.
            public var vibrance = 0.0
            /// How much of the darkest darks' light is kept (0–1): less is deeper. (What `contrast` leaves of them, at most.)
            public var blacks = 1.0
            /// How bright the whole picture is (0.5–2; 1 as lit), and how strong the glow round bright things (0–3; 1 the sky's own).
            public var exposure = 1.0
            public var bloom = 1.0
            public init() {}

            /// A look that changes nothing.
            public static let none: Look = {
                var l = Look()
                l.saturation = 1
                l.contrast = 0
                return l
            }()

            private static var numbers: [WritableKeyPath<Look, Double>] {
                [\.saturation, \.contrast, \.warmth, \.vibrance, \.blacks, \.exposure, \.bloom]
            }

            /// This look, `t` (0–1) of the way to another.
            public func towards(_ other: Look, _ t: Double) -> Look {
                var out = self
                for n in Self.numbers { out[keyPath: n] += (other[keyPath: n] - out[keyPath: n]) * t }
                return out
            }
        }
        public var sunrise = Look()
        public var day = Look()
        public var sunset = Look()
        public var night = Look()
        public var rain: Look?
        /// The grid country's, whatever the time.
        public var grid: Look?
        /// Where the brightest start to ease into white rather than be cut off (0.3–1, linear), and how much of their hue they
        /// keep as they do (0, each channel by itself, to 1).
        public var shoulder = 0.75
        public var hue = 0.5
        /// How much of the saturation and contrast Basic draws, which has no camera effects (0, none, to 1).
        public var basic = 0.0
        public init() {}
    }

    /// `times`, `rain`, `worlds` and `post`, the top level's only.
    static func readTimes(_ o: inout JSONFields, into t: inout MapTheme, issues: inout [MapIssue]) throws {
        try readSkies(&o, into: &t, issues: &issues)
        try o.object("rain", &issues) { _ in t.rain = Rain() }
        try o.object("worlds", &issues) { _ in t.worlds = WorldPresets() }
        // The grade's own issues, and its looks', kept apart while each is being gathered.
        var inner: [MapIssue] = [], looks: [MapIssue] = []
        try o.object("post", &issues) { p in
            t.post = Post()
            try p.object("grade", &inner) { g in
                var grade = Grade()
                let times: [(String, WritableKeyPath<Grade, Grade.Look>)] = [("sunrise", \.sunrise), ("day", \.day), ("sunset", \.sunset), ("night", \.night)]
                for (key, path) in times {
                    if let look = try readGrade(&g, key, &looks) { grade[keyPath: path] = look }
                }
                grade.rain = try readGrade(&g, "rain", &looks)
                grade.grid = try readGrade(&g, "grid", &looks)
                grade.shoulder = try g.ranged("shoulder", 0.3, 1) ?? grade.shoulder
                grade.hue = try g.ranged("hue", 0, 1) ?? grade.hue
                grade.basic = try g.ranged("basic", 0, 1) ?? 0
                t.post.grade = grade
            }
            t.post.vignette = try p.ranged("vignette", 0, 1)
        }
        issues += inner + looks
    }

    private static func readGrade(_ g: inout JSONFields, _ key: String, _ issues: inout [MapIssue]) throws -> Grade.Look? {
        var out: Grade.Look?
        var inner: [MapIssue] = []
        try g.object(key, &inner) { f in
            var l = Grade.Look()
            l.saturation = try f.ranged("saturation", 0.5, 1.5) ?? l.saturation
            l.contrast = try f.ranged("contrast", 0, 0.5) ?? l.contrast
            l.warmth = try f.ranged("warmth", -1, 1) ?? 0
            l.vibrance = try f.ranged("vibrance", 0, 3) ?? l.vibrance
            l.blacks = try f.ranged("blacks", 0, 1) ?? l.blacks
            l.exposure = try f.ranged("exposure", 0.5, 2) ?? l.exposure
            l.bloom = try f.ranged("bloom", 0, 3) ?? l.bloom
            out = l
        }
        issues += inner
        return out
    }
}
