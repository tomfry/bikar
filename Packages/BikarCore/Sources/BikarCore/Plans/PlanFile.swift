import Foundation

/// A plan file: one multi-week plan as JSON. The app's own ship in `Resources/Plans`, one file each; a rider's go in
/// `Documents/Plans`. The format is written up in docs/agents/writing-plans.md, with plan.schema.json beside it.
///
///     { "format": "bikar-plan", "version": 1, "id": "my-build", "name": "My Build", "goal": "ftp",
///       "weeks": [ { "phase": "Build", "load": 0.9,
///                    "sessions": [ { "kind": "test" }, { "kind": "threshold" }, { "kind": "endurance", "long": true, "share": 2 } ] },
///                  … ] }
///
/// A plan names sessions by kind, not by day or length: the rider's days and hours lay it out (`PlanSchedule`).
public enum PlanFile {
    public static let format = "bikar-plan"
    public static let version = 1

    /// What's wrong with a file, in words its writer can act on: "week 3, session 2: unknown kind "vo3"…".
    public struct Problem: Error, LocalizedError, Equatable, Sendable {
        public let message: String
        public init(_ message: String) { self.message = message }
        public var errorDescription: String? { message }
    }

    /// Every field a file can have, by where it goes. A test keeps this, the reader and docs/agents/plan.schema.json in
    /// step.
    public static let fields: [String: Set<String>] = [
        "plan": ["format", "version", "id", "name", "summary", "note", "goal", "order", "hours", "days", "repeat", "weeks"],
        "week": ["phase", "load", "note", "sessions"],
        "session": ["kind", "share", "long", "minutes", "workout", "race", "day", "note"],
    ]

    public static let mostWeeks = 24
    public static let loadRange = 0.3...1.5
    public static let shareRange = 0.1...5.0
    public static let hoursRange = 1.0...30.0
    public static let minutesRange = 15...360
    /// Tests at least this many weeks apart, and at most `testGapMost`; the first in week 1 or 2.
    public static let testGapLeast = 4
    public static let testGapMost = 6

    // MARK: - Reading

    public static func decode(_ data: Data, origin: TrainingPlan.Origin = .imported) throws -> TrainingPlan {
        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: data)
        } catch {
            let at = ((error as NSError).userInfo["NSJSONSerializationErrorIndex"] as? Int).map { index in
                " (line \(data.prefix(index).filter { $0 == 0x0A }.count + 1))"
            } ?? ""
            throw Problem("Not valid JSON\(at): check for a missing comma, quote or bracket.")
        }
        guard let top = root as? [String: Any] else { throw Problem("Should be one JSON object, { … }, holding a plan.") }
        var f = Fields(top, "")
        guard try f.string("format") == format else { throw Problem("Not a Bikar plan: it needs \"format\": \"\(format)\".") }
        guard let v = try f.int("version") else { throw Problem("Needs \"version\": \(version).") }
        guard v <= version else { throw Problem("Written for a newer Bikar (version \(v)); this one reads version \(version).") }
        guard v >= 1 else { throw Problem("Has \"version\": \(v); the first version is 1.") }
        guard let id = try f.string("id") else { throw Problem("Needs an \"id\", like \"my-build\".") }
        guard id.count <= 60, id.range(of: #"^[a-z0-9]+(-[a-z0-9]+)*$"#, options: .regularExpression) != nil else {
            throw Problem("The id \"\(id)\" won't do: use lowercase letters, digits and single hyphens, like \"my-build\".")
        }
        guard let name = try f.string("name")?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            throw Problem("Needs a \"name\", like \"My Build\".")
        }
        guard name.count <= 40 else { throw Problem("The name is over 40 characters.") }
        let summary = try f.string("summary") ?? ""
        guard summary.count <= 120 else { throw Problem("The summary is over 120 characters: keep it to one line.") }
        let note = try f.string("note")
        if let note, note.count > 600 { throw Problem("The note is over 600 characters.") }
        guard let goalName = try f.string("goal") else {
            throw Problem("Needs a \"goal\": one of \(TrainingPlan.Goal.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        guard let goal = TrainingPlan.Goal(rawValue: goalName) else {
            throw f.fail("unknown goal \"\(goalName)\". Use one of: \(TrainingPlan.Goal.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        let order = try f.int("order")
        let hours = try f.pair("hours").map { lo, hi -> ClosedRange<Double> in lo...hi } ?? 3...12
        guard hoursRange.contains(hours.lowerBound), hoursRange.contains(hours.upperBound) else {
            throw Problem("\"hours\" should be two numbers of hours a week, each from 1 to 30, like [4, 10].")
        }
        let dayPair = try f.pair("days") ?? (3, 6)
        guard dayPair.0 == dayPair.0.rounded(), dayPair.1 == dayPair.1.rounded(), (1...7).contains(Int(dayPair.0)), (1...7).contains(Int(dayPair.1)) else {
            throw Problem("\"days\" should be two whole numbers of days a week, each from 1 to 7, like [3, 6].")
        }
        let repeats = try f.bool("repeat") ?? false
        guard let list = try f.array("weeks"), !list.isEmpty else { throw Problem("Needs \"weeks\": a list of at least one week.") }
        guard list.count <= mostWeeks else { throw Problem("Has \(list.count) weeks; a plan is at most \(mostWeeks).") }
        var weeks: [PlanWeek] = []
        for (i, item) in list.enumerated() {
            guard let o = item as? [String: Any] else { throw Problem("week \(i + 1): should be an object, { … }.") }
            weeks.append(try week(o, "week \(i + 1)"))
        }
        try f.finish()
        let plan = TrainingPlan(id: id, name: name, summary: summary, note: note, goal: goal, order: order,
                                hours: hours, days: Int(dayPair.0)...Int(dayPair.1), repeats: repeats, weeks: weeks, origin: origin)
        try check(plan)
        return plan
    }

    private static func week(_ o: [String: Any], _ place: String) throws -> PlanWeek {
        var f = Fields(o, place)
        guard let phase = try f.string("phase")?.trimmingCharacters(in: .whitespacesAndNewlines), !phase.isEmpty else {
            throw f.fail("needs a \"phase\", like \"Build\" or \"Recovery\".")
        }
        guard phase.count <= 24 else { throw f.fail("the phase is over 24 characters.") }
        guard let load = try f.number("load") else { throw f.fail("needs a \"load\": the share of the rider's hours, like 0.9.") }
        guard loadRange.contains(load) else { throw f.fail("\"load\" should be from 0.3 to 1.5 (1 is all the rider's hours).") }
        let note = try f.string("note")
        if let note, note.count > 300 { throw f.fail("the note is over 300 characters.") }
        guard let list = try f.array("sessions"), !list.isEmpty else { throw f.fail("needs \"sessions\": a list of one to seven.") }
        guard list.count <= 7 else { throw f.fail("has \(list.count) sessions; a week has at most 7.") }
        var sessions: [PlanSessionSpec] = []
        for (i, item) in list.enumerated() {
            guard let s = item as? [String: Any] else { throw f.fail("session \(i + 1) should be an object, { … }.") }
            sessions.append(try session(s, "\(place), session \(i + 1)"))
        }
        guard sessions.filter(\.long).count <= 1 else { throw f.fail("has more than one long ride.") }
        guard sessions.filter({ $0.kind == .test }).count <= 1 else { throw f.fail("has more than one test.") }
        try f.finish()
        return PlanWeek(phase: phase, load: load, note: note, sessions: sessions)
    }

    private static func session(_ o: [String: Any], _ place: String) throws -> PlanSessionSpec {
        var f = Fields(o, place)
        let kinds = PlanKind.allCases.map(\.rawValue).joined(separator: ", ")
        guard let raw = try f.string("kind") else { throw f.fail("needs a \"kind\": one of \(kinds).") }
        guard let kind = PlanKind(rawValue: raw) else { throw f.fail("unknown kind \"\(raw)\". Use one of: \(kinds).") }
        let share = try f.number("share") ?? 1
        guard shareRange.contains(share) else { throw f.fail("\"share\" should be from 0.1 to 5 (1 is an even share).") }
        let long = try f.bool("long") ?? false
        if long && kind != .endurance { throw f.fail("only an endurance session can be the long ride.") }
        var minutes: ClosedRange<Int>? = nil
        if let (lo, hi) = try f.pair("minutes") {
            guard lo == lo.rounded(), hi == hi.rounded(), minutesRange.contains(Int(lo)), minutesRange.contains(Int(hi)) else {
                throw f.fail("\"minutes\" should be two whole numbers of minutes, each from 15 to 360, like [45, 90].")
            }
            minutes = Int(lo)...Int(hi)
        }
        let workout = try f.string("workout")
        if let workout, workout.range(of: #"^[a-z0-9]+(-[a-z0-9]+)*$"#, options: .regularExpression) == nil {
            throw f.fail("\"workout\" should be a workout's id, like \"ss-60\".")
        }
        let race = try f.bool("race") ?? false
        if race && kind == .test { throw f.fail("a test can't be a race.") }
        var day: PlanSessionSpec.Day? = nil
        if let d = try f.string("day") {
            guard let v = PlanSessionSpec.Day(rawValue: d) else { throw f.fail("\"day\" should be \"first\" or \"last\".") }
            day = v
        }
        let note = try f.string("note")
        if let note, note.count > 200 { throw f.fail("the note is over 200 characters.") }
        try f.finish()
        return PlanSessionSpec(kind: kind, share: share, long: long, minutes: minutes, workout: workout, race: race, day: day, note: note)
    }

    // MARK: - The rules a whole plan keeps

    /// What a plan must do as a whole: an easier week in every four (three on, one easier), and an FTP test every four
    /// to six weeks.
    public static func check(_ plan: TrainingPlan) throws {
        let n = plan.weeks.count
        // Three weeks on, one easier: every four weeks in a row (going round, for a plan that repeats) have one whose load
        // is at most 85% of the hardest of them.
        if n >= 4 {
            let last = plan.repeats ? n - 1 : n - 4
            for start in 0...last {
                let window = (0..<4).map { plan.weeks[(start + $0) % n].load }
                let top = window.max() ?? 0
                if !window.contains(where: { $0 <= top * 0.85 + 1e-9 }) {
                    throw Problem("Weeks \(start + 1) to \(start + 4) are all hard: make one week in every four easier (a load at most 85% of the hardest).")
                }
            }
        }
        // Tests: the first in week 1 or 2, then every four to six weeks, and none more than six weeks before the end (or,
        // going round, before the first test again).
        let tests = plan.testWeeks
        guard let first = tests.first, let lastTest = tests.last else {
            if plan.repeats || n > testGapMost {
                throw Problem("A plan this long needs an FTP test (\"kind\": \"test\") in week 1 or 2 and then every 4 to 6 weeks.")
            }
            return
        }
        guard first <= 1 else { throw Problem("The first FTP test should be in week 1 or 2, not week \(first + 1).") }
        for (a, b) in zip(tests, tests.dropFirst()) where !(testGapLeast...testGapMost).contains(b - a) {
            throw Problem("The tests in weeks \(a + 1) and \(b + 1) should be 4 to 6 weeks apart.")
        }
        let tail = plan.repeats ? n - lastTest + first : n - lastTest
        if plan.repeats, !(testGapLeast...testGapMost).contains(tail) {
            throw Problem("Going round again, the test in week \(lastTest + 1) and the next in week \(first + 1) should be 4 to 6 weeks apart.")
        }
        if !plan.repeats, tail > testGapMost {
            throw Problem("The last test, in week \(lastTest + 1), is more than 6 weeks before the end: add another.")
        }
    }

    // MARK: - Fields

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

        mutating func number(_ key: String) throws -> Double? {
            guard let v = take(key) else { return nil }
            guard let n = v as? NSNumber, !Self.isBool(n) else { throw fail("\"\(key)\" should be a number.") }
            guard n.doubleValue.isFinite, abs(n.doubleValue) <= 1e9 else { throw fail("\"\(key)\" is out of range.") }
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

        /// Two numbers, the lower first: [4, 10].
        mutating func pair(_ key: String) throws -> (Double, Double)? {
            guard let v = take(key) else { return nil }
            guard let a = v as? [Any], a.count == 2, let lo = a[0] as? NSNumber, let hi = a[1] as? NSNumber, !Self.isBool(lo), !Self.isBool(hi),
                  lo.doubleValue.isFinite, hi.doubleValue.isFinite, abs(lo.doubleValue) <= 1e9, abs(hi.doubleValue) <= 1e9 else {
                throw fail("\"\(key)\" should be two numbers, the lower first, like [3, 6].")
            }
            guard lo.doubleValue <= hi.doubleValue else { throw fail("\"\(key)\" should give the lower number first.") }
            return (lo.doubleValue, hi.doubleValue)
        }

        /// Throws for a field nobody read: one this format doesn't have.
        func finish() throws {
            let unknown = Set(values.keys).subtracting(read).sorted()
            guard let first = unknown.first else { return }
            throw fail("unknown field \"\(first)\". Check its spelling against docs/agents/writing-plans.md.")
        }

        #if canImport(Darwin)
        private static func isBool(_ n: NSNumber) -> Bool { CFGetTypeID(n) == CFBooleanGetTypeID() }
        #else
        /// Foundation off Apple's platforms has no CFBoolean to compare with: JSON's true and false come as numbers of
        /// the type a Bool is stored as (a char), and its numbers never do (they're Int, UInt or Double).
        private static func isBool(_ n: NSNumber) -> Bool { ["c", "B"].contains(String(cString: n.objCType)) }
        #endif
    }
}

/// Where the plans come from: every `.json` plan file in a folder. The app's own are bundled in `Plans/`; a rider's own
/// go in `Documents/Plans`.
public enum PlanCatalog {
    public struct Folder: Sendable {
        public var plans: [TrainingPlan] = []
        /// "my-build.json: week 3: needs a "load"…"
        public var problems: [String] = []
    }

    /// Reads every `.json` file in `folder`, in file-name order. A file that isn't a plan is skipped, and says why.
    public static func read(_ folder: URL, origin: TrainingPlan.Origin) -> Folder {
        var out = Folder()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var seen: Set<String> = []
        for url in files.filter({ $0.pathExtension.lowercased() == "json" }).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            do {
                let plan = try PlanFile.decode(try Data(contentsOf: url), origin: origin)
                guard seen.insert(plan.id).inserted else {
                    out.problems.append("\(url.lastPathComponent): the id \"\(plan.id)\" is already taken by another plan.")
                    continue
                }
                out.plans.append(plan)
            } catch let p as PlanFile.Problem {
                out.problems.append("\(url.lastPathComponent): \(p.message)")
            } catch {
                out.problems.append("\(url.lastPathComponent): Couldn't be read.")
            }
        }
        return out
    }

    /// The app's own plans, in their `order`.
    public static let bundled: Folder = {
        guard let folder = Bundle.module.url(forResource: "Plans", withExtension: nil) else {
            return Folder(plans: [], problems: ["There's no Plans folder in the app."])
        }
        var found = read(folder, origin: .library)
        found.plans.sort { ($0.order ?? .max, $0.id) < ($1.order ?? .max, $1.id) }
        return found
    }()

    public static var library: [TrainingPlan] { bundled.plans }

    public static func find(_ id: String, among extra: [TrainingPlan] = []) -> TrainingPlan? {
        library.first { $0.id == id } ?? extra.first { $0.id == id }
    }
}
