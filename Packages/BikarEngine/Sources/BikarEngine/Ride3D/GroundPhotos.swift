import Foundation
import Metal
import SceneKit
import UIKit
import BikarCore
import BikarModelKit

extension MapTheme {
    /// Ground and building shading share a single theme. Validation checks all
    /// its picture references, even when the caller only needs one section.
    static let bundledBase: MapTheme? = {
        guard let res = Bundle.main.resourceURL else { return nil }
        let url = BaseFolder.book("theme.json", in: res)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let names = Set((try? FileManager.default.contentsOfDirectory(atPath: res.appendingPathComponent(BaseFolder.textures).path)) ?? [])
        let (theme, issues) = MapTheme.read(data, textures: names, path: "Base/theme.json")
        for i in issues { print("[base theme] \(i)") }
        return theme
    }()
}

/// The ground of Bikar's own worlds in photographs, by what it is (theme.json's `ground.kinds`, `BikarCore.GroundKinds`):
/// grass, forest floor, bare soil, a road's shoulder, sand, snow, paving, and rock where it's steep. Base/theme.json
/// gives Bikar's pictures for each; a map's theme may give its own for any kind.
///
/// Where each kind is comes from the country, vertex by vertex: the ground carries two numbers (in its second texture
/// coordinate channel, `WorldModel.groundLook`), how dry it is (snow −1, grass 0, soil ½, sand 1) and how covered (paving
/// −1, a road's shoulder −½, open ground 0, forest floor 1), which blend between vertices as the ground's colours do.
/// The shader turns them into the kinds' weights, adds rock by the ground's steepness, and draws the strongest one or
/// two kinds, meeting where their pictures say (a bright stone in the gravel pokes into the grass before the grass's
/// dark gaps do).
///
/// Each kind is the country's colour (its fields, its turf, its snow; partly the pictures' own where the data says)
/// times its pictures' detail. Its one to three pictures come in patches tens of metres across, and within them the
/// ground is cut by a smooth noise into irregular pieces a few metres across, each showing its picture at an offset and
/// a quarter turn of its own, neighbouring pieces blending where their pictures say (Inigo Quilez's "texture
/// repetition"), so no picture repeats in a grid from the saddle or from high above. Broad patches shade each kind
/// toward its tint. Far off, where the detail has averaged away, the ground is its colours with the broad patches.
///
/// Graphics levels (`GraphicsProfile.groundPhotos`): Smooth keeps the plain ground's grain (nothing here is installed);
/// Balanced draws one picture a pixel, the strongest kind's, without normal maps; Spectacular and Ultra the two
/// strongest kinds, each a blend of two pieces, with their normal maps close in, further out on Ultra. All the kinds'
/// pictures are two texture arrays (colour and normal map), so the ground binds two textures whatever it draws.
enum GroundPhotos {
    /// What a graphics level draws (`GraphicsProfile.groundPhotos`).
    struct Level: Sendable, Equatable {
        /// Two kinds a pixel, each two pieces blended, with normal maps; else one picture a pixel.
        var full: Bool
        /// The colour pictures' side in the array (px); the normal maps' is half of it.
        var size: Int
        /// Metres over which the photographs fade into the ground's colours.
        var reach: SIMD2<Float>
        /// Metres over which the normal maps fade out (full levels).
        var bumps: SIMD2<Float>
        /// The sampler's anisotropic filtering (1 off).
        var anisotropy: Int
        /// How much of a pixel each reading covers (1 all of it): a little under it, the picture is a mipmap's fraction
        /// sharper, for a picture that's drawn below the screen's pixels and brought up to them.
        var crisp: Float = 1
    }

    /// The kinds, in the shader's order (`BikarCore.GroundKinds.Kind`): grass 0 … rock 7.
    static let kinds = BikarCore.GroundKinds.Kind.allCases

    // MARK: The shader

    /// The terrain shader's arguments with the kinds (in place of the ground's texture, blocks, zones and layers, which
    /// a world drawing them never has).
    static func args(_ level: Level) -> String {
        """
        texture2d_array<float> wKindC;
        \(level.full ? "texture2d_array<float> wKindN;" : "")
        BkKinds wKinds;

        """
    }

    /// The numbers (`install`): per kind, per picture and for the whole ground, as float4s (`table`).
    static let structDecl = """
    struct BkKinds {
        // The kinds, then Mars's own rock (8) and soil (9). Per kind: its first picture, how many, one over sixteen times its patches' metres, contrast.
        float4 kind[10];
        // Per kind: own (0–1), bump, tint amount, how soft its broad copies are (`soften`).
        float4 look[10];
        // Per kind: the tint (linear), how much of its contrast is left on a bank.
        float4 tint[10];
        // Per kind: its pictures' average colour by share (linear), 0.
        float4 kmean[10];
        // Per picture: one over its metres, its kind's share up to it (0–1), 0, 0.
        float4 pic[24];
        // Per picture: its average colour (linear), 0.
        float4 mean[24];
        // 0: the photographs fade from, to (m); the normal maps fade from, to. 1: rock from, blend (degrees); normal maps on; Mars's rock on. 2: Mars's
        // soil on; how deep the longer grass by a verge is (m). 3: a country road's verge: its gravel from, to (m past the road's edge), how much of
        // its pictures' own colour, how ragged (m). 4: the longer grass's colour.
        // 5: sheep tracks: one over the metres of height between them, how upright the ground is where they begin and end (cosines), how much they show.
        float4 k[6];
        // Per kind: its colour between its clumps and in them, 0.
        float4 thin[10];
        float4 thick[10];
        // Dunes on open sand: 0: the wind (east, south), one over a dune's length, how much its lee face and crest show (0 none).
        // 1: how steep it is, one over a ripple's length, how steep that is, 0.
        float4 dune[2];
    };
    """

    static func decl(_ level: Level) -> String {
        """
        \(structDecl)
        constexpr sampler bkKS(address::repeat, filter::linear, mip_filter::linear, max_anisotropy(\(max(level.anisotropy, 1))));
        constant float bkKCrisp = \(level.crisp);
        inline float bkKLuma(float3 c) { return c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722; }
        /// The detail of a picture's colour `c`: over its average `m`, kept within reason.
        /// `hue`: how much of the picture's own coolness it keeps where it's cooler than its average (1 all, 0 light alone);
        /// Spectacular and Ultra only.
        inline float3 bkKDetail(float3 c, float3 m, float hue) {
            float lo = 0.004, hi = 4.0;
            float3 d = clamp(c / max(m, float3(lo)), float3(0.0), float3(hi));
            \(level.full ? """
            float light = min(bkKLuma(c) / max(bkKLuma(m), lo), hi);
            d = mix(d, float3(light), (1.0 - hue) * smoothstep(0.0, 0.3, (d.b - d.r) / max(light, 0.05)));
            """ : "")
            return d;
        }
        /// A projection's coordinates (metres) and their screen gradients: `axis` 0 seen from x (z, y), 1 from above (x, z),
        /// 2 from z (x, y).
        inline float2 bkKAxis(float3 p, int axis) { return axis == 0 ? p.zy : (axis == 1 ? p.xz : p.xy); }
        /// Which of a kind's pictures (from `first`, `count` of them) a choice 0–1 picks, by their shares' running totals.
        inline int bkKPick(float u, int first, int count, float4 p0, float4 p1) {
            int s = first;
            if (count > 1 && u > p0.y) { s = first + 1; }
            if (count > 2 && u > p1.y) { s = first + 2; }
            return s;
        }
        /// The quarter turn of the broad copies in piece `id`.
        inline float2x2 bkKBroadTurn(float id) {
            int q = int(fract(sin(id * 91.733) * 24634.6345) * 4.0);
            float2 cs = q == 0 ? float2(1.0, 0.0) : (q == 1 ? float2(0.0, 1.0) : (q == 2 ? float2(-1.0, 0.0) : float2(0.0, -1.0)));
            return float2x2(cs.x, cs.y, -cs.y, cs.x);
        }
        /// The offset of the broad copies in piece `id` (a smoother noise's steps, each a few copies across).
        inline float2 bkKBroadOffset(float id) { float h = fract(sin(id * 27.619) * 43758.5453); return float2(h, fract(h * 47.13)); }
        /// A normal map's bumps (tangent `t`, DirectX's: green down, as Metal reads a picture) on `axis`'s projection, laid
        /// over the ground's normal N ("whiteout"), `bump` deep.
        inline float3 bkKBumps(float3 t, float3 N, int axis, float bump) {
            t.xy *= bump;
            if (axis == 1) { return normalize(float3(t.x + N.x, abs(t.z) * N.y, t.y + N.z)); }
            // The sides aren't mirrored (`bkKAxis`), so a picture's right is the world's +z or +x whichever way the side faces.
            if (axis == 0) { return normalize(float3(abs(t.z) * N.x, t.y + N.y, t.x + N.z)); }
            return normalize(float3(t.x + N.x, t.y + N.y, abs(t.z) * N.z));
        }
        \(level.full ? fullDecl : liteDecl)
        """
    }

    /// Spectacular and Ultra: a kind's pictures on one projection, in two pieces blended (the pieces: `region`'s steps,
    /// each its picture, offset and quarter turn), with their normal map. `d` the detail, `m` the pieces' own colour, `n`
    /// the bumped normal.
    static let fullDecl = """
    struct BkKSample { float3 d; float3 m; float3 n; };
    inline BkKSample bkKSample(texture2d_array<float> C, texture2d_array<float> NM, float3 P, float3 gx3, float3 gy3, int axis,
                               float3 N, float bump, int kind, float region, float choice, int first, int count,
                               float4 p0, float4 p1, float4 p2, float3 m0, float3 m1, float3 m2, float macro, float broad, float soft) {
        float2 base = bkKAxis(P, axis), bgx = bkKAxis(gx3, axis), bgy = bkKAxis(gy3, axis);
        float l = region * 18.0;
        float il = floor(l), f = l - il;
        float3 d[2] = { float3(1.0), float3(1.0) }, m[2] = { m0, m0 }, t[2] = { float3(0.0, 0.0, 1.0), float3(0.0, 0.0, 1.0) };
        // The join is worked out below from `f` moved by a tenth at most, so only within a quarter either side of the
        // middle do both pieces show: elsewhere the other's pictures aren't read.
        int r0 = f > 0.7501 ? 1 : 0, r1 = f < 0.2499 ? 1 : 2;
        for (int r = r0; r < r1; r++) {
            float id = il + float(r);
            float h = fract(sin(id * 12.9898 + float(kind) * 78.233 + float(axis) * 4.37) * 43758.5453);
            // The piece's picture: the kind's patches, and a little of the piece's own chance.
            float u = saturate(choice + (fract(h * 37.7) - 0.5) * 0.3);
            int s = bkKPick(u, first, count, p0, p1);
            int j = s - first;
            float4 p = j == 0 ? p0 : (j == 1 ? p1 : p2);
            m[r] = j == 0 ? m0 : (j == 1 ? m1 : m2);
            // Its quarter turn and offset.
            int q = int(fract(h * 13.37) * 4.0);
            float2 cs = q == 0 ? float2(1.0, 0.0) : (q == 1 ? float2(0.0, 1.0) : (q == 2 ? float2(-1.0, 0.0) : float2(0.0, -1.0)));
            // (A sheer face's beds stay level.)
            if (kind > 9) { cs = float2(1.0, 0.0); }
            float2x2 R = float2x2(cs.x, cs.y, -cs.y, cs.x);
            float2 uv = R * (base * p.x) + float2(fract(h * 71.13), fract(h * 91.7));
            gradient2d g = gradient2d(R * (bgx * (p.x * bkKCrisp)), R * (bgy * (p.x * bkKCrisp)));
            // Gone where a copy is only a few pixels across: its light and dark blotches would show as rows of dots, like
            // cloth. Measured along the axis that's foreshortened least, so ground seen from the saddle keeps its detail.
            float px = 1.0 / max(min(length(bgx * p.x), length(bgy * p.x)), 1e-5);
            float shows = smoothstep(p.w * 0.3333, p.w, px);
            if (shows > 0.0) { d[r] = mix(float3(1.0), bkKDetail(C.sample(bkKS, uv, uint(s), g).rgb, m[r], p.z), shows); }
            if (bump > 0.0) {
                float3 tn = NM.sample(bkKS, uv, uint(s), g).xyz * 2.0 - 1.0;
                // The turned piece's bumps turned back.
                tn.xy = transpose(R) * tn.xy;
                t[r] = tn;
            }
        }
        // Mostly one piece or the other: two unrelated pictures half and half would halve their detail.
        // (Their brightness moves the join only a little: a strong picture's would cut hard shapes along it.)
        float k = r1 == 1 ? 0.0 : (r0 == 1 ? 1.0 : smoothstep(0.35, 0.65, f - clamp(bkKLuma(d[0]) - bkKLuma(d[1]), -0.2, 0.2) * 0.5));
        BkKSample o;
        o.d = mix(d[0], d[1], k);
        o.m = mix(m[0], m[1], k);
        o.n = bump > 0.0 ? bkKBumps(normalize(mix(t[0], t[1], k)), N, axis, bump) : N;
        if (macro > 0.001) {
            // Broad copies of the kind's first picture, about six times as big and turned an odd angle: what reads from
            // 15 m to the photographs' reach, where the close detail has averaged away. They come in pieces of their own,
            // each at an offset and a quarter turn of its own, two neighbouring pieces blended, so they don't line up in a
            // grid either; and they too are gone where they're only a few pixels across.
            float2x2 T = kind > 9 ? float2x2(1.0, 0.0, 0.0, 1.0) : float2x2(0.8, 0.6, -0.6, 0.8);
            float s6 = p0.x * 0.17;
            float2 mb = T * (base * s6);
            float2 mgx = T * (bgx * s6), mgy = T * (bgy * s6);
            float mpx = 1.0 / max(min(length(mgx), length(mgy)), 1e-5);
            // Read no finer than `soft` of a picture, for a picture of things you know the size of (leaves), which six
            // times as big would be a giant's: only its light and dark patches are left.
            mgx *= max(soft / max(length(mgx), 1e-6), bkKCrisp);
            mgy *= max(soft / max(length(mgy), 1e-6), bkKCrisp);
            float ml = broad * 8.0, mi = floor(ml), mf = ml - mi;
            float2x2 Ra = kind > 9 ? T : bkKBroadTurn(mi), Rz = kind > 9 ? T : bkKBroadTurn(mi + 1.0);
            // (Each read only where it shows.)
            float mt = smoothstep(0.3, 0.7, mf), mk = macro * smoothstep(16.0, 48.0, mpx);
            if (mk > 0.0) {
                float3 ma = float3(0.0), mz = float3(0.0);
                if (mt < 1.0) { ma = C.sample(bkKS, Ra * mb + bkKBroadOffset(mi), uint(first), gradient2d(Ra * mgx, Ra * mgy)).rgb; }
                if (mt > 0.0) { mz = C.sample(bkKS, Rz * mb + bkKBroadOffset(mi + 1.0), uint(first), gradient2d(Rz * mgx, Rz * mgy)).rgb; }
                o.d *= mix(float3(1.0), bkKDetail(mix(ma, mz, mt), m0, p0.z), mk);
            }
        }
        return o;
    }
    """

    /// Balanced: one picture, laid flat (or, on rock, from the side the ground faces most), its detail fading out where
    /// the patches change picture.
    static let liteDecl = """
    struct BkKSample { float3 d; float3 m; float3 n; };
    inline BkKSample bkKSample(texture2d_array<float> C, float3 P, float3 gx3, float3 gy3, int axis, float3 N,
                               float choice, int first, int count, float4 p0, float4 p1, float4 p2, float3 m0, float3 m1, float3 m2,
                               float dist, float broad, float soft, bool level) {
        if (dist > 25.0) {
            // Further off, the kind's first picture in broad copies (six times as big, turned an odd angle) in place of
            // the close one: still one picture a pixel. Each piece of them (the smooth noise's steps) at an offset of its
            // own, the detail fading out where one piece meets the next.
            float2x2 T = level ? float2x2(1.0, 0.0, 0.0, 1.0) : float2x2(0.8, 0.6, -0.6, 0.8);
            float s6 = p0.x * 0.17;
            float ml = broad * 8.0, mi = floor(ml), mf = ml - mi;
            // (No finer than `soft` of a picture, as the full levels'.)
            float2 mgx = T * (bkKAxis(gx3, axis) * s6), mgy = T * (bkKAxis(gy3, axis) * s6);
            mgx *= max(soft / max(length(mgx), 1e-6), 1.0);
            mgy *= max(soft / max(length(mgy), 1e-6), 1.0);
            float3 mc = C.sample(bkKS, T * (bkKAxis(P, axis) * s6) + bkKBroadOffset(mi), uint(first), gradient2d(mgx, mgy)).rgb;
            BkKSample f;
            f.m = m0;
            f.d = mix(float3(1.0), bkKDetail(mc, m0, p0.z), 0.55 * smoothstep(25.0, 35.0, dist) * saturate(min(mf, 1.0 - mf) * 6.0));
            f.n = N;
            return f;
        }
        int s = bkKPick(choice, first, count, p0, p1);
        int j = s - first;
        float4 p = j == 0 ? p0 : (j == 1 ? p1 : p2);
        // How far the choice is from the next picture's threshold: the detail fades out there, so the change shows as
        // a soft band of the ground's colour rather than a line.
        float edge = 1.0;
        if (count > 1) { edge = min(edge, abs(choice - p0.y) * 12.0); }
        if (count > 2) { edge = min(edge, abs(choice - p1.y) * 12.0); }
        float2 uv = bkKAxis(P, axis) * p.x;
        gradient2d g = gradient2d(bkKAxis(gx3, axis) * p.x, bkKAxis(gy3, axis) * p.x);
        BkKSample o;
        o.m = j == 0 ? m0 : (j == 1 ? m1 : m2);
        o.d = mix(float3(1.0), bkKDetail(C.sample(bkKS, uv, uint(s), g).rgb, o.m, p.z), saturate(edge) * (1.0 - smoothstep(18.0, 25.0, dist)));
        o.n = N;
        return o;
    }
    """

    /// One kind's colour (`bkCol<x>`), the brightness of its detail (`bkH<x>`) and normal (`bkN<x>`), for the kind in
    /// `bkK<x>`.
    static func kindCode(_ x: String, full: Bool) -> String {
        let sample: (String, String) -> String = { axis, out in
            full ? """
                BkKSample \(out) = bkKSample(wKindC, wKindN, P, bkGx, bkGy, \(axis), N, bkBump * lk.y, crag ? 17 : k, bkRegion, choice, first, count,
                                           wKinds.pic[i0], wKinds.pic[i1], wKinds.pic[i2], wKinds.mean[i0].rgb, wKinds.mean[i1].rgb, wKinds.mean[i2].rgb,
                                           k == 7 || k == 8 ? bkMacro * 0.6 : bkMacro, bkBroad, lk.w);
                """ : """
                BkKSample \(out) = bkKSample(wKindC, P, bkGx, bkGy, \(axis), N, choice, first, count,
                                           wKinds.pic[i0], wKinds.pic[i1], wKinds.pic[i2], wKinds.mean[i0].rgb, wKinds.mean[i1].rgb, wKinds.mean[i2].rgb,
                                           dist, bkBroad, lk.w, crag);
                """
        }
        return """
        {
            int k = bkK\(x);
            float4 kd = wKinds.kind[k];
            float4 lk = wKinds.look[k];
            // The kind's patches: which of its pictures (b), and where it's tinted (a).
            float4 pn = wTex.sample(bkS, P.xz * kd.z + float2(0.37, 0.61) * float(k), gradient2d(bkGx.xz * kd.z, bkGy.xz * kd.z));
            float3 tint = mix(float3(1.0), wKinds.tint[k].rgb, lk.z * smoothstep(0.3, 0.7, pn.a));
            float3 own = wKinds.kmean[k].rgb;
            float3 d = float3(1.0);
            bkN\(x) = N;
            int first = int(kd.x), count = int(kd.y);
            if (bkNear > 0.001 && count > 0) {
                float choice = saturate((pn.b - 0.5) * 2.5 + 0.5);
                // A sheer face of rock takes the picture kept for one (`GroundKinds.Look.sheer`), its line ragged and the detail
                // fading out either side of it. No more is read than for the others.
                bool crag = false;
                float line = 1.0;
                if (k == 7 && wKinds.k[2].z > 0.5) {
                    float sheer = smoothstep(wKinds.k[2].w - 9.0, wKinds.k[2].w + 9.0, acos(clamp(bkGround.y, 0.0, 1.0)) * 57.29578 + (pn.a - 0.5) * 22.0);
                    crag = sheer > 0.5;
                    line = smoothstep(0.0, 0.35, abs(sheer - 0.5));
                    if (crag) { first = int(wKinds.k[2].z) - 1; count = 1; }
                }
                int i0 = first, i1 = first + min(1, count - 1), i2 = first + min(2, count - 1);
                if (k == 7 || k == 8) {
                    // Rock: from the two sides of a box round the point that it faces most (biplanar), the third's
                    // share taken from both, so neither side's edge shows.
                    float3 an = abs(bkGround);
                    int a0 = an.x > an.y ? (an.x > an.z ? 0 : 2) : (an.y > an.z ? 1 : 2);
                    int a2 = an.x < an.y ? (an.x < an.z ? 0 : 2) : (an.y < an.z ? 1 : 2);
                    int a1 = 3 - a0 - a2;
                    float w2 = pow(an[a2], 8.0);
                    float w0 = pow(an[a0], 8.0) - w2, w1 = pow(an[a1], 8.0) - w2;
                    w0 /= max(w0 + w1, 1e-5);
                    \(full ? sample("a0", "s0") + "\n" + sample("a1", "s1") + """

                    d = mix(float3(1.0), s0.d * w0 + s1.d * (1.0 - w0), line);
                    if (!crag) { own = mix(own, s0.m * w0 + s1.m * (1.0 - w0), bkOwnNear); }
                    bkN\(x) = normalize(s0.n * w0 + s1.n * (1.0 - w0));
                    """ : sample("a0", "s0") + """

                    d = mix(float3(1.0), s0.d, saturate((w0 - 0.5) * 6.0) * line);
                    if (!crag) { own = mix(own, s0.m, bkOwnNear); }
                    """)
                } else {
                    // Grass, a wood's floor and soil, on a bank steeper than half upright, from the side it faces: laid from above they'd
                    // smear down it. One picture is read either way, its detail gone where the two meet.
                    float3 an = abs(bkGround);
                    float side = max(an.x, an.z);
                    int ax = k < 3 && side > an.y ? (an.x > an.z ? 0 : 2) : 1;
                    \(sample("ax", "s0"))
                    d = k < 3 ? mix(float3(1.0), s0.d, smoothstep(0.0, 0.07, abs(side - an.y))) : s0.d;
                    own = mix(own, s0.m, bkOwnNear);
                    bkN\(x) = s0.n;
                }
                // (A strong contrast stops short of black in a picture's own darkest gaps.)
                float deepest = 0.12;
                float kept = mix(wKinds.tint[k].w, 1.0, smoothstep(0.88, 0.98, bkUpright));
                d = max(mix(float3(1.0), d, kd.w * bkNear * kept), float3(deepest));
            }
            // The kind's clumps, and by a verge the longer grass.
            tint *= mix(wKinds.thin[k].rgb, wKinds.thick[k].rgb, bkClump);
            if (k == 0) { tint *= mix(float3(1.0), wKinds.k[4].rgb, bkLong); }
            \(full ? """
            // Sheep tracks: level lines worn across a steep pasture, wandering, here and there, gone before they're finer than a pixel.
            if (k == 0 && wKinds.k[5].w > 0.0) {
                float high = P.y * wKinds.k[5].x + (bkMid - 0.5) * 1.7 + (bkBroken.b - 0.5) * 2.2;
                float seen = length(float2(bkGx.y, bkGy.y)) * wKinds.k[5].x;
                float worn = 1.0 - smoothstep(0.10, 0.24 + seen, abs(fract(high) - 0.5));
                float steep = smoothstep(wKinds.k[5].y, mix(wKinds.k[5].y, wKinds.k[5].z, 0.3), bkUpright) * (1.0 - smoothstep(mix(wKinds.k[5].y, wKinds.k[5].z, 0.7), wKinds.k[5].z, bkUpright));
                tint *= mix(float3(1.0), wKinds.thick[0].rgb, worn * steep * smoothstep(0.42, 0.58, bkBroken.a) * (1.0 - smoothstep(0.12, 0.4, seen)) * wKinds.k[5].w);
            }
            """ : "")
            bkCol\(x) = mix(albedo, own, k == 3 ? max(lk.x, bkVerge * wKinds.k[3].z) : lk.x) * d * tint;
            bkH\(x) = bkKLuma(d);
        }
        """
    }

    /// Which country's ground this is, where the shaders draw it their own way, from the ground's first number
    /// (`WorldModel.groundLook`'s `surface.x`, −1 to 1): 4 is added to it on Mars, 4 taken off in the grid country. One
    /// either side, so the ground between Earth's and either is never taken for the other. Sets `bkOnMars`, `bkOnGrid`
    /// and `bkDry` (the number itself; between two countries, the nearest it can be).
    static let country = """
    float bkGreen = smoothstep(0.24, 0.42, (_surface.diffuse.g - _surface.diffuse.b) / max(_surface.diffuse.g, 0.004));
    float bkOnMars = step(2.0, _surface.emissionTexcoord.x), bkOnGrid = step(_surface.emissionTexcoord.x, -2.0);
    float bkDry = bkOnMars > 0.5 ? clamp(_surface.emissionTexcoord.x - 4.0, 0.0, 1.0)
        : (bkOnGrid > 0.5 ? 0.5 : clamp(_surface.emissionTexcoord.x, -1.0, 1.0));
    """

    /// Expects `albedo` (the country's colour), `N`, `P`, `dist`; sets `albedo` and `N`.
    static func body(_ level: Level) -> String {
        """
        {
            // Every derivative before any branch.
            float3 bkGx = dfdx(P), bkGy = dfdy(P);
            float bkUpright = N.y;
            bkGround = N;
            // The clumps every kind's colours come in, a few metres across and ten or so, and the noise a verge's line wanders by.
            float4 bkBroken = wTex.sample(bkS, P.xz * 0.011);
            \(level.full ? "float bkMid = wTex.sample(bkS, float2(P.x * 0.036 + P.z * 0.027, P.z * 0.036 - P.x * 0.027) + 0.43).a;" : "float bkMid = bkBroken.g * 0.5 + 0.25;")
            // The kinds' weights: from the ground's two numbers (how dry, how covered), and rock where it's steep.
            float bkW[8];
            {
                float dry = bkDry, cover = _surface.emissionTexcoord.y;
                float snow = saturate(-dry), grass = saturate(1.0 - max(-dry, 2.0 * dry));
                float soil = saturate(1.0 - abs(2.0 * dry - 1.0)), sand = saturate(2.0 * dry - 1.0);
                float pave = saturate(-2.0 * cover - 1.0), shoulder = saturate(1.0 - abs(2.0 * cover + 1.0)), wood = saturate(cover);
                // (Halfway from snow to rock is neither grass nor a wood's floor: nothing grey is.)
                grass *= bkGreen;
                bkW[0] = grass * saturate(1.0 - pave - shoulder - wood);
                bkW[1] = grass * wood;
                bkW[2] = soil * saturate(1.0 - pave - shoulder);
                bkW[3] = (grass + soil) * shoulder;
                bkW[4] = sand * (1.0 - pave);
                bkW[5] = snow * (1.0 - pave);
                bkW[6] = pave;
                float steep = acos(clamp(bkGround.y, 0.0, 1.0)) * 57.29578;
                // (Its line ragged: a bank's triangles, each steeper than the next, would show as a row of teeth.)
                float rock = smoothstep(wKinds.k[1].x - wKinds.k[1].y, wKinds.k[1].x + wKinds.k[1].y, steep + (bkMid + bkBroken.a - 1.0) * 14.0);
                for (int i = 0; i < 7; i++) { bkW[i] *= 1.0 - rock; }
                bkW[7] = rock;
            }
            // (Laid from above, so they fade on steep ground, where they'd smear down it.)
            float bkClump = mix(0.5, smoothstep(0.36, 0.64, bkMid * 0.6 + bkBroken.a * 0.4), smoothstep(0.5, 0.8, N.y));
            // A country road's verge, by how far the ground is past the road's edge (`GroundPhotos.packed`): gravel, its line
            // ragged, then longer grass.
            float bkOut = (_surface.diffuse.a - 0.5) * 32.0 - 6.0;
            float bkVerge = 0.0, bkLong = 0.0;
            if (bkOut < 9.0) {
                float bkRag = bkOut + (bkMid - 0.5) * 4.0 * wKinds.k[3].w;
                bkVerge = 1.0 - smoothstep(wKinds.k[3].x, wKinds.k[3].y, bkRag);
                for (int i = 0; i < 7; i++) { bkW[i] *= 1.0 - bkVerge; }
                bkW[3] += bkVerge * (1.0 - bkW[7]);
                bkLong = (1.0 - bkVerge) * (1.0 - smoothstep(wKinds.k[3].y, wKinds.k[3].y + max(wKinds.k[2].y, 0.01), bkRag));
            }
            // The strongest two kinds, each counted above the third, so neither changes where it shows.
            int bkK1 = 0, bkK2 = 0;
            float bkB1 = -1.0, bkB2 = -1.0, bkB3 = 0.0;
            for (int i = 0; i < 8; i++) {
                float v = bkW[i];
                if (v > bkB1) { bkB3 = max(bkB2, 0.0); bkB2 = bkB1; bkK2 = bkK1; bkB1 = v; bkK1 = i; }
                else if (v > bkB2) { bkB3 = max(bkB2, 0.0); bkB2 = v; bkK2 = i; }
                else if (v > bkB3) { bkB3 = v; }
            }
            // Mars's own rock and soil, on its ground, where the look gives them.
            if (bkOnMars > 0.5) {
                if (wKinds.k[1].w > 0.5) { if (bkK1 == 7) { bkK1 = 8; } else if (bkK2 == 7) { bkK2 = 8; } }
                if (wKinds.k[2].x > 0.5) { if (bkK1 == 2) { bkK1 = 9; } else if (bkK2 == 2) { bkK2 = 9; } }
            }
            float bkE1 = bkB1 - bkB3, bkE2 = max(bkB2 - bkB3, 0.0);
            float bkNear = 1.0 - smoothstep(wKinds.k[0].x, wKinds.k[0].y, dist);
            // How much a piece's own picture's colour shows, rather than its kind's average: close to only, so where the
            // pieces change picture further off, the colour doesn't jump.
            float bkOwnNear = 1.0 - smoothstep(20.0, 60.0, dist);
            float bkBump = (1.0 - smoothstep(wKinds.k[0].z, wKinds.k[0].w, dist)) * wKinds.k[1].z;
            // How strongly the broad copies show (full levels): from where the close detail starts to average away.
            float bkMacro = smoothstep(8.0, 30.0, dist) * 0.55;
            // The pieces the ground is cut into (a smooth noise's steps), and the broad copies' (a smoother one's): only
            // where the photographs reach, with the derivatives worked out above.
            float bkBroad = 0.0, bkRegion = 0.0;
            if (bkNear > 0.001) {
                bkBroad = wTex.sample(bkS, P.xz * 0.0025 + 0.71, gradient2d(bkGx.xz * 0.0025, bkGy.xz * 0.0025)).b;
                \(level.full ? "bkRegion = wTex.sample(bkS, P.xz * 0.004 + 0.13, gradient2d(bkGx.xz * 0.004, bkGy.xz * 0.004)).a;" : "")
            }
            float3 bkCol1 = albedo, bkCol2 = albedo, bkN1 = N, bkN2 = N;
            float bkH1 = 1.0, bkH2 = 1.0;
            \(level.full ? kindCode("1", full: true) : kindCode("1", full: false))
            float3 bkMade = bkCol1, bkNrm = bkN1;
            \(level.full ? """
            // The two kinds meet where their pictures say: the brighter detail of each reaches into the other. The second
            // is left out where even its brightest detail (twice its weight) wouldn't reach through the first.
            float s1 = bkE1 * (1.0 + (bkH1 - 1.0) * 0.6);
            if (bkE2 > 0.002 && bkE2 * 2.0 > s1 * 0.4286) {
                \(kindCode("2", full: true))
                float s2 = bkE2 * (1.0 + (bkH2 - 1.0) * 0.6);
                float t = smoothstep(0.3, 0.7, s2 / max(s1 + s2, 1e-5));
                bkMade = mix(bkCol1, bkCol2, t);
                bkNrm = normalize(mix(bkN1, bkN2, t));
            }
            """ : """
            // One kind a pixel: its detail fades out where the next kind is as strong, so their meeting is a soft band.
            bkMade = mix(albedo, bkCol1, saturate(bkE1 * 3.0 + (1.0 - bkNear)));
            """)
            // Dunes: long low waves the wind has heaped, their crests wandering and dying away: a gentle face up the wind, a
            // short steep one in its shade, a pale crest between, and ripples a stride apart across them. Only their light:
            // the ground keeps its shape.
            float bkDune = saturate((bkW[4] - 0.3) * 3.5) * saturate(bkOut * 0.3);
            // (The sand by the road is flat: a lee face there would be a dark smear beside the tarmac.)
            float bkHeaped = smoothstep(2.0, 9.0, bkOut);
            if (wKinds.dune[0].w > 0.0 && bkDune > 0.01 && dist < 420.0) {
                float2 wind = wKinds.dune[0].xy;
                float4 dn = wTex.sample(bkS, P.xz * 0.0043 + 0.29, gradient2d(bkGx.xz * 0.0043, bkGy.xz * 0.0043));
                float along = dot(P.xz, wind) + (dn.b - 0.5) * 26.0 + (bkBroken.b - 0.5) * 2.0;
                float seen = max(length(bkGx.xz), length(bkGy.xz));
                float ph = along * wKinds.dune[0].z, f = fract(ph);
                float swell = bkDune * bkHeaped * smoothstep(0.26, 0.5, dn.g * 0.55 + bkBroken.g * 0.45) * (1.0 - smoothstep(0.12, 0.45, seen * wKinds.dune[0].z));
                float soft = clamp(seen * wKinds.dune[0].z, 0.012, 0.2);
                // Up the wind's side for three quarters of it, down the lee in the rest.
                float lee = smoothstep(0.74 - soft, 0.74 + soft, f) * (1.0 - smoothstep(0.93, 1.0, f));
                float crest = smoothstep(0.5, 0.73, f) * (1.0 - smoothstep(0.74 - soft, 0.74 + soft, f));
                float tilt = (lee * 2.6 - 0.6 * smoothstep(0.0, 0.3, f) * (1.0 - lee) * (1.0 - smoothstep(0.93, 1.0, f))) * wKinds.dune[1].x * swell;
                float shown = wKinds.dune[0].w * swell;
                // (Their own gentle wander: the dunes' bends stretched them into streaks.)
                float rf = (dot(P.xz, wind) + (dn.b - 0.5) * 5.0 + (bkMid - 0.5) * 1.2) * wKinds.dune[1].y;
                float rip = sin(rf * 6.2831853) + 0.35 * sin(rf * 12.566371 + 1.1);
                float ripples = bkDune * (1.0 - smoothstep(0.12, 0.4, seen * wKinds.dune[1].y)) * (1.0 - 0.8 * lee) * smoothstep(0.2, 0.45, bkBroken.a) * mix(0.8, 1.0, bkHeaped);
                bkMade *= (1.0 - 0.34 * shown * lee) * (1.0 + 0.13 * shown * crest) * (1.0 + 0.09 * wKinds.dune[0].w * ripples * rip);
                tilt += ripples * wKinds.dune[1].z * cos(rf * 6.2831853);
                bkNrm = normalize(bkNrm + float3(wind.x, 0.0, wind.y) * tilt);
            }
            albedo = bkMade * (1.0 + (bkBroken.a - 0.5) * 0.3);
            N = bkNrm;
        }
        """
    }

    // MARK: Installing

    /// What was installed: pictures, their arrays' sides and the GPU bytes they take.
    struct Installed: Sendable {
        var pictures: Int
        var size: Int
        var normalSize: Int
        var bytes: Int
        /// Whether they draw the country roads' verges (the shoulder's `verge`).
        var verges = false
    }

    static let base = MapTheme.bundledBase?.ground.kinds

    /// Each kind drawn, its look, and the library its pictures are read from (`base` for Bikar's own).
    typealias Plan = [(kind: BikarCore.GroundKinds.Kind, look: BikarCore.GroundKinds.Look, library: String)]
    /// Mars's own looks (`GroundKinds.mars`), after the kinds in the table: its rock, then its soil.
    static let marsKinds = BikarCore.GroundKinds.marsKinds

    /// Bikar's own kinds alone (a world whose map gives none).
    static var basePlan: Plan { (base?.looks ?? [:]).sorted { $0.key.index < $1.key.index }.map { ($0.key, $0.value, "base") } }

    /// Whether the world's ground is the country's own: no blocks, texture, layers or zones' ground from its map.
    static func plainGround(_ w: WorldModel) -> Bool {
        let theme = w.design.theme
        return w.blocks == nil && !w.groundTextured && theme?.ground.layers == nil
            && !(theme?.zones.contains { $0.look.ground.texture != nil || $0.look.ground.color != nil } ?? false)
    }

    /// Mars's own looks for this world (`GroundKinds.mars`), the map's over Bikar's: none where no Mars is ridden.
    static func marsPlan(_ w: WorldModel) -> Plan {
        guard w.plan.biomes.contains(.mars) else { return [] }
        let design = w.design
        let own = design.theme?.ground.kinds, library = MapPlacements.library(design)
        var out: Plan = []
        for k in marsKinds {
            if let look = own?.mars[k], let library { out.append((k, look, library)) } else if let look = base?.mars[k] { out.append((k, look, "base")) }
        }
        return out
    }

    /// The kinds this world draws: none on a ground of blocks, or one with a texture, layers or zones' ground of its
    /// own; else the map's kinds over Bikar's (`base`), and for each picture the library it's read from.
    static func plan(_ w: WorldModel) -> Plan? {
        guard plainGround(w) else { return nil }
        let design = w.design
        let own = design.theme?.ground.kinds
        if own?.none == true { return nil }
        let kinds = (own ?? BikarCore.GroundKinds()).over(base)
        let library = MapPlacements.library(design)
        var out: [(BikarCore.GroundKinds.Kind, BikarCore.GroundKinds.Look, String)] = []
        for k in kinds.order() {
            guard let look = kinds.looks[k] else { continue }
            let fromMap = own?.looks[k] != nil
            guard let lib = fromMap ? library : "base" else { continue }
            out.append((k, look, lib))
        }
        return out.isEmpty ? nil : out
    }

    /// Puts the world's kinds on the terrain material, at `level` (nil, or a world that draws none: nothing, and the
    /// terrain keeps its plain shader). Every world calls it once (`TerrainStreamer.init`), before any ground is shown.
    @MainActor @discardableResult
    static func install(_ w: WorldModel, _ mats: WorldMaterials, level: Level?) -> Installed? {
        guard let level, !GraphicsProfile.off("groundphotos"), let plan = plan(w) else {
            if LaunchFlags.perf { print("[ground kinds] none: level \(level == nil ? "off" : "on"), plan \(plan(w) == nil ? "none" : "some")") }
            // No photographs, but where only part of the ride is in the grid country its lines still need to know where.
            if plainGround(w), w.plan.biomes.contains(.grid), w.plan.biomes != [.grid] { markCountries(mats) }
            return nil
        }
        let out = install(plan, mats, level: level, mars: marsPlan(w), crags: w.city == nil)
        if out == nil, LaunchFlags.perf { print("[ground kinds] \(plan.count) kinds planned, but their pictures didn't install") }
        return out
    }

    /// Puts `plan`'s kinds on the terrain material at `level`. `crags`: steep ground is rock; not in a city, whose steep
    /// ground is a river's or a canal's bank.
    @MainActor @discardableResult
    static func install(_ plan: Plan, _ mats: WorldMaterials, level: Level, mars: Plan = [], crags: Bool = true) -> Installed? {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        let start = Date()
        // Each picture's colour and normal map, read and put on the GPU one by one, then copied into the arrays.
        struct Pic { var colour: MTLTexture; var normal: MTLTexture?; var mean: SIMD3<Float>; var tile: Float; var share: Float }
        var pics: [[Pic]] = Array(repeating: [], count: kinds.count + marsKinds.count)
        // Mars's are left out if the table hasn't room for their pictures too.
        let over = (plan + mars).map { min($0.look.pictures.count, BikarCore.GroundKinds.mostPictures) }.reduce(0, +) > BikarCore.GroundKinds.mostInAll
        // Each look by its row in the table: the kinds, then Mars's own.
        let rows = plan.map { (row: $0.kind.index, kind: $0.kind, look: $0.look, library: $0.library) }
            + (over ? [] : mars).compactMap { m in marsKinds.firstIndex(of: m.kind).map { (row: kinds.count + $0, kind: m.kind, look: m.look, library: m.library) } }
        for (row, kind, look, library) in rows {
            for p in look.pictures.prefix(BikarCore.GroundKinds.mostPictures) {
                guard let image = picture(library, p.texture), let colour = MapTextures.gpu(image, srgb: true) else {
                    print("[ground kinds] \(library): \(p.texture) didn't load; \(kind.rawValue) draws without it")
                    continue
                }
                let normal = level.full ? p.normal.flatMap { picture(library, $0) }.flatMap { MapTextures.gpu($0, srgb: false) } : nil
                pics[row].append(Pic(colour: colour, normal: normal, mean: MapTextures.average(image), tile: Float(p.tile),
                                            share: Float(p.share)))
            }
        }
        // A sheer face's picture: the rock's own, or Base's; one of the rock's own already is read where it is.
        let rock = crags ? plan.first { $0.kind == .rock } : nil
        let sheer: (picture: BikarCore.GroundKinds.Picture, from: Double, library: String)? = rock.flatMap { r in
            if let p = r.look.sheer { return (p, r.look.sheerFrom, r.library) }
            return base?.looks[.rock].flatMap { b in b.sheer.map { ($0, b.sheerFrom, "base") } }
        }
        let rockRow = BikarCore.GroundKinds.Kind.rock.index
        let held = sheer.flatMap { s in rock!.library == s.library ? rock!.look.pictures.firstIndex { $0.texture == s.picture.texture && $0.tile == s.picture.tile } : nil }
        var wall: Pic?
        if let s = sheer, held == nil, pics.reduce(0, { $0 + $1.count }) < BikarCore.GroundKinds.mostInAll,
           let image = picture(s.library, s.picture.texture), let colour = MapTextures.gpu(image, srgb: true) {
            wall = Pic(colour: colour, normal: level.full ? s.picture.normal.flatMap { picture(s.library, $0) }.flatMap { MapTextures.gpu($0, srgb: false) } : nil,
                       mean: MapTextures.average(image), tile: Float(s.picture.tile), share: 1)
        }
        let all = pics.flatMap { $0 } + (wall.map { [$0] } ?? [])
        guard !all.isEmpty else { return nil }
        // The arrays' sides: the level's, or the smallest picture's if one is smaller (each copied from its mipmap of
        // that side).
        let side = all.reduce(level.size) { min($0, $1.colour.width, $1.colour.height) }
        let normalSide = all.reduce(level.size / 2) { r, p in p.normal.map { min(r, $0.width, $0.height) } ?? r }
        guard let colour = array(device, side, all.count, srgb: true) else { return nil }
        let normals = level.full ? array(device, normalSide, all.count, srgb: false) : nil
        guard let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { return nil }
        var table = [SIMD4<Float>](repeating: .zero, count: tableSize)
        for k in 0..<(kinds.count + marsKinds.count) {
            let clumps = rows.first { $0.row == k }?.look.clumps
            table[thinRow + k] = SIMD4(clumps.map { numbers($0.thin) } ?? .one, 0)
            table[thickRow + k] = SIMD4(clumps.map { numbers($0.thick) } ?? .one, 0)
        }
        var slice = 0
        for (k, list) in pics.enumerated() {
            guard let look = rows.first(where: { $0.row == k })?.look else {
                // A kind with no pictures draws plain.
                table[kindRow + k] = .zero
                continue
            }
            let shares = list.map(\.share).reduce(0, +)
            var running: Float = 0
            var mean = SIMD3<Float>.zero
            for p in list {
                copy(p.colour, into: colour, slice: slice, blit)
                if let normals {
                    if let n = p.normal { copy(n, into: normals, slice: slice, blit) }
                    else { flat(normals, slice: slice, blit: blit, device: device) }
                }
                running += p.share
                // Rock's detail goes sooner: a cliff stands facing you, its copies row on row, and would look woven.
                let rocky = k == BikarCore.GroundKinds.Kind.rock.index || k == kinds.count
                table[picRow + slice] = SIMD4(1 / max(p.tile, 0.25), shares > 0 ? running / shares : 1,
                                              rocky ? hue(p.mean) : 1, rocky ? 120 : 30)
                table[meanRow + slice] = SIMD4(p.mean, 0)
                mean += p.mean * (shares > 0 ? p.share / shares : 1 / Float(list.count))
                slice += 1
            }
            table[kindRow + k] = SIMD4(Float(slice - list.count), Float(list.count), 1 / (16 * Float(max(look.patches, 2))), Float(look.contrast))
            table[lookRow + k] = SIMD4(Float(look.own), Float(look.bump), look.tint == nil ? 0 : Float(look.tintAmount), Float(look.soften))
            table[tintRow + k] = SIMD4(look.tint.map { Atmosphere.lin($0) } ?? .one, Float(look.banks))
            table[meanKindRow + k] = SIMD4(mean, 0)
        }
        if let p = wall {
            copy(p.colour, into: colour, slice: slice, blit)
            if let normals {
                if let n = p.normal { copy(n, into: normals, slice: slice, blit) } else { flat(normals, slice: slice, blit: blit, device: device) }
            }
            table[picRow + slice] = SIMD4(1 / max(p.tile, 0.25), 1, hue(p.mean), 120)
            table[meanRow + slice] = SIMD4(p.mean, 0)
        }
        // (One more than its slice: 0 is none.)
        let sheerSlice: Int = wall != nil ? slice + 1 : held.map { $0 < pics[rockRow].count ? Int(table[kindRow + rockRow].x) + $0 + 1 : 0 } ?? 0
        blit.generateMipmaps(for: colour)
        if let normals { blit.generateMipmaps(for: normals) }
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        table[globalRow] = SIMD4(level.reach.x, level.reach.y, level.bumps.x, level.bumps.y)
        // Rock: from its steepness, or never without pictures or crags.
        table[globalRow + 1] = SIMD4(rock.map { Float($0.look.from) } ?? 90, rock.map { Float($0.look.blend) } ?? 1, normals == nil ? 0 : 1, pics[kinds.count].isEmpty ? 0 : 1)
        let verge = pics[BikarCore.GroundKinds.Kind.shoulder.index].isEmpty ? nil : plan.first { $0.kind == .shoulder }?.look.verge
        table[globalRow + 2] = SIMD4(pics[kinds.count + 1].isEmpty ? 0 : 1, Float(verge?.reach ?? 0), Float(sheerSlice), Float(sheer?.from ?? 90))
        if let v = verge {
            table[globalRow + 3] = SIMD4(Float(v.from), Float(v.to), Float(v.own), Float(v.ragged))
            table[globalRow + 4] = SIMD4(numbers(v.grass), 0)
        }
        if let t = plan.first(where: { $0.kind == .grass })?.look.tracks {
            // (The steeper end's cosine first: it's the smaller.)
            table[globalRow + 5] = SIMD4(1 / Float(t.every), cos(Float(t.to) * .pi / 180), cos(Float(t.from) * .pi / 180), Float(t.amount))
        }
        if let d = plan.first(where: { $0.kind == .sand })?.look.dunes {
            let a = Float(d.wind) * .pi / 180
            table[duneRow] = SIMD4(sin(a), -cos(a), 1 / Float(d.length), Float(d.shade))
            table[duneRow + 1] = SIMD4(Float(d.steep), 1 / Float(d.ripples), Float(d.steep) * 0.7, 0)
        }

        let m = mats.terrain
        // The ground's two numbers ride in the second texture coordinate channel, which SceneKit hands the shader as the
        // emission's (a plain white picture: the shader with the kinds adds no emission).
        m.emission.contents = RetroTextures.white
        m.emission.mappingChannel = 1
        m.setValue(SCNMaterialProperty(contents: colour), forKey: "wKindC")
        if level.full { m.setValue(SCNMaterialProperty(contents: normals ?? colour), forKey: "wKindN") }
        m.setValue(table.withUnsafeBytes { Data($0) }, forKey: "wKinds")
        m.shaderModifiers = [.fragment: WorldShaders.terrainKinds(level)]
        let bytes = bytes(colour) + (normals.map(bytes) ?? 0)
        if LaunchFlags.perf {
            print(String(format: "[ground kinds] %d pictures, %d px (normal maps %d px), %.1f MB on the GPU, %.0f ms", all.count, side,
                         normals == nil ? 0 : normalSide, Double(bytes) / 1_048_576, Date().timeIntervalSince(start) * 1000))
        }
        return Installed(pictures: all.count, size: side, normalSize: normals == nil ? 0 : normalSide, bytes: bytes, verges: verge != nil)
    }

    /// The plain ground's shader with the countries' marks read (`country`), and its second texture coordinates handed to
    /// it, as `install` does for the photographs.
    @MainActor static func markCountries(_ mats: WorldMaterials) {
        mats.terrain.emission.contents = RetroTextures.white
        mats.terrain.emission.mappingChannel = 1
        mats.terrain.shaderModifiers = [.fragment: WorldShaders.markedTerrain]
    }

    /// How much of its coolness a rock's picture of average colour `mean` keeps (`bkKDetail`): a grey one all, a strongly
    /// coloured one little, for over an orange average its few grey streaks would come out blue.
    static func hue(_ mean: SIMD3<Float>) -> Float { mean.min() / max(mean.max(), 0.001) }

    // The table's rows (float4s), as `BkKinds` lays them out.
    static let kindRow = 0, lookRow = 10, tintRow = 20, meanKindRow = 30, picRow = 40, meanRow = 64, globalRow = 88, thinRow = 94, thickRow = 104, duneRow = 114
    static let tableSize = 116

    private static func numbers(_ v: [Double]) -> SIMD3<Float> { v.count == 3 ? SIMD3(Float(v[0]), Float(v[1]), Float(v[2])) : .one }

    /// How far past a country road's edge the ground is (`WorldModel.vergeOut`, metres), as the ground's alpha carries it to
    /// the shader's verge: ½ from 6 m inside the edge to 1 from 10 m outside, and 1 where there's no such verge. (The colour
    /// is put in divided by it, as SceneKit multiplies it back.)
    static func packed(_ out: Float?) -> Float { 0.5 + 0.5 * (min(max(out ?? 10, -6), 10) + 6) / 16 }

    /// A picture of `library` (`base` for Bikar's own), decoded: Bikar's for the upload only, as the models' are
    /// (`WorldSurfaces.picture`: not kept, so none of the base's decoded budget; the arrays hold it); a map's through
    /// `MapTextures`, within its budget, as its ground's pictures always are.
    private static func picture(_ library: String, _ name: String) -> CGImage? {
        library == "base" ? WorldSurfaces.picture(library, MapTextures.basePrefix + name) : MapTextures.image(library, name, ground: true)
    }

    /// An empty array of `count` square pictures `side` px, mipmapped: colour (sRGB, so the shader reads linear colour
    /// and the mipmaps are made in linear) or a normal map's numbers.
    static func array(_ device: MTLDevice, _ side: Int, _ count: Int, srgb: Bool) -> MTLTexture? {
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray
        d.pixelFormat = srgb ? .rgba8Unorm_srgb : .rgba8Unorm
        d.width = side
        d.height = side
        d.arrayLength = count
        d.mipmapLevelCount = Int(log2(Double(side))) + 1
        d.usage = .shaderRead
        d.storageMode = .private
        return device.makeTexture(descriptor: d)
    }

    /// Picture `t`'s mipmap of `a`'s side, as `a`'s `slice`.
    static func copy(_ t: MTLTexture, into a: MTLTexture, slice: Int, _ blit: MTLBlitCommandEncoder) {
        guard let lv = (0..<t.mipmapLevelCount).first(where: { max(t.width >> $0, 1) == a.width }) else { return }
        blit.copy(from: t, sourceSlice: 0, sourceLevel: lv, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: a.width, height: a.height, depth: 1), to: a, destinationSlice: slice,
                  destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
    }

    /// A flat normal map (straight up) in `slice`, for a picture without one: copied from a buffer of its numbers.
    static func flat(_ a: MTLTexture, slice: Int, blit: MTLBlitCommandEncoder, device: MTLDevice) {
        let n = a.width * a.height
        let up = [UInt32](repeating: 0xFFFF_8080, count: n)
        guard let buffer = up.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: n * 4) }) else { return }
        blit.copy(from: buffer, sourceOffset: 0, sourceBytesPerRow: a.width * 4, sourceBytesPerImage: n * 4,
                  sourceSize: MTLSize(width: a.width, height: a.height, depth: 1), to: a, destinationSlice: slice,
                  destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
    }

    /// The GPU bytes an array takes, with its mipmaps.
    static func bytes(_ t: MTLTexture) -> Int {
        (0..<t.mipmapLevelCount).reduce(0) { $0 + max(t.width >> $1, 1) * max(t.height >> $1, 1) * 4 } * t.arrayLength
    }
}

extension BikarCore.GroundKinds.Kind {
    /// Its place in the shader's order.
    var index: Int { Self.allCases.firstIndex(of: self)! }
}

extension BikarCore.GroundKinds {
    /// The kinds in the shader's order.
    func order() -> [Kind] { Kind.allCases }
}
