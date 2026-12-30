import Foundation
import BikarModelKit

/// The lit shader's building materials (`BuildMat`, the houses' looks: `HouseStyles`): kept apart from the rest of `WorldShaders` and joined to
/// the lit (props) shader only, where `litShader` splices in these three pieces.
///
/// A surface whose texture coordinate has v below −15.5 is built of something (`BuildMat.uv`): upright faces take the
/// material in u, sloping and flat ones the material in v. The material's tile of `wBuild` (`BuildingAtlas`) is laid
/// over it in world metres, across the face (level, along its eaves) and up it, so courses run level and bricks are
/// the same size everywhere; its level of detail is worked out from the unwrapped coordinate, so the repeat's seam
/// never picks the smallest mip, and it fades back to the plain colour far off, where the tile would only shimmer. On
/// Spectacular and Ultra a wall seen along the street is read several times along each pixel's strip of it (`bkTaps`,
/// WorldSurfaces), so its courses stay sharp down the street.
///
/// A material with a photograph (Base/theme.json's `shading.build`: `BuildPhotoAtlas`) takes it instead of the drawn
/// pattern: its tile of `wBuildC` laid on the same way (across the face and down it, as the picture reads), as its detail
/// over its own average colour times the house's colour, with its normal map's bumps (`wBuildN`) where they're drawn
/// (`wBuildK.x`), and the weather's fading and streaks where it has any (`weather`, w of its mean), fading back to the house's colour far off as the pattern does.
extension WorldShaders {
    static let vernacularArgs = "texture2d<float> wBuild;\ntexture2d<float> wBuildC;\ntexture2d<float> wBuildN;\nfloat4 wBuildK;\n"

    static var vernacularDecl: String {
        func row(_ v: SIMD4<Float>) -> String { "float4(\(v.x), \(v.y), \(v.z), \(v.w))" }
        let all = BuildMat.allCases
        return """
        constant float4 bkVMat[16] = { \(all.map { row($0.shading.0) }.joined(separator: ", ")) };
        constant float4 bkVJoint[16] = { \(all.map { row($0.shading.1) }.joined(separator: ", ")) };
        constant float4 bkVAcc[16] = { \(all.map { row($0.shading.2) }.joined(separator: ", ")) };
        constant float4 bkVPhoto[16] = { \(BuildPhotoAtlas.table.photo.map(row).joined(separator: ", ")) };
        constant float4 bkVMean[16] = { \(BuildPhotoAtlas.table.mean.map(row).joined(separator: ", ")) };
        """
    }

    /// Expects `albedo`, `N`, `P`, `dist`; leaves `bkMat` (−1 for anything not built of a material) for the grain after it.
    static let vernacular = """
    float bkMat = -1.0;
    {
        float2 vuv = _surface.diffuseTexcoord;
        if (vuv.y < -15.5) {
            float id = clamp(abs(N.y) < 0.45 ? floor(vuv.x) : floor(-vuv.y - 16.0), 0.0, 15.0);
            bkMat = id;
            int mi = int(id);
            float4 mt = bkVMat[mi];
            float4 mj = bkVJoint[mi];
            float4 ma = bkVAcc[mi];
            // Across the face (level) and up it: up the wall, or up the roof's slope.
            float3 tz = float3(-N.z, 0.0, N.x);
            float tl = length(tz);
            float2 q = P.xz;
            if (tl > 0.2) { tz /= tl; q = float2(dot(P, tz), dot(P, cross(tz, N))); }
            float seed = fract(vuv.x);
            float4 ph = bkVPhoto[mi];
            if (ph.y > 0.0) {
                // Its photograph: across the face (to the right as you face it) and down it, as the picture reads; on
                // the level, east and south.
                float3 bT = float3(1.0, 0.0, 0.0), bD = float3(0.0, 0.0, 1.0);
                if (tl > 0.2) { bT = -tz; bD = -cross(tz, N); }
                float2 pq = float2(dot(P, bT), dot(P, bD)) / ph.y + seed * float2(7.31, 3.17);
                float2 pgx = dfdx(pq), pgy = dfdy(pq);
                BkTaps tp = bkTaps(pgx, pgy, 240.0, wMisc.z > 0.5 ? 4.0 : 1.0);
                float plod = tp.lod;
                float pfade = (1.0 - smoothstep(80.0, 190.0, dist)) * (1.0 - smoothstep(2.7, 3.7, plod));
                if (pfade > 0.0) {
                    float2 pcell = float2(float(mi % 4), float(mi / 4));
                    float2 puv = (pcell * 256.0 + 8.0 + fract(pq) * 240.0) * (1.0 / 1024.0);
                    float plv = clamp(plod, 0.0, 3.0);
                    float3 pc = float3(0.0);
                    for (int j = 0; j < tp.n; j++) {
                        pc += wBuildC.sample(bkS, (pcell * 256.0 + 8.0 + fract(pq + bkTap(tp, j)) * 240.0) * (1.0 / 1024.0), level(plv)).rgb;
                    }
                    pc /= float(tp.n);
                    float3 pm = bkVMean[mi].rgb;
                    // The picture over its own average: its light and shade, and (by chroma) its colours' differences.
                    float lim = 4.0;
                    float3 pd = clamp(pc / (pm + 0.004), float3(0.0), float3(lim));
                    float pl = (0.2126 * pc.r + 0.7152 * pc.g + 0.0722 * pc.b) / (0.2126 * pm.r + 0.7152 * pm.g + 0.0722 * pm.b + 0.004);
                    pd = mix(float3(clamp(pl, 0.0, lim)), pd, ph.z);
                    float3 c = albedo * mix(float3(1.0), pd, ph.x);
                    float big = wTex.sample(bkS, q * 0.09 + seed * 5.0).a;
                    c *= 0.93 + 0.14 * big;
                    float worn = bkVMean[mi].w;
                    if (wBuildK.x > 0.5 && worn > 0.0) {
                        // Weather: broad patches the sun has faded, and streaks where the rain runs down.
                        float sun = smoothstep(0.42, 0.68, wTex.sample(bkS, q * 0.031 + seed * 9.0).a);
                        float rain = smoothstep(0.50, 0.74, wTex.sample(bkS, float2(q.x * 0.17, q.y * 0.017) + seed * 3.0).a);
                        float grey = (c.r + c.g + c.b) / 3.0;
                        c = mix(c, mix(float3(grey), c, 0.62) * 1.14, sun * worn);
                        c *= 1.0 - 0.30 * rain * worn;
                    }
                    albedo = mix(albedo, max(c, float3(0.0)), pfade);
                    if (wBuildK.x > 0.5 && ph.w > 0.0 && dist < 140.0) {
                        float3 tn = wBuildN.sample(bkS, puv, level(plv)).xyz * 2.0 - 1.0;
                        tn.xy *= ph.w * pfade * (1.0 - smoothstep(90.0, 140.0, dist));
                        N = normalize(bT * tn.x + bD * tn.y + N * max(tn.z, 0.05));
                    }
                }
            } else {
            float2 tq = q / mt.y + seed * float2(7.31, 3.17);
            float2 gx = dfdx(tq), gy = dfdy(tq);
            BkTaps tp = bkTaps(gx, gy, 240.0, wMisc.z > 0.5 ? 4.0 : 1.0);
            float lod = tp.lod;
            float fade = (1.0 - smoothstep(80.0, 190.0, dist)) * (1.0 - smoothstep(2.7, 3.7, lod));
            if (fade > 0.0) {
                float2 cell = float2(fmod(mt.x, 4.0), floor(mt.x * 0.25));
                float4 tx = float4(0.0);
                for (int j = 0; j < tp.n; j++) {
                    tx += wBuild.sample(bkS, (cell * 256.0 + 8.0 + fract(tq + bkTap(tp, j)) * 240.0) * (1.0 / 1024.0), level(clamp(lod, 0.0, 3.0)));
                }
                tx /= float(tp.n);
                float3 base = albedo;
                float g = tx.g - 0.5;
                // Each brick or stone a little lighter or darker, warmer or cooler.
                float3 unit = base * (1.0 + g * mt.z * 2.0) * mix(float3(1.0), float3(1.08, 0.96, 0.86), g * mj.z * 2.0);
                float shade = 1.0 + (tx.r - 0.5) * 2.0 * mt.w;
                float3 acc = ma.w > 0.5 ? base * ma.rgb : ma.rgb;
                float3 c = mix(unit, acc, tx.a * mj.y) * shade;
                float3 jc = mj.x >= 0.0 ? mix(base, float3(0.56, 0.53, 0.46), mj.x) : base * (1.0 + mj.x);
                c = mix(c, jc * (0.75 + 0.25 * shade), tx.b);
                // Weathering across the whole wall, so a long one doesn't show its repeat.
                float big = wTex.sample(bkS, q * 0.09 + seed * 5.0).a;
                c *= 0.93 + 0.14 * big;
                albedo = mix(albedo, max(c, float3(0.0)), fade);
            }
            }
        }
    }
    """
}
