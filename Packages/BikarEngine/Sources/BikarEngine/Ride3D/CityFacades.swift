import SceneKit
import UIKit
import simd
import BikarCore
import BikarModelKit

/// Draws a building kit's facades (`city-kit.json`'s `facades`, `CityKit.Facade`): curtain walls, ribbon windows, shop
/// fronts, a terrace's ground floors. Each is a sheet of bays drawn from the kit's own rectangles and colours, and the
/// same sheet's lit rooms for the night, on a material of its own: the world's window shader with this facade's panes in
/// place of the sash window's. Nothing here is a look: the shapes and colours are the kit's.
///
/// The walls in a facade are meshes of their own beside a kit's windows (`Landmarks.Kit.textured`, by `Look.key`), made
/// only where a wall wears one, so a city without facades has no extra meshes or draws. A sheet of 512 px is
/// 1.8 MB on the GPU with its lit one; one the kit gives a `fine` side is drawn at that on Spectacular and Ultra, 5.7 MB at 1,024 px; each is made when a ride's city first wears it.
enum CityFacades {
    /// A facade as the walls' builder lays it: its key among a kit's meshes, how many bays its sheet has each way, and its
    /// bay and storey in metres.
    struct Look: Sendable {
        var key: String
        var cells: Float
        var bay: Float
        var storey: Float
        var own: Bool
        /// The painted board over a shop front's glass: its top and bottom, in shares of the storey from its top.
        var sign: SIMD2<Float>?
        /// What the plain wall under and round it is built of (the kit's `build` for `facade.<name>`), as the building shader reads it.
        var plain = SIMD2<Float>.zero
        /// Its bays are a picture's, seen from the street, and what each has besides (`CityKit.Facade.picture`, `shops`).
        var pictured = false
        var shops: [CityKit.Facade.Shop] = []
        /// Its rows by the kind of storey on them, the usual kind first; empty where they're all alike.
        var kinds: [CityKit.Facade.Kind] = []
        /// Which of its shops open where it stands, by its zone (the kit's `zones`): all of them, if none; and which of those a
        /// unit is, where that goes by its place rather than its building.
        var only: [Int] = []
        var pick: (@Sendable (Landmarks.CityBuild.ShopUnit) -> Int?)?

        func kind(_ name: String?) -> CityKit.Facade.Kind? { kinds.first { $0.name == name } ?? kinds.first }

        /// Its bay `n` along a wall: where on the sheet it is at the wall's right-hand end as you face it, at the foot, and at
        /// its left-hand end, at the head. A drawn sheet runs from the right to the left, a picture as it's seen.
        func uvs(_ n: Int) -> (foot: SIMD2<Float>, head: SIMD2<Float>) {
            let across = max(Int(cells), 1), col = Float(n % across), row = Float(n / across % across)
            return (SIMD2(pictured ? col + 1 : col, row + 1) / cells, SIMD2(pictured ? col : col + 1, row) / cells)
        }
    }

    /// One bay of a pictured shop front as it was laid: its right-hand and left-hand ends as you face it, its foot and its
    /// head, and which of the sheet's shops it is.
    struct Front: Sendable {
        var a: SIMD2<Float>
        var b: SIMD2<Float>
        var ground: Float
        var head: Float
        var shop: CityKit.Facade.Shop
        /// Which of the sheet's bays it is, and the sheet.
        var bay: Int
        var sheet = ""
        /// Where the first bay of its shop starts: a corner shop's bays have the same, any other its own.
        var unit: SIMD2<Float>

        var middle: SIMD2<Float> { (a + b) / 2 }
        /// Those `room` is true of, a corner shop's only if it is of all of them: both its sides have an awning or neither.
        static func whole(_ fronts: [Front], _ room: (Front) -> Bool) -> [Front] {
            let fits = fronts.map(room), short = Set(zip(fronts, fits).filter { !$0.1 }.map(\.0.unit))
            return zip(fronts, fits).filter { $0.1 && !short.contains($0.0.unit) }.map(\.0)
        }
        /// Out from the wall, towards the street.
        var out: SIMD2<Float> { let d = simd_normalize(b - a); return SIMD2(d.y, -d.x) }
        /// The way a model whose front is to the north faces out from it.
        var yaw: Float { atan2(-out.x, -out.y) }
        /// Its awning, just under its board, as the kit's part is modelled (a bay 5.5 m wide and 4.2 m high).
        var awning: simd_float4x4 {
            .place(SIMD3(middle.x, ground, middle.y), yaw: yaw) * simd_float4x4(diagonal: SIMD4(simd_distance(a, b) / 5.5, (head - ground) / 4.2, 1, 1))
        }
    }

    private static let prefix = "facade:"

    /// A slot key carries the sheet's bays too (`facade:<name>|<cells>`), so the walls can be put back in sash windows
    /// without the kit.
    static func key(_ name: String, cells: Int) -> String { "\(prefix)\(name)|\(cells)" }
    static func isFacade(_ key: String) -> Bool { key.hasPrefix(prefix) }
    static func parts(_ key: String) -> (name: String, cells: Float)? {
        guard isFacade(key) else { return nil }
        let f = key.dropFirst(prefix.count).split(separator: "|")
        guard f.count == 2, let cells = Float(f[1]) else { return nil }
        return (String(f[0]), cells)
    }

    // MARK: The sheets

    private static func colour(_ hex: UInt32, _ shade: CGFloat = 1) -> UIColor {
        guard shade != 1 else { return UIColor(hex: hex) }
        func channel(_ bits: UInt32) -> CGFloat { min(CGFloat((hex >> bits) & 0xFF) / 255 * shade, 1) }
        return UIColor(red: channel(16), green: channel(8), blue: channel(0), alpha: 1)
    }

    /// Which of `n` things bay (i, j) has, for its part `k`: the same by day and by night.
    private static func pick(_ i: Int, _ j: Int, _ k: Int, _ n: Int) -> Int {
        Int(Noise.hash(Int32(i * 7 + k * 131), Int32(j * 11 + k * 37), 5309) % UInt32(max(n, 1)))
    }

    /// Each bay by day: its wall in blocks, then its parts in order, each in one of its colours. `side` pixels a side.
    @MainActor static func day(_ f: CityKit.Facade, side: Int? = nil) -> UIImage {
        let side = CGFloat(side ?? f.pixels), cell = side / CGFloat(f.cells)
        return RetroTextures.render(CGSize(width: side, height: side)) { r in
            let c = r.cgContext
            colour(f.wall[0]).setFill()
            c.fill(CGRect(x: 0, y: 0, width: side, height: side))
            if f.courses.x > 0, f.courses.y > 0 {
                let w = cell / CGFloat(f.courses.x), h = cell / CGFloat(f.courses.y)
                for row in 0..<(f.courses.y * f.cells) {
                    let shift = row % 2 == 0 ? 0 : -w / 2
                    for n in 0...(f.courses.x * f.cells) {
                        // The last block of a shifted row is the first one again, so the sheet repeats without a seam.
                        let q = n % (f.courses.x * f.cells)
                        let shade = 0.94 + CGFloat(pick(q, row, 91, 13)) / 100
                        colour(f.wall[pick(q, row, 92, f.wall.count)], shade).setFill()
                        c.fill(CGRect(x: CGFloat(n) * w + shift, y: CGFloat(row) * h, width: w, height: h))
                    }
                    colour(f.wall[0], 0.82).setFill()
                    c.fill(CGRect(x: 0, y: CGFloat(row + 1) * h - h * 0.12, width: side, height: h * 0.12))
                }
            }
            each(f, cell) { i, j, k, p in
                things(p, i, j, k, cell) { rect, top in
                    guard let foot = p.foot else {
                        colour(top).setFill()
                        return fill(p, rect, c)
                    }
                    // Down to its foot's colour in strips.
                    let strips = 12
                    for s in 0..<strips {
                        colour(mix(top, foot, CGFloat(s) / CGFloat(strips - 1))).setFill()
                        c.fill(CGRect(x: rect.minX, y: rect.minY + rect.height * CGFloat(s) / CGFloat(strips), width: rect.width,
                                      height: rect.height / CGFloat(strips) + 0.5).intersection(rect))
                    }
                }
            } bars: { p, rect in
                colour(p.bar).setFill()
                bars(p, rect, c)
            }
        }
    }

    /// The same bays at night: the glass of the lit ones in one of the rooms' colours, dimmer towards the floor, what's
    /// inside in its own colour by that light, the bars dark; black everywhere else.
    @MainActor static func night(_ f: CityKit.Facade) -> UIImage {
        let side = CGFloat(f.pixels) / 2, cell = side / CGFloat(f.cells)
        return RetroTextures.render(CGSize(width: side, height: side)) { r in
            let c = r.cgContext
            UIColor.black.setFill()
            c.fill(CGRect(x: 0, y: 0, width: side, height: side))
            guard !f.lights.isEmpty else { return }
            each(f, cell) { i, j, k, p in
                guard let (light, bright) = lit(f, i, j) else { return }
                things(p, i, j, k, cell) { rect, top in
                    // What stands in front of the glass (a fascia, a door) is dark.
                    guard p.glass || p.inside else {
                        UIColor.black.setFill()
                        return fill(p, rect, c)
                    }
                    guard p.glass else {
                        colour(times(top, light), bright).setFill()
                        return fill(p, rect, c)
                    }
                    let strips = 6
                    for s in 0..<strips {
                        colour(light, bright * (1 - 0.55 * CGFloat(s) / CGFloat(strips - 1))).setFill()
                        c.fill(CGRect(x: rect.minX, y: rect.minY + rect.height * CGFloat(s) / CGFloat(strips), width: rect.width,
                                      height: rect.height / CGFloat(strips) + 0.5).intersection(rect))
                    }
                }
            } bars: { p, rect in
                UIColor.black.withAlphaComponent(0.7).setFill()
                bars(p, rect, c)
            }
        }
    }

    /// The colour of bay (i, j)'s light at night and how bright it is; nil for a dark one.
    private static func lit(_ f: CityKit.Facade, _ i: Int, _ j: Int) -> (light: UInt32, bright: CGFloat)? {
        guard !f.lights.isEmpty, Double(pick(i, j, 77, 1000)) / 1000 < f.lit else { return nil }
        return (f.lights[pick(i, j, 79, f.lights.count)], 0.55 + CGFloat(pick(i, j, 78, 46)) / 100)
    }

    /// The same for the sheet's bay `c` as `Look.uvs` counts them: the sheet runs right to left (`place`).
    static func light(_ f: CityKit.Facade, bay c: Int) -> (light: UInt32, bright: CGFloat)? {
        let n = max(f.cells, 1)
        return lit(f, n - 1 - c % n, c / n % n)
    }

    /// Goes through every bay's parts in order, those the bay has; a pane's `bars` come after what's inside it.
    private static func each(_ f: CityKit.Facade, _ cell: CGFloat, _ part: (_ i: Int, _ j: Int, _ k: Int, _ p: CityKit.Facade.Part) -> Void,
                             bars: (CityKit.Facade.Part, CGRect) -> Void) {
        for j in 0..<f.cells {
            for i in 0..<f.cells {
                var panes: [CityKit.Facade.Part] = []
                func barred() {
                    for p in panes { bars(p, place(p.at, i, j, cell)) }
                    panes = []
                }
                for (n, p) in f.parts.enumerated() {
                    let k = p.key.map { 200 + $0 } ?? n
                    guard p.share >= 1 || Double(pick(i, j, k + 1300, 1000)) / 1000 < p.share else { continue }
                    if !p.inside, !p.glass { barred() }
                    part(i, j, k, p)
                    if p.bars != .zero { panes.append(p) }
                }
                barred()
            }
        }
    }

    /// The things of a part in bay (i, j), each with its rectangle and its colour: one, or its grid of them.
    private static func things(_ p: CityKit.Facade.Part, _ i: Int, _ j: Int, _ k: Int, _ cell: CGFloat, _ draw: (CGRect, UInt32) -> Void) {
        guard p.grid != SIMD2(1, 1) else { return draw(place(p.at, i, j, cell), p.colors[pick(i, j, k, p.colors.count)]) }
        let w = (p.at.z - p.at.x) / Double(p.grid.x), h = (p.at.w - p.at.y) / Double(p.grid.y)
        for y in 0..<p.grid.y {
            for x in 0..<p.grid.x {
                let q = k + 2000 + 97 * (y * p.grid.x + x), tall = h * (1 - p.gap) * (1 - p.uneven * Double(pick(i, j, q + 41, 100)) / 100)
                let left = p.at.x + w * (Double(x) + p.gap / 2), foot = p.at.y + h * Double(y + 1)
                draw(place(SIMD4(left, foot - tall, left + w * (1 - p.gap), foot), i, j, cell), p.colors[pick(i, j, q, p.colors.count)])
            }
        }
    }

    private static func fill(_ p: CityKit.Facade.Part, _ rect: CGRect, _ c: CGContext) {
        if p.round { c.fillEllipse(in: rect) } else { c.fill(rect) }
    }

    /// Where a part is on the sheet, which is laid the other way round: a wall's texture runs from the right to the left of
    /// whoever faces it (`CityBuild.walls`), and a facade's left is the left of whoever faces it.
    private static func place(_ at: SIMD4<Double>, _ i: Int, _ j: Int, _ cell: CGFloat) -> CGRect {
        CGRect(x: (CGFloat(i) + CGFloat(1 - at.z)) * cell, y: (CGFloat(j) + CGFloat(at.y)) * cell, width: CGFloat(at.z - at.x) * cell, height: CGFloat(at.w - at.y) * cell)
    }

    /// A part's glazing bars, about a thirtieth of the bay thick at most.
    private static func bars(_ p: CityKit.Facade.Part, _ rect: CGRect, _ c: CGContext) {
        let thick = max(rect.width / 40, 0.6)
        for n in 0..<p.bars.x {
            c.fill(CGRect(x: rect.minX + rect.width * CGFloat(n + 1) / CGFloat(p.bars.x + 1) - thick / 2, y: rect.minY, width: thick, height: rect.height))
        }
        for n in 0..<p.bars.y {
            c.fill(CGRect(x: rect.minX, y: rect.minY + rect.height * CGFloat(n + 1) / CGFloat(p.bars.y + 1) - thick / 2, width: rect.width, height: thick))
        }
    }

    /// Two colours, channel by channel: part way from one to the other, or one seen by the light of the other.
    private static func mix(_ a: UInt32, _ b: UInt32, _ k: CGFloat) -> UInt32 { channels(a, b) { $0 + ($1 - $0) * k } }
    private static func times(_ a: UInt32, _ b: UInt32) -> UInt32 { channels(a, b) { $0 * $1 / 255 } }
    private static func channels(_ a: UInt32, _ b: UInt32, _ f: (CGFloat, CGFloat) -> CGFloat) -> UInt32 {
        func channel(_ bits: UInt32) -> UInt32 { UInt32(f(CGFloat((a >> bits) & 0xFF), CGFloat((b >> bits) & 0xFF)).rounded()) << bits }
        return channel(16) | channel(8) | channel(0)
    }

    // MARK: The material

    /// The window shader's glass (`WorldShaders.windowGlass`) for a facade's own panes: the sky in each, more at a low angle,
    /// and the street across the way low down. From further off than the panes can be told apart the wall takes the share
    /// of it that its glass covers, so a glass tower doesn't go dull with distance. The parts in colours of their own
    /// (`own`) are freed of the building's. On the finer levels (wMisc.z) each pane hangs a little out of true, so no two
    /// hold the same piece of sky, the sun's shade falls across it from the wall it's set back in, and the wall is streaked
    /// and patched as weather leaves it.
    static func glass(_ f: CityKit.Facade) -> String {
        func n(_ x: Double) -> String { String(format: "%.4f", x) }
        // A part that reaches the bay's side runs on into the next. (Left for right, as `place` has it.)
        func edges(_ at: SIMD4<Double>) -> (half: String, mid: String) {
            let at = f.picture == nil ? at : SIMD4(1 - at.z, at.y, 1 - at.x, at.w)
            let x0 = at.z >= 1 ? -1 : 1 - at.z, x1 = at.x <= 0 ? 2 : 1 - at.x, y0 = at.y <= 0 ? -1 : at.y, y1 = at.w >= 1 ? 2 : at.w
            return ("float2(\(n((x1 - x0) / 2)), \(n((y1 - y0) / 2)))", "float2(\(n((x0 + x1) / 2)), \(n((y0 + y1) / 2)))")
        }
        func cover(_ parts: [CityKit.Facade.Part]) -> Double {
            min(parts.reduce(0.0) { $0 + ($1.at.z - $1.at.x) * ($1.at.w - $1.at.y) * Double($1.rows?.count ?? f.cells) / Double(f.cells) }, 1)
        }
        // How much of a part with a round top is under its arch.
        func arch(_ p: CityKit.Facade.Part, _ to: String) -> String {
            guard p.arch > 0 else { return "" }
            let e = edges(p.at), rise = p.arch * (p.at.w - p.at.y)
            return "{ float2 fcE = (fcAt - float2(\(e.mid).x, \(n(p.at.y + rise)))) / float2(\(e.half).x, \(n(rise))); \(to) *= fcE.y < 0.0 ? 1.0 - smoothstep(0.94, 1.06, length(fcE)) : 1.0; }"
        }
        // The parts of the row being drawn, each row's behind one test.
        func byRows(_ parts: [CityKit.Facade.Part], _ text: (CityKit.Facade.Part) -> String) -> String {
            var rows: [ClosedRange<Int>?] = []
            for p in parts where !rows.contains(p.rows) { rows.append(p.rows) }
            return rows.map { r in
                let all = parts.filter { $0.rows == r }.map(text).joined(separator: "\n")
                guard let r else { return all }
                return "        if (fcRow > \(n(Double(r.lowerBound) - 0.5)) && fcRow < \(n(Double(r.upperBound) + 0.5))) {\n\(all)\n        }"
            }.joined(separator: "\n")
        }
        let panes = f.parts.filter(\.glass), bare = f.own || f.greys ? [] : bareParts(f)
        let masks = byRows(panes) { p -> String in
            let e = edges(p.at)
            return """
                    { float2 fcM = smoothstep(-fcW, fcW, \(e.half) - abs(fcAt - \(e.mid))); float fcIn = fcM.x * fcM.y; \(arch(p, "fcIn"))
                      fcGlass = max(fcGlass, fcIn);
                      if (fcFine) { float2 fcS = smoothstep(-fcW, fcW, \(e.half) - abs(fcAt + fcMove - \(e.mid))); fcSun = max(fcSun, fcIn * fcS.x * fcS.y); } }
            """
        }
        let bared = byRows(bare) { p -> String in
            let e = edges(p.at)
            return "        { float2 fcM = smoothstep(-fcW, fcW, \(e.half) - abs(fcAt - \(e.mid))); float fcOwn = fcM.x * fcM.y; \(arch(p, "fcOwn")) fcBare = max(fcBare, fcOwn); }"
        }
        return """
        {
            float2 fcUV = _surface.diffuseTexcoord * \(n(Double(f.cells)));
            float2 fcFoot = fwidth(fcUV);
            if (wMisc.w < 0.5) {
                bool fcFine = wMisc.z > 0.5 && dist < 220.0;
                float2 fcAt = fract(fcUV);
                \(f.kinds.isEmpty ? "" : "float fcRow = floor(fract(_surface.diffuseTexcoord.y) * \(n(Double(f.cells))));")
                float2 fcW = max(fcFoot * 0.5, float2(0.004));
                float3 fcAlong = float3(-N.z, 0.0, N.x);
                float fcFace = dot(N, wSun.xyz);
                float2 fcMove = float2(dot(wSun.xyz, fcAlong) * \(n((f.picture == nil ? 1 : -1) * f.depth / f.bay)), -wSun.y * \(n(f.depth / f.storey))) / max(fcFace, 0.08);
                float fcGlass = 0.0, fcSun = 0.0, fcBare = 0.0;
                float fcNear = 1.0 - smoothstep(0.10, 0.40, max(fcFoot.x, fcFoot.y));
                if (fcNear > 0.0) {
        \(masks)
        \(bared)
                }
                // The rooms' light at night is in no building's colour, nor in the sun's shade.
                float3 fcRoom = _surface.emission.rgb * wLampCol.w;
                col -= fcRoom;
                \(f.day > 0 ? "fcRoom += _surface.emission.rgb * (\(n(f.day)) * (1.0 - wLampCol.w));" : "")
        \(bare.isEmpty ? "" : """
                fcBare = mix(\(n(cover(bare) * 0.6)), fcBare, fcNear);
                col *= mix(float3(1.0), 1.0 / max(in.bkTint, float3(0.04)), fcBare);
        """)
        \(!f.greys ? "" : """
                // (The picture's greys are the wall; what has a colour in it is in its own.)
                float3 fcInk = _surface.diffuse.rgb / max(in.bkTint, float3(0.04));
                float fcMost = max(max(fcInk.r, fcInk.g), fcInk.b), fcLeast = min(min(fcInk.r, fcInk.g), fcInk.b);
                fcBare = smoothstep(0.04, 0.14, (fcMost - fcLeast) / max(fcMost, 0.02));
                col *= mix(float3(1.0), 1.0 / max(in.bkTint, float3(0.04)), fcBare);
        """)
                if (fcFine) {
                    float fcClose = 1.0 - smoothstep(90.0, 220.0, dist);
                    col *= 1.0 - 0.52 * (fcGlass - fcSun) * fcNear * fcClose * smoothstep(0.0, 0.12, fcFace) * sunK;
                    float2 fcWall = float2(dot(P, fcAlong), P.y);
                    float fcRun = wTex.sample(bkS, fcWall * float2(0.21, 0.013)).a, fcPatch = wTex.sample(bkS, fcWall * 0.047).a;
                    float fcGrain = wTex.sample(bkS, fcWall * 0.41).g;
                    col *= 1.0 + (1.0 - max(fcGlass, fcBare)) * fcClose * ((fcRun - 0.5) * 0.30 + (fcPatch - 0.5) * 0.24 + (fcGrain - 0.5) * 0.22);
                }
                col += fcRoom;
                fcGlass = mix(\(n(cover(panes))), fcGlass, fcNear);
                float3 ray = reflect(V, N);
                if (fcFine) {
                    float2 fcPane = floor(fcUV);
                    float2 fcTilt = (float2(bkHash(fcPane), bkHash(fcPane + 17.0)) - 0.5) * fcNear;
                    ray = normalize(ray + fcAlong * (fcTilt.x * 0.10) + float3(0.0, fcTilt.y * 0.16, 0.0));
                }
                // How high what's in the glass stands across a street of 22 m: roofs up to about 15 m, the sky over them.
                float fcOver = P.y - C.y + 2.0 + 22.0 * ray.y / max(dot(ray, N), 0.10);
                // (No two of those roofs the same height.)
                if (fcFine) fcOver += (bkHash(float2(floor(dot(P, fcAlong) * 0.15), 5.0)) - 0.5) * 9.0;
                float3 fcSky = mix(wHorizon.rgb, wZenith.rgb, sqrt(saturate(ray.y * 1.2)));
                float3 fcStreet = wAmbGnd.rgb * 0.30 + wSunCol.rgb * (0.13 * saturate(-fcFace));
                if (fcFine) {
                    // The houses across the way, each as light as it is, with its floors; and the clouds over them, still as the
                    // sky's own nearly are, a pane's piece not quite its neighbour's.
                    float fcHouse = bkHash(float2(floor(dot(P, fcAlong) * 0.15), 9.0));
                    fcStreet *= (0.7 + 1.3 * fcHouse) * (1.0 - 0.14 * smoothstep(0.55, 0.7, fract(fcOver / 3.3)) * fcNear);
                    float fcCloud = wTex.sample(bkS, ray.xz / (abs(ray.y) + 0.35) * 0.16).a;
                    fcSky = mix(fcSky, wHorizon.rgb * 1.1, smoothstep(0.48, 0.70, fcCloud) * 0.8 * (1.0 - wLampCol.w));
                }
                float3 outside = mix(fcStreet, fcSky, smoothstep(9.0, 21.0, fcOver));
                float grazing = 1.0 - saturate(abs(dot(N, V)));
                float reflectance = min(\(n(f.reflect)) + 0.55 * grazing * grazing * grazing, 0.85);
                if (wMisc.z > 0.5) {
                    float glint = max(dot(ray, wSun.xyz), 0.0);
                    glint *= glint; glint *= glint; glint *= glint;
                    glint *= glint; glint *= glint;
                    outside += wSunCol.rgb * (glint * sunK * 0.50);
                }
                col = mix(col, outside, fcGlass * reflectance);
            }
        }
        """
    }

    /// The parts whose colours are their own, less those that lie inside another.
    static func bareParts(_ f: CityKit.Facade) -> [CityKit.Facade.Part] {
        let own = f.parts.filter { $0.own && $0.share >= 1 && $0.grid == SIMD2(1, 1) }
        func holds(_ a: SIMD4<Double>, _ b: SIMD4<Double>) -> Bool { a.x <= b.x && a.y <= b.y && a.z >= b.z && a.w >= b.w }
        return own.enumerated().filter { i, p in !own.enumerated().contains { j, q in j != i && q.arch == 0 && (q.rows == nil || q.rows == p.rows) && holds(q.at, p.at) && (q.at != p.at || j < i) } }.map(\.element)
    }

    /// The building's colour, a corner's own, for the shader to take away where a part is in colours of its own.
    static let tint = """
    #pragma varyings
    float3 bkTint;
    #pragma body
    out.bkTint = _geometry.color.rgb;
    """

    static func shader(_ f: CityKit.Facade) -> String {
        let s = WorldShaders.litShader(smooth: false, windows: true).replacingOccurrences(of: WorldShaders.windowGlass, with: glass(f))
        guard let r = s.range(of: "#pragma declaration") else { return s }
        return s.replacingCharacters(in: r, with: "#pragma varyings\nfloat3 bkTint;\n#pragma declaration")
    }

    // MARK: Laying one

    /// Whole bays of a facade over an upright rectangle `height` tall, from its foot at `a` (the right-hand end as you face
    /// it) to `b`, the first bay by `hash`.
    static func lay(_ kit: inout Landmarks.Kit, _ look: Look, _ a: SIMD3<Float>, _ b: SIMD3<Float>, height: Float, hash h: UInt32) {
        // (One shop's window all along, if the look says which it may be.)
        if !look.only.isEmpty {
            let c = look.only[Int(h >> 7) % look.only.count], across = max(Int(look.cells), 1), n = Int(Landmarks.facadeBays(simd_distance(a, b), spacing: look.bay))
            var one = look
            one.only = []
            for k in 0..<n {
                lay(&kit, one, a + (b - a) * (Float(k) / Float(n)), a + (b - a) * (Float(k + 1) / Float(n)), height: height, hash: UInt32(c % across) << 7 | UInt32(c / across) << 11)
            }
            return
        }
        let n = Landmarks.facadeBays(simd_distance(a, b), spacing: look.bay), from = Float((h >> 7) % 16), row = Float((h >> 11) % 16)
        let up = SIMD3<Float>(0, height, 0)
        func uv(_ x: Float, _ y: Float) -> SIMD2<Float> { SIMD2(from + x, row + y) / look.cells }
        func add(_ m: inout MeshData) {
            let i0 = m.vertex(a, .one, uv: uv(0, 1)), i1 = m.vertex(b, .one, uv: uv(n, 1))
            let i2 = m.vertex(a + up, .one, uv: uv(0, 0)), i3 = m.vertex(b + up, .one, uv: uv(n, 0))
            m.quad(i0, i1, i2, i3)
        }
        add(&kit.textured[look.key, default: MeshData()])
    }

    /// The sheets drawn so far, by the map's data and the facade's name: kept, as the world's own window sheets are.
    @MainActor private static var sheets: [String: (facade: CityKit.Facade, side: Int, day: UIImage, night: UIImage)] = [:]

    /// The world's material for the facade `key` of the kit of the map's data `data`, made once a world; the world's own
    /// windows if the kit hasn't got it.
    @MainActor static func material(_ key: String, data: String?, mats: WorldMaterials) -> SCNMaterial {
        guard let (name, _) = parts(key), let f = MapKits.city(data)?.kit.facades[name] else { return mats.windows }
        let id = "\(data ?? "")|\(name)"
        return mats.projected(prefix + id) { m in
            let side = mats.isFine ? f.fine ?? f.pixels : f.pixels
            m.shaderModifiers = [.geometry: tint, .fragment: shader(f)]
            m.isDoubleSided = mats.windows.isDoubleSided
            // (Its picture, where the kit gives one and it's there.)
            @MainActor func picture(_ name: String?, _ side: Int) -> MTLTexture? {
                guard let data, let name, let image = MapTextures.image(data, name) else { return nil }
                return MapTextures.gpu(image, srgb: true, side: side)
            }
            if let day = picture(f.picture, side) {
                m.diffuse.contents = day
                m.emission.contents = picture(f.night, side / 2) ?? UIColor.black
            } else {
                if sheets[id]?.facade != f || sheets[id]?.side != side { sheets[id] = (f, side, day(f, side: side), night(f)) }
                m.diffuse.contents = sheets[id]?.day
                m.emission.contents = sheets[id]?.night
            }
            for p in [m.diffuse, m.emission] {
                p.wrapS = .repeat
                p.wrapT = .repeat
                p.mipFilter = .linear
            }
            m.diffuse.maxAnisotropy = mats.windows.diffuse.maxAnisotropy
            m.emission.maxAnisotropy = mats.windows.emission.maxAnisotropy
        }
    }

    /// The facades among baked faces (`Landmarks.Built`), as nodes on their materials.
    @MainActor static func nodes(_ geos: [(key: String, box: GeometryBox)], world: WorldModel, mats: WorldMaterials, shadow: Bool) -> [SCNNode] {
        let data = world.design.dataFile
        return geos.filter { isFacade($0.key) }.map { $0.box.node(material($0.key, data: data, mats: mats), shadow: shadow) }
    }
}

extension CityLook {
    /// The kit's facade `name`, for the walls' builder; nil for none.
    func facade(_ name: String?) -> CityFacades.Look? {
        guard let name, let f = kit.facades[name] else { return nil }
        return CityFacades.Look(key: CityFacades.key(name, cells: f.cells), cells: Float(f.cells), bay: Float(f.bay), storey: Float(f.storey), own: f.own,
                                 sign: f.sign.map { SIMD2(Float($0.x), Float($0.y)) }, plain: build("facade.\(name)"),
                                 pictured: f.picture != nil, shops: f.shops, kinds: f.kinds)
    }
}

extension Landmarks.Kit {
    /// Its walls in facades, taken out of it (a far version's, drawn beside its windows).
    mutating func takeFacades() -> [String: MeshData] {
        let out = textured.filter { CityFacades.isFacade($0.key) }
        for key in out.keys { textured[key] = nil }
        return out
    }

    /// Its walls in facades back in the world's own windows, bay for bay, where nothing draws the facades (the map's table).
    mutating func foldFacades() {
        for (key, var m) in takeFacades().sorted(by: { $0.key < $1.key }) {
            let k = (CityFacades.parts(key)?.cells ?? 1) / Float(RetroTextures.windowCells)
            m.uvs = m.uvs.map { $0 * k }
            windows.append(m)
        }
    }
}
