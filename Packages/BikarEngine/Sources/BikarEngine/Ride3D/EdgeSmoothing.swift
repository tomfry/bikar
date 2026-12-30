import Metal
import SceneKit
import BikarCore

/// The last of the stair steps along the picture's edges (a rider's back against the road, a wheel's rim, a line painted
/// on the tarmac), smoothed in the finished picture on Spectacular and Ultra.
///
/// Multisampling can't do it on its own: SceneKit averages each pixel's two samples before it brings the picture's light
/// down to the screen's, so where a bright thing meets a dark one the bright sample wins and the step stays hard. This
/// finds each edge in the picture as it's shown, follows it both ways to where it steps, and moves the pixels beside it
/// by how far along the step they are, as FXAA does. What isn't an edge (tarmac's grain, a wall's bricks) isn't
/// touched, and nothing is sharpened. One reading of the picture for most pixels and up to about twenty-two along an
/// edge.
///
/// `SceneUpscaler` runs it before MetalFX, which would sharpen the steps; where SceneKit draws the view itself (a Mac's
/// Automatic, the simulator) it's the view's technique.
enum EdgeSmoothing {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;
    inline float bkBright(float3 c) { return sqrt(0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b); }
    inline float4 bkSmoothed(texture2d<float> t, float2 at) {
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        float2 px = 1.0 / float2(t.get_width(), t.get_height()), uv = at * px;
        float4 c = t.sample(s, uv, level(0.0));
        #define L(x, y) bkBright(t.sample(s, uv, level(0.0), int2(x, y)).rgb)
        float m = bkBright(c.rgb), n = L(0, -1), S = L(0, 1), w = L(-1, 0), e = L(1, 0);
        float hi = max(m, max(max(n, S), max(w, e))), lo = min(m, min(min(n, S), min(w, e))), span = hi - lo;
        if (span < max(0.06, hi * 0.15)) { return c; }
        float nw = L(-1, -1), ne = L(1, -1), sw = L(-1, 1), se = L(1, 1);
        // Along x: the edge runs level, and what's across it is above or below.
        float level_ = abs(nw + sw - 2.0 * w) + 2.0 * abs(n + S - 2.0 * m) + abs(ne + se - 2.0 * e);
        float upright = abs(nw + ne - 2.0 * n) + 2.0 * abs(w + e - 2.0 * m) + abs(sw + se - 2.0 * S);
        bool flat = level_ >= upright;
        float a = flat ? n : w, b = flat ? S : e, ga = abs(a - m), gb = abs(b - m);
        float2 across = flat ? float2(0.0, px.y) : float2(px.x, 0.0), along = flat ? float2(px.x, 0.0) : float2(0.0, px.y);
        if (ga >= gb) { across = -across; }
        float mid = 0.5 * (m + (ga >= gb ? a : b)), steep = 0.25 * max(ga, gb);
        float2 from = uv + across * 0.5;
        float da = 0.0, db = 0.0, la = 0.0, lb = 0.0;
        bool enda = false, endb = false;
        const float strides[6] = { 1.0, 1.0, 1.5, 2.0, 4.0, 8.0 };
        for (int i = 0; i < 6 && !(enda && endb); i++) {
            if (!enda) { da += strides[i]; la = bkBright(t.sample(s, from - along * da, level(0.0)).rgb) - mid; enda = abs(la) >= steep; }
            if (!endb) { db += strides[i]; lb = bkBright(t.sample(s, from + along * db, level(0.0)).rgb) - mid; endb = abs(lb) >= steep; }
        }
        float near = min(da, db);
        bool turns = ((da < db ? la : lb) < 0.0) != (m - mid < 0.0);
        float shift = turns ? 0.5 - near / (da + db) : 0.0;
        // A lone pixel (a spoke, a wire) goes a little of the way to its surroundings.
        float around = (2.0 * (n + S + w + e) + nw + ne + sw + se) / 12.0, lone = smoothstep(0.0, 1.0, saturate(abs(around - m) / span));
        return t.sample(s, uv + across * max(shift, lone * lone * 0.4), level(0.0));
        #undef L
    }

    struct BkFull { float4 p [[position]]; };
    struct BkQuad { float4 position [[attribute(0)]]; };
    vertex BkFull bkFull(uint i [[vertex_id]]) { BkFull o; o.p = float4(i == 1 ? 3.0 : -1.0, i == 2 ? 3.0 : -1.0, 0.0, 1.0); return o; }
    vertex BkFull bkQuad(BkQuad in [[stage_in]]) { BkFull o; o.p = float4(in.position.xy, 0.0, 1.0); return o; }
    fragment float4 bkEdges(BkFull in [[stage_in]], texture2d<float> picture [[texture(0)]]) { return bkSmoothed(picture, in.p.xy); }
    fragment float4 bkEdgesQuad(BkFull in [[stage_in]], texture2d<float> picture) { return bkSmoothed(picture, in.p.xy); }
    """

    /// The pass on a device, for a picture in this format.
    static func pipeline(_ device: MTLDevice, _ format: MTLPixelFormat) -> MTLRenderPipelineState? {
        guard let library = try? device.makeLibrary(source: source, options: nil) else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "bkFull")
        d.fragmentFunction = library.makeFunction(name: "bkEdges")
        d.colorAttachments[0].pixelFormat = format
        return try? device.makeRenderPipelineState(descriptor: d)
    }

    /// `from`, its edges smoothed, into `to` (the same size).
    static func encode(_ pipeline: MTLRenderPipelineState, _ from: MTLTexture, into to: MTLTexture, _ cb: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = to
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let e = cb.makeRenderCommandEncoder(descriptor: pass) else { return }
        e.setRenderPipelineState(pipeline)
        e.setFragmentTexture(from, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
    }

    /// The same as a technique, for a view or a renderer that SceneKit draws itself.
    static func technique(_ device: MTLDevice) -> SCNTechnique? {
        guard let library = try? device.makeLibrary(source: source, options: nil) else { return nil }
        let t = SCNTechnique(dictionary: [
            "passes": ["edges": ["draw": "DRAW_QUAD", "metalVertexShader": "bkQuad", "metalFragmentShader": "bkEdgesQuad",
                                 "inputs": ["picture": "COLOR"], "outputs": ["color": "COLOR"]] as [String: Any]],
            "sequence": ["edges"],
        ])
        t?.library = library
        return t
    }
}
