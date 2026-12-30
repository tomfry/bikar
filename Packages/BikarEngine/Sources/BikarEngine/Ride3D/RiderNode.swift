import SceneKit
import UIKit
import simd
import BikarCore
import BikarModelKit

/// A cyclist on a road bike. Drawn from the authored model (`RiderModel`: three levels of detail, shown by camera
/// distance) when it's in the bundle, and otherwise built here in code: kit in the rider's colour, skin, helmet and glasses, a proper frame,
/// deep-section wheels with a thin neon rim light. Wheels spin with speed; cranks and legs turn with cadence.
/// Local axes: forward is -Z, up is +Y, origin on the road between the wheels.
/// Built on the main thread; `update` runs on SceneKit's render thread every frame.
public final class RiderNode: @unchecked Sendable {
    public struct Look {
        public init(jersey: UIColor, skin: UIColor = UIColor(hex: RiderLook.Plain.skin), helmet: UIColor? = nil, robot: Bool = false, pattern: JerseyPattern = .solid, accent: UIColor = .white, shorts: UIColor = UIColor(hex: RiderLook.Plain.shorts), socks: UIColor = UIColor(hex: RiderLook.Plain.socks), shoes: UIColor = UIColor(hex: RiderLook.Plain.shoes), bike: UIColor = UIColor(hex: RiderLook.Plain.bike), visor: UIColor? = nil, jerseyImage: UIImage? = nil, pixelArt: Bool = false, jerseyTint: UIImage? = nil, overJersey: JerseyPattern? = nil, cuffs: Bool = false, armour: [MapSkin.Part: String] = [:], hidesRider: Bool = false, helmetShape: HelmetShape = .road) {
            self.jersey = jersey
            self.skin = skin
            self.helmet = helmet
            self.robot = robot
            self.pattern = pattern
            self.accent = accent
            self.shorts = shorts
            self.socks = socks
            self.shoes = shoes
            self.bike = bike
            self.visor = visor
            self.jerseyImage = jerseyImage
            self.pixelArt = pixelArt
            self.jerseyTint = jerseyTint
            self.overJersey = overJersey
            self.cuffs = cuffs
            self.armour = armour
            self.hidesRider = hidesRider
            self.helmetShape = helmetShape
        }

        var jersey: UIColor
        var skin: UIColor
        var helmet: UIColor?
        var robot: Bool
        var pattern: JerseyPattern
        var accent: UIColor
        public var shorts: UIColor
        public var socks: UIColor
        public var shoes: UIColor
        public var bike: UIColor
        /// A robot's visor colour (the kind of racer it is: `BotArchetype.visor`); red when not given.
        public var visor: UIColor?
        /// A picture wrapped round the jersey in place of its pattern (a map skin's `jerseyTexture`), with hard pixels
        /// (`pixelArt`) or smooth.
        public var jerseyImage: UIImage?
        public var pixelArt: Bool
        /// A map skin's tint under that picture (`jerseyTint`; AGENTS.md, "Jerseys").
        public var jerseyTint: UIImage?
        /// A jersey worn over the rider's own while they hold it (the world champion's neon jersey), unless a race jersey is.
        public var overJersey: JerseyPattern?
        /// Neon bands on the sleeves and collar, on any jersey: a world champion's, for life (`RiderModel.paint`).
        public var cuffs: Bool
        /// A map skin's armour (its `attach`): models worn on the rider, by part, as references (`map-…:<name>`).
        public var armour: [MapSkin.Part: String]
        /// The skin's armour stands in for the rider (`hides`): Bikar's body, thighs and shins aren't drawn wherever the
        /// armour showing covers them (`MapSkin.covers`, level by level), so nothing pokes through and no rider goes
        /// without a body.
        public var hidesRider: Bool
        /// The skin's own bike and shoes (its `gear`), as references: drawn in place of Bikar's under armour that stands in
        /// for the whole body.
        public var gear: [MapSkin.Gear: String] = [:]
        /// The helmet's shape. Under a map skin's own helmet it's the road one, whatever this says (`helmetWorn`).
        public var helmetShape: HelmetShape
        var helmetWorn: HelmetShape { armour[.helmet] == nil ? helmetShape : .road }
        /// How they're built. In armour, which is made to the average rider, that.
        public var build = RiderBuild.average
        var buildWorn: RiderBuild { armour.isEmpty ? build : .average }
        /// Their bike's frame, and how it's painted.
        public var frame = BikeFrame.aero
        public var livery = BikeLivery.plain
        public var tanWalls = false

        /// The bike that goes with their ID and their helmet (`RiderLook.mount`).
        public mutating func mount(id: String) {
            var l = RiderLook(jersey: 0)
            l.helmetShape = helmetShape
            l.mount(id: id)
            (frame, livery, tanWalls) = (l.frame, l.livery, l.tanWalls)
        }

        /// What's this rider's own beyond their kit (their lens, their rims), worked out from its colours, so it's the same on every phone.
        private func taste(_ salt: Int) -> Int {
            func n(_ c: UIColor) -> Int {
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
                c.getRed(&r, green: &g, blue: &b, alpha: nil)
                return Int((r * 255).rounded()) << 16 | Int((g * 255).rounded()) << 8 | Int((b * 255).rounded())
            }
            return "\(n(jersey)) \(n(accent)) \(n(bike)) \(salt)".hashValueStable >> 20
        }

        /// The lens of their glasses: one of the theme's.
        var lens: UIColor {
            let all = RiderFinish.look.lenses
            return all.isEmpty ? .darkGray : UIColor(hex: all[taste(1) % all.count])
        }

        /// Their hair: one of the theme's, which run from dark to fair, the darkest half for darker skin.
        var hair: UIColor {
            let all = RiderFinish.look.hairs
            guard !all.isEmpty else { return RiderNode.hairColor }
            return UIColor(hex: all[taste(3) % (skin.brightness < 0.75 ? (all.count + 1) / 2 : all.count)])
        }

        /// The stripes on their helmet: the first of the kit's colours that shows on it.
        var helmetStripe: UIColor {
            let shell = helmet ?? jersey.blended(with: .white, 0.35)
            return [accent, jersey, shorts].first { $0.apart(from: shell) > 0.35 } ?? .white
        }

        /// Their rims, the name on them and the band round their inner edge: nearly all in dark carbon, the band only tinted
        /// with one of the kit's colours (a full-strength one reads as a whole bright rim), and one in eight with it bright.
        func rims(carbon: UIColor) -> (rim: UIColor, name: UIColor, band: UIColor) {
            let tint = { (c: UIColor) in c.blended(with: carbon, 0.7) }
            return switch taste(2) % 8 {
            case 0: (carbon, carbon, carbon)
            case 1, 2, 3: (carbon, accent, tint(jersey))
            case 4, 5: (carbon, .white, tint(accent))
            case 6: (carbon, jersey, tint(.white))
            default: (carbon, .white, jersey)
            }
        }

        /// The bike's paint, zone by zone (Tools/models/rider.py's `frame`), and its down tube's from the cranks to the head: its
        /// own colour, with one or two of the kit's that stand out from it. Steel has its own ways with them: lugs picked out, and a
        /// panel between thin stripes.
        func bikePaint(carbon: UIColor) -> (zones: [String: UIColor], down: [UIColor]) {
            func apart(_ a: UIColor, _ b: UIColor) -> Bool {
                func rgb(_ c: UIColor) -> SIMD3<Double> {
                    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
                    c.getRed(&r, green: &g, blue: &b, alpha: nil)
                    return SIMD3(Double(r), Double(g), Double(b))
                }
                return simd_distance(rgb(a), rgb(b)) > 0.3
            }
            let one = [jersey, accent, .white].first { apart($0, bike) } ?? carbon
            let two = [accent, jersey, .white, carbon].first { apart($0, bike) && apart($0, one) } ?? carbon
            var top = bike, head = bike, fork = one, stay = bike, lug = two, band = one
            // Lengths of the down tube, each from so far along it to so far, in a colour of its own.
            var lengths: [(Range<Double>, UIColor)] = []
            switch livery {
            case .plain: (top, fork, band) = (jersey, jersey, bike)
            case .panel: lengths = [(0.30..<0.84, one)]
            case .fade: head = one
            case .stripes: (fork, lengths) = (bike, [(0.40..<0.50, one), (0.55..<0.65, two), (0.70..<0.80, one)])
            case .rear: (stay, top, band, lengths) = (one, two, two, [(0..<0.30, one), (0.30..<0.35, two)])
            case .front: (head, top, fork, lengths) = (one, one, two, [(0.70..<0.75, two), (0.75..<1, one)])
            }
            if frame == .steel, livery != .plain {
                let bold = livery == .stripes || livery == .rear
                (top, stay, fork, head) = (bike, bike, bike, bold ? bike : one)
                (lug, band) = bold ? (one, two) : (two, one)
                lengths = [(0.385..<0.415, lug), (0.45..<0.70, band), (0.735..<0.765, lug)]
            }
            let down = (0..<RiderModel.columns).map { k -> UIColor in
                let at = (Double(k) + 0.5) / Double(RiderModel.columns)
                if frame != .steel, livery == .fade {
                    let t = min(max((at - 0.12) / 0.74, 0), 1)
                    return bike.blended(with: one, CGFloat(t * t * (3 - 2 * t)))
                }
                return lengths.last { $0.0.contains(at) }?.1 ?? bike
            }
            return (["paint_top": top, "paint_head": head, "paint_fork": fork, "paint_stay": stay, "paint_lug": lug, "paint_band": band], down)
        }

        /// What the jersey shows in `pattern` (a race jersey's), or else in the jersey worn over the rider's own, or
        /// their own: the design drawn from its data in the rider's colours, a map skin's pictures, or plain colour.
        @MainActor public func jerseyContents(_ pattern: JerseyPattern? = nil) -> Any {
            if let p = pattern ?? overJersey { return JerseyArt.image(p, jersey: jersey, trim: accent) ?? jersey }
            if jerseyImage != nil || jerseyTint != nil {
                return JerseyArt.image(art: jerseyImage?.cgImage, tint: jerseyTint?.cgImage, jersey: jersey, trim: accent) ?? jersey
            }
            return JerseyArt.image(self.pattern, jersey: jersey, trim: accent) ?? jersey
        }
    }

    public let root = SCNNode()
    private(set) var tag: SCNNode?
    /// The picture on the name tag, for a view that draws the tags itself (`NameTagOverlay`).
    private(set) var tagImage: UIImage?
    /// The tag is drawn by the ride view's overlay, sharp at any render scale: the 3D tag stays, unseen, to place it.
    /// (Set once, on the main thread, as the view is made; read by the render thread.)
    var tagOnOverlay = false {
        didSet { tag?.opacity = tagOnOverlay ? 0 : tagFade }
    }
    // Independent of network / replay visibility and shared rider materials.
    private var cameraOpacity: CGFloat = 1
    func setCameraOpacity(_ value: CGFloat) {
        guard value != cameraOpacity else { return }
        cameraOpacity = value
        root.opacity = value
    }

    /// Whether enough of the rider is in the picture to draw them (`RideCameraRig.framed`), and how far they've faded in
    /// or out since it changed: a quarter of a second, so nobody rides along half see-through. Render thread.
    private(set) var framed = true
    private var framedOpacity: Float = 1
    func fadeFramed(_ now: Bool, dt: Double) -> Float {
        framed = now
        let step = Float(max(dt, 0)) * 4
        framedOpacity = min(max(framedOpacity + (now ? step : -step), 0), 1)
        return framedOpacity
    }

    /// How much of the tag shows (it fades as the rider comes right beside the camera): the 3D tag's opacity, or the
    /// overlay's for a tag drawn there (its 3D tag stays unseen). Render thread.
    var tagFade: CGFloat = 1 {
        didSet { if !tagOnOverlay { tag?.opacity = tagFade } }
    }
    private let body = SCNNode()
    private let shadow = SCNNode()
    private var passingContact: SCNNode?
    private let shades = SCNNode()
    /// On Mars: a closed helmet over the whole head, a white shell with a dark visor and a ring at the neck.
    private let spaceHelmet = SCNNode()
    private let jerseyMaterial: SCNMaterial
    private let skinMaterial: SCNMaterial
    private let helmetMaterial: SCNMaterial
    private let accentMaterial: SCNMaterial
    private let shortsMaterial: SCNMaterial
    private let frameMaterial: SCNMaterial
    private let rimLightMaterial: SCNMaterial
    private let glassesMaterial: SCNMaterial
    private let visorMaterial: SCNMaterial
    /// A robot's reserve light: a bar across its back, green when its matches are full, red when they're gone.
    private let reserveMaterial: SCNMaterial
    private let reserveLight = SCNNode()
    private var reserveShown: UInt32?
    /// The pool of light the rider's lamp throws on the road ahead (`addLights`), if they have one.
    private var lightPool: SCNNode?
    /// The front and rear lamps (`addLights`). The neon bike has none: it's lit all along, and its lights are steady.
    let lamps = SCNNode()
    /// What holds the front one's pool of light, for the same.
    private let poolHolder = SCNNode()
    private let hairMaterial: SCNMaterial
    /// Shorts, gripper, skin, socks, shoes and pedals in one material: each band of a leg mesh samples one row of a
    /// tiny strip texture, so every leg piece is a single draw call.
    private let legMaterial: SCNMaterial
    /// The authored model's palette (`RiderModel`): every colour but the jersey's pattern. Nil for the code-built rider.
    private let paletteMaterial: SCNMaterial?
    /// The authored model's parts in this rider's materials, by level of detail then `RiderModel.Slot`; the nodes
    /// that carry them, in the same order; and the level showing. Empty for the code-built rider.
    private var authored: [[SCNGeometry?]] = []
    private var parts: [SCNNode] = []
    private var detail = 0
    /// On Spectacular and Ultra: the ordinary model close to, shown in place of the most detailed one unless this is one of
    /// the nearest on Ultra (`Nearest`). Yours, never told its distance, always is.
    private var ordinary: [SCNGeometry?]?
    /// Whether this one's in the most detailed model, where there is one: on Spectacular yours alone, on Ultra the nearest too.
    private var fullest = true
    /// The body and bike in each shape of helmet, at home, by level (and `ordinary`'s), and the shape worn.
    private var helmets: [[HelmetShape: SCNGeometry]] = []
    private var ordinaryHelmets: [HelmetShape: SCNGeometry] = [:]
    private var helmetShape = HelmetShape.road
    private(set) var built = RiderBuild.average
    /// The frame of the bike they're on (`helmets` and `ordinaryHelmets` have it with each helmet).
    private(set) var frame = BikeFrame.aero
    private(set) var nearest = true
    /// How the rider moves on the bike (`RiderPose`), and what the shader and the legs were last given.
    private(set) var pose = RiderPose()
    private(set) var posedBody = SIMD4<Float>.zero
    private(set) var posedLow = SIMD4<Float>.zero
    /// How far down on the drops the back and each hand are drawn (`RiderPose.drops`).
    private(set) var posedDrop = SIMD4<Float>.zero
    /// The jersey the body's pose was last given to: the rider's own, or, in a gate, the one cut on the home side.
    private var posedJersey: AnyHashable?
    /// Where the shader reads it.
    let poseRow = PoseRow()
    /// How far the body moves on the bike (0 rigid … 1), and the head on the shoulders: eased, so a rider going up the
    /// road or into a gate sits down rather than jumping.
    private var limber: Float = 1
    /// Whether riders built now hold their heads level in a suit, on a light-cycle and in armour too, as those in kit do: on every
    /// graphics level but Smooth.
    @MainActor static var levelsAll = true
    private let headsLevel: Bool
    /// The helmet of armour, on a node of its own at the neck, so it turns with the head.
    private var helmetNeck: SCNNode?
    private var nodding: Float = 1
    private var posedStand: Float = 0
    private var posedBack: Float = 0
    private var reserveHome = SIMD3<Float>.zero
    /// Camera distances at which this rider steps down a level (the graphics level's; `RiderModel.ranges`).
    var detailRanges = RiderModel.ranges
    /// The wheels' spokes, smeared round as they turn (`RiderModel.bladeMaterial`): a node under each wheel, shown at the
    /// near level alone; each world's own, and how many the wheel now shown has.
    private var bladeNodes: [SCNNode] = []
    private var blades: [Realm: (geometry: SCNGeometry, count: Int)] = [:]
    private var bladeMaterial: SCNMaterial?
    private var smear: Float = 0
    /// The world this rider is dressed for (`WarpGates`): one world's look, or, riding through a warp gate, the look
    /// before it and the look past it, each cut at the gate's plane. Render thread (`setDressing`).
    private(set) var dressing: Dressing = .whole(.home)
    /// The authored parts in each world's model, as `authored` holds the home rider's (`dress(for:)`).
    private var looks: [Realm: [[SCNGeometry?]]] = [:]
    /// The worlds with a model of their own (the others ride as they are, in the space helmet on Mars).
    private var ownModel: Set<Realm> = []
    /// In a gate, the look past it: an empty node under each part, given that part in the other world's model.
    private var ghosts: [SCNNode] = []
    /// The jersey and palette cut at a gate's plane: [0] keeps what's before the plane, [1] what's past it.
    private var cut: [(jersey: SCNMaterial, palette: SCNMaterial)] = []
    /// The level of detail the looks were cut at (it holds while the rider is in the gate).
    private var cutLevel = 0
    private var look: Look
    /// The light at the back of a light-cycle: its rider's colour, a pale one held back so none outshines the rest.
    @MainActor var tailColour: SIMD3<Float> {
        let c = WorldBuilder.linear(look.jersey, 1), own = SIMD3<Float>(c.x, c.y, c.z)
        return own * (1.35 / (0.7 + simd_dot(own, SIMD3(0.2126, 0.7152, 0.0722))))
    }
    private var currentJersey: JerseyPattern?
    /// Where the ground shadow falls: across the ground, how far for each metre of height.
    private var shadowThrow = SIMD2<Float>.zero
    var tagHeight: Float { 2.3 * scale }
    private let scale: Float
    private let rearWheel = SCNNode()
    private let frontWheel = SCNNode()
    private let crank = SCNNode()
    private var legs: [Leg] = []
    private var wheelAngle: Float = 0
    private var crankAngle: Float = 0
    private var rollAmplitude: Float = 0
    private var lastHeading = SIMD2<Float>.zero
    private var turnRate: Float = 0
    /// The speed across their old line that turning has given them lately (m/s, + left), and the most of it (`bank`).
    private var sideways: Float = 0
    private var turned: Float = 0
    private(set) var cornerLean: Float = 0
    /// In a bend the ride knows (`Cornering`): the bars' turn, how fast the lean is changing, the shoulders' shift and the
    /// head's turn; whether they've stopped pedalling for it, their pedals' half turn (the outside one down), and how far
    /// they're into that (0…1), which lets them lean further and opens the inside knee.
    private(set) var steer: Float = 0
    private var leanRate: Float = 0
    private var shift: Float = 0
    private var gaze: Float = 0
    private(set) var cornering = false
    private var inside: Float = 1
    private(set) var clear: Float = 0
    /// The hardest turn they lean for (g): a little over the lean it's held to, with the pedals turning or not.
    var most: Float { 0.56 + 0.24 * clear * clear * (3 - 2 * clear) }
    private var kneeOut: Float = 0
    private var posedKnee: Float = 0
    private var posedSteer: Float = 0
    private var poseElapsed: Double = 0
    private var posedCrank: Float = 0
    private var posedFoot: Float = 0
    private var posedWheel: Float = 0
    private(set) var posedRoll: Float = 0
    /// 0 riding … 1 stopped with a foot down, eased in and out.
    private var footDownBlend: Float = 0
    /// The space helmet's materials, for fog (set up with the rest of the rider's lit materials).
    private var helmetShine: [SCNMaterial] = []

    private struct Leg {
        let thigh: SCNNode
        let shin: SCNNode
        let shoe: SCNNode
        let side: Float
    }

    private static let wheelRadius: Float = 0.34
    private static let bottomBracket = SIMD3<Float>(0, 0.29, 0.06)
    private static let crankLength: Float = 0.17
    /// Hip joints (x mirrored per side): a hand's width above the saddle, over the sit bones, inside the seat of the shorts.
    private static let legHip = SIMD3<Float>(0.088, 1.10, 0.245)
    private static let thighLength: Float = 0.45
    private static let shinLength: Float = 0.44
    /// The cleat, under the ball of the foot, sits on the pedal just outboard of the crank arm.
    private static let footX: Float = 0.12
    /// The ankle joint in the foot's frame (origin on the pedal spindle): height above it, distance back towards the heel.
    private static let ankleUp: Float = 0.10
    private static let ankleBack: Float = 0.135
    /// Ankling: the toes point down by mean + swing·cos(θ − phase), θ measured from the top of the stroke in the
    /// pedalling direction. The heel drops as the leg pushes, the foot's all but level at the bottom, and the heel lifts on the way
    /// back up and over the top.
    private static let toeDownMean: Float = 12 * .pi / 180
    private static let toeDownSwing: Float = 10 * .pi / 180
    private static let toeDownPhase = SIMD2<Float>(cos(285 * .pi / 180), sin(285 * .pi / 180))
    /// Stopped: the bike leans left onto the left foot, which is unclipped and on its toes on the road (the rider
    /// stays on the saddle); the right pedal is set forward and up, ready to push off.
    private static let footDownLean: Float = 14 * .pi / 180
    private static let footDownToe: Float = 28 * .pi / 180
    /// How high the foot's origin (the pedal's spindle, under the ball of the foot) is then: the tip of the toe, ahead of
    /// it, comes down about 30 mm lower at every level of detail, and rests just on the road.
    private static let footDownRise: Float = 0.036
    /// Crank angle with the right pedal at about two o'clock (forward and up).
    private static let footDownCrank: Float = -.pi / 4

    @MainActor public init(look: Look, label: UIImage?, scale: Float = 1) {
        self.scale = scale
        self.look = look
        headsLevel = Self.levelsAll
        let jersey = Self.material(look.jersey, shine: 0.095, glow: 0.05)
        jerseyMaterial = jersey
        let contents = look.jerseyContents()
        if !(contents is UIColor) { jersey.diffuse.contents = contents }
        jersey.diffuse.magnificationFilter = look.pixelArt ? .nearest : .linear
        // The designs are 512 px: smaller versions for riders further off, so their logos don't shimmer.
        jersey.diffuse.mipFilter = .linear
        let shorts = Self.material(look.shorts, shine: 0.065)
        shortsMaterial = shorts
        let skin = look.robot ? Self.material(Self.robotSkin, shine: 0.9, glow: 0.04) : Self.material(look.skin, shine: 0.08)
        skinMaterial = skin
        let helmet = Self.material(look.helmet ?? look.jersey.blended(with: .white, 0.35), shine: 0.55)
        helmetMaterial = helmet
        let glasses = Self.material(UIColor(hex: 0x0B0B12), shine: 1.0)
        glassesMaterial = glasses
        hairMaterial = Self.material(look.robot ? Self.robotSkin : look.hair, shine: look.robot ? 0.9 : 0.2)
        visorMaterial = Materials.glow(look.visor ?? UIColor(hex: 0xFF2E4D))
        reserveMaterial = Materials.glow(UIColor(hex: 0x3DFF9A))
        let frame = Self.material(look.bike, shine: 0.8)
        frameMaterial = frame
        let accent = Self.material(look.jersey, shine: 0.8, glow: 0.08)
        accentMaterial = accent
        let rubber = Self.material(UIColor(hex: 0x111114), shine: 0.05)
        let carbon = Self.material(UIColor(hex: 0x1C1E26), shine: 0.9)
        let rimLight = Materials.glow(look.jersey)
        rimLightMaterial = rimLight
        legMaterial = LegKit.material(for: look)
        paletteMaterial = RiderModel.levels != nil ? RiderModel.material(for: look) : nil

        root.addChildNode(body)
        body.simdScale = SIMD3(repeating: scale)
        // The authored model when it's in the bundle; otherwise the rider built here in code.
        if let palette = paletteMaterial, let dressed = RiderModel.dress(look.buildWorn, jersey: jersey, palette: palette) {
            buildAuthored(dressed)
        } else {
            buildCoded(rubber: rubber, carbon: carbon)
        }

        // The reserve light, across the small of the back where a rider behind sees it (robots only, set each frame).
        // The back lies 28° below level from the shoulders (0, 1.37, -0.27) and faces up and back; the bar sits on it
        // a third of the way down, lying flat on the jersey.
        let bar = SCNBox(width: 0.22, height: 0.03, length: 0.07, chamferRadius: 0.012)
        bar.materials = [reserveMaterial]
        reserveLight.geometry = bar
        let down = SIMD3<Float>(0, -sin(0.4887), cos(0.4887)), out = SIMD3<Float>(0, cos(0.4887), sin(0.4887))
        reserveLight.simdPosition = SIMD3<Float>(0, 1.37, -0.27) + down * 0.33 + out * 0.165
        reserveHome = reserveLight.simdPosition
        reserveLight.simdEulerAngles = SIMD3<Float>(0.4887, 0, 0)
        reserveLight.isHidden = true
        body.addChildNode(reserveLight)

        shadow.geometry = SCNPlane(width: 2.4, height: 2.0)   // (its picture's size: Tools/textures/make_rider_shadow.py)
        let shadowMat = Materials.unlit(RetroTextures.riderShadow)
        shadowMat.diffuse.mipFilter = .linear
        shadowMat.writesToDepthBuffer = false
        shadow.geometry?.materials = [shadowMat]
        castShadow(at: .zero, forward: SIMD3(0, 0, -1), up: SIMD3(0, 1, 0), lean: 0)
        shadow.renderingOrder = -1
        root.addChildNode(shadow)

        if let label { makeTag(label) }
        updateLegs()
        wearArmour()
    }

    // MARK: Armour

    /// The armour worn (a map skin's `attach`): each model on the node of the part it follows, in full and in its far
    /// and distant versions (nil without one), and the level showing (0 full, 1 far, 2 distant).
    private var armourNodes: [(near: SCNNode, far: SCNNode?, distant: SCNNode?)] = []
    private var armourWorn: [MapSkin.Part: String] = [:]
    private var armourHides = false
    private var gearWorn: [MapSkin.Gear: String] = [:]
    private var bikePaint: SIMD3<Float>?
    private var armourTints: [String: SIMD3<Float>] = [:]
    private var armourLevel = 0
    /// Under armour that stands in for the rider (`Look.hidesRider`): the slots of Bikar's rider (`RiderModel.Slot`)
    /// not drawn at each level, where the armour showing at that level covers them; and the bike alone, by level, drawn
    /// in place of the body and bike. Empty for every other rider.
    private var hiddenSlots: [Set<Int>] = []
    private var bikeOnly: [SCNGeometry?] = []
    /// The levels at which the skin's own bike (`Look.gear`) is drawn, so Bikar's isn't.
    private var ownBike: Set<Int> = []

    /// Puts on the look's armour (taking off what was worn): the helmet, torso, shoulders and forearms on the body
    /// (modelled in the rider's own frame), the thighs and shins on their bones (each in its own: base:rider's parts),
    /// tinted in the look's colours (`kit` the jersey, `accent`, `paint` the helmet, `skin`, `shorts` and `socks`),
    /// glowing where they glow.
    @MainActor private func wearArmour() {
        func lin(_ c: UIColor) -> SIMD3<Float> {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            c.getRed(&r, green: &g, blue: &b, alpha: &a)
            func f(_ x: CGFloat) -> Float { let v = Float(min(max(x, 0), 1)); return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return SIMD3(f(r), f(g), f(b))
        }
        let tints: [String: SIMD3<Float>] = ["kit": lin(look.jersey), "accent": lin(look.accent), "paint": lin(look.helmet ?? look.jersey),
                                             "skin": lin(look.skin), "shorts": lin(look.shorts), "socks": lin(look.socks)]
        // Worn again when the armour, what it stands in for or its colours change (a rider handed another's look).
        guard look.armour != armourWorn || look.hidesRider != armourHides || look.gear != gearWorn
                || (!look.armour.isEmpty && (tints != armourTints || (!look.gear.isEmpty && lin(look.bike) != bikePaint))) else { return }
        // Bikar's rider drawn again as it should be at the end, if this look or the last hides any of it.
        let refresh = look.hidesRider || armourHides
        defer { if refresh, !authored.isEmpty { show(detail) } }
        for n in armourNodes { n.near.removeFromParentNode(); n.far?.removeFromParentNode(); n.distant?.removeFromParentNode() }
        armourNodes = []
        helmetNeck?.removeFromParentNode()
        helmetNeck = nil
        armourWorn = look.armour
        armourHides = look.hidesRider
        armourTints = tints
        gearWorn = look.gear
        bikePaint = lin(look.bike)
        hiddenSlots = []
        ownBike = []
        guard !look.armour.isEmpty else { return }
        // What's fixed to the body is one mesh (two draws: lit and glowing) for the whole set, but for a helmet close to; each leg bone's its own.
        var groups: [(parent: SCNNode, near: [Piece], far: [Piece], distant: [Piece])] = []
        // The parts worn at each level (in full, far, distant): what covers Bikar's rider there.
        var worn: [Set<MapSkin.Part>] = [[], [], []]
        for (part, ref) in look.armour.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            let parent: SCNNode?
            switch part {
            case .helmet, .torso, .shoulderLeft, .shoulderRight, .forearmLeft, .forearmRight: parent = body
            case .thighLeft: parent = legs.first { $0.side < 0 }?.thigh
            case .thighRight: parent = legs.first { $0.side > 0 }?.thigh
            case .shinLeft: parent = legs.first { $0.side < 0 }?.shin
            case .shinRight: parent = legs.first { $0.side > 0 }?.shin
            }
            guard let parent, let model = ModelLibrary.model(ref) else { continue }
            worn[0].insert(part)
            // Close to, a helmet's on a node of its own at the neck, to turn with the head; further off it's one with the rest.
            let far = ModelLibrary.model(ref, .far), distant = ModelLibrary.model(ref, .distant), turns = part == .helmet && headsLevel
            if turns {
                let neck = SCNNode(), helmet = armourNode([(model, nil)], tints: tints)
                neck.simdPosition = SIMD3(0, RiderPose.neck.x, RiderPose.neck.y)
                helmet.simdPosition = -neck.simdPosition
                neck.addChildNode(helmet)
                body.addChildNode(neck)
                helmetNeck = neck
                armourNodes.append((helmet, nil, nil))
                if far == nil, distant == nil { continue }
            }
            var k = -1
            for (i, g) in groups.enumerated() where g.parent === parent { k = i }
            if k < 0 {
                groups.append((parent, [], [], []))
                k = groups.count - 1
            }
            // (What's on the body goes down on the drops with it.)
            let goes = parent === body ? part : nil
            if !turns { groups[k].near.append((model, goes)) }
            if let far { groups[k].far.append((far, goes)); worn[1].insert(part) }
            if let distant { groups[k].distant.append((distant, goes)); worn[2].insert(part) }
        }
        func wear(_ near: SCNNode, _ far: SCNNode?, _ distant: SCNNode?, on parent: SCNNode) {
            for n in [near, far, distant] { if let n { parent.addChildNode(n) } }
            armourNodes.append((near, far, distant))
        }
        for g in groups {
            wear(armourNode(g.near, tints: tints), g.far.isEmpty ? nil : armourNode(g.far, tints: tints),
                 g.distant.isEmpty ? nil : armourNode(g.distant, tints: tints), on: g.parent)
        }
        // The skin's own bike and shoes, painted in its bike's colour: at each level with a version of the piece, in
        // place of Bikar's, wherever the armour covers the body.
        var geared: [Set<Int>] = [[], [], []]
        if look.hidesRider, !authored.isEmpty {
            var paints = tints
            paints["paint"] = bikePaint
            for (piece, ref) in look.gear.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                let slots: [RiderModel.Slot] = switch piece {
                case .bike: [.statics]
                case .wheel: [.rearWheel, .frontWheel]
                case .crank: [.crank]
                case .shoe: [.shoeL, .shoeR]
                }
                guard let near = ModelLibrary.model(ref), MapSkin.covers(worn[0]).contains(.body) else { continue }
                let lighter = [ModelLibrary.model(ref, .far), ModelLibrary.model(ref, .distant)].enumerated().map { i, m in
                    MapSkin.covers(worn[i + 1]).contains(.body) ? m : nil
                }
                for slot in slots {
                    guard slot.rawValue < parts.count else { continue }
                    wear(armourNode([(near, nil)], tints: paints), lighter[0].map { armourNode([($0, nil)], tints: paints) },
                         lighter[1].map { armourNode([($0, nil)], tints: paints) }, on: parts[slot.rawValue])
                    for level in 0..<3 where level == 0 || lighter[level - 1] != nil {
                        if slot == .statics { ownBike.insert(level) } else { geared[level].insert(slot.rawValue) }
                    }
                }
            }
        }
        showArmour(armourLevel)
        // Standing in for the rider: at each level, what the armour showing there covers isn't drawn (the body only
        // where the bike can be drawn on its own; never what the armour leaves bare).
        guard look.hidesRider, let palette = paletteMaterial, !authored.isEmpty else { return }
        if bikeOnly.isEmpty { bikeOnly = RiderModel.bikes(frame, palette: palette) }
        hiddenSlots = worn.enumerated().map { level, parts in
            let covered = MapSkin.covers(parts)
            var slots = geared[level]
            if covered.contains(.body), level < bikeOnly.count, bikeOnly[level] != nil { slots.insert(RiderModel.Slot.statics.rawValue) }
            if covered.contains(.thighLeft) { slots.insert(RiderModel.Slot.thighL.rawValue) }
            if covered.contains(.thighRight) { slots.insert(RiderModel.Slot.thighR.rawValue) }
            if covered.contains(.shinLeft) { slots.insert(RiderModel.Slot.shinL.rawValue) }
            if covered.contains(.shinRight) { slots.insert(RiderModel.Slot.shinR.rawValue) }
            return slots
        }
    }

    private typealias Piece = (model: ModelLibrary.Model, part: MapSkin.Part?)

    /// Pieces of armour on one part of the rider: their lit faces in their colours (lit as the rider is), their glowing
    /// ones unlit. A piece on the body (`part`) goes down on the drops with it (`RiderBones.armour`), by the rider's own shader.
    @MainActor private func armourNode(_ pieces: [Piece], tints: [String: SIMD3<Float>]) -> SCNNode {
        var lit = MeshData(), glowing = MeshData()
        var litGoes: [(at: SIMD3<Float>, turn: simd_quatf, arm: Float)] = [], glowGoes = litGoes
        for piece in pieces {
            var sink = ModelLibrary.Sink()
            piece.model.add(to: &sink, matrix_identity_float4x4, tints: tints)
            let before = (lit.positions.count, glowing.positions.count)
            for m in [sink.props, sink.animated, sink.windows, sink.boards] + sink.textured.keys.sorted().compactMap({ sink.textured[$0] }) where !m.isEmpty {
                var plain = m
                plain.uvs = Array(repeating: .zero, count: m.positions.count)
                lit.append(plain)
            }
            glowing.append(sink.glow)
            guard let part = piece.part else { continue }
            litGoes += lit.positions[before.0...].map { RiderBones.armour($0, on: part) }
            glowGoes += glowing.positions[before.1...].map { RiderBones.armour($0, on: part) }
        }
        func goes(_ g: SCNGeometry, _ m: SCNMaterial, _ mesh: MeshData, _ to: [(at: SIMD3<Float>, turn: simd_quatf, arm: Float)]) -> SCNGeometry {
            guard !to.isEmpty, to.count == mesh.positions.count else { return g }
            m.shaderModifiers = [.geometry: RiderPose.shader(tucks: false)]
            poseRow.ready(m)
            let ways = mesh.normals.count == to.count ? mesh.normals : Array(repeating: SIMD3(0, 1, 0), count: to.count)
            let out = SCNGeometry(sources: g.sources + RiderBones.sources(to, ways: ways), elements: g.elements)
            out.boundingBox = g.boundingBox
            return out
        }
        // Armour takes no textures: a face marked for a world projection (WorldSurfaces, its colour's alpha) is in its colour.
        for i in lit.colors.indices { lit.colors[i].w = 1 }
        let n = SCNNode()
        n.name = "armour"
        if let plain = lit.makeGeometry()?.geometry {
            let m = Self.material(.white, shine: 0.45), g = goes(plain, m, lit, litGoes)
            g.materials = [m]
            n.addChildNode(SCNNode(geometry: g))
        }
        if let plain = glowing.makeGeometry()?.geometry {
            let m = SCNMaterial(), g = goes(plain, m, glowing, glowGoes)
            m.lightingModel = .constant
            m.diffuse.contents = UIColor.white
            g.materials = [m]
            let glow = SCNNode(geometry: g)
            glow.castsShadow = false
            n.addChildNode(glow)
        }
        return n
    }

    /// The armour at a level of detail: in full, its far versions, or its distant ones (nothing, without them).
    private func showArmour(_ level: Int) {
        armourLevel = level
        for n in armourNodes {
            n.near.isHidden = level != 0
            n.far?.isHidden = level != 1
            n.distant?.isHidden = level != 2
        }
    }

    /// The authored rider (`RiderModel`): one node for body and bike, one per wheel, the crank and each leg piece,
    /// and the space helmet. They are the same nodes `update` and `updateLegs` move for the code-built rider, standing
    /// at the same joints, so everything that poses a rider is shared. Every level of detail hangs on these nodes in
    /// turn (`setCameraDistance`), in this rider's two materials: the jersey and the palette.
    @MainActor private func buildAuthored(_ dressed: [[SCNGeometry?]]) {
        authored = dressed
        // The jersey's pattern wraps round the body, and the cloth is open at the hem, collar and cuffs.
        jerseyMaterial.diffuse.wrapS = .repeat
        jerseyMaterial.isDoubleSided = true
        RiderModel.clothe(jerseyMaterial, plain: look.pixelArt)
        rearWheel.simdPosition = SIMD3(0, Self.wheelRadius, 0.5)
        frontWheel.simdPosition = SIMD3(0, Self.wheelRadius, -0.52)
        crank.simdPosition = Self.bottomBracket
        var nodes = [SCNNode(), rearWheel, frontWheel, crank]
        for side: Float in [-1, 1] {
            let leg = Leg(thigh: SCNNode(), shin: SCNNode(), shoe: SCNNode(), side: side)
            legs.append(leg)
            nodes += [leg.thigh, leg.shin, leg.shoe]
        }
        spaceHelmet.isHidden = true
        nodes.append(spaceHelmet)
        for (slot, node) in nodes.enumerated() {
            node.name = RiderModel.Slot(rawValue: slot).map { "\($0)" }
            node.geometry = node === spaceHelmet ? nil : dressed[0][slot]   // (`show` puts it on)
            body.addChildNode(node)
        }
        helmetShape = look.helmetWorn
        built = look.buildWorn
        frame = look.frame
        if let palette = paletteMaterial { helmets = RiderModel.helmets(built, frame, jersey: jerseyMaterial, palette: palette) }
        if let worn = helmets.first?[helmetShape] { nodes[RiderModel.Slot.statics.rawValue].geometry = worn }
        parts = nodes
        looks[.home] = dressed
        for m in [jerseyMaterial, paletteMaterial] {
            guard let m else { continue }
            var mods = m.shaderModifiers ?? [:]
            mods[.geometry] = RiderPose.shader(tucks: headsLevel) + RiderModel.ownShade(jersey: m === jerseyMaterial)
            m.shaderModifiers = mods
            poseRow.ready(m)
        }
        handPoseOver()
        RiderFinish.put(jersey: jerseyMaterial, palette: paletteMaterial)
        setFinish(1)
        if let palette = paletteMaterial { ordinary = RiderModel.ordinaryNear(built, jersey: jerseyMaterial, palette: palette) }
        if let palette = paletteMaterial, ordinary != nil { ordinaryHelmets = RiderModel.ordinaryHelmets(built, frame, jersey: jerseyMaterial, palette: palette) }
        if let palette = paletteMaterial {
            let m = RiderModel.bladeMaterial(palette)
            bladeMaterial = m
            addBlades(.home)
            for wheel in [rearWheel, frontWheel] {
                let n = SCNNode()
                n.name = "spokes"
                n.castsShadow = false   // (opened out, they'd throw a solid disc's)
                n.renderingOrder = CrowdLevels.barOrder + 1
                wheel.addChildNode(n)
                bladeNodes.append(n)
            }
            showBlades(.home)
        }
    }

    /// The rider in another build or on another bike (a pooled rider handed someone else's look).
    @MainActor private func rebuild(_ b: RiderBuild, _ f: BikeFrame) {
        guard b != built || f != frame, !authored.isEmpty, let palette = paletteMaterial,
              let dressed = RiderModel.dress(b, jersey: jerseyMaterial, palette: palette) else { return }
        built = b
        frame = f
        if !bikeOnly.isEmpty { bikeOnly = RiderModel.bikes(f, palette: palette) }
        authored = dressed
        looks[.home] = dressed
        helmets = RiderModel.helmets(b, f, jersey: jerseyMaterial, palette: palette)
        ordinary = RiderModel.ordinaryNear(b, jersey: jerseyMaterial, palette: palette)
        ordinaryHelmets = ordinary == nil ? [:] : RiderModel.ordinaryHelmets(b, f, jersey: jerseyMaterial, palette: palette)
        show(detail)
    }

    /// A world's wheels' spokes in this rider's material, if its near model has them on their own.
    @MainActor private func addBlades(_ r: Realm) {
        guard let m = bladeMaterial, let level = RiderModel.levels(for: r)?.first,
              let copy = level.blades?.copy() as? SCNGeometry else { return }
        copy.materials = [m]
        blades[r] = (copy, level.spokes)
    }

    /// The spokes of a world's wheels, at the near level; nothing on the lighter ones, whose wheels have their own or none.
    private func showBlades(_ r: Realm?) {
        // (A skin's own wheels have their own spokes.)
        let own = r == .home && hiddenSlots.first?.contains(RiderModel.Slot.rearWheel.rawValue) == true
        let g = detail == 0 && !own ? r.flatMap { blades[$0]?.geometry } : nil
        for n in bladeNodes where n.geometry !== g { n.geometry = g }
    }

    /// Opens the spokes out round the wheel by as far as they turn while a frame is shown.
    private func smearBlades(speed: Double) {
        guard detail == 0, let r = bladeRealm, let count = blades[r]?.count else { return }
        let s = RiderModel.smear(speed: speed, radius: Self.wheelRadius, spokes: count)
        guard abs(s - smear) > 0.002 || (s != smear && (s == 0 || s == .pi / Float(count))) else { return }
        smear = s
        bladeMaterial?.set("wSmear", SIMD4(s, 0, 0, 0))
    }
    /// The world whose wheels show: riding through a gate, the one before it.
    private var bladeRealm: Realm? {
        switch dressing {
        case .whole(let r): r
        case .split(let before, _, _, _): before
        }
    }

    /// Shows the level of detail for a camera this far away (metres): the full model close to, the light one in the
    /// pack, the lightest up the road, with some slack so a rider on a threshold doesn't flicker. A rider never told
    /// its distance (yours, the kit preview's, the podium's) stays at full detail. The same nodes carry every level,
    /// so only what's shown is ever posed. Render thread.
    func setCameraDistance(_ distance: Float) {
        // The sun's shadows end `sunShadowReach` from the camera: the ground shadow comes back over the last 15 m
        // before it.
        let reach = sunShadowReach
        let inside = min(max((reach - distance) / 15, 0), 1)
        if abs(inside - inSunShadows) > 0.02 || (inside != inSunShadows && (inside == 0 || inside == 1)) {
            inSunShadows = inside
            showBlob()
        }
        // The armour (a map skin's): in full close to, its far versions in the pack, nothing up the road.
        if !armourNodes.isEmpty {
            let level = RiderModel.detail(at: distance, current: armourLevel, ranges: detailRanges)
            if level != armourLevel { showArmour(level) }
        }
        guard !authored.isEmpty else { return }
        if ordinary != nil || RiderFinish.has(jerseyMaterial) {
            let near = Nearest.claims(self, root.isHidden ? .infinity : distance)
            if near != nearest {
                nearest = near
            }
            let most = near && ModelLibrary.prefersHi
            if most != fullest {
                fullest = most
                if ordinary != nil, detail == 0 { show(0) }
            }
            // The costly finish on the nearest alone, faded in and out over a third of a second as they come and go.
            let full = near ? min(max((14 - distance) / 5, 0), 1) : 0
            setFinish(finish + min(max(full - finish, -0.05), 0.05))
        }
        // In a gate both looks stay at the level they were cut at: it's a second or so.
        if case .split = dressing { return }
        let d = RiderModel.detail(at: distance, current: detail, ranges: detailRanges)
        guard d != detail else { return }
        detail = d
        show(d)
    }

    /// How much of `RiderFinish` shows on this rider (0–1): all of it on yours, which is never told its distance.
    private(set) var finish: Float = -1
    private func setFinish(_ v: Float) {
        let v = look.pixelArt ? 0 : v
        guard v != finish, RiderFinish.has(jerseyMaterial) else { return }
        finish = v
        RiderFinish.amount(jerseyMaterial, v)
        if let paletteMaterial { RiderFinish.amount(paletteMaterial, v) }
        for c in cut { RiderFinish.amount(c.jersey, v); RiderFinish.amount(c.palette, v) }
    }

    /// Whether this rider is the authored model (not the one built in code), and the level it's showing (0 near).
    var isAuthored: Bool { !authored.isEmpty }
    var shownDetail: Int { detail }

    /// The rider and bike built in code: what's drawn when the authored model isn't in the bundle.
    @MainActor private func buildCoded(rubber: SCNMaterial, carbon: SCNMaterial) {
        let jersey = jerseyMaterial, shorts = shortsMaterial, skin = skinMaterial, helmet = helmetMaterial, glasses = glassesMaterial
        let frame = frameMaterial, accent = accentMaterial, rimLight = rimLightMaterial

        // Wheels: tyre, deep rim, neon pinstripe, spokes, hub.
        for (node, z) in [(rearWheel, Float(0.5)), (frontWheel, Float(-0.52))] {
            node.simdPosition = SIMD3(0, Self.wheelRadius, z)
            let tyre = SCNNode(geometry: Self.torus(ring: CGFloat(Self.wheelRadius - 0.018), pipe: 0.019, material: rubber))
            tyre.eulerAngles.z = .pi / 2
            node.addChildNode(tyre)
            let rimGeo = SCNTube(innerRadius: 0.25, outerRadius: CGFloat(Self.wheelRadius - 0.034), height: 0.024)
            rimGeo.radialSegmentCount = 36
            rimGeo.materials = [carbon]
            let rim = SCNNode(geometry: rimGeo)
            rim.eulerAngles.z = .pi / 2
            node.addChildNode(rim)
            for x: Float in [-0.013, 0.013] {
                let stripe = SCNNode(geometry: Self.torus(ring: 0.275, pipe: 0.004, material: rimLight))
                stripe.eulerAngles.z = .pi / 2
                stripe.simdPosition = SIMD3(x, 0, 0)
                node.addChildNode(stripe)
            }
            for k in 0..<8 {
                let spoke = SCNNode(geometry: SCNCylinder(radius: 0.003, height: 0.5))
                spoke.geometry?.materials = [frame]
                spoke.eulerAngles.x = Float(k) * .pi / 8
                node.addChildNode(spoke)
            }
            let hub = SCNNode(geometry: SCNCylinder(radius: 0.022, height: 0.1))
            hub.geometry?.materials = [frame]
            hub.eulerAngles.z = .pi / 2
            node.addChildNode(hub)
            body.addChildNode(node)
        }

        // Frame.
        let bb = Self.bottomBracket
        let seatTop = SIMD3<Float>(0, 0.9, 0.22)
        let headTop = SIMD3<Float>(0, 0.86, -0.42)
        let headBottom = SIMD3<Float>(0, 0.750, -0.445)
        let downTop = headBottom + (headTop - headBottom) * 0.58
        let rear = SIMD3<Float>(0, Self.wheelRadius, 0.5)
        let front = SIMD3<Float>(0, Self.wheelRadius, -0.52)
        let tubes: [(SIMD3<Float>, SIMD3<Float>, CGFloat, SCNMaterial)] = [
            (bb, seatTop, 0.02, frame), (bb, downTop, 0.026, frame), (seatTop, headTop, 0.019, accent),
            (headBottom, headTop, 0.024, frame), (bb, rear, 0.014, frame), (seatTop + SIMD3(0, -0.04, 0.01), rear, 0.012, frame),
        ]
        for (a, b, r, m) in tubes { body.addChildNode(Self.limb(a, b, radius: r, material: m)) }
        for x: Float in [-0.045, 0.045] {
            body.addChildNode(Self.limb(headBottom + SIMD3(x, 0, 0), front + SIMD3(x, 0, 0), radius: 0.013, material: accent))
        }
        let seatpostTop = SIMD3<Float>(0, 0.98, 0.24)
        body.addChildNode(Self.limb(seatTop, seatpostTop, radius: 0.013, material: carbon))
        let saddle = SCNNode(geometry: TorsoKit.saddle.copy() as? SCNGeometry)
        saddle.geometry?.materials = [rubber]
        body.addChildNode(saddle)
        // Stem and drop bars.
        let stemEnd = SIMD3<Float>(0, 0.9, -0.54)
        body.addChildNode(Self.limb(headTop, stemEnd, radius: 0.015, material: carbon))
        body.addChildNode(Self.limb(stemEnd + SIMD3(-0.21, 0, 0), stemEnd + SIMD3(0.21, 0, 0), radius: 0.013, material: carbon))
        for x: Float in [-0.21, 0.21] {
            let hood = stemEnd + SIMD3(x, 0, 0)
            body.addChildNode(Self.limb(hood, hood + SIMD3(0, 0.02, -0.08), radius: 0.016, material: rubber))
            body.addChildNode(Self.limb(hood, hood + SIMD3(0, -0.12, -0.05), radius: 0.012, material: carbon))
            body.addChildNode(Self.limb(hood + SIMD3(0, -0.12, -0.05), hood + SIMD3(0, -0.15, 0.04), radius: 0.012, material: rubber))
        }

        // Cranks and chainring turn together; the pedals ride under the shoes.
        crank.simdPosition = bb
        let ring = SCNNode(geometry: SCNCylinder(radius: 0.105, height: 0.008))
        ring.geometry?.materials = [carbon]
        ring.eulerAngles.z = .pi / 2
        ring.simdPosition = SIMD3(0.06, 0, 0)
        crank.addChildNode(ring)
        for (side, dir) in [(Float(-1), Float(-1)), (Float(1), Float(1))] {
            let arm = SCNNode(geometry: SCNBox(width: 0.018, height: CGFloat(Self.crankLength), length: 0.03, chamferRadius: 0.008))
            arm.geometry?.materials = [carbon]
            arm.simdPosition = SIMD3(0.08 * side, dir * Self.crankLength / 2, 0)
            crank.addChildNode(arm)
        }
        body.addChildNode(crank)

        // Rider.
        let shoulder = TorsoKit.shoulder
        // Jersey and bib shorts in one shared mesh: the jersey takes the kit's pattern, the shorts the leg material, so
        // the seat of the shorts and the thighs are the same cloth.
        let torso = SCNNode(geometry: TorsoKit.mesh.copy() as? SCNGeometry)
        torso.geometry?.materials = [jersey, legMaterial]
        body.addChildNode(torso)
        // Neck: from the trapezius up and forward to the base of the skull.
        let skullBase = BodyKit.headCentre + BodyKit.skullBaseOffset
        let neckFoot = shoulder + SIMD3(0, 0.055, -0.045)
        let neckGeo = SCNCone(topRadius: 0.049, bottomRadius: 0.06, height: CGFloat(simd_length(skullBase - neckFoot) + 0.04))
        neckGeo.radialSegmentCount = 14
        neckGeo.materials = [skin]
        let neck = SCNNode(geometry: neckGeo)
        neck.simdPosition = (neckFoot + skullBase) / 2
        neck.simdOrientation = simd_quatf(from: SIMD3(0, 1, 0), to: simd_normalize(skullBase - neckFoot))
        body.addChildNode(neck)
        // Head: skull with brow, cheekbones and jaw, a nose and ears, a vented helmet over it, wrap-around glasses.
        // Tilted back a little so the rider looks up the road from the drops.
        let head = SCNNode()
        head.simdPosition = BodyKit.headCentre
        head.eulerAngles.x = BodyKit.headTilt
        body.addChildNode(head)
        head.addChildNode(Self.legPiece(BodyKit.skull, skin))
        head.addChildNode(Self.legPiece(BodyKit.nose, skin))
        for x: Float in [-1, 1] {
            let ear = SCNNode(geometry: Self.sphere(0.013, skin))
            ear.simdPosition = SIMD3(x * 0.073, -0.014, 0.022)
            ear.simdScale = SIMD3(0.45, 1.25, 0.9)
            head.addChildNode(ear)
        }
        head.addChildNode(Self.legPiece(BodyKit.hair, hairMaterial))
        head.addChildNode(Self.legPiece(BodyKit.helmet, helmet))
        head.addChildNode(Self.legPiece(BodyKit.vents, glasses))
        shades.geometry = BodyKit.glasses.copy() as? SCNGeometry
        shades.geometry?.materials = [look.robot ? visorMaterial : glasses]
        head.addChildNode(shades)

        for side: Float in [-1, 1] {
            // Arms in two bones, elbows bent and dropped as they are on the hoods: shoulder joint under the deltoid,
            // two-bone IK to the hand, the forearm ending in a glove over the hood.
            let sh = shoulder + SIMD3(BodyKit.shoulderX * side, -0.018, 0.008)
            let hood = stemEnd + SIMD3(0.2 * side, 0.03, -0.05)
            let wrist = hood + SIMD3(0, 0.03, 0.035)
            let toHand = wrist - sh
            let reach = max(simd_length(toHand), 0.001)
            let dir = toHand / reach
            let lu = BodyKit.upperArm, lf = BodyKit.forearm
            let dist = min(max(reach, abs(lu - lf) + 0.01), lu + lf - 0.004)
            let along = (lu * lu - lf * lf + dist * dist) / (2 * dist)
            let lift = sqrt(max(lu * lu - along * along, 0))
            var b0 = SIMD3<Float>(0.3 * side, -0.55, 0.75)
            b0 -= dir * simd_dot(b0, dir)
            let bend = simd_normalize(b0)
            let elbow = sh + dir * along + bend * lift
            let hinge = simd_cross(dir, bend)
            let upperT = Self.bone(sh, elbow, hinge: hinge), foreT = Self.bone(elbow, sh + dir * dist, hinge: hinge)
            let sleeve = Self.legPiece(BodyKit.sleeve, jersey)
            sleeve.simdTransform = upperT
            body.addChildNode(sleeve)
            let upper = Self.legPiece(BodyKit.upperArmBare, skin)
            upper.simdTransform = upperT
            body.addChildNode(upper)
            let fore = Self.legPiece(BodyKit.forearmMesh, skin)
            fore.simdTransform = foreT
            body.addChildNode(fore)
            // The hand: a wedge from the wrist over the hood, fingers curling down round it.
            let glove = SCNNode(geometry: SCNBox(width: 0.046, height: 0.03, length: 0.095, chamferRadius: 0.013))
            glove.geometry?.materials = [shorts]
            glove.simdPosition = (wrist + hood) / 2 + SIMD3(0, 0.012, -0.02)
            glove.simdOrientation = simd_quatf(from: SIMD3(0, 0, -1), to: simd_normalize(hood + SIMD3(0, -0.02, -0.03) - wrist))
            body.addChildNode(glove)

            // Shared leg meshes (one per side, so the inner thigh and calf bulge the right way), each copied so the
            // rider's own leg material can go on it. Placed every frame by `updateLegs`.
            let meshes = LegKit.meshes[side > 0 ? 1 : 0]
            let thigh = Self.legPiece(meshes.thigh, legMaterial)
            let shin = Self.legPiece(meshes.shin, legMaterial)
            let shoe = Self.legPiece(meshes.shoe, legMaterial)
            body.addChildNode(thigh)
            body.addChildNode(shin)
            body.addChildNode(shoe)
            legs.append(Leg(thigh: thigh, shin: shin, shoe: shoe, side: side))
        }

        flattenStaticParts(head: head)
        buildSpaceHelmet(head: head)
    }

    @MainActor private func buildSpaceHelmet(head: SCNNode) {
        let shell = SCNMaterial()
        shell.lightingModel = .blinn
        shell.diffuse.contents = UIColor(hex: 0xEEF0F4)
        shell.specular.contents = UIColor(white: 0.6, alpha: 1)
        shell.shininess = 0.7
        let visor = SCNMaterial()
        visor.lightingModel = .blinn
        visor.diffuse.contents = UIColor(hex: 0x14161E)
        visor.specular.contents = UIColor(white: 1, alpha: 1)
        visor.shininess = 1
        visor.emission.contents = UIColor(hex: 0x2A3C66)
        visor.emission.intensity = 0.25
        let dome = SCNSphere(radius: 0.19)
        dome.segmentCount = 28
        dome.materials = [shell]
        spaceHelmet.addChildNode(SCNNode(geometry: dome))
        // The visor: a dark, glossy cap over the face, standing just proud of the shell.
        let v = SCNSphere(radius: 0.17)
        v.segmentCount = 28
        v.materials = [visor]
        let vn = SCNNode(geometry: v)
        vn.simdPosition = SIMD3(0, 0.0, -0.05)
        vn.simdScale = SIMD3(0.92, 0.72, 0.85)
        spaceHelmet.addChildNode(vn)
        // The neck ring that seals it to the suit.
        let ring = SCNTorus(ringRadius: 0.11, pipeRadius: 0.028)
        ring.materials = [shell]
        let rn = SCNNode(geometry: ring)
        rn.simdPosition = SIMD3(0, -0.17, 0.03)
        rn.eulerAngles.x = 0.35
        spaceHelmet.addChildNode(rn)
        spaceHelmet.simdTransform = head.simdTransform
        spaceHelmet.isHidden = true
        body.addChildNode(spaceHelmet)
        for m in [shell, visor] { helmetShine.append(m) }
    }

    /// Puts on (or takes off) the space helmet: dresses the rider for Mars, or home. Safe from the render thread.
    func setSpaceHelmet(_ on: Bool) {
        setDressing(.whole(on ? .mars : .home))
    }

    // MARK: Worlds

    /// What a rider is dressed in: one world's look, or two cut at a warp gate's plane (`plane`: dot(xyz, p) + w is
    /// positive past it), the cut edge lit in `glow` (linear).
    enum Dressing: Equatable {
        case whole(Realm)
        case split(before: Realm, after: Realm, plane: SIMD4<Float>, glow: SIMD3<Float>)
    }

    /// Gets the rider ready to ride into other worlds: each world's model in this rider's materials, the jersey and
    /// palette cut at a plane (for the gate itself), and the nodes the second look hangs on. The ghost nodes are empty
    /// until a gate, so a rider outside one costs no more to draw. Main thread, before the ride is shown.
    @MainActor func dress(for realms: Set<Realm>) {
        guard let palette = paletteMaterial, !authored.isEmpty, WarpGateRig.enabled else { return }
        var added = false
        for r in realms where r != .home && looks[r] == nil {
            guard let set = RiderModel.dress(r, jersey: jerseyMaterial, palette: palette) else { continue }
            looks[r] = set
            if RiderModel.hasOwnModel(r) { ownModel.insert(r) }
            addBlades(r)
            added = true
        }
        guard added else { return }
        // The worlds' own paints (the suit, the neon panels) go on the palette once their files have been read.
        RiderModel.paint(palette, for: look)
        guard cut.isEmpty else { return }
        func cutting(_ m: SCNMaterial) -> SCNMaterial {
            let c = m.copy() as! SCNMaterial
            var mods = c.shaderModifiers ?? [:]
            mods[.surface] = Self.cutShader
            c.shaderModifiers = mods
            c.set("gPlane", SIMD4(0, 0, 0, 1))
            c.set("gGlow", SIMD4(0, 0, 0, 0))
            poseRow.ready(c)
            if RiderFinish.has(c) { RiderFinish.amount(c, max(finish, 0)) }
            return c
        }
        cut = [(cutting(jerseyMaterial), cutting(palette)), (cutting(jerseyMaterial), cutting(palette))]
        ghosts = parts.map { part in
            let g = SCNNode()
            g.name = "ghost"
            part.addChildNode(g)
            return g
        }
    }

    /// Dresses the rider for a world, or for both sides of a gate they're riding through. Only what changes is
    /// touched; the same dressing twice does nothing. Render thread.
    func setDressing(_ d: Dressing) {
        guard d != dressing else { return }
        let old = dressing
        dressing = d
        guard !authored.isEmpty else {
            // The code-built rider has one look, and the space helmet on Mars (it changes where the gate is).
            let r: Realm
            switch d {
            case let .whole(x): r = x
            case let .split(_, after, _, _): r = after
            }
            spaceHelmet.isHidden = r != .mars
            shades.isHidden = r == .mars
            return
        }
        defer { handPoseOver() }
        if case let .split(b, a, _, _) = old {
            recut(b, cutLevel, to: nil)
            recut(a, cutLevel, to: nil)
            for g in ghosts { g.geometry = nil }
        }
        switch d {
        case .whole:
            show(detail)
        case let .split(b, a, plane, glow):
            guard cut.count == 2, ghosts.count == parts.count, looks[b] != nil, looks[a] != nil else {
                dressing = .whole(a)
                show(detail)
                return
            }
            // The cut materials take the rider's colours as they are now (a race jersey, a pool rider re-dressed).
            for c in cut {
                c.jersey.diffuse.contents = jerseyMaterial.diffuse.contents
                c.jersey.diffuse.intensity = jerseyMaterial.diffuse.intensity
                c.jersey.emission.contents = jerseyMaterial.emission.contents
                c.jersey.emission.intensity = jerseyMaterial.emission.intensity
                if let p = paletteMaterial {
                    c.palette.diffuse.contents = p.diffuse.contents
                    c.palette.diffuse.intensity = p.diffuse.intensity
                    c.palette.specular.contents = p.specular.contents
                    c.palette.emission.contents = p.emission.contents
                }
            }
            let g = SIMD4(glow, 0)
            for (k, c) in cut.enumerated() {
                let pl = k == 0 ? -plane : plane
                c.jersey.set("gPlane", pl)
                c.palette.set("gPlane", pl)
                c.jersey.set("gGlow", g)
                c.palette.set("gGlow", g)
            }
            cutLevel = detail
            recut(b, detail, to: 0)
            recut(a, detail, to: 1)
            spaceHelmet.isHidden = false
            for (slot, node) in parts.enumerated() {
                node.geometry = geometry(b, detail, slot)
                ghosts[slot].geometry = geometry(a, detail, slot)
            }
        }
    }

    /// The parts of the look showing, at a level of detail. Under armour that stands in for the rider, at home, what the
    /// armour covers at that level isn't drawn: the body and bike become the bike alone, a covered thigh or shin nothing.
    private func show(_ level: Int) {
        guard case let .whole(r) = dressing else { return }
        spaceHelmet.isHidden = false
        lamps.isHidden = r == .neon
        poolHolder.isHidden = r == .neon
        showBlades(r)
        let hidden = r == .home && level < hiddenSlots.count ? hiddenSlots[level] : []
        for (slot, node) in parts.enumerated() {
            if hidden.contains(slot) {
                node.geometry = slot == RiderModel.Slot.statics.rawValue && level < bikeOnly.count && !ownBike.contains(level) ? bikeOnly[level] : nil
            } else {
                node.geometry = geometry(r, level, slot)
            }
        }
    }

    /// One part of a world's look (the space helmet only on Mars without a model of its own).
    private func geometry(_ r: Realm, _ level: Int, _ slot: Int) -> SCNGeometry? {
        let set = looks[r] ?? authored
        guard level < set.count, slot < set[level].count else { return nil }
        if slot < parts.count, parts[slot] === spaceHelmet { return r == .mars && !ownModel.contains(.mars) ? set[level][slot] : nil }
        // At home, the body and bike in the helmet worn.
        let statics = r == .home && slot == RiderModel.Slot.statics.rawValue
        if r == .home, level == 0, !fullest, case .whole = dressing, let ordinary {
            return (statics ? ordinaryHelmets[helmetShape] : nil) ?? ordinary[slot]
        }
        return (statics && level < helmets.count ? helmets[level][helmetShape] : nil) ?? set[level][slot]
    }

    /// Puts a world's parts at one level in the cut materials (`k`: 0 before the plane, 1 past it), or back in the
    /// rider's own (nil).
    private func recut(_ r: Realm, _ level: Int, to k: Int?) {
        guard let set = looks[r], level < set.count, cut.count == 2, let palette = paletteMaterial else { return }
        var seen = Set<ObjectIdentifier>()
        let worn = r == .home && level < helmets.count ? helmets[level].values.map(Optional.some) : []
        for case let g? in set[level] + worn where seen.insert(ObjectIdentifier(g)).inserted {
            g.materials = g.materials.map { m in
                let isJersey = m === jerseyMaterial || m === cut[0].jersey || m === cut[1].jersey
                let isPalette = m === palette || m === cut[0].palette || m === cut[1].palette
                if isJersey { return k.map { cut[$0].jersey } ?? jerseyMaterial }
                if isPalette { return k.map { cut[$0].palette } ?? palette }
                return m
            }
        }
    }

    /// The cut at a gate: everything on the wrong side of the plane isn't drawn, and the cut edge glows, so a rider
    /// half way through is one look behind and the other in front, with a line of light where they meet.
    static let cutShader = """
    #pragma arguments
    float4 gPlane;
    float4 gGlow;
    #pragma body
    float3 gp = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
    float gd = dot(gPlane.xyz, gp) + gPlane.w;
    if (gd < 0.0) { discard_fragment(); }
    _surface.emission.rgb += gGlow.rgb * (1.0 - smoothstep(0.0, 0.045, gd));
    """

    /// Fewer draw calls: a rider is built from about 80 small nodes (tubes, spokes, limbs, the parts of the head),
    /// which SceneKit would draw one by one. Everything that never moves relative to the bike becomes one node, and
    /// each wheel and the crank one node each, leaving one draw per material instead of one per part. The materials
    /// are shared with the merged geometry, so `setLook` and `setJersey` still re-dress the rider.
    @MainActor private func flattenStaticParts(head: SCNNode) {
        // The glasses change material (a robot's visor), so they stay a node of their own, where the head put them.
        let glasses = shades.simdTransform
        shades.removeFromParentNode()
        shades.simdTransform = head.simdTransform * glasses
        var moving = Set<ObjectIdentifier>([ObjectIdentifier(rearWheel), ObjectIdentifier(frontWheel), ObjectIdentifier(crank)])
        for leg in legs { for n in [leg.thigh, leg.shin, leg.shoe] { moving.insert(ObjectIdentifier(n)) } }
        let statics = SCNNode()
        for child in body.childNodes where !moving.contains(ObjectIdentifier(child)) {
            child.removeFromParentNode()
            statics.addChildNode(child)
        }
        body.addChildNode(Self.flattened(statics))
        body.addChildNode(shades)
        for spinner in [rearWheel, frontWheel, crank] {
            let parts = SCNNode()
            for child in spinner.childNodes {
                child.removeFromParentNode()
                parts.addChildNode(child)
            }
            spinner.addChildNode(Self.flattened(parts))
        }
    }

    /// The parts under `node` as one geometry in `node`'s space: one element per material (so one draw per material),
    /// using the original, shared materials so `setLook` still re-dresses it. (SceneKit's `flattenedClone` returns an
    /// empty geometry here.) Reads float vertex, normal and texture-coordinate sources and triangle or strip elements.
    /// SceneKit's built-in shapes keep a unit-sized template mesh and size it as they draw, so `templateToReal` sizes
    /// those first.
    @MainActor static func flattened(_ node: SCNNode) -> SCNNode {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var order: [ObjectIdentifier] = []
        var materials: [ObjectIdentifier: SCNMaterial] = [:]
        var triangles: [ObjectIdentifier: [UInt32]] = [:]

        func floats(_ src: SCNGeometrySource, _ i: Int, _ n: Int) -> [Float] {
            let base = src.dataOffset + i * src.dataStride
            return src.data.withUnsafeBytes { raw in
                (0..<n).map { k in raw.loadUnaligned(fromByteOffset: base + k * src.bytesPerComponent, as: Float.self) }
            }
        }
        func indices(_ e: SCNGeometryElement) -> [Int] {
            let count: Int
            switch e.primitiveType {
            case .triangles: count = e.primitiveCount * 3
            case .triangleStrip: count = e.primitiveCount + 2
            default: return []
            }
            let all: [Int] = e.data.withUnsafeBytes { raw in
                (0..<count).map { k in
                    switch e.bytesPerIndex {
                    case 1: Int(raw.load(fromByteOffset: k, as: UInt8.self))
                    case 2: Int(raw.loadUnaligned(fromByteOffset: k * 2, as: UInt16.self))
                    default: Int(raw.loadUnaligned(fromByteOffset: k * 4, as: UInt32.self))
                    }
                }
            }
            guard e.primitiveType == .triangleStrip else { return all }
            var out: [Int] = []
            for k in 0..<max(all.count - 2, 0) {
                let (a, b, c) = (all[k], all[k + 1], all[k + 2])
                guard a != b, b != c, a != c else { continue }
                out += k % 2 == 0 ? [a, b, c] : [b, a, c]
            }
            return out
        }

        node.enumerateHierarchy { part, _ in
            guard part !== node, let g = part.geometry,
                  let vs = g.sources(for: .vertex).first, vs.usesFloatComponents, vs.bytesPerComponent == 4 else { return }
            let t = part.simdConvertTransform(matrix_identity_float4x4, to: node)
            let m3 = simd_float3x3(SIMD3(t.columns.0.x, t.columns.0.y, t.columns.0.z), SIMD3(t.columns.1.x, t.columns.1.y, t.columns.1.z),
                                   SIMD3(t.columns.2.x, t.columns.2.y, t.columns.2.z))
            let normalMatrix = m3.inverse.transpose
            let ns = g.sources(for: .normal).first.flatMap { $0.usesFloatComponents && $0.bytesPerComponent == 4 ? $0 : nil }
            let ts = g.sources(for: .texcoord).first.flatMap { $0.usesFloatComponents && $0.bytesPerComponent == 4 ? $0 : nil }
            let base = UInt32(positions.count)
            let shape = Shape(g)
            for i in 0..<vs.vectorCount {
                let raw = floats(vs, i, 3)
                let rawN = ns.map { i < $0.vectorCount ? floats($0, i, 3) : [0, 1, 0] } ?? [0, 1, 0]
                let (p, n) = shape.real(SIMD3(raw[0], raw[1], raw[2]), SIMD3(rawN[0], rawN[1], rawN[2]))
                let w = t * SIMD4(p, 1)
                positions.append(SIMD3(w.x, w.y, w.z))
                if ns != nil {
                    let r = normalMatrix * n
                    normals.append(simd_length(r) > 0 ? simd_normalize(r) : SIMD3(0, 1, 0))
                } else {
                    normals.append(SIMD3(0, 1, 0))
                }
                if let ts, i < ts.vectorCount {
                    let uv = floats(ts, i, 2)
                    uvs.append(SIMD2(uv[0], uv[1]))
                } else {
                    uvs.append(.zero)
                }
            }
            guard !g.materials.isEmpty else { return }
            for (k, e) in g.elements.enumerated() {
                let mat = g.materials[k % g.materials.count]
                let id = ObjectIdentifier(mat)
                if materials[id] == nil { materials[id] = mat; order.append(id) }
                triangles[id, default: []] += indices(e).map { base + UInt32($0) }
            }
        }

        let sources = [SCNGeometrySource(vertices: positions.map { SCNVector3($0) }),
                       SCNGeometrySource(normals: normals.map { SCNVector3($0) }),
                       SCNGeometrySource(textureCoordinates: uvs.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })]
        let elements = order.map { SCNGeometryElement(indices: triangles[$0] ?? [], primitiveType: .triangles) }
        let geometry = SCNGeometry(sources: sources, elements: elements)
        geometry.materials = order.compactMap { materials[$0] }
        return SCNNode(geometry: geometry)
    }

    /// Maps a built-in shape's template vertex (and normal) to the shape at its real size. Custom meshes pass through.
    private struct Shape {
        enum Kind { case mesh, scale(SIMD3<Float>), torus(ring: Float, pipe: Float, ring0: Float, pipe0: Float),
                    tube(inner: Float, outer: Float, height: Float, inner0: Float, outer0: Float, height0: Float),
                    cone(top: Float, bottom: Float, height: Float, top0: Float, bottom0: Float, height0: Float),
                    capsule(radius: Float, height: Float, radius0: Float, height0: Float) }
        let kind: Kind

        @MainActor init(_ g: SCNGeometry) {
            // The template's own size, from its vertices.
            var lo = SIMD3<Float>(repeating: .infinity), hi = -lo, minR: Float = .infinity, topR: Float = 0, botR: Float = 0
            if let vs = g.sources(for: .vertex).first {
                vs.data.withUnsafeBytes { raw in
                    for i in 0..<vs.vectorCount {
                        let o = vs.dataOffset + i * vs.dataStride
                        let p = SIMD3(raw.loadUnaligned(fromByteOffset: o, as: Float.self), raw.loadUnaligned(fromByteOffset: o + 4, as: Float.self),
                                      raw.loadUnaligned(fromByteOffset: o + 8, as: Float.self))
                        lo = simd_min(lo, p); hi = simd_max(hi, p)
                        minR = min(minR, simd_length(SIMD2(p.x, p.z)))
                    }
                    for i in 0..<vs.vectorCount {
                        let o = vs.dataOffset + i * vs.dataStride
                        let p = SIMD3(raw.loadUnaligned(fromByteOffset: o, as: Float.self), raw.loadUnaligned(fromByteOffset: o + 4, as: Float.self),
                                      raw.loadUnaligned(fromByteOffset: o + 8, as: Float.self))
                        let r = simd_length(SIMD2(p.x, p.z))
                        if p.y > hi.y - 1e-4 { topR = max(topR, r) }
                        if p.y < lo.y + 1e-4 { botR = max(botR, r) }
                    }
                }
            }
            let size = simd_max(hi - lo, SIMD3(repeating: 1e-6))
            switch g {
            case let b as SCNBox:
                kind = .scale(SIMD3(Float(b.width), Float(b.height), Float(b.length)) / size)
            case let c as SCNCylinder:
                kind = .scale(SIMD3(Float(c.radius) * 2, Float(c.height), Float(c.radius) * 2) / size)
            case let sph as SCNSphere:
                kind = .scale(SIMD3(repeating: Float(sph.radius) * 2) / size)
            case let t as SCNTorus:
                kind = .torus(ring: Float(t.ringRadius), pipe: Float(t.pipeRadius), ring0: (size.x - size.y) / 2, pipe0: size.y / 2)
            case let t as SCNTube:
                kind = .tube(inner: Float(t.innerRadius), outer: Float(t.outerRadius), height: Float(t.height),
                             inner0: minR, outer0: size.x / 2, height0: size.y)
            case let c as SCNCone:
                kind = .cone(top: Float(c.topRadius), bottom: Float(c.bottomRadius), height: Float(c.height), top0: topR, bottom0: botR, height0: size.y)
            case let c as SCNCapsule:
                kind = .capsule(radius: Float(c.capRadius), height: Float(c.height), radius0: size.x / 2, height0: size.y)
            default:
                kind = .mesh
            }
        }

        func real(_ p: SIMD3<Float>, _ n: SIMD3<Float>) -> (SIMD3<Float>, SIMD3<Float>) {
            switch kind {
            case .mesh:
                return (p, n)
            case .scale(let k):
                return (p * k, simd_normalize(n / k))
            case .torus(let ring, let pipe, let ring0, let pipe0):
                // About the ring: the pipe's offset scales with the pipe, the ring with the ring.
                let r = simd_length(SIMD2(p.x, p.z))
                guard r > 1e-6, pipe0 > 1e-6 else { return (p, n) }
                let k = pipe / pipe0
                let rr = ring + (r - ring0) * k
                return (SIMD3(p.x / r * rr, p.y * k, p.z / r * rr), n)
            case .tube(let inner, let outer, let height, let inner0, let outer0, let height0):
                let r = simd_length(SIMD2(p.x, p.z))
                let y = p.y * height / max(height0, 1e-6)
                guard r > 1e-6 else { return (SIMD3(p.x, y, p.z), n) }
                let f = outer0 - inner0 > 1e-6 ? (r - inner0) / (outer0 - inner0) : 1
                let rr = inner + f * (outer - inner)
                return (SIMD3(p.x / r * rr, y, p.z / r * rr), n)
            case .cone(let top, let bottom, let height, let top0, let bottom0, let height0):
                let h0 = max(height0, 1e-6)
                let f = p.y / h0 + 0.5
                let r = simd_length(SIMD2(p.x, p.z))
                let r0 = bottom0 + (top0 - bottom0) * f
                let rr = r0 > 1e-6 ? r / r0 * (bottom + (top - bottom) * f) : 0
                let y = p.y * height / h0
                guard r > 1e-6 else { return (SIMD3(0, y, 0), n) }
                return (SIMD3(p.x / r * rr, y, p.z / r * rr), n)
            case .capsule(let radius, let height, let radius0, let height0):
                // The straight middle stretches; the hemispherical caps keep their shape at any radius.
                let k = radius / max(radius0, 1e-6)
                let mid0 = max(height0 / 2 - radius0, 0), mid = max(height / 2 - radius, 0)
                let ay = abs(p.y)
                let y: Float = ay <= mid0 ? (mid0 > 1e-6 ? p.y / mid0 * mid : 0) : (p.y < 0 ? -1 : 1) * (mid + (ay - mid0) * k)
                return (SIMD3(p.x * k, y, p.z * k), n)
            }
        }
    }

    /// Front and rear lights for riding in the dark, and (for opponents) a pool of light on the road ahead.
    @MainActor func addLights(night: Float, pool: Bool) {
        guard night > 0.3 else { return }
        let front = SCNNode(geometry: SCNBox(width: 0.07, height: 0.05, length: 0.04, chamferRadius: 0.01))
        let fm = SCNMaterial()
        fm.lightingModel = .constant
        fm.diffuse.contents = UIColor.white
        fm.emission.contents = UIColor(white: 1, alpha: 1)
        fm.emission.intensity = 1.6
        front.geometry?.materials = [fm]
        front.simdPosition = SIMD3(0, 0.86, -0.6)
        lamps.addChildNode(front)
        let rear = SCNNode(geometry: SCNBox(width: 0.045, height: 0.06, length: 0.02, chamferRadius: 0.008))
        let rm = SCNMaterial()
        rm.lightingModel = .constant
        rm.diffuse.contents = UIColor(hex: 0xFF1A2A)
        rm.emission.contents = UIColor(hex: 0xFF1A2A)
        rm.emission.intensity = 1.8
        rear.geometry?.materials = [rm]
        rear.simdPosition = SIMD3(0, 0.82, 0.36)
        lamps.addChildNode(rear)
        body.addChildNode(lamps)
        lamps.isHidden = dressing == .whole(.neon)
        rear.runAction(.repeatForever(.sequence([.fadeOpacity(to: 0.25, duration: 0.35), .fadeOpacity(to: 1, duration: 0.05), .wait(duration: 0.3)])))
        if pool {
            let plane = SCNPlane(width: 3.2, height: 7)
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = RetroTextures.lightPool
            // (Dimmed by its colour: a multiply's intensity goes towards white, not black.)
            let head = WorldShaders.night.head, k = CGFloat(WorldShaders.night.pool) * CGFloat(night) / 255
            m.multiply.contents = UIColor(red: CGFloat(head >> 16 & 255) * k, green: CGFloat(head >> 8 & 255) * k, blue: CGFloat(head & 255) * k, alpha: 1)
            m.blendMode = .add
            m.writesToDepthBuffer = false
            plane.materials = [m]
            let node = SCNNode(geometry: plane)
            node.eulerAngles.x = -.pi / 2
            node.simdPosition = SIMD3(0, 0.07, -4.2)
            poolHolder.isHidden = lamps.isHidden
            poolHolder.addChildNode(node)
            root.addChildNode(poolHolder)
            lightPool = node
        }
    }

    /// Where the pool of light ahead reaches, in metres along the road in front of the rider: its near and far ends.
    static let poolReach: (near: Double, far: Double) = (0.7, 7.7)

    /// Whether the rider throws a pool of light that's showing (`layPool` is worth calling).
    var poolShown: Bool { !root.isHidden && !poolHolder.isHidden && lightPool.map { !$0.isHidden } == true }

    /// Lays the pool of light on the road ahead, from `near` to `far` (the road's surface under its two ends, in the
    /// rider's lane: `poolReach`). Laid flat at the slope under the wheels, its far end would sink into the road where
    /// a climb steepens ahead, and stand in the air where it eases.
    func layPool(near: SIMD3<Float>, far: SIMD3<Float>) {
        guard let pool = lightPool else { return }
        // (The lamp's over to the side with the bike.)
        let side = simd_cross(far - near, SIMD3(0, 1, 0)), wide = simd_length(side)
        let over = wide > 1e-4 ? side / wide * (-0.8 * scale * sin(cornerLean)) : .zero
        let near = near + over, far = far + over
        let along = far - near
        let length = simd_length(along)
        guard length > 0.1 else { return }
        let f = along / length
        var right = simd_cross(f, SIMD3(0, 1, 0))
        guard simd_length(right) > 1e-4 else { return }
        right = simd_normalize(right)
        // The plane's frame: across it to the rider's right, up its picture along the road, its face up off the road.
        let up = simd_cross(right, f)
        pool.simdWorldOrientation = simd_quatf(simd_float3x3(columns: (right, f, up)))
        pool.simdWorldPosition = (near + far) / 2 + up * 0.07
        pool.simdScale = SIMD3(1, length / Float(Self.poolReach.far - Self.poolReach.near), 1)
    }

    /// Applies a material transform (the world's fog) to every lit material of the rider.
    @MainActor func eachLitMaterial(_ apply: (SCNMaterial) -> Void) {
        root.enumerateHierarchy { node, _ in
            for m in node.geometry?.materials ?? [] where m.lightingModel == .blinn { apply(m) }
        }
        // A robot wears its visor; keep the glasses ready in case `setLook` hands the node to a human.
        if look.robot { apply(glassesMaterial) }
        // The spokes' (not showing on a rider further off).
        if let bladeMaterial { apply(bladeMaterial) }
        // The looks cut at a warp gate, which are on the rider only while they ride through one.
        for c in cut { apply(c.jersey); apply(c.palette) }
    }

    /// Puts the rider in a race jersey (KOM polka dots, sprint green), or back in their own kit.
    @MainActor func setJersey(_ pattern: JerseyPattern?) {
        guard pattern != currentJersey else { return }
        currentJersey = pattern
        let contents = look.jerseyContents(pattern)
        jerseyMaterial.diffuse.contents = contents
        // SceneKit ignores alpha in an emission colour, so the glow is set with intensity.
        jerseyMaterial.emission.contents = contents is UIColor ? look.jersey : UIColor.white
        jerseyMaterial.emission.intensity = 0.05
    }

    /// Re-dresses this node as a different rider: kit colour, pattern and accent, helmet, skin, robot or human.
    /// Only material contents change, so a pool of riders can be handed from one rider to another.
    /// Shows a robot's reserve light in this colour (0xRRGGBB), or hides it. Cheap to call every frame.
    func setReserve(_ color: UInt32?) {
        guard color != reserveShown else { return }
        reserveShown = color
        reserveLight.isHidden = color == nil
        if let color {
            let c = UIColor(hex: color)
            reserveMaterial.diffuse.contents = c
            reserveMaterial.emission.contents = c
        }
    }

    @MainActor func setLook(_ look: Look) {
        self.look = look
        currentJersey = nil
        setFinish(max(finish, 0))
        // As a newly built rider: the pattern (if any) over the kit colour's glow.
        jerseyMaterial.diffuse.contents = look.jerseyContents()
        jerseyMaterial.diffuse.magnificationFilter = look.pixelArt ? .nearest : .linear
        if !authored.isEmpty { RiderModel.clothe(jerseyMaterial, plain: look.pixelArt) }
        jerseyMaterial.emission.contents = look.jersey
        jerseyMaterial.emission.intensity = 0.05
        if look.robot {
            Self.style(skinMaterial, Self.robotSkin, shine: 0.9, glow: 0.04)
        } else {
            Self.style(skinMaterial, look.skin, shine: 0.08)
        }
        Self.style(helmetMaterial, look.helmet ?? look.jersey.blended(with: .white, 0.35), shine: 0.55)
        Self.style(hairMaterial, look.robot ? Self.robotSkin : look.hair, shine: look.robot ? 0.9 : 0.2)
        Self.style(accentMaterial, look.jersey, shine: 0.8, glow: 0.08)
        Self.style(shortsMaterial, look.shorts, shine: 0.065)
        Self.style(frameMaterial, look.bike, shine: 0.8)
        rimLightMaterial.diffuse.contents = look.jersey
        rimLightMaterial.emission.contents = look.jersey
        if look.robot {
            let v = look.visor ?? UIColor(hex: 0xFF2E4D)
            visorMaterial.diffuse.contents = v
            visorMaterial.emission.contents = v
        }
        let visor = look.robot ? visorMaterial : glassesMaterial
        if shades.geometry?.firstMaterial !== visor { shades.geometry?.materials = [visor] }
        if !look.robot { setReserve(nil) }
        LegKit.paint(legMaterial, for: look)
        if let paletteMaterial { RiderModel.paint(paletteMaterial, for: look) }
        rebuild(look.buildWorn, look.frame)
        if look.helmetWorn != helmetShape {
            helmetShape = look.helmetWorn
            if !authored.isEmpty { show(detail) }
        }
        wearArmour()
    }

    /// Replaces the name tag over the rider's head; nil hides it.
    @MainActor func setLabel(_ image: UIImage?) {
        tagImage = image
        guard let image else {
            tag?.isHidden = true
            return
        }
        guard let tag, let plane = tag.geometry as? SCNPlane else {
            makeTag(image)
            return
        }
        plane.height = RetroTextures.labelHeight
        plane.width = plane.height * image.size.width / image.size.height
        plane.firstMaterial?.diffuse.contents = image
        tag.isHidden = false
    }

    /// The dark under the wheels. The camera rider's is there whatever the light and the graphics level; another's (`always`
    /// false) only where the sun's own shadow stands in for the drawn one near the camera, since a low sun throws that well clear of
    /// the wheels and they'd float. It inherits the grade of the road from the root.
    @MainActor func addTyreContact(always: Bool = true) {
        // (The blob's plane, sized to the tyres' marks.)
        guard let plane = shadow.geometry?.copy() as? SCNPlane else { return }
        plane.width = 0.8
        plane.height = 1.6
        let material = Materials.unlit(RetroTextures.tyreContact)
        material.diffuse.mipFilter = .linear
        material.writesToDepthBuffer = false
        plane.firstMaterial = material
        let contact = SCNNode(geometry: plane)
        contact.castsShadow = false
        contact.eulerAngles.x = -.pi / 2
        contact.simdPosition = SIMD3(0, 0.018, -0.01 * scale)
        contact.simdScale = SIMD3(repeating: scale)
        contact.renderingOrder = -2
        root.addChildNode(contact)
        if !always { passingContact = contact; showBlob() }
    }

    /// Casts the ground shadow away from the sun (or moon): long and faint when it's low, short and dark overhead.
    /// `sunShadow`: how much of the sun's own shadow the ride draws (0–1, `RiderLights.sunShadow`). Within its reach
    /// that shadow is the rider's, from the same sun as the buildings' and trees' beside it, so this one fades by as
    /// much there and stays beyond it (`setCameraDistance`), at night, and under a low or grey sky.
    /// `reach`: how far from the camera that shadow is drawn (`GraphicsProfile.Shadows.distance`).
    @MainActor public func setSun(_ dir: SIMD3<Float>, night: Float, sunShadow: Float = 0, reach: Float = RiderLights.shadowDistance) {
        let h = SIMD2(dir.x, dir.z)
        let len = simd_length(h)
        let away = len > 1e-3 ? -h / len : SIMD2(0, -1)
        let elev = max(dir.y, 0.05)
        // (No longer than that under the lowest sun, though a pole's is: at twice the length the bunch's would lie
        // right across the road, dark bars with nobody near them.)
        let stretch = min(len / elev, 3 + 0.6 * min(sunShadow * 4, 1))
        shadowThrow = away * stretch
        blobStrength = (0.75 - 0.35 * night) * (0.6 + 0.4 * min(elev * 2, 1))
        self.sunShadow = sunShadow
        // (A low sun's own shadow of a bike is a row of thin bars, broken over whatever it crosses: the drawn one comes up as
        // the sun sinks, then stands in for it.)
        lowSun = min(sunShadow * 4, 1) * min(max((0.36 - elev) / 0.15, 0), 1)
        throwLow(lowSun >= 1 || (throwsLow && lowSun > 0.85))
        sunShadowReach = reach
        showBlob()
    }

    /// The ground shadow's strength from the sun or moon, and how much of it the sun's own shadow stands in for.
    private var blobStrength: Float = 0.75
    private var sunShadow: Float = 0
    private var lowSun: Float = 0
    private var throwsLow = false
    /// What's left out of the sun's shadows while the drawn one stands in.
    private var quiet: [SCNNode] = []

    /// Under a low sun: one long clean shadow, drawn, and nothing of the rider in the sun's shadow map.
    @MainActor private func throwLow(_ low: Bool) {
        if low != throwsLow {
            throwsLow = low
            shadow.geometry?.firstMaterial?.diffuse.contents = low ? RetroTextures.riderShadowLow : RetroTextures.riderShadow
            for n in quiet { n.castsShadow = true }
            quiet = []
        }
        // (Asked again as the sun moves: armour and gear may have been put on since.)
        guard low else { return }
        body.enumerateHierarchy { n, _ in
            guard n.castsShadow, n.geometry != nil else { return }
            n.castsShadow = false
            quiet.append(n)
        }
    }

    private var sunShadowReach = RiderLights.shadowDistance
    /// 1 while the rider is within the sun's shadows' reach of the camera, 0 beyond it.
    private var inSunShadows: Float = 1

    /// Lays the ground shadow: the rider's own shape from the side (`RetroTextures.riderShadow`), its wheels under the bike's
    /// and the rest leaned over the road the way the sun throws it. Never a line, with the sun ahead or behind: a rider's
    /// as wide as their shoulders.
    /// `lean`: the bike's own (radians, + left), which takes it over the road by itself.
    private func castShadow(at p: SIMD3<Float>, forward: SIMD3<Float>, up: SIMD3<Float>, lean: Float) {
        let f = simd_normalize(forward), right = simd_normalize(simd_cross(f, up))
        let flat = simd_length(SIMD2(f.x, f.z)) > 1e-4 ? simd_normalize(SIMD2(f.x, f.z)) : SIMD2(0, -1)
        let along = simd_dot(shadowThrow, flat) * cos(lean)
        var across = simd_dot(shadowThrow, SIMD2(-flat.y, flat.x)) * cos(lean) - sin(lean)
        across += 0.3 * across / (abs(across) + 0.08)
        let x = -f * scale, y = (f * along + right * across) * scale
        // (The picture's middle is 0.8 m up: 2 m tall, with 0.2 m of it under the road's line.)
        shadow.simdWorldTransform = simd_float4x4(SIMD4(x, 0), SIMD4(y, 0), SIMD4(up, 0), SIMD4(p + y * 0.8 + up * 0.035, 1))
    }

    private func showBlob() {
        let high = blobStrength * (1 - sunShadow * inSunShadows)
        shadow.opacity = CGFloat(high + (0.85 - high) * lowSun * inSunShadows)
        if let passingContact {
            passingContact.opacity = CGFloat(sunShadow * inSunShadows)
            passingContact.isHidden = passingContact.opacity < 0.02
        }
    }

    /// Places the rider on the road and animates wheels, cranks and legs for this frame. `footDown`: stopped and
    /// waiting, a foot on the road (eased in and out over a fraction of a second).
    /// The spray off the back wheel on a wet road (Spectacular and Ultra): a fine tail thrown up behind the tyre while
    /// the rider is moving, left hanging in the air as they ride on. `colour`: the sky's, as the rain's own.
    @MainActor func addSpray(colour: UIColor, amount: CGFloat) {
        let p = SCNParticleSystem()
        p.particleImage = RetroTextures.snowFlake
        p.birthRate = 0
        p.particleLifeSpan = 0.55
        p.particleLifeSpanVariation = 0.2
        p.emittingDirection = SCNVector3(0, 0.75, 1)
        p.particleVelocity = 2.6
        p.particleVelocityVariation = 1.2
        p.spreadingAngle = 16
        p.particleSize = 0.035
        p.particleSizeVariation = 0.02
        p.particleColor = colour.withAlphaComponent(0.34)
        p.blendMode = .alpha
        p.isLightingEnabled = false
        p.acceleration = SCNVector3(0, -5, 0)
        let fade = CABasicAnimation(keyPath: nil)
        fade.fromValue = 1.0
        fade.toValue = 0.0
        p.propertyControllers = [.opacity: SCNParticlePropertyController(animation: fade)]
        let n = SCNNode()
        n.simdPosition = SIMD3(0, 0.12, 0.5 + Self.wheelRadius * 0.85)
        n.castsShadow = false
        n.addParticleSystem(p)
        root.addChildNode(n)
        spray = p
        sprayRate = 150 * amount
    }
    private var spray: SCNParticleSystem?
    private var sprayRate: CGFloat = 0
    private var spraying = false

    /// The dust off the back wheel on a gravel road in the dry (Spectacular and Ultra): a soft cloud that hangs and
    /// drifts up behind the rider. `colour`: the ground's light. The ride says when the rider is on gravel (`onGravel`).
    @MainActor func addDust(colour: UIColor, amount: CGFloat) {
        let p = SCNParticleSystem()
        p.particleImage = RetroTextures.snowFlake
        p.birthRate = 0
        p.particleLifeSpan = 2.4
        p.particleLifeSpanVariation = 0.6
        p.emittingDirection = SCNVector3(0, 0.5, 1)
        p.particleVelocity = 0.9
        p.particleVelocityVariation = 0.5
        p.spreadingAngle = 35
        p.particleSize = 0.22
        p.particleSizeVariation = 0.1
        p.particleColor = colour.withAlphaComponent(0.3)
        p.blendMode = .alpha
        p.isLightingEnabled = false
        p.isAffectedByGravity = false
        p.acceleration = SCNVector3(0, 0.25, 0)
        let fade = CABasicAnimation(keyPath: nil)
        fade.fromValue = 1.0
        fade.toValue = 0.0
        let grow = CABasicAnimation(keyPath: nil)
        grow.fromValue = 0.2
        grow.toValue = 1.3
        p.propertyControllers = [.opacity: SCNParticlePropertyController(animation: fade), .size: SCNParticlePropertyController(animation: grow)]
        let n = SCNNode()
        n.simdPosition = SIMD3(0, 0.1, 0.5 + Self.wheelRadius * 0.9)
        n.castsShadow = false
        n.addParticleSystem(p)
        root.addChildNode(n)
        dust = p
        dustRate = 40 * amount
    }
    private var dust: SCNParticleSystem?
    private var dustRate: CGFloat = 0
    private var dusting = false
    /// Whether the rider is on a gravel road (the ride looks a couple of times a second). Render thread.
    var onGravel = false
    /// Mars's fine dust: twice as much of it.
    var dustier = false {
        didSet { if dustier != oldValue { dusting = false; dust?.birthRate = 0 } }
    }
    var hasDust: Bool { dust != nil }

    /// Bank the bicycle about its line of tyre contact. Filter the heading
    /// changes first, as short chords on the route can have abrupt joins.
    /// The equilibrium angle is atan(speed × yaw rate / g). Limit it so a
    /// pedal at the bottom of its stroke stays clear of the road.
    /// Steering across the road and back turns a rider too, by a tenth of a radian or so. That isn't a corner, and leaning
    /// one way and the other for it reads as a wobble. It never takes them across at much over a metre a second, and any
    /// real bend soon does, so the lean comes in with that. Given the road's own way (`onRoad`), there's no steering in it
    /// to tell apart: every turn is a corner, from its start.
    private func bank(_ forward: SIMD3<Float>, speed: Float, dt: Float, onRoad: Bool) {
        let heading = SIMD2(forward.x, forward.z)
        defer { lastHeading = heading }
        let dot = simd_dot(lastHeading, heading)
        guard dt > 0, dt < 0.25, speed > 0.5, dot > 0.7 else {
            turnRate = 0
            cornerLean = 0
            sideways = 0
            turned = 0
            return
        }
        // tan(delta) is effectively delta for frame-sized angles. Using the
        // horizontal projection keeps climbs and descents out of the turn.
        let delta = (lastHeading.y * heading.x - lastHeading.x * heading.y) / dot
        let rate = min(max(delta / dt, -3), 3)
        let response = 1 - exp(-dt * 8)
        turnRate += (rate - turnRate) * response
        sideways = (sideways + rate * dt * speed) * exp(-dt / 3)
        turned = max(abs(sideways), turned * exp(-dt / 1.5))
        let bend = onRoad ? 1 : min(max((turned - 1.2) / 1.4, 0), 1)
        let target = atan(min(max(speed * turnRate / 9.81, -0.43), 0.43)) * bend * bend * (3 - 2 * bend)
        cornerLean += (target - cornerLean) * response
        if abs(turnRate) < 0.0001 && abs(cornerLean) < 0.0001 {
            turnRate = 0
            cornerLean = 0
        }
    }

    /// Leans into a bend the ride has seen coming (`RoadBends`), about the tyres' line, and steers round it. The angle is the
    /// one the speed and the road ask for; only the most it may be changes as the pedals stop and start.
    private func corner(_ b: Cornering.Bend, speed: Float, dt: Float) {
        guard dt > 0 else { return }
        let e = clear * clear * (3 - 2 * clear)
        let limit = Cornering.pedalling + (Cornering.freewheeling - Cornering.pedalling) * e
        let want = speed > 0.5 ? Cornering.lean(pull: b.pull, size: b.size, limit: limit) : 0
        // (Only a jump is held back: a place skipped to, or another road taken at a fork.)
        let next = cornerLean + (want - cornerLean).clamped(-2.6 * dt, 2.6 * dt)
        leanRate += ((next - cornerLean) / dt - leanRate) * (1 - exp(-dt * 10))
        cornerLean = next
        steer = speed > 0.5 ? Cornering.steer(curve: b.curve, lean: next, rate: leanRate, speed: speed) : steer * exp(-dt * 3)
        if abs(steer) < 0.0002 { steer = 0 }
        shift = Cornering.shoulders(lean: next, speed: speed)
        // The head follows the road round, no faster than a head turns.
        gaze += (b.exit - gaze) * (1 - exp(-dt * 5))
        if abs(gaze) < 0.0005 { gaze = 0 }
        kneeOut = Cornering.knee * (next < 0 ? -1 : 1) * e * sstep(12 * .pi / 180, 30 * .pi / 180, abs(next))
    }

    /// Whether they stop pedalling for the bend they're in or just coming to, and which way it goes.
    private func readBend(_ b: Cornering.Bend, grade: Float, speed: Float) {
        let hard = abs(b.next) > abs(b.pull) ? b.next : b.pull, angle = atan(abs(hard))
        if cornering {
            if angle < Cornering.start { cornering = false }
        } else if speed > 4, angle > (grade < -0.04 && speed > 9 ? Cornering.stopDownhill : Cornering.stop) {
            cornering = true
        }
        // (From one bend straight into another, the feet change over as the bike comes up between them.)
        if cornering, angle > Cornering.start, hard * inside > 0 || abs(cornerLean) < Cornering.stop { inside = hard < 0 ? -1 : 1 }
    }

    /// A rider's turn to face `forward` (their front is −z), upright; nil straight up or down. Worked out here because
    /// SceneKit's `simdLook` leaves a node unturned when it's asked to face exactly opposite its front: on a level road
    /// due south, the whole bunch would ride backwards.
    static func facing(_ forward: SIMD3<Float>) -> simd_quatf? {
        let across = simd_cross(forward, SIMD3(0, 1, 0)), width = simd_length(across)
        guard width > 0.001 * simd_length(forward) else { return nil }
        let x = across / width, z = -simd_normalize(forward)
        return simd_quatf(simd_float3x3(x, simd_cross(z, x), z))
    }

    /// `road`: the way the road goes where they are, for a rider who may be steering across it (`forward`). It's what they
    /// lean into corners by; `forward` without it. Give it every frame or never.
    /// `cadence`: rpm, or nil where nobody's said (a solo ride's bots), and they pedal as the road has them (`RiderPose.turn`).
    public func update(position: SIMD3<Float>, forward: SIMD3<Float>, speed: Double, cadence said: Double?, dt: Double, footDown: Bool = false,
                       road: SIMD3<Float>? = nil) {
        ride(position: position, forward: forward, speed: speed, cadence: said, dt: dt, footDown: footDown, road: road, bend: nil)
    }

    /// The same, by a ride that knows the road ahead (`bend`): they lean, steer and look round it (`Cornering`). A rider whose
    /// cadence is told keeps pedalling to it, and leans no further than the pedals clear the road; the rest, and anyone
    /// whose legs have stopped, freewheel round a sharp bend with the outside foot down.
    /// `sprint`: how near a sprint they're riding, 1 for one (`SprintEffort`).
    func ride(position: SIMD3<Float>, forward: SIMD3<Float>, speed: Double, cadence said: Double?, dt: Double, footDown: Bool = false,
              road: SIMD3<Float>? = nil, bend: Cornering.Bend?, sprint: Double = 0) {
        if !holding { held = nil }
        // (A clock put back would otherwise lean a rider past their foot-down lean, further every frame, until they're
        // lying in the road.)
        let dt = max(dt, 0)
        if let spray, (speed > 3 && !holding) != spraying {
            spraying = speed > 3 && !holding
            spray.birthRate = spraying ? sprayRate : 0
        }
        if let dust, (onGravel && speed > 3 && !holding) != dusting {
            dusting = onGravel && speed > 3 && !holding
            dust.birthRate = dusting ? dustRate * (dustier ? 2.2 : 1) : 0
        }
        root.simdPosition = position
        if let turn = Self.facing(forward) { root.simdWorldOrientation = turn }
        // Keep phase precise on long rides. Always advance time, including on
        // frames when a distant rider can reuse the previous local pose.
        wheelAngle -= Float(speed * dt) / Self.wheelRadius
        if abs(wheelAngle) > 2 * .pi { wheelAngle.formTruncatingRemainder(dividingBy: 2 * .pi) }
        let grade = forward.y / max(simd_length(SIMD2(forward.x, forward.z)), 0.01) / 2
        if let bend { readBend(bend, grade: grade, speed: footDown ? 0 : Float(speed)) } else { cornering = false }
        let held = cornering && !footDown && (said ?? 0) < 1
        let cadence = said ?? (footDown ? 0 : Double(pose.turn(grade: grade, speed: Float(speed), held: held, dt: Float(dt))))
        var set = false
        let step = Float(dt) * 2.2
        footDownBlend = min(max(footDownBlend + (footDown ? step : -step), 0), 1)
        if footDown {
            // Back-pedal the right pedal round to two o'clock, the shortest way.
            let d = remainder(Self.footDownCrank - crankAngle, 2 * .pi)
            crankAngle += abs(d) < 0.0001 ? d : d * min(Float(dt) * 5, 1)
        } else if held {
            // The inside pedal up and the outside foot down, on round or back a little, whichever is nearer.
            var d = remainder((inside > 0 ? .pi : 0) - crankAngle, 2 * .pi)
            if d > 0.8 * .pi { d -= 2 * .pi }
            crankAngle += abs(d) < 0.0001 ? d : (d * min(Float(dt) * 9, 1)).clamped(-10 * Float(dt), 7 * Float(dt))
            set = abs(d) < 0.6
        } else if said == nil, pose.coasting, cadence < 40 {
            // Freewheeling, they bring the pedals round level and hold them there.
            let left = (crankAngle - .pi / 2) - ((crankAngle - .pi / 2) / .pi).rounded(.down) * .pi
            crankAngle -= min(left < 0.001 || left > .pi - 0.001 ? 0 : left, max(min(left, 1) * 4, 0.2) * Float(dt))
        } else {
            crankAngle -= Float(cadence / 60 * 2 * .pi * dt)
        }
        if abs(crankAngle) > 2 * .pi { crankAngle.formTruncatingRemainder(dividingBy: 2 * .pi) }

        // A seated rider rocks the bike very slightly away from the driving
        // leg. Ease out on freewheeling, at walking speed and when stopping.
        clear = min(max(clear + (set ? 1 : -1) * Float(dt) * 3, 0), 1)
        if let bend {
            corner(bend, speed: footDown ? 0 : Float(speed), dt: Float(dt))
        } else {
            bank(road ?? forward, speed: footDown ? 0 : Float(speed), dt: Float(dt), onRoad: road != nil)
            (steer, leanRate, shift, gaze, kneeOut) = (0, 0, 0, 0, 0)
        }
        // The ground shadow lies on the same slope as the wheels, thrown the sun's way as the road turns and as the bike leans.
        castShadow(at: position, forward: root.simdWorldFront, up: root.simdWorldUp, lean: posedRoll)
        let effort = min(1, max(0, Float(cadence) / 90)) * min(1, max(0, Float(speed) / 4))
        pose.move(grade: grade, speed: Float(speed), cadence: Float(cadence),
                  footDown: footDown, cornering: abs(cornerLean) > (pose.sprinting ? 0.24 : 0.14), effort: Float(sprint), reach: reaches, dt: Float(dt))
        // Out of the saddle the bike rocks under them: only as far as the body can give, or the whole rider would swing.
        limber = min(max(limber + (moves ? 1 : -1) * Float(dt) * 2.5, 0), 1)
        nodding = min(max(nodding + (detail == 0 ? 1 : -1) * Float(dt) * 2.5, 0), 1)
        let stand = pose.stand * limber * limber * (3 - 2 * limber)
        let target = footDown ? 0 : RiderPose.rock(stand: stand, cadence: Float(cadence), style: pose.style) * effort
        rollAmplitude += (target - rollAmplitude) * min(1, Float(dt) * 6)
        if abs(target - rollAmplitude) < 0.00001 { rollAmplitude = target }

        // At the distant LOD the feet are only a few pixels across. Keep the
        // whole rider moving every frame, but solve all joints together at
        // 30 Hz. Never delay dismounting, remounting or the first close frame.
        if detail == 2 && !footDown && footDownBlend == 0 && posedFoot == 0 {
            poseElapsed += dt
            if poseElapsed + 1e-7 < 1.0 / 30.0 { return }
            poseElapsed = dt >= 1.0 / 30.0 ? 0 : max(0, poseElapsed - 1.0 / 30.0)
        } else {
            poseElapsed = 0
        }
        // (Up the road a wheel's few degrees can't be seen; and a map's own bike is all one piece.)
        let turned = detail < 2 && gearWorn.isEmpty ? steer : 0
        if wheelAngle != posedWheel || turned != posedSteer {
            rearWheel.eulerAngles.x = wheelAngle
            let axle = SIMD3<Float>(0, Self.wheelRadius, -0.52)
            if turned == 0 {
                if posedSteer != 0 { frontWheel.simdTransform = simd_float4x4(SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(axle, 1)) }
                frontWheel.eulerAngles.x = wheelAngle
            } else {
                let q = simd_quatf(angle: turned, axis: Cornering.axis)
                var t = simd_float4x4(q * simd_quatf(angle: wheelAngle, axis: SIMD3(1, 0, 0)))
                t.columns.3 = SIMD4(Cornering.pivot + q.act(axle - Cornering.pivot), 1)
                frontWheel.simdTransform = t
            }
            posedWheel = wheelAngle
            posedSteer = turned
        }
        smearBlades(speed: speed)
        let e = footDownBlend * footDownBlend * (3 - 2 * footDownBlend)
        let roll = Self.footDownLean * e + (cornerLean - rollAmplitude * sin(crankAngle)) * (1 - e)
        if roll != posedRoll {
            body.eulerAngles.z = roll
            // (Over on its side a tyre is a little higher at the middle: it stays on the road, not in it.)
            let rise = abs(roll) > 0.1 ? 0.018 * (1 - cos(roll)) * scale : 0
            if rise != body.simdPosition.y { body.simdPosition.y = rise }
            posedRoll = roll
        }
        poseBody(rock: -rollAmplitude * sin(crankAngle) * (1 - e), stand: stand, seated: 1 - e, effort: effort, steer: turned)
        // Coasting still turns the wheels, but the shoes and legs are fixed.
        if crankAngle != posedCrank || footDownBlend != posedFoot || posedStand != posedBody.y || posedKnee != kneeOut || posedBack != posedDrop.x {
            crank.eulerAngles.x = crankAngle
            updateLegs(footDown: e)
            posedCrank = crankAngle
            posedFoot = footDownBlend
            posedStand = posedBody.y
            posedBack = posedDrop.x
            posedKnee = kneeOut
        }
    }

    /// Drawn riding, for a picture with the clock held (`SceneFrames.heldAt`): settled, once for a place, as they'd be after a
    /// few seconds of this road at this speed, then kept there. `who` (which rider of the ride) gives them their own point of
    /// the stroke, the same in every picture.
    /// `sprint`: how long they've been sprinting (seconds), if they are.
    func hold(position: SIMD3<Float>, forward: SIMD3<Float>, speed: Double, bend: Cornering.Bend, who: Int32, sprint: Double? = nil) {
        holding = true
        defer { holding = false }
        let now = Held(position: position, forward: forward, speed: speed, detail: detail, moves: moves, kit: homeKit.map { ObjectIdentifier($0.jersey) }, sprint: sprint)
        guard now != held else {
            return ride(position: position, forward: forward, speed: speed, cadence: nil, dt: 0, bend: bend)
        }
        held = now
        pose = RiderPose(seed: who)
        (wheelAngle, crankAngle, footDownBlend, rollAmplitude, cornerLean, clear) = (0, pose.start, 0, 0, 0, 0)
        (steer, leanRate, shift, gaze, kneeOut, cornering) = (0, 0, 0, 0, 0, false)
        for _ in 0..<150 { ride(position: position, forward: forward, speed: speed, cadence: nil, dt: 1.0 / 30, bend: bend) }
        for _ in 0..<Int(min(sprint ?? 0, 5) * 120) { ride(position: position, forward: forward, speed: speed, cadence: nil, dt: 1.0 / 120, bend: bend, sprint: 2) }
    }

    private struct Held: Equatable {
        var position: SIMD3<Float>, forward: SIMD3<Float>, speed: Double, detail: Int, moves: Bool, kit: ObjectIdentifier?, sprint: Double?
    }
    private var held: Held?
    private var holding = false
    /// Where their pedals are (radians), and whether a foot's off them for the road (0…1).
    var stroke: (crank: Float, footDown: Float) { (crankAngle, footDownBlend) }

    /// Which way up the bike itself is: the road's way, leaned over.
    var leaned: simd_quatf { root.simdOrientation * simd_quatf(angle: posedRoll, axis: SIMD3(0, 0, 1)) }

    /// Whether the body is to move on the bike (`poseBody`): in the home kit only (a suit's or a light-cycle's rider sits
    /// their own way), never under armour, whose pieces wouldn't follow, and not up the road, where it couldn't be seen.
    private var moves: Bool {
        guard !authored.isEmpty, armourNodes.isEmpty, detail < 2 else { return false }
        switch dressing {
        case let .whole(r): return r == .home
        case let .split(_, after, _, _): return after == .home
        }
    }

    /// Whether they can get down on the drops (`RiderPose.drops`): in any model that knows where that is, at any distance. Not on a
    /// light-cycle, whose rider's always tucked, nor on a map's own bike, whose bars may be any shape.
    private var reaches: Bool {
        guard !authored.isEmpty, ownBike.isEmpty else { return false }
        return switch dressing {
        case let .whole(r): r != .neon
        case let .split(before, after, _, _): before != .neon && after != .neon
        }
    }

    /// The jersey and palette the home kit is drawn in: the rider's own, or, in a gate, those cut on its side; nil in
    /// another world.
    private var homeKit: (jersey: SCNMaterial, palette: SCNMaterial?)? {
        switch dressing {
        case let .whole(r): return r == .home ? (jerseyMaterial, paletteMaterial) : nil
        case let .split(before, after, _, _):
            guard cut.count == 2, before == .home || after == .home else { return nil }
            let side = cut[before == .home ? 0 : 1]
            return (side.jersey, side.palette)
        }
    }

    /// Riding into a gate or out of one, the body's pose goes with the home kit to the materials it's now drawn in, and
    /// off the others: every world's own model is drawn in those too, and sits as it is.
    private func handPoseOver() {
        // (In another world the head alone moves: `poseBody`. All one look, so never in the gate itself.)
        var world: Realm?
        if headsLevel, case let .whole(r) = dressing, r != .home { world = r }
        let kit = homeKit ?? (world != nil ? (jerseyMaterial, paletteMaterial) : nil)
        let into = world.map { AnyHashable($0) } ?? kit.map { AnyHashable(ObjectIdentifier($0.jersey)) } ?? AnyHashable(0)
        guard into != posedJersey else { return }
        posedJersey = into
        for m in [jerseyMaterial, paletteMaterial].compactMap({ $0 }) + cut.flatMap({ [$0.jersey, $0.palette] }) {
            poseRow.pose(m, m === kit?.jersey || m === kit?.palette, tucked: world == .neon)
        }
    }

    /// Starts this rider's pedals at a point of the stroke of their own (`RiderPose.start`), so a bunch isn't in step.
    func fallOutOfStep() { crankAngle = pose.start }

    /// The body on the bike, by the shader (`RiderPose.shader`): the shoulders steady over the rocking bike, a look
    /// round, and out of the saddle, the hips forward over the pedals.
    private func poseBody(rock: Float, stand: Float, seated: Float, effort: Float, steer: Float) {
        guard !authored.isEmpty else { return }
        let kit = homeKit
        var b = SIMD4<Float>.zero
        if kit != nil, armourNodes.isEmpty, limber > 0 {
            let head = nodding * limber * seated, s = stand * seated
            b = SIMD4((RiderPose.across(rock: rock, stand: s) + shift) * limber, s, (pose.look + gaze).clamped(-0.8, 0.8) * head,
                      0.006 * cos(2 * crankAngle) * effort * head * (1 + stand))
        }
        let gives = kit != nil && armourNodes.isEmpty
        // In a suit, on a light-cycle or in armour, the head alone: level with the road, and round the bend.
        var whole = false
        if case .whole = dressing { whole = true }
        let alone = headsLevel && !gives && whole ? nodding * seated : 0
        if alone > 0 { b.z = ((pose.look + gaze) * 0.6).clamped(-0.45, 0.45) * alone }
        var low = RiderPose.tuck * (gives ? pose.low * limber * seated : 0)
        low.z = Cornering.level * cornerLean * (gives ? nodding * limber * seated : alone)
        low.w = steer
        let dl = abs(low - posedLow).max()
        let lower = dl > 0.0008 || (dl > 0 && low == .zero)
        if lower { posedLow = low }
        let d = abs(b - posedBody).max(), moved = d > 0.0008 || (d > 0 && b == .zero)
        if moved { posedBody = b }
        let down = pose.drops, drop = SIMD4(down.back, down.left, down.right, 0) * seated, dropped = drop != posedDrop
        if dropped { posedDrop = drop }
        guard moved || lower || dropped else { return }
        poseRow.put(posedBody, posedLow, posedDrop)
        if let helmetNeck {
            let neck = RiderBones.neck, level = simd_slerp(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), neck.turn, posedDrop.x)
            helmetNeck.simdOrientation = RiderPose.head(turn: posedBody.z, dip: posedBody.w, roll: posedLow.z) * level
            helmetNeck.simdPosition = simd_mix(neck.at, neck.to, SIMD3(repeating: posedDrop.x))
        }
        guard moved || dropped else { return }
        if !reserveLight.isHidden {
            // (Down with the back in a sprint.)
            let down = RiderBones.chest.place(reserveHome)
            reserveLight.simdPosition = simd_mix(reserveHome + RiderPose.hips(b), down.at, SIMD3(repeating: drop.x))
            reserveLight.simdOrientation = simd_slerp(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), down.turn, drop.x) * simd_quatf(angle: 0.4887, axis: SIMD3(1, 0, 0))
        }
    }

    /// Foot on the pedal, pitched through the stroke; the ankle follows the foot, and two-bone IK finds the knee.
    /// `footDown` (0…1) takes the left foot off its pedal to the road beside the leaning bike.
    /// Runs every frame on the render thread: plain maths and transforms, no allocation.
    private func updateLegs(footDown e: Float = 0) {
        let lt = Self.thighLength, ls = Self.shinLength
        // The road's up and across, in the leaning body's frame (it leans about its forward axis by θ).
        let theta = Self.footDownLean * e
        let up = SIMD3<Float>(sin(theta), cos(theta), 0)
        for leg in legs {
            let side = leg.side
            let hip = SIMD3<Float>(Self.legHip.x * side, Self.legHip.y, Self.legHip.z) + RiderPose.hips(posedBody, sprint: posedDrop.x)
            // Matches the crank arms: the left pedal is down when the crank angle is zero.
            let a = crankAngle + (side > 0 ? 0 : .pi)
            let ca = cos(a), sa = sin(a)
            var origin = Self.bottomBracket + SIMD3(Self.footX * side, Self.crankLength * ca, Self.crankLength * sa)
            // θ = −a runs from the top of the stroke in the pedalling direction, so cos θ = ca and sin θ = −sa.
            let phase = Self.toeDownPhase
            var toeDown = Self.toeDownMean + Self.toeDownSwing * (ca * phase.x - sa * phase.y)
            toeDown += RiderPose.toes * max(posedBody.y, posedDrop.x)
            var footY = SIMD3<Float>(0, 1, 0)
            if side < 0 && e > 0 {
                // On the road under the hip, a little forward of it: the hip in road coordinates, dropped to the
                // road, then back into the body's frame; the toe just on the tarmac.
                let hipRoadX = hip.x * cos(theta) - hip.y * sin(theta)
                let groundX = hipRoadX - 0.03
                let ground = SIMD3<Float>(groundX * cos(theta), -groundX * sin(theta), hip.z - 0.1) + up * Self.footDownRise
                origin += (ground - origin) * e
                toeDown += (Self.footDownToe - toeDown) * e
                footY = simd_normalize(footY + (up - footY) * e)
            }
            let cp = cos(toeDown), sp = sin(toeDown)
            // The foot's frame: pitched about its own axis, toes down (on the road, about the leaning road's up).
            let back = SIMD3<Float>(0, 0, 1)
            let footUp = footY * cp - back * sp
            let footBack = footY * sp + back * cp
            let footX = simd_cross(footY, back)
            leg.shoe.simdTransform = simd_float4x4(columns: (SIMD4(footX, 0), SIMD4(footUp, 0), SIMD4(footBack, 0), SIMD4(origin, 1)))
            let ankle = origin + footUp * Self.ankleUp + footBack * Self.ankleBack

            let toFoot = ankle - hip
            let reach = max(simd_length(toFoot), 0.001)
            let dir = toFoot / reach
            let dist = min(max(reach, abs(lt - ls) + 0.01), lt + ls - 0.002)
            let along = (lt * lt - ls * ls + dist * dist) / (2 * dist)
            let lift = sqrt(max(lt * lt - along * along, 0))
            // Knee pushed forward in the plane of hip and ankle (no sideways splay), so it tracks over the pedal.
            var bend = simd_normalize(SIMD3<Float>(0, -dir.z, dir.y))
            // Freewheeling round a fast bend, the inside one opens.
            if kneeOut * side < 0 { bend = simd_quatf(angle: kneeOut, axis: dir).act(bend) }
            let knee = hip + dir * along + bend * lift
            let hinge = simd_cross(dir, bend)
            leg.thigh.simdTransform = Self.bone(hip, knee, hinge: hinge)
            leg.shin.simdTransform = Self.bone(knee, hip + dir * dist, hinge: hinge)
        }
    }

    /// A bone's frame: +Y from joint `a` to joint `b`, +Z to the back of the limb (calf, hamstrings), X = −hinge.
    @inline(__always) private static func bone(_ a: SIMD3<Float>, _ b: SIMD3<Float>, hinge: SIMD3<Float>) -> simd_float4x4 {
        let y = simd_normalize(b - a)
        let z = simd_normalize(simd_cross(y, hinge))
        let x = simd_cross(y, z)
        return simd_float4x4(columns: (SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(a, 1)))
    }

    // MARK: Builders

    static var robotSkin: UIColor { UIColor(hex: 0xB9C2D3) }
    static var hairColor: UIColor { UIColor(hex: 0x3A2A22) }

    @MainActor @discardableResult private func makeTag(_ label: UIImage) -> SCNNode {
        let tag = SCNNode(geometry: SCNPlane(width: RetroTextures.labelHeight * label.size.width / label.size.height, height: RetroTextures.labelHeight))
        tag.castsShadow = false   // a name tag throws no shadow
        let mat = Materials.unlit(label)
        mat.readsFromDepthBuffer = false
        tag.geometry?.materials = [mat]
        tag.simdPosition = SIMD3(0, tagHeight, 0)
        tag.renderingOrder = 10
        tag.opacity = tagOnOverlay ? 0 : tagFade
        tagImage = label
        let billboard = SCNBillboardConstraint()
        billboard.freeAxes = .all
        tag.constraints = [billboard]
        root.addChildNode(tag)
        self.tag = tag
        return tag
    }

    @MainActor private static func material(_ color: UIColor, shine: CGFloat, glow: CGFloat = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .blinn
        style(m, color, shine: shine, glow: glow)
        return m
    }

    @MainActor private static func style(_ m: SCNMaterial, _ color: UIColor, shine: CGFloat, glow: CGFloat = 0) {
        m.diffuse.contents = color
        m.specular.contents = UIColor(white: shine, alpha: 1)
        m.shininess = 0.2 + shine * 0.6
        m.emission.contents = glow > 0 ? color : UIColor.black
        m.emission.intensity = glow > 0 ? glow : 1
    }

    @MainActor private static func legPiece(_ geometry: SCNGeometry, _ material: SCNMaterial) -> SCNNode {
        // `copy` shares the vertex data; only the material list is the rider's own.
        let g = geometry.copy() as! SCNGeometry
        g.materials = [material]
        return SCNNode(geometry: g)
    }

    @MainActor private static func sphere(_ r: CGFloat, _ m: SCNMaterial) -> SCNSphere {
        let s = SCNSphere(radius: r)
        s.segmentCount = 20
        s.materials = [m]
        return s
    }

    @MainActor private static func torus(ring: CGFloat, pipe: CGFloat, material: SCNMaterial) -> SCNTorus {
        let t = SCNTorus(ringRadius: ring, pipeRadius: pipe)
        t.ringSegmentCount = 40
        t.pipeSegmentCount = 8
        t.materials = [material]
        return t
    }

    /// A tube or rounded limb from a to b. Unit height, scaled along Y to the length.
    @MainActor private static func limb(_ a: SIMD3<Float>, _ b: SIMD3<Float>, radius: CGFloat, material: SCNMaterial, capsule: Bool = false) -> SCNNode {
        let geo: SCNGeometry
        if capsule {
            // A capsule can't be stretched without distorting its caps, so build it at its real length.
            let length = CGFloat(max(simd_length(b - a), 0.01))
            let c = SCNCapsule(capRadius: radius, height: max(length + radius * 2, radius * 2.01))
            c.radialSegmentCount = 14
            c.capSegmentCount = 8
            geo = c
        } else {
            let c = SCNCylinder(radius: radius, height: 1)
            c.radialSegmentCount = 12
            geo = c
        }
        geo.materials = [material]
        let node = SCNNode(geometry: geo)
        let v = b - a
        let len = max(simd_length(v), 0.001)
        node.simdPosition = (a + b) / 2
        node.simdOrientation = simd_quatf(from: SIMD3(0, 1, 0), to: v / len)
        if !capsule { node.simdScale = SIMD3(1, len, 1) }
        return node
    }
}

// MARK: - Legs

/// The rider's legs: lathe-style thigh and shin meshes with real anatomy (quads forward, a calf at the back, slim
/// ankles), bib shorts ending in a gripper band above the knee, socks with a kit stripe, and road shoes with a pointed
/// toe, stiff sole, straps and a bit of heel, clipped to a pedal. Built once at their true bone lengths and shared.
@MainActor
private enum LegKit {
    /// Rows of the strip texture. Every band of a mesh samples the centre of its row, so edges stay crisp.
    enum Band: Int {
        case shorts, gripper, skin, sock, sockStripe, upper, sole, strap, pedal
        static let rows = 16
    }

    struct Pieces {
        let thigh: SCNGeometry
        let shin: SCNGeometry
        let shoe: SCNGeometry
    }

    /// [left, right]. Shared by every rider.
    static let meshes: [Pieces] = [Float(-1), 1].map { side in
        // In a bone's frame the hinge runs along -X, so the inside of the leg is +X on the right leg, -X on the left.
        // The shoe keeps the bike's axes, where the inside of the right foot is -X.
        Pieces(thigh: limb(thighSections, startCap: 0.083, endCap: 0.057, medial: side, roundEnd: 0.05),
               shin: limb(shinSections, startCap: 0.056, endCap: 0.034, medial: side, roundStart: 0.05),
               shoe: shoe(medial: -side))
    }

    /// One cross-section of a limb at height `y` along the bone: half-width, depth in front of and behind the axis,
    /// a fore/aft shift (negative is forward), extra width on the inside of the leg, and the band down to the next one.
    struct Section {
        var y, rx, front, back: Float
        var cz: Float = 0
        var inner: Float = 0
        var band: Band
    }

    /// Hip joint (y = 0) to knee joint (y = 0.45). Slim round the joint, which sits deep in the seat of the shorts
    /// (so it never pokes out as the hip flexes), then full and forward at the top, tapering to the knee, with the
    /// teardrop of the inner quad just above it. The shorts end in a gripper band about 11 cm above the knee joint.
    static let thighSections: [Section] = [
        Section(y: 0.000, rx: 0.079, front: 0.079, back: 0.082, band: .shorts),
        Section(y: 0.030, rx: 0.081, front: 0.081, back: 0.084, cz: -0.002, band: .shorts),
        Section(y: 0.060, rx: 0.083, front: 0.085, back: 0.084, cz: -0.005, inner: 0.02, band: .shorts),
        Section(y: 0.130, rx: 0.085, front: 0.092, back: 0.081, cz: -0.010, inner: 0.03, band: .shorts),
        Section(y: 0.220, rx: 0.079, front: 0.087, back: 0.073, cz: -0.012, inner: 0.03, band: .shorts),
        Section(y: 0.300, rx: 0.073, front: 0.080, back: 0.066, cz: -0.011, inner: 0.04, band: .gripper),
        Section(y: 0.336, rx: 0.071, front: 0.077, back: 0.064, cz: -0.010, inner: 0.05, band: .gripper),
        Section(y: 0.340, rx: 0.066, front: 0.072, back: 0.059, cz: -0.010, inner: 0.06, band: .skin),
        Section(y: 0.375, rx: 0.063, front: 0.068, back: 0.057, cz: -0.007, inner: 0.10, band: .skin),
        Section(y: 0.410, rx: 0.060, front: 0.063, back: 0.056, cz: -0.004, inner: 0.08, band: .skin),
        Section(y: 0.440, rx: 0.057, front: 0.058, back: 0.057, cz: -0.001, inner: 0.02, band: .skin),
        Section(y: 0.450, rx: 0.057, front: 0.057, back: 0.057, band: .skin),
    ]

    /// Knee joint (y = 0) to ankle joint (y = 0.44). Flat at the shin bone, the calf bulging out behind in the upper
    /// third (the inner head lower and fuller), down to a slim ankle; socks to about 15 cm above it.
    static let shinSections: [Section] = [
        Section(y: 0.000, rx: 0.056, front: 0.056, back: 0.056, band: .skin),
        Section(y: 0.025, rx: 0.0555, front: 0.053, back: 0.059, inner: 0.02, band: .skin),
        Section(y: 0.070, rx: 0.052, front: 0.045, back: 0.068, inner: 0.06, band: .skin),
        Section(y: 0.125, rx: 0.052, front: 0.040, back: 0.077, inner: 0.10, band: .skin),
        Section(y: 0.175, rx: 0.049, front: 0.037, back: 0.074, inner: 0.12, band: .skin),
        Section(y: 0.230, rx: 0.043, front: 0.034, back: 0.058, inner: 0.06, band: .skin),
        Section(y: 0.275, rx: 0.038, front: 0.031, back: 0.046, inner: 0.02, band: .skin),
        Section(y: 0.288, rx: 0.037, front: 0.030, back: 0.0435, band: .skin),
        Section(y: 0.289, rx: 0.0388, front: 0.0318, back: 0.0452, band: .sock),
        Section(y: 0.297, rx: 0.0382, front: 0.0312, back: 0.0444, band: .sockStripe),
        Section(y: 0.313, rx: 0.0366, front: 0.0302, back: 0.0418, band: .sock),
        Section(y: 0.340, rx: 0.034, front: 0.029, back: 0.036, band: .sock),
        Section(y: 0.380, rx: 0.031, front: 0.027, back: 0.031, band: .sock),
        Section(y: 0.415, rx: 0.032, front: 0.028, back: 0.034, band: .sock),
        Section(y: 0.440, rx: 0.034, front: 0.031, back: 0.036, band: .sock),
    ]

    // MARK: Material

    /// A rider's leg material: the strip texture in their colours. Fog is added later like any other lit material.
    static func material(for look: RiderNode.Look) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .blinn
        m.shininess = 0.45
        for p in [m.diffuse, m.specular, m.emission] {
            p.magnificationFilter = .nearest
            p.minificationFilter = .nearest
            p.mipFilter = .none
            p.wrapS = .clamp
            p.wrapT = .clamp
        }
        paint(m, for: look)
        return m
    }

    static func paint(_ m: SCNMaterial, for look: RiderNode.Look) {
        let skin = look.robot ? RiderNode.robotSkin : look.skin
        let rows: [(Band, UIColor, CGFloat)] = [
            (.shorts, look.shorts, 0.15),
            (.gripper, look.jersey, 0.3),
            (.skin, skin, look.robot ? 0.9 : 0.08),
            (.sock, look.socks, 0.05),
            (.sockStripe, look.jersey, 0.1),
            (.upper, look.shoes, 0.45),
            (.sole, UIColor(hex: 0x141418), 0.2),
            (.strap, look.jersey, 0.5),
            (.pedal, UIColor(hex: 0x1C1E26), 0.8),
        ]
        let size = CGSize(width: 2, height: Band.rows)
        m.diffuse.contents = RetroTextures.render(size) { r in
            for (band, color, _) in rows {
                color.setFill()
                r.fill(CGRect(x: 0, y: band.rawValue, width: 2, height: 1))
            }
        }
        m.specular.contents = RetroTextures.render(size) { r in
            for (band, _, shine) in rows {
                UIColor(white: shine, alpha: 1).setFill()
                r.fill(CGRect(x: 0, y: band.rawValue, width: 2, height: 1))
            }
        }
        // Only a robot's skin glows, like its arms and head.
        if look.robot {
            m.emission.contents = RetroTextures.render(size) { r in
                UIColor.black.setFill()
                r.fill(CGRect(origin: .zero, size: size))
                skin.setFill()
                r.fill(CGRect(x: 0, y: Band.skin.rawValue, width: 2, height: 1))
            }
        } else {
            m.emission.contents = UIColor.black
        }
    }

    // MARK: Meshes

    /// A limb turned on a lathe along +Y, with domed ends round each joint. At the knee both bones end in the same
    /// ball, and within `roundStart`/`roundEnd` of it the normals lean out from the joint's centre, so thigh and shin
    /// shade as one smooth knee whatever the angle, with no seam where they meet.
    static func limb(_ sections: [Section], startCap: Float, endCap: Float, medial: Float,
                     roundStart: Float = 0, roundEnd: Float = 0, sides: Int = 18) -> SCNGeometry {
        let capRings = 6
        var rings: [(section: Section, scale: Float, centre: SIMD3<Float>?)] = []
        let first = sections[0], last = sections[sections.count - 1]
        for k in stride(from: capRings, to: 0, by: -1) {
            let phi = Float(k) / Float(capRings) * .pi / 2
            var s = first
            s.y -= startCap * sin(phi)
            rings.append((s, cos(phi), SIMD3(0, first.y, first.cz)))
        }
        for s in sections { rings.append((s, 1, nil)) }
        for k in 1...capRings {
            let phi = Float(k) / Float(capRings) * .pi / 2
            var s = last
            s.y += endCap * sin(phi)
            rings.append((s, cos(phi), SIMD3(0, last.y, last.cz)))
        }
        var grid: [[SIMD3<Float>]] = []
        for (s, k, _) in rings {
            var row: [SIMD3<Float>] = []
            for j in 0..<sides {
                let a = Float(j) / Float(sides) * 2 * .pi
                let c = cos(a), sn = sin(a)
                // Width with an extra swell on the inside; depth front (sin < 0) and back (sin > 0) blended smoothly.
                let x = c * s.rx * k * (1 + s.inner * max(c * medial, 0))
                let z = s.cz + k * (sn * (s.front + s.back) / 2 + sn * sn * (s.back - s.front) / 2)
                row.append(SIMD3(x, s.y, z))
            }
            grid.append(row)
        }
        var mesh = LegMesh()
        let startJoint = SIMD3<Float>(0, first.y, first.cz), endJoint = SIMD3<Float>(0, last.y, last.cz)
        mesh.surface(grid, closed: true, bands: rings.dropLast().map(\.section.band), outward: { i, p in
            p - (rings[i].centre ?? SIMD3(0, p.y, rings[i].section.cz))
        }, shade: { p, n in
            var w: Float = 0, joint = startJoint
            if roundStart > 0 { w = 1 - sstep(0, roundStart, p.y - first.y) }
            if roundEnd > 0, last.y - p.y < roundEnd { w = 1 - sstep(0, roundEnd, last.y - p.y); joint = endJoint }
            guard w > 0, simd_length_squared(p - joint) > 1e-8 else { return n }
            return simd_normalize(n + (simd_normalize(p - joint) - n) * w)
        })
        return mesh.geometry()
    }

    /// A road shoe on its pedal. Origin on the pedal spindle under the ball of the foot, +Z back to the heel,
    /// `medial` is the side of the inner arch (the toe points that way a little).
    static func shoe(medial m: Float) -> SCNGeometry {
        // Upper: half-width, height above the sole and inward shift of the section, from toe tip to heel.
        let keys: [SIMD4<Float>] = [
            SIMD4(-0.100, 0.004, 0.006, 0.013), SIMD4(-0.092, 0.016, 0.017, 0.011), SIMD4(-0.078, 0.027, 0.027, 0.008),
            SIMD4(-0.058, 0.036, 0.035, 0.005), SIMD4(-0.032, 0.042, 0.042, 0.002), SIMD4(-0.005, 0.045, 0.049, 0),
            SIMD4(0.025, 0.044, 0.059, 0), SIMD4(0.055, 0.042, 0.069, 0), SIMD4(0.085, 0.041, 0.074, 0),
            SIMD4(0.115, 0.041, 0.071, 0), SIMD4(0.145, 0.040, 0.069, 0), SIMD4(0.170, 0.036, 0.071, 0),
            SIMD4(0.188, 0.028, 0.068, 0), SIMD4(0.199, 0.016, 0.058, 0), SIMD4(0.204, 0.004, 0.040, 0),
        ]
        func at(_ z: Float) -> SIMD4<Float> {
            for i in 1..<keys.count where z <= keys[i].x {
                let a = keys[i - 1], b = keys[i]
                return a + (b - a) * ((z - a.x) / (b.x - a.x))
            }
            return keys[keys.count - 1]
        }
        // Two straps over the instep and a heel cup in the kit colour.
        let straps: [(Float, Float)] = [(0.012, 0.032), (0.052, 0.074), (0.172, 1)]
        let zs = (keys.map(\.x) + straps.flatMap { [$0.0, $0.1] }.filter { $0 < 0.2 }).sorted()
        func band(_ z: Float) -> Band { straps.contains { z >= $0.0 && z < $0.1 } ? .strap : .upper }
        // Stiff sole with the toe sprung up, thicker under the heel.
        func top(_ z: Float) -> Float {
            let t = max(-0.03 - z, 0) / 0.07
            return 0.024 + 0.016 * t * t
        }
        func bottom(_ z: Float) -> Float { top(z) - 0.011 - 0.005 * sstep(0.11, 0.16, z) }

        var mesh = LegMesh()
        let arc = 8
        var grid: [[SIMD3<Float>]] = []
        for z in zs {
            let k = at(z)
            var row: [SIMD3<Float>] = []
            for j in 0...arc {
                let a = Float(j) / Float(arc) * .pi
                let c = cos(a), s = sin(a)
                let x = m * k.w + k.y * (c < 0 ? -1 : 1) * pow(abs(c), 0.667)
                let y = top(z) - 0.003 + (k.z + 0.003) * pow(abs(s), 0.667)
                row.append(SIMD3(x, y, z))
            }
            grid.append(row)
        }
        mesh.surface(grid, closed: false, bands: zs.dropLast().map(band)) { _, p in p - SIMD3(0, 0.045, 0.05) }

        // Sole: a slab a little proud of the upper all round. Flat-shaded, so its edge reads as a hard line.
        var tl: [SIMD3<Float>] = [], tr: [SIMD3<Float>] = [], bl: [SIMD3<Float>] = [], br: [SIMD3<Float>] = []
        for z in zs {
            let k = at(z)
            let w = k.y + 0.003, cx = m * k.w
            tl.append(SIMD3(cx - w, top(z), z)); tr.append(SIMD3(cx + w, top(z), z))
            bl.append(SIMD3(cx - w * 0.96, bottom(z), z)); br.append(SIMD3(cx + w * 0.96, bottom(z), z))
        }
        for i in 0..<(zs.count - 1) {
            mesh.quad(tl[i], tr[i], tl[i + 1], tr[i + 1], facing: SIMD3(0, 1, 0), .sole)
            mesh.quad(bl[i], br[i], bl[i + 1], br[i + 1], facing: SIMD3(0, -1, 0), .sole)
            mesh.quad(tl[i], bl[i], tl[i + 1], bl[i + 1], facing: SIMD3(-1, 0, 0), .sole)
            mesh.quad(tr[i], br[i], tr[i + 1], br[i + 1], facing: SIMD3(1, 0, 0), .sole)
        }
        let e = zs.count - 1
        mesh.quad(tl[0], tr[0], bl[0], br[0], facing: SIMD3(0, 0, -1), .sole)
        mesh.quad(tl[e], tr[e], bl[e], br[e], facing: SIMD3(0, 0, 1), .sole)

        // Clipless pedal under the cleat, reaching in to the crank arm.
        mesh.box(min: SIMD3(-0.03, -0.011, -0.042), max: SIMD3(0.03, 0.012, 0.042), .pedal)
        return mesh.geometry()
    }
}

// MARK: - Head and arms

/// The rider's head and arms, built once at life size and shared. The skull is a lathe with a brow, cheekbones
/// and a jaw; the helmet a shell over it with four vents running front to back; the glasses a wrap-around band
/// below the brow. Arms are two tapered bones with the deltoid at the top of the sleeve, the forearm fullest just
/// below the elbow and slim at the wrist. Head meshes are in the head's frame (origin at its centre, +Y up, -Z the
/// face); arm meshes in a bone's frame (+Y along the bone, +Z the back of the limb).
@MainActor
private enum BodyKit {
    static let headCentre = SIMD3<Float>(0, 1.50, -0.40)
    static let skullBaseOffset = SIMD3<Float>(0, -0.072, 0.024)
    /// Pitched back (radians) so the face points up the road.
    static let headTilt: Float = 0.26
    static let shoulderX: Float = 0.178
    static let upperArm: Float = 0.30
    static let forearm: Float = 0.27

    /// A row of a lathe: height, half-width, depth in front, depth behind, and the fore/aft shift of its centre.
    struct Row {
        var y, rx, front, back: Float
        var cz: Float = 0
    }

    static let skull: SCNGeometry = lathe(skullRows, sides: 18)

    /// The helmet: a shell a couple of centimetres over the skull from the crown to a rim just above the brow,
    /// longer behind than in front, with four vents grooved into it. Open underneath (the head is inside).
    static let helmetRows: [Row] = [
        Row(y: 0.130, rx: 0, front: 0, back: 0, cz: 0.012),
        Row(y: 0.126, rx: 0.040, front: 0.050, back: 0.082, cz: 0.010),
        Row(y: 0.112, rx: 0.070, front: 0.084, back: 0.124, cz: 0.007),
        Row(y: 0.090, rx: 0.086, front: 0.100, back: 0.146, cz: 0.004),
        Row(y: 0.060, rx: 0.093, front: 0.108, back: 0.152, cz: 0.002),
        Row(y: 0.034, rx: 0.093, front: 0.108, back: 0.140),
        Row(y: 0.014, rx: 0.091, front: 0.104, back: 0.126),
        Row(y: 0.000, rx: 0.089, front: 0.100, back: 0.114),      // the rim over the brow
        Row(y: -0.016, rx: 0.086, front: 0.088, back: 0.104),     // down over the temples and the back
        Row(y: -0.034, rx: 0.080, front: 0.070, back: 0.092),
    ]
    static let ventCentres: [Float] = [1.5 * .pi - 0.40, 1.5 * .pi + 0.40, 0.5 * .pi - 0.40, 0.5 * .pi + 0.40]
    static func ventDepth(_ row: Int, _ a: Float) -> Float {
        guard row >= 1 && row <= 6 else { return 0 }
        var g: Float = 0
        for centre in ventCentres {
            var d = a - centre
            d -= (d / (2 * .pi)).rounded() * 2 * .pi
            g += exp(-d * d / (2 * 0.10 * 0.10))
        }
        return -0.011 * min(g, 1)
    }
    static let helmet: SCNGeometry = lathe(helmetRows, sides: 24, groove: { row, a in ventDepth(row, a) })

    /// The dark insides of the vents: a slot down the bottom of each groove.
    static let vents: SCNGeometry = {
        var mesh = LegMesh()
        for centre in ventCentres {
            var rows: [[SIMD3<Float>]] = []
            for i in 1...6 {
                let r = helmetRows[i]
                rows.append([-0.045, 0, 0.045].map { da in point(r, centre + da, groove: ventDepth(i, centre + da) - 0.006) })
            }
            mesh.surface(rows, closed: false, bands: Array(repeating: .skin, count: rows.count - 1)) { i, p in p - SIMD3(0, helmetRows[i + 1].y, 0) }
        }
        return mesh.geometry()
    }()

    /// Hair showing under the back and sides of the helmet, down to the nape.
    static let hair: SCNGeometry = {
        var mesh = LegMesh()
        var rows: [[SIMD3<Float>]] = []
        let cols = 16
        for (y, k) in [(Float(-0.020), Float(1.012)), (-0.036, 1.04), (-0.052, 1.03), (-0.068, 0.99)] {
            var row: [SIMD3<Float>] = []
            for j in 0...cols {
                let a = 0.12 * Float.pi + 0.76 * Float.pi * Float(j) / Float(cols)
                let r = skullRow(at: y)
                var p = point(Row(y: y, rx: r.rx * k, front: r.front * k, back: r.back * k, cz: r.cz), a)
                if y < -0.05 { p.y -= 0.004 }
                row.append(p)
            }
            rows.append(row)
        }
        mesh.surface(rows, closed: false, bands: Array(repeating: .skin, count: rows.count - 1)) { _, p in SIMD3(p.x, 0, p.z) }
        return mesh.geometry()
    }()

    static let skullRows: [Row] = [
        Row(y: 0.112, rx: 0, front: 0, back: 0, cz: 0.006),
        Row(y: 0.102, rx: 0.042, front: 0.052, back: 0.062, cz: 0.006),
        Row(y: 0.080, rx: 0.068, front: 0.080, back: 0.094, cz: 0.004),
        Row(y: 0.046, rx: 0.077, front: 0.092, back: 0.102, cz: 0.002),
        Row(y: 0.018, rx: 0.078, front: 0.098, back: 0.100),      // the brow
        Row(y: -0.004, rx: 0.076, front: 0.094, back: 0.094),     // eyes
        Row(y: -0.028, rx: 0.072, front: 0.090, back: 0.082),     // cheekbones
        Row(y: -0.052, rx: 0.062, front: 0.084, back: 0.064),
        Row(y: -0.074, rx: 0.050, front: 0.080, back: 0.048),     // mouth
        Row(y: -0.092, rx: 0.040, front: 0.074, back: 0.036, cz: -0.004),  // chin
        Row(y: -0.104, rx: 0.026, front: 0.056, back: 0.022, cz: -0.016),
        Row(y: -0.112, rx: 0, front: 0, back: 0, cz: -0.036),
    ]

    /// The skull's section at a height, interpolated between rows.
    static func skullRow(at y: Float) -> Row {
        let rows = skullRows
        for i in 1..<rows.count where y >= rows[i].y {
            let a = rows[i - 1], b = rows[i]
            let f = (a.y - y) / max(a.y - b.y, 1e-5)
            return Row(y: y, rx: a.rx + (b.rx - a.rx) * f, front: a.front + (b.front - a.front) * f,
                       back: a.back + (b.back - a.back) * f, cz: a.cz + (b.cz - a.cz) * f)
        }
        return rows[rows.count - 1]
    }

    /// Wrap-around glasses: a band just under the brow, from temple to temple, standing a little off the face.
    static let glasses: SCNGeometry = {
        var mesh = LegMesh()
        var rows: [[SIMD3<Float>]] = []
        let cols = 14
        for (y, k) in [(Float(0.008), Float(0.9)), (-0.004, 1.0), (-0.018, 0.92)] {
            var row: [SIMD3<Float>] = []
            for j in 0...cols {
                let a = 1.5 * Float.pi - 1.25 + 2.5 * Float(j) / Float(cols)
                let p = point(Row(y: y, rx: 0.077, front: 0.096, back: 0.094), a)
                row.append(SIMD3(p.x * (1 + 0.04 * k), p.y, p.z - 0.006 * k))
            }
            rows.append(row)
        }
        mesh.surface(rows, closed: false, bands: [.skin, .skin]) { _, p in SIMD3(p.x, 0, p.z - 0.02) }
        return mesh.geometry()
    }()

    /// A nose: a slim wedge from the brow to the tip, with nostrils flaring at the base.
    static let nose: SCNGeometry = {
        var mesh = LegMesh()
        let bridge = SIMD3<Float>(0, -0.008, -0.094), tip = SIMD3<Float>(0, -0.048, -0.112), base = SIMD3<Float>(0, -0.058, -0.090)
        let l = SIMD3<Float>(-0.015, -0.048, -0.090), r = SIMD3<Float>(0.015, -0.048, -0.090)
        let ln = simd_normalize(SIMD3<Float>(-0.6, 0.1, -0.8)), rn = simd_normalize(SIMD3<Float>(0.6, 0.1, -0.8))
        let b = mesh.vertex(bridge, SIMD3(0, 0.3, -1), .skin), t = mesh.vertex(tip, SIMD3(0, -0.2, -1), .skin)
        let lv = mesh.vertex(l, ln, .skin), rv = mesh.vertex(r, rn, .skin), bv = mesh.vertex(base, SIMD3(0, -1, -0.3), .skin)
        mesh.tri(b, t, lv); mesh.tri(b, rv, t); mesh.tri(t, bv, lv); mesh.tri(t, rv, bv)
        return mesh.geometry()
    }()

    /// Upper arm, the sleeve's part: the deltoid rounding off over the shoulder joint, then down to the cuff.
    static let sleeve: SCNGeometry = armLathe([
        Row(y: -0.050, rx: 0.028, front: 0.028, back: 0.026),
        Row(y: -0.032, rx: 0.052, front: 0.050, back: 0.047),
        Row(y: 0.000, rx: 0.064, front: 0.062, back: 0.058),
        Row(y: 0.060, rx: 0.058, front: 0.056, back: 0.055),
        Row(y: 0.120, rx: 0.051, front: 0.050, back: 0.052),
        Row(y: 0.168, rx: 0.049, front: 0.047, back: 0.051),
        Row(y: 0.172, rx: 0.047, front: 0.045, back: 0.049),
    ], jersey: true)

    /// The bare upper arm below the cuff, rounding into the elbow.
    static let upperArmBare: SCNGeometry = armLathe([
        Row(y: 0.170, rx: 0.046, front: 0.044, back: 0.048),
        Row(y: 0.230, rx: 0.044, front: 0.042, back: 0.047),
        Row(y: 0.290, rx: 0.042, front: 0.040, back: 0.043),
        Row(y: 0.312, rx: 0.036, front: 0.035, back: 0.037),
        Row(y: 0.326, rx: 0.020, front: 0.020, back: 0.021),
    ], jersey: false)

    /// Forearm: fullest just below the elbow, slim at the wrist.
    static let forearmMesh: SCNGeometry = armLathe([
        Row(y: -0.024, rx: 0.028, front: 0.028, back: 0.029),
        Row(y: 0.000, rx: 0.040, front: 0.040, back: 0.042),
        Row(y: 0.045, rx: 0.045, front: 0.045, back: 0.047),
        Row(y: 0.120, rx: 0.039, front: 0.038, back: 0.040),
        Row(y: 0.200, rx: 0.033, front: 0.032, back: 0.034),
        Row(y: 0.270, rx: 0.029, front: 0.028, back: 0.030),
        Row(y: 0.284, rx: 0.016, front: 0.016, back: 0.016),
    ], jersey: false)

    /// A point on a row, `a` radians round (sin > 0 behind, sin < 0 in front; the front is at 3π/2).
    static func point(_ r: Row, _ a: Float, groove: Float = 0) -> SIMD3<Float> {
        let c = cos(a), sn = sin(a)
        let d = sn * (r.front + r.back) / 2 + sn * sn * (r.back - r.front) / 2
        let k = r.rx > 0 ? 1 + groove / r.rx : 1
        return SIMD3(c * r.rx * k, r.y, r.cz + d * k)
    }

    static func lathe(_ rows: [Row], sides: Int, groove: ((Int, Float) -> Float)? = nil) -> SCNGeometry {
        var grid: [[SIMD3<Float>]] = []
        for (i, r) in rows.enumerated() {
            grid.append((0..<sides).map { j in
                let a = Float(j) / Float(sides) * 2 * .pi
                return point(r, a, groove: groove?(i, a) ?? 0)
            })
        }
        var mesh = LegMesh()
        mesh.surface(grid, closed: true, bands: Array(repeating: .skin, count: rows.count - 1)) { i, p in
            p - SIMD3(0, rows[i].y, rows[i].cz)
        }
        return mesh.geometry()
    }

    /// An arm bone's lathe. Sleeves carry jersey texture coordinates (a band of the pattern round the arm).
    static func armLathe(_ rows: [Row], jersey: Bool) -> SCNGeometry {
        let sides = 14
        var grid: [[SIMD3<Float>]] = []
        for r in rows { grid.append((0..<sides).map { point(r, Float($0) / Float(sides) * 2 * .pi) }) }
        var mesh = LegMesh()
        if jersey {
            mesh.surface(grid, closed: true, uv: { i, j in SIMD2(Float(j) / Float(sides), 0.12 + rows[i].y * 0.9) }) { i, p in
                p - SIMD3(0, rows[i].y, rows[i].cz)
            }
        } else {
            mesh.surface(grid, closed: true, bands: Array(repeating: .skin, count: rows.count - 1)) { i, p in
                p - SIMD3(0, rows[i].y, rows[i].cz)
            }
        }
        return mesh.geometry()
    }
}

// MARK: - Torso

/// The rider's torso: jersey from the shoulders to a hem over the hips, bib shorts below. Turned on a lathe round a
/// spine from the shoulders to just under the hip joints, so the hips sit in the middle of the pelvis: the back runs
/// straight down to the glutes, the end of the lathe rounds off as the glutes just over the back of the saddle, and
/// the seat of the shorts rests on the saddle. Built once in the bike's frame and shared.
@MainActor
private enum TorsoKit {
    /// A cross-section `t` metres down the spine from the shoulders: half-width, depth in front of and behind it,
    /// and how far the section sits behind the spine (the arch of a rider's back).
    struct Section {
        var t, rx, front, back: Float
        var shift: Float = 0
    }

    static let shoulder = SIMD3<Float>(0, 1.37, -0.27)
    /// Down the spine, 28° below level, and the way the back faces (perpendicular to it, up and behind).
    static let axis = SIMD3<Float>(0, -sin(28 * Float.pi / 180), cos(28 * Float.pi / 180))
    static let backward = SIMD3<Float>(0, axis.z, -axis.y)
    /// The shoulder cap's length along the spine: a shallow dome, the slope of the trapezius from the neck out.
    static let topCap: Float = 0.10
    /// How far the glutes round off behind the last section, and the shallow groove between them.
    static let seatCap: Float = 0.088
    static let cleft: Float = 0.14
    /// The hem: the row where jersey gives way to shorts, lower at the back (over the top of the glutes) than the front.
    static let hem: Float = 0.52
    static let hemSkew: Float = 0.025
    static let hemLip: Float = 0.003
    /// The torso's length as a capsule, top cap to bottom cap: jersey patterns are laid out over it.
    static let patternLength: Float = 0.874
    static let sides = 16

    /// A rider's torso down the spine: a flat upper chest across the shoulders, the chest fullest over the pecs,
    /// narrowing through the ribs to a waist, then the hips (as wide as the tops of the thighs). The back arches
    /// (sections shift behind the spine through the middle), as it does crouched over the bars. The last two
    /// sections are where the seat of the shorts meets the saddle, so they stay put.
    static let sections: [Section] = [
        Section(t: 0.00, rx: 0.200, front: 0.106, back: 0.100),
        Section(t: 0.10, rx: 0.190, front: 0.126, back: 0.108, shift: 0.004),
        Section(t: 0.22, rx: 0.166, front: 0.114, back: 0.116, shift: 0.011),
        Section(t: 0.33, rx: 0.148, front: 0.095, back: 0.118, shift: 0.013),
        Section(t: 0.44, rx: 0.166, front: 0.090, back: 0.121, shift: 0.007),
        Section(t: 0.52, rx: 0.175, front: 0.098, back: 0.121),
        Section(t: 0.585, rx: 0.172, front: 0.086, back: 0.118),
    ]
    static let rows: [Float] = [0, 0.05, 0.10, 0.15, 0.20, 0.25, 0.30, 0.34, 0.38, 0.42, 0.46, 0.49, hem, 0.55, 0.585]

    static let mesh: SCNGeometry = build()
    static let saddle: SCNGeometry = buildSaddle()

    static func point(_ t: Float) -> SIMD3<Float> { shoulder + axis * t }

    /// Smooth (Catmull-Rom) through the sections.
    static func section(_ t: Float) -> Section {
        let s = sections
        guard t > s[0].t else { return s[0] }
        guard t < s[s.count - 1].t else { return s[s.count - 1] }
        var i = 0
        while s[i + 1].t < t { i += 1 }
        let a = s[i], b = s[i + 1]
        let h = b.t - a.t, u = (t - a.t) / h
        func tangent(_ k: Int, _ f: (Section) -> Float) -> Float {
            let lo = s[max(k - 1, 0)], hi = s[min(k + 1, s.count - 1)]
            return (f(hi) - f(lo)) / (hi.t - lo.t)
        }
        func hermite(_ f: (Section) -> Float) -> Float {
            let u2 = u * u, u3 = u2 * u
            return (2 * u3 - 3 * u2 + 1) * f(a) + (u3 - 2 * u2 + u) * h * tangent(i, f)
                + (-2 * u3 + 3 * u2) * f(b) + (u3 - u2) * h * tangent(i + 1, f)
        }
        return Section(t: t, rx: hermite(\.rx), front: hermite(\.front), back: hermite(\.back), shift: hermite(\.shift))
    }

    /// A point on the section at `t`, `a` radians round from the rider's right (π/2 is the back, 3π/2 the front).
    static func ring(_ t: Float, _ a: Float, scale k: Float = 1, along e: Float = 0) -> SIMD3<Float> {
        let s = section(t)
        let c = cos(a), sn = sin(a)
        let d = sn * (s.front + s.back) / 2 + sn * sn * (s.back - s.front) / 2
        return point(t) + axis * e + SIMD3(c * s.rx * k, 0, 0) + backward * (d * k + s.shift * k)
    }

    // MARK: Build

    static func build() -> SCNGeometry {
        let m = sides
        let end = sections[sections.count - 1].t
        // Columns start at the front and run towards the rider's left, as a capsule's texture does; the seam column
        // is repeated so the pattern wraps cleanly.
        let angles = (0...m).map { 1.5 * Float.pi - Float($0) / Float(m) * 2 * .pi }
        var grid: [[SIMD3<Float>]] = [], vs: [[Float]] = []
        // Shoulder cap.
        let capRings = 5
        for k in stride(from: capRings, to: 0, by: -1) {
            let phi = Float(k) / Float(capRings) * .pi / 2
            grid.append(angles.map { ring(0, $0, scale: cos(phi), along: -topCap * sin(phi)) })
            vs.append(angles.map { _ in topCap * (1 - phi / (.pi / 2)) / patternLength })
        }
        // Body. Rows round the hem lean back (lower at the back), easing to square at the shoulders and the seat.
        var hemRow = 0
        for t in rows {
            let w = t <= hem ? sstep(0.25, hem, t) : 1 - (t - hem) / (end - hem)
            let ts = angles.map { t + hemSkew * w * sin($0) }
            if t == hem { hemRow = grid.count }
            grid.append(zip(ts, angles).map { ring($0, $1) })
            vs.append(ts.map { (topCap + $0) / patternLength })
        }
        // The glutes: the last section rounded off backwards, with a shallow groove down the middle.
        let seatRings = 6
        for k in 1...seatRings {
            let phi = Float(k) / Float(seatRings) * .pi / 2
            grid.append(angles.map { a in
                let x = cos(a) * section(end).rx * cos(phi)
                let groove = 1 - cleft * exp(-(x * x) / (0.045 * 0.045))
                return ring(end, a, scale: cos(phi), along: seatCap * sin(phi) * groove)
            })
            vs.append(angles.map { _ in 1 })
        }

        // Normals across the grid (the seam column closes the ring), pointing away from the spine.
        let n = grid.count
        var normals = grid
        for i in 0..<n {
            for j in 0...m {
                let jp = (j + 1) % m, jm = (j + m - 1) % m
                let along = grid[min(i + 1, n - 1)][j] - grid[max(i - 1, 0)][j]
                let round = grid[i][jp] - grid[i][jm]
                var v = simd_cross(along, round)
                let centre = i < capRings ? shoulder : (i >= n - seatRings ? point(end) : point(rows[min(i - capRings, rows.count - 1)]))
                let out = grid[i][j] - SIMD3(0, centre.y, centre.z)
                if simd_length_squared(v) < 1e-12 { v = out }
                if simd_dot(v, out) < 0 { v = -v }
                normals[i][j] = simd_normalize(v)
            }
        }

        var positions: [SIMD3<Float>] = [], nrm: [SIMD3<Float>] = [], uvs: [SIMD2<Float>] = []
        var jersey: [UInt16] = [], shorts: [UInt16] = []
        let shortsUV = SIMD2<Float>(0.5, (Float(LegKit.Band.shorts.rawValue) + 0.5) / Float(LegKit.Band.rows))
        var rowStart = [Int](repeating: 0, count: n)
        var hemShorts = 0
        for i in 0..<n {
            let isJersey = i <= hemRow
            rowStart[i] = positions.count
            for j in 0...m {
                var p = grid[i][j]
                if i == hemRow { p += normals[i][j] * hemLip }
                positions.append(p)
                nrm.append(normals[i][j])
                uvs.append(isJersey ? SIMD2(Float(j) / Float(m), vs[i][j]) : shortsUV)
            }
            if i == hemRow {
                // The same row again in shorts, tucked under the hem.
                hemShorts = positions.count
                for j in 0...m {
                    positions.append(grid[i][j])
                    nrm.append(normals[i][j])
                    uvs.append(shortsUV)
                }
            }
        }
        func tri(_ a: Int, _ b: Int, _ c: Int, into list: inout [UInt16]) {
            let pa = positions[a], pb = positions[b], pc = positions[c]
            let face = simd_cross(pb - pa, pc - pa)
            guard simd_length_squared(face) > 1e-14 else { return }
            if simd_dot(face, nrm[a] + nrm[b] + nrm[c]) < 0 { list += [UInt16(a), UInt16(c), UInt16(b)] } else { list += [UInt16(a), UInt16(b), UInt16(c)] }
        }
        for i in 0..<(n - 1) {
            let a = i == hemRow ? hemShorts : rowStart[i], b = rowStart[i + 1]
            for j in 0..<m {
                if i < hemRow {
                    tri(a + j, b + j, a + j + 1, into: &jersey)
                    tri(a + j + 1, b + j, b + j + 1, into: &jersey)
                } else {
                    tri(a + j, b + j, a + j + 1, into: &shorts)
                    tri(a + j + 1, b + j, b + j + 1, into: &shorts)
                }
            }
        }
        func source<T>(_ array: [T], _ semantic: SCNGeometrySource.Semantic, components: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: array.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: semantic, vectorCount: array.count,
                              usesFloatComponents: true, componentsPerVector: components, bytesPerComponent: 4, dataOffset: 0,
                              dataStride: MemoryLayout<T>.stride)
        }
        func element(_ list: [UInt16]) -> SCNGeometryElement {
            SCNGeometryElement(data: list.withUnsafeBufferPointer { Data(buffer: $0) }, primitiveType: .triangles,
                               primitiveCount: list.count / 3, bytesPerIndex: 2)
        }
        return SCNGeometry(sources: [source(positions, .vertex, components: 3), source(nrm, .normal, components: 3),
                                     source(uvs, .texcoord, components: 2)], elements: [element(jersey), element(shorts)])
    }

    /// A road saddle on the seatpost: a narrow nose the thighs pass either side of, widening to the platform the sit
    /// bones rest on, the shell rounded over the top. Keys run nose to tail: z, half-width, top, thickness.
    static func buildSaddle() -> SCNGeometry {
        let keys: [SIMD4<Float>] = [
            SIMD4(0.075, 0.017, 1.009, 0.016), SIMD4(0.09, 0.021, 1.012, 0.020), SIMD4(0.13, 0.023, 1.014, 0.022),
            SIMD4(0.18, 0.030, 1.0145, 0.024), SIMD4(0.22, 0.046, 1.015, 0.026), SIMD4(0.26, 0.062, 1.0155, 0.028),
            SIMD4(0.30, 0.068, 1.016, 0.029), SIMD4(0.33, 0.065, 1.016, 0.029), SIMD4(0.345, 0.052, 1.0145, 0.026),
        ]
        let arc = 12
        func row(_ k: SIMD4<Float>, _ s: Float) -> [SIMD3<Float>] {
            (0..<arc).map { j in
                let a = Float(j) / Float(arc) * 2 * .pi
                let c = cos(a), sn = sin(a)
                let x = k.y * s * (c < 0 ? -1 : 1) * pow(abs(c), 0.6)
                // Rounded over the top, flatter underneath.
                let y = k.z - k.w / 2 + k.w / 2 * s * (sn < 0 ? -1 : 1) * pow(abs(sn), sn > 0 ? 0.8 : 0.4)
                return SIMD3(x, y, k.x)
            }
        }
        var grid: [[SIMD3<Float>]] = []
        let first = keys[0], last = keys[keys.count - 1]
        for s: Float in [0.2, 0.7] { grid.append(row(SIMD4(first.x - 0.008 * (1 - s), first.y, first.z, first.w), s)) }
        for k in keys { grid.append(row(k, 1)) }
        for s: Float in [0.7, 0.2] { grid.append(row(SIMD4(last.x + 0.008 * (1 - s), last.y, last.z, last.w), s)) }
        var mesh = LegMesh()
        mesh.surface(grid, closed: true, bands: Array(repeating: .sole, count: grid.count - 1)) { i, p in
            let k = keys[min(max(i - 2, 0), keys.count - 1)]
            return p - SIMD3(0, k.z - k.w / 2, p.z)
        }
        return mesh.geometry()
    }
}

/// Positions, normals and strip-texture coordinates for a leg piece.
private struct LegMesh {
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var uvs: [SIMD2<Float>] = []
    var indices: [UInt16] = []

    mutating func vertex(_ p: SIMD3<Float>, _ n: SIMD3<Float>, _ band: LegKit.Band) -> UInt16 {
        positions.append(p)
        normals.append(n)
        uvs.append(SIMD2(0.5, (Float(band.rawValue) + 0.5) / Float(LegKit.Band.rows)))
        return UInt16(positions.count - 1)
    }

    /// A triangle wound to face the way its vertex normals point; slivers at the poles are dropped.
    mutating func tri(_ a: UInt16, _ b: UInt16, _ c: UInt16) {
        let pa = positions[Int(a)], pb = positions[Int(b)], pc = positions[Int(c)]
        let face = simd_cross(pb - pa, pc - pa)
        guard simd_length_squared(face) > 1e-14 else { return }
        let n = normals[Int(a)] + normals[Int(b)] + normals[Int(c)]
        if simd_dot(face, n) < 0 { indices += [a, c, b] } else { indices += [a, b, c] }
    }

    /// A smooth surface through rows of points (rings round a limb, arcs over a shoe). The strip from row i to i + 1
    /// takes bands[i]; a row where the band changes is doubled so each side keeps its own colour.
    /// `outward(i, p)` points roughly out of the surface, to orient the normals.
    mutating func surface(_ rows: [[SIMD3<Float>]], closed: Bool, bands: [LegKit.Band],
                          outward: (Int, SIMD3<Float>) -> SIMD3<Float>,
                          shade: (SIMD3<Float>, SIMD3<Float>) -> SIMD3<Float> = { _, n in n }) {
        let n = rows.count, m = rows[0].count
        var nrm = rows
        for i in 0..<n {
            for j in 0..<m {
                let alongRows = rows[min(i + 1, n - 1)][j] - rows[max(i - 1, 0)][j]
                let jp = closed ? (j + 1) % m : min(j + 1, m - 1)
                let jm = closed ? (j + m - 1) % m : max(j - 1, 0)
                let alongRow = rows[i][jp] - rows[i][jm]
                let hint = outward(i, rows[i][j])
                var v = simd_cross(alongRows, alongRow)
                if simd_length_squared(v) < 1e-14 { v = hint }
                if simd_dot(v, hint) < 0 { v = -v }
                nrm[i][j] = shade(rows[i][j], simd_normalize(v))
            }
        }
        var start = [UInt16](repeating: 0, count: n), end = [UInt16](repeating: 0, count: n)
        for i in 0..<n {
            let before = i > 0 ? bands[i - 1] : bands[0]
            let after = i < n - 1 ? bands[i] : before
            let base = UInt16(positions.count)
            for j in 0..<m { _ = vertex(rows[i][j], nrm[i][j], before) }
            end[i] = base
            start[i] = base
            if after != before {
                start[i] = UInt16(positions.count)
                for j in 0..<m { _ = vertex(rows[i][j], nrm[i][j], after) }
            }
        }
        for i in 0..<(n - 1) {
            let a = start[i], b = end[i + 1]
            for j in 0..<(closed ? m : m - 1) {
                let j0 = UInt16(j), j1 = UInt16((j + 1) % m)
                tri(a + j0, b + j0, a + j1)
                tri(a + j1, b + j0, b + j1)
            }
        }
    }

    /// A smooth surface with its own texture coordinates per point (one material, no band doubling).
    mutating func surface(_ rows: [[SIMD3<Float>]], closed: Bool, uv: (Int, Int) -> SIMD2<Float>,
                          outward: (Int, SIMD3<Float>) -> SIMD3<Float>) {
        let n = rows.count, m = rows[0].count
        var start = [UInt16](repeating: 0, count: n)
        for i in 0..<n {
            start[i] = UInt16(positions.count)
            for j in 0..<m {
                let alongRows = rows[min(i + 1, n - 1)][j] - rows[max(i - 1, 0)][j]
                let jp = closed ? (j + 1) % m : min(j + 1, m - 1)
                let jm = closed ? (j + m - 1) % m : max(j - 1, 0)
                let alongRow = rows[i][jp] - rows[i][jm]
                let hint = outward(i, rows[i][j])
                var v = simd_cross(alongRows, alongRow)
                if simd_length_squared(v) < 1e-14 { v = hint }
                if simd_dot(v, hint) < 0 { v = -v }
                positions.append(rows[i][j])
                normals.append(simd_normalize(v))
                uvs.append(uv(i, j))
            }
        }
        for i in 0..<(n - 1) {
            let a = start[i], b = start[i + 1]
            for j in 0..<(closed ? m : m - 1) {
                let j0 = UInt16(j), j1 = UInt16((j + 1) % m)
                tri(a + j0, b + j0, a + j1)
                tri(a + j1, b + j0, b + j1)
            }
        }
    }

    /// A flat quad: a–b one edge, c–d the opposite edge in the same order, facing roughly `facing`.
    mutating func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, facing: SIMD3<Float>, _ band: LegKit.Band) {
        var n = simd_cross(b - a, c - a)
        if simd_length_squared(n) < 1e-14 { n = simd_cross(d - c, b - d) }
        if simd_length_squared(n) < 1e-14 { n = facing }
        if simd_dot(n, facing) < 0 { n = -n }
        n = simd_normalize(n)
        let ia = vertex(a, n, band), ib = vertex(b, n, band), ic = vertex(c, n, band), id = vertex(d, n, band)
        tri(ia, ib, ic)
        tri(ib, id, ic)
    }

    mutating func box(min lo: SIMD3<Float>, max hi: SIMD3<Float>, _ band: LegKit.Band) {
        func p(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { SIMD3(x, y, z) }
        quad(p(lo.x, hi.y, lo.z), p(hi.x, hi.y, lo.z), p(lo.x, hi.y, hi.z), p(hi.x, hi.y, hi.z), facing: SIMD3(0, 1, 0), band)
        quad(p(lo.x, lo.y, lo.z), p(hi.x, lo.y, lo.z), p(lo.x, lo.y, hi.z), p(hi.x, lo.y, hi.z), facing: SIMD3(0, -1, 0), band)
        quad(p(lo.x, lo.y, lo.z), p(hi.x, lo.y, lo.z), p(lo.x, hi.y, lo.z), p(hi.x, hi.y, lo.z), facing: SIMD3(0, 0, -1), band)
        quad(p(lo.x, lo.y, hi.z), p(hi.x, lo.y, hi.z), p(lo.x, hi.y, hi.z), p(hi.x, hi.y, hi.z), facing: SIMD3(0, 0, 1), band)
        quad(p(lo.x, lo.y, lo.z), p(lo.x, hi.y, lo.z), p(lo.x, lo.y, hi.z), p(lo.x, hi.y, hi.z), facing: SIMD3(-1, 0, 0), band)
        quad(p(hi.x, lo.y, lo.z), p(hi.x, hi.y, lo.z), p(hi.x, lo.y, hi.z), p(hi.x, hi.y, hi.z), facing: SIMD3(1, 0, 0), band)
    }

    func geometry() -> SCNGeometry {
        func source<T>(_ array: [T], _ semantic: SCNGeometrySource.Semantic, components: Int) -> SCNGeometrySource {
            let data = array.withUnsafeBufferPointer { Data(buffer: $0) }
            return SCNGeometrySource(data: data, semantic: semantic, vectorCount: array.count, usesFloatComponents: true,
                                     componentsPerVector: components, bytesPerComponent: 4, dataOffset: 0,
                                     dataStride: MemoryLayout<T>.stride)
        }
        let element = SCNGeometryElement(data: indices.withUnsafeBufferPointer { Data(buffer: $0) }, primitiveType: .triangles,
                                         primitiveCount: indices.count / 3, bytesPerIndex: 2)
        return SCNGeometry(sources: [source(positions, .vertex, components: 3), source(normals, .normal, components: 3),
                                     source(uvs, .texcoord, components: 2)], elements: [element])
    }
}

extension UIColor {
    /// How bright its brightest channel is.
    var brightness: CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: nil)
        return max(r, g, b)
    }

    /// How far it is from another, channel by channel (0 the same).
    func apart(from other: UIColor) -> CGFloat {
        var a = (r: CGFloat(0), g: CGFloat(0), b: CGFloat(0)), o = a
        getRed(&a.r, green: &a.g, blue: &a.b, alpha: nil)
        other.getRed(&o.r, green: &o.g, blue: &o.b, alpha: nil)
        return (pow(a.r - o.r, 2) + pow(a.g - o.g, 2) + pow(a.b - o.b, 2)).squareRoot()
    }

    func blended(with other: UIColor, _ t: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: a1 + (a2 - a1) * t)
    }
}

extension Kit {
    /// How this kit dresses a rider in 3D.
    public var look: RiderNode.Look { RiderNode.Look(RiderLook(self)) }
}

extension RiderNode.Look {
    /// A rider's look as a ride describes it (`RiderLook`: colours as numbers, a map skin's pictures and armour by
    /// name), as the engine draws it: its colours, the skin's pictures read from its map's textures, and its armour as
    /// references into the map's library. The one place the two meet.
    public init(_ l: RiderLook) {
        self.init(jersey: UIColor(hex: l.jersey), skin: UIColor(hex: l.skin), helmet: l.helmet.map { UIColor(hex: $0) }, robot: l.robot,
                  pattern: l.pattern, accent: UIColor(hex: l.accent), shorts: UIColor(hex: l.shorts), socks: UIColor(hex: l.socks),
                  shoes: UIColor(hex: l.shoes), bike: UIColor(hex: l.bike), visor: l.visor.map { UIColor(hex: $0) }, pixelArt: l.pixelArt,
                  overJersey: l.overJersey, cuffs: l.cuffs, helmetShape: l.helmetShape)
        build = l.build
        frame = l.frame
        livery = l.livery
        tanWalls = l.tanWalls
        guard let source = l.source, let library = MapPlacements.library(id: source.map, dataFile: source.dataFile) else { return }
        if let t = l.jerseyTexture, let image = MapTextures.image(library, t) { jerseyImage = UIImage(cgImage: image) }
        if let t = l.jerseyTint, let image = MapTextures.image(library, t) { jerseyTint = UIImage(cgImage: image) }
        armour = l.armour.mapValues { library + ":" + $0 }
        hidesRider = l.hidesRider
        gear = l.gear.mapValues { library + ":" + $0 }
    }
}
