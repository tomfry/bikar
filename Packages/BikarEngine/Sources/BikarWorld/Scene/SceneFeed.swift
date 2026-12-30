import Foundation
import BikarCore

// What a ride tells whatever draws it: who is on the road and where, how each rider is dressed, and what the ride
// races for. All of it is plain values (colours as numbers, pictures by name), so a ride knows nothing of the engine
// that draws it, and another engine on another platform can read the same feed.

/// One rider as the render thread needs it.
public struct RiderFrame: Sendable {
    public init(distance: Double, speed: Double, cadence: Double, drafting: Bool, wrongWay: (junction: Double, baseJunction: Double)? = nil, line: Int? = nil, s: Double = 0, lane: Float? = nil, visible: Bool = true, footDown: Bool = false, reserve: UInt32? = nil, who: Int = 0, offYourLine: Float? = nil, sprint: Double = 0) {
        self.distance = distance
        self.speed = speed
        self.cadence = cadence
        self.drafting = drafting
        self.wrongWay = wrongWay
        self.line = line
        self.s = s
        self.lane = lane
        self.visible = visible
        self.footDown = footDown
        self.reserve = reserve
        self.who = who
        self.offYourLine = offYourLine
        self.sprint = sprint
    }

    public var distance: Double
    public var speed: Double
    public var cadence: Double
    public var drafting: Bool
    public var wrongWay: (junction: Double, baseJunction: Double)?
    /// Multiplayer places riders explicitly: which road (-1 main, else a fork's alternative), how far
    /// along it, and how far across it (metres, + right). Single-player leaves `line` nil.
    public var line: Int? = nil
    public var s: Double = 0
    public var lane: Float? = nil
    public var visible = true
    /// Stopped and waiting with a foot on the road (paused, or in the start pen).
    public var footDown = false
    /// A robot's reserve light (0xRRGGBB), nil for no light.
    public var reserve: UInt32? = nil
    /// Multiplayer: who is riding on this node, so that a node handed to someone new places them where they are,
    /// rather than easing the last rider's position onto theirs.
    public var who = 0
    /// Single-player: a rider with a place in the bunch round you (`RideCompany`) rides this far to the right of your line (metres).
    public var offYourLine: Float? = nil
    /// How near a sprint they're riding: 1 is one (`SprintEffort`).
    public var sprint = 0.0
}

/// Whether a rider's sprinting, from what every phone knows of them: their power for their weight, their speed and cadence, and
/// whether this is the place for it. Only how they're drawn: down on the drops (the engine's `RiderPose`).
public enum SprintEffort {
    /// The last of a race, where everyone's sprinting for the line (metres).
    public static let finish = 300.0

    /// How near a sprint this is: 1 or more is one. `perKilo`: watts for each kilogram of rider and bike. `speed` in m/s.
    /// `cadence`: nil (or 0) where nobody says. `here`: in a marked sprint or the last of a race, where it takes less to be one.
    /// `told`: their app says they're sprinting (a bot's, or a rider's own button).
    public static func of(perKilo: Double, speed: Double, cadence: Double? = nil, here: Bool = false, told: Bool = false) -> Double {
        let least = here ? (power: 4.3, speed: 8.5, cadence: 75.0) : (power: 6.5, speed: 10.0, cadence: 85.0)
        var effort = min(perKilo / least.power, speed / least.speed)
        if let cadence, cadence > 0 { effort = min(effort, cadence / least.cadence) }
        return max(effort, told ? speed / 8 : 0)
    }
}

/// How a rider is dressed, as a ride describes it: colours as 0xRRGGBB, the jersey's design by its id, a map skin's
/// pictures and armour by their names in the map's folder. Whatever draws the ride turns it into its own colours,
/// pictures and models (the engine's `RiderNode.Look`).
public struct RiderLook: Sendable, Hashable {
    /// The map a skin's pictures and models come from: its design's id and, for one of Bikar's own, the folder of its
    /// data (`RouteDesign.dataFile`). The engine finds the map's library from them.
    public struct Source: Sendable, Hashable {
        public init(_ design: RouteDesign) {
            map = design.id
            dataFile = design.dataFile
        }

        public var map: String
        public var dataFile: String?
    }

    /// What a rider wears where nothing says otherwise.
    public enum Plain {
        public static let skin: UInt32 = 0xE8B996
        public static let accent: UInt32 = 0xFFFFFF
        public static let shorts: UInt32 = 0x16161C
        public static let socks: UInt32 = 0xF4F4F6
        public static let shoes: UInt32 = 0xF2F2F2
        public static let bike: UInt32 = 0x2A2D38
    }

    public init(jersey: UInt32, skin: UInt32 = Plain.skin, helmet: UInt32? = nil, robot: Bool = false, pattern: JerseyPattern = .solid, accent: UInt32 = Plain.accent) {
        self.jersey = jersey
        self.skin = skin
        self.helmet = helmet
        self.robot = robot
        self.pattern = pattern
        self.accent = accent
    }

    /// A kit as a rider wears it.
    public init(_ kit: Kit) {
        self.init(jersey: kit.colorHex, skin: kit.skinHex, helmet: kit.helmetHex, pattern: kit.pattern, accent: kit.accentHex)
        shorts = kit.shortsHex
        socks = kit.socksHex
        shoes = kit.shoesHex
        bike = kit.bikeHex
    }

    /// A bot's look beside yours: when its jersey is nearly the colour of yours, it wears its trim's colour (or its shorts') trimmed
    /// with its own, so you can pick yourself out. Only how it's drawn; a map's skins stay as they are.
    public func apart(from you: RiderLook) -> RiderLook {
        guard source == nil, Self.near(jersey, you.jersey) else { return self }
        var out = self
        out.accent = jersey
        out.jersey = Self.near(accent, you.jersey) ? shorts : accent
        return out
    }

    /// Nobody riding with you wears your helmet: one of your shape takes the shape fewest of them have, and one nearly your
    /// colour its trim's (or its jersey's). A map's skins, and anyone in armour, stay as they are.
    public static func mixHelmets(_ looks: inout [RiderLook], beside you: RiderLook) {
        func plain(_ l: RiderLook) -> Bool { l.source == nil && l.armour.isEmpty }
        var worn: [HelmetShape: Int] = [:]
        for l in looks where l.helmetShape != you.helmetShape { worn[l.helmetShape, default: 0] += 1 }
        for i in looks.indices where plain(looks[i]) {
            if looks[i].helmetShape == you.helmetShape {
                let others = HelmetShape.allCases.filter { $0 != you.helmetShape }
                guard let fewest = others.min(by: { worn[$0, default: 0] < worn[$1, default: 0] }) else { continue }
                looks[i].helmetShape = fewest
                worn[fewest, default: 0] += 1
            }
            if let yours = you.helmet, let theirs = looks[i].helmet, near(yours, theirs) {
                looks[i].helmet = near(looks[i].accent, yours) ? looks[i].jersey : looks[i].accent
            }
        }
    }

    /// Two colours you'd hardly tell apart on the road.
    private static func near(_ a: UInt32, _ b: UInt32) -> Bool {
        let d = [UInt32(16), 8, 0].map { (Double(a >> $0 & 255) - Double(b >> $0 & 255)) / 255 }
        return d.reduce(0) { $0 + $1 * $1 } < 0.09
    }

    /// One of Bikar's bots in the kit its book gives it (`BotKits`), over its jersey's colour; unchanged, without one.
    public mutating func wear(_ kit: BotKits.Wear?) {
        guard let kit else { return }
        pattern = kit.design
        accent = kit.trim ?? accent
        bike = kit.bike ?? bike
        helmet = kit.helmet ?? helmet
    }

    public var jersey: UInt32
    public var skin: UInt32
    /// The helmet's colour; the jersey's when not given.
    public var helmet: UInt32?
    /// The helmet's shape.
    public var helmetShape = HelmetShape.road
    /// How they're built.
    public var build = RiderBuild.average
    /// Their bike's frame, and how it's painted (`mount`).
    public var frame = BikeFrame.aero
    public var livery = BikeLivery.plain
    public var tanWalls = false
    public var robot: Bool
    public var pattern: JerseyPattern
    public var accent: UInt32
    public var shorts: UInt32 = Plain.shorts
    public var socks: UInt32 = Plain.socks
    public var shoes: UInt32 = Plain.shoes
    public var bike: UInt32 = Plain.bike
    /// A robot's visor colour (the kind of racer it is: `BotArchetype.visor`); red when not given.
    public var visor: UInt32?
    /// The map whose textures and models the next four name.
    public var source: Source?
    /// A picture wrapped round the jersey in place of its pattern (a map skin's `jerseyTexture`, a file in the map's
    /// textures), with hard pixels (`pixelArt`) or smooth.
    public var jerseyTexture: String?
    /// A map skin's tint under that picture (`jerseyTint`; AGENTS.md, "Jerseys").
    public var jerseyTint: String?
    public var pixelArt = false
    /// A map skin's armour (its `attach`): models worn on the rider, by part, by their names in the map's models.
    public var armour: [MapSkin.Part: String] = [:]
    /// The skin's armour stands in for the rider (`hides`).
    public var hidesRider = false
    /// The skin's own bike and shoes under that armour (its `gear`), by piece, by their names in the map's models.
    public var gear: [MapSkin.Gear: String] = [:]
    /// A jersey worn over the rider's own while they hold it (the world champion's neon jersey), unless a race jersey is.
    public var overJersey: JerseyPattern?
    /// Neon bands on the sleeves and collar, on any jersey: a world champion's, for life.
    public var cuffs = false
}

/// The name tag floating over an opponent: their flag or emoji, their name, and the colour of its rim (0xRRGGBB).
public struct RiderTag: Sendable, Hashable {
    public init(emoji: String, name: String, color: UInt32) {
        self.emoji = emoji
        self.name = name
        self.color = color
    }

    public var emoji: String
    public var name: String
    public var color: UInt32
}

/// How an opponent's node starts out looking.
public struct SceneRiderSpec: Sendable {
    public init(look: RiderLook, tag: RiderTag? = nil) {
        self.look = look
        self.tag = tag
    }

    public var look: RiderLook
    public var tag: RiderTag?
}

/// A pooled rider node being given to a different rider (multiplayer).
public struct SceneSlotUpdate: Sendable {
    public init(slot: Int, look: RiderLook, tag: RiderTag? = nil) {
        self.slot = slot
        self.look = look
        self.tag = tag
    }

    public var slot: Int
    public var look: RiderLook
    public var tag: RiderTag?
}

public struct SceneFrames {
    public init(course: Course, you: RiderFrame, others: [RiderFrame], tickUptime: Double, running: Bool, heldAt: Double? = nil) {
        self.course = course
        self.you = you
        self.others = others
        self.tickUptime = tickUptime
        self.running = running
        self.heldAt = heldAt
    }

    public var course: Course
    public var you: RiderFrame
    public var others: [RiderFrame]
    public var tickUptime: Double
    public var running: Bool
    /// The ride's clock is held for a picture (`-bikar-timescale 0`): nobody goes anywhere, but they're drawn as they'd be
    /// riding here at this speed (m/s), each at a point of the stroke of their own. nil whenever the clock runs, or a ride has
    /// really stopped.
    public var heldAt: Double?
}

/// What the ride tells a video board (`SceneFeed.sceneLive`): who you are, your power, your place in a race and the
/// ride clock.
public struct ScreenLive: Sendable, Equatable {
    public init(name: String, watts: Int, place: Int? = nil, field: Int, elapsed: Double) {
        self.name = name
        self.watts = watts
        self.place = place
        self.field = field
        self.elapsed = elapsed
    }

    public var name: String
    public var watts: Int
    /// Your place in a race and how many are in it; nil on a ride that isn't a race.
    public var place: Int?
    public var field: Int
    /// The ride clock, in seconds.
    public var elapsed: Double
}

/// The gantry across the road where a workout's next stage begins (`WorkoutGantry`), as the scene needs it: its colour,
/// the change it marks (which gantry it is: a new one fades in, the last fades out), and where it stands: on the ride's
/// course (`distance`, a ride on your own), or on one of the map's roads (`line` and `s`, a ride with others).
public struct SceneGantry: Sendable, Equatable {
    public init(kind: WorkoutGantry.Kind, mark: Double, distance: Double) {
        self.kind = kind
        self.mark = mark
        self.distance = distance
    }

    public init(kind: WorkoutGantry.Kind, mark: Double, line: Int, s: Double) {
        self.kind = kind
        self.mark = mark
        self.line = line
        self.s = s
    }

    public var kind: WorkoutGantry.Kind
    public var mark: Double
    public var distance = 0.0
    public var line: Int?
    public var s = 0.0
}

/// Where the 3D scene gets its riders: the single-player engine, or a multiplayer session.
@MainActor
public protocol SceneFeed: AnyObject {
    var settings: AppSettings { get }
    var kit: Kit { get }
    var crowdLevel: Double { get set }
    /// One node per entry, built once.
    var sceneRiders: [SceneRiderSpec] { get }
    func sceneFrames() -> SceneFrames
    /// Race jersey for a slot (-1 is you).
    func sceneJersey(_ slot: Int) -> JerseyPattern?
    /// Slots whose rider changed since the last call.
    func sceneSlotUpdates() -> [SceneSlotUpdate]
    /// Where the ride is in the day (`DayCycle`), or nil when the time of day stays as chosen.
    var dayClock: DayClock? { get }
    /// Your name, power, place and ride clock for a map's video boards, or nil with no ride to show.
    func sceneLive() -> ScreenLive?
    /// The music's mood where the watched rider is has changed (a map's zones: theme.json's `music`).
    func sceneMusic(_ mood: MapTheme.Music?)
    /// What the ride races for, for the furniture over the road (`RouteDressing.Race`): a race's finish, start and flamme
    /// rouge. nil for a ride without a finish, which gets a free ride's neutral arch on the line instead.
    var sceneRace: RouteDressing.Race? { get }
    /// You, as the ride draws you: your kit, or the map's (the app's `SceneFeed.youLook`).
    var youLook: RiderLook { get }
    /// The ride's world is built: its shaders are compiled and kept.
    func sceneWorldBuilt()
    /// A workout (on your own, or a group workout): its stages are marked across the road, so the scene builds a gantry.
    var sceneMarksStages: Bool { get }
    /// The gantry up now where the workout's next stage begins, or nil with none. Only your own: asked every frame.
    func sceneGantry() -> SceneGantry?
}

extension SceneFeed {
    public func sceneLive() -> ScreenLive? { nil }
    public func sceneMusic(_ mood: MapTheme.Music?) {}
    public func sceneWorldBuilt() {}
    public var sceneMarksStages: Bool { false }
    public func sceneGantry() -> SceneGantry? { nil }
    /// No finish: Bikar Maps' Street View (a map's lap, as a free ride), and any feed that isn't a race.
    public var sceneRace: RouteDressing.Race? { nil }
}

/// What takes a ride's screenshots as it goes (the app's `RideShots`).
@MainActor
public protocol SceneShots: AnyObject {
    /// The ride's view is on screen: `camera` takes its pictures. Kept weakly: the view is the screen's.
    func attach(_ camera: any SceneCamera)
    func tick(now: Double, running: Bool)
}

/// The ride's 3D view, as whatever takes its screenshots sees it (the engine's view).
@MainActor
public protocol SceneCamera: AnyObject {
    /// The view as it is now (the world and the riders, without the dashboard), or nil while it isn't on screen.
    func picture() -> (any ScenePicture)?
}

/// A picture of the ride, to encode away from the main thread.
public protocol ScenePicture: Sendable {
    /// How big `jpeg` makes it, in pixels: its longest side at most `longestSide`.
    func size(longestSide: Double) -> (width: Double, height: Double)
    /// The picture as a JPEG, made smaller if need be so its longest side is at most `longestSide` pixels, with
    /// `overlay` (the ride's figures) laid over it.
    func jpeg(longestSide: Double, overlay: SceneOverlay?) -> Data?
}

extension ScenePicture {
    /// The picture alone.
    public func jpeg(longestSide: Double) -> Data? { jpeg(longestSide: longestSide, overlay: nil) }
}

/// A picture laid over a picture of the ride (its figures, `SceneCaption`, drawn by whatever draws the screens), and
/// where it goes: its top left corner and its size, in the pixels of the picture it's laid on. The picture is whatever
/// that side makes (a `CGImage` on Apple's platforms) and never changes once made.
public struct SceneOverlay: @unchecked Sendable {
    public init(picture: AnyObject, x: Double, y: Double, width: Double, height: Double) {
        self.picture = picture
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public let picture: AnyObject
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double
}

/// What the ride screen showed when a screenshot was taken, to draw on the picture in its style: the clock and the
/// distance, your power big in the middle, your cadence, heart rate and speed, and your place in a race. Words and
/// numbers already in the rider's language and units, and what each figure is, for its colour: the app works them out,
/// and whatever draws the screens draws them in the screens' own colours.
public struct SceneCaption: Sendable, Equatable {
    /// A figure over its small label, in its tone: 92 over RPM.
    public struct Figure: Sendable, Equatable {
        /// What a figure is, for its colour: the ride screen's own for it.
        public enum Tone: Sendable, Equatable {
            case plain
            /// Your cadence, and your cadence below 70 rpm.
            case cadence, lowCadence
            case heart, speed
            /// Your place when you lead a race.
            case leader
            /// Your power, in its zone's colour.
            case zone(Zone)
        }

        public var value: String
        public var label: String
        public var tone: Tone

        public init(_ value: String, _ label: String, tone: Tone = .plain) {
            self.value = value
            self.label = label
            self.tone = tone
        }
    }

    /// Your power, big, in the middle: the watts and the unit after them (W), in its zone (`Tone.zone`).
    public var power: Figure
    /// At its left: the clock and the distance.
    public var left: [Figure]
    /// At its right: cadence and heart rate (each only when something sends it) and speed.
    public var right: [Figure]
    /// At the end, in a race: your place (P3) over how many are in it (OF 12).
    public var place: Figure?
    /// The words are in a script the monospaced face has no letters for (Arabic, Urdu, Persian): drawn in the plain
    /// one, as the ride screen draws them.
    public var plainFace: Bool
    /// The labels are letter-spaced, in the scripts that take it.
    public var spaced: Bool

    public init(power: Figure, left: [Figure], right: [Figure], place: Figure? = nil, plainFace: Bool = false, spaced: Bool = true) {
        self.power = power
        self.left = left
        self.right = right
        self.place = place
        self.plainFace = plainFace
        self.spaced = spaced
    }
}
