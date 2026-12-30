import Foundation
import simd
import BikarCore

/// How closely the road's surface is laid along it (`surface`): a row of its mesh every 4 m on a straight, and closer in a
/// bend, where 4 m between rows would show a hairpin's edges and neon lines as a few straight pieces.
extension RouteDressing {
    /// The furthest apart two rows are (metres).
    static let rowLength = 4.0

    /// How far on from `s` the next row is: by how much the road turns in the next 4 m. A road turning less than 4° there
    /// (a bend of about 57 m or wider) keeps to 4 m, so only the bends cost more: 400 to 600 more triangles a hairpin.
    static func rowStep(_ road: Road, _ s: Double) -> Double {
        let turn = simd_dot(road.line.direction(s), road.line.direction(min(s + rowLength, road.line.length)))
        return turn < cosEight ? 1 : turn < cosFour ? 2 : rowLength
    }

    private static let cosFour: Float = cos(4 * .pi / 180)
    private static let cosEight: Float = cos(8 * .pi / 180)
}
