import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Reads workout files from other apps: `.zwo` (an XML list of blocks, targets as fractions of FTP), and `.erg` and
/// `.mrc` (a table of minutes against watts or percent of FTP).
public enum WorkoutImport {
    public enum Failure: Error, Equatable, LocalizedError {
        case unreadable, empty, unknownFormat(String), tooLong

        public var errorDescription: String? {
            switch self {
            case .unreadable: tr("That file couldn't be read as a workout.", comment: "Importing a workout file: the error.")
            case .empty: tr("That file has no workout steps in it.", comment: "Importing a workout file: the error.")
            case .unknownFormat(let ext): tr("Bikar reads its own .json workout files and .zwo, .erg and .mrc ones, not .\(ext).",
                                             comment: "Importing a workout file: the error. %@ is the file's extension (fit). Keep the extensions as they are.")
            case .tooLong: tr("That workout is over six hours long.", comment: "Importing a workout file: the error.")
            }
        }
    }

    /// A workout from a file's bytes. `ftp` turns an `.erg` file's watts into fractions of threshold when the file
    /// doesn't say what threshold it was written for.
    public static func read(_ data: Data, filename: String, ftp: Double) throws -> Workout {
        let ext = (filename as NSString).pathExtension.lowercased()
        let base = (filename as NSString).deletingPathExtension
        let parsed: (name: String?, note: String?, steps: [WorkoutStep])
        switch ext {
        case "zwo", "xml": parsed = try zwo(data)
        case "erg", "mrc", "txt": parsed = try table(data, ftp: ftp)
        default: throw Failure.unknownFormat(ext)
        }
        let steps = tidy(parsed.steps)
        guard !steps.isEmpty else { throw Failure.empty }
        guard steps.reduce(0, { $0 + $1.seconds }) <= 6 * 3600 else { throw Failure.tooLong }
        let name = (parsed.name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? base
        let w = Workout(id: "import-" + stableID(name, steps), name: String(name.prefix(60)), focus: .mixed, summary: "",
                        steps: Workout.numbered(steps), origin: .imported,
                        note: parsed.note.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400)) })
        return w.described()
    }

    /// A number from a file: finite and within reason (a million: no duration, power, cadence or count in a real
    /// workout comes near), or nil.
    static func number(_ text: String) -> Double? {
        guard let d = Double(text.trimmingCharacters(in: .whitespaces)), d.isFinite, abs(d) <= 1e6 else { return nil }
        return d
    }

    /// The same file gives the same id, so importing it twice replaces rather than duplicates.
    private static func stableID(_ name: String, _ steps: [WorkoutStep]) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        func mix(_ s: String) { for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 } }
        mix(name)
        for s in steps { mix("\(s.role.rawValue)|\(Int(s.seconds))|\(Int(s.from * 1000))|\(Int(s.to * 1000))") }
        return String(h, radix: 16)
    }

    /// Clamps targets to what a trainer can be asked for, drops empty steps, and makes sure the session starts with a
    /// warm-up and ends with a cool-down in name (the first and last easy steps), so the coach treats them as such.
    /// TrainingPeaks' planned workouts are tidied the same way (`TrainingPeaks.planned`).
    static func tidy(_ steps: [WorkoutStep]) -> [WorkoutStep] {
        var out = steps.filter { $0.seconds >= 1 }.map { s -> WorkoutStep in
            var s = s
            s.from = s.from.clamped(0.3, 2.5)
            s.to = s.to.clamped(0.3, 2.5)
            return s
        }
        guard !out.isEmpty else { return [] }
        if out[0].role == .steady || out[0].role == .rest, max(out[0].from, out[0].to) < 0.8 { out[0].role = .warmup; out[0].label = "Warm up" }
        let n = out.count - 1
        if n > 0, out[n].role == .steady || out[n].role == .rest, max(out[n].from, out[n].to) < 0.8 { out[n].role = .cooldown; out[n].label = "Cool down" }
        return out
    }

    // MARK: .zwo

    private static func zwo(_ data: Data) throws -> (name: String?, note: String?, steps: [WorkoutStep]) {
        let reader = ZWOReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse(), reader.sawWorkout else { throw Failure.unreadable }
        return (reader.name, reader.note, reader.steps)
    }

    private final class ZWOReader: NSObject, XMLParserDelegate {
        var name: String?
        var note: String?
        var steps: [WorkoutStep] = []
        var sawWorkout = false
        private var inWorkout = false
        private var text = ""
        private var set = 0

        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            text = ""
            let tag = element.lowercased()
            if tag == "workout" { inWorkout = true; sawWorkout = true; return }
            guard inWorkout else { return }
            // Attribute names vary in case between the apps that write these files.
            let attr = Dictionary(a.map { ($0.key.lowercased(), $0.value) }) { first, _ in first }
            // "nan", "inf" and "1e30" all read as numbers; none is a real one, and turning them into whole ones would
            // stop the app.
            func num(_ key: String) -> Double? { attr[key].flatMap { WorkoutImport.number($0) } }
            let seconds = num("duration") ?? 0
            let cadence = num("cadence").map { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
            switch tag {
            case "warmup":
                let lo = num("powerlow") ?? 0.45, hi = num("powerhigh") ?? 0.7
                steps.append(WorkoutStep(role: .warmup, seconds: seconds, from: lo, to: hi, cadence: cadence, label: "Warm up"))
            case "cooldown":
                // Written both ways round in the wild; a cool-down always goes down.
                let a = num("powerlow") ?? 0.6, b = num("powerhigh") ?? 0.4
                steps.append(WorkoutStep(role: .cooldown, seconds: seconds, from: max(a, b), to: min(a, b), cadence: cadence, label: "Cool down"))
            case "steadystate":
                let p = num("power") ?? num("powerlow") ?? 0.6
                steps.append(Self.block(seconds, p, p, cadence, set: nil))
            case "ramp":
                let lo = num("powerlow") ?? 0.5, hi = num("powerhigh") ?? lo
                steps.append(Self.block(seconds, lo, hi, cadence, set: nil))
            case "intervalst":
                set += 1
                let reps = max(Int(num("repeat") ?? 1), 1)
                let on = num("onduration") ?? 60, off = num("offduration") ?? 60
                let onP = num("onpower") ?? num("powerhigh") ?? 1.0, offP = num("offpower") ?? num("powerlow") ?? 0.5
                let restCadence = num("cadenceresting").map { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
                for _ in 0..<min(reps, 100) {
                    steps.append(WorkoutStep(role: .work, seconds: on, from: onP, to: onP, cue: .effort, cadence: cadence,
                                             label: Workout.zoneLabel(onP), set: set))
                    if off > 0 {
                        steps.append(WorkoutStep(role: .rest, seconds: off, from: offP, to: offP, cadence: restCadence, label: "Easy"))
                    }
                }
            case "freeride":
                steps.append(WorkoutStep(role: .steady, seconds: seconds, from: 0.65, to: 0.65, cadence: cadence, label: "Free ride", free: true))
            case "maxeffort":
                set += 1
                steps.append(WorkoutStep(role: .work, seconds: seconds, from: 1.7, to: 1.7, cue: .sprint, label: "Max effort", free: true, set: set))
            default:
                break
            }
        }

        /// A level block or ramp: an effort when it's hard enough to count as one.
        private static func block(_ seconds: Double, _ from: Double, _ to: Double, _ cadence: Int?, set: Int?) -> WorkoutStep {
            let top = max(from, to)
            if top >= 0.88 && seconds <= 3600 {
                return WorkoutStep(role: .work, seconds: seconds, from: from, to: to, cue: .effort, cadence: cadence, label: Workout.zoneLabel(top))
            }
            return WorkoutStep(role: top < 0.6 ? .rest : .steady, seconds: seconds, from: from, to: to, cadence: cadence,
                               label: top < 0.6 ? "Easy" : Workout.zoneLabel(top))
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
            switch element.lowercased() {
            case "workout": inWorkout = false
            case "name": if name == nil { name = text }
            case "description": if note == nil { note = text }
            default: break
            }
            text = ""
        }
    }

    // MARK: .erg and .mrc

    private static func table(_ data: Data, ftp: Double) throws -> (name: String?, note: String?, steps: [WorkoutStep]) {
        guard let string = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { throw Failure.unreadable }
        var name: String?
        let note: String? = nil
        var fileFTP: Double?
        var percent = false
        var inData = false
        var points: [(t: Double, v: Double)] = []
        for raw in string.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            let upper = line.uppercased()
            if upper.hasPrefix("[COURSE DATA]") { inData = true; continue }
            if upper.hasPrefix("[END COURSE DATA]") { inData = false; continue }
            if upper.hasPrefix("[") { continue }
            if inData {
                let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "," }).compactMap { number(String($0)) }
                if parts.count >= 2 { points.append((parts[0] * 60, parts[1])) }
            } else if let eq = line.firstIndex(of: "=") {
                let key = line[..<eq].trimmingCharacters(in: .whitespaces).uppercased()
                let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                switch key {
                case "DESCRIPTION": name = value
                case "FILE NAME": if name == nil { name = (value as NSString).deletingPathExtension }
                case "FTP": fileFTP = number(value)
                default: break
                }
            } else if upper.hasPrefix("MINUTES") {
                percent = upper.contains("PERCENT")
            }
        }
        guard points.count >= 2 else { throw Failure.empty }
        let scale = percent ? 0.01 : 1 / max(fileFTP ?? ftp, 50)
        var steps: [WorkoutStep] = []
        for (a, b) in zip(points, points.dropFirst()) where b.t - a.t >= 1 {
            let from = a.v * scale, to = b.v * scale
            let top = max(from, to)
            let role: WorkoutStep.Role = top >= 0.88 ? .work : (top < 0.6 ? .rest : .steady)
            steps.append(WorkoutStep(role: role, seconds: b.t - a.t, from: from, to: to, cue: role == .work ? .effort : .steady,
                                     label: role == .rest ? "Easy" : Workout.zoneLabel(top)))
        }
        // Efforts of the same length and level, one after another with rests between, are a set.
        var set = 0
        var lastWork: WorkoutStep?
        for i in steps.indices where steps[i].role == .work {
            if let l = lastWork, abs(l.seconds - steps[i].seconds) < 1, abs(l.from - steps[i].from) < 0.011 { } else { set += 1 }
            steps[i].set = set
            lastWork = steps[i]
        }
        return (name, note, steps)
    }
}
