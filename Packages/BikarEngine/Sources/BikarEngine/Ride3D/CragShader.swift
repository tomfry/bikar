import BikarCore

/// Mountains, cliffs, desert, sand and snow, in the terrain's shader after its grain or its photographs
/// (`WorldShaders.hillside`): what a hillside looks like from a hundred metres to five kilometres, where a photograph's
/// close detail has long averaged away. Its colours are Base/theme.json's `shading.tints`.
///
/// - Red rock (the desert's and Mars's, told by its own colour) lies in level beds, cream, coral, red and violet.
/// - Snow lies on the ledges and leaves the faces: its edge is broken pixel by pixel, not blended over a triangle.
/// - Rock breaks through turf in gullies that run down the slope.
/// - On Spectacular and Ultra, the rock's own normal map laid 40 and 150 metres wide gives a face ribs and ledges that
///   catch the sun, and sand and snow their ripples, drifts and a faint glitter close to.
///
/// Everything fades to its average as it comes down to a pixel, so nothing crawls. On Smooth and Balanced it costs no
/// extra reads of the noise.
enum CragShader {
    /// How much of the ground the shader knows: nothing but its colour (`plain`), what it's made of too (`kinds`), or that
    /// and the photographs' normal maps (`full`).
    enum Knows { case plain, kinds, full }

    static func decl(_ k: Knows) -> String {
        let t = WorldShaders.tint
        return """
        inline float bkCragLight(float3 c) { return c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722; }
        /// Bed `k` of the red rock, over the rock's own colour.
        inline float3 bkBed(int k) {
            k = ((k % 7) + 7) % 7;
            if (k == 1) { return \(t(.bedCream)); }
            if (k == 2 || k == 5) { return \(t(.bedRed)); }
            if (k == 4) { return \(t(.bedViolet)); }
            return \(t(.bedCoral));
        }
        /// The beds at height `h`, `fw` metres of height to a pixel: thick and thin ones, each with a dark line under it.
        inline float3 bkBeds(float h, float fw) {
            float u = h / 24.0 + 0.30 * sin(h * 0.062) + 0.24 * sin(h * 0.027 + 1.7);
            float i = floor(u), f = u - i;
            float px = fw / 24.0;
            float w = max(px * 1.5, 0.04);
            float3 c = mix(bkBed(int(i)), bkBed(int(i) + 1), smoothstep(1.0 - w, 1.0, f));
            c *= 1.0 - 0.34 * smoothstep(0.80, 0.97, f) * (1.0 - smoothstep(0.98, 1.0, f)) * (1.0 - smoothstep(0.05, 0.2, px));
            float3 all = (\(t(.bedCream)) + \(t(.bedRed)) * 2.0 + \(t(.bedViolet)) + \(t(.bedCoral)) * 3.0) / 7.0;
            return mix(c, all, smoothstep(0.4, 1.2, px));
        }
        """ + (k != .full ? "" : """

        /// The noise on an upright face, `s` copies a metre across it and up it, from the side or the two sides it faces.
        inline float4 bkFace(texture2d<float> tex, float3 P, float3 gx, float3 gy, float side, float2 s) {
            float4 a = float4(0.5), b = float4(0.5);
            if (side > 0.0) { a = tex.sample(bkS, P.zy * s, gradient2d(gx.zy * s, gy.zy * s)); }
            if (side < 1.0) { b = tex.sample(bkS, P.xy * s, gradient2d(gx.xy * s, gy.xy * s)); }
            return mix(b, a, side);
        }
        /// How a rock picture's normal map, a copy every `size` metres, tips an upright face.
        inline float3 bkRibs(texture2d_array<float> NM, int s, float3 P, float3 gx, float3 gy, float side, float2 warp, float size) {
            float k = 1.0 / size;
            float3 a = float3(0.0), b = float3(0.0);
            if (side > 0.0) { a = NM.sample(bkKS, P.zy * k + warp, uint(s), gradient2d(gx.zy * k, gy.zy * k)).xyz * 2.0 - 1.0; }
            if (side < 1.0) { b = NM.sample(bkKS, P.xy * k + warp, uint(s), gradient2d(gx.xy * k, gy.xy * k)).xyz * 2.0 - 1.0; }
            return float3(b.x * (1.0 - side), a.y * side + b.y * (1.0 - side), a.x * side);
        }
        """)
    }

    /// Expects `albedo` as the grain or the photographs left it, `N`, `bkGround` (the ground's own lie), `fold` (the broad
    /// noise) and `steep`; `bkGlint` is what snow adds to the light.
    /// How many copies of the noise a metre holds along a bed and up through them. Finer on the plain ground, which has no
    /// photograph to be sharp close to.
    private static func beds(_ k: Knows) -> String { k == .plain ? "0.0095, 0.041" : "0.004, 0.017" }

    static func body(_ k: Knows) -> String {
        let t = WorldShaders.tint, full = k == .full
        return """
            float3 bkRaw = _surface.diffuse.rgb;
            float bkGrey = bkCragLight(bkRaw);
            // The close detail alone: how far the photographs or the grain took the ground from its colour.
            float bkGrain = clamp(bkCragLight(albedo) / max(bkGrey, 0.004), 0.5, 1.6);
            float bkSnow = \(k == .plain ? "smoothstep(0.25, 0.85, bkRaw.b) * step(bkRaw.r, bkRaw.b * 1.02)" : "bkOnMars + bkOnGrid > 0.5 ? 0.0 : saturate(-bkDry)");
            // How much of it is rock: soil on a slope (a ploughed field lies flatter; a city's banks aren't rock).
            float bkBare = \(k == .plain ? "0.0" : "bkOnMars + bkOnGrid > 0.5 ? 0.0 : saturate(2.0 * bkDry) * saturate(2.0 - 2.0 * bkDry) * smoothstep(0.08, 0.17, 1.0 - bkGround.y) * step(wKinds.k[1].x, 89.0)");
            // Above the snow line, where rock and snow meet with no turf between: the share of each is how far the colour is.
            float bkHigh = \(k == .plain ? "0.0" : "bkOnMars + bkOnGrid > 0.5 ? 0.0 : saturate(_surface.emissionTexcoord.y) * (1.0 - bkGreen)");
            \(k == .plain ? "" : "bkSnow = mix(bkSnow, saturate((0.5 - bkDry) / 1.5), bkHigh);")
            float bkRed = smoothstep(1.55, 1.78, bkRaw.r / max(bkRaw.g, 0.01));
            float3 bkTip = float3(0.0);
            if (steep > 0.0 || bkBare > 0.01 || (bkSnow > 0.01 && bkSnow < 0.99)) {
                float bkLedge = 0.0, bkCarve = 1.0;
                float2 layers = bed * float2(\(beds(k))) + (fold.ba - 0.5) * float2(0.23, 0.12);
                float4 stone = wTex.sample(bkS, layers, gradient2d(bkBedX, bkBedY));
                \(full ? """
                float2 an = abs(bkGround.xz) + 1e-4;
                float side = smoothstep(0.35, 0.65, an.x / (an.x + an.y));
                // High rock in level beds across the face, whichever way it looks: laid across the country they'd streak.
                if (bkHigh > 0.0) { stone = mix(stone, bkFace(wTex, P, bkFx, bkFy, side, float2(0.0040, 0.0250)), bkHigh); }
                """ : "")
                float vein = smoothstep(0.30, 0.68, stone.a + (fold.b - 0.5) * 0.32);
                float slope = 1.0 - bkGround.y;
                float rough = stone.a - 0.5;
                \(full ? """
                float4 fall = bkFace(wTex, P, bkFx, bkFy, side, float2(0.0062, 0.0009));
                if (wKinds.k[1].z > 0.5 && wKinds.k[1].x < 89.0) {
                    // Not close to, where the photograph has its own bumps and a face is a bank's.
                    float away = smoothstep(10.0, 60.0, dist) * steep;
                    if (away > 0.0) {
                        int r0 = int(wKinds.kind[7].x), r1 = wKinds.k[2].z > 0.5 ? int(wKinds.k[2].z) - 1 : r0 + min(1, int(wKinds.kind[7].y) - 1);
                        float2 warp = (fold.ab - 0.5) * (0.55 - 0.40 * bkHigh);
                        bkTip = (bkRibs(wKindN, r0, P, bkFx, bkFy, side, warp, 150.0) * 1.15
                               + bkRibs(wKindN, r1, P, bkFx, bkFy, side, warp.yx, 41.0) * 0.6) * away;
                    }
                }
                // Its ledges, long and level: they see the sky and hold the snow, but where a face is sheer.
                bkLedge = bkHigh * steep * ((stone.a - 0.5) * 3.4 + clamp(bkTip.y, -0.5, 0.5) * 0.5 - 0.35 * smoothstep(0.35, 0.8, slope) - 0.28 * smoothstep(0.12, 0.35, slope));
                // (In shade there's no sun to draw its ribs: the sky does, from above and a little from one side.)
                bkCarve = clamp(1.0 + dot(bkTip, float3(0.55, 1.10, 0.35)) + (stone.a - 0.5) * 1.2, 0.45, 1.8);
                """ : "float4 fall = stone;")
                float3 Nc = normalize(bkGround + bkTip);
                // Rock.
                float relief = \(k == .plain ? "0.44 + 0.92 * vein" : "0.60 + 0.64 * vein");
                \(full ? """
                // Kilometres off, a whole mountain of even beds is striped: buttresses and gullies carry it, the beds here and there.
                float bkFar = steep * smoothstep(900.0, 2200.0, dist);
                relief = mix(relief, 0.52 + 0.80 * smoothstep(0.32, 0.68, fall.a * 0.75 + fold.a * 0.25) + 0.30 * (vein - 0.5) * smoothstep(0.45, 0.65, fold.b), bkFar * 0.85);
                bkCarve = mix(bkCarve, clamp(1.0 + dot(bkTip, float3(0.55, 1.10, 0.35)) + (fall.a - 0.5) * 1.3, 0.5, 1.7), bkFar * 0.8);
                """ : "")
                float3 rock = albedo * relief\(full ? " * mix(1.0, bkCarve, 0.8 * steep * (1.0 - bkHigh))" : "");
                float shows = max(steep, bkBare);
                \(!full ? "" : """
                // Ivy and grass hang from its ledges, where there's a green country above.
                float bkIvy = steep * (1.0 - bkHigh) * (1.0 - bkRed) * (1.0 - bkOnMars) * (1.0 - bkOnGrid) * (1.0 - saturate(bkSnow * 8.0))
                    * smoothstep(0.19, 0.25, (fall.a - 0.5) * 1.2 + rough * 0.6 + (stone.g - 0.5) * 0.4 + (bkGrain - 1.0) * 0.12) * (1.0 - smoothstep(200.0, 700.0, dist));
                rock = mix(rock, \(t(.turf)) * (0.15 + 0.6 * bkGrain) * (0.7 + 0.6 * vein), bkIvy * 0.85);
                """)
                if (bkRed > 0.0) {
                    float cut = smoothstep(0.13, 0.27, slope + (fall.a - 0.5) * 0.22);
                    float h = P.y + (fold.b - 0.5) * 34.0 + dot(P.xz, float2(0.021, -0.034));
                    float3 beds = bkRaw * bkBeds(h, bkRise) * bkGrain * (0.84 + 0.32 * vein);
                    // Dark stains run down the faces from the ledges.
                    beds *= 1.0 - 0.30 * smoothstep(0.52, 0.74, fall.a) * smoothstep(0.3, 0.6, slope);
                    rock = mix(rock, mix(albedo, beds, cut), bkRed);
                    // (On slopes other rock would still have turf on.)
                    shows = max(shows, cut * bkRed);
                }
                \(k == .plain ? """
                // Turf with some rock in it, told by its colour alone: the one or the other, in a broken edge, not the brown
                // between them that its corners' colours fade through.
                float bkStony = smoothstep(1.62, 0.92, bkRaw.g / max(bkRaw.r, 0.004));
                float mixed = 4.0 * bkStony * (1.0 - bkStony) * smoothstep(0.10, 0.20, slope) * (1.0 - saturate(bkSnow * 8.0)) * smoothstep(0.25, 0.45, 1.0 - bkRaw.b / max(bkRaw.g, 0.004));
                if (mixed > 0.0) {
                    mixed = saturate(mixed * 2.5);
                    float more = smoothstep(0.56, 0.86, bkStony + (rough * 1.3 + (stone.g - 0.5) * 0.9 + (bkGrain - 1.0) * 0.9) * mixed);
                    rock = mix(rock, mix(\(t(.turf)), \(t(.scree)) * relief, more * 0.75) * bkGrain, mixed);
                    shows = max(shows, mixed);
                }
                """ : """
                // Turf with some rock in it: the rock in gullies down the slope, the turf whole between them, where the
                // country's colour is a brown between the two.
                float mixed = 4.0 * bkBare * (1.0 - bkBare) * (1.0 - bkRed) * (1.0 - bkHigh) * (1.0 - saturate(bkSnow * 8.0));
                if (mixed > 0.0) {
                    float more = smoothstep(0.42, 0.58, bkBare + ((fall.a - 0.5) * 1.5 + rough * 0.6 + (stone.g - 0.5) * 0.5 + (bkGrain - 1.0) * 0.5) * mixed);
                    // Kilometres off, turf on a steep face is a patch of haze-green, one flat triangle of it.
                    more = max(more, smoothstep(900.0, 2000.0, dist) * smoothstep(0.10, 0.24, slope));
                    rock = mix(rock, mix(\(t(.turf)), \(t(.scree)) * relief, more) * bkGrain, mixed);
                    shows = max(shows, mixed);
                }
                """)
                // Lit faces warm, the ones turned away cool.
                float facing = dot(normalize(bkGround + bkTip * 0.5), wSun.xyz);
                // Above the snow line the snow all round lights the shade: by day most, when it has little light of its own.
                float bkSunny = smoothstep(-0.10, 0.45, facing);
                float bkFill = bkCragLight(wAmbSky.rgb + wAmbGnd.rgb) * 0.5;
                float3 bkBounce = mix(float3(1.0), \(t(.highShade)), clamp(0.06 / max(bkFill * bkFill, 0.001) - 0.5, 0.15, 1.0));
                float3 toned = mix(mix(\(t(.rockBounce)), \(t(.rockShade)), smoothstep(50.0, 350.0, dist)), \(t(.rockSun)), smoothstep(-0.20, 0.50, facing));
                \(k == .plain ? "" : "toned = mix(toned, mix(bkBounce * bkCarve, \(t(.highSun)), bkSunny), bkHigh);")
                rock *= toned;
                albedo = mix(albedo, rock, shows);
                // A cliff over a valley sees half the sky and the bright ground across from it: never as dark as a hollow.
                aoK = mix(aoK, max(aoK, 0.9), steep);
                // Snow lies on what faces up, longest in the gullies.
                if (bkSnow > 0.01 || bkLedge > 0.1) {
                    float lies = smoothstep(0.42, 0.58, bkSnow + clamp((Nc.y - bkGround.y) * 0.8, -0.2, 0.2) + bkLedge * 0.75 + (rough * (0.6 + bkHigh) + (0.5 - fall.a) * (1.1 - 0.8 * bkHigh)) * 4.0 * bkSnow * (1.0 - bkSnow));
                    float3 white = \(t(.snow));
                    float3 lit = white * mix(float3(1.0), mix(float3(1.0), bkBounce, 0.45), bkHigh * steep * (1.0 - bkSunny));
                    float3 under = clamp((bkRaw - white * bkSnow) / max(1.0 - bkSnow, 0.2), 0.045, 0.6);
                    under *= relief * bkGrain * toned;
                    albedo = mix(under, lit * mix(1.0, bkGrain, 0.5), lies);
                    bkSnow = lies;
                }
            }
            \(full ? """
            if (bkSnow > 0.3 && wKinds.k[1].z > 0.5 && wKinds.kind[5].y > 0.5) {
                // Drifts, and close to a few crystals that catch the sun.
                float2 duv = P.xz / 46.0 + (fold.ab - 0.5) * 0.4;
                float3 d = wKindN.sample(bkKS, duv, uint(wKinds.kind[5].x), gradient2d(bkFx.xz / 46.0, bkFy.xz / 46.0)).xyz * 2.0 - 1.0;
                bkTip += float3(d.x, 0.0, d.y) * (3.2 * bkSnow * smoothstep(6.0, 40.0, dist));
                if (dist < 26.0) {
                    float2 cell = floor(P.xz * 26.0);
                    float turn = bkHash(cell + 17.0) * 6.2832 + dot(V, float3(5.0, 3.0, 4.0));
                    bkGlint = step(0.988, bkHash(cell)) * smoothstep(0.80, 1.0, sin(turn)) * bkSnow * (1.0 - smoothstep(10.0, 26.0, dist));
                }
            }
            float bkSand = bkOnGrid > 0.5 ? 0.0 : saturate(2.0 * bkDry - 1.0) * smoothstep(0.62, 0.80, bkGround.y);
            if (bkSand > 0.05) {
                // The wind's ripples: a hand's height close to, dunes' ribs further off, each gone before it's too fine to draw.
                float2 wind = float2(0.83, 0.56);
                float along = dot(P.xz, wind), step1 = abs(dot(bkFx.xz, wind)) + abs(dot(bkFy.xz, wind));
                // (Bent this way and that, or they'd be corduroy.)
                float2 bend = wTex.sample(bkS, P.xz * 0.021, gradient2d(bkFx.xz * 0.021, bkFy.xz * 0.021)).ab - 0.5;
                float a1 = along * 13.0 + bend.x * 26.0 + bkGrain * 0.9, a2 = along * 0.82 + fold.b * 14.0 + bend.y * 5.0;
                float r1 = cos(a1 + 0.5 * sin(a1)) * (1.0 - smoothstep(0.6, 1.8, step1 * 13.0));
                float r2 = cos(a2 + 0.6 * sin(a2)) * (1.0 - smoothstep(0.6, 1.8, step1 * 0.82));
                bkTip += float3(wind.x, 0.0, wind.y) * ((r1 * 0.16 * smoothstep(0.35, 0.65, bend.y + 0.5) + r2 * 0.10) * bkSand);
            }
            N = normalize(N + bkTip);
            """ : "")
            // Sand in broad drifts, pale on the crests and rust in the hollows.
            float bkOpen = bkRed * (1.0 - steep);
            if (bkOpen > 0.0) { albedo *= mix(float3(1.0), mix(\(t(.sandDeep)), \(t(.sandPale)), smoothstep(0.30, 0.68, fold.a)), bkOpen); }
            // Snow turned from the sun is the sky's blue.
            if (bkSnow > 0.0) { albedo *= mix(float3(1.0), mix(\(t(.snowShade)), \(t(.snowSun)), smoothstep(-0.05, 0.45, dot(N, wSun.xyz))), bkSnow); }
        """
    }

    /// What needs its neighbours' pixels, before any branch.
    static func setup(_ k: Knows) -> String {
        """
            float bkRise = fwidth(P.y);
            float2 bkBedX = dfdx(bed) * float2(\(beds(k))), bkBedY = dfdy(bed) * float2(\(beds(k)));
            \(k == .full ? "float3 bkFx = dfdx(P), bkFy = dfdy(P);" : "")
        """
    }
}
