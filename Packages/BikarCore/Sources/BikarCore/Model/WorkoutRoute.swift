import Foundation

/// Where on the lap a workout should start, so its efforts meet the road that suits them: climbs on the hills,
/// sprints on the flat, recoveries on the way down. A workout runs on the clock and the road on distance, so this
/// rides the session at its target power from each candidate start and keeps the one that fits best. It holds as
/// long as you ride near the targets; skip a step, or ride well off them, and it drifts.
public enum WorkoutRoute {
    /// Metres round the lap to start from (0 is the start line). Zero when the workout has no climbs or sprints to
    /// place, or the lap is all one gradient.
    public static func bestStart(_ workout: Workout, lap: Course, lapLength: Double, ftp: Double, mass: Double) -> Double {
        guard lapLength > 200, workout.steps.contains(where: { $0.role == .work && ($0.cue == .climb || $0.cue == .sprint) }) else { return 0 }
        let candidates = min(120, max(Int(lapLength / 100), 1))
        let dt = 15.0
        var best = (score: -Double.infinity, start: 0.0)
        for k in 0..<candidates {
            let start = lapLength * Double(k) / Double(candidates)
            var d = start, t = 0.0, score = 0.0
            while t < workout.duration {
                let i = workout.stepIndex(at: t)
                let step = workout.steps[i]
                let grade = lap.grade(at: d.truncatingRemainder(dividingBy: lapLength))
                switch (step.role, step.cue) {
                case (.work, .climb): score += min(grade, 8) * 2          // uphill, the steeper the better
                case (.work, .sprint): score -= abs(grade) * 1.5           // on the flat
                case (.work, _): score += min(max(grade, -3), 3) * 0.4     // not downhill
                case (.rest, _): score -= min(max(grade, -4), 4) * 0.5     // recover on the way down
                default: break
                }
                // 20 halvings find the speed to within 0.03 mm a second: this runs tens of thousands of times as
                // the ride starts.
                let v = Physics.steadySpeed(power: max(ftp * step.pct(at: t - workout.starts[i]), 40), grade: grade, mass: mass, halvings: 20)
                d += max(v, 0.5) * dt
                t += dt
            }
            // The start line wins a tie, and a small margin: don't move for nothing.
            if score > best.score + (k == 0 ? 0 : 1e-6) { best = (score, start) }
            if k == 0 { best.score += 20 }
        }
        return best.start
    }
}
