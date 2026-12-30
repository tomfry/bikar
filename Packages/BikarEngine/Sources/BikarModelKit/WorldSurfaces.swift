import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd
import BikarCore

/// World projections (materials.json's `"project": "world"`, docs/textures.md): a picture laid on as the faces are
/// drawn, in the world's metres, for the faces a picture can't be laid on when the model is read: a tree's trunk, whose
/// `vt` carry its corners' weights in the wind (`sway`), and whatever the game copies by the thousand into its shared
/// meshes (the ground's trees and rocks, `PropKit`; the crowd, posed in `RouteDressing.crowdPose`).
///
/// - **When a model is read** (`ModelLibrary.convert`), each such face's vertex colour says in its alpha which of the
///   world's looks it takes (`alpha(_:)`): Bikar's own in places 0–15, the ride's map's in 16–31. Nothing else about the
///   face changes, so it goes wherever the model's faces go: merged into a tile, posed in the crowd, swaying in a chunk.
///   A far or distant version is drawn in its colours.
/// - **The world's lit and foliage shaders** (`WorldShaders.litShader`) lay the look's picture on those faces (`body`,
///   `decl`): across each face, level, and up it, a flat face from above, in metres, as `VernacularShader` lays a
///   building's courses (its frame, mip-safe seams and fade, copied here: that file is the houses'). The picture's
///   detail multiplies the faces' colour, so a tint (a spectator's shirt) keeps its colour; close to, on the Spectacular
///   and Ultra settings, its normal map bends the faces' normal. What sways or bobs is laid where it stands at rest, so
///   bark and cloth move with the tree and the spectator rather than sliding over them.
/// - **The pictures** are one atlas a world (`Atlas`): each look's picture in a cell of 256 px (one copy in 240 px,
///   and 8 px of the copies round it, so its mipmaps down to the fourth have no seams), stored as its detail (each
///   pixel over the picture's average, a quarter of it: 64 is the plain colour, and nothing up to four times as bright
///   is clipped, so the detail averages to the plain colour), its normal map in the rows under the pictures.
///   Its numbers (`params`) are a texel a place in a small float texture.
///
/// The look itself is data: the pictures in `Base/textures` (or a map's), the numbers in a materials.json.
public enum WorldSurfaces {
    /// Places in the world's table: Bikar's own looks in the first `perLibrary`, the ride's map's in the next.
    public static let perLibrary = ModelMaterials.worldLooksLimit
    static let places = 2 * perLibrary
    /// A cell of the atlas, a copy of the picture in it, and the gutter round the copy.
    static let cell = 256, copy = 240, gutter = 8
    /// The atlas's cells across.
    static let across = 4

    /// The vertex colour's alpha that names place `place` (an alpha of 1 names none): a 128th each from a quarter, the
    /// middle of its own, so the GPU's interpolation never tips it into the next. SceneKit hands the shader the colour
    /// times its alpha: the shader divides it out again (`body`), so the face keeps its colour whether the look is drawn
    /// or not.
    static func alpha(_ place: Int) -> Float { 0.25 + (Float(place) + 0.5) / 128 }

    /// The alpha of a face under cover, where no sun comes (a tunnel's wall, a gallery's inside): it names no place, and the
    /// props' shader gives it none of the light it gives faces turned from the sun (`WorldShaders.lighting`).
    public static let covered: Float = 0.75
    /// The same for what's built into a hillside (an avalanche gallery), which by a high sun takes less of the sky's blue than
    /// the country does (theme.json's `shading.shade.hillside`): its faces under its roof, and those out in the open.
    public static let roofed: Float = 0.7, hewn: Float = 0.8

    /// The alpha of a face that shines (materials.json's `roughness`, its `metal`): from 0.96 up for lacquer, glass and
    /// anything else that isn't metal, from 0.915 for metal, the roughness over it. 1 (a plain face) from `dull` up. The
    /// props' shader divides it out again and lays the sun and the sky on the face (`WorldShaders.gloss`).
    public static func shine(_ m: ModelMaterials.Material?) -> Float {
        guard let m, m.glow == 0, let r = m.roughness, r < dull else { return 1 }
        return (m.metal ? metalFrom : shineFrom) + max(r, 0) / dull * shineSpan
    }
    /// The roughness nothing shines from.
    public static let dull: Float = 0.8
    public static let metalFrom: Float = 0.915, shineFrom: Float = 0.96, shineSpan: Float = 0.035

    /// Whether an alpha is a shine's (`shine`), and its roughness and metal.
    public static func shine(alpha a: Float) -> (roughness: Float, metal: Bool)? {
        guard a > 0.905, a < 0.999 else { return nil }
        let metal = a < (metalFrom + shineSpan + shineFrom) / 2
        return ((a - (metal ? metalFrom : shineFrom)) / shineSpan * dull, metal)
    }

    /// The place a vertex colour's alpha names, nil for none (`alpha`).
    public static func place(alpha a: Float) -> Int? { a < 0.5 && a >= 0.25 ? Int((a - 0.25) * 128) : nil }

    /// The place a material of `library` takes, nil for one that isn't laid in the world or is past its library's
    /// places. `materials` is that library's materials.json.
    public static func place(_ material: ModelMaterials.Material, in materials: ModelMaterials, library: String) -> Int? {
        guard let l = look(material), let i = looks(materials).firstIndex(of: l) else { return nil }
        return (library == "base" ? 0 : perLibrary) + i
    }

    /// A material's world look, nil for any other.
    static func look(_ m: ModelMaterials.Material) -> ModelMaterials.WorldLook? {
        guard let p = m.project, p.space == .world, let t = m.texture else { return nil }
        return ModelMaterials.WorldLook(texture: t, normal: p.normal, tile: p.tile, contrast: p.contrast, bump: p.bump)
    }

    /// A library's looks in their places (at most `perLibrary`), worked out once for each materials.json read.
    public static func looks(_ materials: ModelMaterials) -> [ModelMaterials.WorldLook] {
        if let hit = cache.withLock({ c in c.first { $0.materials == materials }?.looks }) { return hit }
        let made = Array(materials.worldLooks.prefix(perLibrary))
        cache.withLock { c in
            c.append((materials, made))
            if c.count > 8 { c.removeFirst() }
        }
        return made
    }

    private static let cache = LockedBox<[(materials: ModelMaterials, looks: [ModelMaterials.WorldLook])]>([])

    // MARK: The atlas

    /// The world's pictures in one texture's bytes (`rgba8Unorm`, rows top down), and each place's numbers.
    public struct Atlas {
        public var width: Int
        public var height: Int
        var bytes: [UInt8]
        /// The rows of cells holding pictures; their normal maps are the same number of rows under them, if `normals`.
        public var rows: Int
        public var normals: Bool
        /// Each place's numbers (`decl`'s `bkSurfLay`, a texel each in `wSurfP`): one over the metres a copy covers
        /// across and up, the picture's strength, and its cell × 4 + its bumps' depth. Zero for a place without a look.
        public var params: [SIMD4<Float>]
        /// The places that have a look.
        public var filled: Int
    }

    /// One place's look and pictures: its colour picture and normal map decoded (any size; drawn into its cell), nil
    /// where a picture can't be read (that look stays in its colours).
    public struct Source {
        var place: Int
        var look: ModelMaterials.WorldLook
        var picture: CGImage?
        var normal: CGImage?

        public init(place: Int, look: ModelMaterials.WorldLook, picture: CGImage?, normal: CGImage?) {
            self.place = place
            self.look = look
            self.picture = picture
            self.normal = normal
        }
    }

    /// Lays the pictures into an atlas: one cell for each different picture (and normal map), its params for each
    /// place. Nil when no look has a picture.
    public static func atlas(_ sources: [Source], normals: Bool) -> Atlas? {
        var cells: [(picture: CGImage, normal: CGImage?)] = []
        var cellOf: [String: Int] = [:]
        var params = Array(repeating: SIMD4<Float>.zero, count: places)
        var filled = 0
        for s in sources where s.place >= 0 && s.place < places {
            guard let picture = s.picture else { continue }
            let key = s.look.texture + "|" + (normals ? s.look.normal ?? "" : "")
            let c = cellOf[key] ?? {
                cells.append((picture, normals ? s.normal : nil))
                cellOf[key] = cells.count - 1
                return cells.count - 1
            }()
            let bump: Float = normals && s.normal != nil ? min(max(s.look.bump, 0), 3) : 0
            params[s.place] = SIMD4(1 / s.look.tile.x, 1 / s.look.tile.y, s.look.contrast, Float(c) * 4 + bump)
            filled += 1
        }
        guard !cells.isEmpty else { return nil }
        let rows = (cells.count + across - 1) / across
        let width = across * cell, height = rows * cell * (normals ? 2 : 1)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        // Detail 1 (64) for an unfilled cell, a flat normal (128, 128, 255) for a missing normal map.
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let normal = i >= width * rows * cell * 4
            bytes[i] = normal ? 128 : 64; bytes[i + 1] = normal ? 128 : 64; bytes[i + 2] = normal ? 255 : 64; bytes[i + 3] = 255
        }
        for (i, c) in cells.enumerated() {
            let x0 = (i % across) * cell, y0 = (i / across) * cell
            if let detail = detail(c.picture) { paint(detail, into: &bytes, width: width, x0: x0, y0: y0) }
            // A cell without a normal map keeps its gutter's flat normal; its places are told they have no bumps.
            if normals, let n = c.normal.flatMap(pixels) { paint(n, into: &bytes, width: width, x0: x0, y0: y0 + rows * cell) }
        }
        return Atlas(width: width, height: height, bytes: bytes, rows: rows, normals: normals, params: params, filled: filled)
    }

    /// A copy (`copy` px square) into the cell at `x0`, `y0`, and the copies round it into its gutter.
    private static func paint(_ px: [UInt8], into bytes: inout [UInt8], width: Int, x0: Int, y0: Int) {
        for y in 0..<cell {
            let sy = ((y - gutter) % copy + copy) % copy
            for x in 0..<cell {
                let sx = ((x - gutter) % copy + copy) % copy
                let s = (sy * copy + sx) * 4, d = ((y0 + y) * width + x0 + x) * 4
                bytes[d] = px[s]; bytes[d + 1] = px[s + 1]; bytes[d + 2] = px[s + 2]; bytes[d + 3] = 255
            }
        }
    }

    /// A picture resampled to `copy` px square: its bytes as they are (sRGB for a photograph, the numbers of a normal
    /// map), RGBA, rows top down.
    private static func pixels(_ image: CGImage) -> [UInt8]? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var format = vImage_CGImageFormat(bitsPerComponent: 8, bitsPerPixel: 32, colorSpace: Unmanaged.passUnretained(space),
                                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                          version: 0, decode: nil, renderingIntent: .defaultIntent)
        var source = vImage_Buffer()
        guard vImageBuffer_InitWithCGImage(&source, &format, nil, image, vImage_Flags(kvImageNoFlags)) == kvImageNoError else { return nil }
        defer { free(source.data) }
        var out = [UInt8](repeating: 255, count: copy * copy * 4)
        let error = out.withUnsafeMutableBytes { b -> vImage_Error in
            var dest = vImage_Buffer(data: b.baseAddress, height: vImagePixelCount(copy), width: vImagePixelCount(copy), rowBytes: copy * 4)
            return vImageScale_ARGB8888(&source, &dest, nil, vImage_Flags(kvImageHighQualityResampling))
        }
        return error == kvImageNoError ? out : nil
    }

    /// A photograph's detail: each pixel (linear) over the picture's average, a quarter of it (`detailScale`), so 64 is
    /// the plain colour and the mipmaps fade to it.
    static func detail(_ image: CGImage) -> [UInt8]? {
        guard var px = pixels(image) else { return nil }
        let lin = (0..<256).map { v -> Float in
            let c = Float(v) / 255
            return c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4)
        }
        var sum = SIMD3<Double>.zero
        for i in stride(from: 0, to: px.count, by: 4) { sum += SIMD3(Double(lin[Int(px[i])]), Double(lin[Int(px[i + 1])]), Double(lin[Int(px[i + 2])])) }
        let mean = SIMD3<Float>(sum / Double(px.count / 4))
        for i in stride(from: 0, to: px.count, by: 4) {
            for k in 0..<3 {
                let r = lin[Int(px[i + k])] / max(mean[k], 0.004)
                px[i + k] = UInt8(min(max(r / detailScale * 255 + 0.5, 0), 255))
            }
        }
        return px
    }

    /// How much brighter than its average a picture's pixel may be: its detail is stored over this.
    static let detailScale: Float = 4

    /// The atlas on the GPU, mipmapped (`rgba8Unorm`: the numbers as they are, averaged as they are): copied in from a
    /// buffer, its mipmaps made by a blit.
    public static func gpu(_ a: Atlas, device: MTLDevice) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: a.width, height: a.height, mipmapped: true)
        desc.usage = .shaderRead
        desc.storageMode = .private
        guard let t = device.makeTexture(descriptor: desc), let queue = device.makeCommandQueue(),
              let buffer = a.bytes.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }),
              let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { return nil }
        blit.copy(from: buffer, sourceOffset: 0, sourceBytesPerRow: a.width * 4, sourceBytesPerImage: a.width * a.height * 4,
                  sourceSize: MTLSize(width: a.width, height: a.height, depth: 1), to: t, destinationSlice: 0, destinationLevel: 0,
                  destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        blit.generateMipmaps(for: t)
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        return t
    }

    /// The places' numbers on the GPU: a texel each (`rgba32Float`, read exactly), copied in from a buffer.
    public static func gpu(params: [SIMD4<Float>], device: MTLDevice) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: params.count, height: 1, mipmapped: false)
        desc.usage = .shaderRead
        desc.storageMode = .private
        guard let t = device.makeTexture(descriptor: desc), let queue = device.makeCommandQueue(),
              let buffer = params.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }),
              let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { return nil }
        blit.copy(from: buffer, sourceOffset: 0, sourceBytesPerRow: params.count * 16, sourceBytesPerImage: params.count * 16,
                  sourceSize: MTLSize(width: params.count, height: 1, depth: 1), to: t, destinationSlice: 0, destinationLevel: 0,
                  destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        return t
    }

    /// What the atlas takes on the GPU, mipmaps and all (bytes).
    public static func gpuBytes(_ a: Atlas) -> Int { a.width * a.height * 4 * 4 / 3 }

    // MARK: The shaders

    /// The shader's arguments: `wSurf` the atlas; `wSurfP` the places' numbers (`Atlas.params`, a texel each);
    /// `wSurfK` x 1 when the looks are drawn, y 1 when the atlas holds normal maps, z its rows of pictures (at least 1
    /// on a material whose meshes carry marked faces, the props' and the foliage's; 0 on the others that share the
    /// shader, whose pictures' own alpha means something else), w unused.
    public static let args = """
    texture2d<float> wSurf;
    texture2d<float> wSurfP;
    float4 wSurfK;

    """

    /// The maths, shared with Bikar Models' preview: `bkSurfLay` lays place `i`'s picture on a face at `P` (metres)
    /// whose flat normal is `Nf`, `dist` metres from the eye, returning the picture's detail over the colour (1: none)
    /// and bending `N` by its normal map.
    ///
    /// The frame, the level of detail and the fade are VernacularShader's (Packages/BikarEngine/Sources/BikarEngine/Ride3D/VernacularShader.swift, which
    /// lays the houses' building atlas), copied: across the face, level (the picture's right as you face it), and down it
    /// (the picture's down, where a DirectX normal map's green points), so courses and bark run level and up; a face
    /// within 11° of flat from above, its top to the north. The level of detail comes from the unwrapped coordinate, so
    /// the repeat's seam never picks the smallest mipmap; no further than the fourth (the gutter's 8 px are 1 there);
    /// the picture fades to the plain colour from 80 m, and where a copy would shimmer.
    ///
    /// `bkTaps`: how a repeating tile is read where a pixel covers a long, thin strip of it (a wall seen along the street):
    /// up to `most` readings along the strip, each as fine as the strip is thin, rather than one as blurred as it's long.
    /// (The GPU's own anisotropic filter can't do it: its readings would run over the tile's edge into the next one.)
    public static let decl = """
    constexpr sampler bkSurfS(address::clamp_to_edge, filter::linear, mip_filter::linear);
    struct BkTaps { float2 along; int n; float lod; };
    inline BkTaps bkTaps(float2 gx, float2 gy, float texels, float most) {
        float a = length(gx), b = length(gy);
        float major = max(max(a, b), 1e-9);
        float thin = clamp(major * major / max(abs(gx.x * gy.y - gx.y * gy.x), 1e-18), 1.0, most);
        BkTaps t;
        t.along = a > b ? gx : gy;
        t.n = int(ceil(thin - 0.5));
        t.lod = log2(max(major / thin * texels, 0.001));
        return t;
    }
    inline float2 bkTap(BkTaps t, int i) { return t.along * ((float(i) + 0.5) / float(t.n) - 0.5); }
    inline float3 bkSurfLay(texture2d<float> atlas, texture2d<float> looks, float4 k, int i, float3 P, float3 Nf, thread float3 &N, float dist) {
        float4 sp = looks.read(uint2(uint(clamp(i, 0, 31)), 0u));
        float3 T = float3(1.0, 0.0, 0.0), B = float3(0.0, 0.0, 1.0);
        float3 tz = float3(Nf.z, 0.0, -Nf.x);
        float tl = length(tz);
        if (tl > 0.2) { T = tz / tl; B = cross(T, Nf); }
        float2 tq = float2(dot(P, T), dot(P, B)) * sp.xy;
        float2 gx = dfdx(tq), gy = dfdy(tq);
        // (Along the strip where the looks have their normal maps too: Spectacular and Ultra.)
        BkTaps tp = bkTaps(gx, gy, 240.0, k.y > 0.5 ? 4.0 : 1.0);
        float lod = tp.lod;
        float fade = (1.0 - smoothstep(80.0, 190.0, dist)) * (1.0 - smoothstep(2.7, 3.7, lod));
        if (fade <= 0.0 || sp.x <= 0.0) { return float3(1.0); }
        float cell = floor(sp.w * 0.25);
        float bump = sp.w - cell * 4.0;
        float rows = k.z * (k.y > 0.5 ? 2.0 : 1.0);
        float2 inv = float2(1.0 / 1024.0, 1.0 / (256.0 * rows));
        float2 corner = float2(fmod(cell, 4.0), floor(cell * 0.25)) * 256.0 + 8.0;
        float2 at = corner + fract(tq) * 240.0;
        float lv = clamp(lod, 0.0, 3.0);
        float3 d = float3(0.0);
        for (int j = 0; j < tp.n; j++) { d += atlas.sample(bkSurfS, (corner + fract(tq + bkTap(tp, j)) * 240.0) * inv, level(lv)).rgb; }
        d *= 4.0 / float(tp.n);
        if (k.y > 0.5 && bump > 0.0 && dist < 110.0) {
            float3 tn = atlas.sample(bkSurfS, (at + float2(0.0, 256.0 * k.z)) * inv, level(lv)).xyz * 2.0 - 1.0;
            tn.xy *= bump;
            float near = fade * (1.0 - smoothstep(30.0, 110.0, dist));
            N = normalize(mix(N, normalize(T * tn.x + B * tn.y + N * abs(tn.z)), near));
        }
        return max(mix(float3(1.0), d, sp.z * fade), float3(0.0));
    }
    """

    /// The world's shader's part (`WorldShaders.litShader`, the props and the foliage). Expects `albedo`, `N`, `nv` (the
    /// face's flat normal, seen from the eye), `iv`, `P`, `C` and `dist`. `foliage`: what it draws moves (trees in the
    /// wind, the crowd bobbing, `WorldShaders.animate`): each point is laid where it stands at rest, as `animate` hands it
    /// over (`bkRest`), so the picture moves with it.
    public static func body(foliage: Bool) -> String {
        let rest = foliage ? """
            bkP = in.bkRest;

        """ : ""
        return """
        {
            float bkSa = _surface.diffuse.a;
            if (bkSa < 0.5 && wSurfK.z > 0.5) {
                // SceneKit multiplied the colour by its alpha (the place): the face's own colour, whether its look is
                // drawn or not.
                albedo = _surface.diffuse.rgb / max(bkSa, 0.25);
                if (wSurfK.x > 0.5) {
                    float3 bkP = P;
        \(rest)            float3 bkNf = normalize((iv * float4(nv, 0.0)).xyz);
                    albedo *= bkSurfLay(wSurf, wSurfP, wSurfK, int((bkSa - 0.25) * 128.0), bkP, bkNf, N, dist);
                }
            }
        }
        """
    }
}
