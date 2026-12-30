import Metal
import SceneKit
import Synchronization
import UIKit
import simd
import BikarCore
import BikarModelKit

/// What each graphics level (`GraphicsQuality`) draws, in one place. Ultra, for the newest chips, is Spectacular's look
/// further and finer: more pixels, scenery to 4 km and trees on two rings, and the most detailed
/// models (`.hi.obj`, `ModelLibrary`). Spectacular is the full look. Balanced drops the
/// film effects (vignette) and anti-aliasing, renders fewer pixels, sees less far and keeps the sun's
/// shadows in their light version. Smooth is for the
/// A12/A13 iPhones and iPads: no post-processing at all (HDR and bloom are extra full-screen passes), about a third of
/// Spectacular's pixels, a short foggy view and the lightest roadside, so older GPUs hold their frame rate.
///
/// Every level but Ultra on a big budget renders below the screen's resolution (`pixelBudget`, `maxScale`). Where the
/// GPU can, MetalFX's spatial scaler brings the picture up to the screen's pixels (`upscaled`, `SceneUpscaler`), with
/// 2× anti-aliasing at least, 4× on Smooth (`upscaledAntialiasing`); elsewhere Core Animation stretches it.
public struct GraphicsProfile: Sendable {
    public let quality: GraphicsQuality
    /// Settings' Automatic: the frame-rate watchdog may lower the resolution (and then the frame rate) while frames are
    /// slow. A level the rider chose stays exactly as chosen.
    let adaptive: Bool

    init(_ quality: GraphicsQuality, adaptive: Bool = false) {
        self.quality = quality
        self.adaptive = adaptive
    }

    /// Spectacular's look or more: Ultra draws everything Spectacular does, further and finer.
    var full: Bool { quality == .ultra || quality == .spectacular }
    /// The newest chips' level: the most detailed models (`.hi.obj`) and the longest view.
    var ultra: Bool { quality == .ultra }

    /// The level for this ride: a launch flag wins over Settings. A level the rider chose is drawn as chosen, whatever
    /// happens. On Automatic it's the level recommended for this device, a level lower in Low Power Mode or when the
    /// device is already hot (it's throttling its GPU), and the frame-rate watchdog may lower the resolution as it rides.
    @MainActor public static func current(_ settings: AppSettings) -> GraphicsProfile {
        if let forced = LaunchFlags.graphics { return GraphicsProfile(forced) }
        guard settings.graphicsAutomatic else {
            // Ultra chosen on a device that can't draw it (settings restored from a newer one) draws Detailed.
            return GraphicsProfile(settings.graphics == .ultra && !GraphicsQuality.ultraCapable ? .spectacular : settings.graphics)
        }
        let level = GraphicsQuality.recommended
        return GraphicsProfile(strained ? level.lower : level, adaptive: true)
    }

    /// Low Power Mode, or the device is already hot.
    private static var strained: Bool {
        let info = ProcessInfo.processInfo
        return info.isLowPowerModeEnabled || info.thermalState == .serious || info.thermalState == .critical
    }

    /// The full map is drawn lighter, with 2× anti-aliasing rather than 4× and no reflection in the floor (the whole
    /// scene drawn again): on Moderate and Basic, and on any level in Low Power Mode or when the device is hot.
    @MainActor public static func lightMap(_ settings: AppSettings) -> Bool { lightMap(current(settings).quality, strained: strained) }
    static func lightMap(_ quality: GraphicsQuality, strained: Bool) -> Bool { strained || !GraphicsProfile(quality).full }

    // MARK: Render target

    var antialiasing: SCNAntialiasingMode {
        // 2× on Ultra too: with 4× the sun's shadows (laid over the picture from its depth) aren't drawn at all, and
        // Ultra's extra pixels already smooth its edges.
        guard !Self.off("msaa") else { return .none }
        if let n = LaunchFlags.samples { return n >= 4 ? .multisampling4X : n >= 2 ? .multisampling2X : .none }
        #if targetEnvironment(simulator)
        // The simulator has no MetalFX, but it stands for a phone, whose picture is anti-aliased for it. (It draws 1 or 4
        // samples and nothing between: only Smooth's shows here.)
        if !full { return Self.scaledSamples(quality) }
        #endif
        #if targetEnvironment(macCatalyst)
        // A Mac's Automatic isn't brought up by MetalFX (`upscaled`), which brings 2× to the lower levels elsewhere: an
        // Apple chip that has gone down a level keeps it here. (An Intel Mac has none.)
        if !full, adaptive, SceneUpscaler.supports(MTLCreateSystemDefaultDevice()) { return .multisampling2X }
        #endif
        return full ? .multisampling2X : .none
    }
    /// Frames a second: 120 on Ultra where the screen shows them (ProMotion iPhones, iPads and Macs), else 60.
    @MainActor var frameRate: Int {
        #if targetEnvironment(macCatalyst)
        // A Mac window can cross from ProMotion to a 60 Hz monitor. Keep
        // Automatic on a common cadence. Explicit Ultra can still use 120.
        if adaptive { return 60 }
        #endif
        return ultra && UIScreen.main.maximumFramesPerSecond >= 120 && !Self.off("120") ? 120 : 60
    }
    /// The render scale never goes above this (points to pixels).
    var maxScale: CGFloat {
        switch quality {
        case .ultra: 3
        // (Up to the budget would be 2.13 on an iPhone: a seventh more pixels, for detail MetalFX all but gives.)
        case .spectacular: 2
        // (A twenty-fifth fewer pixels than at 1.4 and 1.2, which pay for the smoother edges: `smoothsEdges`, `scaledSamples`.)
        case .balanced: 1.37
        case .smooth: 1.18
        }
    }
    /// Pixels to render: what an iPhone 17 Pro draws full screen at 2x, double that on an M-series iPad,
    /// and the iPhone's on an A-series iPad, whose GPU is smaller.
    @MainActor var pixelBudget: CGFloat {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-bikar-pixels"), i + 1 < a.count, let n = Double(a[i + 1]) { return CGFloat(n) }
        switch quality {
        case .balanced: return 720_000
        case .smooth:
            // An iPad's screen is twice an iPhone's ride view in points: the iPhone's budget drawn that large is soft.
            // Smooth has no full-screen passes, so its iPads (A12, A13) draw a third more.
            return UIDevice.current.userInterfaceIdiom == .pad ? 625_000 : 480_000
        case .ultra:
            #if targetEnvironment(macCatalyst)
            if adaptive { return Self.macPixels(gpu: MTLCreateSystemDefaultDevice()?.name ?? "") }
            #endif
            guard UIDevice.current.userInterfaceIdiom == .pad else { return 2_600_000 }
            let gpu = MTLCreateSystemDefaultDevice()?.name ?? ""
            return gpu.contains(" M") ? 4_600_000 : 2_400_000
        case .spectacular:
            guard UIDevice.current.userInterfaceIdiom == .pad else { return 1_600_000 }
            let gpu = MTLCreateSystemDefaultDevice()?.name ?? ""
            return gpu.contains(" M") ? 3_000_000 : 1_500_000
        }
    }
    /// What a Mac on Automatic draws at Ultra, 60 frames a second, stretched to its window by Core Animation: on a plain M chip
    /// what Detailed draws on one, and on a Pro, Max or Ultra, with twice the GPU or more, what an M-series iPad draws
    /// at twice the frames. (At 2 million, a full-screen ride on a MacBook Pro is drawn at 1.2 pixels a point and shown
    /// at 2, everything smeared.) The watchdog takes it down where that's too much.
    static func macPixels(gpu: String) -> CGFloat {
        ["Pro", "Max", "Ultra"].contains { gpu.hasSuffix(" " + $0) } ? 4_600_000 : 3_000_000
    }
    /// The frame-rate watchdog may go this far below the budget's scale when frames are slow.
    var minQuality: CGFloat { quality == .smooth ? 0.7 : 0.6 }
    /// Whether the ride's picture is brought up to the screen's resolution with MetalFX's spatial scaler
    /// (`SceneUpscaler`) rather than stretched by Core Animation: where the GPU can run it (Apple's chips, not an Intel
    /// Mac or the simulator), and the level's budget renders below the screen's resolution on a view the size of the
    /// screen, which on a phone or an iPad is every level but Ultra on a big enough budget. Decided once, when the view
    /// is made; `-bikar-metalfx on|off` decides for a launch.
    @MainActor var upscaled: Bool {
        #if targetEnvironment(macCatalyst)
        // On a Mac the launch screen is not necessarily the ride window's.
        // Let SceneKit pace Automatic directly on its own surface. Avoid a
        // second display link, a full-frame copy and a screen-sized target.
        if adaptive && LaunchFlags.metalFX == nil { return false }
        #endif
        let screen = UIScreen.main
        let scale = BudgetedSCNView.scale(points: screen.bounds.width * screen.bounds.height, screen: screen.scale,
                                          maxScale: maxScale, budget: pixelBudget)
        return SceneUpscaler.wanted(belowScreen: scale < screen.scale - 0.01)
    }
    /// The anti-aliasing a picture brought up to the screen's resolution is drawn with: the level's own where it has
    /// some, and more where it has none. The scaler finds the edges in what it's given and sharpens them, so a jagged edge
    /// would come out a sharper jagged edge.
    var upscaledAntialiasing: SCNAntialiasingMode {
        antialiasing != .none || Self.off("msaa") || LaunchFlags.samples != nil ? antialiasing : Self.scaledSamples(quality)
    }
    /// 4× on Smooth: it draws the fewest pixels, so its edges need it most; it has no sun's shadows to lose by it (see
    /// `antialiasing`), and an Apple GPU keeps the samples in its tiles and shades a pixel once wherever no edge crosses it.
    private static func scaledSamples(_ q: GraphicsQuality) -> SCNAntialiasingMode { q == .smooth ? .multisampling4X : .multisampling2X }

    /// The edges multisampling leaves stepped are smoothed in the finished picture (`EdgeSmoothing`): a third of a
    /// millisecond or so on Spectacular's pixels, half that on Balanced's. Smooth has 4× instead.
    var smoothsEdges: Bool { quality != .smooth && !Self.off("edges") }

    // MARK: Camera effects

    /// HDR rendering with bloom: the neon glow. Off on Smooth, which also skips every other post effect.
    var hdr: Bool { quality != .smooth && !Self.off("hdr") }
    /// How far the glow spreads (pixels of blur): Balanced's is narrower, which is cheaper on its older chips and reads
    /// the same at its lower resolution.
    var bloomRadius: CGFloat { full ? 12 : 8 }
    /// The glow by day too. On a clear day next to nothing is bright enough to have one, and its passes are the dearest
    /// thing Balanced draws (over a tenth of the picture's time on the GPU), so there it comes with a low sun, rain and
    /// the night. (`-bikar-off clearday` has it all day, to compare.)
    var glowsByDay: Bool { full || Self.off("clearday") }
    /// A soft vignette on the higher settings, in the camera's existing full-screen pass.
    var filmEffects: Bool { full && !Self.off("film") }

    // MARK: How far

    /// Terrain detail rings (metres): full detail, then tiles two, four and eight times the size.
    var terrainRanges: [Float] {
        switch quality {
        case .ultra: [600, 1400, 2600, 4000]
        case .spectacular: [430, 980, 1800, 2700]
        case .balanced: [330, 700, 1300, 1900]
        case .smooth: [260, 520, 950, 1400]
        }
    }
    /// How far the country is drawn past the last ring, coarsely (`TerrainHorizon`): to the far plane on Spectacular and
    /// Ultra (some 100 tiles of 640 triangles on Ultra, a third of them in view); 0, no further than the rings, on
    /// the lower levels, whose fog closes there.
    var terrainHorizon: Float { full && !Self.off("horizon") ? Float(zFar) : 0 }
    /// How the hills are dressed (`HillLedges`, `HillDrifts`): how many levels of detail coarser than their own their ledges
    /// are drawn (nil for none), and the share of their drifts.
    var hills: (coarser: Int?, drifts: Float) {
        switch quality {
        case .ultra, .spectacular: (0, 1)
        case .balanced: (1, 0.5)
        case .smooth: (nil, 0)
        }
    }
    /// Trees and rocks on terrain tiles up to this detail level (0 = only the nearest ring).
    var terrainPropsUpTo: Int { ultra ? 2 : (full ? 1 : 0) }
    /// Roadside chunks (and the road surface itself) within this distance of the camera, to their nearest end.
    var dressingKeep: Float {
        switch quality {
        case .ultra: 2000
        case .spectacular: 1400
        case .balanced: 1000
        case .smooth: 750
        }
    }
    /// Where the fog closes completely (0 = never), just short of the last terrain ring, so its edge never shows.
    var fogEnd: Float { full ? 0 : terrainRanges[3] - 60 }
    /// Where the haze closes over everything (`WorldMaterials`' fog): `fogEnd`, and on the full levels just short of the
    /// far plane, so the last of the land and the sea go into the horizon's colour rather than end in an edge. It only
    /// overtakes the air's own haze in the last third or so of the way.
    var hazeEnd: Float { full ? Float(zFar) * 0.97 : fogEnd }
    /// Drifting cloud shadows over the ground (two noise lookups per pixel).
    var cloudShadows: Bool { quality != .smooth }
    /// The ground in photographs by kind (`GroundPhotos`): none on Smooth (the plain ground's grain); one picture a pixel
    /// at 256 px, no normal maps, on Balanced; the two strongest kinds blended, at 512 px, with normal maps close in, on
    /// Spectacular, further out and more sharply filtered on Ultra. `-bikar-off groundphotos` leaves them off.
    var groundPhotos: GroundPhotos.Level? {
        switch quality {
        case .smooth: nil
        case .balanced: GroundPhotos.Level(full: false, size: 256, reach: SIMD2(80, 160), bumps: .zero, anisotropy: 2)
        case .spectacular: GroundPhotos.Level(full: true, size: 512, reach: SIMD2(150, 260), bumps: SIMD2(35, 70), anisotropy: 8, crisp: 0.75)
        case .ultra: GroundPhotos.Level(full: true, size: 512, reach: SIMD2(220, 360), bumps: SIMD2(60, 110), anisotropy: 12, crisp: 0.8)
        }
    }
    /// The sun's shadows near the camera (riders, roadside trees, buildings): the things near the road are drawn a
    /// second time into a shadow map. `far` on Ultra, `full` on Spectacular; `light` on Balanced (one map a quarter
    /// the size over the nearest 50 m); none on Smooth. They're laid over the finished picture, haze and all, so their
    /// colour is the haze's (`RiderLights.shadowTint`), or a tree's far off on a misty hillside would stand out black.
    struct Shadows: Equatable, Sendable {
        /// How far from the camera they reach (metres).
        let distance: Float
        let mapSize: Int
        let cascades: Int
        let samples: Int
        static let far = Shadows(distance: 150, mapSize: 2048, cascades: 3, samples: 4)
        static let full = Shadows(distance: 90, mapSize: 2048, cascades: 2, samples: 4)
        static let light = Shadows(distance: 50, mapSize: 1024, cascades: 1, samples: 2)
    }
    var sunShadows: Shadows? {
        guard quality != .smooth, !Self.off("shadows") else { return nil }
        return ultra ? .far : full ? .full : .light
    }
    var shadows: Bool { sunShadows != nil }
    /// How far off (metres) the grass and flowers by the road start to sink into the ground, and where the last is gone: about
    /// where a flower's head comes down to a pixel of this level's. Further off, they'd be loose dots that come and go.
    var coverReach: SIMD2<Float> {
        Self.off("coverreach") ? SIMD2(1e6, 2e6) : quality == .smooth ? SIMD2(28, 44) : SIMD2(44, 60)
    }
    /// The most of the riders on a Just ride who keep within a dozen metres of you (`RideCompany`). Basic's are a pair ahead
    /// and a pair behind the camera, all in the far model or not drawn at all.
    public var closeRiders: Int { full ? 8 : quality == .balanced ? 6 : 4 }
    /// How far from the camera a rider steps down to their far model, and to their distant one (metres). A bunch in
    /// full would be most of what Basic draws, on about a third of Detailed's pixels, where the far model reads the
    /// same from 5 m.
    var riderRanges: [Float] {
        switch quality {
        case .ultra, .spectacular: RiderModel.ranges
        case .balanced: [9, 40]
        case .smooth: [5, 25]
        }
    }
    /// A real city's buildings, street furniture and trees in full within this distance of each 700 m block of it
    /// (`CityLOD`), and back to their far versions a little further out. A full block is most of what a city street
    /// draws, and beyond a couple of hundred metres the far version reads the same at the lower levels' resolutions.
    var cityNear: (near: Float, release: Float) {
        switch quality {
        case .ultra, .spectacular: (380, 450)
        case .balanced: (280, 340)
        case .smooth: (200, 250)
        }
    }
    /// For measuring what each part costs on a device: `-bikar-off shadows,msaa,hdr,film` and `-bikar-pixels <n>`.
    static func off(_ what: String) -> Bool {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-bikar-off"), i + 1 < a.count else { return false }
        return a[i + 1].split(separator: ",").contains(Substring(what))
    }
    /// A real city's trees away from the road (whole woods in the parks), against Spectacular; the ones beside the
    /// road are always there.
    var cityTrees: Float {
        switch quality {
        case .ultra, .spectacular: 1
        case .balanced: 0.65
        case .smooth: 0.45
        }
    }
    /// Rain, snow and dust: how many particles, against Spectacular.
    var particles: Float {
        switch quality {
        case .ultra: 1.4
        case .spectacular: 1
        case .balanced: 0.6
        case .smooth: 0.35
        }
    }
    /// The pools of light the other riders' lamps throw on the road at night (blended quads).
    var riderLightPools: Bool { quality != .smooth }
    /// The far clipping plane. Spectacular keeps the distant landmarks; the others stop a little past their last
    /// terrain ring, which also gives the depth buffer more precision close up.
    var zFar: Double {
        switch quality {
        case .ultra: 9000
        case .spectacular: 6000
        case .balanced: 4500
        case .smooth: 3000
        }
    }
}

/// The steps Automatic settled at on this device, by graphics level (`FrameGovernor.settled`), so that the next ride
/// starts there. Kept on the device: another has its own.
enum SettledSteps {
    /// By level and how many steps its ladder has: one that changes (a new version's, another size of window's) starts afresh.
    private static func key(_ q: GraphicsQuality, _ g: FrameGovernor) -> String { "bikar.graphics.settled.\(q.rawValue).\(g.steps.count)" }

    static func of(_ q: GraphicsQuality, _ g: FrameGovernor, in store: UserDefaults = .standard) -> Int? {
        store.object(forKey: key(q, g)) as? Int
    }

    static func keep(_ q: GraphicsQuality, _ g: FrameGovernor, in store: UserDefaults = .standard) {
        guard let settled = g.settled else { return }
        if settled > 0 { store.set(settled, forKey: key(q, g)) } else { store.removeObject(forKey: key(q, g)) }
    }
}

/// The picture's finish under a sky (theme.json's `post.grade`): exposure, warmth, how strong the colours, how far apart
/// the darks and lights, how the brightest end. Without one it's the same all day, the engine's own. One curve for every
/// level (`WorldShaders.gradeDecl`): the camera's last pass reads it from a table (`GradeTable`), Basic's shaders work it out.
struct PostGrade: Equatable, Sendable {
    /// The numbers of the look now, and the ones that are the same all day.
    var look = MapTheme.Grade.Look()
    var shoulder = MapTheme.Grade().shoulder, hue = MapTheme.Grade().hue
    /// What its numbers are when it's done with them: P3's, on a screen that shows it.
    var numbers = WideColour.Numbers.srgb
    /// How much of it Basic draws in its shaders (`basicMatrix`).
    var basic = 0.0

    init() {}

    /// Each time of day's look, by how much of it the sky is: night by the sky's own measure (a sunset's is 0.55, a wet day's
    /// 0.6); sunrise or sunset (`morning`) as the sun sinks from about 20 degrees up to 4; the day's for the rest; then rain's over them, by how wet it is.
    /// The grid country has its own (`post.grade.grid`, or the engine's), which its neon is drawn for.
    init(theme: MapTheme.Grade?, sky a: Atmosphere, morning: Bool, grid: Bool = false) {
        guard let theme else { return }
        shoulder = theme.shoulder
        hue = theme.hue
        basic = theme.basic
        guard !grid else {
            look = theme.grid ?? look
            return
        }
        let night = smooth01((Double(a.night) - 0.6) / 0.4)
        let low = (1 - night) * (1 - smooth01((Double(a.sunDir.y) - 0.07) / 0.28))
        look = theme.day.towards(morning ? theme.sunrise : theme.sunset, night < 1 ? low / (1 - night) : 0).towards(theme.night, night)
        if let rain = theme.rain { look = look.towards(rain, Double(min(max(a.wet, 0), 1))) }
    }

    /// As the curve reads it (`bkGrade`): the exposure and warmth's gains, and 1 for on; the saturation, the vibrance, and
    /// the curve's top and knee; its foot, the shoulder, the room over it, how much hue the brightest keep;
    /// and what the numbers are at the end.
    var matrix: simd_float4x4 { matrix(1) }

    /// Basic's share of it (`basic`): zeros for none (but what the numbers are).
    var basicMatrix: simd_float4x4 {
        basic > 0 ? matrix(basic) : simd_float4x4(.zero, .zero, .zero, SIMD4(numbers.rawValue, 0, 0, 0))
    }

    private func matrix(_ share: Double) -> simd_float4x4 {
        let k = MapTheme.Grade.Look.none.towards(look, share)
        // Warmth takes from blue what it gives red, at the same brightness.
        let red = 1 + 0.22 * k.warmth, blue = 1 - 0.23 * k.warmth
        let gain = k.exposure / (red * 0.2126 + 0.7152 + blue * 0.0722)
        // The curve is a gain of (top·l + foot) / (l + knee): `blacks` at black, 1 at a grey of 0.18, `top` far above it, and
        // `contrast` its slope (in stops) at that grey.
        let blacks = min(k.blacks, 1 - 1.5 * k.contrast)
        let over = k.contrast > 0 ? k.contrast / (1 - k.contrast / (1 - blacks)) : 0
        let knee = k.contrast > 0 ? Self.grey * over / (1 - blacks) : 1
        let foot = k.contrast > 0 ? knee * blacks : 1
        func v(_ x: Double, _ y: Double, _ z: Double, _ w: Double) -> SIMD4<Float> { SIMD4(Float(x), Float(y), Float(z), Float(w)) }
        return simd_float4x4(v(red * gain, gain, blue * gain, 1),
                             // (6.75: a colour a third of the way to its strongest gets the whole of the vibrance.)
                             v(k.saturation, k.vibrance * 6.75, 1 + over, knee),
                             v(foot, min(shoulder, 0.99), 1 - min(shoulder, 0.99), hue), v(Double(numbers.rawValue), 0, 0, 0))
    }
    /// The grey the contrast turns about.
    static let grey = 0.18

    /// On a camera with effects (HDR), through its table; a camera without them is left alone. SceneKit's own numbers can't
    /// do it: it doesn't tone-map at all as it comes (its white point is 1), so whatever is brighter than the screen is cut
    /// off a channel at a time; its contrast turns about a half in linear light, a light grey, and hardly touches the darks.
    func put(on c: SCNCamera, table: MTLTexture?) {
        guard c.wantsHDR else { return }
        if let table {
            c.exposureOffset = CGFloat(log2(GradeTable.exposure))
            c.whitePoint = CGFloat(GradeTable.white)
            c.colorGrading.contents = table
        } else {
            c.saturation = CGFloat(look.saturation)
            c.contrast = CGFloat(look.contrast)
        }
    }

    /// How bright a thing must be to glow under a clear day's sky (`Atmosphere.make`).
    private static let clearDay = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false).bloomThreshold

    /// The glow round bright things: the sky's, by the look's share. What's bright enough to glow is measured after the
    /// table's exposure, so the threshold goes up with it: without that a white line and a rider's jersey glow by day.
    /// `byDay`: `GraphicsProfile.glowsByDay`; without it, a clear day's threshold has none (SceneKit then leaves its passes out).
    static func glow(_ a: Atmosphere, share: Float, byDay: Bool = true, on c: SCNCamera) {
        let there = byDay ? 1 : min(max((clearDay - a.bloomThreshold) / 0.1, 0), 1)
        c.bloomIntensity = CGFloat(a.bloomIntensity * share * there)
        c.bloomThreshold = CGFloat(a.bloomThreshold * (c.colorGrading.contents == nil ? 1 : GradeTable.exposure))
    }
}

/// The finish as a table the camera's last pass looks each pixel's colour up in (SceneKit's colour grading: a 3D texture).
///
/// SceneKit reads it by the picture's linear light from 0 to 1, evenly: too few steps in the darks, and nothing for what's
/// brighter than white. So its tone mapping goes first as a shaper: x becomes v(1 + v/w²)/(1 + v), v = `exposure`·x and w =
/// `white`, twice as fine in the darks, and the table undoes it before the curve. It also lands a texel's half off, which
/// the table allows for. It takes the place of the camera's saturation, contrast and white balance: no pass more.
final class GradeTable: @unchecked Sendable {
    static let exposure: Float = 2, white: Float = 8
    /// Entries a side: 2 MB in all.
    static let side = 64

    static let source = """
    #include <metal_stdlib>
    using namespace metal;
    \(WorldShaders.gradeDecl)
    kernel void bkGradeTable(texture3d<float, access::write> table [[texture(0)]], constant float4x4 &k [[buffer(0)]],
                             constant float2 &shape [[buffer(1)]], uint3 at [[thread_position_in_grid]]) {
        float3 y = (float3(at) + 0.5) / float(table.get_width());
        float a = 1.0 / (shape.y * shape.y);
        float3 v = (sqrt((1.0 - y) * (1.0 - y) + 4.0 * a * y) - (1.0 - y)) / (2.0 * a);
        // The first entry stands for everything under it too, down to black: nearer black than its own middle.
        v = select(v, v * 0.3, at == 0);
        table.write(float4(bkGrade(v / shape.x, k), 1.0), at);
    }
    """

    private let device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLComputePipelineState

    /// nil where the GPU can't make one: the camera then keeps to its own saturation and contrast.
    init?(_ device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device, let queue = device.makeCommandQueue(),
              let kernel = try? device.makeLibrary(source: Self.source, options: nil).makeFunction(name: "bkGradeTable"),
              let pipeline = try? device.makeComputePipelineState(function: kernel) else { return nil }
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
    }

    struct Made: @unchecked Sendable { let texture: MTLTexture }

    /// A grade's table, once the GPU has filled it in (well under a millisecond of its time): called on a thread of Metal's.
    func make(_ grade: PostGrade, done: @escaping @Sendable (Made) -> Void) {
        let d = MTLTextureDescriptor()
        d.textureType = .type3D
        d.pixelFormat = .rgba16Float
        d.width = Self.side
        d.height = Self.side
        d.depth = Self.side
        d.usage = [.shaderRead, .shaderWrite]
        d.storageMode = .private
        guard let texture = device.makeTexture(descriptor: d), let cb = queue.makeCommandBuffer(), let e = cb.makeComputeCommandEncoder() else { return }
        var k = grade.matrix, shape = SIMD2(Self.exposure, Self.white)
        e.setComputePipelineState(pipeline)
        e.setTexture(texture, index: 0)
        e.setBytes(&k, length: MemoryLayout.size(ofValue: k), index: 0)
        e.setBytes(&shape, length: MemoryLayout.size(ofValue: shape), index: 1)
        let w = pipeline.threadExecutionWidth
        e.dispatchThreadgroups(MTLSize(width: (Self.side + w - 1) / w, height: Self.side / 4, depth: Self.side / 4),
                               threadsPerThreadgroup: MTLSize(width: w, height: 4, depth: 4))
        e.endEncoding()
        let made = Made(texture: texture)
        cb.addCompletedHandler { if $0.status == .completed { done(made) } }
        cb.commit()
    }

    /// The same, waited for (a ride's first).
    func made(_ grade: PostGrade) -> MTLTexture? {
        let box = Box(), ready = DispatchSemaphore(value: 0)
        make(grade) { made in
            box.made.withLock { $0 = made }
            ready.signal()
        }
        _ = ready.wait(timeout: .now() + 1)
        return box.made.withLock { $0?.texture }
    }
    private final class Box: Sendable { let made = Mutex<Made?>(nil) }
}
