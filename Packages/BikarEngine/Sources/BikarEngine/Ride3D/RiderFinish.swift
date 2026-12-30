import SceneKit
import simd
import BikarCore

/// What the nearest riders are made of, as the light shows it: a jersey that folds, with the sky's sheen on the turn of the
/// cloth; skin with a highlight and a warm edge to its shade; helmets, frames and lenses that give back the sky and the sun;
/// and the low sun round their edges. The amounts are Base/theme.json's (`shading.riders`, `RiderShading`).
///
/// On Spectacular and Ultra. Every rider has the one program, but does the work only where its `wFinish` is above 0
/// (`RiderNode.setFinish`): yours and the nearest two others. It adds to what SceneKit's lights give, before the fog.
enum RiderFinish {
    static let look = MapTheme.bundledBase?.shading.riders ?? RiderShading()
    /// Whether riders built now have it (the ride's graphics level).
    @MainActor static var shown = true

    private static let jerseyName = "jersey-finish", paletteName = "palette-finish"
    static func has(_ m: SCNMaterial) -> Bool { m.name == jerseyName || m.name == paletteName }

    @MainActor static func put(jersey: SCNMaterial, palette: SCNMaterial?) {
        guard shown else { return }
        for (m, name, folds) in [(jersey, jerseyName, jerseyFolds), (palette, paletteName, shortsFolds)] {
            guard let m else { continue }
            m.name = name
            var mods = m.shaderModifiers ?? [:]
            mods[.surface] = folds
            m.shaderModifiers = mods
            amount(m, 0)
        }
    }

    /// A ride's rider in the ride's light: what they wear and ride gives back no more of it than real cloth and paint do
    /// (`RiderShading.ink`). Costs nothing, so on every level.
    @MainActor static func ink(_ m: SCNMaterial) {
        if m.name != RiderModel.bladeName { m.diffuse.intensity = CGFloat(look.ink) }
    }

    /// A dark cloth's colour in daylight: `charcoal` laid over it as light, so black comes up to that and white stays white.
    static func lifted(_ c: UIColor) -> UIColor {
        guard let charcoal = look.charcoal else { return c }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        guard c.getRed(&r, green: &g, blue: &b, alpha: nil) else { return c }
        func part(_ v: CGFloat, _ shift: UInt32) -> CGFloat { 1 - (1 - min(max(v, 0), 1)) * (1 - CGFloat(charcoal >> shift & 255) / 255) }
        return UIColor(red: part(r, 16), green: part(g, 8), blue: part(b, 0), alpha: 1)
    }
    /// The faint light of its own the neon rider's suit has, so the body reads in the dark between its lines.
    static let suitGlow = look.suitGlow.map { UIColor(hex: $0) } ?? .black

    /// A complexion with some blood in it.
    static func skin(_ c: UIColor) -> UIColor {
        guard let blood = look.blood else { return c }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        guard c.getRed(&r, green: &g, blue: &b, alpha: nil) else { return c }
        func part(_ shift: UInt32) -> CGFloat { CGFloat(blood >> shift & 255) / 255 }
        return UIColor(red: r * part(16), green: g * part(8), blue: b * part(0), alpha: 1)
    }

    /// How much of it shows on a rider's material (0–1): its folds and its finish are told apart, since a rider cut at a warp
    /// gate has the cut in place of the folds, and two parts of a shader can't both name one number.
    static func amount(_ m: SCNMaterial, _ v: Float) {
        m.set("wFold", SIMD4(v, 0, 0, 0))
        m.set("wFinish", SIMD4(v, 0, 0, 0))
    }

    /// The fragment shader for a material that has it, its fog too; nil for any other. (A rider without the finish, or further off,
    /// keeps the cloth and the plainer gloss everyone has: `RiderModel.clothBody`, `glossBody`.)
    @MainActor static func shader(_ m: SCNMaterial) -> String? {
        switch m.name {
        case jerseyName: WorldShaders.fogShader(args: args, decl: decl, body: RiderModel.clothBody + body(made: "float4(1.0, 0.0, 0.0, 0.0)"), shaded: true)
        case paletteName: WorldShaders.fogShader(args: args, decl: decl + table, body: "if (wFinish.x < 1.0) { \(RiderModel.glossBody) }\n" + body(made: row), shaded: true)
        default: nil
        }
    }

    /// The sky over it, as it moves on.
    static func light(_ m: SCNMaterial, _ a: Atmosphere) {
        m.set("wSunCol", SIMD4(a.sunColor, 0))
        m.set("wZenith", SIMD4(a.zenith, 0))
        m.set("wAmbGnd", SIMD4(a.ambGround, 0))
    }

    // MARK: Folds

    /// Tips the normal by a height (metres) as it changes across the screen.
    private static let bump = """
    inline float3 bkFold(float3 n, float3 p, float h) {
        float3 px = dfdx(p), py = dfdy(p);
        float3 r1 = cross(py, n), r2 = cross(n, px);
        float det = dot(px, r1);
        float3 g = sign(det) * (dfdx(h) * r1 + dfdy(h) * r2);
        float most = abs(det) * 0.9, l = length(g);
        if (l > most) { g *= most / l; }
        return abs(det) > 1e-12 ? normalize(abs(det) * n - g) : n;
    }
    """

    /// A jersey's, on its picture's coordinates (round the body, down the back), so they stay on the cloth: creases across the
    /// small of the back and the waist, and longer ones drawn down from under the arms, in patches, the same both sides of a seam.
    private static let jerseyFolds = """
    #pragma arguments
    float4 wFold;
    #pragma declaration
    \(bump)
    #pragma body
    if (wFold.x > 0.0) {
        float2 uv = _surface.diffuseTexcoord;
        float a = uv.x * 6.2831853, y = uv.y * 0.874;
        float across = pow(0.5 + 0.5 * sin(y * 128.0 + 1.6 * sin(a * 2.0 + 1.0) + 1.1 * sin(a * 5.0 + y * 20.0)), 2.5);
        float drawn = pow(0.5 + 0.5 * sin(y * 62.0 + 7.0 * cos(a) + 0.9 * sin(a * 3.0 + 2.0)), 2.0);
        float spot = 0.5 + 0.5 * sin(a * 2.0 + y * 13.0 + 0.7) * sin(a * 3.0 - y * 9.0);
        float low = smoothstep(0.24, 0.50, uv.y), high = smoothstep(0.08, 0.20, uv.y) * (1.0 - smoothstep(0.38, 0.58, uv.y));
        float h = across * low * (0.25 + 0.75 * spot) + drawn * high * (1.1 - 0.6 * spot) * 1.6;
        // (Too fine to draw, on the turn of the body or far off, they'd be specks.)
        float show = wFold.x * (1.0 - smoothstep(0.5, 1.4, fwidth(y * 128.0 + 5.0 * a)));
        _surface.normal = bkFold(_surface.normal, _surface.position, h * \(Float(look.folds) * 0.001) * show);
        // Less light gets down between them.
        _surface.diffuse.rgb *= 1.0 - \(Float(look.crease)) * show * max(low, high) * (1.0 - saturate(h * 1.2));
    }
    """

    /// The shorts', in each part's own frame: a few across the hip and above the knee.
    private static let shortsFolds = """
    #pragma arguments
    float4 wFold;
    #pragma declaration
    \(bump)
    #pragma body
    if (wFold.x > 0.0) {
        float cloth = abs(_surface.diffuseTexcoord.y * \(Float(RiderModel.finishes.count)) - \(Float(RiderModel.shortsRow) + 0.5)) < 0.5 ? 1.0 : 0.0;
        float3 p = (scn_node.inverseModelViewTransform * float4(_surface.position, 1.0)).xyz;
        float h = pow(0.5 + 0.5 * sin(p.y * 95.0 + p.z * 55.0 + 2.0 * sin(p.x * 30.0 + p.y * 14.0)), 2.5);
        h *= 0.5 + 0.5 * sin(p.y * 21.0 - p.z * 17.0 + 1.0);
        // (Every part of the bike is in this material too: only the shorts' own faces are tipped.)
        float3 n = bkFold(_surface.normal, _surface.position, h * \(Float(look.folds) * 0.00045) * wFold.x);
        _surface.normal = normalize(mix(_surface.normal, n, cloth));
    }
    """

    // MARK: Finish

    private static let args = "float4 wFinish;\nfloat4 wSunCol;\nfloat4 wZenith;\nfloat4 wAmbGnd;"

    /// The world as a polished thing gives it back, in the direction `r`: the sky up from a pale horizon, the dark road below it,
    /// and the low sun's glow.
    private static let decl = """
    inline float3 bkGiven(float3 r, float3 sun, float3 horizon, float3 glow, float3 zenith, float3 ground) {
        float3 sky = mix(horizon, zenith, pow(saturate(r.y), 0.5));
        float low = 1.0 - smoothstep(0.12, 0.6, sun.y);
        sky += glow * (pow(max(dot(r, sun), 0.0), 6.0) * low);
        return mix(ground * 0.22, sky, smoothstep(-0.03, 0.09, r.y));
    }
    """

    private static let row = "bkMade[clamp(int(_surface.diffuseTexcoord.y * \(Float(RiderModel.finishes.count))), 0, \(RiderModel.finishes.count - 1))]"
    private static let table: String = {
        let rows = RiderModel.finishes.map { "float4(\($0.x), \($0.y), \($0.z), \($0.w))" }
        return "\nconstant float4 bkMade[\(rows.count)] = { \(rows.joined(separator: ", ")) };\n"
    }()

    private static func f3(_ v: SIMD3<Float>) -> String { "float3(\(v.x), \(v.y), \(v.z))" }

    private static func body(made: String) -> String { """
    if (wFinish.x > 0.0) {
        float4 made = \(made);
        float4x4 toWorld = scn_frame.inverseViewTransform;
        float3 n = normalize((toWorld * float4(_surface.normal, 0.0)).xyz), eye = normalize((toWorld * float4(_surface.view, 0.0)).xyz);
        float3 own = _surface.diffuse.rgb, was = _output.color.rgb, lit = was;
        float facing = saturate(dot(n, eye)), nl = dot(n, wSun.xyz);
        float edge = pow(1.0 - facing, 3.0);
        float low = 1.0 - smoothstep(0.12, 0.6, wSun.y);
        // What faces the road sees little of the sky.
        lit *= 1.0 - \(Float(look.under)) * (1.0 - smoothstep(-0.8, 0.35, n.y));
        // Cloth: the sky on the turn of it, in its own colour as much as the sky's.
        float3 over = mix(wAmbGnd.rgb * 0.5, mix(wHorizon.rgb, wZenith.rgb, 0.6), smoothstep(-0.3, 0.6, n.y));
        lit += over * (own * 0.75 + 0.12) * (edge * made.x * \(Float(look.sheen)));
        // Skin: a soft highlight, and warmth where the light turns to shade.
        float3 h = normalize(wSun.xyz + eye);
        float turn = smoothstep(-0.35, 0.05, nl) * (1.0 - smoothstep(0.05, 0.5, nl));
        lit += made.y * (own * \(f3(Atmosphere.lin(look.flush))) * wSunCol.rgb * (turn * \(Float(look.warmth)))
            + wSunCol.rgb * (pow(max(dot(n, h), 0.0), 24.0) * smoothstep(0.0, 0.2, nl) * \(Float(look.skinShine)))
            + over * (edge * 0.12));
        // Lacquer, glass and metal: the sky they face, more on the turn, and the sun's glint.
        float polish = smoothstep(0.2, 0.75, _surface.specular.r) * (1.0 - made.x) * (1.0 - made.y);
        if (polish > 0.0) {
            float3 back = reflect(-eye, n);
            float f = mix(\(Float(look.lacquer)), 1.0, pow(1.0 - facing, 5.0));
            float3 given = bkGiven(back, wSun.xyz, wHorizon.rgb, wGlow.rgb, wZenith.rgb, wAmbGnd.rgb);
            float3 share = mix(float3(f), max(own * \(Float(look.metal)) * 1.8, float3(f)), made.z);
            lit = mix(lit, given, share * polish);
            lit += wSunCol.rgb * (pow(max(dot(back, wSun.xyz), 0.0), 180.0) * polish * \(Float(look.glint)));
        }
        // The low sun round the edges of whatever turns towards it.
        lit += wSunCol.rgb * (own * 0.8 + 0.2) * (edge * low * saturate(nl + 0.35) * \(Float(look.rim)) * (1.0 - polish) * mix(1.0, \(Float(look.skinRim)), made.y));
        // Bright cloth and skin round off towards full, all three channels as one, so the folds in them show and the hue stays.
        float most = max(lit.r, max(lit.g, lit.b)), knee = \(Float(look.knee));
        if (most > knee) {
            float room = max(1.0 - knee, 0.01);
            lit *= mix((knee + room * (1.0 - exp((knee - most) / room))) / most, 1.0, polish);
        }
        _output.color.rgb = mix(was, lit, wFinish.x);
        // The light given back to a shaded side goes by the body's shape, not each fold's, or they'd sparkle there.
        _surface.normal = normalize(_surface.geometryNormal);
    }
    """ }
}
