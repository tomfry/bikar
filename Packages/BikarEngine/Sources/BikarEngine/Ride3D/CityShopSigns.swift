import Foundation
import simd
import BikarCore
import BikarModelKit

/// Where a ground floor's bays end up on their wall, for `walls` that draws them and for the shops' signs that cover the
/// boards painted on them: both work it out here, so a named shop has one sign and not a blank one over its own.
extension Landmarks.CityBuild {
    /// How high a plain block's storeys are: whole ones from its top down to the highest ground (or the ground floor's head
    /// there), so the lowest row of windows stands on it. One with no room for a storey over its ground floor (a podium
    /// under a tower) keeps them their own size, and has plain wall there, rather than a row squashed to fit.
    static func rowHeight(_ b: CityWorld.Building, _ high: Float, top: Float, ground: Float, floor: GroundFloor?) -> Float {
        guard b.minHeight <= 0 else { return high }
        let foot = ground + (floor?.height ?? 0)
        if floor != nil, top - foot < high * 0.75 { return high }
        return fit(high, from: top, down: foot)
    }

    /// How many windows a wall `l` metres long has across: over a ground floor of `units` bays, a whole number to each.
    static func columns(_ l: Float, bay: Float, units: Float) -> Float {
        let bays = Landmarks.facadeBays(l, spacing: bay)
        return units > 0 ? units * max((bays / units).rounded(), 1) : bays
    }

    /// The shops' own signs over the painted boards.
    enum ShopSigns {
        /// A shop's fascia over the pavement (`y0`): from the top of its glass, how high; over the front's painted board
        /// with a little to spare, or as high as its sign's `plate` on a wall without one.
        static func fascia(_ board: (low: Float, high: Float)?, over y0: Float, plate: Float) -> (top: Float, high: Float) {
            guard let board else { return (2.62, plate) }
            let top = board.low - y0 - 0.03
            return (top, max(board.high - y0 + 0.03 - top, plate))
        }
    }
}

extension Landmarks.CityBuild.GroundFloor {
    /// Its top, over `ground` and under the windows' `foot`: a little taller than it is where they start higher.
    func head(_ ground: Float, under foot: Float) -> Float { min(foot, ground + height * 1.3) }
}
