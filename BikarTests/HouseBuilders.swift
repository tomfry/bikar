import Foundation
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The village houses, squares' buildings and furniture, boats and street things, built in code: the source the
/// village files are baked from (VillageExport, ModelExportList) and what they're proved against (HouseFileTests). The
/// app draws the files; nothing here is in it.
extension RouteDressing {
    typealias Place = Plot
    fileprivate static func hx(_ hex: UInt32, _ k: Float = 1) -> SIMD3<Float> { Atmosphere.lin(hex, k) }

    /// A window with its frame, lit or dark, standing just proud of a wall whose outward normal is `out`; shutters
    /// folded back beside it, and a painted or stone surround behind it, if the house has them.
    static func window(_ ch: inout Chunk, at p: SIMD3<Float>, out: SIMD3<Float>, up: Float, width: Float, height: Float,
                               shutter: SIMD3<Float>?, lit: Bool, surround: SIMD3<Float>? = nil) {
        let side = simd_normalize(simd_cross(SIMD3(0, 1, 0), out))
        let q = p + out * 0.05
        let col = lit ? hx(0xFFC870, 1.4) : hx(0x223040)
        let a = q - side * (width / 2), b = q + side * (width / 2), cc = a + SIMD3(0, height, 0), d = b + SIMD3(0, height, 0)
        ch.windows.panel(a, b, cc, d, col, uv: (SIMD2(0.97, 0.97), SIMD2(0.97, 0.97), SIMD2(0.97, 0.97), SIMD2(0.97, 0.97)))
        if lit { ch.glow.panel(a, b, cc, d, col * 0.5) }
        if let surround {
            let m: Float = 0.14, r = p + out * 0.03 - SIMD3(0, m, 0)
            let sa = r - side * (width / 2 + m), sb = r + side * (width / 2 + m), tall = SIMD3<Float>(0, height + 2 * m, 0)
            ch.props.panel(sa, sb, sa + tall, sb + tall, surround)
        }
        if let shutter { shutters(&ch, at: p + out * 0.02, out: out, width: width, height: height, shutter) }
        _ = up
    }

    /// Whether a look's walls are masonry (stone, brick, render, earth) rather than timber.
    static func masonry(_ m: BuildMat) -> Bool { ![.weatherboard, .logs, .battens].contains(m) }

    /// Two to four storeys at the kerb: rows of windows (shuttered and with surrounds where the place has them), a
    /// balcony on most, a plinth and a string course on some, a roof of the place's form, and sometimes a shop below
    /// with a striped awning and its name over the door.
    static func townhouse(_ ch: inout Chunk, base: SIMD3<Float>, yaw: Float, facing side: Float, frontage: Float, depth: Float,
                                  storeys: Int, lift: Float, look: HouseLook, shop: String?, rng: inout SeededRNG) {
        let pl = Place(base, yaw: yaw)
        let wall = look.wall
        let residentialFloor = Float.random(in: 2.9...3.3, using: &rng)
        // The fascia runs from 3.15 to 3.75 m. Reserve a taller shop floor
        // so the first balcony, mouldings and windows all clear it.
        let shopLift: Float = shop == nil ? 0 : 3.95 - residentialFloor
        let floor = residentialFloor
        let h = Float(storeys) * floor + lift + 0.3 + shopLift
        ch.props.box(base, SIMD3(depth, h, frontage), yaw: yaw, wall, uv: look.flatUV)
        let out = pl.right * -side   // towards the road
        let faceX = -side * (depth / 2)
        // A plinth of the place's stone, or a band of darker render, along the foot of the walls.
        if let socle = look.socle {
            ch.props.box(base, SIMD3(depth + 0.12, lift + 0.95, frontage + 0.12), yaw: yaw, socle.colour, uv: look.socleUV)
        }
        // A string course over the ground floor, on the front.
        if storeys >= 2, look.surrounds, Double.random(in: 0..<1, using: &rng) < 0.5 {
            ch.props.box(pl.at(faceX - side * 0.05, lift + floor + shopLift + 0.1, 0), SIMD3(0.14, 0.2, frontage + 0.02), yaw: yaw, look.trim)
        }
        let rise = houseRoof(&ch, base + SIMD3(0, h, 0), depth: depth, frontage: frontage, yaw: yaw, look: look)
        let cols = max(1, Int(frontage / 2.6))
        let surround = look.surrounds ? look.trim : nil
        let tallGround = shop == nil && Double.random(in: 0..<1, using: &rng) < 0.3
        for storey in 0..<storeys {
            let y0 = lift + shopLift + Float(storey) * floor + (storey == 0 ? 1.0 : 0.9)
            if storey == 0, shop != nil { continue }
            let wh: Float = storey == 0 && tallGround ? 1.6 : 1.3
            for k in 0..<cols {
                let z = (Float(k) + 0.5) / Float(cols) * frontage - frontage / 2
                let lit = Double.random(in: 0..<1, using: &rng) < 0.6
                window(&ch, at: pl.at(faceX, y0, z), out: out, up: y0, width: 0.9, height: wh, shutter: look.shutter, lit: lit, surround: surround)
            }
            // Back windows too, so the lanes behind read as streets.
            for k in 0..<max(1, cols - 1) {
                let z = (Float(k) + 0.5) / Float(max(1, cols - 1)) * frontage - frontage / 2
                window(&ch, at: pl.at(-faceX, y0, z), out: -out, up: y0, width: 0.9, height: 1.3, shutter: nil, lit: Double.random(in: 0..<1, using: &rng) < 0.4)
            }
        }
        // A balcony on the first floor with an iron railing, on most.
        if storeys >= 2, Double.random(in: 0..<1, using: &rng) < 0.6 {
            let y = lift + floor + shopLift + 0.1
            let bw = min(frontage * 0.6, 4.5)
            let centreZ = Float.random(in: -0.2...0.2, using: &rng) * frontage
            ch.props.box(pl.at(faceX - side * 0.6, y, centreZ), SIMD3(1.2, 0.18, bw), yaw: yaw, (look.socle?.colour ?? wall) * 0.9)
            let iron = hx(0x2A2A30)
            for z in stride(from: -bw / 2, through: bw / 2, by: 0.45) {
                ch.props.beam(pl.at(faceX - side * 1.15, y + 0.18, centreZ + z), pl.at(faceX - side * 1.15, y + 1.0, centreZ + z), width: 0.03, iron)
            }
            ch.props.beam(pl.at(faceX - side * 1.15, y + 1.0, centreZ - bw / 2), pl.at(faceX - side * 1.15, y + 1.0, centreZ + bw / 2), width: 0.05, iron)
            // Flowers on the rail.
            ch.props.box(pl.at(faceX - side * 1.1, y + 0.9, centreZ), SIMD3(0.3, 0.3, bw * 0.8), yaw: yaw, hx([0xE0506A, 0xF08A3A, 0xF4E07A, 0xD95A8A][Int.random(in: 0..<4, using: &rng)]))
        }
        // The door, in its surround, and the shop front.
        let doorZ: Float = shop == nil ? Float.random(in: -0.3...0.3, using: &rng) * frontage : -frontage * 0.3
        if let surround {
            let r = pl.at(faceX - side * 0.03, lift, doorZ)
            let s3 = pl.along * 0.7, up = SIMD3<Float>(0, 2.45, 0)
            ch.props.panel(r - s3, r + s3, r - s3 + up, r + s3 + up, surround)
        }
        ch.props.box(pl.at(faceX - side * 0.06, lift, doorZ), SIMD3(0.1, 2.2, 1.1), yaw: yaw, (look.shutter ?? hx(0x4A3A2E)) * 0.8)
        if let shop {
            let winW = frontage * 0.5
            let wc = pl.at(faceX, lift + 0.9, frontage * 0.15)
            window(&ch, at: wc, out: out, up: 0, width: winW, height: 1.7, shutter: nil, lit: true)
            // Striped awning over the window.
            let aw = frontage * 0.86, ay = lift + 2.9
            let stripes: [UInt32] = [[0xD93A3A, 0xF4F4F4], [0x2E6FB8, 0xF4F4F4], [0x3A8A5A, 0xF4EFC0], [0xE07A3A, 0xF4F4F4]][Int.random(in: 0..<4, using: &rng)]
            let n = max(4, Int(aw / 0.6))
            for k in 0..<n {
                let z0 = -aw / 2 + Float(k) * aw / Float(n), z1 = z0 + aw / Float(n)
                let col = hx(stripes[k % 2])
                let a = pl.at(faceX - side * 0.05, ay, z0), b = pl.at(faceX - side * 0.05, ay, z1)
                let c2 = pl.at(faceX - side * 1.7, ay - 0.7, z0), d2 = pl.at(faceX - side * 1.7, ay - 0.7, z1)
                ch.props.panel(a, b, c2, d2, col)
                ch.props.panel(c2, d2, c2 - SIMD3(0, 0.22, 0), d2 - SIMD3(0, 0.22, 0), col * 0.9)
            }
            ch.banners.append(Banner(art: .flat(shop, nil, fill: look.wallMat == .render ? 0x1A3A6A : 0x2A2A2A, text: 0xF4EFE2),
                                     position: pl.at(faceX - side * 0.08, ay + 0.55, 0), yaw: yawFacing(SIMD2(pl.right.x, pl.right.z) * side),
                                     width: min(frontage * 0.8, 6), height: 0.6))
            // A table and two chairs outside.
            let parasol = Double.random(in: 0..<1, using: &rng) < 0.6
            if !ch.standsInSolid(.round(.village, "table", pl.at(faceX - side * 2.6, lift, frontage * 0.3), radius: 1.0, height: 2.6)) {
                cafeTable(&ch, at: pl.at(faceX - side * 2.6, lift, frontage * 0.3), yaw: yaw, parasol: parasol, rng: &rng)
            }
        }
        // A chimney, somewhere along the ridge.
        let cz = Float.random(in: -0.35...0.35, using: &rng) * frontage
        ch.props.box(pl.at(depth * 0.2, h + rise * 0.4, cz), SIMD3(0.7, rise * 0.6 + 1.1, 0.7), yaw: yaw, look.chimneyColour, uv: look.chimneyUV)
    }

    /// A detached house in a garden: an L of two wings under roofs of the place's form, now and then a little tower,
    /// a pergola on the terrace, a pair of cypresses, a low wall of the local stone with a gate to the road.
    static func villa(_ ch: inout Chunk, base: SIMD3<Float>, yaw: Float, facing side: Float, frontage: Float, depth: Float,
                              lift: Float, look: HouseLook, rng: inout SeededRNG) {
        let pl = Place(base, yaw: yaw)
        let wall = look.wall
        let h: Float = 3.4 + lift
        let main = SIMD3(depth * 0.6, h, frontage), wing = SIMD3(depth * 0.5, h * 0.78, frontage * 0.45)
        let mainC = pl.at(depth * 0.2, 0, 0), wingC = pl.at(-depth * 0.2, 0, -frontage * 0.27)
        ch.props.box(mainC, main, yaw: yaw, wall, uv: look.flatUV)
        houseRoof(&ch, mainC + SIMD3(0, h, 0), depth: main.x, frontage: main.z, yaw: yaw, look: look)
        ch.props.box(wingC, wing, yaw: yaw, wall, uv: look.flatUV)
        houseRoof(&ch, wingC + SIMD3(0, wing.y, 0), depth: wing.x, frontage: wing.z, yaw: yaw, look: look, endOn: true)
        if let socle = look.socle {
            ch.props.box(mainC, SIMD3(main.x + 0.12, lift + 0.7, main.z + 0.12), yaw: yaw, socle.colour, uv: look.socleUV)
        }
        // A little tower over one end, where the place builds pitched roofs.
        if look.form != .flat, Double.random(in: 0..<1, using: &rng) < 0.22 {
            let tc = pl.at(depth * 0.2, 0, frontage * 0.3)
            ch.props.box(tc, SIMD3(3.0, h + 2.6, 3.0), yaw: yaw, wall, uv: look.flatUV)
            ch.props.hipRoof(tc + SIMD3(0, h + 2.6, 0), width: 3.0, depth: 3.0, rise: 1.2, yaw: yaw, overhang: 0.4, look.roof, uv: look.uv)
            window(&ch, at: tc + pl.right * (-side * 1.5) + SIMD3(0, h + 0.9, 0), out: pl.right * -side, up: 0, width: 0.8, height: 1.0,
                   shutter: look.shutter, lit: Double.random(in: 0..<1, using: &rng) < 0.6)
        }
        let out = pl.right * -side
        let surround = look.surrounds ? look.trim : nil
        for z in [-frontage * 0.3, 0, frontage * 0.3] {
            window(&ch, at: mainC + out * (main.x / 2) + SIMD3(0, lift + 1.0, 0) + pl.along * z, out: out, up: 0, width: 1.0, height: 1.3,
                   shutter: look.shutter, lit: Double.random(in: 0..<1, using: &rng) < 0.6, surround: surround)
        }
        // Pergola on the terrace in the L.
        let terr = pl.at(-depth * 0.2, lift, frontage * 0.25)
        let wood = hx(0x8A6A48)
        for (x, z) in [(-1.8, -1.6), (1.8, -1.6), (-1.8, 1.6), (1.8, 1.6)] as [(Float, Float)] {
            ch.props.box(terr + pl.right * x + pl.along * z, SIMD3(0.18, 2.5, 0.18), yaw: yaw, wood)
        }
        for z: Float in [-1.6, 1.6] { ch.props.beam(terr + pl.right * -2.0 + pl.along * z + SIMD3(0, 2.5, 0), terr + pl.right * 2.0 + pl.along * z + SIMD3(0, 2.5, 0), width: 0.12, wood) }
        for x in stride(from: Float(-1.8), through: 1.8, by: 0.6) { ch.props.beam(terr + pl.right * x + pl.along * -1.9 + SIMD3(0, 2.62, 0), terr + pl.right * x + pl.along * 1.9 + SIMD3(0, 2.62, 0), width: 0.08, wood) }
        ch.props.box(terr + SIMD3(0, 2.75, 0), SIMD3(3.6, 0.35, 3.4), yaw: yaw, hx(0x4C8C3C))   // the vine over it
        // Cypresses by the gate, a garden wall of the local stone along the road.
        let gateZ = Float.random(in: -0.3...0.3, using: &rng) * frontage
        let wallX = -side * (depth / 2 + 2.2)
        let stoneMat: BuildMat = look.socle?.mat ?? (masonry(look.wallMat) && look.wallMat != .render ? look.wallMat : .rubble)
        let stone = look.socle?.colour ?? (masonry(look.wallMat) && look.wallMat != .render ? wall : hx(0xC8BCA6))
        let stoneUV = BuildMat.uv(wall: stoneMat, roof: .screed, seed: look.seed)
        for (z0, z1) in [(-frontage / 2 - 1.5, gateZ - 1.0), (gateZ + 1.0, frontage / 2 + 1.5)] {
            let a = pl.at(wallX, lift - 0.1, z0), b = pl.at(wallX, lift - 0.1, z1)
            ch.props.box((a + b) / 2, SIMD3(0.4, 1.0, simd_distance(a, b)), yaw: yaw, stone, top: stone * 0.9, uv: stoneUV)
        }
        for z in [gateZ - 1.2, gateZ + 1.2] { ch.props.box(pl.at(wallX, lift - 0.1, z), SIMD3(0.5, 1.5, 0.5), yaw: yaw, stone * 0.95, uv: stoneUV) }
        let lib = PropKit.library
        for z in [gateZ - 2.4, gateZ + 2.4] {
            let q = pl.at(wallX + side * 1.2, lift - 0.1, z)
            ch.animated.append(lib.mesh(.cypress, far: false), .place(q, yaw: Float.random(in: 0...6.28, using: &rng), scale: Float.random(in: 0.85...1.1, using: &rng)), phase: Float.random(in: 0...7, using: &rng))
        }
    }

    /// A cottage of the place's own stone (or render, or brick): small deep windows, a big chimney, sometimes an
    /// outside stair to the upper door, a woodpile and an olive tree.
    static func stoneCottage(_ ch: inout Chunk, base: SIMD3<Float>, yaw: Float, facing side: Float, lift: Float, look: HouseLook, rng: inout SeededRNG) {
        let pl = Place(base, yaw: yaw)
        let w = Float.random(in: 6.5...8, using: &rng), d = Float.random(in: 7...8.5, using: &rng), h = Float.random(in: 3.0...3.8, using: &rng) + lift
        let stone = look.wall
        let endOn = Double.random(in: 0..<1, using: &rng) < 0.4
        ch.props.box(base, SIMD3(w, h + 0.2, d), yaw: yaw, stone, uv: look.flatUV)
        let rise = houseRoof(&ch, base + SIMD3(0, h + 0.2, 0), depth: w, frontage: d, yaw: yaw, look: look, endOn: endOn)
        ch.props.box(pl.at(w * 0.3, h + 0.2 + rise * 0.3, -d * 0.35), SIMD3(0.9, rise * 0.7 + 1.2, 0.9), yaw: yaw, look.chimneyColour, uv: look.chimneyUV)
        let out = pl.right * -side
        let surround = look.surrounds ? look.trim : nil
        for z in [-d * 0.28, d * 0.28] {
            window(&ch, at: pl.at(-side * (w / 2), lift + 1.0, z), out: out, up: 0, width: 0.7, height: 0.9, shutter: look.shutter ?? hx(0x5A4030),
                   lit: Double.random(in: 0..<1, using: &rng) < 0.6, surround: surround)
        }
        ch.props.box(pl.at(-side * (w / 2 + 0.05), lift, 0), SIMD3(0.1, 2.0, 1.0), yaw: yaw, (look.shutter ?? hx(0x5A4030)) * 0.85)
        // An outside stair up the side to a door on the upper floor, as the hill and island houses have.
        if h > 3.4, look.form != .flat || Double.random(in: 0..<1, using: &rng) < 0.5, Double.random(in: 0..<1, using: &rng) < 0.3 {
            let sideZ = d / 2 + 0.6
            for k in 0..<5 {
                let y = lift + Float(k) * 0.42
                ch.props.box(pl.at(-w * 0.3 + Float(k) * 0.55, y - 0.1, sideZ), SIMD3(0.6, 0.42, 1.1), yaw: yaw, stone * 0.92, uv: look.flatUV)
            }
        }
        // A woodpile against the wall and an olive tree.
        let pile = pl.at(side * 0, lift, d / 2 + 0.8)
        for k in 0..<6 {
            let dx: Float = (Float(k % 3) - 1) * 0.45
            let dy: Float = Float(k / 3) * 0.42 + 0.2
            let q: SIMD3<Float> = pile + pl.right * dx + SIMD3<Float>(0, dy, 0)
            ch.props.frustum(q - pl.along * 0.5, q + pl.along * 0.5, r0: 0.2, r1: 0.2, sides: 6, hx(0x7A5232), top: hx(0xC89A6A))
        }
        let tree = pl.at(side * (w / 2 + 2.5), lift - 0.1, -d * 0.2)
        ch.animated.append(PropKit.library.mesh(.olive, far: false), .place(tree, yaw: Float.random(in: 0...6.28, using: &rng), scale: 0.9), phase: Float.random(in: 0...7, using: &rng))
    }

    /// A farm at the edge of the village: house, barn and a yard with hay.
    static func farmhouse(_ ch: inout Chunk, base: SIMD3<Float>, yaw: Float, facing side: Float, lift: Float, look: HouseLook, rng: inout SeededRNG) {
        let pl = Place(base, yaw: yaw)
        stoneCottage(&ch, base: pl.at(0, 0, -3.5), yaw: yaw, facing: side, lift: lift, look: look, rng: &rng)
        barn(&ch, base: pl.at(side * 1.0, 0, 5.5), yaw: yaw + .pi / 2, facing: side, lift: lift, look: look, rng: &rng)
        let lib = PropKit.library
        for k in 0..<3 {
            let q = pl.at(side * Float.random(in: -4...4, using: &rng), lift - 0.1, Float(k) * 2.0 - 1)
            ch.props.append(lib.mesh(.haybale, far: false), .place(q, yaw: Float.random(in: 0...3, using: &rng), scale: 0.9))
        }
    }

    /// A barn: dark boards on a stone footing where timber's to hand, all stone where it isn't; a steep roof, big doors.
    static func barn(_ ch: inout Chunk, base: SIMD3<Float>, yaw: Float, facing side: Float, lift: Float, look: HouseLook, rng: inout SeededRNG) {
        let pl = Place(base, yaw: yaw)
        let w = Float.random(in: 9...12, using: &rng), d = Float.random(in: 7...9, using: &rng), h: Float = 4.2 + lift
        let timber = [BuildMat.logs, .weatherboard, .battens, .brick, .flint].contains(look.wallMat)
        let board = hx([0x5A3A28, 0x6A4430, 0x4A3024][Int.random(in: 0..<3, using: &rng)])
        let wall = timber ? board : (look.socle?.colour ?? look.wall)
        let wallMat: BuildMat = timber ? .battens : (look.wallMat == .render || look.wallMat == .limewash ? .rubble : look.wallMat)
        let footing = look.socle?.colour ?? hx(0xA8A49A)
        ch.props.box(base, SIMD3(w, 0.8, d), yaw: yaw, footing, uv: BuildMat.uv(wall: look.socle?.mat ?? .rubble, roof: .screed, seed: look.seed))
        ch.props.box(base + SIMD3(0, 0.8, 0), SIMD3(w, h - 0.8, d), yaw: yaw, wall, uv: look.uv(wallMat))
        ch.props.gable(base + SIMD3(0, h, 0), width: w, depth: d, rise: max(2.6, look.pitch * d * 0.7), yaw: yaw, look.roof, gableColor: wall,
                       overhang: max(0.6, look.eaves * 0.8), uv: look.uv(wallMat))
        ch.props.box(pl.at(-side * (w / 2 + 0.04), lift + 0.8, 0), SIMD3(0.1, 3.0, 3.2), yaw: yaw, board * 0.7)
        ch.props.beam(pl.at(-side * (w / 2 + 0.1), lift + 0.8, 0), pl.at(-side * (w / 2 + 0.1), lift + 3.8, 0), width: 0.08, hx(0xC8C0B0))
    }

    /// A mountain village house: a ground floor of the local stone, timber above (or, now and then, render) with a
    /// balcony right along the front, a wide roof of slabs or shingles on deep eaves, geraniums at every window.
    static func alpineHouse(_ ch: inout Chunk, base: SIMD3<Float>, yaw: Float, facing side: Float, frontage: Float, depth: Float,
                                    lift: Float, look: HouseLook, shop: String?, rng: inout SeededRNG) {
        let pl = Place(base, yaw: yaw)
        let stone = look.socle?.colour ?? hx(0xB8B0A4), timber = look.wall
        let g: Float = 2.6 + lift
        let upper: Float = Double.random(in: 0..<1, using: &rng) < 0.35 ? 5.6 : 3.0
        ch.props.box(base, SIMD3(depth, g, frontage), yaw: yaw, stone, uv: look.socleUV)
        ch.props.box(base + SIMD3(0, g, 0), SIMD3(depth, upper, frontage), yaw: yaw, timber, uv: look.uv)
        ch.props.gable(base + SIMD3(0, g + upper, 0), width: frontage, depth: depth, rise: look.pitch * depth / 2, yaw: yaw + .pi / 2,
                       look.roof, gableColor: timber, overhang: look.eaves, uv: look.uv)
        let out = pl.right * -side
        let faceX = -side * (depth / 2)
        // Balcony with a boarded front and flower boxes, on each timber storey.
        for (i, by) in ([g + 0.05] + (upper > 4 ? [g + 2.85] : [])).enumerated() {
            let rail = hx(0x7A4E2C)
            ch.props.box(pl.at(faceX - side * 0.7, by, 0), SIMD3(1.4, 0.16, frontage + 0.6), yaw: yaw, rail)
            ch.props.box(pl.at(faceX - side * 1.35, by + 0.16, 0), SIMD3(0.08, 0.9, frontage + 0.6), yaw: yaw, rail * 1.05, uv: look.uv(.battens))
            if i == 0 { ch.props.box(pl.at(faceX - side * 1.3, by + 1.0, 0), SIMD3(0.3, 0.3, frontage * 0.9), yaw: yaw, hx(0xE0506A)) }
        }
        let cols = max(2, Int(frontage / 2.8))
        for k in 0..<cols {
            let z = (Float(k) + 0.5) / Float(cols) * frontage - frontage / 2
            window(&ch, at: pl.at(faceX, g + 1.0, z), out: out, up: 0, width: 0.9, height: 1.1, shutter: look.shutter ?? hx(0x4A6A3A), lit: Double.random(in: 0..<1, using: &rng) < 0.7)
            if upper > 4 { window(&ch, at: pl.at(faceX, g + 3.8, z), out: out, up: 0, width: 0.8, height: 1.0, shutter: look.shutter, lit: Double.random(in: 0..<1, using: &rng) < 0.5) }
            if shop == nil { window(&ch, at: pl.at(faceX, lift + 0.9, z), out: out, up: 0, width: 0.8, height: 1.0, shutter: nil, lit: Double.random(in: 0..<1, using: &rng) < 0.5) }
        }
        ch.props.box(pl.at(faceX - side * 0.06, lift, frontage * 0.3), SIMD3(0.1, 2.1, 1.1), yaw: yaw, hx(0x4A3020))
        if let shop {
            window(&ch, at: pl.at(faceX, lift + 0.8, -frontage * 0.15), out: out, up: 0, width: frontage * 0.4, height: 1.5, shutter: nil, lit: true)
            ch.banners.append(Banner(art: .flat(shop, nil, fill: 0x4A3020, text: 0xF4E8C8), position: pl.at(faceX - side * 0.1, g - 0.55, 0),
                                     yaw: yawFacing(SIMD2(pl.right.x, pl.right.z) * side), width: min(frontage * 0.7, 5), height: 0.55))
            if !ch.standsInSolid(.round(.village, "table", pl.at(faceX - side * 2.8, lift, 0), radius: 1.0, height: 2.6)) {
                cafeTable(&ch, at: pl.at(faceX - side * 2.8, lift, 0), yaw: yaw, parasol: true, rng: &rng)
            }
        }
        ch.props.box(pl.at(depth * 0.2, g + upper + 0.6, frontage * 0.25), SIMD3(0.8, look.pitch * depth / 2 + 0.8, 0.8), yaw: yaw, stone, uv: look.socleUV)
    }

    /// A house by the lake with a porch along the front and a steep roof: weatherboarded where the place builds in
    /// timber, brick or flint where it doesn't.
    static func timberHouse(_ ch: inout Chunk, base: SIMD3<Float>, yaw: Float, facing side: Float, frontage: Float, depth: Float,
                                    lift: Float, look: HouseLook, shop: String?, rng: inout SeededRNG) {
        let pl = Place(base, yaw: yaw)
        let paint = look.wall
        let trim = look.trim, shingle = look.roof
        let h: Float = 3.2 + lift + (shop == nil ? 0 : 0.4)
        let endOn = Double.random(in: 0..<1, using: &rng) < 0.5
        ch.props.box(base, SIMD3(depth, h, frontage), yaw: yaw, paint, uv: look.uv)
        if let socle = look.socle { ch.props.box(base, SIMD3(depth + 0.1, lift + 0.6, frontage + 0.1), yaw: yaw, socle.colour, uv: look.socleUV) }
        let rise = houseRoof(&ch, base + SIMD3(0, h, 0), depth: depth, frontage: frontage, yaw: yaw, look: look, form: .gable, endOn: endOn)
        let out = pl.right * -side
        let faceX = -side * (depth / 2)
        // Porch along the front, built of timber: a boarded deck, posts carrying a beam, and a roof with some thickness to
        // it, the house's own covering above, a boarded soffit beneath and a fascia board round its edge.
        let py = lift + 0.3
        let timber = BuildMat.uv(wall: .battens, roof: .battens, seed: look.seed)
        ch.props.box(pl.at(faceX - side * 1.1, lift, 0), SIMD3(2.2, 0.3, frontage), yaw: yaw, hx(0x8A6A48), uv: timber)
        for z in stride(from: -frontage / 2 + 0.3, through: frontage / 2 - 0.3, by: max(1.5, frontage / 3)) {
            ch.props.box(pl.at(faceX - side * 2.1, py, z), SIMD3(0.18, 2.2, 0.18), yaw: yaw, trim, uv: timber)
            // A foot and a head to each post.
            ch.props.box(pl.at(faceX - side * 2.1, py, z), SIMD3(0.26, 0.12, 0.26), yaw: yaw, trim, uv: timber)
            ch.props.box(pl.at(faceX - side * 2.1, py + 2.1, z), SIMD3(0.26, 0.1, 0.26), yaw: yaw, trim, uv: timber)
        }
        ch.props.box(pl.at(faceX - side * 2.1, py + 2.2, 0), SIMD3(0.2, 0.2, frontage + 0.1), yaw: yaw, trim, uv: timber)
        let a = pl.at(faceX, h - 0.2, -frontage / 2 - 0.2), b = pl.at(faceX, h - 0.2, frontage / 2 + 0.2)
        let c2 = pl.at(faceX - side * 2.5, py + 2.52, -frontage / 2 - 0.2), d2 = pl.at(faceX - side * 2.5, py + 2.52, frontage / 2 + 0.2)
        let porchUV = look.roofOnlyUV
        if side > 0 { ch.props.panel(a, b, c2, d2, shingle, uv: (porchUV, porchUV, porchUV, porchUV)) } else { ch.props.panel(b, a, d2, c2, shingle, uv: (porchUV, porchUV, porchUV, porchUV)) }
        // Its thickness: the soffit under it, then the fascia along its front edge and up its two ends (drawn from both
        // sides: they're seen from the road and from the porch).
        let thick = SIMD3<Float>(0, 0.14, 0), drop = SIMD3<Float>(0, 0.22, 0)
        let t4 = (timber, timber, timber, timber)
        let soffit = trim * 0.86
        if side > 0 { ch.props.panel(b - thick, a - thick, d2 - thick, c2 - thick, soffit, uv: t4) } else { ch.props.panel(a - thick, b - thick, c2 - thick, d2 - thick, soffit, uv: t4) }
        for (p, q, r, s) in [(c2, d2, c2 - drop, d2 - drop), (a, c2, a - thick, c2 - drop), (d2, b, d2 - drop, b - thick)] {
            ch.props.panel(p, q, r, s, trim, uv: t4)
            ch.props.panel(q, p, s, r, trim, uv: t4)
        }
        for z in [-frontage * 0.3, frontage * 0.3] {
            window(&ch, at: pl.at(faceX, py + 0.8, z), out: out, up: 0, width: 1.0, height: 1.2, shutter: look.shutter, lit: Double.random(in: 0..<1, using: &rng) < 0.6,
                   surround: trim)
        }
        // A window in the gable over the porch, where the gable faces the road.
        if endOn { window(&ch, at: pl.at(faceX, h + rise * 0.25, 0), out: out, up: 0, width: 0.8, height: 0.9, shutter: nil, lit: Double.random(in: 0..<1, using: &rng) < 0.5, surround: trim) }
        ch.props.box(pl.at(faceX - side * 0.06, py, 0), SIMD3(0.1, 2.1, 1.0), yaw: yaw, hx(0x3A3A40))
        if let shop {
            ch.banners.append(Banner(art: .flat(shop, nil, fill: 0x2A3A4A, text: 0xF4F4F0), position: pl.at(faceX - side * 2.3, py + 2.7, 0),
                                     yaw: yawFacing(SIMD2(pl.right.x, pl.right.z) * side), width: min(frontage * 0.8, 5), height: 0.55))
        }
        // A rocking chair's worth of furniture: a bench on the porch.
        bench(&ch, pl.at(faceX - side * 1.0, py, frontage * 0.3), yaw: yaw + (side > 0 ? -.pi / 2 : .pi / 2))
        ch.props.box(pl.at(depth * 0.2, h + rise * 0.3, -frontage * 0.2), SIMD3(0.6, rise * 0.7 + 1.0, 0.6), yaw: yaw, look.chimneyColour, uv: look.chimneyUV)
    }

    /// A log cabin in the trees: log walls (the texture's courses; the ends crossing at the corners), a turf or
    /// shingle roof.
    static func cabin(_ ch: inout Chunk, base: SIMD3<Float>, yaw: Float, facing side: Float, look: HouseLook, rng: inout SeededRNG) {
        let pl = Place(base, yaw: yaw)
        let w: Float = 6, d: Float = 5.2, h: Float = 2.7
        let log = hx(0x7A5232), end = hx(0xC89A6A)
        let uv = BuildMat.uv(wall: .logs, roof: .shingle, seed: look.seed)
        ch.props.box(base, SIMD3(w, h + 0.2, d), yaw: yaw, log, uv: uv)
        // The log ends crossing at each corner.
        for (x, z) in [(-1, -1), (1, -1), (1, 1), (-1, 1)] as [(Float, Float)] {
            ch.props.box(pl.at(x * (w / 2 + 0.12), 0.1, z * (d / 2 + 0.12)), SIMD3(0.42, h, 0.42), yaw: yaw, end * 0.8, top: end, uv: uv)
        }
        ch.props.gable(base + SIMD3(0, h + 0.2, 0), width: w, depth: d, rise: 2.0, yaw: yaw, hx([0x4A5A3A, 0x5C4E42][Int.random(in: 0..<2, using: &rng)]), gableColor: log, overhang: 0.6, uv: uv)
        let out = pl.right * -side
        window(&ch, at: pl.at(-side * (w / 2), 1.0, 1.2), out: out, up: 0, width: 0.8, height: 0.8, shutter: nil, lit: Double.random(in: 0..<1, using: &rng) < 0.7)
        ch.props.box(pl.at(-side * (w / 2 + 0.05), 0, -1.0), SIMD3(0.1, 2.0, 0.9), yaw: yaw, hx(0x3A2A1A))
        ch.props.box(pl.at(w * 0.3, h + 1.0, -d * 0.3), SIMD3(0.6, 1.4, 0.6), yaw: yaw, hx(0x8A8078), uv: BuildMat.uv(wall: .rubble, roof: .screed, seed: look.seed))
    }

    /// A desert house of adobe: flat-roofed behind a parapet, the roof beams' ends standing out under it, sometimes a
    /// second storey set back, a shade roof on poles and a string of chillies drying.
    static func adobe(_ ch: inout Chunk, base: SIMD3<Float>, yaw: Float, facing side: Float, frontage: Float, depth: Float, lift: Float, look: HouseLook, rng: inout SeededRNG) {
        let pl = Place(base, yaw: yaw)
        let mud = look.wall
        let h: Float = 3.2 + lift
        ch.props.box(base, SIMD3(depth, h, frontage), yaw: yaw, mud, top: look.flat, uv: look.flatUV)
        ch.props.box(base + SIMD3(0, h, 0), SIMD3(depth + 0.2, 0.5, frontage + 0.2), yaw: yaw, mud * 0.97, top: look.flat * 0.95, uv: look.flatUV)
        let out = pl.right * -side
        let faceX = -side * (depth / 2)
        // The vigas: roof beams' ends through the front wall.
        let wood = hx(0x6A4E36)
        let n = max(3, Int(frontage / 1.8))
        for k in 0..<n {
            let z = (Float(k) + 0.5) / Float(n) * frontage - frontage / 2
            ch.props.beam(pl.at(faceX + side * 0.2, h - 0.25, z), pl.at(faceX - side * 0.55, h - 0.25, z), width: 0.18, wood)
        }
        // A second storey set back from the street.
        if Double.random(in: 0..<1, using: &rng) < 0.3 {
            let b2 = pl.at(side * depth * 0.2, h, 0)
            ch.props.box(b2, SIMD3(depth * 0.5, 2.8, frontage * 0.55), yaw: yaw, mud, top: look.flat, uv: look.flatUV)
            ch.props.box(b2 + SIMD3(0, 2.8, 0), SIMD3(depth * 0.5 + 0.16, 0.4, frontage * 0.55 + 0.16), yaw: yaw, mud * 0.97, uv: look.flatUV)
            window(&ch, at: b2 + out * (depth * 0.25) + SIMD3(0, 1.0, 0), out: out, up: 0, width: 0.7, height: 0.8, shutter: nil, lit: Double.random(in: 0..<1, using: &rng) < 0.5)
        }
        let shutter = look.shutter ?? hx(0x3A7A8A)
        for z in [-frontage * 0.3, frontage * 0.3] { window(&ch, at: pl.at(faceX, lift + 1.1, z), out: out, up: 0, width: 0.8, height: 0.9, shutter: shutter, lit: Double.random(in: 0..<1, using: &rng) < 0.5) }
        ch.props.box(pl.at(faceX - side * 0.06, lift, 0), SIMD3(0.1, 2.1, 1.0), yaw: yaw, shutter)
        // Shade roof on poles.
        for z: Float in [-frontage * 0.4, frontage * 0.4] { ch.props.box(pl.at(faceX - side * 2.4, lift, z), SIMD3(0.16, 2.6, 0.16), yaw: yaw, wood) }
        ch.props.box(pl.at(faceX - side * 1.3, lift + 2.6, 0), SIMD3(2.6, 0.12, frontage * 0.9), yaw: yaw, hx(0xB89A6A))
        for k in 0..<3 { ch.props.beam(pl.at(faceX - side * 1.6, lift + 2.3 - Float(k) * 0.3, -frontage * 0.3 + Float(k) * 0.4), pl.at(faceX - side * 1.6, lift + 1.4, -frontage * 0.3 + Float(k) * 0.4), width: 0.1, hx(0xD03020)) }
    }

    /// A boat shed by the shore, doors open to the water: painted boards under the place's roof.
    static func boatShed(_ ch: inout Chunk, base: SIMD3<Float>, yaw: Float, facing side: Float, look: HouseLook, rng: inout SeededRNG) {
        let pl = Place(base, yaw: yaw)
        let paint = hx([0x5A7A9A, 0x8A6A48, 0x7A8A6A, 0x3A4A5A][Int.random(in: 0..<4, using: &rng)])
        let uv = look.uv(.battens)
        ch.props.box(base, SIMD3(6, 3.0, 8), yaw: yaw, paint, uv: uv)
        ch.props.gable(base + SIMD3(0, 3.0, 0), width: 6, depth: 8, rise: 1.8, yaw: yaw, look.roof, gableColor: paint, overhang: 0.4, uv: uv)
        for k in 0..<4 {
            let q = pl.at(side * 4.2, 0.4, Float(k) * 1.6 - 2.4)
            ch.props.box(q, SIMD3(1.0, 0.8, 1.0), yaw: yaw + 0.3 * Float(k), k % 2 == 0 ? hx(0x4A6A8A) : hx(0xA87A4A))   // crates and pots
        }
    }

    static func codedSquare(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ anchor: VillageAnchor, rng: inout SeededRNG) {
        let hw = RouteMap.halfWidth
        let f = road.frame(anchor.s)
        let side = anchor.side
        let kind = anchor.village.place
        let yaw = yawFacing(f.d)
        let r3 = SIMD3(f.r.x, 0, f.r.y) * side, d3 = SIMD3(f.d.x, 0, f.d.y)
        let along: Float = kind == .market ? 34 : (kind == .desert ? 40 : 28), across: Float = kind == .market ? 28 : (kind == .desert ? 34 : 22)
        // Behind the race furniture's band, where there is one (RaceZones): the square opens off the crowd.
        let band = RaceZones.of(w).reach(road: road.id, s0: anchor.s - Double(along / 2 + 6), s1: anchor.s + Double(along / 2 + 6), side: side)
        let c0 = f.p + r3 * (max(hw + 0.8, band) + across / 2)
        let y = groundY(w, c0)
        guard let wl = w.waterLevel, y > wl + 0.8 else { return }
        let pl = Place(SIMD3(c0.x, y, c0.z), yaw: yaw)
        // No other road may cross the square or its furniture and hall (a 4 m grid over the lot, a few metres beyond
        // the paving; this road itself is left out).
        let reachX = across / 2 + 3, reachZ = along / 2 + 6
        var gx = -reachX
        while gx <= reachX {
            var gz = -reachZ
            while gz <= reachZ {
                if !clear(w, road, anchor.s, pl.at(gx, 0, gz), 0.5) { return }
                gz += 4
            }
            gx += 4
        }
        if kind == .desert { roadhouse(&ch, w, pl, side: side, rng: &rng); return }
        // The paving, raised a hand above the ground with a kerb.
        let pave = hx(kind == .alpine ? 0x9A9890 : 0xCFC4AE), kerb = hx(0xB8AE98)
        ch.props.box(pl.at(0, -0.4, 0), SIMD3(across, 0.55, along), yaw: yaw, kerb, top: pave)
        // Benches, lamps and trees round the edge.
        // What stands in the square keeps clear of the race furniture's band and of what's already there (`place`).
        let zones = RaceZones.of(w)
        for z: Float in [-along * 0.36, along * 0.36] {
            for x: Float in [-across * 0.38, across * 0.38] {
                let q = pl.at(x, 0.15, z)
                place(&ch, w, zones) { ornateLampAt(&$0, q, kind: kind) }
            }
            place(&ch, w, zones) { bench(&$0, pl.at(-across * 0.1, 0.15, z), yaw: yaw + .pi / 2) }
            place(&ch, w, zones) { bench(&$0, pl.at(across * 0.1, 0.15, z), yaw: yaw - .pi / 2) }
        }
        let lib = PropKit.library
        let treeKind: PropKit.Kind = kind == .alpine ? .fir : (kind == .lakeside ? .oak : (kind == .fishing ? .palm : .oak))
        for z: Float in [-along * 0.4, along * 0.4] {
            let q = pl.at(side * across * 0.42, 0.1, z)
            place(&ch, w, zones) {
                $0.animated.append(lib.mesh(treeKind, far: false), .place(q, yaw: Float.random(in: 0...6.28, using: &rng), scale: kind == .fishing ? 1.0 : 1.3), phase: Float.random(in: 0...7, using: &rng))
                $0.note(.round(.village, "tree", q, radius: 0.4, height: 8))
            }
        }
        // The centre piece.
        switch kind {
        case .alpine:
            place(&ch, w, zones) { trough(&$0, pl.at(0, 0.15, 0), yaw: yaw) }
            place(&ch, w, zones) { maypole(&$0, pl.at(0, 0.15, along * 0.3), rng: &rng) }
        case .lakeside:
            place(&ch, w, zones) { flagpole(&$0, pl.at(0, 0.15, -along * 0.2)) }
            place(&ch, w, zones) { kiosk(&$0, pl.at(side * across * 0.15, 0.15, along * 0.2), yaw: yaw, rng: &rng) }
        default: place(&ch, w, zones) { fountain(&$0, pl.at(0, 0.15, 0), big: kind == .market, rng: &rng) }
        }
        // The great building across the square, facing the road.
        let backX = across / 2 + 1.5
        switch kind {
        case .market:
            townHall(&ch, w, pl.at(side * (backX + 7), 0, 0), yaw: yaw, facing: side, rng: &rng)
            for z: Float in [-along * 0.25, 0, along * 0.25] { place(&ch, w, zones) { marketStall(&$0, pl.at(-side * across * 0.25, 0.15, z), yaw: yaw, rng: &rng) } }
        case .hill: campanile(&ch, w, pl.at(side * (backX + 6), 0, 0), yaw: yaw, facing: side, rng: &rng)
        case .fishing where anchor.village.name == "Faro":
            // Faro is the lighthouse village: the light stands over its square, with the keeper's cottage beside it.
            let foot = pl.at(side * (backX + 6), 0, 0)
            lighthouse(&ch, at: SIMD3(foot.x, groundY(w, foot) - 0.3, foot.z))
            let cot = pl.at(side * (backX + 4), 0, along * 0.3)
            let cotBase = SIMD3(cot.x, groundY(w, cot) - 0.3, cot.z)
            cottage(&ch, base: cotBase, yaw: yaw, look: HouseStyles.look(w, at: cotBase), rng: &rng)
        case .fishing: chapel(&ch, w, pl.at(side * (backX + 5), 0, 0), yaw: yaw, facing: side, rng: &rng)
        case .alpine: onionChurch(&ch, w, pl.at(side * (backX + 6), 0, 0), yaw: yaw, facing: side, rng: &rng)
        case .lakeside: boathouse(&ch, w, pl.at(side * (backX + 6), 0, 0), yaw: yaw, facing: side, rng: &rng)
        default: break
        }
        // A café terrace on the sunny flank.
        if kind != .lakeside {
            for k in 0..<4 {
                let q = pl.at(-side * (across * 0.28 - Float(k % 2) * 3.2), 0.15, -along * 0.25 + Float(k / 2) * 3.2)
                place(&ch, w, zones) { cafeTable(&$0, at: q, yaw: yaw, parasol: true, rng: &rng) }
            }
        }
        // Locals in the square.
        for _ in 0..<Int.random(in: 4...8, using: &rng) {
            let q = pl.at(Float.random(in: -across * 0.4...across * 0.4, using: &rng), 0.15, Float.random(in: -along * 0.4...along * 0.4, using: &rng))
            ch.crowd.append(q)
        }
    }

    /// A tiered fountain: a stone basin, a column with two bowls, water glowing faintly blue.
    static func fountain(_ ch: inout Chunk, _ p: SIMD3<Float>, big: Bool, rng: inout SeededRNG) {
        let stone = hx(0xD8D0C0), water = hx(0x4AA8E0, 1.2)
        let r: Float = big ? 3.4 : 2.4
        ch.note(.round(.village, "fountain", p, radius: r, height: 4.5))
        ch.props.prism(p, r0: r, r1: r * 0.96, height: 0.75, sides: 12, stone, top: stone)
        ch.props.prism(p + SIMD3(0, 0.75, 0), r0: r * 0.85, r1: r * 0.85, height: 0.02, sides: 12, water * 0.6)
        ch.glow.prism(p + SIMD3(0, 0.78, 0), r0: r * 0.8, r1: r * 0.8, height: 0.01, sides: 12, water * 0.25)
        ch.props.prism(p + SIMD3(0, 0.75, 0), r0: 0.42, r1: 0.3, height: 1.6, sides: 8, stone * 0.95)
        ch.props.frustum(p + SIMD3(0, 2.3, 0), p + SIMD3(0, 2.75, 0), r0: 0.3, r1: r * 0.42, sides: 10, stone)
        ch.props.prism(p + SIMD3(0, 2.75, 0), r0: r * 0.42, r1: r * 0.42, height: 0.1, sides: 10, water * 0.6)
        ch.props.prism(p + SIMD3(0, 2.8, 0), r0: 0.22, r1: 0.14, height: 1.0, sides: 8, stone * 0.95)
        ch.props.frustum(p + SIMD3(0, 3.7, 0), p + SIMD3(0, 4.0, 0), r0: 0.14, r1: r * 0.2, sides: 8, stone)
        ch.props.prism(p + SIMD3(0, 4.0, 0), r0: 0.1, r1: 0.0, height: 0.5, sides: 6, stone)
        // Falling water: thin glowing threads from the bowls.
        for k in 0..<6 {
            let a = Float(k) / 6 * 2 * .pi
            let o = SIMD3(cos(a), 0, sin(a))
            ch.glow.beam(p + o * (r * 0.4) + SIMD3(0, 2.7, 0), p + o * (r * 0.55) + SIMD3(0, 0.8, 0), width: 0.04, water * 0.6)
        }
        halo(&ch, p + SIMD3(0, 1.4, 0), color: water * 0.12, size: r * 0.8)
        _ = rng
    }

    /// An alpine trough fountain: a long stone basin fed by a spout on a carved post.
    static func trough(_ ch: inout Chunk, _ p: SIMD3<Float>, yaw: Float) {
        let pl = Place(p, yaw: yaw)
        let stone = hx(0xA8A49C), water = hx(0x4AA8E0, 1.2)
        ch.props.box(p, SIMD3(1.4, 0.9, 4.2), yaw: yaw, stone, top: stone)
        ch.note(.box(.village, "fountain", pl.at(0, 0, 0.3), SIMD3(1.4, 2.0, 4.9), yaw: yaw))
        ch.props.box(p + SIMD3(0, 0.9, 0), SIMD3(1.1, 0.02, 3.9), yaw: yaw, water * 0.6)
        ch.props.box(pl.at(0, 0, 2.4), SIMD3(0.4, 2.0, 0.4), yaw: yaw, stone * 0.9)
        ch.props.beam(pl.at(0, 1.7, 2.2), pl.at(0, 1.7, 1.4), width: 0.08, hx(0x6A6A70))
        ch.glow.beam(pl.at(0, 1.66, 1.4), pl.at(0, 0.95, 1.3), width: 0.04, water * 0.6)
    }

    /// A maypole with ribbons.
    static func maypole(_ ch: inout Chunk, _ p: SIMD3<Float>, rng: inout SeededRNG) {
        ch.props.prism(p, r0: 0.14, r1: 0.1, height: 11, sides: 6, hx(0xE8E0D0))
        ch.note(.round(.village, "maypole", p, radius: 2.4, height: 11))
        let colors: [UInt32] = [0xD93A3A, 0xF4F4F4, 0x2E6FB8, 0xF4D03A, 0x3A8A5A, 0xE07A3A]
        for k in 0..<6 {
            let a = Float(k) / 6 * 2 * .pi
            let foot = p + SIMD3(cos(a), 0, sin(a)) * 2.2
            ch.props.beam(p + SIMD3(0, 10.4, 0), foot + SIMD3(0, 0.3, 0), width: 0.04, hx(colors[k]))
            ch.props.box(foot, SIMD3(0.3, 0.3, 0.3), yaw: a, hx(0x6A4E36))
        }
        ch.props.prism(p + SIMD3(0, 10.4, 0), r0: 0.9, r1: 0.9, height: 0.08, sides: 8, hx(0x3A8A5A))
        _ = rng
    }

    static func flagpole(_ ch: inout Chunk, _ p: SIMD3<Float>) {
        ch.props.prism(p, r0: 0.09, r1: 0.06, height: 9, sides: 5, hx(0xE8E8EC))
        ch.props.box(p, SIMD3(1.2, 0.3, 1.2), yaw: 0, hx(0xA8A49A))
        ch.note(.box(.village, "flag", p, SIMD3(1.2, 9, 1.2), yaw: 0))
        let col = hx(0x22E4FF, 1.2)
        for k in 0..<5 {
            let u0 = Float(k) / 5, u1 = Float(k + 1) / 5
            let i0 = ch.animated.vertex(p + SIMD3(0, 8.6 - u0 * 0.0, 0) + SIMD3(u0 * 2.2, -u0 * 0.3, 0), col, uv: SIMD2(u0, 4.0 + u0 * 0.98))
            let i1 = ch.animated.vertex(p + SIMD3(u1 * 2.2, 8.6 - u1 * 0.3, 0), col, uv: SIMD2(u1, 4.0 + u1 * 0.98))
            let i2 = ch.animated.vertex(p + SIMD3(u0 * 2.2, 7.4 - u0 * 0.3, 0), col * 0.9, uv: SIMD2(u0, 4.0 + u0 * 0.98))
            let i3 = ch.animated.vertex(p + SIMD3(u1 * 2.2, 7.4 - u1 * 0.3, 0), col * 0.9, uv: SIMD2(u1, 4.0 + u1 * 0.98))
            ch.animated.quad(i0, i1, i2, i3)
        }
    }

    /// An ice-cream kiosk with a striped roof.
    static func kiosk(_ ch: inout Chunk, _ p: SIMD3<Float>, yaw: Float, rng: inout SeededRNG) {
        ch.props.box(p, SIMD3(2.6, 2.3, 2.6), yaw: yaw, hx(0xF4EFE2))
        ch.note(.box(.village, "kiosk", p, SIMD3(2.6, 3.5, 2.6), yaw: yaw))
        ch.props.prism(p + SIMD3(0, 2.3, 0), r0: 2.1, r1: 0.1, height: 1.2, sides: 8, hx(0xE05A7A), twist: yaw)
        window(&ch, at: Place(p, yaw: yaw).at(-1.3, 1.0, 0), out: Place(p, yaw: yaw).right * -1, up: 0, width: 1.6, height: 0.9, shutter: nil, lit: true)
        ch.banners.append(Banner(art: .flat("GELATO", nil, fill: 0xE05A7A, text: 0xFFFFFF), position: Place(p, yaw: yaw).at(-1.35, 2.05, 0),
                                 yaw: yawFacing(SIMD2(Place(p, yaw: yaw).right.x, Place(p, yaw: yaw).right.z)), width: 1.8, height: 0.4))
        _ = rng
    }

    /// The town hall: a symmetrical front with an arcade of arches, a pediment, a clock tower with a lit face and a flag.
    static func townHall(_ ch: inout Chunk, _ w: WorldModel, _ p: SIMD3<Float>, yaw: Float, facing side: Float, rng: inout SeededRNG) {
        let pl = Place(p, yaw: yaw)
        let stone = hx(0xB4603E), trim = hx(0xF4EEE2), roof = hx(0x5A5E6A)
        // The market town's own brick, with stone dressings and a slate roof.
        let hallUV = BuildMat.uv(wall: .brick, roof: .slate, seed: 0.3), dressed = BuildMat.uv(wall: .ashlar, roof: .slate, seed: 0.6)
        let width: Float = 24, depth: Float = 12, h: Float = 9.5
        let y = groundY(w, p) - 0.4
        let base = SIMD3(p.x, y, p.z)
        let bl = Place(base, yaw: yaw)
        ch.props.box(base, SIMD3(depth, h, width), yaw: yaw, stone, uv: hallUV)
        ch.props.hipRoof(base + SIMD3(0, h, 0), width: depth, depth: width, rise: 3.0, yaw: yaw, overhang: 0.5, roof, uv: hallUV)
        let faceX = -side * (depth / 2)
        let out = pl.right * -side
        // Arcade: columns and arches along the ground floor.
        for k in 0...6 {
            let z = Float(k) / 6 * (width - 3) - (width - 3) / 2
            ch.props.box(bl.at(faceX - side * 1.6, 0, z), SIMD3(0.6, 4.2, 0.6), yaw: yaw, trim, uv: dressed)
        }
        ch.props.box(bl.at(faceX - side * 1.6, 4.2, 0), SIMD3(1.0, 0.5, width - 2), yaw: yaw, trim, uv: dressed)
        ch.props.box(bl.at(faceX - side * 1.0, 4.7, 0), SIMD3(2.4, 0.25, width - 2), yaw: yaw, stone * 0.95)   // the arcade's roof
        for k in 0..<6 {
            let z = (Float(k) + 0.5) / 6 * (width - 3) - (width - 3) / 2
            window(&ch, at: bl.at(faceX, 5.6, z), out: out, up: 0, width: 1.3, height: 2.2, shutter: nil, lit: Double.random(in: 0..<1, using: &rng) < 0.7)
            ch.props.box(bl.at(faceX - side * 0.1, 7.8, z), SIMD3(0.2, 0.3, 1.9), yaw: yaw, trim)   // pediments over the windows
        }
        // Pediment and the clock tower.
        let pedi = bl.at(faceX - side * 0.2, h, 0)
        let a = pedi - pl.along * 4.5, b = pedi + pl.along * 4.5, apex = pedi + SIMD3(0, 2.6, 0)
        let ia = ch.props.vertex(a, trim), ib = ch.props.vertex(b, trim), ic = ch.props.vertex(apex, trim)
        if side > 0 { ch.props.tri(ia, ib, ic) } else { ch.props.tri(ib, ia, ic) }
        let tower = bl.at(0, h, 0)
        ch.props.box(tower, SIMD3(4, 7, 4), yaw: yaw, stone, uv: hallUV)
        ch.props.prism(tower + SIMD3(0, 7, 0), r0: 2.9, r1: 0, height: 3.4, sides: 4, roof, uv: BuildMat.uv(wall: .slate, roof: .slate), twist: yaw + .pi / 4)
        for dir: Float in [-1, 1] {
            let face = tower + pl.right * dir * 2.02 + SIMD3(0, 5.0, 0)
            ch.glow.prism(face - SIMD3(0, 1.0, 0), r0: 1.0, r1: 1.0, height: 0.02, sides: 12, hx(0xFFF4D0, 1.4))
        }
        ch.props.beam(tower + SIMD3(0, 10.4, 0), tower + SIMD3(0, 13.4, 0), width: 0.08, trim)
        flag(&ch, tower + SIMD3(0, 12.6, 0), along: pl.along, rng: &rng)
        // Steps down to the square.
        for k in 0..<3 { ch.props.box(bl.at(faceX - side * (2.5 + Float(k) * 0.4), 0.3 - Float(k) * 0.12 - 0.3, 0), SIMD3(0.4, 0.12 * Float(3 - k), 8), yaw: yaw, trim) }
    }

    /// A national flag flying from a pole's top.
    private static func flag(_ ch: inout Chunk, _ top: SIMD3<Float>, along: SIMD3<Float>, rng: inout SeededRNG) {
        let col = hx([0xE0203A, 0xFFFFFF, 0x2B59FF][Int.random(in: 0..<3, using: &rng)])
        let phase = Float.random(in: 0...1, using: &rng)
        let i0 = ch.animated.vertex(top, col, uv: SIMD2(phase, 4))
        let i1 = ch.animated.vertex(top + along * 2.2, col, uv: SIMD2(phase, 4.98))
        let i2 = ch.animated.vertex(top - SIMD3(0, 1.3, 0), col, uv: SIMD2(phase, 4))
        let i3 = ch.animated.vertex(top - SIMD3(0, 1.3, 0) + along * 2.2, col, uv: SIMD2(phase, 4.98))
        ch.animated.quad(i2, i3, i0, i1)
    }

    /// A hill village's church: nave, apse and a square campanile with arched bell openings and a terracotta roof.
    static func campanile(_ ch: inout Chunk, _ w: WorldModel, _ p: SIMD3<Float>, yaw: Float, facing side: Float, rng: inout SeededRNG) {
        let pl = Place(p, yaw: yaw)
        let stone = hx(0xE2D4B8), roof = hx(0xB0603C)
        let churchUV = BuildMat.uv(wall: .ashlar, roof: .pantile, seed: 0.4)
        let y = groundY(w, p) - 0.4
        let base = SIMD3(p.x, y, p.z)
        let bl = Place(base, yaw: yaw)
        ch.props.box(base, SIMD3(10, 7, 18), yaw: yaw, stone, uv: churchUV)
        ch.props.gable(base + SIMD3(0, 7, 0), width: 18, depth: 10, rise: 3.6, yaw: yaw + .pi / 2, roof, gableColor: stone, overhang: 0.5, uv: churchUV)
        ch.props.prism(bl.at(0, 0, 9.5), r0: 4.2, r1: 4.2, height: 6.2, sides: 8, stone, uv: churchUV)   // the apse
        ch.props.prism(bl.at(0, 6.2, 9.5), r0: 4.4, r1: 0.2, height: 2.4, sides: 8, roof, uv: churchUV)
        let out = pl.right * -side
        let faceX = -side * 5
        // Rose window and door on the front.
        ch.glow.prism(bl.at(faceX - side * 0.05, 4.4, -2.0) , r0: 1.0, r1: 1.0, height: 0.02, sides: 12, hx(0x7A3AA0, 1.2))
        ch.props.box(bl.at(faceX - side * 0.05, 0, -2.0), SIMD3(0.1, 3.0, 1.8), yaw: yaw, hx(0x5A4030))
        for z: Float in [2.0, 6.0] { window(&ch, at: bl.at(faceX, 3.2, z), out: out, up: 0, width: 0.7, height: 2.2, shutter: nil, lit: true) }
        // The campanile at the road end.
        let tower = bl.at(side * 2.0, 0, -11.5)
        ch.props.box(tower, SIMD3(4.4, 20, 4.4), yaw: yaw, stone, uv: churchUV)
        for k in 0..<4 {
            let a = yaw + Float(k) * .pi / 2
            let o = SIMD3(cos(a), 0, -sin(a)) * 2.22
            ch.glow.box(tower + o + SIMD3(0, 15.5, 0), SIMD3(1.2, 2.6, 0.1), yaw: a, hx(0x1A1A24, 0.4))
            ch.props.box(tower + o * 0.995 + SIMD3(0, 14.2, 0), SIMD3(2.0, 0.3, 0.3), yaw: a, stone * 0.9)
        }
        ch.props.box(tower + SIMD3(0, 20, 0), SIMD3(5.0, 0.4, 5.0), yaw: yaw, stone * 0.95)
        ch.props.prism(tower + SIMD3(0, 20.4, 0), r0: 3.4, r1: 0, height: 3.0, sides: 4, roof, uv: churchUV, twist: yaw + .pi / 4)
        ch.props.beam(tower + SIMD3(0, 23.3, 0), tower + SIMD3(0, 24.6, 0), width: 0.08, hx(0xD8B040))
        ch.props.beam(tower + SIMD3(-0.4, 24.2, 0), tower + SIMD3(0.4, 24.2, 0), width: 0.08, hx(0xD8B040))
        // A bell.
        ch.props.frustum(tower + SIMD3(0, 16.6, 0), tower + SIMD3(0, 15.6, 0), r0: 0.25, r1: 0.5, sides: 8, hx(0xB89A50))
        _ = rng
    }

    /// A whitewashed chapel with a blue dome and a bell gable, as the islands build them.
    static func chapel(_ ch: inout Chunk, _ w: WorldModel, _ p: SIMD3<Float>, yaw: Float, facing side: Float, rng: inout SeededRNG) {
        let pl = Place(p, yaw: yaw)
        let white = hx(0xF6F3EC), blue = hx(0x2A6CC0)
        let washUV = BuildMat.uv(wall: .limewash, roof: .screed, seed: 0.2)
        let y = groundY(w, p) - 0.4
        let base = SIMD3(p.x, y, p.z)
        let bl = Place(base, yaw: yaw)
        ch.props.box(base, SIMD3(8, 5.5, 13), yaw: yaw, white, uv: washUV)
        ch.props.box(base + SIMD3(0, 5.5, 0), SIMD3(8.4, 0.4, 13.4), yaw: yaw, white, uv: washUV)
        ch.props.prism(bl.at(0, 5.9, 2.0), r0: 3.2, r1: 3.2, height: 1.0, sides: 12, white)
        var rng2 = rng
        ch.props.blob(bl.at(0, 6.9, 2.0), radius: SIMD3(3.2, 2.4, 3.2), blue, rng: &rng2, jitter: 0.02)
        ch.props.beam(bl.at(0, 9.3, 2.0), bl.at(0, 10.4, 2.0), width: 0.08, hx(0xD8B040))
        // Bell gable at the front with two bells.
        let gable = bl.at(0, 5.9, -5.5)
        ch.props.box(gable, SIMD3(0.8, 3.2, 4.0), yaw: yaw, white)
        for z: Float in [-1.0, 1.0] {
            ch.glow.box(gable + pl.along * z + SIMD3(0, 1.0, 0), SIMD3(0.9, 1.6, 0.9), yaw: yaw, hx(0x1A2A40, 0.5))
            ch.props.frustum(gable + pl.along * z + SIMD3(0, 2.0, 0), gable + pl.along * z + SIMD3(0, 1.3, 0), r0: 0.18, r1: 0.36, sides: 8, hx(0xB89A50))
        }
        ch.props.prism(gable + SIMD3(0, 3.2, 0), r0: 0.5, r1: 0, height: 0.8, sides: 4, white, twist: yaw + .pi / 4)
        let out = pl.right * -side
        ch.props.box(bl.at(-side * 4.05, 0, -2.5), SIMD3(0.1, 2.8, 1.6), yaw: yaw, blue * 0.8)
        for z: Float in [0.5, 3.5] { window(&ch, at: bl.at(-side * 4.0, 2.2, z), out: out, up: 0, width: 0.6, height: 1.8, shutter: nil, lit: true) }
        rng = rng2
    }

    /// A mountain church with a slender tower and an onion dome.
    static func onionChurch(_ ch: inout Chunk, _ w: WorldModel, _ p: SIMD3<Float>, yaw: Float, facing side: Float, rng: inout SeededRNG) {
        let pl = Place(p, yaw: yaw)
        let wall = hx(0xF2EBDD), roof = hx(0x6A4A3A), copper = hx(0x5A8A7A)
        let churchUV = BuildMat.uv(wall: .render, roof: .shingle, seed: 0.5)
        let y = groundY(w, p) - 0.4
        let base = SIMD3(p.x, y, p.z)
        let bl = Place(base, yaw: yaw)
        ch.props.box(base, SIMD3(9, 6.5, 16), yaw: yaw, wall, uv: churchUV)
        ch.props.gable(base + SIMD3(0, 6.5, 0), width: 16, depth: 9, rise: 4.5, yaw: yaw + .pi / 2, roof, gableColor: wall, overhang: 0.8, uv: churchUV)
        let tower = bl.at(0, 0, -10)
        ch.props.box(tower, SIMD3(3.8, 16, 3.8), yaw: yaw, wall, uv: churchUV)
        for k in 0..<4 {
            let a = yaw + Float(k) * .pi / 2
            let o = SIMD3(cos(a), 0, -sin(a)) * 1.92
            ch.glow.box(tower + o + SIMD3(0, 12.5, 0), SIMD3(1.0, 2.0, 0.1), yaw: a, hx(0x1A1A24, 0.4))
            ch.glow.prism(tower + o + SIMD3(0, 10.0, 0), r0: 0.7, r1: 0.7, height: 0.02, sides: 12, hx(0xFFF4D0, 1.2))
        }
        var rng2 = rng
        ch.props.prism(tower + SIMD3(0, 16, 0), r0: 2.4, r1: 2.0, height: 1.0, sides: 8, copper)
        ch.props.blob(tower + SIMD3(0, 18.4, 0), radius: SIMD3(2.3, 2.0, 2.3), copper, rng: &rng2, jitter: 0.02)
        ch.props.prism(tower + SIMD3(0, 19.6, 0), r0: 1.2, r1: 0, height: 3.4, sides: 8, copper)
        ch.props.beam(tower + SIMD3(0, 23, 0), tower + SIMD3(0, 24.4, 0), width: 0.08, hx(0xD8B040))
        ch.props.beam(tower + SIMD3(-0.4, 24.0, 0), tower + SIMD3(0.4, 24.0, 0), width: 0.08, hx(0xD8B040))
        let out = pl.right * -side
        for z: Float in [-4, 0, 4] { window(&ch, at: bl.at(-side * 4.5, 2.6, z), out: out, up: 0, width: 0.8, height: 2.6, shutter: nil, lit: true) }
        ch.props.box(bl.at(-side * 4.55, 0, -6.5), SIMD3(0.1, 3.0, 1.8), yaw: yaw, roof)
        rng = rng2
    }

    /// The lakeside boathouse: a big shed with its doors to the water and a slipway, oars and rowing boats about.
    static func boathouse(_ ch: inout Chunk, _ w: WorldModel, _ p: SIMD3<Float>, yaw: Float, facing side: Float, rng: inout SeededRNG) {
        let pl = Place(p, yaw: yaw)
        let paint = hx(0x6E8B5E), trim = hx(0xF4F1E8), roof = hx(0x4A4A52)
        let shedUV = BuildMat.uv(wall: .weatherboard, roof: .slate, seed: 0.7)
        let y = groundY(w, p) - 0.4
        let base = SIMD3(p.x, y, p.z)
        let bl = Place(base, yaw: yaw)
        ch.props.box(base, SIMD3(10, 4.5, 14), yaw: yaw, paint, uv: shedUV)
        ch.props.gable(base + SIMD3(0, 4.5, 0), width: 10, depth: 14, rise: 3.2, yaw: yaw, roof, gableColor: paint, overhang: 0.7, uv: shedUV)
        ch.props.box(bl.at(-side * 5.05, 0, 0), SIMD3(0.1, 3.6, 4.0), yaw: yaw, trim * 0.9)
        let out = pl.right * -side
        for z: Float in [-5, 5] { window(&ch, at: bl.at(-side * 5.0, 1.4, z), out: out, up: 0, width: 1.0, height: 1.0, shutter: trim, lit: Double.random(in: 0..<1, using: &rng) < 0.6) }
        ch.banners.append(Banner(art: .flat("BOATHOUSE", nil, fill: 0x2A3A4A, text: 0xF4F4F0), position: bl.at(-side * 5.1, 5.6, 0),
                                 yaw: yawFacing(SIMD2(pl.right.x, pl.right.z) * side), width: 4.5, height: 0.6))
        // Rowing boats upturned on trestles beside it.
        for k in 0..<3 {
            let q = bl.at(side * 7.5, 0.5, Float(k) * 3.0 - 3.0)
            ch.props.box(q, SIMD3(1.3, 0.5, 4.0), yaw: yaw, hx([0xD94A3A, 0x2E6FB8, 0xE8E0C8][k]), top: hx(0x8A6A48))
            for z: Float in [-1.5, 1.5] { ch.props.box(q + pl.along * z - SIMD3(0, 0.5, 0), SIMD3(1.6, 0.5, 0.15), yaw: yaw, hx(0x8A6A48)) }
        }
    }

    /// A desert roadhouse: a diner with a long window and a neon sign, a gas canopy with two pumps, a water tower.
    static func roadhouse(_ ch: inout Chunk, _ w: WorldModel, _ pl: Place, side: Float, rng: inout SeededRNG) {
        let cream = hx(0xF0D8B0), red = hx(0xC83A3A), steel = hx(0xB8BCC4)
        // Apron.
        ch.props.box(pl.at(0, -0.4, 0), SIMD3(34, 0.5, 40), yaw: pl.yaw, hx(0x5A544C), top: hx(0x6A645C))
        // Diner.
        let diner = pl.at(side * 10, 0.1, -8)
        ch.props.box(diner, SIMD3(9, 3.6, 16), yaw: pl.yaw, cream, top: red)
        ch.note(.box(.village, "house", diner, SIMD3(9.6, 5, 16.6), yaw: pl.yaw))
        ch.note(.box(.village, "canopy", pl.at(-side * 6, 0.1, 6), SIMD3(10, 5.7, 12), yaw: pl.yaw))
        ch.note(.round(.village, "tower", pl.at(side * 12, 0.1, 12), radius: 2.5, height: 13.6))
        ch.props.box(diner + SIMD3(0, 3.6, 0), SIMD3(9.6, 0.4, 16.6), yaw: pl.yaw, red)
        let out = pl.right * -side
        let dl = Place(diner, yaw: pl.yaw)
        window(&ch, at: dl.at(-side * 4.5, 1.0, 0), out: out, up: 0, width: 12, height: 1.7, shutter: nil, lit: true)
        ch.banners.append(Banner(art: .neon("FUEGO DINER", "OPEN 24 H", 0xFF2E88, checker: false), position: dl.at(-side * 4.6, 4.9, 0),
                                 yaw: yawFacing(SIMD2(pl.right.x, pl.right.z) * side), width: 7, height: 1.8))
        ch.lamps.append(dl.at(-side * 4.6, 4.6, 0))
        // Gas canopy and pumps.
        let canopy = pl.at(-side * 6, 0.1, 6)
        for (x, z) in [(-3.5, -4.0), (3.5, -4.0), (-3.5, 4.0), (3.5, 4.0)] as [(Float, Float)] {
            ch.props.box(Place(canopy, yaw: pl.yaw).at(x, 0, z), SIMD3(0.4, 5.0, 0.4), yaw: pl.yaw, steel)
        }
        ch.props.box(canopy + SIMD3(0, 5.0, 0), SIMD3(10, 0.7, 12), yaw: pl.yaw, hx(0xF4F4F4), top: red)
        ch.glow.box(canopy + SIMD3(0, 4.95, 0), SIMD3(9.6, 0.03, 11.6), yaw: pl.yaw, hx(0xFFF4D0, 1.2))
        for z: Float in [-2.2, 2.2] {
            let pump = Place(canopy, yaw: pl.yaw).at(0, 0, z)
            ch.props.box(pump, SIMD3(0.8, 1.8, 0.6), yaw: pl.yaw, red, top: hx(0xF4F4F4))
            ch.glow.box(pump + SIMD3(0, 1.2, 0), SIMD3(0.5, 0.3, 0.62), yaw: pl.yaw, hx(0x22E4FF, 1.0))
        }
        ch.lamps.append(canopy + SIMD3(0, 4.6, 0))
        // Water tower.
        let tower = pl.at(side * 12, 0.1, 12)
        for k in 0..<4 {
            let a = Float(k) * .pi / 2 + .pi / 4
            ch.props.beam(tower + SIMD3(cos(a), 0, sin(a)) * 2.4, tower + SIMD3(cos(a), 0, sin(a)) * 1.4 + SIMD3(0, 9, 0), width: 0.2, steel)
        }
        ch.props.prism(tower + SIMD3(0, 9, 0), r0: 2.4, r1: 2.4, height: 3.2, sides: 10, hx(0x8A8A86))
        ch.props.prism(tower + SIMD3(0, 12.2, 0), r0: 2.5, r1: 0.2, height: 1.4, sides: 10, red)
        // Parked pickups' worth of crates and tyres.
        for k in 0..<3 { ch.props.frustum(pl.at(-side * 13, 0.5, Float(k) * 1.2 - 12), pl.at(-side * 13, 0.5, Float(k) * 1.2 - 11.4), r0: 0.5, r1: 0.5, sides: 10, hx(0x202024)) }
        _ = w; _ = rng
    }

    /// An open boat: a painted hull, thwarts, an outboard.
    static func dinghy(_ ch: inout Chunk, at p: SIMD3<Float>, yaw: Float, paint: SIMD3<Float>? = nil, rng: inout SeededRNG) {
        let pl = Place(p, yaw: yaw)
        let hull = paint ?? hx([0x2E6FB8, 0xD94A3A, 0xF0E8D8, 0x2A7A5A, 0xE8B83A][Int.random(in: 0..<5, using: &rng)])
        ch.props.frustum(pl.at(0, 0.3, -2.4), pl.at(0, 0.35, -0.4), r0: 0.12, r1: 0.85, sides: 7, hull)
        ch.props.frustum(pl.at(0, 0.35, -0.4), pl.at(0, 0.35, 1.9), r0: 0.85, r1: 0.7, sides: 7, hull)
        ch.props.box(pl.at(0, 0.72, 0.4), SIMD3(1.5, 0.06, 3.4), yaw: yaw, hx(0xC8B090))
        for z: Float in [-0.6, 0.9] { ch.props.box(pl.at(0, 0.78, z), SIMD3(1.5, 0.1, 0.3), yaw: yaw, hx(0x8A6A48)) }
        ch.props.box(pl.at(0, 0.6, 2.0), SIMD3(0.3, 0.7, 0.35), yaw: yaw, hx(0x2A2A30))
    }

    /// A yacht at its berth: white hull with a coloured stripe, a low cabin, mast and boom with the sail furled on it.
    static func yacht(_ ch: inout Chunk, at p: SIMD3<Float>, yaw: Float, paint: SIMD3<Float>? = nil, rng: inout SeededRNG) {
        let pl = Place(p, yaw: yaw)
        let white = hx(0xF6F6F2), stripe = paint ?? hx([0x1E4E8A, 0xC83A3A, 0x2A7A5A, 0x2A2A30][Int.random(in: 0..<4, using: &rng)])
        let len = Float.random(in: 0.85...1.15, using: &rng)
        ch.props.frustum(pl.at(0, 0.45, -4.6 * len), pl.at(0, 0.6, -0.5), r0: 0.15, r1: 1.35, sides: 8, white)
        ch.props.frustum(pl.at(0, 0.6, -0.5), pl.at(0, 0.6, 3.6 * len), r0: 1.35, r1: 1.0, sides: 8, white)
        ch.props.box(pl.at(0, 1.22, -0.3), SIMD3(2.5, 0.1, 7.0 * len), yaw: yaw, hx(0xD8C8A8))
        ch.props.box(pl.at(0, 1.02, -0.3), SIMD3(2.66, 0.16, 6.6 * len), yaw: yaw, stripe)
        ch.props.box(pl.at(0, 1.3, 0.2), SIMD3(1.7, 0.7, 3.0), yaw: yaw, white, top: hx(0xE8E4DA))
        ch.glow.box(pl.at(0, 1.55, 0.2), SIMD3(1.74, 0.25, 2.2), yaw: yaw, hx(0x2A4A6A, 0.45))
        let mast = Float.random(in: 9.5...12.5, using: &rng)
        ch.props.beam(pl.at(0, 1.3, -1.4), pl.at(0, 1.3 + mast, -1.4), width: 0.14, hx(0xD8D8DC))
        ch.props.beam(pl.at(0, 2.6, -1.4), pl.at(0, 2.5, 2.6), width: 0.12, hx(0xD8D8DC))
        ch.props.beam(pl.at(0, 2.78, -1.2), pl.at(0, 2.68, 2.5), width: 0.3, stripe)   // the furled sail in its cover
        ch.props.beam(pl.at(0, 1.3 + mast, -1.4), pl.at(0, 1.35, -4.3 * len), width: 0.03, hx(0x5A5A60))   // forestay
        ch.props.beam(pl.at(0, 1.3 + mast, -1.4), pl.at(0, 1.35, 3.4 * len), width: 0.03, hx(0x5A5A60))   // backstay
    }

    /// A working fishing boat: hull, wheelhouse, mast and derrick, floats and a lamp at the masthead.
    static func fishingBoat(_ ch: inout Chunk, at p: SIMD3<Float>, yaw: Float, paint: SIMD3<Float>? = nil, rng: inout SeededRNG) {
        let pl = Place(p, yaw: yaw)
        let hull = paint ?? hx([0x2E6FB8, 0xD94A3A, 0x2A7A5A, 0xF0E8D8][Int.random(in: 0..<4, using: &rng)]), deck = hx(0xC8B090), white = hx(0xF4F4F0)
        ch.props.frustum(pl.at(0, 0.5, -4.5), pl.at(0, 0.7, 0), r0: 0.2, r1: 1.6, sides: 8, hull)
        ch.props.frustum(pl.at(0, 0.7, 0), pl.at(0, 0.7, 3.8), r0: 1.6, r1: 1.1, sides: 8, hull)
        ch.props.box(pl.at(0, 1.4, 0), SIMD3(2.9, 0.1, 8.0), yaw: yaw, deck)
        ch.props.box(pl.at(0, 1.5, 1.5), SIMD3(2.2, 1.9, 2.2), yaw: yaw, white, top: hx(0x6A7A8A))
        ch.glow.box(pl.at(0, 2.4, 0.38), SIMD3(1.6, 0.6, 0.05), yaw: yaw, hx(0x2A4A6A, 0.5))
        ch.props.beam(pl.at(0, 1.5, -1.5), pl.at(0, 7.5, -1.5), width: 0.14, hx(0x8A6A48))
        ch.props.beam(pl.at(0, 5.5, -1.5), pl.at(0, 3.8, 3.4), width: 0.08, hx(0x8A6A48))
        ch.glow.box(pl.at(0, 7.6, -1.5), SIMD3(0.25, 0.25, 0.25), yaw: yaw, hx(0xFFD49A, 1.6))
        for z: Float in [-2.5, -0.5, 1.5] { ch.props.prism(pl.at(1.55, 0.9, z), r0: 0.3, r1: 0.3, height: 0.6, sides: 8, hx([0xE07A3A, 0xF4D03A][Int(abs(z)) % 2])) }   // fenders
        ch.props.box(pl.at(-0.6, 1.5, -3.0), SIMD3(1.2, 0.8, 1.2), yaw: yaw, hx(0x4A8A6A))   // nets
    }

    /// A dockside crane: a lattice tower on rails, a long jib out over the water, a hook.
    static func harbourCrane(_ ch: inout Chunk, at p: SIMD3<Float>, yaw: Float, over sea: Float) {
        let pl = Place(p, yaw: yaw)
        let steel = hx(0xC8503A), dark = hx(0x3A3A40)
        ch.note(.box(.village, "crane", p, SIMD3(3.2, 16.5, 3.2), yaw: yaw))
        for (x, z) in [(-1.4, -1.4), (1.4, -1.4), (-1.4, 1.4), (1.4, 1.4)] as [(Float, Float)] {
            ch.props.beam(pl.at(x, 0, z), pl.at(x * 0.5, 14, z * 0.5), width: 0.22, steel)
        }
        for y in stride(from: Float(3), through: 12, by: 3) {
            let k = 1 - y / 14 * 0.5
            ch.props.beam(pl.at(-1.4 * k, y, -1.4 * k), pl.at(1.4 * k, y, 1.4 * k), width: 0.08, steel)
            ch.props.beam(pl.at(1.4 * k, y, -1.4 * k), pl.at(-1.4 * k, y, 1.4 * k), width: 0.08, steel)
        }
        ch.props.box(pl.at(0, 14, 0), SIMD3(2.6, 2.4, 2.6), yaw: yaw, dark)
        ch.glow.box(pl.at(0, 15.2, 0), SIMD3(2.0, 0.6, 2.7), yaw: yaw, hx(0x2A4A6A, 0.4))
        let jibEnd = pl.at(sea * 16, 19, 0), counter = pl.at(-sea * 5, 16.5, 0)
        ch.props.beam(pl.at(0, 16.4, 0), jibEnd, width: 0.3, steel)
        ch.props.beam(pl.at(0, 16.4, 0), counter, width: 0.3, steel)
        ch.props.box(counter - SIMD3(0, 1.2, 0), SIMD3(1.6, 1.2, 1.6), yaw: yaw, dark)
        ch.props.beam(jibEnd, pl.at(sea * 12, 8, 0), width: 0.04, dark)
        ch.props.box(pl.at(sea * 12, 7.4, 0), SIMD3(0.5, 0.6, 0.5), yaw: yaw, dark)
        halo(&ch, jibEnd + SIMD3(0, 0.3, 0), color: hx(0xFF2030, 1.6), size: 0.8)
    }

    /// A lighthouse: white tower with red bands, a gallery and a lamp room that glows.
    static func lighthouse(_ ch: inout Chunk, at p: SIMD3<Float>) {
        let white = hx(0xF6F6F2), red = hx(0xD03A3A)
        ch.note(.round(.village, "lighthouse", p, radius: 3.6, height: 22))
        ch.props.prism(p, r0: 3.6, r1: 3.4, height: 2.0, sides: 10, hx(0xA8A49E))
        var y: Float = 2.0
        var k = 0
        while y < 18 {
            ch.props.prism(p + SIMD3(0, y, 0), r0: 2.6 - y * 0.05, r1: 2.6 - (y + 4) * 0.05, height: 4, sides: 10, k % 2 == 0 ? white : red)
            y += 4; k += 1
        }
        ch.props.prism(p + SIMD3(0, 18, 0), r0: 2.4, r1: 2.4, height: 0.3, sides: 10, hx(0x3A3A40))
        for i in 0..<10 {
            let a = Float(i) / 10 * 2 * .pi
            ch.props.beam(p + SIMD3(cos(a), 0, sin(a)) * 2.3 + SIMD3(0, 18.3, 0), p + SIMD3(cos(a), 0, sin(a)) * 2.3 + SIMD3(0, 19.3, 0), width: 0.05, hx(0x3A3A40))
        }
        ch.glow.prism(p + SIMD3(0, 18.3, 0), r0: 1.5, r1: 1.5, height: 2.4, sides: 10, hx(0xFFF4C0, 1.5))
        ch.props.prism(p + SIMD3(0, 20.7, 0), r0: 1.8, r1: 0.1, height: 1.4, sides: 10, red)
        halo(&ch, p + SIMD3(0, 19.5, 0), color: hx(0xFFF4C0, 1.2), size: 4)
        ch.lamps.append(p + SIMD3(0, 19.5, 0))
    }

    /// A village lamp: a black fluted post with a lantern (a timber post with a hooded lamp in the mountains).
    static func ornateLampAt(_ ch: inout Chunk, _ p: SIMD3<Float>, kind: PlaceKind) {
        let post = kind == .alpine || kind == .lakeside ? hx(0x5A4030) : hx(0x1E1E24)
        let warm = hx(0xFFD49A, 2.2)
        ch.note(.round(.village, "lamp", p - SIMD3(0, 0.2, 0), radius: 0.22, height: 5))   // a street lamp: the crowd stands round it
        ch.props.prism(p - SIMD3(0, 0.2, 0), r0: 0.22, r1: 0.16, height: 0.5, sides: 6, post)
        ch.props.prism(p + SIMD3(0, 0.3, 0), r0: 0.1, r1: 0.07, height: 3.6, sides: 6, post)
        ch.props.box(p + SIMD3(0, 3.9, 0), SIMD3(0.5, 0.08, 0.5), yaw: 0, post)
        ch.glow.prism(p + SIMD3(0, 3.95, 0), r0: 0.3, r1: 0.22, height: 0.6, sides: 6, warm * 0.5)
        ch.props.prism(p + SIMD3(0, 4.55, 0), r0: 0.34, r1: 0.04, height: 0.35, sides: 6, post)
        halo(&ch, p + SIMD3(0, 4.25, 0), color: warm * 0.45, size: 0.5)
        pool(&ch, p + SIMD3(0, 0.06, 0), radius: 5.5, color: warm * 0.06)
        ch.lamps.append(p + SIMD3(0, 4.1, 0))
    }

    static func bench(_ ch: inout Chunk, _ p: SIMD3<Float>, yaw: Float) {
        let pl = Place(p, yaw: yaw)
        let wood = hx(0x7A5A3A), iron = hx(0x2A2A2A)
        ch.note(.box(.village, "bench", pl.at(-0.05, 0, 0), SIMD3(0.55, 1.0, 1.6), yaw: yaw))
        for z: Float in [-0.7, 0.7] {
            ch.props.box(pl.at(0, 0, z), SIMD3(0.42, 0.45, 0.08), yaw: yaw, iron)
            ch.props.box(pl.at(-0.2, 0.45, z), SIMD3(0.08, 0.5, 0.08), yaw: yaw, iron)
        }
        ch.props.box(pl.at(0, 0.45, 0), SIMD3(0.44, 0.06, 1.6), yaw: yaw, wood)
        ch.props.box(pl.at(-0.2, 0.7, 0), SIMD3(0.05, 0.3, 1.6), yaw: yaw, wood)
    }

    static func bollard(_ ch: inout Chunk, _ p: SIMD3<Float>, kind: PlaceKind) {
        ch.note(.round(.village, "bollard", p, radius: kind == .harbour ? 0.3 : 0.15, height: 1.0))
        if kind == .harbour {
            let iron = hx(0x2A2A30)
            ch.props.prism(p, r0: 0.26, r1: 0.2, height: 0.7, sides: 8, iron)
            ch.props.prism(p + SIMD3(0, 0.7, 0), r0: 0.3, r1: 0.26, height: 0.18, sides: 8, iron)
        } else {
            ch.props.prism(p, r0: 0.14, r1: 0.12, height: 0.9, sides: 6, hx(0x2A2A30))
            ch.props.prism(p + SIMD3(0, 0.9, 0), r0: 0.15, r1: 0.02, height: 0.12, sides: 6, hx(0xD8B040))
        }
    }

    static func planter(_ ch: inout Chunk, _ p: SIMD3<Float>, yaw: Float, paint: SIMD3<Float>? = nil, rng: inout SeededRNG) {
        ch.props.box(p, SIMD3(1.0, 0.6, 1.0), yaw: yaw, hx(0xB8745A), top: hx(0x4A3A2A))
        ch.note(.box(.village, "planter", p, SIMD3(1.0, 1.05, 1.0), yaw: yaw))
        let flower = paint ?? hx([0xE0506A, 0xF08A3A, 0xF4E07A, 0xD95A8A, 0x8A5CFF][Int.random(in: 0..<5, using: &rng)])
        ch.props.box(p + SIMD3(0, 0.6, 0), SIMD3(0.8, 0.35, 0.8), yaw: yaw + 0.4, hx(0x4C8C3C))
        ch.props.box(p + SIMD3(0, 0.85, 0), SIMD3(0.5, 0.2, 0.5), yaw: yaw + 0.8, flower)
    }

    static func bikeRack(_ ch: inout Chunk, _ p: SIMD3<Float>, yaw: Float) {
        let pl = Place(p, yaw: yaw)
        let steel = hx(0x9A9CA4)
        ch.note(.box(.village, "bikeRack", p, SIMD3(0.8, 0.8, 3.1), yaw: yaw))
        for z in stride(from: Float(-1.5), through: 1.5, by: 1.0) {
            for x: Float in [-0.35, 0.35] { ch.props.beam(pl.at(x, 0, z), pl.at(x, 0.75, z), width: 0.05, steel) }
            ch.props.beam(pl.at(-0.35, 0.75, z), pl.at(0.35, 0.75, z), width: 0.05, steel)
        }
    }

    static func cafeTable(_ ch: inout Chunk, at p: SIMD3<Float>, yaw: Float, parasol: Bool, paint: SIMD3<Float>? = nil, rng: inout SeededRNG) {
        let pl = Place(p, yaw: yaw)
        let iron = hx(0x2A2A30), top = hx(0xF4EFE6)
        ch.note(.round(.village, "table", p, radius: 1.0, height: parasol ? 2.6 : 1.0))
        ch.props.prism(p, r0: 0.04, r1: 0.04, height: 0.72, sides: 5, iron)
        ch.props.prism(p + SIMD3(0, 0.72, 0), r0: 0.45, r1: 0.45, height: 0.04, sides: 8, top)
        for a in [Float(0.6), 2.5, 4.4] {
            let q = p + SIMD3(cos(a), 0, sin(a)) * 0.75
            ch.props.box(q, SIMD3(0.4, 0.45, 0.4), yaw: a, iron)
            ch.props.box(q + SIMD3(cos(a), 0, sin(a)) * 0.18, SIMD3(0.4, 0.9, 0.04), yaw: -a + .pi / 2, iron)
        }
        if parasol {
            let col = paint ?? hx([0xE05A4A, 0xF4EFE6, 0x3A7A5A, 0x2E6FB8, 0xF4D03A][Int.random(in: 0..<5, using: &rng)])
            ch.props.prism(p + SIMD3(0, 0.76, 0), r0: 0.03, r1: 0.03, height: 1.7, sides: 5, hx(0xE8E0D0))
            ch.props.prism(p + SIMD3(0, 2.1, 0), r0: 1.4, r1: 0.05, height: 0.45, sides: 8, col, twist: Float.random(in: 0...1, using: &rng))
        }
        _ = pl
    }

    static func marketStall(_ ch: inout Chunk, _ p: SIMD3<Float>, yaw: Float, paint: SIMD3<Float>? = nil, stripe: SIMD3<Float>? = nil, rng: inout SeededRNG) {
        let pl = Place(p, yaw: yaw)
        let wood = hx(0x8A6A48)
        ch.props.box(p, SIMD3(1.4, 0.9, 2.6), yaw: yaw, wood)
        ch.note(.box(.village, "stall", p, SIMD3(1.8, 2.7, 3.0), yaw: yaw))
        let goods = paint ?? hx([0xE0506A, 0xF4D03A, 0x4C8C3C, 0xF08A3A, 0xF4F0E0][Int.random(in: 0..<5, using: &rng)])
        ch.props.box(p + SIMD3(0, 0.9, 0), SIMD3(1.2, 0.3, 2.4), yaw: yaw, goods)
        for z: Float in [-1.2, 1.2] { for x: Float in [-0.65, 0.65] { ch.props.box(pl.at(x, 0, z), SIMD3(0.08, 2.4, 0.08), yaw: yaw, wood) } }
        let stripes: [UInt32] = [[0xD93A3A, 0xF4F4F4], [0x2E6FB8, 0xF4F4F4], [0x3A8A5A, 0xF4EFC0]][Int.random(in: 0..<3, using: &rng)]
        for k in 0..<6 {
            let z0 = -1.5 + Float(k) * 0.5, z1 = z0 + 0.5
            ch.props.panel(pl.at(-0.9, 2.4, z0), pl.at(-0.9, 2.4, z1), pl.at(0.9, 2.7, z0), pl.at(0.9, 2.7, z1), k % 2 == 0 ? (stripe ?? hx(stripes[0])) : hx(0xF4F4F4))
            ch.props.panel(pl.at(0.9, 2.7, z0), pl.at(0.9, 2.7, z1), pl.at(-0.9, 2.4, z0), pl.at(-0.9, 2.4, z1), (k % 2 == 0 ? (stripe ?? hx(stripes[0])) : hx(0xF4F4F4)) * 0.8)
        }
    }

    /// A cottage, built the way its place builds (HouseStyles): a gable along the road or end-on to it, a hip,
    /// or a flat roof; a lean-to at one end of some; a chimney, a door, windows front and back.
    static func cottage(_ ch: inout Chunk, base: SIMD3<Float>, yaw: Float, look: HouseLook, rng: inout SeededRNG) {
        let w = Float.random(in: 6...9, using: &rng), d = Float.random(in: 5...7, using: &rng), h = Float.random(in: 3.2...5.2, using: &rng)
        let wall = look.wall
        let cs = cos(yaw), sn = sin(yaw)
        func p(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { base + SIMD3(x * cs + z * sn, y, -x * sn + z * cs) }
        ch.props.box(base, SIMD3(w, h + 0.3, d), yaw: yaw, wall, uv: look.flatUV)
        if let socle = look.socle { ch.props.box(base, SIMD3(w + 0.1, 0.9, d + 0.1), yaw: yaw, socle.colour, uv: look.socleUV) }
        // houseRoof's frame has its depth across x: here that's the cottage's width. Most turn a gable end to the road;
        // some run their ridge along it.
        let gableEnd = Double.random(in: 0..<1, using: &rng) < 0.65
        let rise = houseRoof(&ch, base + SIMD3(0, h + 0.3, 0), depth: w, frontage: d, yaw: yaw, look: look, endOn: gableEnd)
        ch.props.box(p(w * 0.28, h + 0.3 + rise * 0.3, 0.8), SIMD3(0.7, rise * 0.7 + 1.0, 0.7), yaw: yaw, look.chimneyColour, uv: look.chimneyUV)
        // A lean-to against one end.
        if look.form != .flat, Double.random(in: 0..<1, using: &rng) < 0.25 {
            let lh = h * 0.62, lw: Float = 2.4
            let lc = p(-w / 2 - lw / 2 + 0.05, 0, 0)
            ch.props.box(lc, SIMD3(lw, lh, d * 0.8), yaw: yaw, wall * 0.96, uv: look.uv)
            let a = p(-w / 2, lh + 0.9, -d * 0.4 - 0.2), b = p(-w / 2, lh + 0.9, d * 0.4 + 0.2)
            let c2 = p(-w / 2 - lw - 0.3, lh - 0.1, -d * 0.4 - 0.2), d2 = p(-w / 2 - lw - 0.3, lh - 0.1, d * 0.4 + 0.2)
            let ruv = look.uv
            ch.props.panel(a, b, c2, d2, look.roof, uv: (ruv, ruv, ruv, ruv))
        }
        // Windows: dark by day, glowing at night, in a surround where the place paints them; a door.
        let surround = look.surrounds ? look.trim : nil
        for x in [-w * 0.28, w * 0.28] {
            for z: Float in [-d / 2, d / 2] {
                let lit = Double.random(in: 0..<1, using: &rng) < 0.7
                let col = lit ? hx(0xFFC870, 1.4) : hx(0x223040)
                let out = SIMD3<Float>(sn, 0, cs) * (z < 0 ? -1 : 1)
                if let surround {
                    let m: Float = 0.13
                    let a = p(x - 0.5 - m, h * 0.42 - m, z) + out * 0.03, b = p(x + 0.5 + m, h * 0.42 - m, z) + out * 0.03
                    ch.props.panel(a, b, a + SIMD3(0, 0.9 + 2 * m, 0), b + SIMD3(0, 0.9 + 2 * m, 0), surround)
                }
                let a = p(x - 0.5, h * 0.42, z) + out * 0.05, b = p(x + 0.5, h * 0.42, z) + out * 0.05
                let cc = a + SIMD3(0, 0.9, 0), dd = b + SIMD3(0, 0.9, 0)
                ch.windows.panel(a, b, cc, dd, col, uv: (SIMD2(0.97, 0.97), SIMD2(0.97, 0.97), SIMD2(0.97, 0.97), SIMD2(0.97, 0.97)))
                if lit { ch.glow.panel(a, b, cc, dd, col * 0.55) }
                if let shutter = look.shutter, z < 0 { shutters(&ch, at: p(x, h * 0.42, z) + out * 0.02, out: out, width: 1.0, height: 0.9, shutter) }
            }
        }
        ch.props.box(p(0, 0, -d / 2 - 0.05), SIMD3(1.0, 2.1, 0.1), yaw: yaw, (look.shutter ?? hx(0x4A3A2E)) * 0.8)
    }

    /// A chalet in the mountains: a ground storey of the local stone, logs above, a wide roof on deep eaves (white
    /// with snow up high).
    static func chalet(_ ch: inout Chunk, base: SIMD3<Float>, yaw: Float, snowy: Bool, look: HouseLook, rng: inout SeededRNG) {
        let w = Float.random(in: 8...11, using: &rng), d = Float.random(in: 7...9, using: &rng)
        ch.props.box(base, SIMD3(w, 1.6, d), yaw: yaw, look.socle?.colour ?? hx(0xA8A49A), uv: look.socleUV)
        ch.props.box(base + SIMD3(0, 1.6, 0), SIMD3(w, 3.6, d), yaw: yaw, look.wall, uv: look.uv)
        let roofUV = snowy ? BuildMat.uv(wall: look.wallMat, roof: .screed, seed: look.seed) : look.uv
        ch.props.gable(base + SIMD3(0, 5.2, 0), width: d, depth: w, rise: max(2.4, look.pitch * w / 2), yaw: yaw + .pi / 2,
                       snowy ? hx(0xF4F8FC) : look.roof, gableColor: look.wall, overhang: max(0.6, look.eaves * 0.9), uv: roofUV)
        let cs = cos(yaw), sn = sin(yaw)
        func p(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { base + SIMD3(x * cs + z * sn, y, -x * sn + z * cs) }
        // A balcony along the front.
        let rail = hx(0x7A4E2C)
        ch.props.box(p(0, 1.65, -d / 2 - 0.6), SIMD3(w * 0.8, 0.14, 1.2), yaw: yaw, rail)
        ch.props.box(p(0, 1.8, -d / 2 - 1.15), SIMD3(w * 0.8, 0.85, 0.08), yaw: yaw, rail, uv: look.uv(.battens))
        for x in [-w * 0.3, 0, w * 0.3] {
            let z = -d / 2 - 0.05
            let a = p(x - 0.6, 2.4, z), b = p(x + 0.6, 2.4, z), cc = p(x - 0.6, 3.6, z), dd = p(x + 0.6, 3.6, z)
            ch.glow.panel(a, b, cc, dd, hx(0xFFC060, 0.9))
            if let shutter = look.shutter { shutters(&ch, at: p(x, 2.4, z), out: SIMD3(-sn, 0, -cs), width: 1.2, height: 1.2, shutter) }
        }
    }

    // MARK: The street's and the quay's things

    /// A dinghy on a road trailer, parked: its hull in `hull`.
    static func boatTrailer(_ m: inout MeshData, _ p: SIMD3<Float>, yaw: Float, _ hull: SIMD3<Float>) {
        let l = Place(p, yaw: yaw)
        let steel = hx(0x8A8E92)
        let axle = SIMD3(l.cs, 0, -l.sn)
        for x: Float in [-0.85, 0.85] { wheel(&m, l.at(x, 0.3, 0.5), axis: axle, radius: 0.3, width: 0.18, hx(0x1E1E22), hubCol: steel) }
        m.box(l.at(0, 0.3, 0.5), SIMD3(1.7, 0.08, 0.1), yaw: yaw, steel)
        m.beam(l.at(0, 0.34, 1.9), l.at(0, 0.34, -2.9), width: 0.09, steel)
        m.beam(l.at(0, 0.34, -2.9), l.at(0, 0.02, -2.9), width: 0.06, steel)
        for z: Float in [-0.9, 1.3] { m.box(l.at(0, 0.38, z), SIMD3(1.1, 0.14, 0.12), yaw: yaw, steel) }
        sceneDinghy(&m, l.at(0, 0.3, 0), yaw: yaw, length: 3.9, beam: 1.4, hull, upturned: false)
    }

    static func wheel(_ m: inout MeshData, _ hub: SIMD3<Float>, axis: SIMD3<Float>, radius r: Float, width: Float, _ col: SIMD3<Float>, hubCol: SIMD3<Float>? = nil) {
        m.frustum(hub - axis * (width / 2), hub + axis * (width / 2), r0: r, r1: r, sides: 9, col)
        m.frustum(hub - axis * (width * 0.55), hub + axis * (width * 0.55), r0: r * 0.45, r1: r * 0.45, sides: 6, hubCol ?? col * 1.6)
    }

    /// A small open boat on the ground: keel down on props, or turned over for the winter.
    static func sceneDinghy(_ m: inout MeshData, _ p: SIMD3<Float>, yaw: Float, length: Float = 4.2, beam: Float = 1.5, _ hull: SIMD3<Float>, upturned: Bool) {
        let l = Place(p, yaw: yaw)
        let r = beam / 2
        let y: Float = upturned ? 0.22 : 0.42
        m.frustum(l.at(0, y + 0.1, -length / 2), l.at(0, y, -length * 0.08), r0: 0.07, r1: r, sides: 7, hull)
        m.frustum(l.at(0, y, -length * 0.08), l.at(0, y, length / 2), r0: r, r1: r * 0.62, sides: 7, hull)
        if upturned {
            m.box(l.at(0, y + r - 0.04, 0.1), SIMD3(0.09, 0.1, length * 0.8), yaw: yaw, hull * 0.6)
        } else {
            let wood = hx(0x8A6A48)
            m.box(l.at(0, y + r * 0.55, 0.15), SIMD3(beam * 0.96, 0.07, length * 0.72), yaw: yaw, wood)
            for z: Float in [-0.5, 0.9] { m.box(l.at(0, y + r * 0.55, z), SIMD3(beam * 0.94, 0.16, 0.28), yaw: yaw, wood * 1.15) }
            for x: Float in [-r * 0.8, r * 0.8] { m.beam(l.at(x, y, 0.6), l.at(x * 1.5, 0, 0.9), width: 0.08, wood) }
        }
    }

    /// A fish stall on a quay: a table under an awning striped in `awning` and white, boxes of the catch on ice.
    static func fishStall(_ ch: inout Chunk, _ p: SIMD3<Float>, awning col: SIMD3<Float>) {
        let l = Place(p, yaw: 0)
        for (x, z) in [(-0.9, -1.4), (0.9, -1.4), (-0.9, 1.4), (0.9, 1.4)] as [(Float, Float)] { ch.props.box(l.at(x, 0, z), SIMD3(0.07, 2.3, 0.07), yaw: 0, hx(0x8A8E92)) }
        for i in 0..<4 { ch.props.box(l.at(0, 2.25, -1.125 + Float(i) * 0.75), SIMD3(2.3, 0.07, 0.75), yaw: 0, i % 2 == 0 ? col : hx(0xF2F2EE)) }
        ch.props.box(l.at(0, 0, 0), SIMD3(1.1, 0.85, 2.6), yaw: 0, hx(0x8A6A48), top: hx(0xE8EEF2))
        for i in 0..<3 { ch.props.box(l.at(0, 0.85, -0.85 + Float(i) * 0.85), SIMD3(0.8, 0.14, 0.6), yaw: 0, hx(0x3E7FB0), top: hx(i == 1 ? 0xD8A0A0 : 0xB8C4CC)) }
    }

    /// A quay's café table under its parasol (`parasol` its colour), three seats round it.
    static func quayTable(_ ch: inout Chunk, _ t: SIMD3<Float>, parasol: SIMD3<Float>) {
        ch.props.prism(t, r0: 0.06, r1: 0.06, height: 0.72, sides: 5, hx(0x3A3A3A), cap: false)
        ch.props.prism(t + SIMD3(0, 0.72, 0), r0: 0.45, r1: 0.45, height: 0.04, sides: 8, hx(0xE8E4DC))
        ch.props.beam(t + SIMD3(0, 0.76, 0), t + SIMD3(0, 2.3, 0), width: 0.04, hx(0xE8E4DC))
        ch.props.prism(t + SIMD3(0, 1.95, 0), r0: 1.2, r1: 0.05, height: 0.4, sides: 8, parasol, top: hx(0xF2F2EE))
        for a: Float in [0.6, 2.7, 4.6] {
            let seat = t + SIMD3(cos(a) * 0.75, 0, sin(a) * 0.75)
            ch.props.box(seat, SIMD3(0.36, 0.45, 0.36), yaw: a, hx(0x6A8A9A), top: hx(0x8AAABA))
        }
    }

    /// Crates stacked on a quay, a heap of nets beside them (the quay's frame: z along it).
    static func quayCrates(_ ch: inout Chunk, _ c0: SIMD3<Float>) {
        for k in 0..<3 { ch.props.box(c0 + SIMD3(0, 0, -1) * Float(k) * 1.1, SIMD3(0.9, 0.7, 0.9), yaw: Float(k) * 0.2, k == 1 ? hx(0x3A6A9A) : hx(0xC8A070)) }
        ch.props.box(c0 - SIMD3(0, 0, -1) * 1.6, SIMD3(1.6, 0.5, 1.4), yaw: 0.4, hx(0x4A8A6A))
    }

    /// A trough of flowers under a front window: its pot in `pot`, its three blooms in `blooms`.
    static func flowerTrough(_ ch: inout Chunk, _ g: SIMD3<Float>, pot: SIMD3<Float>, blooms: [SIMD3<Float>]) {
        ch.props.box(g - SIMD3(0, 0.1, 0), SIMD3(0.34, 0.42, 1.1), yaw: 0, pot, top: hx(0x4C8A32))
        for j in 0..<3 { ch.props.box(g + SIMD3(0, 0.32, 0) + SIMD3(0, 0, 1) * (Float(j) * 0.34 - 0.34), SIMD3(0.24, 0.16, 0.22), yaw: 0, blooms[j]) }
    }

    /// A washing line from a wall (the origin) back 3.55 m to its post, four cloths on it.
    static func washingLine(_ ch: inout Chunk, cloths: [SIMD3<Float>], drops: [Float]) {
        let a = SIMD3<Float>(0, 0, 0), b = SIMD3<Float>(0, 0, -3.55)
        let top: Float = 2.05
        ch.props.beam(b - SIMD3(0, 0.2, 0), SIMD3(b.x, top + 0.1, b.z), width: 0.08, hx(0x7A6248))
        let p0 = SIMD3(a.x, top, a.z), p1 = SIMD3(b.x, top, b.z)
        ch.props.beam(p0, p1, width: 0.02, hx(0xE8E8E8))
        for i in 0..<4 {
            let t0 = 0.1 + Float(i) * 0.22, t1 = t0 + 0.16
            let drop = SIMD3<Float>(0, drops[i], 0)
            let q0 = p0 + (p1 - p0) * t0, q1 = p0 + (p1 - p0) * t1
            ch.props.panel(q0, q1, q0 - drop, q1 - drop, cloths[i])
        }
    }

    /// A square's paving, raised a hand above the ground with a kerb, `across` by `along`.
    static func paving(_ ch: inout Chunk, across: Float, along: Float, pave: SIMD3<Float>) {
        ch.props.box(SIMD3(0, -0.4, 0), SIMD3(across, 0.55, along), yaw: 0, hx(0xB8AE98), top: pave)
    }
}
