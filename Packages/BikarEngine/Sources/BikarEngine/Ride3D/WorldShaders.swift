import MetalKit
import SceneKit
import Synchronization
import UIKit
import simd
import BikarCore
import BikarModelKit

/// Metal shader modifiers for the world. Everything outside the riders is lit here rather than by
/// SceneKit: faceted low-poly normals, sun or moon, sky/ground ambient, your headlight, the nearest
/// street lamps, wet-road reflections, and a height fog tinted by the sun that melts into the sky.
enum WorldShaders {
    static let lampCount = 8
    /// The lamps: picked within `lampPick` metres of a point `lampAhead` metres ahead of the camera
    /// (`RideScene.updateLamps`), each lighting what's within the square root of `lampReach` metres of it. So nothing past
    /// `lampFar` from the camera is lit by one (with 10 m to spare for a pick up to a quarter of a second old), and the
    /// ground, buildings and trees out there don't work them out.
    static let lampPick: Float = 90, lampAhead: Float = 22, lampReach: Float = 1800
    static let lampFar = (lampPick + lampAhead + lampReach.squareRoot() + 10).rounded(.up)

    /// What the shaders read as the time: SceneKit's clock, or with `-bikar-shader-clock <seconds>` that moment held
    /// still (trees, crowds, flags, water, cloud shadows and stars all stopped), so two screenshots can be compared
    /// pixel for pixel.
    static let clock: String = LaunchFlags.value("-bikar-shader-clock").flatMap(Double.init).map { "float(\($0))" } ?? "scn_frame.time"

    /// The picture's finish (`PostGrade.matrix`, from theme.json's `post.grade`), on linear light. The levels with camera
    /// effects have it once a pixel, in the camera's own last pass, as a table (`GradeTable`); Basic, which has none, at
    /// the end of every shader. In order: exposure and warmth (`k[0]`); dull colours made stronger than strong ones, skin's
    /// half as much, and greys left alone; darks and lights drawn apart about a middling grey, by a curve that deepens the
    /// darks without closing them; and what's brighter than the shoulder eased to white, keeping its hue; then, on a
    /// screen that shows P3, strong colours carried on past sRGB (`k[3].x`: `WideColour.Numbers`). All zeros: none.
    static let gradeDecl = """
    \(WideColour.decl)
    inline float3 bkGrade(float3 c, float4x4 k) {
        if (k[0].w <= 0.0) { return k[3].x > 0.5 ? bkWide(c, k[3].x) : c; }
        c *= k[0].rgb;
        float l = \(grey("c"));
        float top = max(max(c.r, max(c.g, c.b)), 0.0001);
        float s = saturate((top - min(c.r, min(c.g, c.b))) / top);
        float warm = saturate((c.r - c.b) / top);
        float more = k[1].x + k[1].y * s * (1.0 - s) * (1.0 - s) * (1.0 - 0.5 * warm);
        c = max(l + (c - l) * more, 0.0) * ((l * k[1].z + k[2].x) / (l + k[1].w));
        float4 v = float4(c, max(c.r, max(c.g, c.b)));
        float4 over = max(v - k[2].y, 0.0);
        float4 held = v - over + k[2].z * (1.0 - exp(-over / k[2].z));
        c = mix(held.rgb, c * (held.w / max(v.w, 0.0001)), k[2].w);
        return k[3].x > 0.5 ? bkWide(c, k[3].x) : c;
    }
    """

    /// How bright a colour looks to the eye (the shader's variable of that name): Rec. 709's weights.
    static func grey(_ name: String) -> String { "(\(name).r * 0.2126 + \(name).g * 0.7152 + \(name).b * 0.0722)" }

    static let fogDecl = """
    inline float bkFog(float3 C, float3 V, float dist, float4 fog) {
        float b = fog.y;
        float vy = V.y;
        if (abs(vy) < 0.0008) { vy = vy < 0.0 ? -0.0008 : 0.0008; }
        float h0 = max(C.y - fog.z, -40.0);
        float f = fog.x * exp(-h0 * b) * (1.0 - exp(-dist * vy * b)) / (vy * b);
        // High in the mountains the air thins, but a far face is never seen without some of it in between (of ordinary
        // haze: a low mist stays low).
        return min(1.0 - exp(-max(f, min(fog.x, 0.0004) * 0.8 * dist)), 0.69 + fract(fog.w / 32.0) * 0.32);
    }
    /// The horizon's colour as the fog lays it where it's `fa` closed, looking along `V`: the air's own (packed with the
    /// fog's limit, `WorldMaterials.fogPacked`) while it's thin, so far country goes blue, ridge by ridge, before it
    /// goes pale; and above the horizon, where the sky behind is that colour too.
    inline float3 bkAir(float3 V, float3 horizon, float w, float fa) {
        float c = floor(w / 32.0);
        if (c < 0.5) { return horizon; }
        // (By fractions: taken away as whole numbers, the compiler may round what's left over.)
        float3 air = float3(floor(c / 4096.0), floor(fract(c / 4096.0) * 64.0), fract(c / 64.0) * 64.0) / 63.0;
        return mix(horizon, air * air, max(1.0 - smoothstep(0.45, 1.0, fa), smoothstep(0.01, 0.2, V.y)));
    }
    inline float3 bkFogColor(float3 V, float3 sun, float3 horizon, float3 glow) {
        // With the sun high there's nothing of it in the mist: only the horizon's colour.
        float low = 1.0 - smoothstep(0.12, 0.6, sun.y);
        if (low <= 0.0) { return horizon; }
        float3 hv = normalize(float3(V.x, 0.0, V.z) + float3(0.0, 0.0, 0.0001));
        float3 hs = normalize(float3(sun.x, 0.0, sun.z) + float3(0.0, 0.0, 0.0001));
        float s = max(dot(hv, hs), 0.0);
        // Shafts of light through the mist, with the sun low: streaks fanning out from where the sun is, brightest
        // near it. They're in the fog's own colour, so they show only where there's mist to catch them, and whatever
        // stands nearer than the mist (a trunk, a crown) is dark against them.
        float3 su = normalize(float3(sun.z + 0.0001, 0.0, -sun.x));
        float3 sw = cross(sun, su);
        float ang = atan2(dot(V, sw), dot(V, su));
        float streak = max(sin(ang * 7.0 + 0.6) * 0.45 + sin(ang * 19.0 + 2.1) * 0.35 + sin(ang * 43.0 + 4.0) * 0.2 + 0.15, 0.0);
        float toSun = max(dot(V, sun), 0.0);
        float shafts = streak * streak * pow(toSun, 2.5) * 1.6;
        return horizon + glow * ((pow(s, 5.0) * 0.55 + pow(s, 28.0) * 0.55) + shafts) * low;
    }
    \(gradeDecl)
    """

    /// `wTex` (RetroTextures.noise) is one small repeating texture that stands in for per-pixel noise maths: R is
    /// tarmac grain, G ground detail, B smooth noise (`bkNoise(p)` is about `B` at p / 16) and A cloudy fbm
    /// (`bkFbm(p)` is about `A` at p / 8). One lookup replaces four to twenty hashes a pixel.
    /// Rain landing on a wet surface (Spectacular and Ultra): the slope its rings give the surface at `p` (metres), to
    /// tip a normal by. Each cell of `size` metres has one drop at a time, at a place and a moment of its own; its ring
    /// widens over the drop's life and fades as it goes. Two layers, so rings cross.
    static let rainRings = """
    inline float2 bkRingLayer(float2 p, float size, float t) {
        float2 cell = floor(p / size);
        float3 h = fract(float3(cell.x, cell.y, cell.x + cell.y * 0.37) * 0.1031);
        h += dot(h, h.yzx + 33.33);
        float3 r = fract((h.xxy + h.yzz) * h.zyx);
        float life = fract(t * (0.7 + r.z * 0.5) + r.x * 7.0);
        float2 d = p - (cell + 0.25 + r.xy * 0.5) * size;
        float l = length(d);
        float edge = life * size * 0.45;
        float w = size * 0.035;
        float ring = smoothstep(edge - 2.0 * w, edge - w, l) - smoothstep(edge, edge + w, l);
        float wave = sin((l - edge) / w * 3.0);
        return d / max(l, 0.001) * (ring * wave * (1.0 - life) * (1.0 - life));
    }
    inline float2 bkRainRings(float2 p, float t) {
        return bkRingLayer(p, 0.42, t) + bkRingLayer(p + 3.7, 0.67, t * 0.83);
    }
    """

    static let noiseDecl = """
    constexpr sampler bkS(address::repeat, filter::linear, mip_filter::linear);
    inline float bkHash(float2 p) {
        float3 p3 = fract(float3(p.x, p.y, p.x) * 0.1031);
        p3 += dot(p3, p3.yzx + 33.33);
        return fract((p3.x + p3.y) * p3.z);
    }
    inline float bkNoise(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        float2 u = f * f * (3.0 - 2.0 * f);
        float a = bkHash(i), b = bkHash(i + float2(1.0, 0.0)), c = bkHash(i + float2(0.0, 1.0)), d = bkHash(i + float2(1.0, 1.0));
        return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    }
    inline float bkFbm(float2 p) {
        float v = 0.0;
        float a = 0.5;
        for (int i = 0; i < 5; i++) { v += a * bkNoise(p); p = p * 2.07 + float2(3.1, 1.7); a *= 0.5; }
        return v;
    }
    """

    /// A map's own textures (its ground and road): repeating, with hard pixels close to for pixel art (`bkMapPix`) or
    /// smooth (`bkMapLin`), and mipmapped far off either way. `bkMapTex` reads one; `fine` (wMisc.z: Spectacular and Ultra),
    /// it stays sharp seen along it too, as a road under your wheels and a fence beside it are.
    static let mapSamplers = """
    constexpr sampler bkMapPix(address::repeat, mag_filter::nearest, min_filter::linear, mip_filter::linear);
    constexpr sampler bkMapLin(address::repeat, filter::linear, mip_filter::linear);
    constexpr sampler bkMapPixFine(address::repeat, mag_filter::nearest, min_filter::linear, mip_filter::linear, max_anisotropy(8));
    constexpr sampler bkMapLinFine(address::repeat, filter::linear, mip_filter::linear, max_anisotropy(8));
    inline float4 bkMapTex(texture2d<float> t, float2 uv, bool pix, bool fine) {
        if (fine) { return pix ? t.sample(bkMapPixFine, uv) : t.sample(bkMapLinFine, uv); }
        return pix ? t.sample(bkMapPix, uv) : t.sample(bkMapLin, uv);
    }
    """

    /// A map's theme zones by place (`ThemeZoneLook.map`): `wZoneMap` holds how much of each of up to two zones' ground
    /// and water a point of the map has (r, g), over the map's metres (x on, yz the corner, w one over the side).
    static let zoneDecl = """
    constexpr sampler bkZoneS(address::clamp_to_edge, filter::linear);
    inline float4 bkZones(texture2d<float> map, float4 k, float2 xz) { return map.sample(bkZoneS, (xz - k.yz) * k.w); }
    """

    // SceneKit gives a material at most eight textures of its own, and every argument a buffer of its own (31 at most
    // with SceneKit's): the zones' textures are few, and their numbers ride together in a float4x4's columns.

    /// Shared helpers for lit surfaces: cheap fbm, drifting cloud shadows, near-ground detail.
    static let litDecl = """
    inline float bkCloudShadow(texture2d<float> tex, float2 xz, float amount, float t) {
        if (amount < 0.05) { return 1.0; }
        float2 p = (xz * 0.0011 + float2(t * 0.0045, t * 0.0016)) * 0.0625;
        float n = tex.sample(bkS, p).b * 0.65 + tex.sample(bkS, p * 2.1 + 0.08).b * 0.35;
        return 1.0 - amount * 0.75 * smoothstep(0.5, 0.64, n);
    }
    /// The same for what stands up (trees, crowds), from the full-size picture alone: a texel of it is tens of metres
    /// across, more than a pixel of a tree covers, and a leaf's cut edge has no neighbouring pixel to choose a smaller by.
    inline float bkCloudShadowUp(texture2d<float> tex, float2 xz, float amount, float t) {
        if (amount < 0.05) { return 1.0; }
        float2 p = (xz * 0.0011 + float2(t * 0.0045, t * 0.0016)) * 0.0625;
        float n = tex.sample(bkS, p, level(0.0)).b * 0.65 + tex.sample(bkS, p * 2.1 + 0.08, level(0.0)).b * 0.35;
        return 1.0 - amount * 0.75 * smoothstep(0.5, 0.64, n);
    }
    /// The ground's own texture: fine grain close to, and broad mottling that carries into the distance, so grass,
    /// sand and rock aren't flat colour.
    inline float bkDetail(texture2d<float> tex, float2 xz, float dist) {
        float mottle = tex.sample(bkS, xz * 0.011).a;
        float k = 1.0 + (mottle - 0.5) * 0.3;
        float near = 1.0 - smoothstep(40.0, 190.0, dist);
        if (near <= 0.0) { return k; }
        float d = tex.sample(bkS, xz * 0.21).g * 0.55 + tex.sample(bkS, xz * 0.043 + 0.37).g * 0.45;
        return k * (1.0 + (d - 0.5) * 0.8 * near);
    }
    """

    static let litArgs = """
    texture2d<float> wTex;
    texture2d<float> wLeaf;
    float4 wSun;
    float4x4 wGrade;
    float4 wSunCol;
    float4 wAmbSky;
    float4 wAmbGnd;
    float4 wZenith;
    float4 wHorizon;
    float4 wGlow;
    float4 wFog;
    texture2d<float> wDyn;
    float4 wLampCol;
    float4 wMisc;
    float4 wEnv;

    """

    /// What changes every frame for every lit material (your headlight and the nearest lamps) is in one small texture
    /// all of them share (`WorldMaterials.dynamic`), read where it's needed: texel 0 the headlight (xyz where, w how
    /// bright), 1 its beam (xyz the way it points, w the cone's cosine), 2… the lamps (xyz where, w how bright), then the
    /// wind (`windTexel`: x how strong, y the finer shading, zw where you are) and the crowd's two other riders to watch.
    /// Set on a material, a number costs SceneKit its constants made again for every geometry drawn in it, every frame:
    /// most of the frame, where a wood or a crowd is hundreds of geometries in one material.
    static let windTexel = 2 + lampCount
    /// Where the grass and flowers by the road sink (`sinks`): the camera's x and z, and from and to how far off.
    static let coverTexel = windTexel + 2
    /// Added to the phase of the grass and flowers by the road (`Forests`): whole turns, so their sway doesn't change.
    static let coverMark: Float = 64
    /// Then the lights that streak the road, two texels each (`NightSmear.texels`).
    static let smearTexel = coverTexel + 1
    static func dynRead(_ texel: Int) -> String { "wDyn.read(uint2(\(texel), 0))" }

    /// One of the shaders' own colours (Base/theme.json's `shading.tints`), as the shader's text.
    static func tint(_ t: MapTheme.Shading.Tint) -> String {
        "float3(" + tints.tint(t).map { String(Float($0)) }.joined(separator: ", ") + ")"
    }
    /// The same, for the meshes' own colours.
    static func colour(_ t: MapTheme.Shading.Tint) -> SIMD3<Float> { let v = tints.tint(t).map { Float($0) }; return SIMD3(v[0], v[1], v[2]) }
    /// How much of the light faces turned from the sun are given back is a face's under a roof (`shade.cover`).
    private static let cover = String(Float(tints.shade.cover))
    private static let wallShadeLight = String(simd_dot(colour(.wallShade), SIMD3(0.2126, 0.7152, 0.0722)))
    private static let tints = MapTheme.bundledBase?.shading ?? MapTheme.Shading()
    /// The street by night (Base/theme.json's `shading.night`).
    static let night = tints.night
    private static let headColour: String = { let c = Atmosphere.lin(night.head, 1); return "float3(\(c.x), \(c.y), \(c.z))" }()

    static let surfaceSetup = """
    float4x4 iv = scn_frame.inverseViewTransform;
    float3 Pv = _surface.position;
    float3 P = (iv * float4(Pv, 1.0)).xyz;
    float3 C = iv[3].xyz;
    float3 toP = P - C;
    float dist = length(toP);
    float3 V = toP / max(dist, 0.001);
    """

    /// Where the light given back to faces turned from the sun fades out, in shares of how far the sun's shadows reach:
    /// from just past it, so their end doesn't show as a brighter band, to where nothing is left.
    static let shadeFade = "1.1, 1.55"

    /// The ground of a wood past the end of the sun's shadows (wAmbSky.w metres ahead of the camera). Up to there the
    /// trees' shadows lie over nearly all of it; past there none is drawn, and a wooded hillside would have a line
    /// across it where it turned bright. So its floor (what the canopy leaves of the sky, `aoK`: `Forests.canopyLook`)
    /// carries on as dark as their shadows make it (wZenith.w: how much of the light they take), and comes back slowly
    /// further off.
    static let woodShade = """
    if (wAmbSky.w > 0.0 && -Pv.z > wAmbSky.w) {
        float bkFar = -Pv.z / wAmbSky.w;
        col *= 1.0 - wZenith.w * 0.8 * smoothstep(0.12, 0.38, 1.0 - aoK) * mix(1.0, 0.35, smoothstep(1.0, 4.0, bkFar));
    }
    """

    /// Lighting for lit world surfaces. Expects `albedo`, `N` (world normal), `sunK`, `aoK`, `bkSkyCol` (the sky's light: its
    /// colour on this face) and `bkSky` (1, or 0 for a face
    /// under cover, given no light for being turned from the sun).
    static let lighting = lit(turnedBy: "N")
    /// `turnedBy`: the normal that says how far a face is turned from the sun. The ground's is its own broad lie, not its
    /// photographs' bumps: a bump turned further away would get more light than its neighbours, and a shaded cliff have
    /// pale pools on it.
    private static func lit(turnedBy lie: String) -> String { """
    float ndl = max(dot(N, wSun.xyz), 0.0);
    float3 light = wSunCol.rgb * (ndl * sunK) + mix(wAmbGnd.rgb, bkSkyCol, N.y * 0.5 + 0.5) * aoK;
    // A face turned from the sun, more so the further it's turned: it gets no sun, and then the sun's shadow is laid over
    // it as well, so it's given back some of the sky's light and what the bright ground in front of it throws (wSunCol.w:
    // `WorldMaterials.shade`, less as the sun's shadows weaken), and none by where they may end (wAmbSky.w: how far they
    // reach, 0 where there are none), where no shadow is laid.
    float bkTurned = bkSky * wSunCol.w * smoothstep(0.0, 0.3, -dot(\(lie), wSun.xyz)) * (1.0 - smoothstep(\(shadeFade), dist / max(wAmbSky.w, 1.0)));
    light *= 1.0 + bkTurned * mix(float3(1.0), wAmbGnd.rgb * 3.0 / max(wAmbGnd.r + wAmbGnd.g + wAmbGnd.b, 1e-4), wAmbGnd.w);
    // The headlight and street lamps only when they're on: by day every lit pixel skips them.
    float4 bkHead = \(dynRead(0));
    if (bkHead.w > 0.0) {
        float4 bkHeadDir = \(dynRead(1));
        float3 d = bkHead.xyz - P;
        float dd = max(length(d), 0.01);
        float3 ld = d / dd;
        float cd = dot(-ld, bkHeadDir.xyz);
        float cone = smoothstep(bkHeadDir.w - 0.12, bkHeadDir.w + 0.09, cd) * (0.55 + 0.45 * smoothstep(0.93, 0.99, cd));
        light += \(headColour) * (bkHead.w * saturate((dd - 1.0) * 0.12) * cone * max(dot(N, ld), 0.0) / (1.0 + dd * dd * 0.003));
    }
    if (wLampCol.w > 0.001 && dist < \(lampFar)) {
        float3 bkLit = float3(0.0);
    """ + (0..<lampCount).map { i in
        """
        {
            float4 bkL = \(dynRead(2 + i));
            float3 d = bkL.xyz - P;
            float d2 = dot(d, d);
            float a = bkL.w * max(1.0 - d2 / \(lampReach), 0.0) / (1.0 + d2 * 0.022);
            bkLit += wLampCol.rgb * (a * max(dot(N, d * rsqrt(d2 + 0.01)), 0.0));
        }

        """
    }.joined() + """
        // A wall is lit at its foot, less the higher it stands over the lamps (some 6 m over you).
        light += bkLit / (1.0 + max(P.y - bkHead.y - 5.0, 0.0) * (1.0 - abs(N.y)) * \(Float(night.rise)));
    }

    """
    }

    /// The low sun along the edges of what stands up (poles, trunks, cacti, walls) on the side it's on, on Spectacular and Ultra.
    static let lowSunEdge = """
    if (wMisc.z > 0.5 && wSun.y > 0.0 && wSun.y < 0.45) {
        // (Less on what the sun has lit already: a pale wall seen along its length would glare.)
        float turn = 1.0 - abs(dot(N, V));
        col += wSunCol.rgb * (albedo * 1.6 + 0.10) * (saturate(1.5 - 0.4 * (col.r + col.g + col.b)) * turn * sqrt(turn) * saturate(dot(N, wSun.xyz) * 1.3 + 0.12) * sunK * (1.0 - smoothstep(0.18, 0.45, wSun.y)));
    }
    """

    static let facetNormal = """
    float3 nv = normalize(cross(dfdx(Pv), dfdy(Pv)));
    if (dot(nv, Pv) > 0.0) { nv = -nv; }
    float3 N = normalize((iv * float4(nv, 0.0)).xyz);
    """

    /// A model with normals of its own (its file's `vn`) is shaded round by them, turned to the side you see; a face without
    /// stays flat, exactly as `facetNormal` has it (`bkRound` is nothing there).
    static let ownNormal = """
    if (dot(in.bkRound, in.bkRound) > 0.05) {
        float3 rn = normalize(in.bkRound);
        if (dot(rn, nv) < 0.0) { rn = -rn; }
        N = normalize((iv * float4(rn, 0.0)).xyz);
    }
    """

    /// Hands the fragment a corner's own normal, seen from the eye, or nothing where it has none (`MeshData.noNormal`).
    static let roundNormal = """
    #pragma varyings
    float3 bkRound;
    #pragma body
    float3 on = _geometry.normal;
    out.bkRound = dot(on, on) > 0.01 ? normalize((scn_node.modelViewTransform * float4(on, 0.0)).xyz) : float3(0.0);
    """

    /// `roundNormal` for faces that lie on the ground (`WorldMaterials.draped`): drawn as if a little nearer than they are,
    /// more so the further off, where the ground's own triangles are bigger and stand further proud of what lies on them.
    /// Moved along the line from the eye, so they stay where they are in the picture.
    static let drapedNormal = roundNormal + """

    float3 toEye = (scn_node.inverseModelViewTransform * float4(0.0, 0.0, 0.0, 1.0)).xyz - _geometry.position.xyz;
    _geometry.position.xyz += toEye * (0.015 * smoothstep(10.0, 60.0, length(toEye)));
    """

    /// Trees and bushes (sway kind 1 in uv.y) carry smooth vertex normals: shade them round, with a faint hint of the
    /// facets left in, turned to whichever side of a frond faces you. Leaf cards (kind 6) take their crown's normal as it
    /// is, pointing out from the crown's middle, so the whole crown is lit as one round mass and a card never flips
    /// between its lit and its shaded side as it sways in the wind or as you ride past, which would flicker. The wind
    /// moves the geometry, not the normals, so the facets' share is kept small: a swaying tree keeps its colour. Flags
    /// and crowds stay faceted.
    static let foliageNormal = """
    float bkBlade = 0.0;
    {
        float fk = _surface.diffuseTexcoord.y;
        // (A mesh without normals of its own: its facet's.)
        float3 rn = dot(in.bkRound, in.bkRound) > 1e-6 ? normalize(in.bkRound) : nv;
        if (fk >= 6.0 || fk < -0.5) {
            // A leaf card, or one of the crowd's people (CrowdRig: shaded round, their normals posed with them). The
            // corners' own normal (`animate`): SceneKit's is turned round on a face that's wound away from you, which
            // half a crown's cards are, and lit them from below.
            N = normalize((iv * float4(rn, 0.0)).xyz);
            // A person's clothes and hair lean a little to the sun, so few corners turn from light to shade less suddenly (their
            // bare skin has its own way: `CrowdRig.skinFacing`).
            if (fk < -0.5 && (in.bkFace.y < 0.0 || in.bkFace.y > 0.5)) { N = normalize(N + wSun.xyz * 0.3); }
        } else if (fk > 0.99 && fk < 1.995) {
            // A frond is lit on whichever side you see. A blade of grass isn't: it stands upright, its normals pointing
            // up so that it's lit as the ground it grows from, and turned to the side you see, half of every tuft would
            // be black.
            float3 sv = rn;
            bool blade = abs(N.y) < 0.5 && (iv * float4(sv, 0.0)).y > 0.75;
            if (!blade && dot(sv, nv) < 0.0) { sv = -sv; }
            bkBlade = blade ? 1.0 : 0.0;
            N = normalize((iv * float4(normalize(mix(nv, sv, 0.93)), 0.0)).xyz);
        }
    }
    """

    /// The crowd's people's faces (CrowdRig, `bkFace` from `animate`): the face picture over the person's own skin (its
    /// colour multiplies the skin; where its alpha is under 1 it is also a colour of its own, the whites of the eyes, so
    /// they're white on every face; Tools/textures/make_faces.py).
    static let faceArgs = "texture2d<float> wFace;\n"
    static let faceVaryings = """
    #pragma varyings
    float3 bkRest;
    float2 bkFace;
    float3 bkRound;
    """
    static let faceDecl = "constexpr sampler bkFaceS(address::clamp_to_edge, filter::linear, mip_filter::linear);\n" + CrowdRig.skinLight
    static let faceBody = """
    bool bkBare = _surface.diffuseTexcoord.y < -0.5 && in.bkFace.y >= 0.0 && in.bkFace.y < 0.5;
    // (Its lower half is their clothes, on Spectacular and Ultra: `CrowdRig.clothes`.)
    if (_surface.diffuseTexcoord.y < -0.5 && in.bkFace.x >= 0.0 && (in.bkFace.y < 0.5 || wMisc.z > 0.5)) {
        float4 fc = wFace.sample(bkFaceS, in.bkFace, bias(-0.7));
        albedo = mix(albedo * fc.rgb, fc.rgb, saturate(2.0 * (1.0 - fc.a)));
    }
    """

    /// Leaf cards (uv.y kind 6): cut out by the leaf texture's alpha, shaded by its light and dark leaves. Done first, and
    /// what's cut out is lit and fogged no further (`bkCut`): it's half of every card, and a crown is many cards deep. Not
    /// in the grid country, whose lines need a pixel's neighbours.
    static let leafCard = """
    float bkLeafLight = 0.0;
    float3 bkLeafTone = float3(1.0);
    bool bkCut = false;
    float bkGrass = 0.0;
    {
        float2 luv = _surface.diffuseTexcoord;
        // How squarely the card faces the eye (its own flat normal, from the screen-space slope of its surface). A
        // card turned well away shows its leaves squashed into streaks, as a brush would paint them: it thins as it turns
        // and is gone before that, and the crown's other cards, which face the eye, fill in. Not a conifer's boughs (the
        // picture's last quarter): they lie flat, and are mostly seen from the side; nor far off, where a crown has few cards.
        float3 cardN = normalize(cross(dfdx(Pv), dfdy(Pv)));
        float facing = abs(dot(cardN, normalize(Pv)));
        if (luv.y >= 6.0) {
            // (From kind 8, a card of grass: the grasses' picture, under the leaves' in the same texture.)
            bkGrass = step(8.0, luv.y);
            float2 tuv = float2(fract(luv.x) / 0.99, fract((luv.y - 6.0) * 16.0) / 0.98);
            // How small to take the picture comes from the coordinate before `fract`: at a card's edge a pixel's
            // coordinate can lie just past it, where `fract` jumps from 0 to 1, and the jump would read as a far
            // smaller, solid picture: dashes floating at far trees' cards' edges.
            float2 tx = dfdx(luv) * float2(1.0 / 0.99, 16.0 / 0.98), ty = dfdy(luv) * float2(1.0 / 0.99, 16.0 / 0.98);
            float side = float(wLeaf.get_width());
            float2 turn = mix(float2(0.28, 0.6), float2(0.1, 0.4), min(tuv.x, tuv.y) > 0.5 ? 1.0 : saturate((length(Pv) - 35.0) / 45.0));
            // (Grass stands across its own patch, so its cards show till they're nearly edge on.)
            if (bkGrass > 0.5) { turn = float2(0.1, 0.22); }
            // A crown's spray keeps its shape however its card is turned: the picture is read about its quarter's middle at one
            // scale across the screen both ways, or a card half turned away shows its leaves drawn out into upright strokes.
            // What's lost is the picture's own outline, so the card's is rounded off instead, ragged by its leaves (below).
            float rim = 0.0;
            if (bkGrass < 0.5 && min(tuv.x, tuv.y) <= 0.5) {
                float2 along = float2(tx.x * tx.x + ty.x * ty.x, tx.y * tx.y + ty.y * ty.y) + 1e-12;
                float2 keep = sqrt(min(along.yx / along, 1.0));
                float2 mid = step(0.5, tuv) * 0.5 + 0.25, off = tuv - mid;
                float2 wide = off * max(0.62 / keep.yx, 1.0);      // (never much taller than it's wide)
                rim = dot(wide, wide) * 17.7 * saturate(5.0 - 5.0 * min(keep.x, keep.y));
                if (max(tuv.x, tuv.y) <= 1.0) { tuv = mid + off * keep; }
                tx *= keep; ty *= keep;
            }
            // (Between the size it's squashed to and the size it's seen along, or a card half turned is a blur.)
            float4 leaf = wLeaf.sample(bkS, float2(tuv.x, (tuv.y + bkGrass) * side / float(wLeaf.get_height())), level(0.5 * log2(max(max(dot(tx, tx), dot(ty, ty)) * side * side * max(facing, 0.35), 1.0))));
            bkCut = leaf.a < mix(1.01, 0.45, smoothstep(turn.x, turn.y, facing)) || max(tuv.x, tuv.y) > 1.0 || rim > 0.42 + 0.75 * leaf.r;
            // The leaves in shade a little cooler than those in the light, as real ones are, which let it through.
            bkLeafTone = (0.62 + 0.55 * leaf.r) * mix(\(tint(.leafShade)), \(tint(.leafSun)), leaf.r);
            bkLeafLight = 0.35 + 0.65 * leaf.r;
            // Grass is lit as the ground it grows from, dark among its roots and light at its tips, not as a crown is.
            if (bkGrass > 0.5) {
                bkLeafTone = mix(\(tint(.bladeRoot)), \(tint(.bladeTip)), smoothstep(0.05, 0.75, leaf.r)) * (0.6 + 0.6 * leaf.r);
                bkLeafLight = 0.0;
                bkBlade = 1.0;
            }
        }
    }
    if (bkCut) { discard_fragment(); }
    if (!bkCut || wMisc.w > 0.0) {
    """

    /// No two trees alike: a crown is a little warmer or cooler, and lighter or darker, than its neighbours' (by its tree's
    /// phase, the whole number in a leaf card's u), and bluer the higher in the mountains it grows. A blade of grass is
    /// dark at its root, among the others, and lightest at its tip.
    static let leafOwn = """
    if (bkLeafLight > 0.0) {
        // A card in a flower's colour (redder than it's green, and not an autumn leaf's brown) is a spray in blossom: its
        // light leaves are the petals, and the rest leaves, as light or dark as the flowers are there.
        if (albedo.r > albedo.g * 1.02 && albedo.b > albedo.r * 0.1) {
            float petal = smoothstep(0.675, 0.753, bkLeafLight);
            float bloom = smoothstep(1.02, 1.08, albedo.r / max(albedo.g, 0.0001)) * smoothstep(0.1, 0.18, albedo.b / albedo.r);
            albedo = mix(albedo, \(tint(.leafAmongFlowers)) * albedo.r, bloom * (1.0 - petal));
        }
        float own = fract(floor(_surface.diffuseTexcoord.x) * 0.618034);
        albedo *= (1.0 + (own * 2.0 - 1.0) * \(tint(.leafOwn))) * (0.8 + 0.36 * fract(own * 7.31));
        albedo *= mix(float3(1.0), \(tint(.leafHigh)), smoothstep(500.0, 2600.0, P.y));
        // Each leaf stands out from the ones behind it close to; far off, where the picture averages them, as light as ever.
        // The darkest keep over half their light: the sun's shadow is laid over them after, and in a street's they'd go black.
        albedo *= 0.62 + 0.96 * (bkLeafLight - 0.35);
        // By night (wLampCol.w; dusk keeps its colours) the eye sees little of its green, under the lamps as under the moon.
        albedo = mix(albedo, \(grey("albedo")) * \(tint(.leafNight)), 0.28 * smoothstep(0.6, 1.0, wLampCol.w));
    } else if (bkGrass > 0.5) {
        albedo = mix(albedo, \(grey("albedo")) * \(tint(.leafNight)), 0.28 * smoothstep(0.6, 1.0, wLampCol.w));
    } else if (bkBlade > 0.0) {
        albedo *= mix(\(tint(.bladeRoot)), \(tint(.bladeTip)), fract(_surface.diffuseTexcoord.y));
    }
    """

    /// How leaves take the light, on every level. A crown isn't a solid ball: the leaves you see through its gaps, on its far
    /// side (their normals point away from you), and those under it are its inside, dark and cool (`leaf-deep`); those the
    /// sun is on, and more so those it's behind, let it through, a warm yellow-green (`leaf-through`), most at the crown's
    /// edge where it's thin; and a little comes through everywhere, so a crown's shaded side is a deep green, never black.
    /// Each lump of it is lighter on top, under the open sky, than beneath. Dark needles (a spruce's, a cypress's) let little
    /// through. Grass, ferns and palm fronds, which aren't cards, let it through the same way. On Spectacular
    /// and Ultra (wMisc.z) a leaf's wax shines too: a broad glint, stronger on the pale grey-green leaves (an olive's),
    /// which take some of the sky's light as well.
    static let leafLight = """
    {
        float card = step(0.001, bkLeafLight);
        float thin = bkLeafLight;
        if (_surface.diffuseTexcoord.y > 0.99 && _surface.diffuseTexcoord.y < 1.995) {
            thin = max(bkBlade * fract(_surface.diffuseTexcoord.y), 0.6 * saturate((albedo.g - max(albedo.r, albedo.b)) * 24.0));
        }
        thin = max(thin, bkGrass * 0.3);
        if (thin > 0.0) {
            float side = dot(N, V);
            float broad = mix(1.0, smoothstep(0.02, 0.09, albedo.g), card);
            col *= 0.72 + 0.28 * broad;
            float up = smoothstep(-0.02, 0.12, wSun.y);
            float3 given = \(tint(.leafThrough)) * (wSunCol.rgb + wGlow.rgb * 0.35) * (thin * broad * sunK * up);
            // The sun gets in through the gaps too, in patches a couple of metres across on the leaves that catch it, so a
            // crown that shades itself has lumps and depth. (The sun's shadow is laid over them after: where there's none, on
            // Smooth or past its reach, there are no patches.)
            float gaps = 0.0;
            if (card > 0.0 && dist < wAmbSky.w * 1.55) {
                gaps = saturate(2.0 * sin(P.x * 1.1 + P.y * 0.9) * sin(P.y * 1.3 - P.z * 1.3) + thin - 0.95) * abs(side) * (1.0 - smoothstep(\(shadeFade), dist / wAmbSky.w));
            }
            col += albedo * given * (card * (0.55 + 2.4 * gaps) * (1.0 - ndl) * (1.0 - 0.35 * saturate(side)));
            col *= mix(1.0, mix(0.7, 1.18, saturate(N.y * 0.7 + 0.45)), card);
            float deep = card * (smoothstep(-0.2, 0.6, side) + 0.4 * saturate(-N.y)) * (1.3 - 0.6 * thin);
            col *= mix(float3(1.0), \(tint(.leafDeep)), saturate(deep));
            float toSun = max(dot(V, wSun.xyz), 0.0);
            float rim = 1.0 - abs(side);
            col += albedo * given * (toSun * toSun * (1.0 - 0.5 * abs(side)) + mix(0.18, 0.3 * rim * rim, card) * ndl);
            if (wMisc.z > 0.5) {
                float pale = min(albedo.r, min(albedo.g, albedo.b)) / max(max(albedo.r, max(albedo.g, albedo.b)), 0.001);
                float silver = card * smoothstep(0.3, 0.5, pale);
                float shine = max(dot(N, normalize(wSun.xyz - V)), 0.0);
                shine *= shine; shine *= shine; shine *= shine;
                col += \(tint(.leafGloss)) * (wSunCol.rgb * (shine * sunK * (1.0 + 2.0 * silver)) + wAmbSky.rgb * (2.0 * silver)) * (thin * thin);
            }
        }
    }
    """

    /// The ground's: a peak that stands well over the horizon keeps a little of its own light and shade as the haze closes, or
    /// it's a flat shape paler than the deep sky behind it, a ghost.
    static let peakFog = applyFog.replacingOccurrences(of: "smoothstep(wHorizon.w * 0.55, wHorizon.w, dist)",
                                                       with: "smoothstep(wHorizon.w * 0.55, wHorizon.w, dist) * (1.0 - 0.24 * smoothstep(0.03, 0.12, V.y))")

    /// The same on Spectacular and Ultra, and past two kilometres or so a peak is rock and light alone: turf on it,
    /// under blue haze, would be turquoise patches like holes to the sky; and its sunlit side is warm (`far-sun`), so
    /// it's never the sky's own blue, and its shaded side deeper (`far-shade`), or the haze leaves it flat.
    static let farPeakFog = """
    float bkPeak = smoothstep(1500.0, 2600.0, dist) * smoothstep(0.02, 0.08, V.y);
    if (bkPeak > 0.0) { col.g = min(col.g, mix(col.g, max(col.r, col.b), bkPeak)); }
    """ + peakFog + """
    if (bkPeak > 0.0) {
        float lit = dot(N, wSun.xyz);
        col *= mix(float3(1.0), \(tint(.farShade)), bkPeak * (1.0 - smoothstep(0.05, 0.55, lit)));
        col += wSunCol.rgb * \(tint(.farSun)) * (bkPeak * fa * saturate(lit * 1.2 + 0.1));
    }
    """

    static let applyFog = """
    float fa = bkFog(C, V, max(dist - wGlow.w, 0.0), wFog);
    if (wHorizon.w > 0.0) { fa = max(fa, smoothstep(wHorizon.w * 0.55, wHorizon.w, dist)); }
    if (fa > 0.002) { col = mix(col, bkFogColor(V, wSun.xyz, bkAir(V, wHorizon.rgb, wFog.w, fa), wGlow.rgb), fa); }
    """

    /// Glass in the 16 x 16 facade atlas. Match the painted reveal and
    /// meeting rails in RetroAtlases. Derivatives fade sub-pixel detail
    /// before it crawls. Uses the sky uniforms already on the material.
    static let windowGlass = """
    {
        float2 bayUV = _surface.diffuseTexcoord * 16.0;
        float2 footprint = fwidth(bayUV);
        float detailK = 1.0 - smoothstep(0.055, 0.21, max(footprint.x, footprint.y));
        if (detailK > 0.0 && wMisc.w < 0.5) {
            float2 pane = fract(bayUV) * 32.0 - float2(16.0, 16.5);
            float2 edge = float2(11.0, 10.5) - abs(pane);
            float2 fw = max(footprint * 16.0, float2(0.45));
            float2 mask = smoothstep(-fw, fw, edge) * smoothstep(-fw, fw, abs(pane) - float2(0.5, 0.7));
            float glass = mask.x * mask.y * detailK;
            // A cool sky at the top of a pane, earth and street level below.
            float3 ray = reflect(V, N);
            float3 sky = mix(wHorizon.rgb, wZenith.rgb, saturate(ray.y * 1.6));
            float above = smoothstep(-0.18, 0.18, ray.y);
            float3 outside = mix(wAmbGnd.rgb * 0.32, sky, above);
            float grazing = 1.0 - saturate(abs(dot(N, V)));
            float reflectance = 0.085 + 0.48 * grazing * grazing * grazing;
            if (wMisc.z > 0.5) {
                // Broad sun glints at grazing angles, never a hard white flash.
                float glint = max(dot(ray, wSun.xyz), 0.0);
                glint *= glint; glint *= glint; glint *= glint;
                glint *= glint; glint *= glint;
                outside += wSunCol.rgb * (glint * sunK * 0.50);
            }
            col = mix(col, outside, glass * reflectance);
        }
    }
    """

    /// A face that shines carries how in its colour's alpha (`WorldSurfaces.shine`), which SceneKit multiplied its colour
    /// by. `bkRough`: 0 a mirror to 1 dull; 1 on every other face.
    static let shineDecode = """
    float bkRough = 1.0, bkMetal = 0.0;
    if (_surface.diffuse.a > 0.905 && _surface.diffuse.a < 0.999) {
        albedo = _surface.diffuse.rgb / _surface.diffuse.a;
        bkMetal = _surface.diffuse.a < 0.955 ? 1.0 : 0.0;
        bkRough = saturate((_surface.diffuse.a - (bkMetal > 0.5 ? \(WorldSurfaces.metalFrom) : \(WorldSurfaces.shineFrom))) / \(WorldSurfaces.shineSpan));
    }
    """

    /// What a face that shines throws back: the sun as a highlight, and the sky and the ground as it would mirror them,
    /// worked out from the sky's own colours (no picture, no pass). Metal in its own colour, anything else white and more
    /// so at a slant. The highlight widens with distance and where the face curves within a pixel, so it can't flicker.
    static let gloss = """
    if (bkRough < 0.999) {
        float r = bkRough * \(WorldSurfaces.dull);
        float3 dn1 = dfdx(N), dn2 = dfdy(N);
        float bend = min(dot(dn1, dn1) + dot(dn2, dn2), 0.5);
        float wide = max(r * r, 0.075) + bend * 0.5 + min(dist * 0.0009, 0.25);
        float3 R = reflect(V, N);
        float nv = saturate(-dot(N, V));
        float slant = 1.0 - nv;
        float slant2 = slant * slant;
        float3 f0 = mix(float3(max(0.11 - 0.12 * r, 0.03)), saturate(albedo * 1.15 + 0.05), bkMetal);
        float3 f = f0 + (max(float3(1.0 - r), f0) - f0) * (slant2 * slant2 * slant);
        // The sky from its horizon up; under it a dark line of country, then the ground at your feet.
        float soft = 0.03 + r * 0.6 + min(dist * 0.002, 0.3) + bend;
        float3 over = mix(wHorizon.rgb, wZenith.rgb, sqrt(saturate(R.y)));
        float3 under = mix(wAmbGnd.rgb, wHorizon.rgb, 0.45) * (mix(0.12, 0.85, saturate(-R.y * 1.8)) * (0.3 + 0.7 * bkMetal));
        float low = 1.0 - smoothstep(0.15, 0.7, wSun.y);
        float toSun = max(dot(R, wSun.xyz), 0.0);
        toSun *= toSun; toSun *= toSun;
        over += wGlow.rgb * (toSun * 0.5 * low);
        col *= (1.0 - 0.7 * bkMetal) * (1.0 - f);
        col += f * mix(under, over, smoothstep(-soft, soft, R.y));
        float3 H = normalize(wSun.xyz - V);
        float nh = saturate(dot(N, H)), lh = saturate(dot(wSun.xyz, H));
        float w2 = wide * wide;
        float dd = nh * nh * (w2 - 1.0) + 1.0001;
        float hit = w2 / (dd * dd * max(lh * lh, 0.1) * (wide * 4.0 + 2.0));
        // (Held down the rougher it is, so only lacquer's and chrome's small hot spots are bright enough to glow.)
        col += min(wSunCol.rgb * f0 * (hit * ndl * sunK), float3(2.6 - 2.6 * r));
        // At night, close to, the street lamps' points in it.
        if (wMisc.z > 0.5 && wLampCol.w > 0.001 && dist < 45.0 && r < 0.55) {
            float tight = mix(260.0, 30.0, r * 1.8);
            float seen = 0.0;
    """ + (0..<lampCount).map { i in
        """
            {
                float4 bkL = \(dynRead(2 + i));
                float3 d = bkL.xyz - P;
                float d2 = dot(d, d);
                float s = max(dot(R, d * rsqrt(d2 + 0.01)), 0.0);
                seen += bkL.w * exp2((s - 1.0) * tight) / (1.0 + d2 * 0.004);
            }

        """
    }.joined() + """
            col += f * wLampCol.rgb * (seen * 2.2 * wLampCol.w * (1.0 - smoothstep(30.0, 45.0, dist)));
        }
    }
    """

    /// Rain on everything that isn't ground or road (wEnv.y: how wet it is, 0 in the dry and on signs): what it lands on
    /// is darker, most where it faces up; close to, on Spectacular and Ultra (wMisc.z), walls are streaked where it runs
    /// down them.
    static let rainSoak = """
    if (wEnv.y > 0.0) {
        float up = smoothstep(0.1, 0.8, N.y);
        float soak = 0.14 + 0.12 * up;
        if (wMisc.z > 0.5 && dist < 60.0 && abs(N.y) < 0.3) {
            float run = wTex.sample(bkS, float2((P.x + P.z) * 0.19, P.y * 0.012), level(0.0)).a;
            soak += 0.16 * smoothstep(0.45, 0.7, run) * (1.0 - smoothstep(30.0, 60.0, dist));
        }
        albedo *= 1.0 - soak * wEnv.y;
    }
    """

    /// And from Balanced up (wEnv.w), what faces up shines with the sky at a low angle, as the wet road does.
    static let rainGloss = """
    if (wEnv.y * wEnv.w > 0.0 && N.y > 0.1) {
        float3 R = reflect(V, N);
        float fres = 0.04 + 0.96 * pow(1.0 - max(-dot(V, N), 0.0), 5.0);
        col = mix(col, mix(wHorizon.rgb, wZenith.rgb, sqrt(saturate(R.y))), fres * wEnv.y * smoothstep(0.1, 0.8, N.y) * 0.4);
    }
    """

    /// Bright ground (snow, pale sand) eases towards white, all three channels together, rather than clipping: its drifts
    /// keep their form and its colour stays. Not the grid country's, whose lines are meant to glow.
    static let brightGround = """
    if (wMisc.w < 0.5) {
        float bright = max(col.r, max(col.g, col.b));
        if (bright > 0.7) { col *= (0.7 + 0.28 * (1.0 - exp((0.7 - bright) / 0.42))) / bright; }
    }
    """

    /// Use the existing noise atlas in world metres. Fold the rock strata
    /// around the hillside and let the larger shapes survive in the distance.
    /// The grid and maps with a custom ground shader keep their own surfaces. By the ground's own lie (`bkGround`), not
    /// its photographs' bumps, whose tilted grains speckled level ground with rock.
    /// `marked`: some of the ground may be the grid country's (`bkOnGrid`). It's worked out there too and put back, never
    /// skipped: the noise's sizes come from the four pixels of a square, and one of them that lies off a triangle's edge
    /// can read a mark that isn't there, and would leave the others a wrong size (specks along the far ground).
    private static func hillside(marked: Bool, crags: CragShader.Knows) -> String { """
        float bkGlint = 0.0;
        if (wMisc.w < 0.5) {
            float3 bkBefore = albedo;
            float steep = 1.0 - smoothstep(0.48, 0.91, bkGround.y);
            float2 bed = float2(dot(P.xz, float2(0.73, -0.61)), P.y + dot(P.xz, float2(0.09, 0.16)));
            float4 fold = wTex.sample(bkS, P.xz * 0.0017 + P.y * 0.00071);
            float dry = (fold.a - 0.5) * 0.42;
            // Warmer open turf, cooler hollows. Retain the authored hue of snow and sand.
            float turf = smoothstep(0.0, 0.09, albedo.g - min(albedo.r, albedo.b));
            albedo *= 1.0 + dry * mix(\(tint(.dryGround)), \(tint(.dryTurf)), turf);
            \(CragShader.setup(crags))
            \(CragShader.body(crags))
            \(marked ? "if (bkOnGrid > 0.5) { albedo = bkBefore; bkGlint = 0.0; }" : "")
        }
        """ }

    /// Buildings, trees, rocks and most props: faceted, with drifting cloud shadows.
    static let lit = litShader(smooth: false)
    /// Paint on the road: `lit`, a little thin everywhere. On Spectacular and Ultra, rubbed down to the road's stones where the
    /// wheels run (its uv x: metres from the middle of the road, 0 where that isn't known), and scuffed away along its edges (its uv
    /// y: 1 at a stroke's edge, 0 down its middle or where that isn't known) and in small chips.
    static let paint = lit + """

        {
            float bkPaint = 0.93;
            if (wMisc.z > 0.5) {
                float2 bkTyre = (_surface.diffuseTexcoord.xx - float2(1.55, 3.2)) / 0.34;
                float bkRub = 0.16 + 0.5 * (exp(-bkTyre.x * bkTyre.x) + exp(-bkTyre.y * bkTyre.y)) * step(0.01, _surface.diffuseTexcoord.x);
                float bkStones = smoothstep(0.34, 0.66, wTex.sample(bkS, P.xz * 1.1).r);
                bkPaint *= 1.0 - bkRub * bkStones;
                float bkNearPaint = 1.0 - smoothstep(16.0, 40.0, dist);
                if (bkNearPaint > 0.0) {
                    float bkChip = wTex.sample(bkS, P.xz * 0.43).g * 0.55 + wTex.sample(bkS, P.xz * 1.1).g * 0.45;
                    float bkEdgeWorn = _surface.diffuseTexcoord.y;
                    bkPaint *= 1.0 - bkNearPaint * (0.35 * smoothstep(0.82, 1.02, bkEdgeWorn * 0.36 + bkChip + 0.06 * bkStones) + 0.3 * smoothstep(0.60, 0.72, bkChip));
                }
            }
            _output.color = float4(_output.color.rgb * bkPaint, bkPaint);
        }
    """
    /// Terrain: smooth vertex normals, baked sun shadows (uv.x, weighted by wEnv.z: they fade as the day moves
    /// the sun away from where they were baked) and cavity shading (uv.y), ground detail, a wet or snowy shine,
    /// and cloud shadows.
    static let terrain = litShader(smooth: true, grainOnly: true)
    static let mappedTerrain = litShader(smooth: true)
    /// The plain terrain where only some of the ride is in the grid country (`GroundPhotos.markCountries`).
    static let markedTerrain = litShader(smooth: true, grainOnly: true, marks: true)
    /// Terrain drawn in photographs by kind (GroundPhotos.swift), at a graphics level: put on the terrain material by
    /// `GroundPhotos.install` in place of `terrain`, on a world that has none of the ground's other looks (a texture,
    /// blocks, zones' grounds, layers), so it leaves their arguments out.
    static func terrainKinds(_ level: GroundPhotos.Level) -> String { litShader(smooth: true, photos: level) }
    /// Things that move (trees, flags, crowds): faceted, except trees, which are shaded smooth.
    static let foliage = litShader(smooth: false, foliage: true)
    /// A map's textured models (materials.json's `texture`): faceted and lit as the props are, the texture (times the
    /// faces' colours) as they're drawn, cut out where it's transparent.
    static let textured = litShader(smooth: false, textured: true, round: true)
    /// A model's projected texture (materials.json's `project`, `ModelTextureShader`): faceted and lit as the props are,
    /// the picture's detail over the faces' colours, its normal map close to.
    static let projected = litShader(smooth: false, projected: true, round: true)
    /// The props: `lit`, with a model's own normals (its file's `vn`) where it has them.
    static let props = litShader(smooth: false, round: true)

    static func litShader(smooth: Bool, foliage: Bool = false, textured: Bool = false, projected: Bool = false, windows: Bool = false,
                          photos: GroundPhotos.Level? = nil, grainOnly: Bool = false, marks: Bool = false, round: Bool = false) -> String {
        let normal = smooth ? "float3 N = normalize((iv * float4(_surface.normal, 0.0)).xyz);"
            : (foliage ? facetNormal + "\n" + foliageNormal : round ? facetNormal + "\n" + ownNormal : facetNormal)
        let occ = smooth
            ? "float sunK = mix(1.0, _surface.diffuseTexcoord.x, wEnv.z) * cl; float bkPhase = floor(_surface.diffuseTexcoord.y * 0.125) * 0.0625; float bkKind = floor(_surface.diffuseTexcoord.y * 0.5 - bkPhase * 64.0); float aoK = _surface.diffuseTexcoord.y - bkPhase * 128.0 - bkKind * 2.0;"
            : "float sunK = cl; float aoK = 1.0;"
        // Walls, roofs and everything else built: a grain close to (brick, stone, slate, render all have one), read
        // across whichever way the surface faces.
        // The ground's grain, or a map's own ground texture (wGroundK: x one over the metres a copy covers, y on, z
        // pixel art) times the ground's colours.
        // A map's theme zones by place (`wZoneK.x` on): each zone's ground (its texture or the grain, times its colour
        // against the theme's, `wGroundZTN`) by how much of it the point has, the theme's own for the rest.
        let mapGround = smooth && !grainOnly && photos == nil
        // What the hillsides know of the ground they're on (CragShader.swift).
        let crags: CragShader.Knows = photos.map { $0.full ? .full : .kinds } ?? .plain
        let detail = grainOnly ? """
            {
                // On a steep face laid from the side, long and low, its grain is beds of rock; from above it would run down it.
                bool bkUp = N.y > 0.74;
                float2 lay = bkUp ? P.xz : float2((abs(N.x) > abs(N.z) ? P.z : P.x) * 1.2, P.y * 4.0);
                albedo *= 1.0 + (bkDetail(wTex, lay, dist) - 1.0) * (bkUp ? 1.0 : 2.2);
            }
            """ : photos.map(GroundPhotos.body) ?? (smooth ? """
            if (bkKind > 0.5) {
                // A block of stone (1), sand (2) or snow (3) (theme.json's `ground.blocks`; its kind packed over the
                // corner's shade in y): its own texture on its top or, upright, on its side, a copy every 1 / wKindK.xyz
                // metres, in its own colours.
                bool up = abs(N.y) >= 0.5;
                float tile = bkKind < 1.5 ? wKindK.x : (bkKind < 2.5 ? wKindK.y : wKindK.z);
                float2 kuv = (up ? P.xz : float2(abs(N.x) > abs(N.z) ? P.z : P.x, -P.y)) * tile;
                float4 kc;
                if (bkKind < 1.5) { kc = up ? (wKindK.w > 0.5 ? wStoneTop.sample(bkMapPix, kuv) : wStoneTop.sample(bkMapLin, kuv)) : (wKindK.w > 0.5 ? wStoneSide.sample(bkMapPix, kuv) : wStoneSide.sample(bkMapLin, kuv)); }
                else if (bkKind < 2.5) { kc = up ? (wKindK.w > 0.5 ? wSandTop.sample(bkMapPix, kuv) : wSandTop.sample(bkMapLin, kuv)) : (wKindK.w > 0.5 ? wSandSide.sample(bkMapPix, kuv) : wSandSide.sample(bkMapLin, kuv)); }
                else { kc = up ? (wKindK.w > 0.5 ? wSnowTop.sample(bkMapPix, kuv) : wSnowTop.sample(bkMapLin, kuv)) : (wKindK.w > 0.5 ? wSnowSide.sample(bkMapPix, kuv) : wSnowSide.sample(bkMapLin, kuv)); }
                albedo *= kc.rgb;
            } else if (wGroundSideK.y > 0.5 && abs(N.y) < 0.5) {
                // A block's side (theme.json's `ground.blocks`): its own texture, upright, a copy every wGroundSideK.x
                // metres up and along the face, its top row at the top of each step; or, where the block's top is part of
                // the way up a step, there (`bkPhase`: how far, packed in y over the kind, 8 for each sixteenth).
                float2 suv = float2(abs(N.x) > abs(N.z) ? P.z : P.x, -P.y) * wGroundSideK.x + float2(0.0, bkPhase * wGroundSideK.w);
                albedo *= (wGroundSideK.z > 0.5 ? wGroundSide.sample(bkMapPix, suv) : wGroundSide.sample(bkMapLin, suv)).rgb;
            } else if (wLayerK.x > 0.5) {
                // theme.json's ground.layers (GroundLayers.swift): the ground in photographs by steepness.
                \(GroundLayers.body)
            } else if (wZoneK.x > 0.5) {
                // wZoneGround's columns 0 and 1: each zone's ground (x one over the metres a copy covers, 0 for the grain;
                // yzw its colour against the theme's).
                float4 zw = bkZones(wZoneMap, wZoneK, P.xz);
                float rest = saturate(1.0 - zw.r - zw.g);
                float3 bkPx = dfdx(P), bkPy = dfdy(P);
                float3 gm = float3(0.0);
                if (rest > 0.002) { gm += rest * bkGroundPic(wGroundTex, wGroundK, wTex, P, N, bkPx, bkPy, dist, wMisc.z > 0.5); }
                if (zw.r > 0.002) { float4 z = wZoneGround[0]; gm += zw.r * bkGroundPic(wGroundZ1, float4(z.x, step(1e-6, z.x), wGroundK.z, 0.0), wTex, P, N, bkPx, bkPy, dist, wMisc.z > 0.5) * z.yzw; }
                if (zw.g > 0.002) { float4 z = wZoneGround[1]; gm += zw.g * bkGroundPic(wGroundZ2, float4(z.x, step(1e-6, z.x), wGroundK.z, 0.0), wTex, P, N, bkPx, bkPy, dist, wMisc.z > 0.5) * z.yzw; }
                albedo *= gm;
            } else if (wGroundK.y > 0.5) {
                albedo *= bkGroundPic(wGroundTex, wGroundK, wTex, P, N, dfdx(P), dfdy(P), dist, wMisc.z > 0.5);
            } else {
                albedo *= bkDetail(wTex, P.xz, dist);
            }
            """ : (foliage || textured || projected || windows ? "" : """
            {
                float nearK = 1.0 - smoothstep(25.0, 110.0, dist);
                if (nearK > 0.0 && bkMat < 0.0) {
                    float2 guv = abs(N.y) > 0.6 ? P.xz : float2(P.x + P.z, P.y);
                    float gr = wTex.sample(bkS, guv * 0.37).g * 0.6 + wTex.sample(bkS, guv * 0.071).a * 0.4;
                    albedo *= 1.0 + (gr - 0.5) * 0.34 * nearK * bkRough;
                }
            }
            """))
        let spec = smooth ? """
            {
                float bright = max(max(albedo.r, albedo.g), albedo.b);
                float dull = min(min(albedo.r, albedo.g), albedo.b);
                // Snow is bright and colourless; sand, desert rock and wheat are bright but coloured.
                float snowy = smoothstep(0.55, 0.8, bright) * (1.0 - smoothstep(0.08, 0.18, bright - dull));
                float gloss = wEnv.y * 0.1 + snowy * 0.08;
                if (gloss > 0.001) {
                    float3 H = normalize(wSun.xyz - V);
                    float lit = smoothstep(0.0, 0.2, ndl);
                    float sp = pow(max(dot(N, H), 0.0), 28.0);
                    col += wSunCol.rgb * (sp * gloss * sunK * lit);
                }
            }
            """ : ""
        // Building materials (VernacularShader.swift): the lit props shader only.
        let built = !smooth && !foliage && !textured && !projected && !windows
        // World projections (WorldSurfaces.swift): the props' and the foliage's faces whose colour names a look.
        let surfaces = built || foliage
        // Faces that shine (`WorldSurfaces.shine`): the props and the projected pictures.
        let shines = built || projected
        return """
        #pragma arguments
        \(foliage ? litArgs : nonFoliageArgs)\(built ? vernacularArgs : "")\(projected ? ModelTextureShader.args : "")\(photos.map(GroundPhotos.args) ?? "")\(mapGround ? "texture2d<float> wGroundTex;\nfloat4 wGroundK;\ntexture2d<float> wGroundSide;\nfloat4 wGroundSideK;\ntexture2d<float> wStoneTop;\ntexture2d<float> wStoneSide;\ntexture2d<float> wSandTop;\ntexture2d<float> wSandSide;\ntexture2d<float> wSnowTop;\ntexture2d<float> wSnowSide;\nfloat4 wKindK;\ntexture2d<float> wZoneMap;\nfloat4 wZoneK;\nfloat4x4 wZoneGround;\ntexture2d<float> wGroundZ1;\ntexture2d<float> wGroundZ2;\n" + GroundLayers.args : "")
        \(surfaces ? WorldSurfaces.args : "")\(foliage ? faceArgs : "")
        \(foliage ? faceVaryings : round ? "#pragma varyings\nfloat3 bkRound;" : "")
        #pragma declaration
        \(fogDecl)
        \(noiseDecl)
        \(litDecl)
        \(foliage ? faceDecl : "")
        \(built ? vernacularDecl : "")
        \(photos.map { mapSamplers + GroundPhotos.decl($0) } ?? (mapGround ? mapSamplers + zoneDecl + groundPicDecl + GroundLayers.decl : ""))
        \(smooth && !mapGround ? CragShader.decl(crags) : "")
        \(projected ? mapSamplers : "")
        \(surfaces ? WorldSurfaces.decl : "")
        #pragma body
        \(surfaceSetup)
        \(normal)
        \(foliage ? leafCard : "")
        \(smooth && !mapGround ? "float3 bkGround = N;   // before the photographs' bumps tilt it" : "")
        \(photos != nil || marks ? GroundPhotos.country + "\nfloat bkGrid = max(wMisc.w, bkOnGrid);" : smooth ? "float bkGrid = wMisc.w;" : "")
        float cl = bkCloudShadow\(foliage ? "Up" : "")(wTex, P.xz, wEnv.x, \(clock));
        \(occ)
        float3 albedo = _surface.diffuse.rgb;
        \(textured ? "if (_surface.diffuse.a < 0.5) { discard_fragment(); }" : "")
        \(shines ? shineDecode : "")
        \(projected ? ModelTextureShader.body : "")
        \(surfaces ? WorldSurfaces.body(foliage: foliage) : "")
        float bkSky = 1.0;
        float3 bkSkyCol = wAmbSky.rgb;
        \(surfaces && !foliage ? """
        // A face under cover (`WorldSurfaces.covered`): its own colour, and little of the light for faces turned from the sun.
        if (_surface.diffuse.a > 0.6 && _surface.diffuse.a < 0.9) {
            albedo = _surface.diffuse.rgb / _surface.diffuse.a;
            if (_surface.diffuse.a < 0.775) { bkSky = \(cover); }
            // What's built into a hillside (`WorldSurfaces.roofed`, `hewn`): less of the sky's blue, and as bright (wSun.w).
            if (abs(_surface.diffuse.a - 0.75) > 0.025) {
                bkSkyCol = mix(bkSkyCol, \(tint(.wallShade)) * (dot(bkSkyCol, float3(0.2126, 0.7152, 0.0722)) / \(wallShadeLight)), wSun.w);
            }
        }
        """ : "")
        \(foliage ? faceBody : "")
        \(foliage ? "if (bkBare) { bkSky = 0.0; }   // (theirs is `bkSkinShade`)" : "")
        \(foliage ? "albedo *= bkLeafTone;\n" + leafOwn : "")
        \(built ? vernacular : "")
        \(detail)
        \(smooth && !mapGround ? hillside(marked: photos != nil || marks, crags: crags) : "")
        \(smooth ? "" : rainSoak)
        \(smooth && !mapGround ? lit(turnedBy: "bkGround") : lighting)
        \(foliage ? "if (bkBare) { light = bkSkinLight(light + wSunCol.rgb * ((bkSkinSun(dot(N, wSun.xyz)) - ndl) * sunK)) * (1.0 + wSunCol.w * bkSkinShade(dot(N, wSun.xyz)) + 0.6 * wLampCol.w); }" : "")
        \(windows ? "albedo *= 1.0 - saturate(_surface.emission.r * 1.6) * wLampCol.w;   // a lit room hides the glass's own blue" : "")
        float3 col = albedo * light\(photos == nil && !marks ? " + _surface.emission.rgb * wLampCol.w" : "");
        \(smooth ? woodShade : "")
        \(spec)
        \(smooth && !mapGround ? """
        col += wSunCol.rgb * (bkGlint * 0.5 * sunK * smoothstep(0.0, 0.2, ndl));
        if (bkGrid < 0.5) {
            float ridge = smoothstep(0.62, 1.0, 1.0 - saturate(-dot(N, V)));
            float air = smoothstep(95.0, 1100.0, dist);
            col += (wSunCol.rgb * 0.10 + wGlow.rgb * 0.06) * ridge * sunK * max(ndl, 0.0);
            col = mix(col, mix(wHorizon.rgb, wZenith.rgb, 0.32), air * 0.05);
        }
        """ : "")
        \(foliage ? """
        // Bounce from the sunlit verge into the crowd. Keep the facial
        // features readable against a bright sky without lighting them at night.
        if (_surface.diffuseTexcoord.y < -0.5) {
            float fill = (1.0 - smoothstep(0.0, 0.48, ndl)) * smoothstep(0.0, 0.35, wSun.y);
            float3 bounce = wAmbSky.rgb * 0.24 + wSunCol.rgb * 0.05;
            // (Skin gets more of the sky, and some whichever way it's turned: under a tree a face would be too dark to
            // read.)
            col += albedo * (bkBare ? bkSkinLight(bounce) * max(fill * 2.8, smoothstep(0.0, 0.35, wSun.y)) : bounce * fill);
            if (bkBare) { col = bkSkinTone(col); }
            // The low sun round their edges (Spectacular and Ultra).
            if (wMisc.z > 0.5 && wSun.y < 0.6) {
                float edge = pow(1.0 - saturate(-dot(N, V)), 3.0);
                col += wSunCol.rgb * (albedo * 0.8 + 0.12) * (edge * saturate(dot(N, wSun.xyz) + 0.35) * (1.0 - smoothstep(0.12, 0.6, wSun.y)) * 0.8);
            }
        }
        """ + leafLight : "")
        \(smooth ? "" : lowSunEdge)
        \(windows ? windowGlass : "")
        \(shines ? gloss : "")
        \(smooth ? "" : rainGloss)
        col += albedo * wMisc.y * 0.5;
        if (\(smooth ? "bkGrid" : "wMisc.w") > 0.0) {
            // The grid, as light: every line a thin bright core with a soft halo, the same width in metres however
            // far off (and never thinner than a pixel, so it doesn't crawl in the distance); a brighter cyan line
            // every fifth; pulses of energy running along the lines; and on anything that stands up (pyramids,
            // towers), level bands of the same light, so the whole world is drawn in wire.
            float flat = step(0.5, abs(N.y));
            float2 gp = mix(float2(P.x + P.z, P.y * 2.0), P.xz, flat);
            float2 cell = gp / 14.0;
            float2 fw = fwidth(cell) * 14.0;
            float2 dm = (0.5 - abs(fract(cell) - 0.5)) * 14.0;
            float2 dm5 = (0.5 - abs(fract(cell / 5.0) - 0.5)) * 70.0;
            float far = 1.0 - smoothstep(300.0, 1500.0, dist);
            float2 core = 1.0 - smoothstep(float2(0.05) + fw * 0.6, float2(0.11) + fw * 1.4, dm);
            float2 halo = exp(-dm * 2.2) * 0.28;
            float2 core5 = 1.0 - smoothstep(float2(0.09) + fw * 0.6, float2(0.2) + fw * 1.4, dm5);
            float2 halo5 = exp(-dm5 * 1.1) * 0.4;
            // Seen too small, the widened lines would cover the whole ground and draw a white band along the horizon: each
            // set fades out as its lines come to fill its cells, the close lines first, and the wide ones carry on.
            float2 keep = 1.0 - smoothstep(float2(0.10), float2(0.45), 2.0 * fw / 14.0);
            float2 keep5 = 1.0 - smoothstep(float2(0.10), float2(0.45), 2.0 * fw / 70.0);
            core *= keep;
            halo *= keep;
            core5 *= keep5;
            halo5 *= keep5;
            // On walls only the level bands (y), not uprights every 14 m.
            float2 use = mix(float2(0.0, 1.0), float2(1.0, 1.0), flat);
            float line = max(max(core.x, halo.x) * use.x, max(core.y, halo.y) * use.y);
            float line5 = max(max(core5.x, halo5.x) * use.x, max(core5.y, halo5.y) * use.y);
            // What stands up is lit a little from each side in the grid's two colours, so a block has faces and not only edges.
            col += mix(\(tint(.gridLine)), \(tint(.gridWide)), saturate(N.x * 0.9 + N.z * 0.45 + 0.5)) * ((1.0 - flat) * \(Float(night.form)) * far);
            // Pulses: a bright packet runs along each line, each line on its own beat.
            float t = \(clock);
            float2 id = floor(cell + 0.5);
            float px = fract(gp.y / 190.0 - t * 0.11 + fract(id.x * 0.371));
            float py = fract(gp.x / 190.0 - t * 0.09 + fract(id.y * 0.617));
            float pulse = core.x * use.x * smoothstep(0.93, 1.0, px) + core.y * use.y * smoothstep(0.93, 1.0, py);
            // A dark glass floor: the horizon's glow slides across it at a low angle.
            float fres = pow(1.0 - max(-V.y, 0.0), 5.0) * flat;
            col *= 1.0 - 0.35 * flat;
            // (Mostly the colour of the sky overhead, as bright as the glow: the glow's own orange would make the floor
            // brown.)
            float3 over = wZenith.rgb * (dot(wGlow.rgb, float3(0.3333)) / max(dot(wZenith.rgb, float3(0.3333)), 1e-4));
            col += mix(over, wGlow.rgb, 0.25) * fres * 0.18;
            // A saturated skirt of light around the wire, visible even
            // where the hardware doesn't run a bloom pass.
            float spill = max(halo.x * use.x, halo.y);
            float spill5 = max(halo5.x * use.x, halo5.y);
            // Where the close lines have gone, the ground keeps a little of their light.
            float gone = 0.10 * (1.0 - min(keep.x, keep.y)) * flat;
            col += \(tint(.gridLine)) * (line * 1.88 + spill * 0.44 + gone) * far;
            col += \(tint(.gridWide)) * (line5 * 1.78 + spill5 * 0.40) * far;
            col += \(tint(.gridPulse)) * pulse * 2.4 * far;
        }
        \(smooth ? (photos?.full == true ? farPeakFog : peakFog) : applyFog)
        \(smooth ? brightGround : "")
        _output.color = float4(bkGrade(col, wGrade), 1.0);
        \(foliage ? "}" : "")
        """
    }

    /// The ground's own texture with its `k` (x one over the metres a copy covers, y on, z pixel art), or the grain.
    /// Laid flat; where the ground (`N`, its smooth lie) is steeper than about 50 degrees, laid upright on the side it
    /// faces most instead, as a block's side is, or it would be stretched down the bank: at once in pixel art, over a
    /// narrow blend otherwise. `px`, `py`: how `P` changes across the screen, worked out before any branch.
    static let groundPicDecl = """
    inline float3 bkGroundPic(texture2d<float> t, float4 k, texture2d<float> noise, float3 P, float3 N, float3 px, float3 py, float dist, bool fine) {
        if (k.y < 0.5) { return float3(bkDetail(noise, P.xz, dist)); }
        float2 uv = P.xz * k.x;
        float3 c = bkMapTex(t, uv, k.z > 0.5, fine).rgb;
        float side = k.z > 0.5 ? step(N.y, 0.64) : 1.0 - smoothstep(0.61, 0.67, N.y);
        if (side > 0.0) {
            bool x = abs(N.x) > abs(N.z);
            float2 su = float2(x ? P.z : P.x, -P.y) * k.x;
            gradient2d g = gradient2d(float2(x ? px.z : px.x, -px.y) * k.x, float2(x ? py.z : py.x, -py.y) * k.x);
            c = mix(c, (k.z > 0.5 ? t.sample(bkMapPix, su, g) : t.sample(bkMapLin, su, g)).rgb, side);
        }
        return c;
    }
    """

    /// A road texture with its `k`, as the ground's.
    static let roadPicDecl = """
    inline float3 bkRoadPic(texture2d<float> t, float4 k, float2 uv, bool fine) { return bkMapTex(t, uv, k.z > 0.5, fine).rgb; }
    """

    /// How far the road's alpha falls across a band where one surface blends into the next: to nothing. (An alpha of
    /// nothing leaves the shader no colour; the road's mesh that stops half way, `RouteDressing.bandAlpha`, needs 0.5.)
    static let bandDepth: Float = 0.5

    /// Metres from a road's middle to the middle of each of its lanes; and a street's pavement, kerb's face to back.
    static let laneMiddle: Float = 2.4
    static let pavementWidth = RouteDressing.pavement.upperBound - RouteDressing.pavement.lowerBound

    /// The road: lit like the ground, plus a wet shine that mirrors the sky and the lamps in the rain.
    static let road = roadShader(nil)
    /// `photos`: Spectacular's and Ultra's, its surfaces in photographs (`RoadPictures`).
    static func roadShader(_ photos: RoadPictures.Level?) -> String { """
    #pragma arguments
    \(nonFoliageArgs)
    \(photos == nil ? "" : RoadPictures.args)
    texture2d<float> wRoadTex;
    float4 wRoadK;
    float4 wSmear;
    float4 wRoadEdge;
    texture2d<float> wRoadTex1;
    texture2d<float> wRoadTex2;
    texture2d<float> wRoadTex3;
    float4x4 wRoadZK;
    float4x4 wRoadZEdge;
    #pragma declaration
    \(fogDecl)
    \(noiseDecl)
    \(litDecl)
    \(mapSamplers)
    \(roadPicDecl)
    \(photos.map(RoadPictures.decl) ?? "")
    \(rainRings)
    /// A road surface's pattern (RoadSurface's kinds, 0 tarmac … 4 concrete): `tone` multiplies the colour, `bump` tips
    /// the normal (across, along the road), `gloss` is how much of the wet shine it takes, `patchK` how strongly the
    /// broad patches show. A sixth kind, 5, is the pavement beside a street (`RouteDressing.sidewalk`), kerb and flags.
    struct BkRoadPat { float tone; float3 tint; float2 bump; float gloss; float patchK; };
    /// A joint `w` metres either side of its middle, `d` metres off, over a pixel `f` metres wide: thinner than a pixel, it
    /// fades rather than shimmers.
    inline float bkJoint(float d, float w, float f) { return (1.0 - smoothstep(w, w + max(f, 0.004), d)) * w / (w + 0.5 * f); }
    inline BkRoadPat bkRoadPattern(float kind, float2 ruv, float4 tA, float patch, float grit, float wear, float edge, float near, texture2d<float> bkT) {
        BkRoadPat o;
        float tone = 1.0 + (grit - 0.5) * 0.7 * near + (tA.g - 0.5) * 0.25 * near;
        float3 tint = float3(1.0);
        float2 bump = float2(0.0);
        float gloss = 1.0;
        float patchK = 0.25;
        \(photos == nil ? "" : """
        if (kind > 1.5 && kind < 2.5) {
            // Setts are a photograph: only the wheels' polish is drawn.
            o.tone = 1.0 + wear * 0.07; o.tint = tint; o.bump = bump; o.gloss = 0.75; o.patchK = 0.2;
            return o;
        }
        """)
        if (kind < 0.5) {
            // Stone polished pale by the tyres, a dark line of oil down the middle of each lane between them, and warm
            // dust where nothing runs. Reuse the road's noise.
            float shoulder = edge * saturate(0.2 + 1.6 * (tA.g * 0.5 + patch * 0.5));
            float mid = abs(ruv.x) * \(RouteMap.halfWidth) - \(laneMiddle);
            float oil = exp(-mid * mid * 6.0) * smoothstep(0.28, 0.62, patch);
            tone *= 0.97 + wear * (0.16 + patch * 0.22) - oil * 0.22 - shoulder * 0.06;
            tint += \(tint(.roadDust)) * shoulder * near;
            gloss *= 0.9 + 0.1 * wear;
        } else if (kind < 1.5) {
            // Gravel: loose stone, two darker wheel tracks packed hard, the verge creeping in along a ragged edge.
            float ax = abs(ruv.x + (patch - 0.5) * 0.1);
            float track = exp(-pow((ax - 0.2) / 0.07, 2.0));
            tone = 1.0 + (grit - 0.5) * 1.0 * near * (1.0 - track * 0.6) + (tA.g - 0.5) * 0.6 * near;
            tone *= 1.0 - track * 0.28 + exp(-ax * ax * 90.0) * 0.07;
            float rag = smoothstep(0.66, 0.9, abs(ruv.x) + (tA.g - 0.5) * 0.5 * near + (patch - 0.5) * 0.3);
            tint = mix(tint, float3(0.6, 0.66, 0.46), rag * 0.75);
            gloss = 0.3 + track * 0.4;
            patchK = 0.4;
        } else if (kind < 2.5) {
            // Setts, laid in rows across the road, each row half a sett on from the last.
            float row = ruv.y / 0.24;
            float r0 = floor(row);
            float col = ruv.x * 13.9 + (r0 - 2.0 * floor(r0 * 0.5)) * 0.5;
            float c0 = floor(col);
            float2 sf = float2(col - c0, row - r0);
            float2 se = min(sf, 1.0 - sf) * float2(0.36, 0.24);
            float fine = 1.0 - smoothstep(0.25, 0.9, fwidth(row));
            float joint = 1.0 - smoothstep(0.012, 0.04, min(se.x, se.y));
            float h = bkHash(float2(c0 + 40.0, r0 - 50.0 * floor(r0 / 50.0)));
            tone = mix(0.9, (0.8 + 0.4 * h) * (1.0 - 0.5 * joint), fine) * (1.0 + (grit - 0.5) * 0.4 * near);
            tone *= 1.0 + wear * 0.08;
            bump = (sf - 0.5) * 0.3 * fine * (1.0 - joint);
            gloss = 1.0 - joint * fine * 0.8;
            patchK = 0.18;
        } else if (kind < 3.5) {
            // Planks across the road, butted end to end in staggered lengths, the grain running along each.
            float pl = ruv.y * 4.0;
            float p0 = floor(pl);
            float pf = pl - p0;
            float h = bkHash(float2(p0 - 48.0 * floor(p0 / 48.0), 7.0));
            float bx = ruv.x * 1.4 + h * 3.0;
            float bf = bx - floor(bx);
            float fine = 1.0 - smoothstep(0.25, 0.9, fwidth(pl));
            float gap = 1.0 - smoothstep(0.008, 0.028, min(min(pf, 1.0 - pf) * 0.25, min(bf, 1.0 - bf) * 3.57));
            float grain = bkT.sample(bkS, float2(ruv.x * 0.11 + h * 5.0, ruv.y * 1.7)).a;
            float h2 = fract(h * 7.31 + floor(bx) * 0.37);
            tone = mix(0.92, (0.78 + 0.38 * h2) * (1.0 + (grain - 0.5) * 0.7) * (1.0 - 0.72 * gap), fine);
            tone *= 1.0 + (grit - 0.5) * 0.2 * near + wear * 0.06;
            tint = mix(float3(1.0), float3(0.9, 0.97, 1.08), h * 0.5);
            bump = float2(0.0, (pf - 0.5) * 0.16 * fine);
            gloss = 0.65 * (1.0 - gap * fine);
            patchK = 0.2;
        } else if (kind > 4.5) {
            // A pavement: the kerb's long stones, then flags in rows across it, each row's joints its own.
            float m = (ruv.x + 1.0) * \(pavementWidth / 2), y = ruv.y;
            float fm = fwidth(m), fy = fwidth(y);
            bool kerb = m < 0.3;
            float deep = kerb ? 0.8 : 0.6;
            float r = y / deep, r0 = floor(r);
            float lay = bkHash(float2(r0 - 400.0 * floor(r0 / 400.0), kerb ? 3.0 : 9.0));
            float c = kerb ? 0.0 : (m - 0.3) / 0.75 + lay, c0 = floor(c);
            float seen = 1.0 - smoothstep(0.2, 0.6, max(fy, fm));
            float h = fract(lay * 43.7 + c0 * 0.381);
            float joint = bkJoint(min(r - r0, 1.0 - r + r0) * deep, 0.006, fy);
            if (!kerb) { joint = max(joint, bkJoint(min(c - c0, 1.0 - c + c0) * 0.75, 0.006, fm)); }
            joint = max(joint, bkJoint(abs(m - 0.3), 0.007, fm));
            tone = (1.0 + (h - 0.5) * (kerb ? 0.12 : 0.30) * seen) * (1.0 - 0.62 * joint);
            tone *= 1.0 + (grit - 0.5) * 0.35 * near + (tA.g - 0.5) * 0.3 * near;
            // Each flag a little warmer or cooler; the kerb a harder, greyer stone.
            float warm = (fract(h * 17.3) - 0.5) * 0.16 * seen;
            // (Its face darkens to its foot, where the gutter's shade and dirt lie.)
            tone *= 0.66 + 0.34 * smoothstep(-0.17, -0.03, m);
            tint = kerb ? \(tint(.kerbstone)) : float3(1.0 + warm, 1.0, 1.0 - warm);
            gloss = 0.62 * (1.0 - joint);
            patchK = 0.42;
        } else {
            // Concrete: slabs with a joint across the road every 6 m, tyre-darkened where the wheels run.
            float jf = fract(ruv.y / 6.0);
            float je = min(jf, 1.0 - jf) * 6.0;
            float joint = (1.0 - smoothstep(0.02, 0.06, je)) * (1.0 - smoothstep(0.03, 0.25, fwidth(ruv.y)));
            tone = (1.0 + (grit - 0.5) * 0.3 * near + (tA.g - 0.5) * 0.2 * near) * (1.0 - joint * 0.5) * (1.0 - wear * 0.07 - edge * 0.1);
            gloss = 0.85;
            patchK = 0.3;
        }
        o.tone = tone; o.tint = tint; o.bump = bump; o.gloss = gloss; o.patchK = patchK;
        return o;
    }
    #pragma body
    \(surfaceSetup)
    // What the road is made of rides in uv.x, four apart: 0 tarmac, 1 gravel, 2 setts, 3 planks, 4 concrete
    // (RoadSurface). What's left is the place across the road, −1…1; uv.y is metres along it.
    float2 ruv = _surface.diffuseTexcoord;
    // Where it meets other roads (`RoadJunctions`), flags ride above the rest, 2048 apart: 1 its centre line stops (it gives
    // way), 2 its left edge opens onto another road's carriageway, 4 its right edge does (no gutter there).
    float jflags = floor((ruv.x + 2.0) / 2048.0);
    ruv.x -= jflags * 2048.0;
    float noLine = fmod(jflags, 2.0);
    float openSide = ruv.x < 0.0 ? fmod(floor(jflags * 0.5), 2.0) : floor(jflags * 0.25);
    // Where one surface blends into the next, the next rides above it, 256 × its kind, and how far across the band the
    // colour's alpha says (1 none of it, `1 - bandDepth` all).
    float other = floor((ruv.x + 2.0) / 256.0);
    ruv.x -= other * 256.0;
    float bandT = saturate((1.0 - _surface.diffuse.a) * \(1 / bandDepth));
    float kind = floor((ruv.x + 2.0) * 0.25);
    ruv.x -= kind * 4.0;
    // A theme zone's own road (`RouteDressing.surface`: eight kinds a slot): its texture, colour and edge line.
    float zslot = floor(kind * 0.125 + 0.01);
    kind -= zslot * 8.0;
    float4 rk = wRoadK;
    float4 rEdge = wRoadEdge;
    if (zslot > 0.5) {
        // wRoadZK's and wRoadZEdge's columns: each zone road's (as wRoadK and wRoadEdge).
        int zi = int(min(zslot, 3.0)) - 1;
        rk = wRoadZK[zi];
        rEdge = wRoadZEdge[zi];
    }
    // A pavement's its own stone, whatever the road is.
    bool bkFoot = kind > 4.5;
    if (bkFoot) { rk = float4(0.0); rEdge = float4(0.0); }
    float near = 1.0 - smoothstep(30.0, 220.0, dist);
    // Tarmac: the stone in it close to (R, a tile about a metre across), and patchy wear further off (A).
    float4 tA = wTex.sample(bkS, P.xz * 0.31);
    float patch = wTex.sample(bkS, P.xz * 0.019).a;
    float grit = tA.r;
    // Where the wheels run: two tracks a lane, 1.6 m apart.
    float track = (abs(abs(ruv.x) * \(RouteMap.halfWidth) + (patch - 0.5) * 0.3 - \(laneMiddle)) - 0.8) * 2.7;
    float wear = bkFoot ? 0.0 : exp(-track * track);
    float edge = bkFoot ? 0.0 : smoothstep(0.80, 1.0, abs(ruv.x)) * (1.0 - openSide);
    // Each surface's pattern; where one blends into the next (a band either side of the change, `RouteDressing.roadBlend`),
    // both, the second taking over across the band along a ragged edge drawn from the stone's own grain and patches.
    // (In photographs, the grain is theirs.)
    float bkGrain = \(photos == nil ? "near" : "near * step(0.5, rk.y)");
    BkRoadPat pat = bkRoadPattern(kind, ruv, tA, patch, grit, wear, edge, bkGrain, wTex);
    float lineK = (kind < 0.5 || kind > 3.5) && !bkFoot ? 1.0 : 0.0;
    float hasB = 0.0, wB0 = 0.0, hasBand = 0.0;
    if (bandT > 0.002 && abs(other - kind) > 0.5) {
        BkRoadPat pb = bkRoadPattern(other, ruv, tA, patch, grit, wear, edge, bkGrain, wTex);
        float rag = (grit - 0.5) * 0.9 + (tA.g - 0.5) * 0.6 + (patch - 0.5) * 1.2;
        float wB = smoothstep(0.12, 0.88, saturate(bandT + rag * 2.4 * bandT * (1.0 - bandT)));
        wB0 = wB;
        hasBand = 1.0;
        pat.tone = mix(pat.tone, pb.tone, wB);
        pat.tint = mix(pat.tint, pb.tint, wB);
        pat.bump = mix(pat.bump, pb.bump, wB);
        pat.gloss = mix(pat.gloss, pb.gloss, wB);
        pat.patchK = mix(pat.patchK, pb.patchK, wB);
        lineK = mix(lineK, (other < 0.5 || other > 3.5) ? 1.0 : 0.0, wB);
        hasB = other > 1.5 ? 1.0 : 0.0;
    }
    \(photos == nil ? "" : RoadPictures.country)
    // Old tarmac's repairs (Spectacular and Ultra, wMisc.z): now and then a darker patch in one lane, sealed round its
    // edge, close enough to see.
    float mend = near > 0.8 && wMisc.z > 0.5 ? smoothstep(0.8, 0.95, near) * (1.0 - wB0) : 0.0;
    if (mend > 0.0 && kind < 0.5 && abs(ruv.x) < 1.0) {
        float cellY = ruv.y / 20.0, cid = floor(cellY);
        float h0 = bkHash(float2(cid - 12.0 * floor(cid / 12.0), 5.0));
        \(photos == nil ? "float often = 0.58, some = 1.0;" : """
        // (More of them in a street and on a road the sun has bleached: each fades in where its country does.)
        float often = 0.58 - 0.3 * max(bkStreet, bkDust * 0.8), some = smoothstep(often, often + 0.05, h0);
        """)
        if (h0 > often) {
            float h1 = fract(h0 * 57.31), h2 = fract(h0 * 91.77);
            float2 half2 = float2(0.7 + 0.7 * h1, 1.2 + 4.5 * h2);
            float2 mid = float2((h1 > 0.5 ? 1.0 : -1.0) * (half2.x + 0.25 + 1.5 * h2), 10.0);   // clear of the centre line
            // Cut by hand, not ruled: its corners rounded, its edge wandering a few centimetres and broken by the stone.
            float2 at2 = float2(ruv.x * \(RouteMap.halfWidth), (cellY - cid) * 20.0) - mid;
            // (Its ends wander further: they're seen all but edge on.)
            at2 += float2(0.06 * sin(at2.y * 2.3 + h0 * 40.0), 0.28 * sin(at2.x * 3.1 + h0 * 40.0) + 0.12 * sin(at2.x * 8.3));
            float2 in2 = half2 - abs(at2);
            float2 cut = max(0.35 - in2, 0.0);
            float inside = min(min(in2.x, in2.y), 0.35 - length(cut)) + (tA.g - 0.5) * 0.24 + (grit - 0.5) * 0.10;
            float soft = 0.02 + fwidth(ruv.x) * \(RouteMap.halfWidth);
            float fill = smoothstep(-soft, soft, inside);
            // Newer stone: darker, and more alike than the road round it.
            pat.tone = mix(pat.tone, mix(pat.tone, 1.0, 0.3) * (0.70 - 0.12 * h1), mend * fill * some);
        }
    }
    \(photos.map { RoadPictures.body($0) + RoadPictures.worn + RoadPictures.edge } ?? "")
    float tone = pat.tone;
    float3 tint = pat.tint;
    float2 bump = pat.bump;
    float gloss = pat.gloss;
    float patchK = pat.patchK;
    // The road's own way up (its rows': level across it, tipped back with its slope, `RouteDressing.roadUp`), the
    // stone's grain on it. Taken as straight up, a climb would face away from a lamp just in front of it, and your own
    // lamp light only the few metres of road under your wheel and the verges beside it.
    float3 bkUp = _surface.normal;
    bkUp = dot(bkUp, bkUp) > 0.25 ? normalize((iv * float4(bkUp, 0.0)).xyz) : float3(0.0, 1.0, 0.0);
    if (bkUp.y < 0.3) { bkUp = float3(0.0, 1.0, 0.0); }
    float3 N = normalize(bkUp + float3((grit - 0.5) * 0.1 * bkGrain, 0.0, (tA.g - 0.5) * 0.1 * bkGrain));
    \(photos == nil ? "" : "bump += bkPicN;")
    if (\(photos == nil ? "kind > 1.5 || hasB > 0.5" : "rk.y < 0.5")) {
        // The pattern's own relief, turned from the road's frame (across, along) into the world's.
        float2 ga = dfdx(P.xz), gb = dfdy(P.xz);
        float gx = dfdx(ruv.x), gy = dfdy(ruv.x);
        float2 ad = float2(gb.y * gx - ga.y * gy, ga.x * gy - gb.x * gx) * (ga.x * gb.y - ga.y * gb.x < 0.0 ? -1.0 : 1.0);
        ad = normalize(ad + float2(1e-12, 0.0));
        // (`ad` is the road's right; its forward, the way ruv.y grows, is a quarter turn to the left of it.)
        float2 wb = ad * bump.x + float2(ad.y, -ad.x) * bump.y;
        N = normalize(N + float3(wb.x, 0.0, wb.y));
    }
    // The embankment skirts (beyond the road's edge, |u| > 1) are walls, not tarmac: their own facet normal, no shine.
    float skirt = step(1.0, abs(ruv.x));
    {
        float3 fv = normalize(cross(dfdx(Pv), dfdy(Pv)));
        if (dot(fv, Pv) > 0.0) { fv = -fv; }
        // (A bank's turf, on the plain ground, is lit as the field it runs down into, or its foot is a hard edge.)
        N = normalize(mix(N, normalize((iv * float4(fv, 0.0)).xyz), skirt\(photos == nil ? " * (1.0 - smoothstep(\(RouteDressing.skirtFoot), \(RouteDressing.skirtFoot + 0.1), abs(ruv.x)))" : "")));
        // (And rounded: a bank is a few big faces.)
        N = normalize(mix(N, float3(0.0, 1.0, 0.0), 0.5 * smoothstep(1.1, 1.3, abs(ruv.x))));
    }
    float cl = bkCloudShadow(wTex, P.xz, wEnv.x, \(clock));
    float sunK = cl; float aoK = 1.0;
    float3 albedo = _surface.diffuse.rgb * (1.0 - 0.45 * wMisc.x);
    albedo *= tint * (tone + (patch - 0.5) * patchK * (1.0 - skirt));
    \(photos == nil ? "" : "albedo *= bkPic;\n" + RoadPictures.paleSetts + "\nalbedo = mix(albedo, bkOver.rgb * (1.0 - 0.45 * wMisc.x), bkOver.a);\nalbedo = mix(albedo, bkEdge.rgb * (1.0 - 0.45 * wMisc.x), bkEdge.a);")
    // A map's own road texture (wRoadK: x one over the metres a copy covers, y on, z pixel art), laid across the road and
    // along it, in place of the surface's own pattern, times the road's colour; it carries on over the road's edge, down its
    // walls, or they'd be a plain strip beside it.
    float mapped = rk.y;
    if (mapped > 0.5) {
        float2 rtuv = float2((ruv.x + 1.0) * \(RouteMap.halfWidth), ruv.y) * rk.x;
        float3 rt;
        if (zslot < 0.5) { rt = bkRoadPic(wRoadTex, rk, rtuv, wMisc.z > 0.5); }
        else if (zslot < 1.5) { rt = bkRoadPic(wRoadTex1, rk, rtuv, wMisc.z > 0.5); }
        else if (zslot < 2.5) { rt = bkRoadPic(wRoadTex2, rk, rtuv, wMisc.z > 0.5); }
        else { rt = bkRoadPic(wRoadTex3, rk, rtuv, wMisc.z > 0.5); }
        albedo = _surface.diffuse.rgb * (1.0 - 0.45 * wMisc.x) * rt * (1.0 + wear * 0.06 - edge * 0.12);
    }
    // The road's edge line (theme.json's road.edge): 22 cm, painted just inside the edge.
    if (rEdge.w > 0.5 && skirt < 0.5) {
        float inside = (1.0 - abs(ruv.x)) * \(RouteMap.halfWidth);
        float fe = max(fwidth(inside), 0.002);
        float band = smoothstep(0.6 - fe, 0.6 + fe, inside) * (1.0 - smoothstep(0.82 - fe, 0.82 + fe, inside));
        albedo = mix(albedo, rEdge.rgb, band);
    }
    // The centre line, painted into the road rather than laid on it as a strip (a strip has to stand a few centimetres
    // proud, and hides the bottom of a wheel riding along it): 5 m dashes every 12 m, 20 cm wide, on tarmac and
    // concrete, softened over the pixel's footprint so far off it fades evenly instead of shimmering.
    lineK *= 1.0 - noLine;
    if (lineK > 0.001 && skirt < 0.5 && mapped < 0.5) {
        float across = abs(ruv.x) * \(RouteMap.halfWidth);
        float fa = max(fwidth(across), 0.002);
        float line = saturate((0.1 + fa - across) / (2.0 * fa)) * saturate(0.1 / (2.0 * fa) + 0.5);
        float a = fract(ruv.y / 12.0) * 12.0;
        float fl = max(fwidth(ruv.y), 0.002);
        float dash = smoothstep(-fl, fl, a) * (1.0 - smoothstep(5.0 - fl, 5.0 + fl, a));
        dash = mix(dash, 5.0 / 12.0, smoothstep(1.5, 4.0, fl));
        float chalk = 1.0 + (patch - 0.5) * 0.14 + (grit - 0.5) * 0.18 * near;
        \(photos == nil ? "" : """
        // Worn: thin where the traffic crosses it, gone first from between the stones.
        float bkStone = bkMean(bkPic);
        lineK *= 1.0 - 0.6 * smoothstep(0.56, 0.72, tA.g * 0.6 + patch * 0.4 + (1.0 - bkStone) * 0.35) - 0.6 * bkAge.r;
        chalk = 1.0 + (patch - 0.5) * 0.12 + clamp(bkStone - 1.0, -0.6, 0.4) * 0.20;
        """)
        albedo = mix(albedo, \(tint(.roadPaint)) * chalk, line * dash * lineK);
    }
    float bkSky = 1.0;
    float3 bkSkyCol = wAmbSky.rgb;
    \(lighting)
    float3 col = albedo * light;
    {
        float3 H = normalize(wSun.xyz - V);
        float wetGloss = pow(max(dot(N, H), 0.0), 48.0) * sunK * smoothstep(0.0, 0.3, dot(N, wSun.xyz));
        float polish = (kind < 0.5 && mapped < 0.5) ? wear * (0.65 + 0.35 * patch) : 0.0;
        col += wSunCol.rgb * wetGloss * (0.015 + 0.055 * polish) * (1.0 - skirt);
    }
    \(photos == nil ? "" : RoadPictures.lowSun)
    float3 bkRay = float3(0.0);
    float bkShine = (1.0 - wMisc.x) * wSmear.x * gloss * (0.7 + 0.6 * patch) + wMisc.w * wSmear.y;
    if (wMisc.x > 0.0 && skirt < 0.5) {
        // Spectacular and Ultra (wMisc.z): standing water where the surface dips, darker and a truer mirror than the wet
        // tarmac round it, and the rain's rings on all of it close to.
        float pud = 0.0;
        float3 Nw = N;
        if (wMisc.z > 0.5) {
            float lie = patch * 0.7 + wTex.sample(bkS, P.xz * 0.083 + 0.37).b * 0.3;
            pud = smoothstep(0.50, 0.60, lie) * wMisc.x * smoothstep(0.75, 0.95, gloss) * (1.0 - smoothstep(120.0, 220.0, dist));
            Nw.xz *= 1.0 - pud;   // level, where the water lies
            Nw = normalize(Nw);
            if (dist < 38.0) {
                float2 rr = bkRainRings(P.xz, \(clock)) * (0.10 + 0.22 * pud) * wMisc.x * (1.0 - smoothstep(22.0, 38.0, dist));
                Nw.xz += rr;
                Nw = normalize(Nw);
            }
            col *= 1.0 - 0.3 * pud;
        }
        float3 R = reflect(V, Nw);
        float fres = 0.04 + 0.96 * pow(1.0 - max(-dot(V, Nw), 0.0), 5.0);
        float3 sky = mix(wHorizon.rgb, wZenith.rgb, pow(saturate(R.y), 0.5));
        sky += wGlow.rgb * pow(max(dot(R, wSun.xyz), 0.0), 10.0) * 0.6;
        float3 spec = float3(0.0);
        if (bkHead.w > 0.0) {
            float4 bkHeadDir = \(dynRead(1));
            float3 ld = normalize(bkHead.xyz + bkHeadDir.xyz * 40.0 - P);
            spec += \(headColour) * bkHead.w * pow(max(dot(R, ld), 0.0), 80.0) * 0.04;
        }
        col = mix(col, sky, fres * wMisc.x * mix(\(photos == nil ? "0.45" : "0.62") * gloss, 0.92, pud)) + spec * (wMisc.x * mix(gloss, 1.3, pud));
        bkRay = R;
        bkShine += wMisc.x * mix(gloss, 1.3, pud) * \(Float(night.wet));
    }
    \(smears)
    // Neon Quarter. Glancing reflections in the asphalt, strongest by
    // the verge. Reuse the road's wear and grit. No extra reflection pass.
    if (wMisc.w > 0.001 && skirt < 0.5) {
        float graze = saturate(1.0 + dot(V, bkUp));
        float grazing = graze * graze;
        float3 skyRay = reflect(V, bkUp);
        float shine = saturate(dot(skyRay, wSun.xyz));
        shine *= shine; shine *= shine; shine *= shine; shine *= shine;
        float streak = 0.58 + 0.33 * wear + 0.22 * patch + (grit - 0.5) * 0.18 * near;
        float3 reflected = wGlow.rgb * (0.32 * shine) + wHorizon.rgb * 0.075;
        // The rails' light across the whole of it, strongest by them; the right's green held back, so they meet in violet.
        float2 over = smoothstep(float2(-0.9, -0.15), float2(0.9), float2(ruv.x));
        float3 rail = mix(\(tint(.railLeft)), \(tint(.railRight)), over.xyx);
        // (Broken up as the road is worn: on Spectacular and Ultra in thin streaks down it, each its own length, a hand wide, over
        // next to nothing; where they're finer than a pixel, what they come to.)
        \(photos == nil ? "float even = 0.8 + 1.2 * (patch - 0.5);" : """
        float lane = ruv.x * \(RouteMap.halfWidth / 0.21), l0 = floor(lane), lw = fwidth(lane);
        float lh = bkHash(float2(l0 + 40.0, 5.0)), ly = ruv.y * 0.0125 * (1.0 + floor(lh * 3.0));
        float lit = wTex.sample(bkS, float2(l0 * 0.137, ly + lh), gradient2d(float2(0.0, dfdx(ly)), float2(0.0, dfdy(ly)))).a;
        lit = smoothstep(0.50, 0.68, lit) * (0.35 + 0.65 * fract(lh * 17.0));
        float thin = 1.0 - smoothstep(0.10, 0.34, abs(lane - l0 - 0.3 - 0.4 * fract(lh * 53.0)));
        float even = 0.14 + mix(3.4 * lit * thin, 0.42, smoothstep(0.35, 0.9, lw));
        """)
        col += (grazing * reflected * streak + rail * (edge * 0.32 * streak\(photos == nil ? "" : " * (0.15 + 0.6 * even)") + (0.1 + 0.03 * ruv.x * ruv.x) * even) * (1.0 - openSide)) * wMisc.w;
    }
    col += albedo * wMisc.y * 0.5;
    \(applyFog)
    _output.color = float4(bkGrade(col, wGrade), 1.0);
    """
    }

    /// The streaks the lights ahead leave on the road (`NightSmear`), `bkShine` strong along the ray `bkRay` off it: how far to
    /// the side of each light the ray passes, and how far over or under it, each against how far off it is. Sharp in the wet,
    /// broad in the dry. No picture is read and nothing drawn again: a few sums for each light.
    static let smears = """
    if (wLampCol.w > 0.001 && bkShine > 0.001 && skirt < 0.5 && dist < \(lampFar)) {
        if (wMisc.x <= 0.0) { bkRay = reflect(V, bkUp); }
        float bkFlat = rsqrt(max(dot(bkRay.xz, bkRay.xz), 1e-4));
        float2 bkAim = bkRay.xz * bkFlat;
        float bkUpBy = bkRay.y * bkFlat;
        float bkSpread = mix(mix(0.07, 0.03, wMisc.w), 0.038, wMisc.x);
        // Dry, each lies in a short patch of its own rather than a lane from you to the horizon, broken where the road's
        // worn (most on a neon country's glass); the wet draws them out.
        float2 bkLong = mix(mix(float2(0.3, 0.09), float2(0.2, 0.045), wMisc.w), float2(0.3, 0.12), wMisc.x);
        float bkBreak = mix(mix(1.0, smoothstep(0.40, 0.60, patch), mix(0.35, 0.65, wMisc.w)), 1.0, wMisc.x);
        float3 bkSum = float3(0.0);
        for (uint i = 0; i < uint(wSmear.z); i++) {
            float4 bkS0 = wDyn.read(uint2(\(smearTexel) + 2 * i, 0));
            float4 bkS1 = wDyn.read(uint2(\(smearTexel) + 2 * i + 1, 0));
            float3 d = bkS0.xyz - P;
            if (bkS1.w < 0.0) {
                // A light-cycle's: a pool on the road round its back wheel, bright in the middle and soft at its edge,
                // whichever way you look at it.
                float in1 = dot(d, d), in2 = saturate(1.0 - in1 / (bkS1.w * bkS1.w));
                bkSum += bkS1.rgb * (bkS0.w * in2 * in2 * 0.36 / (0.2 + in1));
                continue;
            }
            float f = dot(bkAim, d.xz);
            float side = bkAim.x * d.z - bkAim.y * d.x;
            float over = bkUpBy * f - d.y;
            float r = bkS1.w + bkSpread * abs(f);
            float a = 1.0 + side * side / (r * r);
            float b = 1.0 + over * over / (bkLong.x + bkLong.y * f * f);
            bkSum += bkS1.rgb * (bkS0.w * bkBreak * saturate(f * 0.25) / (a * a * b * mix(b, 1.0, wMisc.x) * (1.0 + f * f * 0.001)));
        }
        bkSum *= bkShine * wLampCol.w;
        // Bright ones keep their colour rather than burn out.
        col += bkSum / (1.0 + 0.9 * max(bkSum.r, max(bkSum.g, bkSum.b)));
    }
    """

    /// Neon: unlit, brighter at night, cutting through fog more than the ground does.
    static let glowColour = "float3 col = _surface.diffuse.rgb * wGlowK.x;"
    private static let glowFog = "float fa = bkFog(C, V, max(dist - wGlow.w, 0.0), wFog) * 0.7;"
    static let glow = """
    #pragma arguments
    float4 wSun;
    float4x4 wGrade;
    float4 wHorizon;
    float4 wGlow;
    float4 wFog;
    float4 wGlowK;
    #pragma declaration
    \(fogDecl)
    #pragma body
    \(surfaceSetup)
    \(glowColour)
    // Brighter than white, a coloured light keeps its colour rather than washing out.
    float top = max(col.r, max(col.g, col.b));
    // (The weaker channels are held back, not the strongest: the halo round it, the bloom, comes of how bright that one is.)
    if (top > 1.0) { col = top * (1.0 + 0.4 * min(top - 1.0, 1.0)) * pow(max(col / top, 0.0), float3(1.0 + 0.3 * log2(min(top, 4.0)))); }
    \(glowFog)
    if (wHorizon.w > 0.0) { fa = max(fa, smoothstep(wHorizon.w * 0.55, wHorizon.w, dist)); }
    if (fa > 0.002) { col = mix(col, bkFogColor(V, wSun.xyz, bkAir(V, wHorizon.rgb, wFog.w, fa), wGlow.rgb), fa); }
    _output.color = float4(bkGrade(col, wGrade), 1.0);
    """

    /// The glow with the road's edge lines in it (`WorldMaterials.glow`): by day those are paint, a pigment lit by the sun
    /// and the sky as the road is and shaded by its clouds; by dusk they glow as everything else in it does (`lineByDay`).
    /// Which corners are a line's rides in their uv.x (`RoadPictures.lineMark`; a line that always glows, `glowMark`).
    static let glowLines = glow
        .replacingOccurrences(of: "#pragma declaration", with: "texture2d<float> wTex;\nfloat4 wSunCol;\nfloat4 wAmbSky;\nfloat4 wEnv;\n#pragma declaration\n\(noiseDecl)\n\(litDecl)")
        .replacingOccurrences(of: glowColour, with: glowColour + """

        float bkWorn = 1.0;
        // The road's edge lines stand back at night (`night.line`): the zone's colour, not the brightest thing in the street.
        float bkLine = _surface.diffuseTexcoord.x;
        bool bkPaint = bkLine > \(RoadPictures.lineMark - 100) && bkLine < \(RoadPictures.lineMark + 100);
        if (bkPaint || (bkLine > \(RoadPictures.glowMark - 100) && bkLine < \(RoadPictures.glowMark + 100))) {
            col *= mix(1.0, \(Float(night.line)), bkPaint ? 1.0 : 1.0 - \(lineByDay));
        }
        """)
        .replacingOccurrences(of: glowFog, with: """
        float byDay = bkPaint ? \(lineByDay) : 0.0;
        if (byDay > 0.0) {
            float3 pigment = _surface.diffuse.rgb;
            float grey = \(grey("pigment"));
            pigment = mix(float3(grey), pigment, 0.9) * (0.27 * bkWorn * (1.0 - 0.3 * wEnv.y));
            float sun = saturate(wSun.y) * bkCloudShadow(wTex, P.xz, wEnv.x, \(clock));
            col = mix(col, pigment * (wSunCol.rgb * sun + wAmbSky.rgb), byDay);
        }

        """ + glowFog)
    /// How much of a day it is for them, 1 to 0, from the glow's own night.
    private static let lineByDay = "(1.0 - smoothstep(0.35, 0.95, wGlowK.y))"
    /// By day the line is a painted one's width, and at night near you; far off at night it's wider, so the zones ahead still
    /// read. Each corner moves by its normal, which holds how far (`RouteDressing.surface`).
    static let lineShape = """
    #pragma arguments
    float4 wGlowK;
    #pragma body
    {
        float line = _geometry.texcoords[0].x;
        bool paint = line > \(RoadPictures.lineMark - 100) && line < \(RoadPictures.lineMark + 100);
        if (paint || (line > \(RoadPictures.glowMark - 100) && line < \(RoadPictures.glowMark + 100))) {
            float day = \(lineByDay);
            float near = 1.0 - smoothstep(25.0, 110.0, length((scn_node.modelViewTransform * _geometry.position).xyz));
            _geometry.position.xyz += _geometry.normal * (paint ? max(day, near) : near * (1.0 - day));
        }
    }
    """

    /// A map's glowing texture (its runes, screens, fires): the glow, cut out where the picture is transparent (a flame
    /// drawn as a sprite on crossed cards).
    static let glowTextured = glow.replacingOccurrences(of: glowColour, with: "if (_surface.diffuse.a < 0.5) { discard_fragment(); }\n" + glowColour)

    /// Additive light pools and halos: fade with fog, only at night.
    static let additive = """
    #pragma arguments
    float4 wFog;
    float4 wGlowK;
    #pragma declaration
    \(fogDecl)
    #pragma body
    \(surfaceSetup)
    float fa = bkFog(C, V, dist, wFog);
    _output.color = float4(_surface.diffuse.rgb * (1.0 - fa) * wGlowK.y, 1.0);   // (alpha 1: SceneKit adds a colour by its alpha, and at 0 none of it is drawn)
    """

    /// A wire (`RouteDressing.wire`): its ribbon turned to the camera, as wide as the wire, or a little over a pixel where
    /// the wire is thinner than that; then it's as much fainter as it's been widened, so a wire far off is a thin grey line
    /// rather than a row of dashes, and it's gone by 260 m.
    static let wireShape = """
    #pragma varyings
    float bkWire;
    #pragma body
    float3 eye = (scn_node.inverseModelViewTransform * float4(0.0, 0.0, 0.0, 1.0)).xyz - _geometry.position.xyz;
    float away = length(eye);
    float thin = 0.0175;
    float reach = max(thin, 1.2 * away * scn_frame.inverseResolution.y / scn_frame.projectionTransform[1][1]);
    out.bkWire = thin / reach * (1.0 - smoothstep(150.0, 260.0, away));
    float3 over = cross(_geometry.normal, eye);
    _geometry.position.xyz += over * (_geometry.texcoords[0].x * (away < 260.0 ? reach : 0.0) / max(length(over), 1e-4));
    """

    static let wire = """
    #pragma transparent
    #pragma arguments
    float4 wSun;
    float4x4 wGrade;
    float4 wSunCol;
    float4 wAmbSky;
    float4 wAmbGnd;
    float4 wHorizon;
    float4 wGlow;
    float4 wFog;
    #pragma varyings
    float bkWire;
    #pragma declaration
    \(fogDecl)
    #pragma body
    \(surfaceSetup)
    float3 col = _surface.diffuse.rgb * (wSunCol.rgb * 0.5 * max(wSun.y, 0.0) + mix(wAmbGnd.rgb, wAmbSky.rgb, 0.5));
    \(applyFog)
    float a = saturate(in.bkWire);
    _output.color = float4(bkGrade(col, wGrade) * a, a);
    """

    /// Fog only, for things SceneKit lights itself (the riders).
    static let fogOnly = fogShader(shaded: true)
    /// The same after some of a material's own (`RiderModel.bladeMaterial`): its arguments, and its part of the body.
    /// `shaded`: a rider's side turned from the sun is given back light where the sun's shadow is laid over it, as the
    /// world's faces are (`lighting`), or their kit would go black there (wTurn: `WorldMaterials.shade`, and how far
    /// the sun's shadows reach).
    static func fogShader(args: String = "", decl: String = "", body: String = "", shaded: Bool = false) -> String { """
    #pragma arguments
    float4 wSun;
    float4x4 wGrade;
    float4 wHorizon;
    float4 wGlow;
    float4 wFog;
    \(shaded ? "float4 wTurn;\n" : "")\(args)
    #pragma declaration
    \(fogDecl)
    \(decl)
    #pragma body
    \(body)
    \(surfaceSetup)
    \(shaded ? """
    if (wTurn.x * wTurn.y > 0.0) {
        float3 bkN = normalize((iv * float4(_surface.normal, 0.0)).xyz);
        // (Less than the world's faces get, as a rider's own shadow isn't laid over them (`RiderModel.ownShade`), and coming in
        // slowly from well inside the lit side, so a limb only ever darkens from its lit side to its shaded one.)
        float bkTurned = wTurn.x * \(Float(RiderFinish.look.fill)) * (1.0 - smoothstep(0.0, 0.9, dot(bkN, wSun.xyz))) * (1.0 - smoothstep(\(shadeFade), dist / wTurn.y));
        _output.color.rgb += max(_output.color.rgb - _surface.emission.rgb * _output.color.a, float3(0.0)) * bkTurned;
    }
    """ : "")
    float fa = bkFog(C, V, max(dist - wGlow.w, 0.0), wFog);
    if (wHorizon.w > 0.0) { fa = max(fa, smoothstep(wHorizon.w * 0.55, wHorizon.w, dist)); }
    // (By its alpha: SceneKit's colour is already times it, where a thing lets some of what's behind it through.)
    if (fa > 0.002) { _output.color.rgb = mix(_output.color.rgb, bkFogColor(V, wSun.xyz, bkAir(V, wHorizon.rgb, wFog.w, fa), wGlow.rgb) * _output.color.a, fa); }
    _output.color.rgb = bkGrade(_output.color.rgb, wGrade);
    """ }

    /// Trees in the wind, crowds bouncing as you pass, flags flapping; the crowd's people (kind -1, `CrowdRig`) posed and
    /// moving. Hands the fragment where each point stands at rest (`bkRest`, for a world projection's picture to stay on
    /// a moving person), a person's face picture's coordinates (`bkFace`, -1 elsewhere) and the corner's own normal, seen
    /// from the eye (`bkRound`).
    static let animatePoints = animate.replacingOccurrences(of: CrowdRig.pointsMark, with: CrowdRig.points)
    static let animate = """
    #pragma arguments
    texture2d<float> wDyn;
    float4x4 wHiders;
    #pragma varyings
    float3 bkRest;
    float2 bkFace;
    float3 bkRound;
    #pragma declaration
    \(CrowdRig.shaderDecl)
    #pragma body
    float4 wWind = \(dynRead(windTexel));
    float4 wField = \(dynRead(windTexel + 1));
    float2 fl = _geometry.texcoords[0];
    float kind = floor(fl.y + 0.001);
    float wgt = fl.y - kind;
    float ph = fl.x * 6.2831;
    float t = \(clock);
    // The road's grass and flowers go down into the ground one by one before they're finer than a pixel (`coverMark`).
    if (kind > -0.5 && fl.x >= (kind > 5.5 ? \(coverMark * 8) : \(coverMark))) {
        float4 wCover = \(dynRead(coverTexel));
        float own = fract(floor(fl.x * 8.0) * 0.618034);
        float gone = saturate((distance(_geometry.position.xz, wCover.xy) - wCover.z) / max(wCover.w - wCover.z, 1.0) * 1.5 - own * 0.5);
        _geometry.position.y -= 1.6 * gone * gone;
    }
    float3 wp = _geometry.position.xyz;
    out.bkRest = wp;
    out.bkFace = float2(-1.0);
    // Gusts (wWind.y, Spectacular and Ultra): the wind comes across the country in waves a couple of hundred metres
    // long, so a wood bends tree after tree as each one passes, and stills between them.
    float gust = 1.0;
    if (wWind.y > 0.5) {
        float front = sin(wp.x * 0.021 + wp.z * 0.013 - t * 0.55) * 0.6 + sin(wp.x * 0.007 - wp.z * 0.011 - t * 0.23) * 0.4;
        gust = 0.55 + 1.1 * smoothstep(-0.2, 0.9, front);
    }
    if (kind < -0.5) {
        // One of the crowd's people (CrowdRig).
        \(CrowdRig.shaderBody)
    } else if (kind > 0.5 && kind < 1.5) {
        float sw = (sin(t * 1.3 + ph + wp.x * 0.03) * 0.6 + sin(t * 2.2 + ph * 1.7) * 0.25 + (gust - 1.0) * 0.5) * gust;
        _geometry.position.x += sw * wgt * wWind.x;
        _geometry.position.z += sw * wgt * wWind.x * 0.6;
    } else if (kind > 1.5 && kind < 3.5) {
        float3 cam = scn_frame.inverseViewTransform[3].xyz;
        float near = 1.0 - smoothstep(10.0, 85.0, distance(wp.xz, cam.xz));
        float speed = 6.0 + fl.x * 4.5;
        // One spectator in a hundred jumps (RouteDressing.crowdCheers has the arms' mix); the rest stay on their feet,
        // bobbing a little.
        float jumps = step(fract(fl.x * 37.0), 0.01);
        float j = max(sin(t * speed + ph), 0.0);
        _geometry.position.y += j * mix(0.02, 0.03 + 0.36 * near, jumps);
        if (kind > 2.5) {
            float pump = sin(t * speed * 0.5 + ph);
            _geometry.position.x += pump * wgt * (0.03 + 0.09 * near);
            _geometry.position.z += cos(t * speed * 0.5 + ph) * wgt * (0.02 + 0.06 * near);
            _geometry.position.y += (pump * 0.5 + 0.5) * wgt * (0.02 + 0.05 * near);
        }
    } else if (kind > 3.5 && kind < 4.5) {
        float wave = sin(t * 7.0 + ph + wgt * 5.0);
        _geometry.position.y += wave * wgt * 0.14;
        _geometry.position.x += cos(t * 5.0 + ph + wgt * 4.0) * wgt * 0.12;
    } else if (kind > 5.5) {
        // A leaf card: its weight is packed over its texture coordinate (PropKit.leafCards), its tree's phase over u.
        float lw = floor((fl.y - (fl.y < 8.0 ? 6.0 : 8.0)) * 16.0) / 15.0;
        float lp = floor(fl.x) * 0.7854;
        float sw = (sin(t * 1.3 + lp + wp.x * 0.03) * 0.6 + sin(t * 2.2 + lp * 1.7) * 0.25 + (gust - 1.0) * 0.5) * gust;
        // A little flutter of its own on top of the tree's sway, livelier in a gust.
        float fl2 = sin(t * 3.1 + wp.x * 1.7 + wp.z * 1.3) * 0.04 * gust;
        // Grass stands on its picture's bottom edge: its foot keeps still.
        if (fl.y >= 8.0) {
            float up = 1.0 - fract(fract((fl.y - 8.0) * 16.0) / 0.98 * 2.0);
            lw *= up; fl2 *= up;
        }
        _geometry.position.x += (sw * lw + fl2) * wWind.x;
        _geometry.position.z += (sw * lw * 0.6 - fl2) * wWind.x;
    } else if (kind > 4.5) {
        // A flag in a spectator's hand: it jumps with its holder (as kind 2) and flutters (as kind 4). One of the crowd's
        // people (CrowdRig) holds theirs still: its phase is 2 or more.
        float3 cam = scn_frame.inverseViewTransform[3].xyz;
        float near = 1.0 - smoothstep(10.0, 85.0, distance(wp.xz, cam.xz));
        float speed = 6.0 + fl.x * 4.5;
        float jumps = step(fract(fl.x * 37.0), 0.01);
        float j = max(sin(t * speed + ph), 0.0) * step(fl.x, 1.5);
        _geometry.position.y += j * mix(0.02, 0.03 + 0.36 * near, jumps);
        float wave = sin(t * 7.0 + ph + wgt * 5.0);
        _geometry.position.y += wave * wgt * 0.14;
        _geometry.position.x += cos(t * 5.0 + ph + wgt * 4.0) * wgt * 0.12;
    }
    out.bkRound = (scn_node.modelViewTransform * float4(_geometry.normal, 0.0)).xyz;
    """

    /// Turns each quad of a halo mesh to face the camera (centre in position, corner in uv, size in alpha).
    static let billboard = """
    #pragma body
    float2 cnr = _geometry.texcoords[0] * 2.0 - 1.0;
    float size = _geometry.color.a * 10.0;
    float4x4 iv = scn_frame.inverseViewTransform;
    _geometry.position.xyz += iv[0].xyz * (cnr.x * size) + iv[1].xyz * (cnr.y * size);
    """

    /// Only foliage has a leaf atlas. All lit ground and props need wEnv.
    static let nonFoliageArgs = litArgs.replacingOccurrences(of: "texture2d<float> wLeaf;\n", with: "")
    static let waterArgs = nonFoliageArgs.replacingOccurrences(of: "float4 wEnv;\n", with: "")

    static let water = """
    #pragma arguments
    \(waterArgs)
    float4 wWater;
    float4 wDisc;
    texture2d<float> wSea;
    float4 wSeaMap;
    float4 wFlow;
    texture2d<float> wZoneMap;
    float4 wBow;
    float4x4 wZoneWater;
    float4 wLake;
    #pragma declaration
    \(fogDecl)
    \(zoneDecl)
    constexpr sampler bkSeaS(address::clamp_to_edge, filter::linear, mip_filter::linear);
    constexpr sampler bkSeaN(address::repeat, filter::linear, mip_filter::linear);
    \(rainRings)
    #pragma body
    \(surfaceSetup)
    // A map's theme zones by place: each lake in the water (colour and glow, and pace) of the zones round it.
    // wZoneWater's columns 0 and 1: each zone's water (colour, glow); column 2 the map's place (as wZoneK).
    float4 wat = wWater;
    if (wZoneWater[2].x > 0.5) {
        float4 zw = bkZones(wZoneMap, wZoneWater[2], P.xz);
        wat = wWater * saturate(1.0 - zw.r - zw.g) + wZoneWater[0] * zw.r + wZoneWater[1] * zw.g;
    }
    float t = \(clock) * wFlow.x;
    float2 q = P.xz;
    float fade = 1.0 / (1.0 + dist * 0.006);
    // The swell, then the chop on it from the noise's mipmaps, so far off it averages away rather than crawling. A lake
    // has half the sea's.
    float calm = _surface.diffuseTexcoord.y > 1.5 && wat.w <= 0.0 ? 0.5 : 1.0;
    float2 g = float2(cos(q.x * 0.045 + q.y * 0.02 + t * 0.9), sin(q.y * 0.05 - q.x * 0.015 + t * 0.8)) * 0.07;
    g += float2(cos(q.x * 0.13 - q.y * 0.09 + t * 1.6), sin(q.y * 0.11 + q.x * 0.07 + t * 1.4)) * 0.045;
    g *= 1.3 * fade;
    g += (wTex.sample(bkSeaN, q * 0.047 + float2(t * 0.013, t * 0.009)).ba - 0.5) * 0.30;
    g += (wTex.sample(bkSeaN, q.yx * 0.0137 + float2(-t * 0.004, t * 0.006)).ba - 0.5) * 0.34;
    g *= calm;
    // The rain's rings on it, close to (wMisc.x: how wet, on Spectacular and Ultra).
    if (wMisc.x > 0.0 && dist < 60.0) {
        g += bkRainRings(q * 0.6, t) * 0.16 * wMisc.x * 1.6 * (1.0 - smoothstep(35.0, 60.0, dist));
    }
    float3 N = normalize(float3(g.x, 1.0, g.y));
    float3 R = reflect(V, N);
    R.y = abs(R.y);
    // How much of a sun it shows: none on Mars (wFlow.y), whose sea is a plain of dust, unless it glows (lava).
    float sunny = wat.w > 0.0 ? 1.0 : 1.0 - wFlow.y;
    // How far the light is the moon's (wFlow.z), once it's up: at the horizon, where it and the sun hand over, not at all.
    float moon = wat.w > 0.0 ? 0.0 : wFlow.z * smoothstep(0.02, 0.2, wSun.y);
    // Seen low across it, a choppy sea shows its waves' near faces, which mirror the sky some way up rather than the pale
    // horizon: so open water is a deeper blue than the sky above it.
    float rise = pow(saturate(R.y * 0.76 + 0.24), 0.45);
    float3 sky = max(mix(wHorizon.rgb, wZenith.rgb, rise) + wBow.rgb * (2.0 * rise * (1.0 - rise)), float3(0.0));
    float fres = 0.02 + 0.98 * pow(1.0 - max(dot(-V, N), 0.0), 5.0);
    float3 amb = mix(wAmbGnd.rgb, wAmbSky.rgb, 0.85) + wSunCol.rgb * max(wSun.y, 0.0) * 0.8;
    // The island's sea chart (SeaChart): how deep the water is here, and whether reef lies under it. Pale over the
    // sandbars, turquoise over the shelf, the sky's own deep colour offshore, and surf where it meets the land.
    float3 body = wat.rgb;
    float surf = 0.0;
    float shallow = 0.0;
    if (wSeaMap.z > 0.0) {
        float4 sc = wSea.sample(bkSeaS, (q - wSeaMap.xy) * wSeaMap.zw);
        float dm = sc.r * sc.r * 48.0;
        float lum = dot(wat.rgb, float3(0.3, 0.5, 0.2)) * 7.0;
        float3 turq = \(tint(.seaShelf)) * lum;
        float3 sand = \(tint(.seaSand)) * lum;
        float3 sh = mix(sand, turq, smoothstep(0.3, 4.0, dm));
        sh = mix(sh, \(tint(.seaReef)) * lum, sc.g * 0.75 * (1.0 - smoothstep(5.0, 20.0, dm)));
        shallow = 1.0 - smoothstep(3.0, 17.0, dm);
        body = mix(wat.rgb, sh, shallow);
        if (dm < 3.0 && sc.r > 0.004) {
            float nz = wTex.sample(bkSeaN, q * 0.013).a;
            float roll = sin(dm * 3.4 + t * 1.15 + nz * 9.0);
            surf = (1.0 - smoothstep(0.10, 0.75, dm)) * (0.75 + 0.4 * nz)
                 + smoothstep(0.5, 0.95, roll) * (1.0 - smoothstep(0.6, 2.6, dm)) * (0.35 + 0.8 * nz);
            surf = saturate(surf) * (1.0 - smoothstep(350.0, 1100.0, dist) * 0.5);
        }
    }
    // A lake (LakeShore's strip along its edge, 2, and the sheet inside it, 3) has a colour of its own where the look
    // gives one (wLake; Base/theme.json's shading.lake), and none of the sea's shallows and surf.
    if (wLake.w > 0.5 && _surface.diffuseTexcoord.y > 1.5 && wat.w <= 0.0) {
        body = wLake.rgb;
        shallow = 0.0;
        surf = 0.0;
    }
    // A wave's face turned to you shows more of the water's own colour, its back less.
    float2 across = V.xz * rsqrt(max(dot(V.xz, V.xz), 1e-6));
    float3 deep = body * amb * clamp(1.0 - 1.8 * dot(N.xz, across), 0.5, 1.6);
    float3 col = mix(deep, sky, fres * (0.78 - 0.2 * shallow));
    // (Under what glows by day: a surf line is white paint, not a lamp.)
    col = mix(col, amb * 0.88, surf);
    // A lake's edge (LakeShore: the strip along it carries how far in from the edge in its texture coordinate): foam
    // that laps in and out, broken up along the shore. Not on water that glows (lava).
    float2 shore = _surface.diffuseTexcoord;
    if (shore.y > 1.5 && shore.y < 2.5 && wat.w <= 0.0) {
        float nz = wTex.sample(bkSeaN, q * 0.09).a;
        float lap = sin(t * 0.8 + nz * 7.0 + (q.x - q.y) * 0.11) * 0.5 + 0.5;
        float reachIn = 0.22 + 0.5 * lap;
        float foam = (1.0 - smoothstep(reachIn * 0.55, reachIn, saturate(shore.x))) * (0.5 + 0.5 * smoothstep(0.3, 0.7, nz));
        col = mix(col, amb * 0.9, foam * 0.8 * (1.0 - smoothstep(250.0, 500.0, dist)));
    }
    // The light's path on the water, the sun's or the moon's: how many of the wavelets too small to draw lean the way
    // that throws it at you, on top of the waves that are drawn. More of them are too small further off, so near it breaks
    // into flecks and far off it's a smooth band: nothing flickers. Soft at the moon's.
    float3 bkH = normalize(wSun.xyz - V);
    float spread = 0.012 + 0.040 * (1.0 - 1.0 / (1.0 + dist * 0.010));
    float2 lean = bkH.xz / max(bkH.y, 0.05) - g;
    float path = exp(-dot(lean, lean) / spread) / (3.1416 * spread);
    float bkVh = 1.0 - saturate(-dot(V, bkH));
    float bkVh2 = bkVh * bkVh;
    path *= (0.02 + 0.98 * bkVh2 * bkVh2 * bkVh) / (4.0 * max(-V.y, 0.05));
    float hot = 1.0 - exp(-path * 0.6);
    hot *= smoothstep(-0.03, 0.03, wSun.y) * sunny * mix(1.0, 0.5, moon) * saturate(wDisc.g * 0.5) * (1.0 - 0.6 * surf);
    col = col * (1.0 - hot * 0.6) + mix(wSunCol.rgb, wDisc.rgb * (1.25 / max(max(wDisc.r, max(wDisc.g, wDisc.b)), 0.001)), hot * hot * hot) * hot;
    float3 L = float3(0.0);
    if (wLampCol.w > 0.001) {
    """ + (0..<lampCount).map { i in
        """
        {
            float4 bkL = \(dynRead(2 + i));
            float3 ld = bkL.xyz - P;
            float l = length(ld);
            float s = max(dot(R, ld / max(l, 0.01)), 0.0);
            L += wLampCol.rgb * (bkL.w * pow(s, 70.0) * 3.0 / (1.0 + l * 0.03));
        }

        """
    }.joined() + """
    }
    col += L * wLampCol.w;
    col += float3(0.6, 0.65, 0.85) * wMisc.y * 0.2;
    // Water that gives light of its own (a map's theme.json water.glow: lava): its colour, hot cracks between darker
    // crust that drift slowly, over everything else.
    if (wat.w > 0.0) {
        float h1 = wTex.sample(bkSeaN, q * 0.017 + float2(t * 0.005, t * 0.003)).a;
        float h2 = wTex.sample(bkSeaN, q * 0.053 - float2(t * 0.008, -t * 0.006)).a;
        float heat = smoothstep(0.3, 0.72, h1 * 0.6 + h2 * 0.4);
        col = mix(col, mix(wat.rgb * 0.22, wat.rgb * wat.w * 1.3, heat), 0.92 * saturate(wat.w * 8.0));
    }
    \(applyFog)
    if (moon > 0.0) {
        // Far off it's the sky's own colour at the horizon (as `sky` draws it, looking this way). The mist takes the
        // light's colour all the way down from it, which is right for a low sun; under a high moon it ends in a line.
        float sl = max(dot(V, wSun.xyz), 0.0);
        float3 edge = wHorizon.rgb * (1.0 + 0.16 * exp(-14.0 * (sqrt(V.y * V.y + 0.0009) - 0.03)))
                    + wGlow.rgb * (pow(sl, 4.0) * 0.35 + pow(sl, 24.0) * 0.6) * (0.35 + 0.65 * (1.0 - smoothstep(0.15, 0.7, wSun.y)));
        float off = smoothstep(-0.16, -0.025, V.y) * smoothstep(600.0, 3000.0, dist);
        // (Where the mist closes sooner, at the end of a lower level's land, it's the sky's by then.)
        if (wHorizon.w > 0.0) { off = max(off, smoothstep(wHorizon.w * 0.35, wHorizon.w * 0.85, dist)); }
        col = mix(col, edge, moon * off);
    }
    _output.color = float4(bkGrade(col, wGrade), 1.0);
    """

    static let sky = """
    #pragma arguments
    float4 wSun;
    float4x4 wGrade;
    float4 wZenith;
    float4 wHorizon;
    float4 wBow;
    float4 wGround;
    float4 wGlow;
    float4 wDisc;
    float4 wFx;
    float4 wCloudLit;
    float4 wCloudDark;
    float4 wMisc;
    float4 wDisc2;
    float4 wDisc2Dir;
    float4 wFogCol;
    texture2d<float> wTex;
    texture2d<float> wCumulus;
    texture2d<float> wSkyTex0;
    texture2d<float> wSkyTex1;
    texture2d<float> wSkyTex2;
    texture2d<float> wSkyTex3;
    float4 wSkyPic;
    float4 wSkyPicH;
    float4 wSkyPicK;
    #pragma declaration
    \(fogDecl)
    \(noiseDecl)
    constexpr sampler bkSkyPix(s_address::repeat, t_address::clamp_to_edge, mag_filter::nearest, min_filter::linear, mip_filter::linear);
    constexpr sampler bkCumulus(s_address::mirrored_repeat, t_address::clamp_to_edge, filter::linear, mip_filter::linear);
    constexpr sampler bkSkyLin(s_address::repeat, t_address::clamp_to_edge, filter::linear, mip_filter::linear);
    /// A sky picture (a strip round the horizon, its top row `h` radians up) where `D` looks. Always at its full size:
    /// at north the strip's ends meet, and the jump there would pick its smallest size, a line of its average colour.
    inline float4 bkSkyPic(texture2d<float> t, float az, float el, float h, float pix) {
        float2 uv = float2(az, 1.0 - el / max(h, 0.01));
        float4 c = pix > 0.5 ? t.sample(bkSkyPix, uv, level(0.0)) : t.sample(bkSkyLin, uv, level(0.0));
        // (It's stored times its alpha.)
        return float4(c.rgb / max(c.a, 0.004), c.a);
    }
    #pragma body
    float3 D = normalize((scn_frame.inverseViewTransform * float4(normalize(_surface.position), 0.0)).xyz);
    float y = D.y;
    // It leaves the horizon's colour gently, and the glow along the horizon is round at the top: a curve that starts
    // steeply, or a peak that's sharp, is a line ruled across the sky from any high road.
    float rise = pow(saturate(y), 0.42) * smoothstep(0.0, 0.08, y);
    // (wBow: the colour in between, a curve through the three with no corner in it.)
    float3 col = max(mix(wHorizon.rgb, wZenith.rgb, rise) + wBow.rgb * (2.0 * rise * (1.0 - rise)), float3(0.0));
    // Under the horizon it stays the horizon's colour for a while, so past the far edge of the sea or the land there's
    // haze, not a dark band. (The grid country keeps its dark ground right up to the horizon.)
    col = mix(col, wGround.rgb, wMisc.w > 0.5 ? smoothstep(0.0, -0.1, y) : smoothstep(-0.12, -0.35, y));
    // A fog colour of its own (a map's theme.json): the sky fades into it just above the horizon, where the far ground
    // has faded into it too.
    if (wFogCol.w > 0.5) { col = mix(wFogCol.rgb, col, smoothstep(-0.01, 0.12, y)); }
    float sd = dot(D, wSun.xyz);
    float s = max(sd, 0.0);
    float lowSun = 1.0 - smoothstep(0.15, 0.7, wSun.y);
    col += wGlow.rgb * (pow(s, 4.0) * 0.35 + pow(s, 24.0) * 0.6) * (0.35 + 0.65 * lowSun);
    col += wHorizon.rgb * 0.16 * exp(-14.0 * (sqrt(y * y + 0.0009) - 0.03));
    if (wFx.x > 0.0 && y > 0.0) {
        float3 sp = D * 260.0;
        float3 ci = floor(sp);
        float h = bkHash(ci.xy + ci.z * 17.13);
        float3 fp = fract(sp) - 0.5;
        float st = step(0.982, h) * smoothstep(0.3, 0.0, length(fp));
        float tw = 0.65 + 0.35 * sin(\(clock) * (1.5 + h * 6.0) + h * 40.0);
        col += float3(0.85, 0.9, 1.0) * st * tw * (0.6 + 2.6 * fract(h * 37.0)) * wFx.x * smoothstep(0.0, 0.25, y);
    }
    if (wFx.z > 0.0 && y > 0.05) {
        float2 ap = D.xz / (y + 0.4);
        float tt = \(clock);
        float wave = sin(ap.x * 1.7 + tt * 0.06 + sin(ap.y * 1.1 + tt * 0.04) * 1.8);
        float band = exp(-pow(ap.y * 0.9 + wave * 0.4 - 0.3, 2.0) * 5.0);
        float rays = 0.55 + 0.45 * bkNoise(float2(ap.x * 12.0 + tt * 0.1, tt * 0.15));
        float up = smoothstep(0.05, 0.35, y) * (1.0 - smoothstep(0.75, 1.0, y));
        col += (\(tint(.aurora)) * band + \(tint(.auroraHeart)) * pow(band, 3.0) * 0.6) * rays * up * wFx.z * 0.8;
    }
    float ang = acos(clamp(sd, -1.0, 1.0));
    float R = wDisc.w;
    // A square sun (theme.json's `sun.square`): as far from its middle as its nearer side is, and no glow round it.
    if (wSkyPicK.y > 0.5 && sd > 0.5) {
        float3 sr = normalize(cross(wSun.xyz, float3(0.0, 1.0, 0.0)));
        float3 su = cross(sr, wSun.xyz);
        ang = max(abs(dot(D, sr)), abs(dot(D, su))) / sd;
    }
    // Keep the disc's full authored radius. A hot inner rim and a broad
    // coloured halo sit behind the stripes, leaving their cut-outs legible.
    if (R > 0.001 && wFx.w > 0.001 && wFx.w < 1.5) {
        float radius = ang / R;
        float aura = 1.0 - smoothstep(1.0, 3.3, radius);
        float rim = 1.0 - smoothstep(0.0, 0.17, abs(radius - 1.0));
        col += wGlow.rgb * (0.14 * aura + 0.30 * rim) * (saturate(wFx.w) * (1.0 + wMisc.x));
    }
    if (ang < R * 1.2) {
        float edge = 1.0 - smoothstep(R * 0.96, R, ang);
        float3 rt = normalize(cross(wSun.xyz, float3(0.0, 1.0, 0.0)));
        float3 up = cross(rt, wSun.xyz);
        float2 uv = float2(dot(D, rt), dot(D, up)) / sin(R);
        float3 dc = wDisc.rgb;
        float mask = 1.0;
        if (wFx.w > 1.5) {
            float m = wTex.sample(bkS, (uv * 2.4 + 4.0) * 0.125).a;
            dc = wDisc.rgb * (0.68 + 0.4 * m);
        } else if (wFx.w > 0.001) {
            // Striped synthwave sun, fading to a plain one as it climbs (style between 0 and 1).
            float sk = saturate(wFx.w);
            dc = mix(wDisc.rgb, mix(wDisc.rgb * \(tint(.discLow)), wDisc.rgb * \(tint(.discHigh)), saturate(uv.y * 0.55 + 0.5)), sk);
            float k = (0.5 - uv.y) / 1.5;
            if (k > 0.0) { mask = mix(1.0, step(0.12 + k * 0.55, fract(k * 7.0)), sk); }
        }
        col = mix(col, dc, edge * mask * smoothstep(-0.006, 0.0, y));
    }
    if (wDisc2.w > 0.0) {
        float a2 = acos(clamp(dot(D, wDisc2Dir.xyz), -1.0, 1.0));
        if (a2 < wDisc2.w) {
            float e2 = 1.0 - smoothstep(wDisc2.w * 0.9, wDisc2.w, a2);
            float3 rt2 = normalize(cross(wDisc2Dir.xyz, float3(0.0, 1.0, 0.0)));
            float3 up2 = cross(rt2, wDisc2Dir.xyz);
            float2 uv2 = float2(dot(D, rt2), dot(D, up2)) / sin(wDisc2.w);
            float m2 = wTex.sample(bkS, (uv2 * 3.0 + 9.0) * 0.125).a;
            col = mix(col, wDisc2.rgb * (0.6 + 0.5 * m2), e2 * smoothstep(-0.006, 0.0, y));
        }
    }
    if (wFx.y > 0.0 && wCloudLit.w > 0.5) {
        if (y > 0.0) {
            // Fair weather: Base's cumulus (SkyPicture), a band half way round the sky and the same mirrored the other
            // half, wider here and higher there, drifting: never two of a cloud in sight at once. Red is the light on it
            // from a high sun, green from the right, blue its cover.
            float az = atan2(D.x, -D.z);
            float t = \(clock);
            float2 cuv = float2(az * 0.3183099 + 0.03 * sin(az + 1.0) + t * 0.00027, 1.0 - asin(min(y, 1.0)) * 1.2732395 * (1.0 + 0.12 * sin(az + 2.2)));
            // High thin streaks over it all.
            float2 high = D.xz / (y + 0.25);
            float streak = wTex.sample(bkS, high * float2(0.03, 0.132) + float2(t * 0.0002, 0.0), level(0.0)).a;
            float veil = smoothstep(0.42, 0.85, streak) * smoothstep(0.12, 0.4, y) * (0.2 + 0.35 * lowSun);
            float s6 = s * s * s;
            s6 *= s6;
            col = mix(col, mix(col, wCloudLit.rgb, 0.75) + wGlow.rgb * (s6 * 0.5 * lowSun), veil);
            if (cuv.y > 0.0) {
                float3 c = wCumulus.sample(bkCumulus, cuv, level(0.0)).rgb;
                if (fract(cuv.x * 0.5) > 0.5) { c.g = 1.0 - c.g; }   // (mirrored: its right is its left)
                float solid = c.b;
                // (Finer billows at their edges than the picture holds.)
                if (wMisc.z > 0.5) { solid += (wTex.sample(bkS, cuv * float2(9.0, 2.25), level(0.0)).a - 0.5) * 0.8 * solid * (1.0 - solid); }
                float cover = smoothstep(0.22, 0.78, solid) * saturate(wFx.y * 2.4);
                if (cover > 0.0) {
                    float2 dh = D.xz / max(length(D.xz), 0.001), sh = wSun.xz / max(length(wSun.xz), 0.001);
                    // A low sun lights the clouds across the sky from it, and those beside it on the side it's on; those
                    // in front of it are dark, their edges alight.
                    float away = 0.5 - 0.5 * dot(dh, sh);
                    float side = mix(1.0 - c.g, c.g, 0.5 + 0.5 * (dh.x * sh.y - dh.y * sh.x));
                    float lit = mix(pow(saturate(c.r * 1.12 - 0.06), 1.7), saturate((side * 0.6 + c.r * 0.5) * mix(0.25, 1.15, away)), lowSun);
                    float thin = 1.0 - smoothstep(0.3, 0.98, c.b);
                    float3 cc = mix(wCloudDark.rgb, wCloudLit.rgb, lit) + wGlow.rgb * (s6 * (0.3 * lowSun * lit + thin * (0.3 + 1.5 * lowSun * s6 * (0.3 + 0.7 * c.r))));
                    // The air in front of a far one; and a big low sun shines through what crosses it.
                    cc = mix(cc, col, 0.5 * (1.0 - smoothstep(0.02, 0.22, y)));
                    cover *= 1.0 - 0.6 * lowSun * (1.0 - smoothstep(R, R * 1.7 + 0.001, ang));
                    col = mix(col, cc, cover);
                }
            }
        }
    } else if (wFx.y > 0.0 && y > -0.03) {
        float cover, lit, rim = 0.0;
        if (wSkyPicK.x > 0.5 || wMisc.w > 0.5) {
            // The retro grid and sky art keep their flat, banded clouds.
            float2 cuv = D.xz / (y + 0.14) * 0.42 + float2(\(clock) * 0.003, \(clock) * 0.001);
            float n = wTex.sample(bkS, cuv * 0.125, level(0.0)).a;
            cover = smoothstep(0.62 - wFx.y * 0.34, 0.78 - wFx.y * 0.27, n);
            float lightSide = wTex.sample(bkS, (cuv + wSun.xz * 0.06) * 0.125, level(0.0)).a;
            lit = floor(saturate(0.55 + (n - lightSide) * 5.0) * 4.0 + 0.5) / 4.0;
        } else {
            // Fair-weather clouds, with white tops and grey bases. The layer is laid flatter than a true one, or the
            // clouds low in the sky would be drawn out into streaks: they stand up, and are seen from the side there.
            float2 cuv = D.xz / (y + 0.30) * 0.6 + float2(\(clock) * 0.003, \(clock) * 0.001);
            // Where a cloud thins towards its light it's lit: towards the sun, and up, which is inwards here.
            float2 side = cuv + wSun.xz * 0.10 - normalize(D.xz + float2(1e-5, 0.0)) * 0.16;
            float n = wTex.sample(bkS, cuv * 0.125, level(0.0)).a;
            float toLight = wTex.sample(bkS, side * 0.125, level(0.0)).a;
            float body = n, puff = 0.5;
            if (wMisc.z > 0.5) {
                // Smaller billows on the two higher settings, the finest ridged into round lobes along the edges.
                n += (wTex.sample(bkS, cuv * 0.40 + 0.31, level(0.0)).a - 0.5) * 0.42;
                toLight += (wTex.sample(bkS, side * 0.40 + 0.31, level(0.0)).a - 0.5) * 0.42;
                puff = 1.0 - abs(wTex.sample(bkS, cuv * 1.3 + 0.45, level(0.0)).a - 0.5) * 3.2;
                body = n + (puff - 0.55) * 0.10;
            }
            cover = smoothstep(0.66 - wFx.y * 0.36, 0.75 - wFx.y * 0.33, body);
            float thin = 1.0 - cover, core = smoothstep(0.52, 0.78, body);
            lit = saturate(0.60 + (n - toLight) * 5.0);
            lit = saturate(lit - 0.34 * core + 0.20 * thin + (puff - 0.5) * 0.22);
            // Low down, the air in front of a cloud pales its base.
            lit = mix(max(lit, 0.8), lit, smoothstep(0.02, 0.24, y));
            // Against a low sun a cloud is dark but for its edges.
            lit *= 1.0 - 0.55 * lowSun * cover * s * s * s;
            rim = thin * (0.24 + 0.76 * lit) * (0.45 + lowSun);
        }
        float3 cc = mix(wCloudDark.rgb, wCloudLit.rgb, lit);
        cc += wGlow.rgb * pow(s, 6.0) * (0.9 * lowSun * (0.35 + 0.65 * lit) + rim);
        float fadeH = smoothstep(-0.03, 0.1, y);
        // Thin the cloud in front of the striped sun, especially on Neon.
        float disc = wFx.w < 1.5 ? saturate(wFx.w) * (1.0 - smoothstep(R, R * 1.65 + 0.001, ang)) : 0.0;
        col = mix(col, cc, cover * fadeH * (0.96 - disc * (0.46 + 0.32 * wMisc.x)));
    }
    // A map's sky pictures (theme.json's `sky.texture`): strips wrapped round the horizon, its left edge north and on
    // clockwise, over everything behind them (the sun, the moon, the stars and the clouds), fading into a fog colour of
    // the map's own just above the horizon as the ground does. Up to four, blended by how much of each the zones show.
    if (wSkyPic.x + wSkyPic.y + wSkyPic.z + wSkyPic.w > 0.001) {
        float az = atan2(D.x, -D.z) * 0.15915494;
        az = az < 0.0 ? az + 1.0 : az;
        float el = asin(clamp(y, -1.0, 1.0));
        float3 pc = float3(0.0);
        float pa = 0.0;
        if (wSkyPic.x > 0.001 && el < wSkyPicH.x) { float4 p = bkSkyPic(wSkyTex0, az, el, wSkyPicH.x, wSkyPicK.x); pc += p.rgb * p.a * wSkyPic.x; pa += p.a * wSkyPic.x; }
        if (wSkyPic.y > 0.001 && el < wSkyPicH.y) { float4 p = bkSkyPic(wSkyTex1, az, el, wSkyPicH.y, wSkyPicK.x); pc += p.rgb * p.a * wSkyPic.y; pa += p.a * wSkyPic.y; }
        if (wSkyPic.z > 0.001 && el < wSkyPicH.z) { float4 p = bkSkyPic(wSkyTex2, az, el, wSkyPicH.z, wSkyPicK.x); pc += p.rgb * p.a * wSkyPic.z; pa += p.a * wSkyPic.z; }
        if (wSkyPic.w > 0.001 && el < wSkyPicH.w) { float4 p = bkSkyPic(wSkyTex3, az, el, wSkyPicH.w, wSkyPicK.x); pc += p.rgb * p.a * wSkyPic.w; pa += p.a * wSkyPic.w; }
        if (pa > 0.001) {
            float3 pic = pc / pa;
            if (wFogCol.w > 0.5) { pic = mix(wFogCol.rgb, pic, smoothstep(-0.01, 0.12, y)); }
            col = mix(col, pic, saturate(pa));
        }
    }
    col += float3(0.55, 0.6, 0.85) * wMisc.y * saturate(y + 0.4);
    col = bkGrade(col, wGrade);
    // Spectacular and Ultra: half a step of the screen's 8 bits either way, still on the screen, so a slow gradient (dusk,
    // a night sky) runs smoothly rather than in bands.
    if (wMisc.z > 0.5) {
        float2 at = floor(_surface.position.xy / _surface.position.z * 2048.0);
        col = max(col + (bkHash(at) - 0.5) * (2.2 / 255.0) * sqrt(max(col, float3(0.0))), min(col, float3(0.0)));
    }
    _output.color = float4(col, 1.0);
    """
}

/// The shared world materials, with their uniforms kept in step with the atmosphere, your headlight
/// and the nearest street lamps. Built on the main thread; `update` runs on the render thread.
/// As the day moves on, the main thread hands over a new sky (`setSky`); the render thread puts it on the
/// shared materials (`takeSky`), and the main thread refreshes the signs and riders it made (`refreshTracked`).
public final class WorldMaterials: @unchecked Sendable {
    let terrain: SCNMaterial
    let road: SCNMaterial
    let props: SCNMaterial
    let animated: SCNMaterial
    let glow: SCNMaterial
    let pools: SCNMaterial
    let halos: SCNMaterial
    let water: SCNMaterial
    let sky: SCNMaterial
    let windows: SCNMaterial
    let neon: SCNMaterial
    let boards: SCNMaterial
    /// Marks laid on a road you ride (a crossing's bars, a race's lines across it), lit as the props are (`paint`) or
    /// glowing (`paintGlow`). They don't write depth and are drawn after the road and before anything standing on it, so
    /// they sit on the road without hiding the bottom of a wheel rolling over them.
    let paint: SCNMaterial
    let paintGlow: SCNMaterial
    /// The telegraph wires (`RouteDressing.Chunk.wires`).
    let wires: SCNMaterial
    /// The sky the ride started with (weather never changes mid-ride).
    let atmosphere: Atmosphere
    private let fogBase: Float
    /// Where the fog closes completely (metres; 0 = never), for graphics levels whose terrain stops sooner: nearer while
    /// Automatic has shortened the view (`setFogEnd`).
    private let fogEnd: Mutex<Float>
    /// Basic's colour grade, as the shaders read it (`bkGrade`): zeros where the camera does the grading, or there's none.
    private let gradeK = Mutex(simd_float4x4(0))
    /// 1 from Balanced up: what faces up shines when it's wet (the shaders' wEnv.w).
    private let wetGloss: Float
    /// How many of the lights ahead streak the road at this level.
    private let smearCount: Int
    /// 1 with the finer shading (the shaders' wMisc.z, the wind's wWind.y), else 0.
    private let fine: Float
    /// Spectacular's or Ultra's: pictures drawn for the ride are drawn finer for them.
    var isFine: Bool { fine > 0.5 }
    /// How many readings a picture seen along it may take there: SceneKit's own is as many as the GPU has, 16.
    private static let readings: CGFloat = 8
    /// 1 draws the drifting cloud shadows; 0 skips them (the shader returns early).
    private let cloudShadows: Float
    private let perFrame: [SCNMaterial]
    private let gridFlag: Float
    private var lastFlash: Float = -1
    private var lastNeon: Float = -1
    /// The newest sky, from the main thread, and how many there have been.
    private let live: Mutex<(version: Int, sky: Atmosphere, whole: Int)>
    /// Render thread: the sky now, on the dome.
    private var shown: Atmosphere
    private var shownVersion = 0
    private var shownWhole = 0
    /// Render thread: the sky on the world's materials, or going on them, and those still waiting for it (`takeSky`).
    private var laid: Atmosphere
    private var waiting: [SCNMaterial] = []
    private var share = 0
    /// Whether `laid` has been measured against the newest sky.
    private var compared = true
    /// How far (`moved`) a sky goes before the world's materials follow it, and past which they all do at once.
    private static let seen: Float = 0.004, jump: Float = 0.05
    /// Main thread: signs and SceneKit-lit materials made here, refreshed as the sky changes.
    private struct Tracked { weak var material: SCNMaterial?; let sign: Bool; var glow = false }
    private var tracked: [ObjectIdentifier: Tracked] = [:]
    private var trackedSky: Atmosphere?
    /// A map's textured materials (`mapped`): lit ones kept up like the shared lit materials, glowing ones like the glow.
    private struct Mapped: @unchecked Sendable { var lit: [SCNMaterial] = []; var glow: [SCNMaterial] = [] }
    private let mappedMaterials = Mutex(Mapped())
    /// Main thread: each texture's materials, made once.
    private var mappedMade: [String: SCNMaterial] = [:]
    /// Main thread: which sky picture is in which of the sky's slots (`ThemeZoneLook.install`).
    var skyPictureSlots: [String] = []
    /// Main thread: whether models' projected textures draw their normal maps (the Spectacular and Ultra settings), set
    /// before the world's materials are made (`ModelTextureShader`). The houses' photographs' bumps follow it too
    /// (`BuildPhotoAtlas`), on the lit materials made already.
    var modelNormals = false {
        didSet {
            let lit = [props, boards, paint], on = modelNormals
            MainActor.assumeIsolated { for m in lit { BuildPhotoAtlas.bind(m, bumps: on) } }
        }
    }
    /// How far the sun's shadows reach (metres; 0: none are drawn), and so where faces turned from it get their light back
    /// (`shade`).
    private let sunReach: Mutex<Float>
    /// How much light faces turned from the sun are given back, and how much of it is the ground's colour (Base/theme.json's
    /// `shading.shade`).
    private let shade: (lift: Float, bounce: Float)
    /// How much of the sky's blue a real city's walls and all that's built in it don't take by day (`Shade.walls`; 0 elsewhere).
    private let walls: Float
    /// The same for what's built into a hillside anywhere (`Shade.hillside`), told by its faces' mark.
    private static let hillside = Float((MapTheme.bundledBase?.shading.shade ?? .init()).hillside)
    /// The light from the sky on a material: a city's walls' (`walls`) with less of its blue, and as bright.
    func skyLight(_ a: Atmosphere, on m: SCNMaterial) -> SIMD3<Float> {
        guard walls > 0, m !== terrain, m !== road, m !== paint, m !== water, m !== animated else { return a.ambSky }
        func light(_ c: SIMD3<Float>) -> Float { simd_dot(c, SIMD3(0.2126, 0.7152, 0.0722)) }
        let k = walls * RiderLights.highSun(a), tone = WorldShaders.colour(.wallShade), own = tone * (light(a.ambSky) / max(light(tone), 1e-4))
        return simd_mix(a.ambSky, own, SIMD3(repeating: k))
    }
    /// How much of the sun a hill's own shade takes from the ground (`shading.shade.hill`), worked out in the ground's mesh.
    private static let hillShade = Float((MapTheme.bundledBase?.shading.shade ?? .init()).hill)
    private static let baseShade: (lift: Float, bounce: Float) = {
        let s = MapTheme.bundledBase?.shading.shade ?? .init()
        return (Float(s.lift), Float(s.bounce))
    }()
    private let noiseProperty: SCNMaterialProperty
    /// What changes every frame for every lit material, shared by all of them (`WorldShaders.dynRead`): the headlight,
    /// its beam, the lamps, the wind and whom the crowd watches, one texel each.
    private let dynamic: MTLTexture?
    private let dynamicProperty: SCNMaterialProperty
    private static let dynamicTexels = WorldShaders.smearTexel + 2 * NightSmear.count

    /// `fine`: Spectacular's and Ultra's finer shading (puddles and the rain's rings, leaves lit from behind, gusts).
    @MainActor init(_ a: Atmosphere, fogBase: Float, grid: Bool, fogEnd: Float = 0, cloudShadows: Bool = true, fine: Bool = false, sunReach: Float = 0, shade: MapTheme.Shading.Shade? = nil,
                    walls: Float = 0) {
        Engine.start()
        self.sunReach = Mutex(sunReach)
        self.walls = walls
        self.shade = shade.map { (Float($0.lift), Float($0.bounce)) } ?? Self.baseShade
        self.fogEnd = Mutex(fogEnd)
        wetGloss = cloudShadows ? 1 : 0
        self.fine = fine ? 1 : 0
        self.cloudShadows = cloudShadows ? 1 : 0
        atmosphere = a
        live = Mutex((0, a, 0))
        shown = a
        laid = a
        self.fogBase = fogBase
        gridFlag = grid ? 1 : 0
        let noise = SCNMaterialProperty(contents: RetroTextures.noise as Any)
        noiseProperty = noise
        let leaves = SCNMaterialProperty(contents: LeafPicture.texture(side: fine ? 1024 : 512) as Any)
        let building = SCNMaterialProperty(contents: RetroTextures.building as Any)
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: Self.dynamicTexels, height: 1, mipmapped: false)
        desc.usage = .shaderRead
        dynamic = MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: desc)
        let dyn = SCNMaterialProperty(contents: dynamic as Any)
        dynamicProperty = dyn
        func base(_ shader: String, doubleSided: Bool = true) -> SCNMaterial {
            let m = SCNMaterial()
            m.setValue(noise, forKey: "wTex")
            if shader == WorldShaders.foliage { m.setValue(leaves, forKey: "wLeaf") }
            m.setValue(dyn, forKey: "wDyn")
            // The building atlas only where it's read (a material has at most eight textures).
            if shader == WorldShaders.lit || shader == WorldShaders.props {
                m.setValue(building, forKey: "wBuild")
                BuildPhotoAtlas.bind(m, bumps: false)
            }
            // World projections: off until the world's looks are installed (WorldSurfaces.install).
            if [WorldShaders.lit, WorldShaders.props, WorldShaders.foliage].contains(shader) { WorldSurfaces.off(m) }
            m.lightingModel = .constant
            m.diffuse.contents = UIColor.white
            m.isDoubleSided = doubleSided
            m.shaderModifiers = [.fragment: shader]
            return m
        }
        terrain = base(WorldShaders.terrain)
        terrain.diffuse.contents = RetroTextures.white
        road = base(WorldShaders.road)
        road.diffuse.contents = RetroTextures.white
        props = base(WorldShaders.props)
        props.shaderModifiers = [.geometry: WorldShaders.roundNormal, .fragment: WorldShaders.props]
        // A texture (plain white) so the shader is handed the texture coordinate that says what a house is built of.
        props.diffuse.contents = RetroTextures.white
        animated = base(WorldShaders.foliage)
        animated.diffuse.contents = RetroTextures.white
        animated.shaderModifiers = [.geometry: RoadsideScenes.level == .smooth ? WorldShaders.animate : WorldShaders.animatePoints, .fragment: WorldShaders.foliage]
        animated.set("wHiders", simd_float4x4(0))
        // The crowd's faces (CrowdRig), or white (no faces drawn) where the picture isn't in the app.
        animated.setValue(SCNMaterialProperty(contents: RetroTextures.faces.map { $0 as Any } ?? RetroTextures.white), forKey: "wFace")
        // Their meshes carry faces marked with a world projection's place (WorldSurfaces), drawn in their colours until
        // the world's looks are installed.
        WorldSurfaces.off(props, carries: true)
        WorldSurfaces.off(animated, carries: true)
        windows = base(WorldShaders.litShader(smooth: false, windows: true))
        windows.diffuse.contents = RetroTextures.windowAtlas
        windows.diffuse.wrapS = .repeat
        windows.diffuse.wrapT = .repeat
        windows.diffuse.mipFilter = .linear
        windows.diffuse.maxAnisotropy = fine ? 4 : 1
        windows.emission.contents = RetroTextures.windowLit
        // A lit room outshines the street lamp on the wall round it.
        windows.emission.intensity = 1.7
        windows.emission.wrapS = .repeat
        windows.emission.wrapT = .repeat
        windows.emission.mipFilter = .linear
        // (SceneKit's own is as many readings as the GPU has: 16, on every wall of a street, by day too.)
        windows.emission.maxAnisotropy = fine ? 4 : 2
        boards = base(WorldShaders.lit)
        boards.diffuse.contents = RetroTextures.sponsorAtlas
        boards.diffuse.mipFilter = .linear
        if fine { boards.diffuse.maxAnisotropy = Self.readings }
        boards.emission.contents = RetroTextures.sponsorAtlas
        if fine {
            boards.emission.mipFilter = .linear
            boards.emission.maxAnisotropy = Self.readings
        }
        boards.emission.intensity = 0.35
        glow = base(WorldShaders.glowLines)
        // A texture (plain white) so the shader is handed the texture coordinate that marks the road's edge lines.
        glow.diffuse.contents = RetroTextures.white
        glow.shaderModifiers = [.geometry: WorldShaders.lineShape, .fragment: WorldShaders.glowLines]
        neon = base(WorldShaders.glow)
        neon.diffuse.contents = RetroTextures.neonAtlas
        neon.diffuse.mipFilter = .linear
        neon.blendMode = .add
        neon.writesToDepthBuffer = false
        paint = base(WorldShaders.lit)
        paint.shaderModifiers = [.fragment: WorldShaders.paint]
        paint.blendMode = .alpha
        paint.diffuse.contents = RetroTextures.white
        paint.writesToDepthBuffer = false
        paintGlow = base(WorldShaders.glow)
        paintGlow.writesToDepthBuffer = false
        wires = base(WorldShaders.wire)
        wires.shaderModifiers = [.geometry: WorldShaders.wireShape, .fragment: WorldShaders.wire]
        wires.blendMode = .alpha
        wires.writesToDepthBuffer = false
        pools = base(WorldShaders.additive)
        pools.diffuse.contents = RetroTextures.lightPool
        pools.blendMode = .add
        pools.writesToDepthBuffer = false
        halos = base(WorldShaders.additive)
        halos.diffuse.contents = RetroTextures.halo
        halos.blendMode = .add
        halos.writesToDepthBuffer = false
        halos.shaderModifiers = [.geometry: WorldShaders.billboard, .fragment: WorldShaders.additive]
        water = base(WorldShaders.water)
        // A texture (plain white) so the shader is handed the texture coordinate that marks a lake's edge (LakeShore).
        water.diffuse.contents = RetroTextures.white
        water.set("wSeaMap", SIMD4(0, 0, 0, 0))
        water.setValue(noise, forKey: "wSea")
        sky = base(WorldShaders.sky)
        sky.writesToDepthBuffer = false
        sky.readsFromDepthBuffer = false
        sky.cullMode = .front

        perFrame = [terrain, road, props, animated, windows, boards, water, paint, wires]
        // No map texture on the ground or the road until a map gives one (`setGround`, `setRoad`).
        let blank = SCNMaterialProperty(contents: RetroTextures.white as Any)
        road.setValue(blank, forKey: "wRoadTex")
        road.set("wRoadK", .zero)
        // How the lights ahead streak it: dry, on a neon country's glass, and how many (`smears`; on Smooth in the wet alone).
        let smooth = RoadsideScenes.level == .smooth, dark = WorldShaders.night
        smearCount = smooth ? NightSmear.count - 2 : NightSmear.count
        road.set("wSmear", SIMD4(smooth ? 0 : Float(dark.dry), smooth ? 0 : Float(dark.glass), Float(smearCount), 0))
        road.set("wRoadEdge", .zero)
        // No theme zones until a map gives them (`setZones`, `setRoadZones`), and no sky pictures (`setSkyPictures`).
        water.setValue(blank, forKey: "wZoneMap")
        water.set("wZoneWater", simd_float4x4(0))
        water.set("wLake", (MapTheme.bundledBase?.shading.lake).map { SIMD4(Atmosphere.lin($0), 1) } ?? .zero)
        for i in 1...3 { road.setValue(blank, forKey: "wRoadTex\(i)") }
        road.set("wRoadZK", simd_float4x4(0))
        road.set("wRoadZEdge", simd_float4x4(0))
        for i in 0..<4 { sky.setValue(blank, forKey: "wSkyTex\(i)") }
        sky.setValue(SCNMaterialProperty(contents: SkyPicture.texture(width: fine ? 3072 : 1536) ?? RetroTextures.white as Any), forKey: "wCumulus")
        sky.set("wSkyPic", .zero)
        sky.set("wSkyPicH", .zero)
        sky.set("wSkyPicK", .zero)
        sky.set("wMisc", SIMD4(0, 0, self.fine, gridFlag))
        putDome(a)
        for m in worldMaterials() { put(a, on: m) }
        update(head: SIMD3(0, -1000, 0), dir: SIMD3(0, 0, -1), lamps: [], flash: 0)
    }

    /// The numbers of a sky that the world's materials share, each with the size below which a change of it is measured
    /// against that size rather than its own (`moved`).
    private func numbers(_ a: Atmosphere) -> [(v: SIMD4<Float>, least: Float)] {
        let colour: Float = 0.02
        return [(SIMD4(a.sunDir, 0), 1), (SIMD4(a.fogDensity, a.fogFalloff, a.fogMax, 0), 1e-6), (SIMD4(a.air, 0), colour), (environment(a), 1), (SIMD4(a.fogColor ?? a.horizon, 0), colour),
                (SIMD4(a.glow, 0), colour), (SIMD4(a.fogNear, 0, 0, 0), 1), (SIMD4(a.sunColor, shade.lift * RiderLights.shadeBack(a)), colour),
                (SIMD4(a.ambSky, 0), colour), (SIMD4(a.ambGround, 0), colour), (SIMD4(a.zenith, RiderLights.sunShadow(a)), colour),
                (SIMD4(a.lampColor, a.night), colour), (SIMD4(a.water, a.waterGlow), colour), (SIMD4(a.disc, a.discRadius), colour),
                (SIMD4(a.waterFlow, a.mars, a.discStyle, 0), 1), (SIMD4(a.bow, 0), colour)]
    }

    /// The largest change between two skies' numbers, as a share of each: 0.004 is about half of one of the screen's
    /// 255 steps of a colour, or a quarter of a degree of the sun's direction.
    private func moved(_ a: Atmosphere, _ b: Atmosphere) -> Float {
        zip(numbers(a), numbers(b)).reduce(0) { m, n in
            let least = SIMD4<Float>(repeating: n.0.least)
            return max(m, (simd_abs(n.0.v - n.1.v) / simd_max(simd_max(simd_abs(n.0.v), simd_abs(n.1.v)), least)).max())
        }
    }

    /// Every material a sky's light, fog and glow go on: all but the sky's own.
    private func worldMaterials() -> [SCNMaterial] {
        let mapped = mappedMaterials.withLock { $0 }
        return perFrame + mapped.lit + [glow, neon, paintGlow] + mapped.glow + [pools, halos]
    }

    /// Puts a sky on one of the shared materials: light, ambient, fog, lamps' colour, water, neon.
    private func put(_ a: Atmosphere, on m: SCNMaterial) {
        if m === pools || m === halos {
            m.set("wFog", fogVector(a))
            m.set("wGlowK", SIMD4(1, a.night, 0, 0))
            return
        }
        if m === glow || m === neon || m === paintGlow || mappedMaterials.withLock({ $0.glow.contains { $0 === m } }) {
            applyFog(m, a)
            m.set("wGlowK", SIMD4(1 + a.night * 1.4, a.night, 0, 0))
            if m === glow {
                // The road's edge lines, by day.
                m.set("wSunCol", SIMD4(a.sunColor, 0))
                m.set("wAmbSky", SIMD4(a.ambSky, 0))
                m.set("wEnv", environment(a))
            }
            return
        }
        applyStatic(m, a)
        let env = environment(a)
        // The hoardings stay dry, as every sign does (`sign`).
        m.set("wEnv", m === boards ? SIMD4(env.x, 0, env.z, 0) : env)
        if m === water {
            m.set("wWater", SIMD4(a.water, a.waterGlow))
            m.set("wDisc", SIMD4(a.disc, a.discRadius))
            m.set("wBow", SIMD4(a.bow, 0))
            m.set("wFlow", SIMD4(a.waterFlow, a.mars, max(a.discStyle - 1, 0), 0))
        }
    }

    /// Puts a sky on the sky dome, one thing drawn: every time it moves.
    private func putDome(_ a: Atmosphere) {
        sky.set("wSun", SIMD4(a.sunDir, 0))
        applyGrade(sky)
        sky.set("wZenith", SIMD4(a.zenith, 0))
        sky.set("wHorizon", SIMD4(a.horizon, 0))
        sky.set("wBow", SIMD4(a.bow, 0))
        sky.set("wGround", SIMD4(a.ground, 0))
        sky.set("wGlow", SIMD4(a.glow, 0))
        let disc = Self.disc(a, drawn: gridFlag > 0 || pixelSky)
        sky.set("wDisc", SIMD4(a.disc, disc.radius))
        sky.set("wFx", SIMD4(a.stars, a.clouds, a.aurora, disc.style))
        // Fair weather on Earth has cumulus; rain's grey, Mars's dust and drawn skies have the plain layer.
        let fair = gridFlag == 0 && !pixelSky && a.rain == 0 && a.dust == 0 && a.mars < 0.5 && SkyPicture.has
        sky.set("wCloudLit", SIMD4(a.cloudLit, fair ? 1 : 0))
        sky.set("wCloudDark", SIMD4(a.cloudDark, 0))
        sky.set("wDisc2", SIMD4(a.disc2, a.disc2Radius))
        sky.set("wDisc2Dir", SIMD4(a.disc2Dir, 0))
        sky.set("wFogCol", SIMD4(a.fogColor ?? .zero, a.fogColor == nil ? 0 : 1))
        if let pics = pictures.withLock({ p -> SIMD4<Float>? in defer { p.changed = false }; return p.changed ? p.weights : nil }) {
            sky.set("wSkyPic", pics)
        }
    }

    /// The sun's (or moon's) disc in the sky: how big (radians) and its style. The presets' are drawn: a huge striped sun
    /// at dawn and dusk. That stays in the grid country and on pixel-art maps (`drawn`); elsewhere the sun is a plain,
    /// small one and the moon as small, their glow making the flare, unless theme.json gives their size. Mars's are small already.
    static func disc(_ a: Atmosphere, drawn: Bool) -> (radius: Float, style: Float) {
        if drawn || a.disc2Radius > 0 { return (a.discRadius, a.discStyle) }
        return (a.discSized ? a.discRadius : min(a.discRadius, 0.02), a.discStyle < 1.5 ? 0 : a.discStyle)
    }
    /// A pixel-art map's sky (`setSkyPictures`).
    private(set) var pixelSky = false
    /// The sky shader's `wSkyPicK`: x a pixel-art map's sky, y a square sun.
    @MainActor private var skyK = SIMD4<Float>.zero

    /// How much of each sky picture shows (`setSkyPictures`' slots), from the main thread; put on the sky with the
    /// next sky (`takeSky`).
    private let pictures = Mutex<(weights: SIMD4<Float>, changed: Bool)>((.zero, false))

    /// The sky as it is now.
    var current: Atmosphere { live.withLock { $0.sky } }

    /// Main thread: a new sky for the renderer to pick up; `whole` to put it on every material now, however little it moved.
    @MainActor func setSky(_ a: Atmosphere, whole: Bool = false) {
        live.withLock { $0 = ($0.version + 1, a, $0.whole + (whole ? 1 : 0)) }
    }

    /// Render thread, each frame: the newest sky, if there's a new one. The dome takes it at once. The world's materials
    /// take it when it has moved on enough to see, a few a frame: SceneKit makes a changed material's constants again for
    /// every geometry drawn in it, and on all of them together, five times a second, that would be a late frame each
    /// time. A jump (a gate, a zone, a new number on every material) goes on them all at once.
    func takeSky() -> Atmosphere? {
        let (version, a, whole) = live.withLock { $0 }
        let new = version != shownVersion
        if new {
            shownVersion = version
            shown = a
            putDome(a)
            compared = false
            if whole != shownWhole || moved(laid, a) > Self.jump {
                shownWhole = whole
                laid = a
                waiting = []
                compared = true
                for m in worldMaterials() { put(a, on: m) }
            }
        }
        // Whether or not this frame's sky is new: one that came while the last was still going on may have been the last.
        if waiting.isEmpty, !compared {
            compared = true
            if moved(laid, shown) > Self.seen {
                laid = shown
                waiting = worldMaterials()
                share = (waiting.count + 9) / 10
            }
        }
        for m in waiting.suffix(share) { put(laid, on: m) }
        waiting.removeLast(min(share, waiting.count))
        return new ? a : nil
    }

    /// Main thread: brings the signs and riders' fog up to the current sky, when it has moved on enough to see.
    @MainActor func refreshTracked() {
        let a = current
        if let t = trackedSky {
            let moved = max(simd_reduce_max(simd_abs(a.horizon - t.horizon)), simd_reduce_max(simd_abs(a.glow - t.glow)),
                            simd_reduce_max(simd_abs(a.sunColor - t.sunColor)), simd_reduce_max(simd_abs(a.ambSky - t.ambSky)),
                            simd_reduce_max(simd_abs(a.sunDir - t.sunDir)), abs(a.night - t.night), abs(a.fogDensity - t.fogDensity) * 2000)
            guard moved > 0.004 else { return }
        }
        trackedSky = a
        for (key, t) in tracked {
            guard let m = t.material else { tracked[key] = nil; continue }
            if t.glow {
                applyFog(m, a)
                m.set("wGlowK", SIMD4(1 + a.night * 1.4, a.night, 0, 0))
            } else if t.sign {
                applyStatic(m, a)
                m.set("wEnv", SIMD4(cloudAmount(a), 0, 0, 0))
            } else {
                applyRiderLight(m, a)
            }
        }
    }

    /// The fog, and the light a side turned from the sun is given back, on a material SceneKit lights (`fog`).
    private func applyRiderLight(_ m: SCNMaterial, _ a: Atmosphere) {
        applyFog(m, a)
        m.set("wTurn", SIMD4(shade.lift * RiderLights.shadeBack(a), sunReach.withLock { $0 }, 0, 0))
    }

    private func fogVector(_ a: Atmosphere) -> SIMD4<Float> { SIMD4(a.fogDensity, a.fogFalloff, fogBase, Self.fogPacked(a)) }

    /// The most the fog closes (to a hundredth, 0.69–1) and the air's colour (`Atmosphere.air`: six bits of each channel's
    /// square root) in one number, as a material of SceneKit's has no room for another: `bkFog` and `bkAir` read it. No
    /// colour where it's the fog's own.
    static func fogPacked(_ a: Atmosphere) -> Float {
        let most = ((min(max(a.fogMax, 0.69), 1) - 0.69) * 100).rounded()
        guard simd_distance(a.air, a.fogColor ?? a.horizon) > 0.004 else { return most }
        let c = (simd_clamp(a.air, .zero, .one).squareRoot() * 63).rounded(.toNearestOrAwayFromZero)
        return max(c.x * 4096 + c.y * 64 + c.z, 1) * 32 + most
    }

    /// How far the wind bends what sways.
    private func wind(_ a: Atmosphere) -> Float { a.rain > 0 ? 0.5 : 0.22 }
    var windStrength: Float { wind(atmosphere) }

    /// How much the cloud shadows darken the ground (wEnv.x).
    private func cloudAmount(_ a: Atmosphere) -> Float { a.clouds * (1 - a.night * 0.6) * cloudShadows }

    /// The numbers of the weather (wEnv): cloud shadows, how wet, how far the baked shadows hold, and the wet's shine.
    func environment(_ a: Atmosphere) -> SIMD4<Float> { SIMD4(cloudAmount(a), a.wet, a.shadowBake * Self.hillShade, wetGloss) }

    /// Main thread: where the fog closes completely from now on (`ViewReach`), on every material.
    @MainActor func setFogEnd(_ metres: Float) {
        guard metres != fogEnd.withLock({ $0 }) else { return }
        fogEnd.withLock { $0 = metres }
        redraw()
    }

    /// Main thread: how far the sun's shadows reach from now on (0: none), on every material.
    @MainActor func setSunReach(_ metres: Float) {
        guard metres != sunReach.withLock({ $0 }) else { return }
        sunReach.withLock { $0 = metres }
        redraw()
    }

    /// Main thread: Basic's colour grade from now on (`PostGrade.basicMatrix`; zeros for none), on every material.
    @MainActor func setGrade(_ k: simd_float4x4) {
        guard k != gradeK.withLock({ $0 }) else { return }
        gradeK.withLock { $0 = k }
        redraw()
    }

    /// Only Basic's materials are given one: the others' stay zeros, and cost nothing to keep.
    private func applyGrade(_ m: SCNMaterial) {
        let k = gradeK.withLock { $0 }
        if k.columns.0.w > 0 || k.columns.3.x > 0 { m.set("wGrade", k) }
    }

    /// Puts the sky as it is on every material again, for a number that rides with it.
    @MainActor private func redraw() {
        setSky(current, whole: true)
        trackedSky = nil
        refreshTracked()
    }

    private func applyFog(_ m: SCNMaterial, _ a: Atmosphere) {
        // (The water mirrors the sun you see; the rest is lit.)
        m.set("wSun", SIMD4(m === water ? a.sunDir : a.lightDir, m === props && walls == 0 ? Self.hillside * RiderLights.highSun(a) : 0))
        applyGrade(m)
        // The fog's colour (a map's own, or the horizon's), where it closes completely, and how far off it begins.
        m.set("wHorizon", SIMD4(a.fogColor ?? a.horizon, fogEnd.withLock { $0 }))
        m.set("wGlow", SIMD4(a.glow, a.fogNear))
        m.set("wFog", fogVector(a))
        if RiderFinish.has(m) { RiderFinish.light(m, a) }
    }

    private func applyStatic(_ m: SCNMaterial, _ a: Atmosphere) {
        applyFog(m, a)
        m.set("wSunCol", SIMD4(a.sunColor, shade.lift * RiderLights.shadeBack(a)))
        m.set("wAmbSky", SIMD4(skyLight(a, on: m), sunReach.withLock { $0 }))
        m.set("wAmbGnd", SIMD4(a.ambGround, shade.bounce))
        m.set("wZenith", SIMD4(a.zenith, RiderLights.shadowAlpha(a)))   // (w: `woodShade`)
        m.set("wLampCol", SIMD4(a.lampColor, a.night))
    }

    /// A lit material for a textured sign or banner, with a little glow so it reads at night.
    @MainActor func sign(_ image: UIImage, glow: CGFloat = 0.3) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.diffuse.mipFilter = .linear
        m.emission.contents = image
        if isFine {
            m.diffuse.maxAnisotropy = Self.readings
            m.emission.mipFilter = .linear
            m.emission.maxAnisotropy = Self.readings
        }
        m.emission.intensity = glow
        m.isDoubleSided = true
        m.shaderModifiers = [.fragment: WorldShaders.lit]
        WorldSurfaces.off(m)
        let a = current
        applyStatic(m, a)
        m.set("wMisc", SIMD4(0, 0, fine, 0))
        m.set("wEnv", SIMD4(cloudAmount(a), 0, 0, 0))
        m.setValue(dynamicProperty, forKey: "wDyn")
        tracked[ObjectIdentifier(m)] = Tracked(material: m, sign: true)
        return m
    }

    /// A screen of light (the Piccadilly Circus screens): its picture shines by itself, as bright as it is by day and
    /// brighter at night, like the glow material, and fogged like it; kept up with the sky like the signs.
    @MainActor func screen(_ contents: Any?, mipmapped: Bool = true) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = contents
        m.diffuse.mipFilter = mipmapped ? .linear : .none
        m.diffuse.wrapS = .clamp
        m.diffuse.wrapT = .clamp
        m.isDoubleSided = true
        m.shaderModifiers = [.fragment: WorldShaders.glow]
        let a = current
        applyFog(m, a)
        m.set("wGlowK", SIMD4(1 + a.night * 1.4, a.night, 0, 0))
        tracked[ObjectIdentifier(m)] = Tracked(material: m, sign: false, glow: true)
        return m
    }

    // MARK: A map's own textures

    /// A material for a map's texture (materials.json's `texture`): lit and fogged like the props (`WorldShaders.textured`),
    /// or glowing like the glow material; the texture repeating, with hard pixels close to for pixel art. Kept up with
    /// the sky and the lights like the shared materials. One per texture and kind, made once.
    @MainActor func mapped(_ image: CGImage, pixelArt: Bool, glow: Bool) -> SCNMaterial {
        let key = "\(ObjectIdentifier(image).hashValue)|\(glow)|\(pixelArt)"
        if let hit = mappedMade[key] { return hit }
        let m = SCNMaterial()
        m.setValue(noiseProperty, forKey: "wTex")
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.diffuse.wrapS = .repeat
        m.diffuse.wrapT = .repeat
        m.diffuse.magnificationFilter = pixelArt ? .nearest : .linear
        m.diffuse.minificationFilter = .linear
        m.diffuse.mipFilter = .linear
        if isFine { m.diffuse.maxAnisotropy = Self.readings }
        m.isDoubleSided = true
        m.shaderModifiers = glow ? [.fragment: WorldShaders.glowTextured] : [.geometry: WorldShaders.roundNormal, .fragment: WorldShaders.textured]
        let a = current
        if glow {
            applyFog(m, a)
            m.set("wGlowK", SIMD4(1 + a.night * 1.4, a.night, 0, 0))
        } else {
            applyStatic(m, a)
            m.set("wEnv", environment(a))
            m.set("wMisc", SIMD4(0, 0, fine, gridFlag))
            m.setValue(dynamicProperty, forKey: "wDyn")
        }
        mappedMaterials.withLock { if glow { $0.glow.append(m) } else { $0.lit.append(m) } }
        mappedMade[key] = m
        return m
    }

    /// Main thread: models' projected pictures on the GPU (`projectedPicture`), by library, name and colour space.
    private var projectedPictures: [String: MTLTexture] = [:]

    /// A model's projected picture or normal map on the GPU (`ModelTextureShader`): uploaded once a world and shared by
    /// every look that names it, so a picture laid at several contrasts or bumps (a Velora ride lays Bikar's painted metal at six or seven)
    /// takes its 1.4 MB once, not once a look. Nil (and not kept) where it can't be made.
    @MainActor func projectedPicture(_ key: String, make: () -> MTLTexture?) -> MTLTexture? {
        if let hit = projectedPictures[key] { return hit }
        guard let t = make() else { return nil }
        projectedPictures[key] = t
        return t
    }

    /// A material for a model's projected texture (materials.json's `project`), lit and fogged like the props and kept up
    /// with the sky and the lights like `mapped`'s; `make` puts its pictures and numbers on it (`ModelTextureShader`).
    /// One per `key`, made once.
    @MainActor func projected(_ key: String, make: (SCNMaterial) -> Void) -> SCNMaterial {
        if let hit = mappedMade[key] { return hit }
        let m = SCNMaterial()
        m.setValue(noiseProperty, forKey: "wTex")
        m.lightingModel = .constant
        // A texture (plain white) so the shader is handed the faces' texture coordinates (the projection).
        m.diffuse.contents = RetroTextures.white
        m.isDoubleSided = true
        m.shaderModifiers = [.geometry: WorldShaders.roundNormal, .fragment: WorldShaders.projected]
        make(m)
        let a = current
        applyStatic(m, a)
        m.set("wEnv", environment(a))
        m.set("wMisc", SIMD4(0, 0, fine, gridFlag))
        m.setValue(dynamicProperty, forKey: "wDyn")
        mappedMaterials.withLock { $0.lit.append(m) }
        mappedMade[key] = m
        return m
    }

    /// The props' material for faces that lie on the ground (a model's `drape` faces: side roads, yards, lawns), which the
    /// ground's coarser triangles further off would cut through: drawn a little nearer to the eye. Made once a world, when
    /// it's first asked for; ask once the world's projections are on the props (`WorldSurfaces.install`), whose it takes.
    @MainActor func draped() -> SCNMaterial {
        if let made = mappedMade["draped"] { return made }
        let m = props.copy() as! SCNMaterial
        m.shaderModifiers = [.geometry: WorldShaders.drapedNormal, .fragment: WorldShaders.props]
        mappedMaterials.withLock { $0.lit.append(m) }
        mappedMade["draped"] = m
        return m
    }

    // SceneKit counts even unused texture properties towards its sampler
    // limit. Keep the grain and photographic terrain free of the custom
    // map's block, layer and zone placeholders. A world owns its materials.
    @MainActor private var usesMapGround = false
    @MainActor func useMapGround() {
        guard !usesMapGround else { return }
        usesMapGround = true
        let blank = SCNMaterialProperty(contents: RetroTextures.white as Any)
        terrain.setValue(blank, forKey: "wGroundTex")
        terrain.set("wGroundK", .zero)
        terrain.setValue(blank, forKey: "wGroundSide")
        for name in ["wStoneTop", "wStoneSide", "wSandTop", "wSandSide", "wSnowTop", "wSnowSide"] { terrain.setValue(blank, forKey: name) }
        terrain.set("wKindK", SIMD4(1, 1, 1, 0))
        terrain.set("wGroundSideK", .zero)
        terrain.setValue(blank, forKey: "wZoneMap")
        terrain.set("wZoneK", .zero)
        terrain.set("wZoneGround", simd_float4x4(0))
        for i in 1...2 { terrain.setValue(blank, forKey: "wGroundZ\(i)") }
        for i in 0..<GroundLayer.most {
            terrain.setValue(blank, forKey: "wLayerC\(i)")
            terrain.setValue(blank, forKey: "wLayerN\(i)")
        }
        terrain.set("wLayerK", .zero)
        terrain.shaderModifiers = [.fragment: WorldShaders.mappedTerrain]
    }

    /// The ground's own texture (theme.json's `ground.texture`), times the ground's colours, one copy every `tile`
    /// metres; nil takes it off.
    @MainActor func setGround(_ image: CGImage?, tile: Float, pixelArt: Bool) {
        guard let image, let t = Self.mipmapped(image) else { terrain.set("wGroundK", .zero); return }
        useMapGround()
        terrain.setValue(SCNMaterialProperty(contents: t), forKey: "wGroundTex")
        terrain.set("wGroundK", SIMD4(1 / max(tile, 0.25), 1, pixelArt ? 1 : 0, 0))
    }

    /// The kinds of block's textures (theme.json's `ground.blocks`: stone, sand and snow), each its top's and its sides'
    /// (nil: blank), a copy every `tile` metres.
    @MainActor func setBlockKinds(_ kinds: [(top: CGImage?, side: CGImage?, tile: Float)], pixelArt: Bool) {
        guard !kinds.isEmpty || usesMapGround else { return }
        useMapGround()
        var k = SIMD4<Float>(1, 1, 1, pixelArt ? 1 : 0)
        let names = [("wStoneTop", "wStoneSide"), ("wSandTop", "wSandSide"), ("wSnowTop", "wSnowSide")]
        for (i, (top, side)) in names.enumerated() {
            let kind: (top: CGImage?, side: CGImage?, tile: Float) = i < kinds.count ? kinds[i] : (nil, nil, 1)
            for (key, image) in [(top, kind.top), (side, kind.side ?? kind.top)] {
                if let image, let t = Self.mipmapped(image) {
                    terrain.setValue(SCNMaterialProperty(contents: t), forKey: key)
                } else {
                    terrain.setValue(SCNMaterialProperty(contents: RetroTextures.white as Any), forKey: key)
                }
            }
            k[i] = 1 / max(kind.tile, 0.25)
        }
        terrain.set("wKindK", k)
    }

    /// The texture on the sides of the ground's blocks (theme.json's `ground.blocks`), times the ground's colours, one
    /// copy every `tile` metres up and along; nil takes it off. `step`: how tall a step of the blocks is (a copy, if nil).
    @MainActor func setGroundSide(_ image: CGImage?, tile: Float, step: Float? = nil, pixelArt: Bool) {
        guard let image, let t = Self.mipmapped(image) else { terrain.set("wGroundSideK", .zero); return }
        useMapGround()
        terrain.setValue(SCNMaterialProperty(contents: t), forKey: "wGroundSide")
        terrain.set("wGroundSideK", SIMD4(1 / max(tile, 0.25), 1, pixelArt ? 1 : 0, (step ?? tile) / max(tile, 0.25)))
    }

    /// The road's own texture (theme.json's `road.texture`), times its colour, laid across it and along it, one copy
    /// every `tile` metres; and its edge line's colour (linear). nil takes either off.
    @MainActor func setRoad(_ image: CGImage?, tile: Float, pixelArt: Bool, edge: SIMD3<Float>?) {
        if let image, let t = Self.mipmapped(image) {
            road.setValue(SCNMaterialProperty(contents: t), forKey: "wRoadTex")
            road.set("wRoadK", SIMD4(1 / max(tile, 0.25), 1, pixelArt ? 1 : 0, 0))
        } else {
            road.set("wRoadK", .zero)
        }
        road.set("wRoadEdge", SIMD4(edge ?? .zero, edge == nil ? 0 : 1))
    }

    // MARK: Theme zones and sky pictures

    /// The theme's zones by place (`ZoneMap`): how much of each of up to four zones' ground and water a point of the map
    /// has (`map`, over the square `origin`, `size` metres), each zone's ground (its texture, one copy every `tile`
    /// metres, and its colour against the theme's, `tint`) and water (linear colour and glow, and pace).
    @MainActor func setZones(map: [UInt8], side: Int, origin: SIMD2<Float>, size: Float,
                             ground: [(image: CGImage?, tile: Float, tint: SIMD3<Float>)],
                             water waters: [(colour: SIMD3<Float>, glow: Float, flow: Float)], pixelArt: Bool) {
        // The weights as they are (not a colour: no sRGB, no premultiplying).
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: side, height: side, mipmapped: false)
        desc.usage = .shaderRead
        guard map.count == side * side * 4, let device = MTLCreateSystemDefaultDevice(), let m = device.makeTexture(descriptor: desc) else { return }
        map.withUnsafeBytes { m.put($0, width: side, height: side) }
        let prop = SCNMaterialProperty(contents: m)
        let k = SIMD4<Float>(1, origin.x, origin.y, 1 / max(size, 1))
        if ground.contains(where: { $0.image != nil || $0.tint != .one }) {
            useMapGround()
            terrain.setValue(prop, forKey: "wZoneMap")
            terrain.set("wZoneK", k)
        }
        water.setValue(prop, forKey: "wZoneMap")
        var g = simd_float4x4(0), w = simd_float4x4(0)
        for (i, z) in ground.prefix(2).enumerated() {
            var inverse: Float = 0
            if let image = z.image, let t = Self.mipmapped(image) {
                terrain.setValue(SCNMaterialProperty(contents: t), forKey: "wGroundZ\(i + 1)")
                inverse = 1 / max(z.tile, 0.25)
            }
            g[i] = SIMD4(inverse, z.tint.x, z.tint.y, z.tint.z)
        }
        for (i, z) in waters.prefix(2).enumerated() { w[i] = SIMD4(z.colour, z.glow) }
        w[2] = k
        terrain.set("wZoneGround", g)
        self.water.set("wZoneWater", w)
    }

    /// The zones' own roads (`WorldModel.roadSlot`'s slots 1 to 4): each one's texture (one copy every `tile` metres) and
    /// edge line (linear), or nil.
    @MainActor func setRoadZones(_ slots: [(image: CGImage?, tile: Float, edge: SIMD3<Float>?)], pixelArt: Bool) {
        var k = simd_float4x4(0), e = simd_float4x4(0)
        for (i, r) in slots.prefix(3).enumerated() {
            if let image = r.image, let t = Self.mipmapped(image) {
                road.setValue(SCNMaterialProperty(contents: t), forKey: "wRoadTex\(i + 1)")
                k[i] = SIMD4(1 / max(r.tile, 0.25), 1, pixelArt ? 1 : 0, 0)
            }
            e[i] = SIMD4(r.edge ?? .zero, r.edge == nil ? 0 : 1)
        }
        road.set("wRoadZK", k)
        road.set("wRoadZEdge", e)
    }

    /// The sky pictures (up to four, each with how many degrees up its top row reaches), and how much of each shows
    /// to begin with.
    @MainActor func setSkyPictures(_ pics: [(image: CGImage, height: Float)], pixelArt: Bool, weights: SIMD4<Float>) {
        var h = SIMD4<Float>.zero
        for (i, p) in pics.prefix(4).enumerated() {
            guard let t = Self.mipmapped(p.image) else { continue }
            sky.setValue(SCNMaterialProperty(contents: t), forKey: "wSkyTex\(i)")
            h[i] = p.height * .pi / 180
        }
        sky.set("wSkyPicH", h)
        skyK.x = pixelArt ? 1 : 0
        sky.set("wSkyPicK", skyK)
        if pixelArt != pixelSky { pixelSky = pixelArt; setSky(current) }
        sky.set("wSkyPic", weights)
    }

    /// A sun (and moon) drawn square (theme.json's `sun.square`).
    @MainActor func setSquareSun() {
        skyK.y = 1
        sky.set("wSkyPicK", skyK)
    }

    /// Main thread: how much of each sky picture shows now (put on the sky with the next `setSky`).
    @MainActor func setSkyPictureWeights(_ w: SIMD4<Float>) {
        pictures.withLock { $0 = (w, true) }
    }

    /// A map texture as the GPU samples it in the ground's and road's shaders: sRGB, with its mipmaps made, so it
    /// stays steady far off.
    @MainActor private static func mipmapped(_ image: CGImage) -> MTLTexture? { MapTextures.gpu(image, srgb: true, soft: true) }

    /// Adds distance fog to a material SceneKit lights itself. Once: a material that has it is kept up with the sky from
    /// then on, and giving it its shader again has SceneKit look the whole program up again.
    @MainActor func fog(_ m: SCNMaterial) {
        if tracked[ObjectIdentifier(m)]?.material === m { return }
        var mods = m.shaderModifiers ?? [:]
        mods[.fragment] = m.name == RiderModel.bladeName ? WorldShaders.fogShader(args: RiderModel.bladeArgs, body: RiderModel.bladeBody)
            : RiderFinish.shader(m) ?? (m.name == RiderModel.glossName ? WorldShaders.fogShader(body: RiderModel.glossBody, shaded: true)
            : m.name == RiderModel.clothName ? WorldShaders.fogShader(body: RiderModel.clothBody, shaded: true) : WorldShaders.fogOnly)
        m.shaderModifiers = mods
        applyRiderLight(m, current)
        tracked[ObjectIdentifier(m)] = Tracked(material: m, sign: false)
    }

    /// Per-frame: headlight (position and beam direction), the nearest lamps (only when they change),
    /// lightning flash. Runs on the render thread.
    func update(head: SIMD3<Float>, dir: SIMD3<Float>, lamps: [SIMD4<Float>], smears: [NightSmear] = [], tails: [NightSmear] = [], smearLevel: Float = 0, flash: Float, lampsChanged: Bool = true, neonWeight: Float = 0, field: SIMD4<Float> = .zero,
                camera: SIMD3<Float> = .zero, coverReach: SIMD2<Float> = SIMD2(1e6, 2e6)) {
        let a = shown
        // The headlight, its beam and the lamps into the one texture every lit material reads (`WorldShaders.dynRead`):
        // written once, whatever the number of materials. The headlight's strength is 0 by day (the shaders skip it).
        var texels = [SIMD4<Float>](repeating: SIMD4(0, -1000, 0, 0), count: Self.dynamicTexels)
        // Rider positions are independent of the replay and side cameras.
        texels[WorldShaders.windTexel] = SIMD4(wind(a), fine, head.x, head.z)
        texels[WorldShaders.windTexel + 1] = field
        texels[WorldShaders.coverTexel] = SIMD4(camera.x, camera.z, coverReach.x, coverReach.y)
        texels[0] = SIMD4(head, a.headlight * 3.2)
        texels[1] = SIMD4(dir, 0.86)
        for (i, l) in lamps.prefix(WorldShaders.lampCount).enumerated() { texels[2 + i] = l }
        // (From behind you, where the camera is, the way you're heading.)
        if smearLevel > 0 {
            // (A wet road shines so much more that a small lamp needs less.)
            let eye = head - dir * 7, share = tails.isEmpty ? (ahead: Float(smearCount), tails: 0) : NightSmear.share(of: smearCount, neon: max(gridFlag, min(1, neonWeight)))
            let all = NightSmear.texels(smears, eye: eye, forward: dir, level: smearLevel, count: share.ahead)
                + NightSmear.tails(tails, eye: eye, forward: dir, level: smearLevel * (1 - 0.65 * a.wet), count: share.tails)
            for (i, t) in all.enumerated() { texels[WorldShaders.smearTexel + i] = t }
        }
        if let dynamic {
            texels.withUnsafeBytes {
                dynamic.put($0, width: Self.dynamicTexels, height: 1)
            }
        }
        // A route may enter Neon for just one stretch. The reflections
        // follow its blend while the wire grid stays on the dedicated map.
        let neon = max(gridFlag, min(1, neonWeight))
        if flash != lastFlash || neon != lastNeon {
            road.set("wMisc", SIMD4(a.wet, flash, fine, neon))
            sky.set("wMisc", SIMD4(neon, flash, fine, gridFlag))
            lastNeon = neon
        }
        if flash != lastFlash {
            let mapped = mappedMaterials.withLock { $0.lit }
            for m in [terrain, props, animated, windows, boards, paint] + mapped { m.set("wMisc", SIMD4(0, flash, fine, gridFlag)) }
            water.set("wMisc", SIMD4(a.wet * fine, flash, 0, 0))
            lastFlash = flash
        }
    }
}

extension MTLTexture {
    /// Copies a whole size of it (or some rows, `from` one down), its pixels packed row by row, from memory.
    func put(_ bytes: UnsafeRawBufferPointer, width: Int, height: Int, from row: Int = 0, level: Int = 0) {
        replace(region: MTLRegionMake2D(0, row, width, height), mipmapLevel: level, withBytes: bytes.baseAddress!, bytesPerRow: bytes.count / height)
    }
}

extension SCNMaterial {
    func set(_ key: String, _ v: SIMD4<Float>) {
        setValue(NSValue(scnVector4: SCNVector4(v.x, v.y, v.z, v.w)), forKey: key)
    }

    /// A float4x4 argument (its columns as the shader reads them).
    func set(_ key: String, _ m: simd_float4x4) {
        setValue(NSValue(scnMatrix4: SCNMatrix4(m)), forKey: key)
    }
}
