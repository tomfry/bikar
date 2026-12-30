import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// The top of an avalanche gallery (`galleryStep`): bare concrete behind a low parapet along the open edge, and behind that
/// the slope carried on over the roof as it's built to be, earth and grass (or snow) banked back to where the hillside
/// takes over, in the hillside's own colours, with the odd rock and tuft on it.
extension RouteDressing {
    /// The columns the banked earth is laid in between the gallery's wall and the hillside.
    private static let roofColumns = 5

    /// One 2 m step of it.
    static func galleryRoof(_ ch: inout Chunk, _ step: GalleryStep) {
        let (w, road, s, f, g, hill) = (step.w, step.road, step.s, step.f, step.g, step.hill)
        let height = step.height, open = step.open, concrete = step.concrete, parapet = step.d.parapet, turfed = parapet < 0.05
        let bare = turfed ? open + 0.5 : open + 2.5
        func face(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ colour: SIMD3<Float>) { step.face(&ch.props, a, b, c, d, colour) }
        // The parapet, snow along its top up where it lies, and the concrete behind it.
        let lip = height + 0.6, crest = lip + parapet
        let from = ch.props.colors.count
        if !turfed {
            step.along(&ch.props, open, lip, open, crest, concrete, uv: step.frame)
            step.along(&ch.props, open - 0.06, crest, open + 0.36, crest, step.snowy ?? concrete * 1.05, uv: step.frame)
            step.along(&ch.props, open - 0.06, crest - 0.14, open - 0.06, crest, concrete * 1.05, uv: step.frame)
            step.along(&ch.props, open + 0.3, crest, open + 0.3, lip, concrete * 0.85)
            step.along(&ch.props, open + 0.3, lip, bare, height + 0.7, concrete * 0.8)
        }
        ch.props.mark(from: from, as: WorldSurfaces.hewn)
        // The bank: over the roof to the wall, then up to the hillside.
        let a = bank(w, road, f, s, hill: hill, bare: bare, over: turfed), b = bank(w, road, g, step.s1, hill: hill, bare: bare, over: turfed)
        for k in 0..<(a.count - 1) {
            let v0 = ch.props.vertex(a[k].p, a[k].colour), v1 = ch.props.vertex(b[k].p, b[k].colour)
            let v2 = ch.props.vertex(a[k + 1].p, a[k + 1].colour), v3 = ch.props.vertex(b[k + 1].p, b[k + 1].colour)
            ch.props.quad(v0, v1, v2, v3)
        }
        // Where the hill doesn't come up to meet it, its back is held by a wall down to the ground.
        if let p = a.last?.p, let q = b.last?.p {
            let low0 = w.ground(p.x, p.z).h, low1 = w.ground(q.x, q.z).h
            if low0 < p.y || low1 < q.y {
                face(p, q, SIMD3(p.x, min(low0, p.y) - 0.5, p.z), SIMD3(q.x, min(low1, q.y) - 0.5, q.z), concrete * 0.9)
            }
        }
        // A rock or a tuft now and then, by the spot's own number.
        if Int(s) % 4 == 0, let look = VergeLook.book {
            let snowy = f.p.y > w.snowline - 60
            for salt: UInt32 in [961, 962, 965, 966] where spotRoll(f.p, salt) < 0.55 {
                let k = 1 + Int(spotRoll(f.p, salt &+ 10) * Float(a.count - 2)), t = spotRoll(f.p, salt &+ 20)
                let q = a[k].p + (a[min(k + 1, a.count - 1)].p - a[k].p) * t
                let size = 0.35 + 0.6 * spotRoll(f.p, salt &+ 30), turn = spotRoll(f.p, salt &+ 40) * 2 * .pi
                if snowy || salt == 961 {
                    guard let stone = ModelLibrary.model(look.walls.stone, exactly: .near) else { continue }
                    RoadsideScenes.put(&ch, stone, .place(q, yaw: turn, scale: size), tints: [:]) { _, _ in q.y }
                } else if let plant = plantModel(look.hedge.plant) {
                    putPlant(&ch, plant, .place(q - SIMD3(0, 0.1, 0), yaw: turn, scale: size), tint: look.hedge.tints[0])
                }
            }
        }
    }

    /// The bank's section at one frame: from the concrete's edge over the gallery's wall to the hillside, each corner with
    /// its colour. Its colours are the hillside's just behind it (under it the ground is the road's verge), a little
    /// lighter and darker in patches; its surface rolls by up to 0.3 m.
    /// From `bare` metres across; `over`: with no parapet to hold it, its turf hangs over the roof's edge.
    private static func bank(_ w: WorldModel, _ road: Road, _ fr: RoadFrame, _ s: Double, hill: Float, bare: Float, over: Bool) -> [(p: SIMD3<Float>, colour: SIMD3<Float>)] {
        let wall = Galleries.wall, eaves = Galleries.height + 0.9
        let far = Galleries.reach(w, road, s, hill: hill), back = Galleries.roofBack(w, fr, reach: far, hill: hill)
        let rise = (back.y - fr.p.y - eaves) / max(far - wall, 1)
        let slope = 1 - 1 / (rise * rise + 1).squareRoot()
        func look(_ o: Float) -> SIMD3<Float> {
            let q = fr.p + SIMD3(fr.r.x, 0, fr.r.y) * (o * hill)
            let ground = w.ground(q.x, q.z), colour = w.groundLook(ground, x: q.x, z: q.z, slope: slope).colour
            // In the woods the ground is drawn partly in its litter's own colour (GroundPhotos), which this has no
            // picture of: as brown as that, at the same brightness.
            let woods = 0.5 * ground.weights[Biome.forest.rawValue], litter = w.country.forestLitter.at(0.7)
            let light = SIMD3<Float>(0.2126, 0.7152, 0.0722)
            return simd_mix(colour, litter * (simd_dot(colour, light) / max(simd_dot(litter, light), 0.001)), SIMD3(repeating: woods))
        }
        let near = look(far + 7), behind = look(far + 1.5)
        var out: [(p: SIMD3<Float>, colour: SIMD3<Float>)] = []
        if over {
            // Its ragged edge, darker underneath, a little further over here and there.
            let o = Galleries.open, hang = 0.25 + 0.3 * abs(Noise.gradient(Float(s) * 0.37, 0.3, 965)) + 0.12 * Noise.gradient(Float(s) * 1.3, 0.8, 966)
            for (across, up, shade) in [(o - 0.16, 0.62 - hang, Float(0.62)), (o - 0.2, 0.66, 0.85), (o + 0.05, 0.86, 0.95)] {
                let q = fr.p + SIMD3(fr.r.x, 0, fr.r.y) * (across * hill)
                out.append((p: SIMD3(q.x, fr.p.y + Galleries.height + up, q.z), colour: near * shade))
            }
        }
        for k in -1...roofColumns {
            let t = Float(max(k, 0)) / Float(roofColumns)
            let o = k < 0 ? bare : wall + (far - wall) * t
            let foot = fr.p.y + eaves
            var y: Float = k < 0 ? fr.p.y + Galleries.height + (over ? 0.92 : 0.7) : foot + (back.y - foot) * t
            let q = fr.p + SIMD3(fr.r.x, 0, fr.r.y) * (o * hill)
            let roll = Noise.gradient(q.x / 6, q.z / 6, 963)
            if k >= 0, k < roofColumns { y += roll * 0.3 }
            let mottle = 0.94 + 0.12 * (Noise.gradient(q.x / 3, q.z / 3, 964) * 0.5 + 0.5)
            let earth = near + (behind - near) * t
            out.append((p: SIMD3(q.x, y, q.z), colour: earth * mottle))
        }
        return out
    }
}
