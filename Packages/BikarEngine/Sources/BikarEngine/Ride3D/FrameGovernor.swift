import Foundation

/// Settings' Automatic, while you ride: what the ride gives up when frames are slow, in the order a rider notices
/// least, and gets back when the frame rate has held. (A level the rider chose is drawn as chosen: no governor.)
///
/// It's a ladder of steps. Three slow seconds take the next step down; a steady spell takes one back, as a trial: if
/// the frames go slow again straight after, that step goes back on and the next trial waits twice as long, so a device
/// that can't hold a step isn't made to stutter over it again and again. While the device is hot (or in Low Power
/// Mode) the first steps are taken at once, before any frame is slow, and aren't given back until it has cooled.
///
/// Plain values in, plain values out, so it's tested without a renderer (FrameGovernorTests). `RideScene` asks it once
/// a second and applies `look`.
struct FrameGovernor: Equatable, Sendable {
    enum Step: Equatable, Sendable {
        /// Anti-aliasing off: edges a little rougher, nothing else changes.
        case antialiasingOff
        /// The sun's shadows in their light version (`GraphicsProfile.Shadows.light`): shorter and softer-edged.
        case lightShadows
        /// The render scale, against the level's own (1 is the level's full resolution).
        case scale(Double)
        /// A shorter view, against the level's own: fewer hills, trees and houses to draw, for a device short of more than
        /// pixels, the fog drawn in to hide it (`ViewReach`).
        case shorterView(Double)
        /// No sun shadows: the riders keep their ground shadows.
        case shadowsOff
        /// 60 frames a second on a screen that shows 120: the first thing to go, as most of the ride is already drawn.
        case sixtyFPS
        /// A steady 30 frames a second, which looks smoother than judder in the 40s.
        case thirtyFPS
    }

    enum Shadows: Equatable, Sendable { case none, light, full }

    /// What the ride draws with the steps taken so far.
    struct Look: Equatable, Sendable {
        var antialiasing = true
        /// The most the sun's shadows may be (the level's own may be less).
        var shadows = Shadows.full
        var scale = 1.0
        var view = 1.0
        var framesPerSecond = 60
    }

    let steps: [Step]
    /// The level's own frame rate: 60, or 120 on Ultra's fastest screens.
    let top: Int
    /// How many of `steps` are taken.
    private(set) var level = 0
    private var slow = 0
    private var steady = 0
    /// Seconds of steady frames before a step is given back; doubles each time a trial fails.
    private var wait = Self.firstWait
    /// Seconds since a step was given back, while that trial is still being watched.
    private var trial: Int?
    /// Seconds of steady frames, once cooled, before the steps taken for heat start to come back: doubles each time the
    /// device heats up again, so one hovering at its limit isn't made to change what it draws every half minute.
    private var cooling = Self.firstWait / 2
    /// Whether the heat's steps are on, or haven't all come back.
    private var heated = false

    static let firstWait = 30
    static let longestWait = 480
    /// A step given back that's lost again within this many seconds was a failed trial.
    static let trialLength = 20
    /// Steps taken at once while the device is hot or saving power (as many as there are, if fewer).
    static let hotSteps = 2
    /// And when it's so hot that iOS will soon throttle it whatever it draws (`critical`): never the last, 30 frames a
    /// second.
    static let criticalSteps = 4
    /// The shorter view, against the level's own.
    static let shorterView = 0.7

    /// The ladder for a level: anti-aliasing first (if it has any), then full shadows to light ones, the resolution
    /// down twice, the shadows off, the rest of the resolution down to `minScale`, and last 30 frames a second.
    /// `upscaled`: the picture is brought up to the screen's resolution, which sharpens any jagged edge, so the first step
    /// of resolution goes before anti-aliasing. `shorterView`: the view can be shortened (after two steps of resolution).
    init(top: Int = 60, antialiasing: Bool, shadows: Shadows, minScale: Double, upscaled: Bool = false, shorterView: Bool = false) {
        self.top = top
        var s: [Step] = []
        if top > 60 { s.append(.sixtyFPS) }
        var scales: [Double] = []
        var q = 1.0
        // (A step of a percent or two would change nothing you'd see, nor the frame rate.)
        while q > minScale + 0.01 {
            q = max(q * 0.85, minScale)
            scales.append(q)
        }
        let sharp = upscaled && antialiasing && !scales.isEmpty
        if sharp { s.append(.scale(scales[0])) }
        if antialiasing { s.append(.antialiasingOff) }
        if shadows == .full { s.append(.lightShadows) }
        // After two steps of resolution: the view, then the shadows.
        let after: [Step] = (shorterView ? [.shorterView(Self.shorterView)] : []) + (shadows != .none ? [.shadowsOff] : [])
        for (i, q) in scales.enumerated() {
            if i == 2 { s += after }
            if i > 0 || !sharp { s.append(.scale(q)) }
        }
        if scales.count <= 2 { s += after }
        s.append(.thirtyFPS)
        steps = s
    }

    /// The steps a ride like this one settled at last time (`settled`), taken from its first frame, so a device that
    /// can't draw the whole level doesn't judder its way down to them again every ride. They come back as any step
    /// does.
    mutating func start(at settled: Int) {
        level = min(max(settled, 0), steps.count)
        slow = -3
    }

    /// The steps to start the next ride with: those taken for slow frames, not for heat. Nil while the heat's are on, and
    /// before the ride has gone on long enough to tell.
    var settled: Int? { heated || seconds < Self.settling ? nil : level }
    /// Seconds watched in all, and how many make a ride's settled step worth keeping.
    private var seconds = 0
    static let settling = 120

    var look: Look {
        var l = Look()
        l.framesPerSecond = top
        for step in steps.prefix(level) {
            switch step {
            case .antialiasingOff: l.antialiasing = false
            case .lightShadows: l.shadows = .light
            case .shorterView(let k): l.view = k
            case .scale(let q): l.scale = q
            case .shadowsOff: l.shadows = .none
            case .sixtyFPS: l.framesPerSecond = 60
            case .thirtyFPS: l.framesPerSecond = 30
            }
        }
        return l
    }

    /// Once a second, with the frames drawn in the last one, and whether the device is hot or saving power (`HeatWatch`).
    /// True if `look` changed.
    mutating func second(framesPerSecond fps: Int, hot: Bool, critical: Bool = false, uneven: Bool = false) -> Bool {
        let before = level
        seconds += 1
        let floor = critical ? min(Self.criticalSteps, steps.count - 1) : hot ? min(Self.hotSteps, steps.count) : 0
        if level < floor {
            level = floor
            cooling = min(cooling * 2, Self.longestWait)
            heated = true
            slow = -3; steady = 0; trial = nil
            return true
        }
        let target = look.framesPerSecond
        let isSlow = (target >= 60 && uneven) || fps < (target == 30 ? 26 : target * 5 / 6)
        let isSteady = (target == 30 || !uneven) && fps >= (target == 30 ? 29 : target * 19 / 20)
        // At the last step, count only consecutive seconds below 45.
        // A single dip after several uneven but playable seconds must
        // not lock a 60 Hz window to half rate.
        let last = level < steps.count && steps[level] == .thirtyFPS
        let struggling = last ? fps < 45 : isSlow
        slow = slow < 0 ? slow + 1 : (struggling ? slow + 1 : 0)   // below 0: the seconds of grace after a change
        steady = isSteady ? steady + 1 : 0
        if let t = trial {
            trial = t + 1 > Self.trialLength ? nil : t + 1
            if trial == nil { wait = Self.firstWait }   // the step given back held
        }
        if level < steps.count {
            // The last step, 30 frames a second, only when it's well under 60 for longer.
            if slow >= (last ? 6 : 3) {
                level += 1
                if trial != nil { wait = min(wait * 2, Self.longestWait) }
                trial = nil
                slow = last ? -10 : -3
                steady = 0
            }
        }
        if level == 0 { heated = false }
        if level == before, level > floor, steady >= (heated && !hot ? max(wait, cooling) : wait) {
            level -= 1
            trial = 0
            steady = 0
            slow = -3   // the change itself costs a frame or two
        }
        return level != before
    }
}

/// Whether the device has grown hot (or started to save power) since the ride began, for the governor: worked out from
/// what iOS says each second, so it's tested without a device.
///
/// A ride that starts hot, or in Low Power Mode, is drawn a level lower for it (`GraphicsProfile.current`), so that
/// alone isn't counted again. Getting hotter is, and so is heating up again once it has cooled; and on Basic, which has no
/// level below it, being hot at the start is too.
struct HeatWatch: Equatable, Sendable {
    struct State: Equatable, Sendable {
        var thermal = ProcessInfo.ThermalState.nominal
        var lowPower = false

        static var now: State {
            let info = ProcessInfo.processInfo
            return State(thermal: info.thermalState, lowPower: info.isLowPowerModeEnabled)
        }
        var strained: Bool { lowPower || thermal.rawValue >= ProcessInfo.ThermalState.serious.rawValue }
    }

    /// The heat already allowed for: only more than this counts.
    private var allowed: ProcessInfo.ThermalState
    private var lowPowerAllowed: Bool

    /// `lowered`: the ride is drawn a level lower for the state it began in.
    init(start: State, lowered: Bool) {
        allowed = lowered && start.thermal == .serious || lowered && start.thermal == .critical ? start.thermal : .fair
        lowPowerAllowed = start.lowPower
    }

    mutating func second(_ now: State) -> (hot: Bool, critical: Bool) {
        if now.thermal.rawValue < ProcessInfo.ThermalState.serious.rawValue { allowed = .fair }
        if !now.lowPower { lowPowerAllowed = false }
        let hotter = now.thermal.rawValue > allowed.rawValue
        return (hotter || (now.lowPower && !lowPowerAllowed), hotter && now.thermal == .critical)
    }
}

/// What streams the country round the camera, and can be told to keep less of it (Automatic's shorter view).
@MainActor protocol ViewReach: AnyObject {
    /// Keep `share` of the level's own distances from now on (1, the level's own; 0.7, the shorter view): nothing nearer is
    /// dropped or built again, and what's beyond goes as the camera's next look round finds it.
    func setReach(_ share: Float)
}

/// The view shortened and given back without its edge showing: the fog comes in first, then what it hides goes; and the
/// other way round, what's further is asked for first, and the fog draws back once it has had time to be built.
struct ViewEase: Equatable, Sendable {
    /// Where the fog is, and what the streamers are told to keep: shares of the level's own distances.
    private(set) var fog = 1.0
    private(set) var reach = 1.0
    private var building = 0.0
    /// Seconds the fog takes to come in or draw back, and that it waits for what's further to be built.
    static let easing = 2.0, wait = 6.0

    /// `dt` seconds nearer to `target`. True if either share changed.
    mutating func step(to target: Double, dt: Double) -> Bool {
        let was = (fog, reach)
        if target < fog {
            fog = max(target, fog - (1 - FrameGovernor.shorterView) / Self.easing * dt)
        } else if target > fog {
            if reach < target { reach = target; building = Self.wait }
            building -= dt
            if building <= 0 { fog = min(target, fog + (1 - FrameGovernor.shorterView) / Self.easing * dt) }
        }
        if fog == target, reach > target { reach = target }
        return was != (fog, reach)
    }
}
