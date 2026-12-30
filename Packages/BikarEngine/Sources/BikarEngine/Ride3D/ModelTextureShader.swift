import Foundation
import SceneKit
import UIKit
import BikarCore
import BikarModelKit

/// How the world draws a model's projected textures (materials.json's `"project": "box"`, docs/textures.md,
/// `ModelTextures`): the lit props shader (`WorldShaders.projected`) with this part in it, and a material per look
/// (its picture, normal map, contrast and bump), made once a world, the pictures loaded only when a ride's models name
/// them.
///
/// The faces' texture coordinates are the projection, laid on when the model was read (`BoxProjection`), so the shader
/// only reads the picture: its detail (the picture over its own average, read from its smallest mipmap so both are in
/// one colour space) times the faces' colour, which keeps a material's colour and a copy's tint, as strong as its
/// contrast; close to, on the Spectacular and Ultra settings, its normal map tilts the faces' normal, the tangents
/// worked out from the screen-space slopes of the position and the coordinates (no tangents to store). Hard pixels for
/// pixel art. Nothing here is a look: the pictures and numbers are the materials'.
enum ModelTextureShader {
    /// `wProjC` the picture, `wProjN` its normal map; `wProjK` x contrast, y the bumps' depth (0: none), z pixel art.
    static let args = """
    texture2d<float> wProjC;
    texture2d<float> wProjN;
    float4 wProjK;

    """

    /// Expects `albedo` (the faces' colour), `N` (their normal), `P` and `dist`; sets `albedo` and `N`.
    static let body = """
    {
        float2 puv = _surface.diffuseTexcoord;
        float4 pc = bkMapTex(wProjC, puv, wProjK.z > 0.5, wMisc.z > 0.5);
        float3 pm = wProjC.sample(bkMapLin, float2(0.5), level(16.0)).rgb;
        float pLo = 0.004, pHi = 4.0;
        float3 pd = clamp(pc.rgb / max(pm, float3(pLo)), float3(0.0), float3(pHi));
        albedo *= mix(float3(1.0), pd, wProjK.x);
        if (wProjK.y > 0.0) {
            float3 dp1 = dfdx(P), dp2 = dfdy(P);
            float2 du1 = dfdx(puv), du2 = dfdy(puv);
            // (Only as far as they show.)
            if (dist < 110.0) {
                float3 tn = wProjN.sample(bkMapLinFine, puv, gradient2d(du1, du2)).xyz * 2.0 - 1.0;
                tn.xy *= wProjK.y;
                float3 c1 = cross(dp2, N), c2 = cross(N, dp1);
                // The picture's across (u) and down (v, where DirectX's green points) on the face, each made unit length
                // (a picture laid at a different size each way keeps its bumps the same both ways).
                float3 T = c1 * du1.x + c2 * du2.x;
                float3 B = c1 * du1.y + c2 * du2.y;
                // The frame's handedness: Metal's screen y runs down (GLSL's up), so without this sign every bump would
                // be lit from below.
                float pSide = dot(dp1, c1) < 0.0 ? -1.0 : 1.0;
                T *= pSide; B *= pSide;
                T *= rsqrt(max(dot(T, T), 1e-20));
                B *= rsqrt(max(dot(B, B), 1e-20));
                float3 bent = normalize(T * tn.x + B * tn.y + N * abs(tn.z));
                float pNear = 1.0 - smoothstep(30.0, 110.0, dist);
                N = normalize(mix(N, bent, pNear));
            }
        }
    }
    """

    /// The world's material for a projected texture's slot (`ModelTextures.key`), with `library`'s pictures (a map's,
    /// or `base:`): made once per world (`WorldMaterials.projected`). A picture that can't be drawn leaves the faces in
    /// their colours.
    @MainActor static func material(_ key: String, library: String?, pixelArt: Bool, mats: WorldMaterials) -> SCNMaterial {
        let normals = mats.modelNormals
        return mats.projected(key + "|" + (pixelArt ? "pix" : "lin") + (normals ? "|n" : "")) { m in
            let look = ModelTextures.look(key)
            let blank = SCNMaterialProperty(contents: RetroTextures.white as Any)
            var bump: Float = 0
            // Each picture goes up once a world, whichever looks share it (`WorldMaterials.projectedPicture`). Bikar's own
            // are read for the upload and let go of, as the atlas's are (`WorldSurfaces.picture`): only the GPU's copy
            // stays, and none of the base's decoded budget is held all ride. A map's go through `MapTextures`, its budget.
            let lib = library ?? "base"
            @MainActor func picture(_ name: String, srgb: Bool) -> MTLTexture? {
                mats.projectedPicture(lib + "|" + name + (srgb ? "|srgb" : "|lin")) {
                    WorldSurfaces.picture(lib, name).flatMap { MapTextures.gpu($0, srgb: srgb) }
                }
            }
            if let look, let t = picture(look.texture, srgb: true) {
                m.setValue(SCNMaterialProperty(contents: t), forKey: "wProjC")
                if normals, let n = look.normal, let nt = picture(n, srgb: false) {
                    m.setValue(SCNMaterialProperty(contents: nt), forKey: "wProjN")
                    bump = look.bump
                } else {
                    m.setValue(blank, forKey: "wProjN")
                }
            } else {
                m.setValue(blank, forKey: "wProjC")
                m.setValue(blank, forKey: "wProjN")
            }
            m.set("wProjK", SIMD4(look?.contrast ?? 0, bump, pixelArt ? 1 : 0, 0))
        }
    }

    /// A dressed chunk's faces in projected textures (`RouteDressing.Chunk.texturedGeos`) as nodes, each with its look's
    /// material, throwing the sun's shadow as the props do; its walls in facades (a town's blocks: `TownBlock`) on theirs.
    @MainActor static func nodes(_ c: RouteDressing.Chunk, world: WorldModel, mats: WorldMaterials) -> [SCNNode] {
        nodes(c.texturedGeos.filter { !CityFacades.isFacade($0.key) }, world: world, mats: mats)
            + CityFacades.nodes(c.texturedGeos, world: world, mats: mats, shadow: true)
    }

    /// Baked faces in projected textures, by their slot's key, as nodes (a landmark's cells: `Landmarks.Built.Fine`).
    @MainActor static func nodes(_ geos: [(key: String, box: GeometryBox)], world: WorldModel, mats: WorldMaterials) -> [SCNNode] {
        guard !geos.isEmpty else { return [] }
        let design = world.design
        let library = MapPlacements.library(design)
        let pixelArt = design.theme?.pixelArt ?? false
        return geos.map { $0.box.node(material($0.key, library: library, pixelArt: pixelArt, mats: mats), shadow: true) }
    }
}
