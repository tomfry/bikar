import Foundation
import BikarCore
import BikarWorld

// The rides that feed the 3D scene (BikarWorld's `SceneFeed`): a ride on your own (`RideEngine`) and a ride with others
// (`MultiplayerSession`). What only the app knows (your kit and jerseys you've won, the soundtrack, the screenshots, the
// first-run marks) is answered here, so the engine knows nothing of them. Riders' looks and name tags go as plain
// values (`RiderLook`, `RiderTag`): the engine makes its colours and pictures from them.

extension MultiplayerSession {
    public func sceneWorldBuilt() { FirstRun.builtAWorld() }

    public func sceneLive() -> ScreenLive? {
        ScreenLive(name: profile.name.isEmpty ? "You" : profile.name, watts: Int(power3s.rounded()), place: myPosition > 0 && standings.count > 1 ? myPosition : nil,
                   field: standings.count, elapsed: elapsed)
    }

    /// A race with others (a calendar event, a private or practice race): from the line to its finish, the line after its
    /// last lap or a hill climb's summit (`EventSpec.raceDistance`). A free, group or ghost ride or a group workout has
    /// no finish.
    public var sceneRace: RouteDressing.Race? {
        isRace ? RouteDressing.Race(start: course.raceStart, finish: raceDistance ?? course.raceFinish) : nil
    }

    /// A group workout marks its stages across the road (`WorkoutGantry`): each phone its own rider's, on the road
    /// they're on.
    public var sceneMarksStages: Bool { event.mode == .groupWorkout }

    public func sceneGantry() -> SceneGantry? {
        guard event.mode == .groupWorkout, phase == .riding, let g = gantryShown else { return nil }
        let ahead = g.distance - you.distance
        // Ahead: along the road you'll ride (round the lap, onto the road you've chosen at a fork). Just behind you, as it
        // comes down: back along the road you're on.
        let at = ahead >= 0 ? lap.advance(line: you.line, s: you.s, by: ahead, alt: you.alt) : (line: you.line, s: you.s + ahead, lapped: false)
        return SceneGantry(kind: g.kind, mark: g.at, line: at.line, s: at.s)
    }
}

extension RideEngine: SceneFeed {
    public func sceneWorldBuilt() { FirstRun.builtAWorld() }

    /// A solo race (and a test ride raced in Bikar Maps): its course's own, from the roll-out to the line after the last
    /// lap. Just riding and workouts have no finish.
    public var sceneRace: RouteDressing.Race? { RouteDressing.Race.solo(baseCourse) }

    public func sceneMusic(_ mood: MapTheme.Music?) { soundtrack.setMood(mood.flatMap { SongPlan.Mood(rawValue: $0.rawValue) }) }

    public func sceneLive() -> ScreenLive? {
        ScreenLive(name: profile.name.isEmpty ? "You" : profile.name, watts: Int(power3s.rounded()), place: isRace ? position : nil, field: fieldSize, elapsed: elapsed)
    }

    /// A workout marks its stages across the road (`WorkoutGantry`), on the course you're riding.
    public var sceneMarksStages: Bool { workout != nil }

    public func sceneGantry() -> SceneGantry? {
        guard phase == .riding, let g = gantryShown else { return nil }
        return SceneGantry(kind: g.kind, mark: g.at, distance: min(g.distance, course.totalLength))
    }

    private static let skins: [String: UInt32] = [
        "mara": 0xF1C9A5, "sven": 0xF3D2B8, "rocco": 0xC98E68, "camille": 0xE9C4A8,
        "gus": 0xE9B79A, "nadia": 0x7A4A32, "lotte": 0xF0C2A0, "dex": 0xE2B590, "yuki": 0xF3D8B8, "hal": 0xE8C0A0, "ines": 0xC9956A,
    ]

    /// A bot's look: a map's rider in its skin's whole kit (and its jersey's pictures and its armour, by name, from the
    /// map `design`'s folder), any other in its colour and pattern, or, with `mapKit`, in one of the map's skins where
    /// the map dresses its riders.
    static func look(for p: BotProfile, design: RouteDesign? = nil, mapKit: Bool = true) -> RiderLook {
        if let kit = p.kit {
            var look = RiderLook(kit)
            look.helmetShape = .of(p)
            look.build = .of(look.helmetShape, p.gender)
            look.mount(id: p.id)
            look.pixelArt = design?.theme?.pixelArt ?? false
            if let design {
                look.source = RiderLook.Source(design)
                look.jerseyTexture = p.jerseyTexture
                look.jerseyTint = p.jerseyTint
                // Its skin's armour (models from the map's models/).
                if !p.attach.isEmpty {
                    look.armour = p.attach
                    look.hidesRider = p.hides == .rider
                    look.gear = p.gear
                }
            }
            return look
        }
        if mapKit, let design, let skin = design.skin(forRider: p.id) {
            var look = Self.look(skin: skin, design: design)
            look.helmetShape = .of(p)
            look.build = .of(look.helmetShape, p.gender)
            look.mount(id: p.id)
            return look
        }
        var look = RiderLook(jersey: p.colorHex, skin: skins[p.id] ?? 0xE0B090, robot: p.id == "unit7", pattern: p.pattern)
        look.helmetShape = .of(p)
        look.build = .of(look.helmetShape, p.gender)
        look.mount(id: p.id)
        if p.team == "Turbo" { look.accent = 0x1A1A22 }
        // (Not a map's own rider who has the same id.)
        if BotProfile.find(p.id)?.name == p.name { look.wear(BotKits.shared.wear(p.id)) }
        return look
    }

    /// A map skin as a rider wears it (yours, `youWear`, or another rider's): its whole kit, its jersey's pictures and its armour.
    static func look(skin: MapSkin, design: RouteDesign) -> RiderLook {
        var look = RiderLook(skin.kit)
        look.pixelArt = design.theme?.pixelArt ?? false
        look.source = RiderLook.Source(design)
        look.jerseyTexture = skin.jerseyTexture
        look.jerseyTint = skin.jerseyTint
        look.armour = skin.attach
        look.hidesRider = skin.hides == .rider
        look.gear = skin.gear
        return look
    }

    public var sceneRiders: [SceneRiderSpec] {
        let you = youLook
        var looks = bots.map { Self.look(for: $0.profile, design: course.request.design, mapKit: settings.mapKit).apart(from: you) }
        // (Only just riding: a race's podium shows the helmets it was raced in.)
        if company != nil { RiderLook.mixHelmets(&looks, beside: you) }
        return zip(bots, looks).map { bot, look in
            SceneRiderSpec(look: look, tag: RiderTag(emoji: bot.profile.emoji, name: bot.profile.short, color: bot.profile.colorHex))
        }
    }

    /// The clock held for a picture (`-bikar-timescale 0`) isn't a stop: the speed everyone's drawn riding at, about what
    /// your target asks for on the road here. Paused is still paused.
    var heldAt: Double? {
        guard timeScale == 0, phase != .finished, !isPaused, !awaitingWorld else { return nil }
        return Physics.steadySpeed(power: profile.ftp * basePct, grade: course.grade(at: distance), mass: profile.systemMass).clamped(3, 15)
    }

    /// How near a sprint someone's riding (`SprintEffort`), you or a bot (who rides at your weight).
    private func sprint(power: Double, speed: Double, cadence: Double? = nil, at d: Double, told: Bool = false) -> Double {
        let left = course.raceFinish - d, last = left > 0 && left < SprintEffort.finish
        return SprintEffort.of(perKilo: power / max(profile.systemMass, 40), speed: speed, cadence: cadence,
                               here: isRace && last || raceSegments.contains { $0.kind == .sprint && d >= $0.start && d < $0.end }, told: told && last)
    }

    public func sceneFrames() -> SceneFrames {
        let held = heldAt, stopped = !isRunning && held == nil
        return SceneFrames(course: course,
                    // Stopped (you stopped pedalling, or paused): you put a foot down, and so does everyone, since the
                    // whole ride waits for you.
                    // Speeds as the ride's clock runs them (sped up for testing, `timeScale`), so riders are carried
                    // on smoothly between ticks.
                    you: RiderFrame(distance: distance, speed: speed * timeScale, cadence: cadence, drafting: draftSaving > 0.03, wrongWay: nil,
                                    footDown: stopped, sprint: sprint(power: power3s, speed: speed, cadence: cadence, at: distance)),
                    others: bots.enumerated().map { i, b in
                        RiderFrame(distance: b.distance, speed: b.speed * timeScale, cadence: 0, drafting: b.drafting, wrongWay: b.wrongWay,
                                   footDown: stopped, offYourLine: company.map { Float($0.across(i)) },
                                   sprint: sprint(power: b.power, speed: b.speed, at: b.distance, told: b.mode == .sprinting))
                    },
                    tickUptime: lastTickUptime, running: isRunning, heldAt: held)
    }

    public func sceneJersey(_ slot: Int) -> JerseyPattern? { slot < 0 ? jersey(for: "you") : (slot < bots.count ? jersey(for: bots[slot].id) : nil) }
    public func sceneSlotUpdates() -> [SceneSlotUpdate] { [] }

    /// Solo: the day starts where you chose (or at `-bikar-dayclock`) and moves on with ride time.
    public var dayClock: DayClock? {
        guard settings.dayCycle else { return nil }
        // The Neon world stays dark: its grid, trails and signs are the light, and daylight washes them out.
        if plan?.biomes == [.grid], LaunchFlags.dayClock == nil { return nil }
        // A map whose theme.json fixes the time of day keeps it (its sky is drawn for that time), and one that allows only some
        // (the Neon Circuit's sunset and night) stays at the one the ride started at.
        if course.request.design.keepsTime, LaunchFlags.dayClock == nil { return nil }
        let start = LaunchFlags.dayClock ?? DayCycle.startMinute(plan?.time ?? .day)
        return DayClock(minute: DayCycle.wrap(start + (elapsed - dayOrigin) / 60), shared: false)
    }
}

extension SceneFeed {
    /// You, as a ride draws you: your kit, with the neon jersey over it while you're world champion (a leader's
    /// jersey still goes over that) and neon cuffs if you've ever been.
    public var youLook: RiderLook {
        // A map that dresses its rider (theme.json's `youWear`), unless they keep their own kit.
        let design = sceneFrames().course.request.design
        if settings.mapKit, let skin = design.yourSkin {
            var look = RideEngine.look(skin: skin, design: design)
            MyHelmet.dress(&look)
            return look
        }
        var look = RiderLook(kit)
        MyHelmet.dress(&look)
        let worn = WorldsBook.myWorn()
        look.cuffs = worn.cuffs
        if worn.neon != nil { look.overJersey = JerseyCatalogue.shared.worn(.worlds) }
        return look
    }
}

extension RideRecord {
    /// The map it was ridden on, while it's still here (`courseKey`: "mp|<map id>", "solo|race|<map>|<laps>").
    public var design: RouteDesign? { courseKey?.split(separator: "|").lazy.compactMap { MapLibrary.find(String($0)) }.first }

    /// How the ride's map dressed one of its riders (nil: their own kit), for the podium: the cast in their skins, and,
    /// with `mapKit`, you and everyone else in the map's where it dresses its riders.
    @MainActor public func mapLook(_ row: ResultRow, mapKit: Bool) -> RiderLook? {
        guard let design else { return nil }
        if row.isUser { return mapKit ? design.yourSkin.map { RideEngine.look(skin: $0, design: design) } : nil }
        if let bot = design.castBots(count: design.cast.count).first(where: { $0.id == row.id }), bot.kit != nil {
            return RideEngine.look(for: bot, design: design)
        }
        return mapKit ? design.skin(forRider: row.id).map { RideEngine.look(skin: $0, design: design) } : nil
    }
}
