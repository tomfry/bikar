import Foundation
import MetalKit
import SceneKit
import UIKit
import BikarCore
import BikarModelKit

/// The ground drawn in photographs by steepness (theme.json's `ground.layers`, `GroundLayer`): the terrain shader's
/// part (`args`, `decl`, `body`, put into `WorldShaders.litShader`'s smooth shader) and the textures and numbers it
/// reads (`install`). Off unless a map's theme names layers: then the layers take the place of the ground's grain and
/// its own texture.
///
/// The level layer lies flat, its copies broken up by a second copy turned a quarter and scaled, mixed in by the broad
/// mottle, so its tiles don't line up into a grid. The steeper ones are laid on from the three sides (triplanar), so a
/// cliff shows its rock. Each layer's normal map tilts the ground's normal (a "whiteout" blend), close to; further off
/// the ground keeps its own. The layers meet where their pictures say: a rock's bright tops reach down into the scree
/// before its cracks do.
///
/// Its line in BikarTests/Fixtures/look-allowance.json is no look of Bikar's: the 9 "colours" are the shader's maths
/// (the detail's clamp, 0.004 and 4, the macro patches' 0.4 and 2, and the luminance weights). The upload of a map's
/// layer pictures, and their average, are `MapTextures.gpu` and `average` (their 3 "pictures" are counted there). The
/// layers' look is the map's own theme.json and textures/.
enum GroundLayers {
    /// Each layer's colour and normal map; `wLayerK` x on, z and w where the normal maps fade out (metres); the
    /// matrices' columns are the layers: `wLayerA` one over the metres a copy covers, from (degrees), blend (degrees),
    /// own (1); `wLayerB` the own colour (linear), contrast; `wLayerM` the picture's average colour (linear), bump (0
    /// without a normal map).
    static let args = """
    texture2d<float> wLayerC0;
    texture2d<float> wLayerC1;
    texture2d<float> wLayerC2;
    texture2d<float> wLayerN0;
    texture2d<float> wLayerN1;
    texture2d<float> wLayerN2;
    float4 wLayerK;
    float4x4 wLayerA;
    float4x4 wLayerB;
    float4x4 wLayerM;

    """

    static let decl = """
    /// A layer's picture's average colour: its smallest mipmap, read as its samples are.
    inline float3 bkMean(texture2d<float> t) { return t.sample(bkMapLin, float2(0.5), level(16.0)).rgb; }
    inline float3 bkLayerColour(float3 c, float3 m, float4 b, float own, float3 country) {
        float3 d = clamp(c / max(m, float3(0.004)), float3(0.0), float3(4.0));
        d = mix(float3(1.0), d, b.w);
        return (own > 0.5 ? b.rgb : country) * d;
    }
    inline float4 bkTri(texture2d<float> t, float3 P, float3 w, float k) {
        return t.sample(bkMapLin, P.zy * k) * w.x + t.sample(bkMapLin, P.xz * k) * w.y + t.sample(bkMapLin, P.xy * k) * w.z;
    }
    /// A normal map laid on from the three sides (DirectX's: green down, as Metal reads a picture), blended into N. The
    /// sides aren't mirrored: a picture's right is the world's +z or +x whichever way the side faces.
    inline float3 bkTriN(texture2d<float> t, float3 P, float3 N, float3 w, float k, float s) {
        float3 tx = t.sample(bkMapLin, P.zy * k).xyz * 2.0 - 1.0;
        float3 ty = t.sample(bkMapLin, P.xz * k).xyz * 2.0 - 1.0;
        float3 tz = t.sample(bkMapLin, P.xy * k).xyz * 2.0 - 1.0;
        tx.xy *= s; ty.xy *= s; tz.xy *= s;
        tx = float3(tx.xy + N.zy, abs(tx.z) * N.x);
        ty = float3(ty.xy + N.xz, abs(ty.z) * N.y);
        tz = float3(tz.xy + N.xy, abs(tz.z) * N.z);
        return normalize(tx.zyx * w.x + ty.xzy * w.y + tz.xyz * w.z);
    }
    inline float bkLuma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }
    """

    /// Expects `albedo` (the country's colour), `N`, `P`, `dist`; sets `albedo` and `N`.
    static let body = """
    {
        float steep = acos(clamp(N.y, 0.0, 1.0)) * 57.29578;
        float3 tw = pow(abs(N), float3(4.0));
        tw /= max(tw.x + tw.y + tw.z, 1e-4);
        float near = 1.0 - smoothstep(wLayerK.z, wLayerK.w, dist);
        float mottle = wTex.sample(bkS, P.xz * 0.011).a;
        float mixK = smoothstep(0.38, 0.62, wTex.sample(bkS, P.xz * 0.0045 + 0.21).a);
        float2 u0 = P.xz * wLayerA[0].x;
        float2 u0b = float2(u0.y, -u0.x) * 0.79 + 0.31;
        float4 c0 = mix(wLayerC0.sample(bkMapLin, u0), wLayerC0.sample(bkMapLin, u0b), mixK);
        float3 m0 = bkMean(wLayerC0);
        // Patches a few copies across (the same picture, 6.3 times as big): what reads from 20 to 200 m, where the
        // close detail has averaged away.
        float3 cMacro = wLayerC0.sample(bkMapLin, u0 * 0.159 + 0.53).rgb / max(m0, float3(0.004));
        c0.rgb *= mix(float3(1.0), clamp(cMacro, float3(0.4), float3(2.0)), 0.55);
        float3 col = bkLayerColour(c0.rgb, m0, wLayerB[0], wLayerA[0].w, albedo);
        float3 nrm = N;
        if (wLayerM[0].w > 0.0) {
            float3 ta = wLayerN0.sample(bkMapLin, u0).xyz * 2.0 - 1.0;
            float3 tb = wLayerN0.sample(bkMapLin, u0b).xyz * 2.0 - 1.0;
            // The turned copy's bumps turned back.
            tb = float3(-tb.y, tb.x, tb.z);
            float3 t = mix(ta, tb, mixK);
            t.xy *= wLayerM[0].w;
            nrm = normalize(float3(t.x + N.x, abs(t.z) * N.y, t.y + N.z));
        }
        if (wLayerK.y > 1.5) {
            float4 c1 = bkTri(wLayerC1, P, tw, wLayerA[1].x);
            float3 m1 = bkMean(wLayerC1);
            float e1 = (bkLuma(c1.rgb / max(m1, float3(0.004))) - 1.0) * wLayerA[1].z * 0.8;
            float k1 = smoothstep(wLayerA[1].y - wLayerA[1].z, wLayerA[1].y + wLayerA[1].z, steep + e1);
            col = mix(col, bkLayerColour(c1.rgb, m1, wLayerB[1], wLayerA[1].w, albedo), k1);
            if (wLayerM[1].w > 0.0) { nrm = normalize(mix(nrm, bkTriN(wLayerN1, P, N, tw, wLayerA[1].x, wLayerM[1].w), k1)); }
            else { nrm = normalize(mix(nrm, N, k1)); }
        }
        if (wLayerK.y > 2.5) {
            float4 c2 = bkTri(wLayerC2, P, tw, wLayerA[2].x);
            float3 m2 = bkMean(wLayerC2);
            float e2 = (bkLuma(c2.rgb / max(m2, float3(0.004))) - 1.0) * wLayerA[2].z * 0.8;
            float k2 = smoothstep(wLayerA[2].y - wLayerA[2].z, wLayerA[2].y + wLayerA[2].z, steep + e2);
            col = mix(col, bkLayerColour(c2.rgb, m2, wLayerB[2], wLayerA[2].w, albedo), k2);
            if (wLayerM[2].w > 0.0) { nrm = normalize(mix(nrm, bkTriN(wLayerN2, P, N, tw, wLayerA[2].x, wLayerM[2].w), k2)); }
            else { nrm = normalize(mix(nrm, N, k2)); }
        }
        albedo = col * (1.0 + (mottle - 0.5) * 0.3);
        N = normalize(mix(N, nrm, near));
    }
    """

    /// Puts the theme's layers on the terrain only when this map has them.
    @MainActor static func install(_ w: WorldModel, _ mats: WorldMaterials) {
        let design = w.design
        guard w.blocks == nil, let theme = design.theme, let layers = theme.ground.layers, !layers.isEmpty,
              let library = MapPlacements.library(design) else { return }
        mats.useMapGround()
        let m = mats.terrain
        var a = simd_float4x4(0), b = simd_float4x4(0), mean = simd_float4x4(0)
        var count = 0
        for l in layers.prefix(GroundLayer.most) {
            guard let image = MapTextures.image(library, l.texture, ground: true), let tex = texture(image, srgb: true) else {
                print("[ground layers] \(library): \(l.texture) didn't load; the layers from it on are left off")
                break
            }
            let i = count
            m.setValue(SCNMaterialProperty(contents: tex), forKey: "wLayerC\(i)")
            if LaunchFlags.perf { print("[ground layers] \(l.texture): \(tex.width) px, format \(tex.pixelFormat.rawValue), \(tex.mipmapLevelCount) levels") }
            let avg = average(image)
            var bump: Float = 0
            if let n = l.normal, let nimage = MapTextures.image(library, n, ground: true), let ntex = texture(nimage, srgb: false) {
                m.setValue(SCNMaterialProperty(contents: ntex), forKey: "wLayerN\(i)")
                bump = Float(l.bump)
            }
            let own = l.color.map(linear) ?? avg
            a[i] = SIMD4(1 / Float(max(l.tile, 0.25)), Float(l.from), Float(l.blend), l.own ? 1 : 0)
            b[i] = SIMD4(own, Float(l.contrast))
            mean[i] = SIMD4(avg, bump)
            count += 1
        }
        guard count > 0 else { return }
        m.set("wLayerA", a)
        m.set("wLayerB", b)
        m.set("wLayerM", mean)
        m.set("wLayerK", SIMD4(1, Float(count), 120, 420))
    }

    /// A layer's picture on the GPU, mipmapped (`MapTextures.gpu`: a colour as sRGB, a normal map as its numbers).
    @MainActor private static func texture(_ image: CGImage, srgb: Bool) -> MTLTexture? { MapTextures.gpu(image, srgb: srgb) }

    /// The picture's average colour, linear: what it fades to far off.
    static func average(_ image: CGImage) -> SIMD3<Float> { MapTextures.average(image) }

    private static func linear(_ rgb: UInt32) -> SIMD3<Float> {
        SIMD3(MapTextures.toLinear(UInt8((rgb >> 16) & 0xFF)), MapTextures.toLinear(UInt8((rgb >> 8) & 0xFF)), MapTextures.toLinear(UInt8(rgb & 0xFF)))
    }
}
