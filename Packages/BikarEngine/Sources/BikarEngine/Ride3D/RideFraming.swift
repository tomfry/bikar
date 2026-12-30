import Foundation
import BikarCore

/// How the chase view frames the ride: where its camera stands behind the rider, and how far down the picture the
/// horizon lies. The road gets about the bottom third, the land the middle, and the sky the rest.
struct RideFraming: Equatable {
    /// The camera's height over the rider's wheels and its distance behind them (metres), out of doors on the flat.
    var height: Float
    var back: Float
    /// How far down the picture the horizon is on a level road (0 the top, 1 the bottom).
    var horizon: Float

    /// The rider's wheels are never lower in the picture than this, whatever the road does (the ride's profile strip is under it).
    static let lowest: Float = 0.9
    /// How much of the road's slope the camera tilts with, up and down. All of it would keep the rider still and swing the
    /// land; none would lose the rider off the picture on a steep road.
    static let tiltUp: Float = 0.5, tiltDown: Float = 0.6

    /// The framing for a view whose half height is `halfTall` (the tangent of half its angle top to bottom). A phone on its
    /// side is short, so its horizon is a little above the middle; a screen held upright is tall, and with the horizon
    /// there most of it would be bare road: it's lower the taller the view.
    static func chase(halfTall: Float) -> RideFraming {
        if let held { return held }
        return RideFraming(height: 2.1, back: 5.8, horizon: (0.41 + (halfTall - 0.374) * 0.22).clamped(0.39, 0.51))
    }

    /// How far down the camera looks (the tangent of its tilt; negative is up) from `eye` metres over the rider's wheels and
    /// `length` behind them, on a road rising by `slope` (metres a metre).
    func tilt(eye: Float, length: Float, slope: Float, halfTall: Float) -> Float {
        let level = (0.5 - horizon) * 2 * halfTall
        let road = level - slope * (slope > 0 ? Self.tiltUp : Self.tiltDown)
        // The wheels kept in the picture: atan(eye / length) down from level, at most `lowest` of the way down it.
        let edge = atan(eye / length) - atan((Self.lowest - 0.5) * 2 * halfTall)
        return max(road, tan(edge))
    }

    /// `-bikar-frame <height>,<back>,<horizon>`: hold the chase view's framing there, to compare several with one build
    /// (`2.22,5.05,0.28`, say).
    private static let held: RideFraming? = LaunchFlags.value("-bikar-frame").flatMap { text in
        let v = text.split(separator: ",").compactMap { Float($0) }
        guard v.count == 3, v[0] > 0.5, v[1] > 2 else { return nil }
        return RideFraming(height: v[0], back: v[1], horizon: v[2])
    }
}
