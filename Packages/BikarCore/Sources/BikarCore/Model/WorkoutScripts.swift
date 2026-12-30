import Foundation

// Where the coach's words go in a workout. A workout's file gives each step its calls (`WorkoutStep.calls`, written
// in `Resources/Workouts/*.json` or a rider's own file; see docs/workout-format.md). Each call hangs on its step:
//
//   .at(90, …)     90 seconds after the step starts            ("at": "1:30" in a file)
//   .toGo(30, …)   30 seconds before the step ends             ("toGo": 30)
//   .ahead(15, …)  15 seconds before the step starts           ("before": 15)
//
// so a step you skip, stretch or repeat as you ride takes its lines with it. `WorkoutCoach.plan` keeps calls at least
// 12 seconds apart and never quiet for more than about two and a half minutes (`minGap`, `maxQuiet`).
// A step with no calls (a workout from another app, one you built, or a step added as you ride) gets lines chosen by
// position from the curated sets at the end of this file, never at random.
//
// Each line is a title (a couple of words, shown big), a detail (one line under it) and, for the voice, what's said.


// MARK: - The script format

/// A line the coach says: what, and where in its step.
public struct ScriptLine: Hashable, Sendable, Codable {
    public enum Anchor: Hashable, Sendable, Codable {
        /// Seconds after the step starts.
        case start(Double)
        /// Seconds before the step ends.
        case end(Double)
        /// Seconds before the step starts.
        case ahead(Double)
    }

    public var anchor: Anchor
    public var call: WorkoutCoach.Call

    public static func at(_ seconds: Double, _ call: WorkoutCoach.Call) -> Self { Self(anchor: .start(seconds), call: call) }
    public static func toGo(_ seconds: Double, _ call: WorkoutCoach.Call) -> Self { Self(anchor: .end(seconds), call: call) }
    public static func ahead(_ seconds: Double, _ call: WorkoutCoach.Call) -> Self { Self(anchor: .ahead(seconds), call: call) }

    /// When it's said, in a step that starts at `start` and lasts `seconds`; nil when the step has been cut too short
    /// to hold it.
    public func time(start: Double, seconds: Double) -> Double? {
        guard seconds > 0 else { return nil }
        switch anchor {
        case .start(let s): return s == 0 || s < seconds - 2 ? start + s : nil
        case .end(let s): return s <= seconds - 3 ? start + seconds - s : nil
        case .ahead(let s): return start - s
        }
    }
}

extension WorkoutCoach.Call {
    /// Into an effort: GO, CLIMB, SPRINT.
    public static func go(_ text: String, _ detail: String? = nil, say: String? = nil) -> Self { Self(text: text, detail: detail, style: .go, spoken: say) }
    /// Through the hard work: focus, form, push.
    public static func push(_ text: String, _ detail: String? = nil, say: String? = nil) -> Self { Self(text: text, detail: detail, style: .push, spoken: say) }
    /// The warm-up, getting ready, steady riding.
    public static func info(_ text: String, _ detail: String? = nil, say: String? = nil) -> Self { Self(text: text, detail: detail, style: .info, spoken: say) }
    /// Recoveries and the cool-down.
    public static func relax(_ text: String, _ detail: String? = nil, say: String? = nil) -> Self { Self(text: text, detail: detail, style: .relax, spoken: say) }
    /// The end.
    public static func done(_ text: String, _ detail: String? = nil, say: String? = nil) -> Self { Self(text: text, detail: detail, style: .done, spoken: say) }
}

/// What the coach's standard lines know about the step they're for.
public struct ScriptStep: Sendable {
    public let step: WorkoutStep
    /// The step's place among the workout's steps of its kind, from 1, and how many there are: the 2nd recovery of 4.
    /// Openers count apart from the rest of the warm-up.
    public let nth: Int
    public let of: Int
    /// An effort's number in the whole workout, from 1. For any other step, how many efforts have been ridden before it.
    public let effort: Int
    /// How many efforts the workout has.
    public let efforts: Int
    /// For any step but an effort: the last effort before it, if there's been one.
    public let before: WorkoutStep?

    public var seconds: Double { step.seconds }
    public var rep: Int { step.rep ?? 1 }
    public var reps: Int { step.repCount ?? 1 }
    public var set: Int { step.set ?? 1 }
    public var sets: Int { step.setCount ?? 1 }
    /// The target, as a whole percentage of FTP.
    public var pct: Int { Int((max(step.from, step.to) * 100).rounded()) }
    /// The workout's last effort.
    public var isLast: Bool { step.role == .work && effort == efforts }
    public var isLastSet: Bool { self.set == sets }
    public var isLastRep: Bool { rep == reps }
    /// Not an effort, and every effort is behind it.
    public var isAfterWork: Bool { step.role != .work && efforts > 0 && effort == efforts }
    /// Not an effort, and the next effort is the last one.
    public var nextIsLast: Bool { step.role != .work && effort + 1 == efforts }
}

/// The `k`th of a list (counting from 0), going round again after the end.
private func cycle(_ calls: [WorkoutCoach.Call], _ k: Int) -> WorkoutCoach.Call {
    calls[((k % calls.count) + calls.count) % calls.count]
}


// MARK: - Placing the lines

public enum WorkoutScripts {
    /// Every line of a workout, placed on the clock: each step's own calls, or for a step without any, lines chosen
    /// for it. Not yet spaced out (`WorkoutCoach.plan` does that).
    public static func lines(for w: Workout) -> [WorkoutCoach.Cue] {
        guard !w.steps.isEmpty, w.duration > 0 else { return [] }
        let info = context(w)
        var out: [WorkoutCoach.Cue] = []
        for (i, s) in w.steps.enumerated() {
            let lines = s.calls ?? fallback(w, i, info[i])
            for line in lines {
                guard let t = line.time(start: w.starts[i], seconds: s.seconds), t > 0, t <= w.duration else { continue }
                out.append(WorkoutCoach.Cue(at: t, call: line.call, step: i))
            }
        }
        let finish = w.finish ?? .done("WORKOUT COMPLETE", w.name, say: "Workout complete. Brilliant riding.")
        out.append(WorkoutCoach.Cue(at: w.duration, call: finish, step: w.steps.count - 1))
        return out.sorted { $0.at < $1.at }
    }

    /// Each step as a script sees it.
    public static func context(_ w: Workout) -> [ScriptStep] {
        func kind(_ s: WorkoutStep) -> String { s.role == .warmup && s.cue == .spin ? "opener" : s.role.rawValue }
        var totals: [String: Int] = [:]
        for s in w.steps { totals[kind(s), default: 0] += 1 }
        let efforts = w.workCount
        var seen: [String: Int] = [:]
        var done = 0
        var last: WorkoutStep?
        return w.steps.map { s in
            seen[kind(s), default: 0] += 1
            if s.role == .work { done += 1 }
            defer { if s.role == .work { last = s } }
            return ScriptStep(step: s, nth: seen[kind(s)]!, of: totals[kind(s)]!, effort: done, efforts: efforts, before: s.role == .work ? nil : last)
        }
    }

    // MARK: Workouts without a script

    /// Lines for a step without calls of its own (a workout from another app or built here, or a step added as you
    /// ride): chosen by the step's role and its place in the workout.
    private static func fallback(_ w: Workout, _ i: Int, _ s: ScriptStep) -> [ScriptLine] {
        let step = s.step
        let start = w.starts[i]
        let prev = i > 0 ? w.steps[i - 1] : nil
        let next = i + 1 < w.steps.count ? w.steps[i + 1] : nil
        let cadence = step.cadence.map { " · \($0) rpm" } ?? ""
        /// Lines every `every` seconds through the step from `first`, stopping `margin` short of its end.
        func through(_ first: Double, every: Double, margin: Double, _ words: (_ k: Int, _ t: Double) -> WorkoutCoach.Call) -> [ScriptLine] {
            var out: [ScriptLine] = []
            var t = first, k = 0
            while t <= step.seconds - margin {
                out.append(.at(t, words(k, t)))
                t += every
                k += 1
            }
            return out
        }

        switch step.role {
        case .warmup where step.cue == .spin:
            return [.at(0, .info("OPENER", "\(Int(step.seconds)) s of quick feet\(cadence)", say: "Opener. Quick feet."))]

        case .warmup:
            let firstEffort = w.steps.firstIndex { $0.role == .work }
            return through(i == 0 ? 3 : 45, every: 90, margin: 30) { _, t in
                let slot = Int((start + t) / 90)
                guard slot > 0 else {
                    if let f = firstEffort {
                        let m = max(Int((w.starts[f] / 60).rounded()), 1)
                        return .info("WARM UP EASY", "First effort in \(m) min", say: "Warm up easy. First effort in \(m) minutes.")
                    }
                    return .info("WARM UP EASY", "Let the legs wake up gently", say: "Warm up easy.")
                }
                return cycle(Fallback.warmup, slot - 1)
            }

        case .work:
            var out: [ScriptLine] = []
            let what = WorkoutCoach.describe(step)
            let firstOfLastSet = s.sets > 1 && s.isLastSet && s.rep == 1 && !s.isLast
            let lastRep = s.reps > 1 && s.isLastRep && !s.isLast
            if let prev, prev.role != .work, prev.seconds >= 30 {
                out.append(.ahead(15, s.isLast ? .info("LAST EFFORT NEXT", what, say: "Last effort in fifteen. Make it count.")
                                               : .info("GET READY", what, say: "Get ready. Next effort in fifteen.")))
            }
            var go: WorkoutCoach.Call
            switch step.cue {
            case .sprint: go = .go("SPRINT!", step.isFree ? "Everything you've got" : what, say: "Sprint! Everything you've got!")
            case .climb: go = .go("CLIMB!", what, say: "Climb! Settle in and drive.")
            case .spin: go = .go("SPIN IT UP!", "Quick feet, light pressure\(cadence)", say: "Spin it up! Quick feet.")
            default: go = .go("GO!", what, say: "Go!")
            }
            if s.isLast {
                go.text = "LAST ONE · " + go.text
                go.spoken = "Last one! Make it count. " + (go.spoken ?? "")
            } else if firstOfLastSet {
                go.text = "LAST SET · " + go.text
                go.spoken = "Last set! " + (go.spoken ?? "")
            } else if lastRep {
                go.text = "LAST REP · " + go.text
                go.spoken = "Last rep of the set! " + (go.spoken ?? "")
            }
            out.append(.at(0, go))
            let d = step.seconds
            if d >= 25 && d < 120 {
                // One word in the middle: the cadence asked for, or hold it.
                out.append(.at((d / 2).rounded(), step.cadence.map { .push("HOLD \($0) RPM", "Smooth, even strokes", say: "Cadence \($0). Hold it.") }
                                ?? (s.isLast ? .push("DIG DEEP", "The last effort. Hold it", say: "Dig deep!") : .push("HOLD IT", "Breathe deep. Stay smooth", say: "Hold it."))))
            } else if d >= 120 {
                // Halfway, and in a long effort the minutes left every five; between them, every 90 s or so, a word on
                // form, breathing or focus (and in the second half of the last effort, a push).
                var marks: [(at: Double, call: WorkoutCoach.Call)] = []
                if d >= 240 {
                    marks.append(((d / 2).rounded(), s.isLast ? .push("HALFWAY", "Half of the last effort. Dig in", say: "Halfway through the last one. Dig in.")
                                                              : .push("HALFWAY", "Hold it right there", say: "Halfway through this one. Hold it.")))
                }
                var left = 300.0
                while d >= 480 && left <= d - 150 {
                    let m = Int(left / 60)
                    if !marks.contains(where: { abs($0.at - (d - left)) < 45 }) {
                        marks.append((d - left, .push("\(m) MIN TO GO", s.isLast ? "The last of the work. Stay on it" : "Same steady pressure", say: "\(m) minutes to go.")))
                    }
                    left += 300
                }
                out += marks.map { .at($0.at, $0.call) }
                var t = 60.0, k = 0
                while t <= d - 55 {
                    if !marks.contains(where: { abs($0.at - t) < 30 }) {
                        if k == 0, let c = step.cadence {
                            out.append(.at(t, .info("\(c) RPM", "Hold the cadence. Round, even strokes", say: "Cadence \(c). Smooth and even.")))
                        } else {
                            out.append(.at(t, cycle(s.isLast && t > d / 2 ? Fallback.lastEffort : Fallback.effort, k + s.effort)))
                        }
                        k += 1
                    }
                    t += 90
                }
                out.append(.toGo(30, s.isLast ? .push("30 SECONDS!", "The last 30 of the work. Hold it", say: "Thirty seconds. The last of the work!")
                                              : .push("30 SECONDS", "Hold it to the end", say: "Thirty seconds left.")))
            }
            if d >= 60, next?.role != .work {
                out.append(.toGo(10, s.isLast ? .push("10 SECONDS!", "Empty the tank", say: "Ten seconds! Empty the tank!")
                                              : .push("10 SECONDS", "Nearly there", say: "Ten seconds.")))
            }
            return out

        case .rest where s.effort > 0 && prev?.role == .work:
            guard step.seconds >= 30 else { return [] }
            let first: WorkoutCoach.Call
            if s.isAfterWork {
                first = .relax("WORK DONE", "Spin easy. The hard part's over", say: "That's the work done. Spin easy.")
            } else if s.nextIsLast {
                first = .relax("ONE LEFT", "Recover well. The last effort's next", say: "Spin easy. One left.")
            } else {
                first = cycle(Fallback.recover, s.nth - 1)
            }
            var out: [ScriptLine] = [.at(3, first)]
            if step.seconds >= 120 { out += through(60, every: 90, margin: 40) { k, _ in cycle(Fallback.reset, k + s.nth) } }
            return out

        case .rest, .steady:
            var out: [ScriptLine] = []
            if start > 1 {
                let title = step.label.uppercased()
                let level = step.isFree ? "Ride as you like\(cadence)"
                    : step.heartZone.map { "Heart zone \($0)\(cadence) · settle in" } ?? "\(s.pct)%\(cadence) · settle into a rhythm"
                out.append(.at(0, .info(title.count <= 18 ? title : "STEADY", s.isAfterWork && !step.isFree ? "The hard work's done. Ride steady" : level)))
            }
            out += through(100, every: 100, margin: 30) { k, _ in
                if k == 0, let c = step.cadence { return .info("\(c) RPM", "Hold the cadence there", say: "Cadence \(c).") }
                return cycle(Fallback.steady, k + (s.nth - 1) * 3)
            }
            return out

        case .cooldown:
            var out: [ScriptLine] = [.at(3, .relax("COOL DOWN", w.workCount > 0 ? "\(w.workCount) efforts done. You've earned it" : "Ease right off. You've earned it",
                                                   say: "Cool down now. You've earned it."))]
            out += through(100, every: 100, margin: 75) { k, _ in cycle(Fallback.cooldown, k) }
            if step.seconds >= 150 { out.append(.toGo(60, .relax("ALMOST DONE", "One minute to go", say: "Almost done. One minute."))) }
            return out

        case .ramp:
            return [.at(0, .push("\(s.pct)%", "Hold it as long as you can"))]
        }
    }

    /// A check-in for a stretch the script leaves quiet for too long (a step you've made longer as you ride): the
    /// `k`th, worded for the part of the workout it falls in.
    public static func checkIn(_ role: WorkoutStep.Role, _ k: Int) -> WorkoutCoach.Call {
        switch role {
        case .warmup: cycle([.info("KEEP SPINNING", "Easy and relaxed. No rush"), .info("STAY LOOSE", "Soft hands, relaxed shoulders")], k)
        case .work: cycle([.push("STAY ON IT", "Steady pressure. Breathe deep"), .push("HOLD IT", "Smooth and strong")], k)
        case .rest: cycle([.relax("STAY EASY", "Spin light. Let the legs refill"), .relax("BREATHE", "Slow it right down")], k)
        case .steady: cycle([.info("STEADY", "Same smooth pace"), .info("DRINK", "A sip while you ride")], k)
        case .cooldown: cycle([.relax("EASY SPIN", "Let everything settle"), .relax("STRETCH", "Sit up tall, roll your shoulders")], k)
        case .ramp: .push("HOLD IT", "Keep the legs turning")
        }
    }

    /// The curated lines for workouts without a script, taken in order.
    private enum Fallback {
        static let warmup: [WorkoutCoach.Call] = [
            .info("SPIN THE LEGS", "Light gear, quick and easy", say: "Spin the legs. Light and easy."),
            .info("LOOSEN UP", "Drop your shoulders, soft hands", say: "Loosen up. Drop your shoulders."),
            .info("BREATHE DEEP", "Long, slow breaths as it warms up", say: "Long, slow breaths."),
            .info("DRINK", "A few sips before the work starts"),
            .info("SETTLE IN", "Find a smooth, easy rhythm"),
        ]
        static let effort: [WorkoutCoach.Call] = [
            .info("SETTLE IN", "Find your rhythm. Breathe steady", say: "Settle in. Breathe steady."),
            .info("RELAX UP TOP", "Loose shoulders, still upper body"),
            .push("BREATHE", "Deep and rhythmic. Don't hold it", say: "Breathe deep."),
            .info("FORM CHECK", "Knees in line, smooth circles"),
            .push("STAY FOCUSED", "Strong and steady to the end", say: "Stay focused."),
        ]
        static let lastEffort: [WorkoutCoach.Call] = [
            .push("LAST ONE", "Make it your best", say: "Last one. Make it your best."),
            .push("DIG IN", "This is where it counts", say: "Dig in. This is where it counts."),
            .push("STAY ON IT", "Don't let the power drift"),
            .push("STAY STRONG", "Every minute here counts", say: "Stay strong."),
        ]
        static let recover: [WorkoutCoach.Call] = [
            .relax("RECOVER", "Spin easy. Breathe it all out", say: "Recover. Spin easy."),
            .relax("EASE OFF", "Light pedalling. Let the legs refill", say: "Ease off. Let the legs refill."),
            .relax("SPIN EASY", "Shake out your hands and relax", say: "Spin easy."),
            .relax("BREATHE", "Slow your breathing right down", say: "Breathe it down."),
        ]
        static let reset: [WorkoutCoach.Call] = [
            .info("DRINK", "Sip while it's easy"),
            .info("RESET", "Mind on the next one. Calm start"),
            .info("STAY LOOSE", "Relax your shoulders and grip"),
        ]
        static let steady: [WorkoutCoach.Call] = [
            .info("FIND A RHYTHM", "Smooth, even pedalling"),
            .info("RELAX", "Loose hands, soft elbows"),
            .info("DRINK", "Little and often"),
            .info("BREATHE", "Calm, steady breathing"),
            .info("FORM CHECK", "Knees in line, smooth circles"),
            .info("STAY SMOOTH", "Even pressure through every stroke"),
        ]
        static let cooldown: [WorkoutCoach.Call] = [
            .relax("SPIN IT OUT", "Easy gear. Let your heart rate fall", say: "Spin it out. Let your heart rate fall."),
            .relax("STRETCH", "Sit up tall, roll your shoulders"),
            .relax("DRINK", "Start refuelling now"),
        ]
    }
}
