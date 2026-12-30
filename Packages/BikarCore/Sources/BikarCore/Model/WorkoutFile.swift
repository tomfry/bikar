import Foundation

/// A workout file: one workout and what the coach says through it, as JSON. The app's own workouts ship as these
/// (`Resources/Workouts`, one file each) and riders add their own (`Documents/Workouts`). The format is written up in
/// docs/workout-format.md, and step by step in docs/agents/writing-workouts.md (with a JSON Schema beside it).
///
///     { "format": "bikar-workout", "version": 1, "id": "my-hills", "name": "My Hills",
///       "steps": [ { "type": "warmup", "duration": "8:00", "from": 45, "to": 70 },
///                  { "type": "set", "repeat": 4, "steps": [ { "type": "work", "duration": "3:00", "power": 105 } ],
///                    "between": [ { "type": "rest", "duration": "2:00", "power": 50 } ] },
///                  { "type": "cooldown", "duration": "5:00", "from": 60, "to": 40 } ] }
///
/// Power is a percentage of FTP; times are seconds or "m:ss". A step's `calls` are what the coach says in it; a step
/// without them gets the coach's standard lines, and `"calls": []` keeps it quiet.
public enum WorkoutFile {
    public static let format = "bikar-workout"
    public static let version = 1

    /// What's wrong with a file, in words a rider can act on: "step 3, call 2: give one of "at", "toGo" or "before"".
    public struct Problem: Error, LocalizedError, Equatable, Sendable {
        public let message: String
        public init(_ message: String) { self.message = message }
        public var errorDescription: String? { message }
    }

    /// A workout read from a file, and where it sits among the workouts of its length, if the file says.
    public struct Entry: Sendable {
        public var workout: Workout
        public var order: Int?
    }

    // The limits a file is held to. The screen fits a title of about 22 characters and a detail of about 48; longer
    // ones shrink to fit, and these caps only stop the absurd.
    public static let titleLimit = 40
    public static let detailLimit = 100
    public static let spokenLimit = 240
    public static let powerRange = 20.0...300.0
    public static let cadenceRange = 30...200
    public static let heartZones = 1...5
    public static let longest = 6 * 3600.0
    public static let mostReps = 50

    /// Every field a file can have, by where it goes. A test keeps this, the reader and docs/agents/workout.schema.json
    /// in step.
    public static let fields: [String: Set<String>] = [
        "workout": ["format", "version", "id", "name", "focus", "summary", "note", "order", "test", "steps", "finish"],
        "step": ["type", "duration", "power", "from", "to", "cue", "cadence", "heartZone", "label", "free", "calls", "firstCalls", "lastCalls"],
        "set": ["type", "repeat", "steps", "between"],
        "call": ["at", "toGo", "before", "text", "detail", "say", "style"],
        "finish": ["text", "detail", "say"],
    ]

    public static let stepTypes = ["warmup", "work", "rest", "steady", "cooldown", "ramp", "set"]
    public static let cues = ["effort", "sprint", "climb", "spin", "steady"]

    // MARK: - Reading

    /// Reads a file's bytes. `origin` is what a workout from this file counts as (the app's own are `.library`, a
    /// rider's `.imported`); a ramp test is always `.test`.
    public static func decode(_ data: Data, origin: Workout.Origin = .imported) throws -> Entry {
        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: data)
        } catch {
            let at = ((error as NSError).userInfo["NSJSONSerializationErrorIndex"] as? Int).map { index in
                " (line \(data.prefix(index).filter { $0 == 0x0A }.count + 1))"
            } ?? ""
            throw Problem("Not valid JSON\(at): check for a missing comma, quote or bracket.")
        }
        guard let top = root as? [String: Any] else { throw Problem("Should be one JSON object, { … }, holding a workout.") }
        var f = Fields(top, "")
        guard try f.string("format") == format else {
            throw Problem("Not a Bikar workout: it needs \"format\": \"\(format)\".")
        }
        guard let v = try f.int("version") else { throw Problem("Needs \"version\": \(version).") }
        guard v <= version else { throw Problem("Written for a newer Bikar (version \(v)); this one reads version \(version).") }
        guard v >= 1 else { throw Problem("Has \"version\": \(v); the first version is 1.") }
        guard let id = try f.string("id") else { throw Problem("Needs an \"id\", like \"my-hill-repeats\".") }
        guard id.count <= 60, id.range(of: #"^[a-z0-9]+(-[a-z0-9]+)*$"#, options: .regularExpression) != nil else {
            throw Problem("The id \"\(id)\" won't do: use lowercase letters, digits and single hyphens, like \"my-hill-repeats\".")
        }
        guard let name = try f.string("name")?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            throw Problem("Needs a \"name\", like \"My Hill Repeats\".")
        }
        guard name.count <= 60 else { throw Problem("The name is over 60 characters.") }
        let test = try f.string("test")
        if let test, test != "ramp" { throw f.fail("\"test\" can only be \"ramp\" (the FTP ramp test).") }
        let isRamp = test == "ramp"
        var focus: Workout.Focus? = nil
        if let raw = try f.string("focus") {
            guard let fo = focusNamed(raw) else {
                throw f.fail("unknown focus \"\(raw)\". Use one of: \(Workout.Focus.allCases.map(focusName).joined(separator: ", ")).")
            }
            focus = fo
        }
        let summary = try f.string("summary")
        let note = try f.string("note")
        let order = try f.int("order")
        guard let list = try f.array("steps"), !list.isEmpty else { throw Problem("Needs \"steps\": a list of at least one step.") }
        var reader = StepReader(allowRamp: isRamp)
        let steps = try reader.read(list)
        let total = steps.reduce(0) { $0 + $1.seconds }
        guard total <= longest else { throw Problem("It's \(Format.clock(total)) long; a workout can be up to six hours.") }
        var finish: WorkoutCoach.Call? = nil
        if let o = try f.object("finish") {
            var c = Fields(o, "finish")
            finish = try callWords(&c, style: .done)
            try c.done()
        }
        try f.done()
        var w = Workout(id: id, name: name, focus: isRamp ? .test : (focus ?? Workout.focus(of: steps)), summary: summary ?? "",
                        steps: Workout.numbered(steps), origin: isRamp ? .test : origin, note: note, finish: finish)
        if summary == nil {
            // One line from the steps, as for a file from another app.
            w = Workout(id: w.id, name: w.name, focus: w.focus, summary: w.described().summary, steps: w.steps, origin: w.origin,
                        note: w.note, finish: w.finish)
        }
        return Entry(workout: w, order: order)
    }

    /// Reads the steps, set blocks and all, into the workout's flat list. Each set block's efforts share a set.
    private struct StepReader {
        let allowRamp: Bool
        var nextSet = 1
        var ramps = 0

        /// A step as written, before a set block repeats it.
        struct Template {
            var step: WorkoutStep
            var calls: [ScriptLine]?
            var first: [ScriptLine]?
            var last: [ScriptLine]?
        }

        mutating func read(_ list: [Any]) throws -> [WorkoutStep] {
            var out: [WorkoutStep] = []
            for (k, item) in list.enumerated() {
                let place = "step \(k + 1)"
                guard let o = item as? [String: Any] else { throw Problem("\(place) should be an object, { \"type\": … }.") }
                var f = Fields(o, place)
                if try f.string("type") == "set" {
                    out += try set(&f)
                } else {
                    out.append(try instance(template(&f, inSet: false), rep: 1, of: 1, set: nil))
                }
                try f.done()
            }
            return out
        }

        private mutating func set(_ f: inout Fields) throws -> [WorkoutStep] {
            let reps = try f.int("repeat") ?? 1
            guard (1...mostReps).contains(reps) else { throw f.fail("\"repeat\" should be from 1 to \(mostReps).") }
            guard let list = try f.array("steps"), !list.isEmpty else { throw f.fail("a set needs \"steps\": what to ride each time round.") }
            let body = try templates(list, f.place, "step")
            let between = try templates(try f.array("between") ?? [], f.place, "between step")
            guard body.contains(where: { $0.step.role == .work }) else { throw f.fail("a set needs at least one \"work\" step.") }
            let id = nextSet
            nextSet += 1
            var out: [WorkoutStep] = []
            for r in 1...reps {
                out += body.map { instance($0, rep: r, of: reps, set: id) }
                if r < reps { out += between.map { instance($0, rep: r, of: reps - 1, set: id, reps: reps) } }
            }
            return out
        }

        private mutating func templates(_ list: [Any], _ place: String, _ what: String) throws -> [Template] {
            try list.enumerated().map { k, item in
                let at = "\(place), \(what) \(k + 1)"
                guard let o = item as? [String: Any] else { throw Problem("\(at) should be an object, { \"type\": … }.") }
                var f = Fields(o, at)
                if try f.string("type") == "set" { throw f.fail("a set can't hold another set.") }
                let t = try template(&f, inSet: true)
                try f.done()
                return t
            }
        }

        private mutating func template(_ f: inout Fields, inSet: Bool) throws -> Template {
            guard let type = try f.string("type") else { throw f.fail("needs a \"type\": \(stepTypes.joined(separator: ", ")).") }
            guard let role = WorkoutStep.Role(rawValue: type) else {
                throw f.fail("unknown type \"\(type)\". Use \(stepTypes.joined(separator: ", ")).")
            }
            if role == .ramp && !allowRamp { throw f.fail("\"ramp\" steps belong to the ramp test (\"test\": \"ramp\").") }
            guard let seconds = try f.time("duration"), seconds > 0 else {
                throw f.fail("needs a \"duration\": seconds (90) or minutes and seconds (\"1:30\").")
            }
            let power = try f.number("power"), from = try f.number("from"), to = try f.number("to")
            let lo: Double, hi: Double
            switch (power, from, to) {
            case let (p?, nil, nil): (lo, hi) = (p, p)
            case let (nil, a?, b?): (lo, hi) = (a, b)
            default: throw f.fail("give either \"power\" (one target) or \"from\" and \"to\" (a ramp), as a percentage of FTP.")
            }
            for p in [lo, hi] where !powerRange.contains(p) {
                throw f.fail("a target of \(WorkoutFile.number(p))% is out of range: use \(Int(powerRange.lowerBound)) to \(Int(powerRange.upperBound)) (percent of FTP, so 95 not 0.95).")
            }
            var cue: WorkoutStep.Cue = role == .work ? .effort : .steady
            if let c = try f.string("cue") {
                guard let known = WorkoutStep.Cue(rawValue: c) else { throw f.fail("unknown cue \"\(c)\". Use \(cues.joined(separator: ", ")).") }
                cue = known
            }
            let cadence = try f.int("cadence")
            if let cadence, !cadenceRange.contains(cadence) {
                throw f.fail("a cadence of \(cadence) rpm is out of range (\(cadenceRange.lowerBound) to \(cadenceRange.upperBound)).")
            }
            let heartZone = try f.int("heartZone")
            if let heartZone, !heartZones.contains(heartZone) {
                throw f.fail("\"heartZone\" should be a heart-rate zone from \(heartZones.lowerBound) to \(heartZones.upperBound).")
            }
            if role == .ramp { ramps += 1 }
            let label = try f.string("label") ?? WorkoutFile.defaultLabel(role, cue, ramp: ramps)
            let free = try f.bool("free")
            var step = WorkoutStep(role: role, seconds: seconds, from: lo / 100, to: hi / 100, cue: cue, cadence: cadence, label: label, free: free)
            step.heartZone = heartZone
            var t = Template(step: step)
            t.calls = try calls(&f, "calls", role)
            t.first = try calls(&f, "firstCalls", role)
            t.last = try calls(&f, "lastCalls", role)
            if !inSet, t.first != nil || t.last != nil { throw f.fail("\"firstCalls\" and \"lastCalls\" belong to steps in a set.") }
            return t
        }

        private func calls(_ f: inout Fields, _ key: String, _ role: WorkoutStep.Role) throws -> [ScriptLine]? {
            guard let list = try f.array(key) else { return nil }
            return try list.enumerated().map { k, item in
                let at = "\(f.place), \(key == "calls" ? "call" : key) \(k + 1)"
                guard let o = item as? [String: Any] else { throw Problem("\(at) should be an object, { \"at\": 0, \"text\": … }.") }
                var c = Fields(o, at)
                let anchors: [(String, (Double) -> ScriptLine.Anchor)] = [("at", { .start($0) }), ("toGo", { .end($0) }), ("before", { .ahead($0) })]
                var found: [ScriptLine.Anchor] = []
                for (name, make) in anchors {
                    if let t = try c.time(name) {
                        guard t >= 0 else { throw c.fail("\"\(name)\" can't be negative.") }
                        found.append(make(t))
                    }
                }
                guard found.count == 1, let anchor = found.first else {
                    throw c.fail("give exactly one of \"at\" (seconds after the step starts), \"toGo\" (before it ends) or \"before\" (before it starts).")
                }
                var style = WorkoutFile.defaultStyle(role, anchor)
                if let s = try c.string("style") {
                    guard let known = WorkoutCoach.Call.Style(rawValue: s) else {
                        throw c.fail("unknown style \"\(s)\". Use \(WorkoutCoach.Call.Style.allCases.map(\.rawValue).joined(separator: ", ")).")
                    }
                    style = known
                }
                let words = try callWords(&c, style: style)
                try c.done()
                return ScriptLine(anchor: anchor, call: words)
            }
        }

        /// One rep of a step: its calls for this rep (`firstCalls` on the first, `lastCalls` on the last), with {rep}
        /// and {reps} filled in. `reps`, for a step between reps, is the set's count (the rep just done is `rep`).
        private func instance(_ t: Template, rep: Int, of count: Int, set: Int?, reps: Int? = nil) -> WorkoutStep {
            var s = t.step
            s.set = s.role == .work ? set : nil
            var chosen = t.calls
            if rep == 1, let first = t.first { chosen = first }
            if rep == count, let last = t.last { chosen = last }
            let total = reps ?? count
            s.calls = chosen?.map { line in
                var line = line
                func fill(_ text: String) -> String {
                    text.replacingOccurrences(of: "{rep}", with: "\(rep)").replacingOccurrences(of: "{reps}", with: "\(total)")
                }
                line.call.text = fill(line.call.text)
                line.call.detail = line.call.detail.map(fill)
                line.call.spoken = line.call.spoken.map(fill)
                return line
            }
            return s
        }
    }

    /// A call's words: "text" (required), "detail" and "say".
    private static func callWords(_ c: inout Fields, style: WorkoutCoach.Call.Style) throws -> WorkoutCoach.Call {
        guard let text = try c.string("text")?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { throw c.fail("needs \"text\": the big words on screen.") }
        guard text.count <= titleLimit else { throw c.fail("\"text\" is \(text.count) characters; keep it to about 22 (\(titleLimit) at most).") }
        let detail = try c.string("detail")
        if let detail, detail.count > detailLimit { throw c.fail("\"detail\" is \(detail.count) characters; keep it to about 48 (\(detailLimit) at most).") }
        let say = try c.string("say")
        if let say, say.count > spokenLimit { throw c.fail("\"say\" is \(say.count) characters; keep it to a sentence or two.") }
        return WorkoutCoach.Call(text: text, detail: detail, style: style, spoken: say)
    }

    /// The label a step has when the file doesn't give one.
    public static func defaultLabel(_ role: WorkoutStep.Role, _ cue: WorkoutStep.Cue, ramp: Int) -> String {
        switch role {
        case .warmup: cue == .spin ? "Opener" : "Warm up"
        case .work: "Effort"
        case .rest: "Easy"
        case .steady: "Steady"
        case .cooldown: "Cool down"
        case .ramp: "Step \(ramp)"
        }
    }

    /// A call's style when the file doesn't give one: GO as an effort starts, a push through it, info in the warm-up,
    /// steady riding and getting ready, and relax in recoveries and the cool-down.
    public static func defaultStyle(_ role: WorkoutStep.Role, _ anchor: ScriptLine.Anchor) -> WorkoutCoach.Call.Style {
        if case .ahead = anchor { return .info }
        switch role {
        case .work: if case .start(let t) = anchor, t == 0 { return .go } else { return .push }
        case .ramp: return .push
        case .rest, .cooldown: return .relax
        case .warmup, .steady: return .info
        }
    }

    /// "sweet-spot" for `.sweetSpot`; the rest by their own names.
    public static func focusName(_ f: Workout.Focus) -> String { f == .sweetSpot ? "sweet-spot" : f.rawValue }
    public static func focusNamed(_ s: String) -> Workout.Focus? {
        Workout.Focus.allCases.first { focusName($0) == s || $0.rawValue == s }
    }

    /// A file's fields, read one by one, so anything left over is a field Bikar doesn't know (a typo, usually).
    private struct Fields {
        let values: [String: Any]
        let place: String
        private var read: Set<String> = []

        init(_ values: [String: Any], _ place: String) {
            self.values = values
            self.place = place
        }

        func fail(_ what: String) -> Problem { Problem(place.isEmpty ? what : "\(place): \(what)") }

        private mutating func take(_ key: String) -> Any? {
            read.insert(key)
            guard let v = values[key], !(v is NSNull) else { return nil }
            return v
        }

        mutating func string(_ key: String) throws -> String? {
            guard let v = take(key) else { return nil }
            guard let s = v as? String else { throw fail("\"\(key)\" should be text in quotes.") }
            return s
        }

        /// The most any number in a file may be: far beyond every real one, and well inside what `Int` holds (a
        /// file is read at every launch, so a value that stopped the app would stop it every time).
        static let absurd = 1e9

        mutating func number(_ key: String) throws -> Double? {
            guard let v = take(key) else { return nil }
            guard let n = v as? NSNumber, !Self.isBool(n) else { throw fail("\"\(key)\" should be a number.") }
            guard n.doubleValue.isFinite, abs(n.doubleValue) <= Self.absurd else { throw fail("\"\(key)\" is out of range.") }
            return n.doubleValue
        }

        mutating func int(_ key: String) throws -> Int? {
            guard let d = try number(key) else { return nil }
            guard d == d.rounded() else { throw fail("\"\(key)\" should be a whole number.") }
            return Int(d)
        }

        mutating func bool(_ key: String) throws -> Bool? {
            guard let v = take(key) else { return nil }
            guard let n = v as? NSNumber, Self.isBool(n) else { throw fail("\"\(key)\" should be true or false.") }
            return n.boolValue
        }

        mutating func array(_ key: String) throws -> [Any]? {
            guard let v = take(key) else { return nil }
            guard let a = v as? [Any] else { throw fail("\"\(key)\" should be a list, [ … ].") }
            return a
        }

        mutating func object(_ key: String) throws -> [String: Any]? {
            guard let v = take(key) else { return nil }
            guard let o = v as? [String: Any] else { throw fail("\"\(key)\" should be an object, { … }.") }
            return o
        }

        /// Seconds, as a number (90) or text ("1:30", "1:02:30").
        mutating func time(_ key: String) throws -> Double? {
            guard let v = take(key) else { return nil }
            if let n = v as? NSNumber, !Self.isBool(n) {
                guard n.doubleValue.isFinite, abs(n.doubleValue) <= Self.absurd else { throw fail("\"\(key)\" is out of range.") }
                return n.doubleValue
            }
            if let s = v as? String {
                let parts = s.split(separator: ":", omittingEmptySubsequences: false).map { Int($0.trimmingCharacters(in: .whitespaces)) }
                if (2...3).contains(parts.count), parts.allSatisfy({ $0 != nil && $0! >= 0 }), parts.dropFirst().allSatisfy({ $0! < 60 }) {
                    // Added up as a Double: "99999999999999999:00" is absurd, not a reason to stop.
                    let t = parts.reduce(0.0) { $0 * 60 + Double($1!) }
                    guard t <= Self.absurd else { throw fail("\"\(key)\" is out of range.") }
                    return t
                }
            }
            throw fail("\"\(key)\" should be seconds (90) or minutes and seconds (\"1:30\").")
        }

        /// Everything read: any other field is one Bikar doesn't know.
        func done() throws {
            let unknown = values.keys.filter { !read.contains($0) }.sorted()
            guard unknown.isEmpty else {
                throw fail(unknown.count == 1 ? "unknown field \"\(unknown[0])\"." : "unknown fields \(unknown.map { "\"\($0)\"" }.joined(separator: ", ")).")
            }
        }

        #if canImport(Darwin)
        private static func isBool(_ n: NSNumber) -> Bool { CFGetTypeID(n) == CFBooleanGetTypeID() }
        #else
        /// Foundation off Apple's platforms has no CFBoolean to compare with: JSON's true and false come as numbers of
        /// the type a Bool is stored as (a char), and its numbers never do (they're Int, UInt or Double).
        private static func isBool(_ n: NSNumber) -> Bool { ["c", "B"].contains(String(cString: n.objCType)) }
        #endif
    }

    // MARK: - Writing

    /// A workout as a file, laid out to be read and edited by hand: one step to a block, one call to a line. Sets are
    /// written out rep by rep (each rep keeps its own words). `decode(encode(w))` gives `w` back.
    public static func encode(_ w: Workout, order: Int? = nil) -> Data {
        var lines = ["{"]
        var head: [String] = [pair("format", string(format)), pair("version", "\(version)"), pair("id", string(w.id)), pair("name", string(w.name))]
        if w.isTest {
            head.append(pair("test", string("ramp")))
        } else {
            head.append(pair("focus", string(focusName(w.focus))))
        }
        if !w.summary.isEmpty { head.append(pair("summary", string(w.summary))) }
        if let note = w.note { head.append(pair("note", string(note))) }
        if let order { head.append(pair("order", "\(order)")) }
        lines += head.map { "  " + $0 + "," }
        lines.append("  \"steps\": [")
        var ramps = 0
        let items = blocks(w.steps).map { block -> [String] in
            if block.count == 1, w.steps[block[0]].role != .work || !isSetMember(block[0], in: w.steps) {
                return stepLines(w.steps[block[0]], indent: "    ", ramps: &ramps)
            }
            var out = ["    {", "      \"type\": \"set\",", "      \"steps\": ["]
            let inner = block.map { stepLines(w.steps[$0], indent: "        ", ramps: &ramps) }
            for (k, s) in inner.enumerated() { out += k < inner.count - 1 ? appendComma(s) : s }
            out += ["      ]", "    }"]
            return out
        }
        for (k, item) in items.enumerated() { lines += k < items.count - 1 ? appendComma(item) : item }
        lines.append(w.finish == nil ? "  ]" : "  ],")
        if let fin = w.finish {
            lines.append("  \"finish\": { " + words(fin).joined(separator: ", ") + " }")
        }
        lines.append("}")
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    /// The steps grouped as they're written: a set with two or more efforts is one block (from its first effort to
    /// its last, recoveries and all), and everything else stands alone.
    private static func blocks(_ steps: [WorkoutStep]) -> [[Int]] {
        var out: [[Int]] = []
        var i = 0
        while i < steps.count {
            if steps[i].role == .work, let set = steps[i].set, isSetMember(i, in: steps),
               let last = steps.lastIndex(where: { $0.role == .work && $0.set == set }) {
                out.append(Array(i...last))
                i = last + 1
            } else {
                out.append([i])
                i += 1
            }
        }
        return out
    }

    /// Whether the effort at `i` shares its set with another.
    private static func isSetMember(_ i: Int, in steps: [WorkoutStep]) -> Bool {
        guard let set = steps[i].set else { return false }
        return steps.filter { $0.role == .work && $0.set == set }.count > 1
    }

    private static func stepLines(_ s: WorkoutStep, indent: String, ramps: inout Int) -> [String] {
        if s.role == .ramp { ramps += 1 }
        var head = [pair("type", string(s.role.rawValue)), pair("duration", time(s.seconds, always: true))]
        if s.from == s.to {
            head.append(pair("power", number(s.from * 100)))
        } else {
            head += [pair("from", number(s.from * 100)), pair("to", number(s.to * 100))]
        }
        let defaultCue: WorkoutStep.Cue = s.role == .work ? .effort : .steady
        if s.cue != defaultCue { head.append(pair("cue", string(s.cue.rawValue))) }
        if let c = s.cadence { head.append(pair("cadence", "\(c)")) }
        if let z = s.heartZone { head.append(pair("heartZone", "\(z)")) }
        if s.label != defaultLabel(s.role, s.cue, ramp: ramps) { head.append(pair("label", string(s.label))) }
        if let free = s.free { head.append(pair("free", free ? "true" : "false")) }
        guard let calls = s.calls, !calls.isEmpty else {
            if s.calls != nil { head.append(pair("calls", "[]")) }
            return [indent + "{ " + head.joined(separator: ", ") + " }"]
        }
        var out = [indent + "{", indent + "  " + head.joined(separator: ", ") + ",", indent + "  \"calls\": ["]
        for (k, line) in calls.enumerated() {
            var parts: [String]
            switch line.anchor {
            case .start(let t): parts = [pair("at", time(t))]
            case .end(let t): parts = [pair("toGo", time(t))]
            case .ahead(let t): parts = [pair("before", time(t))]
            }
            if line.call.style != defaultStyle(s.role, line.anchor) { parts.append(pair("style", string(line.call.style.rawValue))) }
            parts += words(line.call)
            out.append(indent + "    { " + parts.joined(separator: ", ") + " }" + (k < calls.count - 1 ? "," : ""))
        }
        out += [indent + "  ]", indent + "}"]
        return out
    }

    private static func words(_ c: WorkoutCoach.Call) -> [String] {
        var out = [pair("text", string(c.text))]
        if let d = c.detail { out.append(pair("detail", string(d))) }
        if let s = c.spoken { out.append(pair("say", string(s))) }
        return out
    }

    private static func appendComma(_ lines: [String]) -> [String] {
        var out = lines
        out[out.count - 1] += ","
        return out
    }

    private static func pair(_ key: String, _ value: String) -> String { "\"\(key)\": \(value)" }

    /// JSON text, quotes and all.
    private static func string(_ s: String) -> String {
        var out = "\""
        for ch in s.unicodeScalars {
            switch ch {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\t": out += "\\t"
            case "\r": out += "\\r"
            default:
                if ch.value < 0x20 { out += String(format: "\\u%04x", ch.value) } else { out.unicodeScalars.append(ch) }
            }
        }
        return out + "\""
    }

    /// A number as short as it can be: 95, 112.5.
    public static func number(_ x: Double) -> String {
        let r = (x * 100).rounded() / 100
        return r == r.rounded() && abs(r) < 1e15 ? String(Int(r)) : String(r)
    }

    /// Seconds as "m:ss" ("h:mm:ss" past an hour). Under a minute they stay a plain number unless `always`.
    private static func time(_ t: Double, always: Bool = false) -> String {
        guard t == t.rounded() else { return number(t) }
        let s = Int(t)
        if s < 60 && !always { return "\(s)" }
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? "\"\(h):\(String(format: "%02d", m)):\(String(format: "%02d", sec))\"" : "\"\(m):\(String(format: "%02d", sec))\""
    }
}
