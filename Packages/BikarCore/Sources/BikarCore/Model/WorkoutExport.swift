import Foundation

/// Writes a workout as a Zwift workout file (`.zwo`), the XML most training apps and coaches read, so a session built
/// or chosen in Bikar can be ridden anywhere. (`WorkoutImport` reads them back; Bikar's own `.json` files, with the
/// coach's words, are `WorkoutFile`.)
///
///     <workout_file>
///       <author>Bikar</author><name>My Hills</name><description>…</description><sportType>bike</sportType>
///       <tags><tag name="CLIMBING"/></tags>
///       <workout>
///         <Warmup Duration="480" PowerLow="0.45" PowerHigh="0.72"/>
///         <IntervalsT Repeat="4" OnDuration="180" OffDuration="120" OnPower="1.05" OffPower="0.5" Cadence="70"/>
///         <Cooldown Duration="300" PowerLow="0.6" PowerHigh="0.4"/>
///       </workout>
///     </workout_file>
///
/// Each step is an element: a warm-up or cool-down ramp, a steady state, a ramp, a free ride or a max effort (a free
/// sprint). Repeated pairs of an effort and the same recovery become one `IntervalsT`. A ramp goes from `PowerLow` to
/// `PowerHigh`, as Zwift rides them. The workout's own calls go in as text events, at their times. Zwift has no
/// heart-rate targets, so a step in a heart-rate zone is written at its power, with a text event naming the zone.
public enum WorkoutZWO {
    /// A file name for the workout: its id, which is lowercase letters, digits and hyphens.
    public static func fileName(_ w: Workout) -> String { "\(w.id).zwo" }

    public static func encode(_ w: Workout, author: String = "Bikar") -> Data {
        var out = ["<workout_file>"]
        out.append("    <author>\(escape(author))</author>")
        out.append("    <name>\(escape(w.name))</name>")
        let about = [w.summary, w.note ?? ""].filter { !$0.isEmpty }.joined(separator: ". ")
        out.append("    <description>\(escape(about))</description>")
        out.append("    <sportType>bike</sportType>")
        out.append("    <tags>")
        out.append("        <tag name=\"\(escape(WorkoutFile.focusName(w.focus).uppercased()))\"/>")
        out.append("    </tags>")
        out.append("    <workout>")
        let events = textEvents(w)
        for e in elements(w) {
            let inside = events.filter { $0.at >= e.start && $0.at < e.start + e.seconds }
            let head = "        <\(e.tag) " + e.attributes.map { "\($0.0)=\"\(escape($0.1))\"" }.joined(separator: " ")
            if inside.isEmpty {
                out.append(head + "/>")
            } else {
                out.append(head + ">")
                for t in inside {
                    out.append("            <textevent timeoffset=\"\(Int((t.at - e.start).rounded(.down)))\" message=\"\(escape(t.message))\"/>")
                }
                out.append("        </\(e.tag)>")
            }
        }
        out.append("    </workout>")
        out.append("</workout_file>")
        return Data((out.joined(separator: "\n") + "\n").utf8)
    }

    /// One element of the file: its tag, its attributes in order, and where it falls in the workout.
    struct Element {
        var tag: String
        var attributes: [(String, String)]
        var start: Double
        var seconds: Double
    }

    static func elements(_ w: Workout) -> [Element] {
        var out: [Element] = []
        var i = 0
        let steps = w.steps
        while i < steps.count {
            // Two or more identical pairs of an effort and its recovery: one IntervalsT.
            var pairs = 0
            while i + 2 * pairs + 1 < steps.count, pairable(steps[i], steps[i + 1]),
                  pairs == 0 || (same(steps[i + 2 * pairs], steps[i]) && same(steps[i + 2 * pairs + 1], steps[i + 1])) {
                pairs += 1
            }
            if pairs >= 2 {
                let on = steps[i], off = steps[i + 1]
                var a: [(String, String)] = [("Repeat", "\(pairs)"), ("OnDuration", seconds(on.seconds)), ("OffDuration", seconds(off.seconds)),
                                             ("OnPower", power(on.from)), ("OffPower", power(off.from))]
                if let c = on.cadence { a.append(("Cadence", "\(c)")) }
                if let c = off.cadence { a.append(("CadenceResting", "\(c)")) }
                out.append(Element(tag: "IntervalsT", attributes: a, start: w.starts[i], seconds: Double(pairs) * (on.seconds + off.seconds)))
                i += 2 * pairs
                continue
            }
            out.append(element(steps[i], start: w.starts[i]))
            i += 1
        }
        return out
    }

    /// An effort and the recovery after it, both level and held, as an IntervalsT repeats them.
    private static func pairable(_ on: WorkoutStep, _ off: WorkoutStep) -> Bool {
        on.role == .work && off.role == .rest && on.from == on.to && off.from == off.to && !on.isFree && !off.isFree
            && on.heartZone == nil && off.heartZone == nil
    }

    private static func same(_ a: WorkoutStep, _ b: WorkoutStep) -> Bool {
        a.role == b.role && abs(a.seconds - b.seconds) < 0.5 && abs(a.from - b.from) < 0.0005 && abs(a.to - b.to) < 0.0005
            && a.cadence == b.cadence && a.isFree == b.isFree && a.heartZone == b.heartZone
    }

    private static func element(_ s: WorkoutStep, start: Double) -> Element {
        let d = seconds(s.seconds)
        var a: [(String, String)]
        let tag: String
        if s.isFree {
            // A short free sprint is a max effort; any other free step is ridden as you like.
            tag = s.role == .work && (s.cue == .sprint || s.seconds <= 30) ? "MaxEffort" : "FreeRide"
            a = [("Duration", d)]
        } else if s.role == .warmup && s.from != s.to {
            tag = "Warmup"
            a = [("Duration", d), ("PowerLow", power(s.from)), ("PowerHigh", power(s.to))]
        } else if s.role == .cooldown && s.from != s.to {
            tag = "Cooldown"
            a = [("Duration", d), ("PowerLow", power(s.from)), ("PowerHigh", power(s.to))]
        } else if s.from != s.to {
            tag = "Ramp"
            a = [("Duration", d), ("PowerLow", power(s.from)), ("PowerHigh", power(s.to))]
        } else {
            tag = "SteadyState"
            a = [("Duration", d), ("Power", power(s.from))]
        }
        if let c = s.cadence { a.append(("Cadence", "\(c)")) }
        return Element(tag: tag, attributes: a, start: start, seconds: s.seconds)
    }

    /// The workout's own words, on the clock: each step's calls ("GO! · 110% for four minutes"), and a line naming the
    /// heart-rate zone where a step is ridden in one. Bikar's standard lines for steps without words aren't written.
    static func textEvents(_ w: Workout) -> [(at: Double, message: String)] {
        var out: [(at: Double, message: String)] = []
        for (i, s) in w.steps.enumerated() {
            if let z = s.heartZone { out.append((w.starts[i], "Heart rate zone \(z)")) }
            for line in s.calls ?? [] {
                guard let t = line.time(start: w.starts[i], seconds: s.seconds), t >= 0, t < w.duration else { continue }
                let words = [line.call.text, line.call.detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                out.append((t, words))
            }
        }
        return out.sorted { $0.at < $1.at }
    }

    /// Whole seconds.
    private static func seconds(_ t: Double) -> String { "\(max(Int(t.rounded()), 1))" }

    /// A fraction of FTP, to three places: 0.95, 1.125.
    private static func power(_ f: Double) -> String {
        let r = (f * 1000).rounded() / 1000
        return r == r.rounded() ? String(format: "%.1f", r) : String(format: "%g", r)
    }

    private static func escape(_ s: String) -> String {
        var out = ""
        for ch in s {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            case "\n", "\r", "\t": out += " "
            default: out.append(ch)
            }
        }
        return out
    }
}
