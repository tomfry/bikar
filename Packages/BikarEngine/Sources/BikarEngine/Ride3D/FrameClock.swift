import Foundation

/// The time each frame moves things on to. A screen shows frames at even steps, but the times they're drawn at waver by a
/// few milliseconds: moved on by those, a rider at 40 km/h goes 15 cm in one frame and 20 in the next, and the road
/// judders with every frame on time. So a frame that's one (or two, or three) of the screen's steps after the last moves
/// things on by exactly that, and the difference is made up too slowly to see. Any other gap is taken as it is.
struct FrameClock {
    /// This frame's time, by the device's uptime.
    private(set) var now: Double = 0
    private var last: Double?

    /// `time`: when the frame is drawn. `step`: the time between two frames at the rate they're asked for. Returns how long to
    /// move things on by: never less than nothing, nor more than a tenth of a second.
    mutating func tick(_ time: Double, step: Double) -> Double {
        guard let last else {
            (self.last, now) = (time, time)
            return step
        }
        self.last = time
        let gap = max(0, time - last), steps = (gap / step).rounded()
        guard steps >= 1, steps <= 4, abs(gap - steps * step) < 0.4 * step, abs(time - now) < 0.1 else {
            let dt = min(gap, 0.1)
            now = time
            return dt
        }
        let even = steps * step
        let dt = even + (time - now - even) * 0.02
        now += dt
        return dt
    }
}
