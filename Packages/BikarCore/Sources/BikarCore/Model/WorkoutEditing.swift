import Foundation

// A workout isn't fixed once you're riding it: you can skip a step, stretch one, or go again. Each change makes a
// new workout from the old one, so the clock, the coach and the strip all follow from the same steps.

extension Workout {
    /// The same workout with other steps.
    public func with(steps: [WorkoutStep]) -> Workout {
        Workout(id: id, name: name, focus: focus, summary: summary, steps: Workout.numbered(steps), origin: origin, note: note, finish: finish)
    }

    /// Ends the step running at `t` there and then, so the next one starts now. On the last step, the workout ends.
    public func skipping(at t: Double) -> Workout {
        guard !steps.isEmpty, t < duration else { return self }
        var out = steps
        let i = stepIndex(at: t)
        let local = max(t - starts[i], 0.1)
        out[i].to = out[i].pct(at: local)
        out[i].seconds = local
        return with(steps: out)
    }

    /// Makes the step running at `t` last `seconds` longer (a ramp carries on at the level it had reached).
    public func extending(at t: Double, by seconds: Double) -> Workout {
        guard !steps.isEmpty, t < duration, seconds > 0 else { return self }
        var out = steps
        let i = stepIndex(at: t)
        if out[i].from == out[i].to {
            out[i].seconds += seconds
        } else {
            // A ramp isn't stretched (that would drop the target under you): it gets a level stretch at its end.
            var more = out[i]
            more.seconds = seconds
            more.from = out[i].to
            more.rep = nil; more.repCount = nil; more.work = nil
            // Its own words, not the ramp's again.
            more.calls = nil
            if more.role == .work { more.role = .steady; more.set = nil; more.setCount = nil }
            out.insert(more, at: i + 1)
        }
        return with(steps: out)
    }

    /// Whether `repeating(at:)` has an effort to add: you're in an effort, or recovering from one.
    public func canRepeat(at t: Double) -> Bool {
        guard !steps.isEmpty, t < duration, !isTest else { return false }
        let i = stepIndex(at: t)
        return steps[i].role == .work || (steps[i].role == .rest && steps[..<i].contains { $0.role == .work })
    }

    /// One more of the effort you're in (or the one you've just done), with its recovery, straight after this step.
    public func repeating(at t: Double) -> Workout? {
        guard canRepeat(at: t) else { return nil }
        let i = stepIndex(at: t)
        guard let w = steps[...i].lastIndex(where: { $0.role == .work }) else { return nil }
        var effort = steps[w]
        effort.rep = nil; effort.repCount = nil; effort.work = nil
        // The recovery that goes with it: the one after it, or before it, or a minute easy.
        var rest = WorkoutStep(role: .rest, seconds: min(max(effort.seconds, 30), 180), from: 0.5, to: 0.5, label: "Easy")
        if w + 1 < steps.count, steps[w + 1].role == .rest { rest = steps[w + 1] }
        else if w > 0, steps[w - 1].role == .rest { rest = steps[w - 1] }
        // The extra effort and recovery get the coach's standard lines for where they now sit, not a copy of words
        // written for another rep ("climb 3 of 5", "last one").
        effort.calls = nil
        rest.calls = nil
        var out = steps
        out.insert(contentsOf: steps[i].role == .work ? [rest, effort] : [effort, rest], at: i + 1)
        return with(steps: out)
    }

    /// The ramp test is over at `t` (you couldn't hold the target): the rest of the ramp goes, and the cool-down starts.
    public func endingRamp(at t: Double) -> Workout {
        guard !steps.isEmpty, t < duration else { return self }
        let i = stepIndex(at: t)
        guard steps[i].role == .ramp else { return self }
        var out = Array(steps[...i])
        out[i].seconds = max(t - starts[i], 0.1)
        out.append(contentsOf: steps[(i + 1)...].filter { $0.role != .ramp })
        return with(steps: out)
    }
}

// MARK: - The ramp test

extension Workout {
    /// The ramp in watts: where it starts, and how much harder each minute is than the last. It's the same for everyone
    /// whatever their threshold is set to, so a threshold set too low or too high doesn't change the test's result. A
    /// rider with a low threshold gets a gentler ramp, or it would be over in a few minutes.
    public static func rampWatts(ftp: Double) -> (start: Double, step: Double) { ftp < 160 ? (50, 10) : (100, 20) }
    /// Your threshold is about three-quarters of the best minute you rode in the ramp.
    public static let rampFactor = 0.75

    /// The ramp test: an easy warm-up, then a step up every minute until you can't hold the target. However long you
    /// last, the cool-down follows. Your threshold comes from your best minute (`rampFactor`). Its steps and words are a
    /// file like any other workout's (`Resources/Workouts/ramp-test.json`, marked `"test": "ramp"`); what makes it a test
    /// (it ends when you do, and gives a threshold) is the ride's.
    public static let rampTest: Workout = WorkoutCatalog.bundled.rampTest
        ?? Workout(id: "ramp-test", name: "Ramp Test", focus: .test, summary: "", steps: [], origin: .test)

    /// The ramp test as this rider rides it: `rampWatts` as fractions of their threshold, up to twice it, each minute with
    /// the words written for the nearest level. Any other workout is itself.
    public func ramped(ftp: Double) -> Workout {
        guard isTest, ftp > 0, let first = steps.firstIndex(where: { $0.role == .ramp }) else { return self }
        let written = steps.filter { $0.role == .ramp }
        let ramp = Workout.rampWatts(ftp: ftp)
        let count = max(Int(((2 * ftp - ramp.start) / ramp.step).rounded(.up)) + 1, 20)
        var lastWords: Int?
        let minutes = (0..<count).map { i -> WorkoutStep in
            let watts = ramp.start + ramp.step * Double(i), level = watts / ftp
            // The first minute says the ramp has started; the others take the words nearest their level, never the first's.
            let words = i == 0 ? 0 : written.indices.dropFirst().min { abs(written[$0].from - level) < abs(written[$1].from - level) } ?? 0
            var step = written[words]
            step.from = level
            step.to = level
            step.label = "Step \(i + 1)"
            if var calls = step.calls, !calls.isEmpty {
                if i == 0 {
                    calls[0].call.detail = "Easy for now. \(Int(ramp.step)) W harder every minute"
                    calls[0].call.spoken = "The ramp starts now. Easy for now, \(Int(ramp.step)) watts harder every minute."
                } else {
                    calls[0].call.text = "STEP \(i + 1) · \(Int(watts)) W"
                    // Two minutes near the same level: its words are said once.
                    if words == lastWords {
                        calls[0].call.detail = "Hold it. Seated, smooth"
                        calls[0].call.spoken = nil
                    }
                }
                step.calls = calls
            }
            lastWords = words
            return step
        }
        return with(steps: Array(steps[..<first]) + minutes + steps[first...].filter { $0.role != .ramp })
    }

    /// The threshold a ramp test gives, from the best one-minute power in it.
    public static func rampThreshold(bestMinute watts: Double) -> Double { (watts * rampFactor).rounded() }
}

// MARK: - Alternates

extension Workout {
    /// The nearest thing to this workout in each direction, from the library.
    public struct Alternates: Equatable, Sendable {
        public var easier: Workout?
        public var harder: Workout?
        public var shorter: Workout?
        public var longer: Workout?
        public var isEmpty: Bool { easier == nil && harder == nil && shorter == nil && longer == nil }
    }

    /// Easier and harder are about the same length (within a quarter of an hour) and the next step down or up in
    /// training stress; shorter and longer are the same kind of session where there is one. A test is never offered
    /// in place of a training session.
    public func alternates(in pool: [Workout] = Workout.library) -> Alternates {
        let others = pool.filter { $0.id != id && $0.focus != .test }
        let near = others.filter { abs($0.minutes - minutes) <= 15 }
        func closest(_ list: [Workout], _ score: (Workout) -> Double) -> Workout? { list.min { score($0) < score($1) } }
        // Easier means less stress and no more intense (a shorter, sharper session isn't an easier day); harder, the reverse.
        let easier = closest(near.filter { $0.tss < tss - 3 && $0.intensity <= intensity + 0.02 }) { tss - $0.tss + Double(abs($0.minutes - minutes)) * 0.5 }
        let harder = closest(near.filter { $0.tss > tss + 3 && $0.intensity >= intensity - 0.02 }) { $0.tss - tss + Double(abs($0.minutes - minutes)) * 0.5 }
        func byLength(_ list: [Workout]) -> Workout? {
            // The same kind first; failing that, the one closest in intensity.
            closest(list) { Double(abs($0.minutes - minutes)) + ($0.focus == focus ? 0 : 60) + abs($0.intensity - intensity) * 40 }
        }
        // Each suggestion is a different workout.
        let taken = [easier?.id, harder?.id].compactMap { $0 }
        return Alternates(easier: easier, harder: harder,
                          shorter: byLength(others.filter { $0.minutes < minutes && !taken.contains($0.id) }),
                          longer: byLength(others.filter { $0.minutes > minutes && !taken.contains($0.id) }))
    }
}

// MARK: - Outline

extension Workout {
    /// One line of the workout written out: "3 × 8:00 threshold at 100%, 4:00 easy".
    public struct OutlineLine: Hashable, Sendable, Identifiable {
        public var id: Int
        public var text: String
        /// The target, for the line's colour.
        public var pct: Double
        public var seconds: Double
    }

    /// The workout as a list you can read: repeated efforts gathered into "n × …" lines.
    public var outline: [OutlineLine] {
        func pct(_ p: Double) -> String { "\(Int((p * 100).rounded()))%" }
        func describe(_ s: WorkoutStep) -> String {
            let level: String
            if s.isFree {
                level = s.role == .work && (s.cue == .sprint || s.seconds <= 30) ? "flat out" : "ridden free"
            } else if let z = s.heartZone {
                level = "in heart zone \(z)"
            } else {
                level = s.from == s.to ? "at " + pct(s.from) : "from \(pct(s.from)) to \(pct(s.to))"
            }
            return "\(Format.clock(s.seconds)) \(s.label.lowercased()) \(level)" + (s.cadence.map { " · \($0) rpm" } ?? "")
        }
        func same(_ a: WorkoutStep, _ b: WorkoutStep) -> Bool {
            a.role == b.role && abs(a.seconds - b.seconds) < 0.5 && abs(a.from - b.from) < 0.005 && abs(a.to - b.to) < 0.005 && a.label == b.label
        }
        var out: [OutlineLine] = []
        var i = 0
        while i < steps.count {
            let s = steps[i]
            // A run of ramp steps is one line.
            if s.role == .ramp {
                var j = i
                while j + 1 < steps.count, steps[j + 1].role == .ramp { j += 1 }
                let total = steps[i...j].reduce(0) { $0 + $1.seconds }
                out.append(OutlineLine(id: i, text: "Up to \(Format.clock(total)) of ramp, harder every minute until you stop",
                                       pct: 1.0, seconds: total))
                i = j + 1
                continue
            }
            guard s.role == .work else {
                out.append(OutlineLine(id: i, text: describe(s), pct: (s.from + s.to) / 2, seconds: s.seconds))
                i += 1
                continue
            }
            // Efforts the same as this one, each followed by the same recovery.
            let rest = i + 1 < steps.count && steps[i + 1].role == .rest ? steps[i + 1] : nil
            let stride = rest == nil ? 1 : 2
            var n = 1
            var j = i + stride
            while j < steps.count, same(steps[j], s) {
                if let rest, j - 1 >= 0, !same(steps[j - 1], rest) { break }
                n += 1
                j += stride
            }
            // The recovery after the last one belongs to the run only if it's the same again.
            var end = i + (n - 1) * stride + 1
            var seconds = Double(n) * s.seconds + Double(n - 1) * (rest?.seconds ?? 0)
            if let rest, end < steps.count, same(steps[end], rest), n > 1 { end += 1; seconds += rest.seconds }
            var text = n > 1 ? "\(n) × " + describe(s) : describe(s)
            if let rest, n > 1 { text += ", \(Format.clock(rest.seconds)) easy" }
            out.append(OutlineLine(id: i, text: text, pct: max(s.from, s.to), seconds: seconds))
            i = end
        }
        return out
    }
}
