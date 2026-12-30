import Foundation

/// How a city street's ribbon lies across the ground (`CityBuild.streets`).
enum StreetSection {
    /// The heights of a straight stretch's two ends, `y0` and `y1`, raised so that nothing `between` them (heights evenly
    /// spaced from the one to the other) comes through it, and never above the highest of them all. (With both ends
    /// raised by as much as the ground comes through, a street coming off a bridge across a steep bank would hump a
    /// metre over the road beside it: the end already on the top would go up with the other.)
    static func over(_ y0: Float, _ y1: Float, between: [Float]) -> (Float, Float) {
        func through(_ a: Float, _ b: Float) -> Float {
            var most: Float = 0
            for (j, h) in between.enumerated() { most = max(most, h - (a + (b - a) * Float(j + 1) / Float(between.count + 1))) }
            return most
        }
        let raise = through(y0, y1)
        guard raise > 0 else { return (y0, y1) }
        let top = max(between.max() ?? y0, y0, y1)
        var a = min(y0 + raise, top), b = min(y1 + raise, top)
        guard through(a, b) > 1e-4 else { return (a, b) }
        // One end is held at the top: the other comes up only as far as clears what's between.
        for (j, h) in between.enumerated() {
            let t = Float(j + 1) / Float(between.count + 1)
            if b >= top { a = max(a, (h - b * t) / (1 - t)) } else { b = max(b, (h - a * (1 - t)) / t) }
        }
        return (min(a, top), min(b, top))
    }
}
