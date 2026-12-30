import Foundation
import simd
import BikarCore

/// Street View's changes to props.json: each makes the file's new JSON from the old, keeping every field it doesn't
/// touch as it was (AGENTS.md, "props.json: where models go").
enum StreetEdits {
    /// How a placement puts its copies down.
    enum Kind: String, Sendable {
        case at, along, scatter, unknown

        var title: String {
            switch self {
            case .at: "At a spot"
            case .along: "Along the road"
            case .scatter: "Scattered"
            case .unknown: "Placement"
            }
        }
    }

    /// One placement, as the inspector shows it.
    struct Summary: Equatable, Sendable {
        var index: Int
        /// The model's or scene's name (`brazier`, `base:tractor`), or "Billboard".
        var thing: String
        var isScene = false
        var isBillboard = false
        var kind: Kind
        /// Where an `at` placement stands (the map's metres).
        var at: SIMD2<Double>?
        var yaw: Double
        var scale: Double
        var lift: Double
        var clear: Double
    }

    /// The placements in a props.json (empty when it has none or doesn't read).
    static func placements(_ v: JSONValue?) -> [JSONValue] {
        guard case .object(let o)? = v, case .array(let a)? = o["props"] else { return [] }
        return a
    }

    static func summary(_ v: JSONValue?, index: Int) -> Summary? {
        let list = placements(v)
        guard list.indices.contains(index), case .object(let p) = list[index] else { return nil }
        var thing = "Placement", scene = false, board = false
        if case .string(let m)? = p["model"] { thing = m }
        else if case .string(let s)? = p["scene"] { thing = s; scene = true }
        else if p["billboard"] != nil { thing = "Billboard"; board = true }
        var kind = Kind.unknown, at: SIMD2<Double>?
        if let a = point(p["at"]) { kind = .at; at = a }
        else if p["along"] != nil { kind = .along }
        else if p["scatter"] != nil { kind = .scatter }
        return Summary(index: index, thing: thing, isScene: scene, isBillboard: board, kind: kind, at: at,
                       yaw: number(p["yaw"]) ?? 0, scale: number(p["scale"]) ?? 1, lift: number(p["lift"]) ?? 0,
                       clear: number(p["clear"]) ?? 0)
    }

    /// An `at` placement moved to `metres` (to the centimetre). Nil if it isn't one.
    static func moved(_ v: JSONValue?, index: Int, to metres: SIMD2<Double>) -> JSONValue? {
        update(v, index: index) { p in
            guard point(p["at"]) != nil else { return false }
            p["at"] = .array([.number(rounded(metres.x, 0.01)), .number(rounded(metres.y, 0.01))])
            return true
        }
    }

    /// A placement turned to `degrees` clockwise (kept 0 up to 360, to a tenth of a degree; 0 leaves the field out).
    static func turned(_ v: JSONValue?, index: Int, to degrees: Double) -> JSONValue? {
        update(v, index: index) { p in
            let d = normalised(degrees)
            p["yaw"] = d == 0 ? nil : .number(d)
            return true
        }
    }

    /// A placement's `scale`, `lift` or `clear` set (nil, or its default, leaves the field out).
    static func setting(_ v: JSONValue?, index: Int, _ key: String, to value: Double?) -> JSONValue? {
        let defaults: [String: Double] = ["scale": 1, "lift": 0, "clear": 0]
        return update(v, index: index) { p in
            if let value, value != defaults[key] { p[key] = .number(rounded(value, 0.001)) } else { p[key] = nil }
            return true
        }
    }

    /// A placement taken out.
    static func removed(_ v: JSONValue?, index: Int) -> JSONValue? {
        guard case .object(var o)? = v, case .array(var a)? = o["props"], a.indices.contains(index) else { return nil }
        a.remove(at: index)
        o["props"] = .array(a)
        return .object(o)
    }

    /// A model placed at a spot, facing `degrees` clockwise from north, at the end of the list (props.json made if the
    /// map has none). Returns the file and the new placement's index.
    static func added(_ v: JSONValue?, model: String, at metres: SIMD2<Double>, degrees: Double = 0) -> (JSONValue, Int) {
        var o: [String: JSONValue] = [:]
        if case .object(let existing)? = v { o = existing }
        var a: [JSONValue] = []
        if case .array(let existing)? = o["props"] { a = existing }
        var p: [String: JSONValue] = ["model": .string(model),
                                      "at": .array([.number(rounded(metres.x, 0.01)), .number(rounded(metres.y, 0.01))])]
        let d = normalised(degrees)
        if d != 0 { p["yaw"] = .number(d) }
        a.append(.object(p))
        o["props"] = .array(a)
        return (.object(o), a.count - 1)
    }

    /// A copy of an `at` placement, `offset` metres away, at the end of the list. Returns the file and its index.
    static func duplicated(_ v: JSONValue?, index: Int, offset: SIMD2<Double>) -> (JSONValue, Int)? {
        guard case .object(var o)? = v, case .array(var a)? = o["props"], a.indices.contains(index),
              case .object(var p) = a[index], let at = point(p["at"]) else { return nil }
        let to = at + offset
        p["at"] = .array([.number(rounded(to.x, 0.01)), .number(rounded(to.y, 0.01))])
        a.append(.object(p))
        o["props"] = .array(a)
        return (.object(o), a.count - 1)
    }

    // MARK: Helpers

    private static func update(_ v: JSONValue?, index: Int, _ change: (inout [String: JSONValue]) -> Bool) -> JSONValue? {
        guard case .object(var o)? = v, case .array(var a)? = o["props"], a.indices.contains(index),
              case .object(var p) = a[index], change(&p) else { return nil }
        a[index] = .object(p)
        o["props"] = .array(a)
        return .object(o)
    }

    static func point(_ v: JSONValue?) -> SIMD2<Double>? {
        guard case .array(let a)? = v, a.count == 2, case .number(let x) = a[0], case .number(let y) = a[1] else { return nil }
        return SIMD2(x, y)
    }

    static func number(_ v: JSONValue?) -> Double? {
        if case .number(let n)? = v { return n }
        return nil
    }

    static func rounded(_ x: Double, _ step: Double) -> Double {
        let r = (x / step).rounded() * step
        // Keep the decimals tidy (0.30000000000000004 → 0.3).
        return Double(String(format: "%.6f", r)) ?? r
    }

    /// Degrees kept 0 up to 360, to a tenth.
    static func normalised(_ degrees: Double) -> Double {
        var d = rounded(degrees.truncatingRemainder(dividingBy: 360), 0.1)
        if d < 0 { d += 360 }
        if d >= 360 { d -= 360 }
        return rounded(d, 0.1)
    }
}
