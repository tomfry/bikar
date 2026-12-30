import Foundation
import Metal
import SceneKit
import BikarCore

/// The roads in photographs (Base/theme.json's `shading.road`, `BikarCore.RoadPhotos`), on Spectacular and Ultra: each
/// surface's picture laid along the road in its own metres, with its normal map close to, over the road's own colour; and
/// on some stretches of tarmac, the cracks, sealed joints and bare patches of its age. Smooth and Balanced keep the
/// drawn patterns alone (`WorldShaders.road`), and so does a map's or a zone's own road texture.
///
/// The pictures are two texture arrays (colour and normal map), so the road binds two textures more than without them.
enum RoadPictures {
    /// What a graphics level draws (`GraphicsProfile.roadPictures`).
    struct Level: Sendable, Equatable {
        /// The colour pictures' side in the array, and the normal maps' (px).
        var size: Int
        var normalSize: Int
        /// Metres over which the pictures fade into the road's colour, and their bumps.
        var reach: SIMD2<Float>
        var bumps: SIMD2<Float>
        var anisotropy: Int
        /// How much of a pixel each reading covers (`GroundPhotos.Level.crisp`).
        var crisp: Float = 1
    }

    // MARK: The shader

    static let args = """
    texture2d_array<float> wRoadC;
    texture2d_array<float> wRoadN;
    BkRoadPics wRoadPics;

    """

    static func decl(_ level: Level) -> String {
        """
        struct BkRoadPics {
            // By part (`RoadPhotos.Part`'s order): x one over its metres, y contrast, z bump, w turned.
            float4 look[6];
            // Each picture's average colour (linear), 0.
            float4 mean[6];
        };
        constexpr sampler bkRoadS(address::repeat, filter::linear, mip_filter::linear, max_anisotropy(\(max(level.anisotropy, 1))));
        /// Picture `s` at `m` (metres across the road and along it; `mx`, `my` how they change across the screen): `d` its
        /// detail over its average, `n` its bumps (across, along).
        struct BkRoadPhoto { float3 d; float2 n; };
        inline float bkMean(float3 c) { return (c.r + c.g + c.b) / 3.0; }
        inline BkRoadPhoto bkRoadPhoto(texture2d_array<float> C, texture2d_array<float> NM, float4 k, float3 mean, int s,
                                       float2 m, float2 mx, float2 my, float bumps) {
            BkRoadPhoto o;
            bool turned = k.w > 0.5;
            if (s == 3) {
                // Planks: each drawn board (a quarter of a metre) cut from its own place in the timber.
                float board = floor(m.y * 4.0);
                board -= 48.0 * floor(board / 48.0);
                m += float2(1.37, 0.41) * board;
            }
            float2 uv = (turned ? m.yx : m) * k.x;
            gradient2d g = gradient2d((turned ? mx.yx : mx) * (k.x * \(level.crisp)), (turned ? my.yx : my) * (k.x * \(level.crisp)));
            float lo = 0.004, hi = 4.0;
            o.d = mix(float3(1.0), clamp(C.sample(bkRoadS, uv, uint(s), g).rgb / max(mean, float3(lo)), float3(0.0), float3(hi)), k.y);
            o.n = float2(0.0);
            if (bumps * k.z > 0.0) {
                float2 t = NM.sample(bkRoadS, uv, uint(s), g).xy * 2.0 - 1.0;
                o.n = (turned ? t.yx : t) * (bumps * k.z);
            }
            return o;
        }
        """
    }

    /// After the surface's pattern (`pat`): `bkPic` the pictures' detail, `bkPicN` their bumps, `bkAge` the cracks (r),
    /// seals (g) and lost stone (b), and how old and how dark this length of the road was laid.
    static func body(_ level: Level) -> String {
        """
        float3 bkPic = float3(1.0);
        float2 bkPicN = float2(0.0);
        float3 bkAge = float3(0.0);
        float2 bkM = float2(ruv.x * (bkFoot ? \(WorldShaders.pavementWidth / 2) : \(RouteMap.halfWidth)), ruv.y);
        float2 bkMx = dfdx(bkM), bkMy = dfdy(bkM);
        float bkPicK = (1.0 - smoothstep(\(level.reach.x), \(level.reach.y), dist)) * (1.0 - step(0.5, rk.y));
        if (abs(ruv.x) < 1.0 && rk.y < 0.5) {
            float bumps = 1.0 - smoothstep(\(level.bumps.x), \(level.bumps.y), dist);
            float tarmac = 1.0 - step(0.5, kind);
            if (hasBand > 0.5) { tarmac = mix(tarmac, 1.0 - step(0.5, other), wB0); }
            if (bkPicK > 0.001) {
                int s = bkFoot ? 4 : int(kind + 0.5);   // (a pavement's grain is the concrete's)
                BkRoadPhoto a = bkRoadPhoto(wRoadC, wRoadN, wRoadPics.look[s], wRoadPics.mean[s].rgb, s, bkM, bkMx, bkMy, bumps);
                if (hasBand > 0.5) {
                    int s2 = int(other + 0.5);
                    BkRoadPhoto b = bkRoadPhoto(wRoadC, wRoadN, wRoadPics.look[s2], wRoadPics.mean[s2].rgb, s2, bkM, bkMx, bkMy, bumps);
                    a.d = mix(a.d, b.d, wB0);
                    a.n = mix(a.n, b.n, wB0);
                }
                bkPic = mix(float3(1.0), a.d, bkPicK);
                bkPicN = a.n;
            }
            if (tarmac > 0.0) {
                // Laid at different times: every 48 m or so, each half of the road a shade of its own, a joint across it
                // where one length meets the next.
                float ly = ruv.y / 48.0 + (ruv.x < 0.0 ? 0.37 : 0.0), li = floor(ly);
                float lh = bkHash(float2(li - 5.0 * floor(li / 5.0), ruv.x < 0.0 ? 3.0 : 8.0));
                float joint = min(ly - li, 1.0 - ly + li) * 48.0, fj = max(fwidth(ruv.y), 0.004);
                float laid = (lh - 0.5) * 0.34 - 0.12 * step(0.8, lh);
                // Drawn out along it by the traffic: streaks tens of metres long, a hand or two wide. And the joint between
                // its two halves, just beside the painted line.
                float run = wTex.sample(bkS, float2(ruv.x * 0.9, ruv.y * 0.0125)).a - 0.5;
                float seam = bkJoint(abs(bkM.x - 0.18), 0.009, fwidth(bkM.x));
                pat.tone *= 1.0 + tarmac * (run * 0.8 - seam * 0.4);
                pat.tone *= 1.0 + tarmac * (laid + wear * 0.05 - 0.22 * (1.0 - smoothstep(0.012, 0.012 + fj, joint)) * 0.024 / (0.024 + fj));
                // Its age, on some lengths of it and not others: never two lengths' cracks at one spot.
                float cy = ruv.y / 20.0, ci = floor(cy), cf = cy - ci;
                float ch = bkHash(float2(ci - 12.0 * floor(ci / 12.0), 11.0));
                // (Never over the painted line, nor in a street: `kept`.)
                // (Most lengths of it where the frost gets in, next to none under sand; each fades in as its country does.)
                float often = 0.72 - 0.45 * bkFrost + 0.2 * bkDust;
                float old = smoothstep(often, often + 0.05, ch) * smoothstep(0.25, 0.7, abs(bkM.x)) * step(0.0, _surface.emissionTexcoord.x) * smoothstep(0.0, 0.1, min(cf, 1.0 - cf)) * smoothstep(0.36, 0.56, patch) * tarmac * bkPicK;
                if (old > 0.001) {
                    float turn = fract(ch * 57.3) > 0.5 ? -1.0 : 1.0, ck = wRoadPics.look[5].x;
                    float2 cuv = float2(bkM.x * turn, bkM.y) * ck + float2(fract(ch * 37.7), fract(ch * 91.3));
                    // (The array is read as a photograph's colours; these are amounts.)
                    bkAge = sqrt(wRoadC.sample(bkRoadS, cuv, uint(5), gradient2d(bkMx * float2(turn, 1.0) * ck, bkMy * float2(turn, 1.0) * ck)).rgb)
                        * (old * wRoadPics.look[5].y);
                    // Bare patches: the binder's gone, its stones stand out of the dark between them.
                    bkPic = max(float3(0.0), float3(1.0) + (bkPic - 1.0) * (1.0 + bkAge.b * 0.7)) * (1.0 - bkAge.b * 0.16);
                    // Bitumen: smooth and dark; a crack: a black gap.
                    bkPic = mix(bkPic, float3(1.0), bkAge.g * 0.75) * (1.0 - bkAge.g * 0.5) * (1.0 - bkAge.r * 0.78);
                    bkPicN *= 1.0 - bkAge.g * 0.8;
                }
            }
        }
        """
    }

    // MARK: The country's wear

    /// How the road's country has worn it (`CountryBook.Road.wear`, in the road mesh's third texture coordinates): a street's
    /// repairs, leaves, dust and frost, 0–1 each.
    static let country = """
    float2 bkRd = _surface.multiplyTexcoord;
    bkRd = bkRd.x < 0.5 ? float2(0.0) : clamp(bkRd - 2.0, float2(-1.0), float2(1.0));
    bkRd *= step(0.004, abs(bkRd));   // (nought across a triangle comes back a hair off it)
    float bkStreet = max(bkRd.x, 0.0), bkLeaves = max(-bkRd.x, 0.0), bkDust = max(bkRd.y, 0.0), bkFrost = max(-bkRd.y, 0.0);
    """

    /// A road's wear as its mesh keeps it: two more than it is, for a negative texture coordinate never reaches the
    /// shader (a mountain's frost and a wood's leaves would be missing). Nought is a mesh with none.
    static func stored(_ wear: SIMD2<Float>) -> SIMD2<Float> { wear + 2 }

    /// What that puts on the tarmac: the verge's sand drifted over it from its edges, thin where the wheels run; leaves along
    /// them, and damp in patches; a street's trenches and manholes. Sets `bkOver` (a colour, and how much of it there is). All of
    /// it is laid in the road's own metres, repeats evenly in `RoadPhotos.repeats`, and fades out where it's finer than a pixel.
    static let worn = """
    float4 bkOver = float4(0.0);
    if (kind < 0.5 && abs(ruv.x) < 1.0 && rk.y < 0.5 && bkPicK > 0.001 && max(bkStreet + bkLeaves, bkDust + bkFrost) > 0.002) {
        float own = bkPicK * (1.0 - wB0), bkF = max(length(bkMx), length(bkMy));
        float drift = wTex.sample(bkS, float2(ruv.x * 0.35 + 0.21, ruv.y * 0.025)).a;
        float2 bkV = _surface.emissionTexcoord;
        if (bkDust > 0.0 && bkV.x > 0.0) {
            // (As warm as the country's sand is: the verge's own warmth is held back, `verge`.)
            float bkHot = clamp(bkV.y * 1.6, 0.0, 1.25);
            float3 sand = bkV.x * float3(1.0 + 0.9 * bkHot, 1.0 - 0.2 * bkHot, max(1.0 - 0.78 * bkHot, 0.08));
            // (On a road near black it's paler than the ground it blew off, and lies in broad drifts with soft edges: small ragged
            // ones left dark patches between them, like the shadows of trees.)
            float bkBlack = 1.0 - smoothstep(0.03, 0.06, bkMean(_surface.diffuse.rgb));
            float broad = bkBlack > 0.0 ? mix(drift, wTex.sample(bkS, float2(ruv.x * 0.11 + 0.43, ruv.y / 120.0)).a, bkBlack) : drift;
            float lies = abs(ruv.x) + (broad - 0.5) * 1.3 + (tA.g - 0.5) * 0.22 * (1.0 - bkBlack);
            float deep = smoothstep(1.0 - 0.24 * bkDust - 0.4 * bkBlack, 1.24 - 0.2 * bkDust + 0.2 * bkBlack, lies) * (0.9 - 0.08 * bkBlack);
            // (And a thin veil of it all over but in the wheels' tracks.)
            deep = max(deep, 0.18 * smoothstep(0.42, 0.66, patch * 0.5 * (1.0 - bkBlack) + broad * (0.5 + 0.5 * bkBlack)) * (1.0 - 0.8 * wear));
            sand = mix(sand, mix(float3(bkMean(sand)), sand, 0.85) * 2.1, bkBlack);
            // (Beside grass it's sand off the beach, not the verge's earth.)
            sand = mix(\(WorldShaders.tint(.roadSand)), sand, smoothstep(0.15, 0.28, bkHot));
            // It lies between the stones before it covers them.
            bkOver = float4(sand * (1.18 + 0.2 * grit), saturate(deep * (1.25 - 0.45 * bkMean(bkPic))) * bkDust * own);
        } else if (bkLeaves > 0.0) {
            // Damp where it's shaded and never quite dries.
            float damp = bkLeaves * own * smoothstep(0.42, 0.62, patch * 0.6 + drift * 0.4);
            pat.tone *= 1.0 - 0.26 * damp;
            pat.gloss *= 1.0 + 0.5 * damp;
            float lies = bkLeaves * own * smoothstep(0.72, 1.12, abs(ruv.x) + (drift - 0.5) * 1.1 + (tA.g - 0.5) * 0.2) + 0.03 * bkLeaves * own;
            float2 cell = bkM / 0.1, c0 = floor(cell), in2 = cell - c0 - 0.5;
            float2 id = float2(c0.x + 60.0, c0.y - 480.0 * floor(c0.y / 480.0));
            float h = bkHash(id), h2 = bkHash(id + float2(17.0, 3.0));
            float a = h2 * 6.2832, ca = cos(a), sa = sin(a);
            // (Each off its cell's middle as far as it can go, or they lie in rows.)
            in2 -= 0.46 * float2(fract(h2 * 17.3) - 0.5, fract(h2 * 43.7) - 0.5);
            in2 = float2(ca * in2.x + sa * in2.y, ca * in2.y - sa * in2.x);
            float leaf = 1.0 - smoothstep(0.8, 1.2, length(in2 / (float2(0.25, 0.14) * (0.8 + 0.4 * fract(h * 29.1)))));
            float seen = 1.0 - smoothstep(0.03, 0.08, bkF);
            float some = smoothstep(h - 0.05, h + 0.05, lies * 0.95);
            // (Far off, what they come to.)
            bkOver = float4(\(WorldShaders.tint(.roadLeaf)) * mix(1.0, 0.6 + 1.5 * h2, seen), mix(lies * 0.32, some * leaf * 0.9, seen));
        }
        if (bkFrost > 0.0) {
            // Winters: its stones worn proud and pale, and the cracks across it and along it run over with tar, each a few straight
            // pieces with a turn between (never a curve, which reads as a map's contours).
            float cold = bkFrost * own;
            bkPic = max(float3(0.0), float3(1.0) + (bkPic - 1.0) * (1.0 + 0.55 * cold));
            float fx = max(fwidth(bkM.x), 0.002), fy = max(fwidth(bkM.y), 0.002);
            // Across: one to each 8 m, the whole road's width or one side's.
            float ay = ruv.y / 8.0, ai = floor(ay), ah = bkHash(float2(ai - 30.0 * floor(ai / 30.0), 41.0)), ah2 = fract(ah * 63.7);
            float ax = (bkM.x + 6.0) / 0.8, a0 = floor(ax);
            float bend = mix(bkHash(float2(a0, 100.0 + ah * 50.0)), bkHash(float2(a0 + 1.0, 100.0 + ah * 50.0)), ax - a0) - 0.5;
            float off = abs((ay - ai - 0.5) * 8.0 + bend * 0.55 + bkM.x * (ah2 - 0.5) * 0.3);
            float runs = ah2 < 0.35 ? smoothstep(-0.1, 0.1, bkM.x) : ah2 > 0.7 ? smoothstep(-0.1, 0.1, -bkM.x) : 1.0;
            float tar = bkJoint(off, 0.032, fy) * runs * step(0.22, ah);
            // Along: down a wheel's track or the middle of a lane, for 11 to 20 m.
            float ly2 = ruv.y / 24.0 + (bkM.x < 0.0 ? 0.5 : 0.0), li2 = floor(ly2);
            float l5 = li2 - 10.0 * floor(li2 / 10.0), lh2 = bkHash(float2(l5, bkM.x < 0.0 ? 51.0 : 57.0)), t2 = (ly2 - li2) * 24.0;
            float lz = t2 / 1.2, lz0 = floor(lz);
            float sway = mix(bkHash(float2(lz0 + l5 * 20.0, 61.0)), bkHash(float2(lz0 + 1.0 + l5 * 20.0, 61.0)), lz - lz0) - 0.5;
            float down = abs(abs(bkM.x) - (1.1 + 2.6 * fract(lh2 * 29.3)) + sway * 0.34);
            tar = max(tar, bkJoint(down, 0.028, fx) * step(0.3, lh2) * smoothstep(0.5, 1.2, t2) * (1.0 - smoothstep(11.0 + 9.0 * lh2, 12.0 + 9.0 * lh2, t2)));
            tar *= cold;
            bkPic = mix(bkPic, float3(1.0), tar * 0.8);
            pat.tone *= 1.0 - 0.62 * tar;
            pat.gloss *= 1.0 + 0.8 * tar;
            bkPicN *= 1.0 - 0.8 * tar;
        }
        if (bkStreet > 0.0) {
            // A trench cut along it for a pipe and filled again, every other 48 m or so.
            float ty = ruv.y / 48.0, ti = floor(ty), tf = (ty - ti) * 48.0;
            float th = bkHash(float2(ti - 5.0 * floor(ti / 5.0), 23.0)), th2 = fract(th * 71.3);
            float tw = 0.32 + 0.2 * th2, tx = abs(bkM.x - (th2 > 0.5 ? 1.0 : -1.0) * (1.0 + 2.2 * fract(th * 13.7))) + (tA.g - 0.5) * 0.05;
            float soft = 0.015 + fwidth(bkM.x);
            float dug = smoothstep(4.0, 4.4, tf) * (1.0 - smoothstep(18.0 + 25.0 * th, 18.4 + 25.0 * th, tf)) * step(0.45, th) * smoothstep(0.0, 0.3, bkStreet) * own;
            float trench = (1.0 - smoothstep(tw - soft, tw + soft, tx)) * dug;
            float seal = bkJoint(abs(tx - tw), 0.02, fwidth(bkM.x)) * dug;
            pat.tone *= 1.0 - 0.24 * trench - 0.35 * seal;
            // An iron cover, set in its collar of newer stone.
            float my = ruv.y / 30.0, mi = floor(my);
            float mh = bkHash(float2(mi - 8.0 * floor(mi / 8.0), 31.0)), mh2 = fract(mh * 47.9);
            float2 at = float2(bkM.x - (mh2 > 0.5 ? 1.0 : -1.0) * (0.75 + 2.6 * fract(mh * 9.1)), (my - mi - 0.3 - 0.4 * mh2) * 30.0);
            float r = length(at), f = 0.01 + bkF * 0.7, here = step(0.3, mh) * smoothstep(0.45, 0.8, bkStreet) * own;   // (none out of town)
            pat.tone *= 1.0 - 0.2 * here * (1.0 - smoothstep(0.46 - f, 0.46 + f, r + (tA.g - 0.5) * 0.1));
            float lid = here * (1.0 - smoothstep(0.31 - f, 0.31 + f, r));
            if (lid > 0.0) {
                float2 stud = abs(fract(at / 0.075) - 0.5);
                float cast = mix(0.9, 0.7 + 0.6 * smoothstep(0.2, 0.3, max(stud.x, stud.y)), 1.0 - smoothstep(0.015, 0.04, bkF));
                cast *= 1.0 - 0.55 * bkJoint(abs(r - 0.275), 0.012, bkF);
                bkOver = float4(\(WorldShaders.tint(.roadIron)) * cast, lid);
                pat.gloss *= 1.0 + 0.3 * lid;
            }
        }
        bkPicN *= 1.0 - 0.7 * bkOver.a;
        pat.gloss *= 1.0 - 0.6 * bkOver.a * step(0.01, bkDust);
    }
    """

    // MARK: The verge at its edge

    /// No verge to crumble into (`verge`): a span, a pavement, another road's mouth, a map's own ground.
    static let noVerge = SIMD2<Float>(-1, 0)

    /// Whether the road is kept up here (no cracks, no crumbling edge): a village's streets, and 80 m either side of the start
    /// and finish. (A city's streets have pavements, which are no verge.)
    static func kept(_ w: WorldModel, at p: SIMD2<Float>, line: Int, s: Double) -> Bool {
        if w.nearVillage(p, margin: 0) { return true }
        let lap = w.route.main.length
        guard line == -1, lap > 0 else { return false }
        let round = s - (s / lap).rounded(.down) * lap
        return min(round, lap - round) < 80
    }

    /// Pale setts (a village's cream stone, not the mountains' grey) held down from white under a high sun: `bkPale` how
    /// pale the road's own colour is; the brightest stones are bent over well short of white, and their joints keep the
    /// stone's warmth.
    static let paleSetts = """
    {
        float setts = kind > 1.5 && kind < 2.5 ? 1.0 - wB0 : 0.0;
        if (hasBand > 0.5 && other > 1.5 && other < 2.5) { setts = wB0; }
        float3 own = _surface.diffuse.rgb;
        float top = max(max(own.r, own.g), max(own.b, 0.001));
        float bkPale = setts * smoothstep(0.38, 0.55, top) * (1.0 - skirt);
        if (bkPale > 0.0) {
            float hi = max(max(albedo.r, albedo.g), max(albedo.b, 0.001));
            float held = hi < 0.30 ? hi : 0.30 + 0.15 * (1.0 - exp((0.30 - hi) / 0.15));
            float3 warm = mix(own / top, float3(1.0), smoothstep(0.35, 0.9, bkMean(bkPic)));
            albedo = mix(albedo, albedo * (held / hi) * warm, bkPale);
        }
    }
    """

    /// The verge's colour beside the road, for its edge to crumble into, in the road mesh's second texture coordinates:
    /// how light it is, and how warm (verges are snow, gravel, sand and dirt, all along one line from blue-grey to red).
    static func verge(_ w: WorldModel, _ g: WorldModel.Ground, at p: SIMD2<Float>) -> SIMD2<Float> {
        guard GroundPhotos.plainGround(w) else { return noVerge }
        let look = w.groundLook(g, x: p.x, z: p.y, slope: 0)
        guard look.surface.y > -0.75 else { return noVerge }
        let light = max(simd_dot(look.colour, SIMD3(0.2126, 0.7152, 0.0722)), 0.01)
        // (Less warm than it is: the photographs over it, and the grass, grey the verge.)
        return SIMD2(light, min(max((look.colour.x / light - 1) / 0.92 * 0.55, -0.2), 1.6))
    }

    /// How bright the verge's gravel is on the road's edge, of what it is beside it.
    static let trodden: Float = 0.7

    /// What a bank's turf multiplies its ground's colour by: a verge's longer grass (theme.json's `verge.grass`), a little deeper.
    private static let bankGrass: String = {
        let g = GroundPhotos.base?.looks[.shoulder]?.verge?.grass ?? [1, 1, 1]
        return "float3(\(g.map { String($0 * 0.83) }.joined(separator: ", ")))"
    }()

    /// The road's outermost 15 cm, close to: ragged, the verge's gravel lying over it. Sets `bkEdge` (the gravel's colour,
    /// and how much of it there is) and `bkPicN`.
    static let edge = """
    float4 bkEdge = float4(0.0);
    {
        float bkTuft = tA.g;
        float2 bkV = _surface.emissionTexcoord;
        float inside = (1.0 - abs(ruv.x)) * \(RouteMap.halfWidth), soft = 0.012 + fwidth(inside);
        float2 ea = dfdx(P.xz), eb = dfdy(P.xz);
        // (By its height too, or a steep bank's tufts would be drawn out down it.)
        float2 bkAt = P.xz * 0.9 + P.y * float2(0.62, 0.66), cg = dfdx(bkAt), ch = dfdy(bkAt);
        float close = 1.0 - smoothstep(12.0, 25.0, dist);
        if (bkV.x > 0.0 && inside < 0.2 + 0.8 * bkFrost && close > 0.0 && kind < 0.5 && rk.y < 0.5) {
            BkRoadPhoto gv = bkRoadPhoto(wRoadC, wRoadN, wRoadPics.look[1], wRoadPics.mean[1].rgb, 1, bkM, bkMx, bkMy, close);
            float chip = wTex.sample(bkS, bkAt, gradient2d(cg, ch)).g;
            bkTuft = mix(tA.g, chip, close);
            // (All of it outside the edge line, whose outer side is 18 cm in.)
            float bite = clamp(0.02 + 0.13 * smoothstep(0.42, 0.72, chip * 0.62 + patch * 0.38) + 0.03 * (bkMean(gv.d) - 1.0) + 0.05 * bkFrost, 0.0, 0.17);
            bkEdge.a = (1.0 - smoothstep(bite - soft, bite + soft, inside)) * close * smoothstep(0.0, 0.05, bkV.x);
            // Where frost breaks the edge it's gone to gravel, a hand to a pace in, and its stones lie loose over the metre inside.
            if (bkFrost > 0.0) {
                float chew = smoothstep(0.47, 0.62, wTex.sample(bkS, float2(ruv.x > 0.0 ? 0.31 : 0.77, ruv.y * 0.05)).a) * 0.75 + (chip - 0.5) * 0.5;
                bkEdge.a = max(bkEdge.a, (1.0 - smoothstep(chew - soft - 0.03, chew + soft + 0.03, inside)) * bkFrost * close * smoothstep(0.0, 0.05, bkV.x));
                float loose = smoothstep(0.56, 0.68, chip * 0.45 + patch * 0.25 + 0.42 * (1.0 - inside / 1.0)) * smoothstep(0.95, 1.2, bkMean(gv.d));
                bkEdge.a = max(bkEdge.a, 0.85 * loose * bkFrost * close * smoothstep(0.0, 0.05, bkV.x));
            }
            // A little darker than the open verge: it's trodden in, and holds the verge's own broad patches.
            float worn = \(trodden) * (1.0 + (wTex.sample(bkS, P.xz * 0.011, gradient2d(ea * 0.011, eb * 0.011)).a - 0.5) * 0.3);
            bkEdge.rgb = max(float3(0.0), worn * bkV.x * float3(1.0 + 0.92 * bkV.y, 1.0 - 0.102 * bkV.y, 1.0 - 1.7 * bkV.y)) * gv.d;
            bkPicN = mix(bkPicN, gv.n, bkEdge.a);
        }
        // A bank down from the edge (its shoulder lies at `RouteDressing.bankTop`, its foot at `bankFoot`): the verge's earth at the top, soon under turf, in
        // the colour of the ground it runs down to (the road's own, dark, is mixed into it up the bank).
        float down = abs(ruv.x) - 1.0;
        if (bkV.x > 0.0 && down > 0.0) {
            // (Its tufts laid on the ground, not down the bank, and sharper than its slant asks: seen across it they'd blur to streaks.)
            float2 bkOn = float2(P.x, P.z) * 0.31;
            float bkBlade = wTex.sample(bkS, P.xz * 0.83, gradient2d(ea * 0.42, eb * 0.42)).r, bkClump = wTex.sample(bkS, bkOn, gradient2d(ea * 0.12, eb * 0.12)).g;
            bkTuft = clamp(0.5 + (bkBlade - 0.5) * 1.5 + (bkClump - 0.5) * 0.7, 0.0, 1.0);
            float turf = smoothstep(0.02, 0.08, down + (bkTuft - 0.5) * 0.06 - (patch - 0.5) * 0.04) * smoothstep(0.06, 0.075, down);
            if (turf > 0.0) {
                float3 earth = mix(max(float3(0.0), bkV.x * float3(1.0 + 0.92 * bkV.y, 1.0 - 0.102 * bkV.y, 1.0 - 1.7 * bkV.y)), bkEdge.rgb, bkEdge.a);
                // (As deep as the longer grass by a verge, in tufts.)
                float3 grass = _surface.diffuse.rgb / clamp(down * \(1 / (RouteDressing.bankTop - 1)), 0.6, 1.0)
                    * \(bankGrass) * (0.6 + 0.8 * bkTuft) * (0.85 + 0.3 * patch);
                bkEdge.rgb = mix(earth, grass, turf);
                bkEdge.a = max(bkEdge.a, turf);
                // (The gravel's bumps are laid out from the road: down a bank they'd be streaks.)
                bkPicN *= 1.0 - turf;
            }
        }
    }
    """

    /// A dry road seen at a low angle shines a little, in the sky's own colours: a low sun's glow runs up it towards you, and
    /// the horizon lies on it far off. By a high sun there's next to none.
    static let lowSun = """
    if (skirt < 0.5 && mapped < 0.5 && wMisc.x < 1.0) {
        float graze = 1.0 - saturate(-dot(V, bkUp));
        graze *= graze; graze *= graze;
        float3 bkR = reflect(V, normalize(mix(bkUp, N, 0.35)));
        float low = pow(saturate(dot(bkR, wSun.xyz)), 18.0) * mix(0.35, 1.0, sunK);
        col += (wGlow.rgb * (low * 0.42) + wHorizon.rgb * 0.05) * (graze * gloss * (0.75 + 0.35 * wear) * (1.0 - wMisc.x) * (1.0 - bkEdge.a));
    }
    """

    // MARK: The painted edge

    /// Added to the edge lines' texture coordinates (metres across the road and along it), so the glow's shader knows them
    /// from everything else that glows.
    static let lineMark: Float = 1000
    /// The same for a line that glows by day too: a map's own (`road.lines`), the grid country's, a tunnel's, an indoor one's.
    static let glowMark: Float = 2000

    /// The glow's shader with the edge lines painted on the road rather than laid on it: by day the stone's grain shows
    /// through the paint (as bright as paint is, or the picture's curve would flatten it) and it has worn away in places; at night it's all but whole, and shines.
    static func glow(_ level: Level) -> String {
        WorldShaders.glowLines
            .replacingOccurrences(of: "#pragma declaration", with: "\(args)#pragma declaration\n\(decl(level))")
            .replacingOccurrences(of: "float bkWorn = 1.0;", with: """
            float bkWorn = 1.0;

            {
                float2 bkM = float2(_surface.diffuseTexcoord.x - (_surface.diffuseTexcoord.x > \((lineMark + glowMark) / 2) ? \(glowMark) : \(lineMark)), _surface.diffuseTexcoord.y);
                float2 bkMx = dfdx(bkM), bkMy = dfdy(bkM);
                float2 bkPx = dfdx(P.xz), bkPy = dfdy(P.xz);
                float close = 1.0 - smoothstep(12.0, 40.0, dist);
                if (abs(bkM.x) < \(RouteMap.halfWidth) && close > 0.0) {
                    float stone = bkMean(bkRoadPhoto(wRoadC, wRoadN, wRoadPics.look[0], wRoadPics.mean[0].rgb, 0, bkM, bkMx, bkMy, 0.0).d);
                    float chip = wTex.sample(bkS, P.xz * 0.43, gradient2d(bkPx * 0.43, bkPy * 0.43)).g;
                    float patch = wTex.sample(bkS, P.xz * 0.019, gradient2d(bkPx * 0.019, bkPy * 0.019)).a;
                    float day = 1.0 - wGlowK.y;
                    float worn = smoothstep(0.50, 0.72, chip * 0.5 + patch * 0.5 + (1.0 - stone) * 0.16) * (0.1 + 0.25 * day);
                    bkWorn = mix(1.0, (0.7 + 0.3 * clamp(stone, 0.0, 1.6)) * (1.0 - worn * 0.7), close);
                    col *= bkWorn * (1.0 - 0.36 * day);
                }
            }
            """)
    }

    // MARK: Installing

    /// Bikar's own looks, or none.
    static let base = MapTheme.bundledBase?.shading.road

    struct Installed: Sendable, Equatable { var size: Int; var bytes: Int }

    /// Puts the pictures on the road's material and its edge lines' (the glow) at `level`: nothing without one, or if any part's picture is missing (the
    /// road keeps its drawn patterns).
    @MainActor @discardableResult
    static func install(_ photos: RoadPhotos? = base, on mats: WorldMaterials, level: Level?) -> Installed? {
        guard let level, let photos, !GraphicsProfile.off("roadphotos"),
              let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        var pics: [(colour: MTLTexture, normal: MTLTexture?, mean: SIMD3<Float>, look: RoadPhotos.Look)] = []
        for part in RoadPhotos.Part.allCases {
            guard let look = photos.looks[part], let image = WorldSurfaces.picture("base", look.texture),
                  let colour = MapTextures.gpu(image, srgb: true) else {
                print("[road pictures] no picture for \(part.rawValue); the roads keep their drawn patterns")
                return nil
            }
            let normal = look.normal.flatMap { WorldSurfaces.picture("base", $0) }.flatMap { MapTextures.gpu($0, srgb: false) }
            pics.append((colour, normal, MapTextures.average(image), look))
        }
        let side = pics.reduce(level.size) { min($0, $1.colour.width) }
        let normalSide = pics.reduce(level.normalSize) { r, p in p.normal.map { min(r, $0.width) } ?? r }
        guard let colours = GroundPhotos.array(device, side, pics.count, srgb: true),
              let normals = GroundPhotos.array(device, normalSide, pics.count, srgb: false),
              let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { return nil }
        for (i, p) in pics.enumerated() {
            GroundPhotos.copy(p.colour, into: colours, slice: i, blit)
            if let n = p.normal { GroundPhotos.copy(n, into: normals, slice: i, blit) } else { GroundPhotos.flat(normals, slice: i, blit: blit, device: device) }
        }
        blit.generateMipmaps(for: colours)
        blit.generateMipmaps(for: normals)
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        let table = pics.map { p in SIMD4(1 / Float(p.look.tile), Float(p.look.contrast), p.normal == nil ? 0 : Float(p.look.bump), p.look.turned ? 1 : 0) }
            + pics.map { SIMD4($0.mean, 0) }
        let c = SCNMaterialProperty(contents: colours), n = SCNMaterialProperty(contents: normals), t = table.withUnsafeBytes { Data($0) }
        for m in [mats.road, mats.glow] {
            m.setValue(c, forKey: "wRoadC")
            m.setValue(n, forKey: "wRoadN")
            m.setValue(t, forKey: "wRoadPics")
        }
        // The verge's colour rides in the road's second texture coordinates (as `GroundPhotos`' numbers do in the ground's),
        // and the glow needs its first: a plain white picture hands each to its shader.
        mats.road.emission.contents = RetroTextures.white
        mats.road.emission.mappingChannel = 1
        // And how its country has worn it, in its third (`country`).
        mats.road.multiply.contents = RetroTextures.white
        mats.road.multiply.mappingChannel = 2
        mats.glow.diffuse.contents = RetroTextures.white
        mats.road.shaderModifiers = [.fragment: WorldShaders.roadShader(level)]
        mats.glow.shaderModifiers = [.geometry: WorldShaders.lineShape, .fragment: glow(level)]
        let bytes = GroundPhotos.bytes(colours) + GroundPhotos.bytes(normals)
        if LaunchFlags.perf { print(String(format: "[road pictures] %d px, %.1f MB on the GPU", side, Double(bytes) / 1_048_576)) }
        return Installed(size: side, bytes: bytes)
    }
}

extension GraphicsProfile {
    /// The roads' pictures: none on Smooth and Balanced.
    var roadPictures: RoadPictures.Level? {
        switch quality {
        case .smooth, .balanced: nil
        case .spectacular: RoadPictures.Level(size: 512, normalSize: 256, reach: SIMD2(120, 220), bumps: SIMD2(30, 60), anisotropy: 8, crisp: 0.75)
        case .ultra: RoadPictures.Level(size: 512, normalSize: 512, reach: SIMD2(160, 280), bumps: SIMD2(50, 90), anisotropy: 12, crisp: 0.8)
        }
    }
}
