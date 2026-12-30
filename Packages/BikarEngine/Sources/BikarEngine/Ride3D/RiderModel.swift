import ModelIO
import SceneKit
import UIKit
import simd
import BikarCore
import BikarModelKit

/// The authored rider and bike (made in Blender: Tools/models/rider.py), in three levels of detail: `rider.usdz`
/// as ridden up close, `rider-far.usdz` for the pack, `rider-distant.usdz` for specks up the road. Each file holds
/// the same parts (body, bike, a wheel, the crank, a thigh, shin and shoe per leg, a space helmet), which `RiderNode`
/// stands and pedals exactly as it does its own code-built rider.
///
/// Read once and shared by every rider. To keep a rider to a dozen draw calls, the file's two dozen materials become
/// two: the jersey (which takes the kit's pattern) and a palette, a strip texture with a row per material name that
/// every other face samples, painted per rider in their colours (`paint`). Body and bike are merged into one mesh.
@MainActor
enum RiderModel {
    /// One level of detail: each part's mesh in the app's axes (y up, forward -z), ready to hang on a node.
    struct Level {
        /// Body and bike together: the jersey's faces (if `jersey`), then everything else on the palette.
        var statics: SCNGeometry?
        var jersey = false
        var wheel: SCNGeometry?
        /// The wheel's spokes on their own, where the near level's file has them (thin blades from the hub to the rim, in
        /// its metal): drawn smeared round as the wheel turns (`smear`). `spokes` of them.
        var blades: SCNGeometry?
        var spokes = 0
        var crank: SCNGeometry?
        /// [left, right].
        var thigh: [SCNGeometry?] = [nil, nil]
        var shin: [SCNGeometry?] = [nil, nil]
        var shoe: [SCNGeometry?] = [nil, nil]
        var helmet: SCNGeometry?
        /// Body and bike in each shape of helmet (`HelmetShape`), sharing one set of vertices: `statics` is the road one.
        /// Empty where the file's helmet is part of its body (the other worlds' riders).
        var helmets: [HelmetShape: SCNGeometry] { frames[.aero] ?? [:] }
        /// The same on each frame of bike (`BikeFrame`), all of them on the one set of vertices too.
        var frames: [BikeFrame: [HelmetShape: SCNGeometry]] = [:]
        /// The bike alone, without the body (on the palette): drawn in place of `statics` under armour that stands in
        /// for the body (a map skin's `hides`).
        var bikes: [BikeFrame: SCNGeometry] = [:]
        /// As ridden: both wheels, one helmet (the road one), one frame (the aero one), no space helmet.
        var triangles = 0
    }

    /// The parts of a rider in the order `RiderNode` holds their nodes.
    enum Slot: Int, CaseIterable {
        case statics, rearWheel, frontWheel, crank, thighL, shinL, shoeL, thighR, shinR, shoeR, helmet
    }

    /// Near, far, distant; nil if the model isn't in the bundle (the rider is then built in code). A missing far or
    /// distant file falls back to the next one in. `-bikar-rider-code` forces the code-built rider, for comparing.
    static var levels: [Level]? { hasFullest ? hiLevels ?? plainLevels : plainLevels }
    /// On Spectacular too, your own rider alone is in the most detailed model (`RiderNode.fullest`): it's in every frame.
    static var yoursInFull = false
    private static var hasFullest: Bool { ModelLibrary.prefersHi || yoursInFull }
    private static let plainLevels: [Level]? = {
        guard !ProcessInfo.processInfo.arguments.contains("-bikar-rider-code"), let near = level("rider") else { return nil }
        let far = level("rider-far") ?? near
        return [near, far, level("rider-distant") ?? far]
    }()
    /// Ultra's (`ModelLibrary.prefersHi`): `rider-hi.usdz` up close (Tools/models/rider_hi.py), the same far and distant
    /// riders. Loaded the first time an Ultra ride asks.
    private static let hiLevels: [Level]? = {
        guard let plain = plainLevels, let near = level("rider-hi") else { return nil }
        return [near] + plain.dropFirst()
    }()

    /// Camera distances (metres) at which a rider steps down a level, and the slack either side of each so a rider
    /// sitting on a threshold doesn't flicker between two. Detailed's and Ultra's; the lower levels' are nearer
    /// (`GraphicsProfile.riderRanges`).
    nonisolated static let ranges: [Float] = [15, 60]
    nonisolated static let slack: Float = 0.1

    /// The level to show at `distance` for a rider now showing `current`.
    nonisolated static func detail(at distance: Float, current: Int, ranges: [Float] = ranges) -> Int {
        var d = current
        while d < ranges.count, distance > ranges[d] * (1 + slack) { d += 1 }
        while d > 0, distance < ranges[d - 1] * (1 - slack) { d -= 1 }
        return d
    }

    // MARK: Builds

    private static var shaped: [RiderBuild: [Level]] = [:], shapedOrdinary: [RiderBuild: Level] = [:], shapedHi = false

    /// The rider's levels in a build (`RiderShape`), made the first time someone of that build rides.
    static func levels(_ b: RiderBuild) -> [Level]? {
        guard b != .average, let levels else { return levels }
        // (Made again if the most detailed model has come or gone since.)
        if shapedHi != hasFullest { shaped = [:]; shapedHi = hasFullest }
        if let hit = shaped[b] { return hit }
        let made = levels.map { RiderShape.shaped($0, b) }
        shaped[b] = made
        return made
    }

    private static func ordinary(_ b: RiderBuild) -> Level? {
        guard b != .average, let near = plainLevels?.first else { return plainLevels?.first }
        if let hit = shapedOrdinary[b] { return hit }
        let made = RiderShape.shaped(near, b)
        shapedOrdinary[b] = made
        return made
    }

    // MARK: Worlds

    /// The authored rider each changed world dresses its riders in past its warp gate (`WarpGates`): a pressure suit on
    /// Mars, a light-cycle and a suit with glowing seams in the Neon Quarter. Same parts, names and frames as
    /// `rider.usdz`, with the helmet built into the body. A world without an entry keeps the rider in their kit (with
    /// the space helmet on Mars); `-bikar-classic-looks` leaves out both.
    nonisolated static let worldModels: [Realm: String] = [.mars: "rider-mars", .neon: "rider-neon"]
    nonisolated static let classicLooks = ProcessInfo.processInfo.arguments.contains("-bikar-classic-looks")

    private static var worldLevels: [Realm: [Level]] = [:]

    /// This rider's own copies of the ordinary model close to, for all but the nearest few on Ultra (`RiderNode.Nearest`);
    /// nil where that's what `levels` has anyway.
    static func ordinaryNear(_ b: RiderBuild = .average, jersey: SCNMaterial, palette: SCNMaterial) -> [SCNGeometry?]? {
        guard hasFullest, hiLevels != nil, let near = ordinary(b) else { return nil }
        return own(near, jersey: jersey, palette: palette)
    }

    /// A world's levels of detail: its own model if it has one (loaded the first time it's asked for), else the rider's.
    static func levels(for realm: Realm) -> [Level]? {
        guard let levels, realm != .home, !classicLooks, let file = worldModels[realm] else { return levels }
        if let hit = worldLevels[realm] { return hit }
        guard let near = level(file) else { return levels }
        let far = level(file + "-far") ?? near
        let set = [near, far, level(file + "-distant") ?? far]
        worldLevels[realm] = set
        return set
    }

    /// Whether a world dresses its riders in a model of its own (else they ride as they are, in the space helmet on Mars).
    static func hasOwnModel(_ realm: Realm) -> Bool {
        guard levels != nil, realm != .home, !classicLooks, worldModels[realm] != nil else { return false }
        return levels(for: realm).map { $0.first?.statics !== levels?.first?.statics } ?? false
    }

    /// A rider's own copies of every level's parts (the vertex data is shared; only the material lists are theirs),
    /// by level then `Slot`.
    static func dress(_ b: RiderBuild = .average, jersey: SCNMaterial, palette: SCNMaterial) -> [[SCNGeometry?]]? {
        levels(b)?.map { own($0, jersey: jersey, palette: palette) }
    }

    /// The same for the model a world dresses its riders in (`levels(for:)`).
    static func dress(_ realm: Realm, jersey: SCNMaterial, palette: SCNMaterial) -> [[SCNGeometry?]]? {
        guard let levels = levels(for: realm) else { return nil }
        return levels.map { own($0, jersey: jersey, palette: palette) }
    }

    private static func own(_ level: Level, jersey: SCNMaterial, palette: SCNMaterial) -> [SCNGeometry?] {
        func own(_ g: SCNGeometry?, _ materials: [SCNMaterial]) -> SCNGeometry? {
            guard let copy = g?.copy() as? SCNGeometry else { return nil }
            copy.materials = materials
            return copy
        }
        let wheel = own(level.wheel, [palette])
        return [own(level.statics, level.jersey ? [jersey, palette] : [palette]), wheel, wheel, own(level.crank, [palette]),
                own(level.thigh[0], [palette]), own(level.shin[0], [palette]), own(level.shoe[0], [palette]),
                own(level.thigh[1], [palette]), own(level.shin[1], [palette]), own(level.shoe[1], [palette]),
                own(level.helmet, [palette])]
    }

    /// How far a blade of a wheel is smeared round either way, at `speed` metres a second: half of what it turns in a sixtieth
    /// of a second, and never past half way to the next blade, where they run together into an even haze. Drawn sharp,
    /// the blades would seem to stand still at 25 km/h and run backwards below it.
    nonisolated static func smear(speed: Double, radius: Float, spokes: Int) -> Float {
        min(abs(Float(speed)) / radius / 120, .pi / Float(max(spokes, 1)))
    }

    /// After a rider's pose: where they're drawn into the sun's shadow map (the only flat view they're in), they stand a little
    /// way down the sun's rays from where they are. What they throw on the road is the same, and nothing of a rider
    /// lies in their own shadow, which would begin in a ragged line down each limb, a little off where the light turns
    /// to shade, and draw a stripe there. (Not the tyres and the shoes, whose shadow would come away from them.)
    static func ownShade(jersey: Bool) -> String {
        func rows(_ names: [String]) -> String { names.compactMap { known.firstIndex(of: $0) }.map { "row == \($0)" }.joined(separator: " || ") }
        // (The higher up, the further, or the back's shadow would lie across the calves; never so far that it's under
        // the road.)
        let down = jersey ? "0.9" : "\(rows(["rubber", "sole", "shoes"])) ? 0.0 : (\(rows(["shorts", "shorts_side", "hem", "helmet", "helmet_stripe", "vent", "hair"])) ? 0.65 : 0.4)"
        return """

        if (scn_frame.projectionTransform[3][3] > 0.5) {
            \(jersey ? "" : "int row = int(_geometry.texcoords[0].y * \(Float(rowCount)));")
            float4 seen = scn_node.modelViewTransform * float4(_geometry.position.xyz, 1.0);
            seen.z -= \(jersey ? down : "(\(down))");
            _geometry.position.xyz = (scn_node.inverseModelViewTransform * seen).xyz;
        }
        """
    }

    /// The blades' material: the palette's, each blade opened out round the wheel by `wSmear.x` (radians) and as see-through
    /// as that makes it. Blended over what's behind it once the rest of the rider is drawn.
    static func bladeMaterial(_ palette: SCNMaterial) -> SCNMaterial {
        guard let m = palette.copy() as? SCNMaterial else { return palette }
        m.shaderModifiers = [.geometry: """
        #pragma arguments
        float4 wSmear;
        #pragma varyings
        float bkOpen;
        #pragma body
        float3 bp = _geometry.position.xyz;
        float side = _geometry.texcoords[0].x < 0.5 ? -1.0 : 1.0;
        // (The rims' name, out past the blades, less: it can still be made out up a climb.)
        // Never narrower than a pixel or so (as a wire is, `WorldShaders.wireShape`), but fainter: finer, they'd break
        // into specks.
        float off = max(length(bp.yz), 1e-4);
        float pixel = length((scn_node.modelViewTransform * float4(bp, 1.0)).xyz) * scn_frame.inverseResolution.y / scn_frame.projectionTransform[1][1];
        out.bkOpen = max(wSmear.x * off * (off > 0.271 ? 0.3 : 1.0), 1.2 * pixel - \(bladeWidth / 2));
        _geometry.position.xyz += float3(0.0, -bp.z, bp.y) * (side * out.bkOpen / off);
        """, .fragment: "#pragma arguments\n\(bladeArgs)\n#pragma body\n\(bladeBody)"]
        m.name = bladeName
        m.set("wSmear", .zero)
        m.isDoubleSided = false   // (the file has each blade's two faces: both drawn, it would be twice as solid)
        m.blendMode = .alpha
        m.transparency = 0.999   // (drawn with what's see-through, after everything solid)
        m.writesToDepthBuffer = false
        return m
    }
    /// The blades' fragment shader's part: how see-through they are, opened out by `bkOpen` metres either way. The world's fog, which
    /// takes the fragment shader's place, does it first (`WorldMaterials.fog`, by the material's name). (`transparent`: without
    /// it SceneKit blends by the material's transparency, not by what the shader gives, and a blade opened out is a solid sheet.)
    static let bladeName = "spokes"
    static let bladeArgs = "float4 wSmear;\n#pragma transparent\n#pragma varyings\nfloat bkOpen;"
    static let bladeBody = "_output.color *= \(bladeWidth) / (\(bladeWidth) + 2.0 * in.bkOpen);"
    /// A blade's width (metres; Tools/models/rider.py's `wheel`).
    private static let bladeWidth: Float = 0.006

    /// A rider's own copies of the home model's bike alone, by level (nil where a level has none): what `statics`
    /// becomes under armour that stands in for the body.
    static func bikes(_ f: BikeFrame = .aero, palette: SCNMaterial) -> [SCNGeometry?] {
        (levels ?? []).map { level in
            guard let copy = (level.bikes[f] ?? level.bikes[.aero])?.copy() as? SCNGeometry else { return nil }
            copy.materials = [palette]
            return copy
        }
    }

    /// A rider's own copies of the home model's body and one bike in each shape of helmet, by level (none where the file
    /// has only one): what `statics` is drawn as.
    static func helmets(_ b: RiderBuild = .average, _ f: BikeFrame = .aero, jersey: SCNMaterial, palette: SCNMaterial) -> [[HelmetShape: SCNGeometry]] {
        (levels(b) ?? []).map { own($0.frames[f] ?? $0.helmets, $0.jersey ? [jersey, palette] : [palette]) }
    }

    /// The same for `ordinaryNear`.
    static func ordinaryHelmets(_ b: RiderBuild = .average, _ f: BikeFrame = .aero, jersey: SCNMaterial, palette: SCNMaterial) -> [HelmetShape: SCNGeometry] {
        guard let near = ordinary(b) else { return [:] }
        return own(near.frames[f] ?? near.helmets, near.jersey ? [jersey, palette] : [palette])
    }

    private static func own(_ helmets: [HelmetShape: SCNGeometry], _ materials: [SCNMaterial]) -> [HelmetShape: SCNGeometry] {
        helmets.compactMapValues { g in
            guard let copy = g.copy() as? SCNGeometry else { return nil }
            copy.materials = materials
            return copy
        }
    }

    // MARK: Cloth

    /// Whether jerseys show their cloth (`clothe`): on Spectacular and Ultra, as each ride sets out.
    static var showsCloth = true
    /// How a jersey's cloth takes the light, whatever its design: its pockets, seams, zip and folds, a grey picture with a layout of
    /// its own (Base/textures/jersey-cloth.png, Tools/textures/make_jersey_cloth.py). One picture for every rider.
    /// (Uploaded here as RGBA: SceneKit asks Metal for a format it hasn't got when it's handed a grey PNG.)
    private static let cloth: MTLTexture? = Bundle.main.url(forResource: "jersey-cloth", withExtension: "png", subdirectory: BaseFolder.textures)
        .flatMap { UIImage(contentsOfFile: $0.path)?.cgImage }.flatMap { MapTextures.gpu($0, srgb: true) }

    /// A clothed jersey's name, and its part of the fragment shader (`WorldMaterials.fog` puts it in, by the name; off a ride it's on
    /// its own): plain cloth is 0.78 in the picture (make_jersey_cloth.py's FLAT), so a fold can be lighter too, and this lights it
    /// back up.
    static let clothName = "cloth"
    static let clothBody = "_output.color.rgb *= 1.282;\n"

    /// Lays the cloth over a jersey's material, or, `plain` (a map's pixel-art jerseys), leaves the design as it's drawn.
    static func clothe(_ jersey: SCNMaterial, plain: Bool) {
        guard showsCloth, !plain, levels != nil, let cloth else {
            jersey.multiply.contents = UIColor.white
            return
        }
        jersey.multiply.contents = cloth
        jersey.multiply.mappingChannel = 1
        jersey.multiply.wrapS = .repeat
        jersey.multiply.mipFilter = .linear
        // (Once: on a ride its shader has the fog in it from then on, and a rider can change kit there.)
        guard jersey.name != clothName, !RiderFinish.has(jersey) else { return }
        jersey.name = clothName
        jersey.shaderModifiers = [.fragment: clothBody]
    }

    // MARK: Palette

    /// The palette's rows, by the file's material names. "jersey" is there for jersey faces without texture
    /// coordinates; names the app doesn't know take the spare rows and keep the file's colour.
    nonisolated private static let known = ["skin", "lip", "mouth", "hair", "jersey", "jersey_trim", "shorts", "gripper", "socks", "sock_stripe",
                                "shoes", "sole", "strap", "glove", "helmet", "vent", "glasses", "frame", "accent", "carbon", "rubber",
                                "metal", "saddle", "bottle", "rim_light", "space_shell", "space_visor", "space_ring",
                                // The Mars suit (rider-mars) and the neon rider (rider-neon).
                                "suit", "suit_dark", "suit_pad", "seam", "knit", "boot", "neon_suit", "neon_panel", "neon_ring",
                                // The trim at the sleeves' hems and round the collar (`cuffBands`): neon on a world champion.
                                "cuff", "neon_core", "neon_glass", "neon_mirror", "rim_stripe",
                                // The shorts' side panels and their printed hems.
                                "shorts_side", "hem",
                                // The rims and the name on them, and the frame of the glasses.
                                "rim", "rim_wall", "rim_text", "lens_frame",
                                // The stripes and panels of a helmet, and the peak of a cap.
                                "helmet_stripe",
                                // The bike's paint by zones (`BikeLivery`): rider.py's `frame`.
                                "paint_top", "paint_head", "paint_fork", "paint_stay", "paint_lug", "paint_down", "paint_band",
                                "chrome"]
    nonisolated private static let rowCount = 64
    /// The palette's width: one colour across most rows, the neon cuffs' bands across the cuffs' row, and a bike's down tube
    /// from end to end across its own (`BikeLivery`): a step a centimetre, so a fade is smooth and a band's edge crisp.
    nonisolated static let columns = 60
    /// A place across a row, 0 to 1, held off its very ends: the palette goes round, and the bike's corners are marked two to the left.
    nonisolated private static func across(_ u: Float) -> Float { min(max(u, 0.5 / Float(columns)), 1 - 0.5 / Float(columns)) }
    /// A world champion's neon cuffs: bands across a cuff from one edge to the other, in Bikar's own neon (the app's
    /// Theme: magenta, violet, cyan, as the neon jersey's chevron), never the UCI's rainbow bands.
    static let neonCuffs: [UInt32] = [0xFF2E88, 0x8B5CFF, 0x22E4FF]
    nonisolated static let shortsRow = known.firstIndex(of: "shorts") ?? 0
    /// What each row's made of, for `RiderFinish`'s shader: x cloth, y skin and z metal.
    nonisolated static var finishes: [SIMD4<Float>] {
        let cloth: Set = ["shorts", "shorts_side", "hem", "neon_suit", "gripper", "socks", "sock_stripe", "glove", "jersey", "jersey_trim", "cuff", "suit", "suit_dark", "suit_pad", "knit", "boot"]
        let skin: Set = ["skin", "lip"], metal: Set = ["metal", "chrome", "space_ring", "neon_ring"]
        var out = [SIMD4<Float>](repeating: .zero, count: rowCount)
        for (i, n) in known.enumerated() { out[i] = SIMD4(cloth.contains(n) ? 1 : 0, skin.contains(n) ? 1 : 0, metal.contains(n) ? 1 : 0, 0) }
        return out
    }
    private static var rows: [String: Int] = Dictionary(uniqueKeysWithValues: known.enumerated().map { ($1, $0) })
    /// Each material's colour as the file has it (sRGB).
    private static var fileColours: [String: UIColor] = [:]

    private static func row(_ name: String) -> Int {
        if let r = rows[name] { return r }
        let r = min(rows.count, rowCount - 1)
        rows[name] = r
        return r
    }

    /// The palette's name where its paint and metal catch the sky (`glossBody`): on Spectacular and Ultra, as the cloth is.
    static let glossName = "gloss"
    /// The palette's part of the fragment shader (`WorldMaterials.fog` puts it in, by the material's name): whatever's painted
    /// shiny (its `shine`) gives back the sky's edge in the light's own colours, most where it turns away from you, and the
    /// low sun's glow where it faces it. Cloth, skin and rubber take none.
    static let glossBody = """
    {
        float shine = smoothstep(0.2, 0.7, _surface.specular.r);
        if (shine > 0.0) {
            float3 n = normalize(_surface.normal);
            float edge = pow(1.0 - saturate(dot(n, _surface.view)), 4.0);
            float3 back = (scn_frame.inverseViewTransform * float4(reflect(-_surface.view, n), 0.0)).xyz;
            float low = 1.0 - smoothstep(0.12, 0.6, wSun.y);
            float3 sky = wHorizon.rgb + wGlow.rgb * (pow(max(dot(back, wSun.xyz), 0.0), 6.0) * low);
            sky *= smoothstep(-0.25, 0.05, back.y) * (1.0 - 0.45 * smoothstep(0.1, 0.9, back.y));
            _output.color.rgb += sky * (shine * mix(0.03, 0.60, edge) * mix(0.35, 1.0, low));
        }
    }
    """

    /// A rider's palette material in their colours. Fog is added later like any other lit material.
    static func material(for look: RiderNode.Look) -> SCNMaterial {
        let m = SCNMaterial()
        if showsCloth { m.name = glossName }
        m.lightingModel = .blinn
        m.shininess = 0.45
        m.isDoubleSided = true
        for p in [m.diffuse, m.specular, m.emission] {
            p.magnificationFilter = .nearest
            p.minificationFilter = .nearest
            p.mipFilter = .none
            p.wrapS = .repeat
            p.wrapT = .clamp
        }
        paint(m, for: look)
        return m
    }

    /// Repaints a palette for a different rider: kit, skin, helmet, bike; a robot's metal skin and lit visor.
    static func paint(_ m: SCNMaterial, for look: RiderNode.Look) {
        struct Paint {
            var colour: UIColor
            var shine: CGFloat = 0.2
            var glow: UIColor = .black
        }
        var paints: [String: Paint] = [:]
        for (name, colour) in fileColours { paints[name] = Paint(colour: colour) }
        let skin = look.robot ? RiderNode.robotSkin : RiderFinish.skin(look.skin)
        let skinShine: CGFloat = look.robot ? 0.9 : 0.08
        let skinGlow: UIColor = look.robot ? skin.blended(with: .black, 0.96) : .black
        paints["skin"] = Paint(colour: skin, shine: skinShine, glow: skinGlow)
        paints["lip"] = Paint(colour: look.robot ? skin : skin.blended(with: UIColor(hex: 0xA8504E), 0.35), shine: look.robot ? 0.9 : 0.15, glow: skinGlow)
        paints["mouth"] = Paint(colour: look.robot ? skin : fileColours["mouth"] ?? UIColor(hex: 0x5E2B2B), shine: look.robot ? 0.9 : 0.05)
        paints["hair"] = Paint(colour: look.robot ? skin : look.hair, shine: look.robot ? 0.9 : 0.2)
        paints["jersey"] = Paint(colour: look.jersey, shine: 0.095, glow: look.jersey.blended(with: .black, 0.95))
        paints["jersey_trim"] = Paint(colour: look.accent, shine: 0.12)
        paints["cuff"] = Paint(colour: look.accent, shine: 0.12)
        // Black cloth in daylight is charcoal: never so dark that its folds are lost.
        let shorts = RiderFinish.lifted(look.shorts)
        paints["shorts"] = Paint(colour: shorts, shine: 0.16)
        paints["gripper"] = Paint(colour: shorts.blended(with: .white, 0.22), shine: 0.14)
        paints["shorts_side"] = Paint(colour: look.jersey.blended(with: shorts, 0.22), shine: 0.14)
        paints["hem"] = Paint(colour: shorts, shine: 0.14)
        paints["socks"] = Paint(colour: look.socks, shine: 0.05)
        paints["sock_stripe"] = Paint(colour: look.jersey, shine: 0.1)
        paints["shoes"] = Paint(colour: look.shoes, shine: 0.45)
        paints["sole"] = Paint(colour: UIColor(hex: 0x141418), shine: 0.2)
        paints["strap"] = Paint(colour: fileColours["strap"] ?? UIColor(hex: 0x2A2A30), shine: 0.5)
        paints["glove"] = Paint(colour: shorts.blended(with: .white, 0.08), shine: 0.14)
        paints["helmet"] = Paint(colour: look.helmet ?? look.jersey.blended(with: .white, 0.35), shine: 0.55)
        paints["helmet_stripe"] = Paint(colour: look.helmetStripe, shine: 0.55)
        paints["vent"] = Paint(colour: UIColor(hex: 0x10131A), shine: 0.04)
        // A robot's glasses are its visor: dark, and lit from inside.
        paints["glasses"] = look.robot ? Paint(colour: .black, shine: 1, glow: UIColor(hex: 0xFF2E4D)) : Paint(colour: look.lens, shine: 0.85)
        paints["lens_frame"] = Paint(colour: look.robot ? .black : look.accent, shine: 0.5)
        paints["frame"] = Paint(colour: look.bike, shine: 0.8)
        paints["accent"] = Paint(colour: look.jersey, shine: 0.8, glow: look.jersey.blended(with: .black, 0.92))
        let carbon = UIColor(hex: 0x1C1E26)
        paints["carbon"] = Paint(colour: carbon, shine: 0.9)
        paints["rubber"] = Paint(colour: UIColor(hex: 0x111114), shine: 0.05)
        paints["metal"] = Paint(colour: fileColours["metal"] ?? UIColor(hex: 0x9BA0A8), shine: 0.9)
        paints["saddle"] = Paint(colour: fileColours["saddle"] ?? UIColor(hex: 0x141418), shine: 0.1)
        paints["bottle"] = Paint(colour: fileColours["bottle"] ?? UIColor(hex: 0xF2F2F2), shine: 0.3)
        let bike = look.bikePaint(carbon: carbon)
        for (zone, colour) in bike.zones { paints[zone] = Paint(colour: colour, shine: 0.8) }
        paints["paint_down"] = Paint(colour: look.bike, shine: 0.8)
        for zone in ["paint_top", "paint_fork"] where look.livery == .plain { paints[zone] = paints["accent"] }
        paints["chrome"] = Paint(colour: fileColours["chrome"] ?? .lightGray, shine: 1)
        // The rims: bare carbon with the maker's name on, or in the kit's colour.
        let (rim, name, band) = look.rims(carbon: carbon)
        paints["rim"] = Paint(colour: rim, shine: rim == carbon ? 0.9 : 0.6)
        paints["rim_text"] = Paint(colour: name, shine: 0.4)
        // The band round the rims' inner edge, in the kit's colours: paint by day, and a line of light once it's dark.
        paints["rim_stripe"] = Paint(colour: band, shine: 0.6, glow: band == carbon ? .black : glowing(band).blended(with: .black, 0.8))
        // The rim's outer edge, where a tan tyre's sidewall shows: the rest of the wheel is then of its time, a silver rim.
        paints["rim_wall"] = paints["rim"]
        if look.tanWalls, let tan = RiderFinish.look.tanwall {
            let silver = paints["chrome"]?.colour ?? .lightGray
            paints["rim_wall"] = Paint(colour: UIColor(hex: tan), shine: 0.05)
            paints["rim"] = Paint(colour: silver.blended(with: carbon, 0.65), shine: 0.6)
            paints["rim_text"] = Paint(colour: carbon, shine: 0.05)
            // (Dulled: bright, its ring is the first thing you see in a bunch.)
            paints["rim_stripe"] = Paint(colour: silver.blended(with: carbon, 0.4), shine: 0.6)
        }
        // The neon rider's glowing lines: all glow, in the kit's colour, lit enough to glow whatever the kit (a black kit's lines glow grey).
        paints["rim_light"] = Paint(colour: .black, shine: 0, glow: glowing(look.jersey))
        paints["space_shell"] = Paint(colour: UIColor(hex: 0xDEE7F6), shine: 0.6)
        paints["space_visor"] = Paint(colour: UIColor(hex: 0x14161E), shine: 1, glow: UIColor(hex: 0x2A3C66).blended(with: .black, 0.75))
        paints["space_ring"] = Paint(colour: fileColours["space_ring"] ?? UIColor(hex: 0xB9BEC6), shine: 0.7)
        // The Mars suit: white, with the flank panels and shoulder patches in the rider's own colour, so you can tell who's
        // who in the pack; pads, seams, the knit neck seal and the boots as the file has them.
        paints["suit"] = Paint(colour: fileColours["suit"] ?? UIColor(hex: 0xDCE6F5), shine: 0.35)
        paints["suit_dark"] = Paint(colour: look.jersey.blended(with: .black, 0.3), shine: 0.3)
        paints["suit_pad"] = Paint(colour: fileColours["suit_pad"] ?? UIColor(hex: 0xC4C7CC), shine: 0.3)
        paints["seam"] = Paint(colour: fileColours["seam"] ?? UIColor(hex: 0x4A4D54), shine: 0.4)
        paints["knit"] = Paint(colour: fileColours["knit"] ?? UIColor(hex: 0x77797F), shine: 0.05)
        // (Matt, and charcoal in daylight: polished, an upright boot gives back the whole orange horizon and turns brown at its top.)
        paints["boot"] = Paint(colour: RiderFinish.lifted(fileColours["boot"] ?? UIColor(hex: 0x121216)), shine: 0.14)
        // A cool highlight inside the kit-coloured rails, also visible with dark kits.
        // The visor and its brighter upper reflection stay on the shared palette.
        let core = glowing(look.jersey).blended(with: .white, 0.62)
        paints["neon_core"] = Paint(colour: .black, shine: 0, glow: core)
        paints["neon_glass"] = Paint(colour: fileColours["neon_glass"] ?? .black, shine: 1)
        paints["neon_mirror"] = Paint(colour: fileColours["neon_mirror"] ?? .darkGray, shine: 1,
                                       glow: core.blended(with: .black, 0.76))
        paints["neon_suit"] = Paint(colour: fileColours["neon_suit"] ?? UIColor(hex: 0x16181F), shine: 0.3, glow: RiderFinish.suitGlow)
        paints["neon_panel"] = Paint(colour: fileColours["neon_panel"] ?? UIColor(hex: 0x2B2F39), shine: 0.35, glow: RiderFinish.suitGlow.blended(with: .black, 0.5))
        paints["neon_ring"] = Paint(colour: fileColours["neon_ring"] ?? UIColor(hex: 0x3C414B), shine: 0.8)

        let size = CGSize(width: columns, height: rowCount)
        var colours: [(Int, UIColor)] = [], shines: [(Int, UIColor)] = [], glows: [(Int, UIColor)] = []
        for (name, p) in paints {
            guard let row = rows[name] else { continue }
            colours.append((row, p.colour))
            shines.append((row, UIColor(white: p.shine, alpha: 1)))
            glows.append((row, p.glow))
        }
        func strip(_ fills: [(Int, UIColor)], bands: [String: [UIColor]] = [:]) -> UIImage {
            RetroTextures.render(size) { r in
                UIColor.black.setFill()
                r.fill(CGRect(origin: .zero, size: size))
                for (row, fill) in fills {
                    fill.setFill()
                    r.fill(CGRect(x: 0, y: row, width: columns, height: 1))
                }
                // A world champion's cuffs: the neon bands across the cuffs' row, edge to edge (`cuffBands` gives
                // each cuff its u across it).
                // And the stripes printed round the shorts' hems.
                for (name, bands) in bands {
                    guard let row = rows[name], !bands.isEmpty else { continue }
                    let w = CGFloat(columns) / CGFloat(bands.count)
                    for (k, c) in bands.enumerated() {
                        c.setFill()
                        r.fill(CGRect(x: CGFloat(k) * w, y: CGFloat(row), width: w, height: 1))
                    }
                }
            }
        }
        m.diffuse.contents = strip(colours, bands: ["cuff": look.cuffs ? neonCuffs.map { UIColor(hex: $0) } : [],
                                                         "hem": [look.jersey, shorts, look.accent, shorts, look.jersey], "paint_down": bike.down])
        m.specular.contents = strip(shines)
        m.emission.contents = strip(glows)
    }

    /// A kit colour as a light: its own hue, at least half bright.
    nonisolated static func glowing(_ c: UIColor) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard c.getHue(&h, saturation: &s, brightness: &b, alpha: &a), b < 0.5 else { return c }
        return UIColor(hue: h, saturation: s, brightness: 0.5, alpha: 1)
    }

    // MARK: Loading

    /// (x, y, z) in the file (Blender's axes: z up, forward +y) is (x, z, -y) in the app.
    private static let toApp = simd_float4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, 0, -1, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 0, 1)))

    /// A mesh being gathered: welded vertices (the file gives every triangle its own three), the jersey's triangles
    /// and the palette's.
    private struct Mesh {
        struct Vertex: Hashable {
            var p: SIMD3<Float>
            var n: SIMD3<Float>
            var uv: SIMD2<Float>
            /// What it does to its paint's colour: how open it is to the sky and the road, times its own tint (a warm knee, a dark
            /// hollow). The file's third and fourth texture coordinates (rider.py's `shade_in`), 1 as it is.
            var shade = SIMD3<Float>(repeating: 1)
            /// Where it lies on the jersey's cloth (`cloth`), the file's second texture coordinates.
            var cloth = SIMD2<Float>()
            /// Where it goes in a sprint, on the drops (`RiderPose.shader`), as the file has it (rider_sprint.py): its place; which way it
            /// faces, in two numbers; and which arm it's on (-1 the left … 1 the right). All 0 where it has none (the bike).
            var sprint = SIMD8<Float>()
        }
        var vertices: [Vertex] = []
        var seen: [Vertex: UInt32] = [:]
        var jersey: [UInt32] = []
        var palette: [UInt32] = []

        mutating func index(_ v: Vertex) -> UInt32 {
            if let i = seen[v] { return i }
            let i = UInt32(vertices.count)
            vertices.append(v)
            seen[v] = i
            return i
        }

        var triangles: Int { (jersey.count + palette.count) / 3 }

        /// The palette's triangles of `other`, added to this one's.
        mutating func add(_ other: Mesh) {
            for i in other.palette { palette.append(index(other.vertices[Int(i)])) }
        }

        func geometry() -> SCNGeometry? { geometries([palette]).first }

        /// The mesh with each of these lists as its palette's triangles, all on one set of vertices.
        func geometries(_ palettes: [[UInt32]]) -> [SCNGeometry] {
            guard !vertices.isEmpty, vertices.count <= Int(UInt16.max) else { return [] }
            func source<T>(_ array: [T], _ semantic: SCNGeometrySource.Semantic, components: Int) -> SCNGeometrySource {
                SCNGeometrySource(data: array.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: semantic, vectorCount: array.count,
                                  usesFloatComponents: true, componentsPerVector: components, bytesPerComponent: 4, dataOffset: 0,
                                  dataStride: MemoryLayout<T>.stride)
            }
            func element(_ list: [UInt32]) -> SCNGeometryElement {
                let short = list.map { UInt16($0) }
                return SCNGeometryElement(data: short.withUnsafeBufferPointer { Data(buffer: $0) }, primitiveType: .triangles,
                                          primitiveCount: short.count / 3, bytesPerIndex: 2)
            }
            var sources = [source(vertices.map(\.p), .vertex, components: 3), source(vertices.map(\.n), .normal, components: 3),
                           source(vertices.map(\.uv), .texcoord, components: 2),
                           source(vertices.map { SIMD4($0.shade, 1) }, .color, components: 4)]
            let sprints = vertices.contains { $0.sprint[1] != 0 }
            // (Every part's drawn in the same materials, whose shader reads all these: noughts, held once, where a part has none.)
            let none = source([SIMD2<Float>](repeating: .zero, count: jersey.isEmpty || !sprints ? vertices.count : 0), .texcoord, components: 2)
            sources.append(jersey.isEmpty ? none : source(vertices.map(\.cloth), .texcoord, components: 2))
            if !sprints {
                sources += [none, none, none]
            } else {
                sources += [source(vertices.map { $0.sprint.lowHalf.lowHalf }, .texcoord, components: 2), source(vertices.map { $0.sprint.lowHalf.highHalf }, .texcoord, components: 2),
                            source(vertices.map { $0.sprint.highHalf.lowHalf }, .texcoord, components: 2)]
            }
            return palettes.map { SCNGeometry(sources: sources, elements: [jersey, $0].filter { !$0.isEmpty }.map(element)) }
        }
    }

    private static func level(_ file: String) -> Level? {
        #if DEBUG
        // Trying riders before they're in the app: BIKAR_RIDER_MODELS, a folder of them (for a test, TEST_RUNNER_…).
        if let folder = ProcessInfo.processInfo.environment["BIKAR_RIDER_MODELS"] {
            let url = URL(fileURLWithPath: folder).appendingPathComponent(file + ".usdz")
            if FileManager.default.fileExists(atPath: url.path) { return level(at: url) }
        }
        #endif
        return (Bundle.main.url(forResource: file, withExtension: "usdz") ?? ModelLibrary.baseFile(file + ".usdz")).flatMap(level(at:))
    }

    static func level(at url: URL) -> Level? {
        let asset = MDLAsset(url: url)
        var meshes: [String: Mesh] = [:]
        // Each part's trim triangles (corners in order), sorted into cuffs and the rest once every mesh is read; and its
        // shorts' hems.
        var trims: [String: [Mesh.Vertex]] = [:], hems: [String: [Mesh.Vertex]] = [:]
        // The bike's faces again, on their own (`Level.bikes`): what every frame shares, and each frame (`frame_aero`…).
        var bikeOnly = Mesh()
        var blades = Mesh()
        var letters: [Mesh.Vertex] = []
        for case let mesh as MDLMesh in asset.childObjects(of: MDLMesh.self) {
            guard let pos = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition, as: .float3) else { continue }
            let nrm = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributeNormal, as: .float3)
            let tex = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributeTextureCoordinate, as: .float2)
            let more = (1...6).map { mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributeTextureCoordinate + "\($0)", as: .float2) }
            func extra(_ set: Int, _ i: Int) -> SIMD2<Float>? {
                more[set].map { d in
                    let g = d.dataStart.advanced(by: i * d.stride).assumingMemoryBound(to: Float.self)
                    return SIMD2(g[0], g[1])
                }
            }
            let part = mesh.name.isEmpty ? mesh.parent?.name ?? "" : mesh.name
            // Body and bike never move against each other: one mesh. (Its frames are put in one at a time, below.)
            let biked = part == "bike" || part.hasPrefix("frame_")
            let key = part == "body" || part == "bike" ? "statics" : part
            let t = toApp * MDLTransform.globalTransform(with: mesh, atTime: 0)
            let count = mesh.vertexCount
            var out = meshes[key] ?? Mesh()
            for case let sub as MDLSubmesh in mesh.submeshes ?? [] where sub.geometryType == .triangles {
                var name = sub.material?.name ?? part
                if let c = sub.material?.property(with: .baseColor)?.float3Value, fileColours[name] == nil { fileColours[name] = srgb(c) }
                // The distant shoes come painted as skin; they're shoes.
                if part.hasPrefix("shoe"), name == "skin" { name = "shoes" }
                let textured = name == "jersey" && tex != nil, lettered = name == "rim_text"
                let swatch = SIMD2<Float>(0.5, (Float(row(name)) + 0.5) / Float(rowCount))
                let buffer = sub.indexBuffer(asIndexType: .uInt32)
                let raw = buffer.map().bytes.assumingMemoryBound(to: UInt32.self)
                var list: [UInt32] = []
                var corners: [Mesh.Vertex] = []
                for k in 0..<(sub.indexCount / 3 * 3) {
                    let i = Int(raw[k])
                    guard i < count else { list.removeAll(); corners.removeAll(); break }
                    let f = pos.dataStart.advanced(by: i * pos.stride).assumingMemoryBound(to: Float.self)
                    let p = t * SIMD4(f[0], f[1], f[2], 1)
                    var n = SIMD3<Float>(0, 1, 0)
                    if let nrm {
                        let g = nrm.dataStart.advanced(by: i * nrm.stride).assumingMemoryBound(to: Float.self)
                        let w = t * SIMD4(g[0], g[1], g[2], 0)
                        let v = SIMD3(w.x, w.y, w.z)
                        if simd_length_squared(v) > 1e-12 { n = simd_normalize(v) }
                    }
                    var uv = swatch
                    if biked {
                        uv.x -= 2
                        if name == "paint_down", let tex { uv.x = across(tex.dataStart.advanced(by: i * tex.stride).assumingMemoryBound(to: Float.self)[0]) - 2 }
                    }
                    if textured, let tex {
                        // The file's u runs from the rider's right round the back; the kit's patterns are laid out from
                        // the front round the rider's left (as the code-built torso's are). v already runs down the back.
                        let g = tex.dataStart.advanced(by: i * tex.stride).assumingMemoryBound(to: Float.self)
                        uv = SIMD2(0.75 - g[0], g[1])
                    }
                    var v = Mesh.Vertex(p: SIMD3(p.x, p.y, p.z), n: n, uv: uv)
                    if let open = extra(1, i), let tint = extra(2, i) { v.shade = open.x * SIMD3(open.y, tint.x, tint.y) }
                    // The rims' name: each corner's `u` is the edge of the stroke it's on, as a blade's is.
                    if lettered, let tex { v.uv.x = tex.dataStart.advanced(by: i * tex.stride).assumingMemoryBound(to: Float.self)[0] }
                    if let a = extra(3, i), let b = extra(4, i), let c = extra(5, i) { v.sprint = SIMD8(a.x, a.y, b.x, b.y, c.x, c.y, 0, 0) }
                    if textured, let at = extra(0, i) { v.cloth = SIMD2(at.x, at.y) }
                    if name == "jersey_trim" || name == "hem" || (part == "wheel" && name == "metal") || lettered { corners.append(v) } else { list.append(out.index(v)) }
                    // (The bike's corners are marked, two strips to the left, which looks no different: the body moves on it.)
                    if part == "bike", name != "jersey_trim", !textured { bikeOnly.palette.append(bikeOnly.index(v)) }
                }
                if name == "jersey_trim", corners.count % 3 == 0 { trims[key, default: []] += corners }
                if name == "hem", corners.count % 3 == 0 { hems[key, default: []] += corners }
                if lettered { letters += corners }
                if part == "wheel", name == "metal" {
                    for i in stride(from: 0, to: corners.count, by: 3) {
                        let tri = Array(corners[i..<(i + 3)])
                        if let blade = blade(tri) {
                            for v in blade { blades.palette.append(blades.index(v)) }
                        } else {
                            for v in tri { list.append(out.index(v)) }
                        }
                    }
                }
                if textured { out.jersey += list } else { out.palette += list }
            }
            meshes[key] = out
        }
        for (key, corners, name) in trims.map({ ($0.key, $0.value, "cuff") }) + hems.map({ ($0.key, $0.value, "hem") }) {
            var out = meshes[key] ?? Mesh()
            let tris = stride(from: 0, to: corners.count, by: 3).map { [corners[$0].p, corners[$0 + 1].p, corners[$0 + 2].p] }
            let bands = cuffBands(tris)
            let cuffRow = (Float(row(name)) + 0.5) / Float(rowCount)
            for (i, band) in bands.enumerated() {
                for c in 0..<3 {
                    var v = corners[i * 3 + c]
                    if band.cuff { v.uv = SIMD2(across(band.u[c]), cuffRow) }
                    out.palette.append(out.index(v))
                }
            }
            meshes[key] = out
        }
        // A wheel with few blades (the pack's) is drawn without: half a pixel wide and turning nearly half way to the next
        // between one frame and the next, they only sparkled. (Close to, a turning wheel's are all but clear too.)
        let count = spokes(blades.vertices.map(\.p))
        if count < 12 { blades = Mesh() }
        // (Drawn with the spokes, so they run into the same haze as the wheel turns rather than flicker round.)
        for v in letters where count >= 12 { blades.palette.append(blades.index(v)) }
        guard var statics = meshes["statics"] else { return nil }
        // Each frame and each shape of helmet in one mesh with the body and bike: it turns with the head, by the
        // body's shader. A file without them has its helmet in its body.
        let shapes = HelmetShape.allCases.compactMap { s in meshes.removeValue(forKey: "helmet_\(s)").map { (s, $0) } }
        let frames = BikeFrame.allCases.compactMap { f in meshes.removeValue(forKey: "frame_\(f)").map { (f, $0) } }
        let bare = statics.palette
        func faces(_ part: Mesh) -> [UInt32] {
            statics.palette = []
            statics.add(part)
            return statics.palette
        }
        let helmetFaces = shapes.map { faces($0.1) }, frameFaces = frames.map { faces($0.1) }
        // By frame, then helmet: one of each where the file has only the one.
        let palettes = (frameFaces.isEmpty ? [[]] : frameFaces).flatMap { f in (helmetFaces.isEmpty ? [[]] : helmetFaces).map { bare + f + $0 } }
        statics.palette = palettes[0]
        meshes["statics"] = statics
        let whole = statics.geometries(palettes)
        guard let geometry = whole.first else { return nil }
        var level = Level(statics: geometry, jersey: !statics.jersey.isEmpty)
        if !shapes.isEmpty {
            for (k, f) in (frames.isEmpty ? [.aero] : frames.map(\.0)).enumerated() {
                level.frames[f] = Dictionary(uniqueKeysWithValues: zip(shapes.map(\.0), whole[(k * shapes.count)...]))
            }
        }
        level.wheel = meshes["wheel"]?.geometry()
        level.blades = blades.geometry()
        level.spokes = blades.palette.isEmpty ? 0 : count
        level.crank = meshes["crank"]?.geometry()
        level.helmet = meshes["space_helmet"]?.geometry()
        if frames.isEmpty { level.bikes[.aero] = bikeOnly.geometry() }
        for (f, mesh) in frames {
            var bike = bikeOnly
            bike.add(mesh)
            level.bikes[f] = bike.geometry()
        }
        for (i, tag) in ["L", "R"].enumerated() {
            level.thigh[i] = meshes["thigh_" + tag]?.geometry()
            level.shin[i] = meshes["shin_" + tag]?.geometry()
            level.shoe[i] = meshes["shoe_" + tag]?.geometry()
        }
        level.triangles = meshes.reduce(0) { $0 + ($1.key == "space_helmet" ? 0 : $1.value.triangles * ($1.key == "wheel" ? 2 : 1)) }
            + blades.triangles * 2
        return level
    }

    /// A triangle of the wheel's metal if it's a blade's (it runs from the hub out to the rim), each corner's `u` saying which
    /// edge of the blade it's on (its row of the palette is one colour across); nil for the hub's.
    private static func blade(_ tri: [Mesh.Vertex]) -> [Mesh.Vertex]? {
        let radii = tri.map { simd_length(SIMD2($0.p.y, $0.p.z)) }
        guard let far = radii.max(), let near = radii.min(), far - near > 0.15 else { return nil }
        // The blade's middle: half way between its edges at the rim, or at the hub.
        let ends = tri.map(\.p), out = zip(ends, radii).filter { $0.1 > (far + near) / 2 }.map(\.0)
        let hub = zip(ends, radii).filter { $0.1 <= (far + near) / 2 }.map(\.0)
        let pair = out.count == 2 ? out : hub
        let mid = (pair[0] + pair[1]) / 2, across = SIMD2(-mid.z, mid.y)
        return tri.map { v in
            var w = v
            // Which side of the line from the axle through the blade's middle.
            w.uv.x = simd_dot(SIMD2(v.p.y, v.p.z), across) < 0 ? 0.25 : 0.75
            return w
        }
    }

    /// How many blades there are, by the directions their outer ends lie in.
    private static func spokes(_ points: [SIMD3<Float>]) -> Int {
        let rim = points.map { SIMD2($0.y, $0.z) }.filter { simd_length($0) > 0.2 }.map { atan2($0.y, $0.x) }.sorted()
        guard let first = rim.first, let last = rim.last else { return 0 }
        let gaps = zip(rim, rim.dropFirst()).filter { $1 - $0 > 0.06 }.count
        return gaps + (first + 2 * .pi - last > 0.06 ? 1 : 0)
    }

    /// Which of a part's trim triangles are cuffs: the narrow bands of trim round a sleeve's hem and the collar, as
    /// opposed to the band round the jersey's hem at the waist. Triangles that share a corner are one band; a band is a
    /// cuff if it's thin (under 8 cm across) and round something slim (a limb or the neck: under 10 cm from its axis,
    /// where the waist is 14). Each cuff's corners get a `u` across it, 0 at one edge and 1 at the other, for the neon
    /// cuffs' bands (`paint`). Its axis is the direction its points spread least along.
    nonisolated static func cuffBands(_ tris: [[SIMD3<Float>]]) -> [(cuff: Bool, u: [Float])] {
        var parent = Array(tris.indices)
        func find(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        var owner: [SIMD3<Int32>: Int] = [:]
        for (t, tri) in tris.enumerated() {
            for p in tri {
                let q = SIMD3<Int32>(Int32((p.x * 1e4).rounded()), Int32((p.y * 1e4).rounded()), Int32((p.z * 1e4).rounded()))
                if let o = owner[q] { parent[find(t)] = find(o) } else { owner[q] = t }
            }
        }
        var groups: [Int: [Int]] = [:]
        for t in tris.indices { groups[find(t), default: []].append(t) }
        var out = [(cuff: Bool, u: [Float])](repeating: (false, [0.5, 0.5, 0.5]), count: tris.count)
        for members in groups.values {
            let points = members.flatMap { tris[$0] }
            let centre = points.reduce(SIMD3<Float>.zero, +) / Float(points.count)
            var cov = simd_float3x3()
            for p in points {
                let d = p - centre
                cov += simd_float3x3(columns: (d * d.x, d * d.y, d * d.z))
            }
            cov *= 1 / Float(points.count)
            // The least spread: the greatest of (trace - covariance), by power iteration.
            let trace = cov[0][0] + cov[1][1] + cov[2][2]
            let m = simd_float3x3(diagonal: SIMD3(repeating: trace)) - cov
            var axis = simd_normalize(SIMD3<Float>(0.31, 0.83, 0.47))
            for _ in 0..<48 {
                let next = m * axis
                guard simd_length_squared(next) > 1e-20 else { break }
                axis = simd_normalize(next)
            }
            var lo = Float.infinity, hi = -Float.infinity, radius: Float = 0
            for p in points {
                let d = p - centre, along = simd_dot(d, axis)
                lo = min(lo, along)
                hi = max(hi, along)
                radius += simd_length(d - along * axis)
            }
            radius /= Float(points.count)
            let width = hi - lo
            guard radius < 0.10, width < 0.08, width > 1e-4 else { continue }
            for t in members {
                out[t] = (true, tris[t].map { (simd_dot($0 - centre, axis) - lo) / width })
            }
        }
        return out
    }

    /// A colour as the file holds it (linear light) as the sRGB colour the rest of the rider's paint is given in.
    private static func srgb(_ c: SIMD3<Float>) -> UIColor {
        func f(_ x: Float) -> CGFloat { CGFloat(x <= 0.0031308 ? max(x, 0) * 12.92 : 1.055 * pow(min(x, 1), 1 / 2.4) - 0.055) }
        return UIColor(red: f(c.x), green: f(c.y), blue: f(c.z), alpha: 1)
    }
}
