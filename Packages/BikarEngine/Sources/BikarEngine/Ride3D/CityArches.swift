import Foundation
import simd

extension Landmarks.CityBuild {
    /// What fills a railway viaduct's arches, from the map's building kit: `palettes["rail.arches"]`, a list each arch takes
    /// one of by where it stands (one listed twice comes up twice as often), each what it is and its colour: `shutter`, a
    /// roller shutter under a glazed fanlight; `brick`, walled up, with a door (of the colour) and a window; `glazed`, a
    /// glass front in a frame of the colour; `open`, open to the dark behind. A kit without the list has open arches.
    struct ArchFronts: Sendable {
        enum Kind: String, Sendable { case shutter, brick, glazed, open }
        var list: [(kind: Kind, colour: SIMD3<Float>)]
        var frame: SIMD3<Float>, glass: SIMD3<Float>, infill: SIMD3<Float>, dark: SIMD3<Float>
        var infillwork: SIMD2<Float>, shutterwork: SIMD2<Float>

        init(_ look: CityLook) {
            list = look.palette("rail.arches").compactMap { row in
                guard row.count > 1, let kind = Kind(rawValue: row[0]) else { return nil }
                return (kind, look.colour(row[1]))
            }
            frame = look.c("rail.arch.frame")
            glass = look.c("rail.arch.glass")
            infill = look.c("rail.arch.infill")
            dark = look.c("rail.arch")
            infillwork = look.build("rail.arch.infill")
            shutterwork = look.build("rail.arch.shutter")
        }
    }

    /// One arch of a viaduct on the side you ride past: a half ellipse from its springing to its crown, its wall up to the
    /// deck, the arch's own thickness, and what's let into it, 0.7 m back.
    struct ArchBay {
        typealias Face = (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD2<Float>) -> Void
        var width: Float
        /// Where the curve starts and its top (world y).
        var spring: Float, crown: Float
        /// The ground and the deck at its two ends (world y).
        var foot: (Float, Float), top: (Float, Float)
        /// A point `u` metres along it, `set` metres out from its back (0.7 is the viaduct's face), at world height `y`.
        var at: (_ u: Float, _ set: Float, _ y: Float) -> SIMD3<Float>

        static let depth: Float = 0.7
        static let steps = 8
        static let narrow: Float = 5

        /// The curve, from one springing to the other.
        var curve: [(u: Float, y: Float)] {
            (0...Self.steps).map { k in
                let t = Float.pi * Float(k) / Float(Self.steps)
                return (width * (1 - cos(t)) / 2, spring + (crown - spring) * sin(t))
            }
        }

        func draw(_ fronts: ArchFronts, hash: UInt32, brick: (SIMD3<Float>, SIMD2<Float>), reveal: (SIMD3<Float>, SIMD2<Float>), _ face: Face) {
            let c = curve, d = Self.depth
            func deck(_ u: Float) -> Float { top.0 + (top.1 - top.0) * u / width }
            for (a, b) in zip(c, c.dropFirst()) {
                face(at(a.u, d, a.y), at(b.u, d, b.y), at(a.u, d, deck(a.u)), at(b.u, d, deck(b.u)), brick.0, brick.1)
                face(at(a.u, d, a.y), at(b.u, d, b.y), at(a.u, 0, a.y), at(b.u, 0, b.y), reveal.0, reveal.1)
            }
            // What fills it, from the ground up: each thing 6 cm in front of what it's on. Its top corners are behind the wall.
            func ground(_ u: Float) -> Float { foot.0 + (foot.1 - foot.0) * u / width }
            func back(_ colour: SIMD3<Float>, _ uv: SIMD2<Float>) {
                face(at(0, 0, foot.0 - 0.3), at(width, 0, foot.1 - 0.3), at(0, 0, crown), at(width, 0, crown), colour, uv)
            }
            func sheet(_ u0: Float, _ u1: Float, _ y0: Float, _ y1: Float, _ layer: Float, _ colour: SIMD3<Float>, _ uv: SIMD2<Float> = .zero) {
                face(at(u0, layer * 0.06, y0), at(u1, layer * 0.06, y0), at(u0, layer * 0.06, y1), at(u1, layer * 0.06, y1), colour, uv)
            }
            let floor = max(foot.0, foot.1), low = min(foot.0, foot.1) - 0.3
            // (A short bay, where the line bends, is too narrow for a front.)
            let front = fronts.list.isEmpty || width < Self.narrow ? (kind: ArchFronts.Kind.open, colour: fronts.dark) : fronts.list[Int(hash % UInt32(fronts.list.count))]
            switch front.kind {
            case .open:
                back(front.colour, .zero)
            case .shutter:
                let head = floor + min((spring - floor) * 0.95, 4.2)
                back(fronts.infill, fronts.infillwork)
                sheet(width * 0.12, width * 0.88, low, head, 1, front.colour, fronts.shutterwork)
                sheet(width * 0.1, width * 0.9, head, head + 0.25, 1, fronts.frame)
                sheet(width * 0.1, width * 0.9, head + 0.25, crown, 1, fronts.glass)
                for u in [width / 3, width * 2 / 3] { sheet(u - 0.05, u + 0.05, head + 0.25, crown, 2, fronts.frame) }
            case .brick:
                back(fronts.infill, fronts.infillwork)
                let u = width * 0.28, head = ground(u) + 2.2
                sheet(u - 0.55, u + 0.55, low, head, 1, front.colour)
                let v = width * 0.64
                sheet(v - 1, v + 1, floor + 1, floor + 2.3, 1, fronts.frame)
                sheet(v - 0.9, v + 0.9, floor + 1.1, floor + 2.2, 2, fronts.glass)
            case .glazed:
                back(front.colour, .zero)
                let head = floor + min((spring - floor) * 0.95, 3.4), pane = (width - 0.5) / 3
                for k in 0..<3 {
                    let u = 0.25 + pane * Float(k)
                    sheet(u + 0.06, u + pane - 0.06, floor + 0.35, head, 1, fronts.glass)
                }
                sheet(0.25, width - 0.25, head + 0.3, crown, 1, fronts.glass)
            }
        }
    }
}
