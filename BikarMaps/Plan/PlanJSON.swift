import Foundation
import BikarCore

/// One step into a JSON value: an object's key or a list's index. Written as literals: `json[plan: "routes", 0, "points"]`.
struct PlanStep: Hashable, Sendable, ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, CustomStringConvertible {
    enum Kind: Hashable, Sendable { case key(String), index(Int) }
    let kind: Kind
    init(_ kind: Kind) { self.kind = kind }
    init(stringLiteral s: String) { kind = .key(s) }
    init(integerLiteral i: Int) { kind = .index(i) }
    static func key(_ s: String) -> PlanStep { PlanStep(.key(s)) }
    static func index(_ i: Int) -> PlanStep { PlanStep(.index(i)) }
    var description: String {
        switch kind {
        case .key(let k): k
        case .index(let i): "[\(i)]"
        }
    }
}

/// Plan's way into a map's JSON files: read leniently (a half-made map still shows what it can) and change one value
/// in place, keeping every field it doesn't touch exactly as it was.
extension JSONValue {
    subscript(plan path: PlanStep...) -> JSONValue? {
        get { self[planPath: path] }
        set { self[planPath: path] = newValue }
    }

    /// The value at `path`, or nil. Setting nil removes an object's key or a list's element; setting a value makes the
    /// objects on the way when they're missing.
    subscript(planPath path: [PlanStep]) -> JSONValue? {
        get {
            var v = self
            for step in path {
                switch (step.kind, v) {
                case (.key(let k), .object(let o)):
                    guard let next = o[k] else { return nil }
                    v = next
                case (.index(let i), .array(let a)):
                    guard a.indices.contains(i) else { return nil }
                    v = a[i]
                default:
                    return nil
                }
            }
            return v
        }
        set {
            guard let first = path.first else {
                if let newValue { self = newValue }
                return
            }
            let rest = Array(path.dropFirst())
            switch first.kind {
            case .key(let k):
                var o: [String: JSONValue]
                if case .object(let existing) = self { o = existing } else { o = [:] }
                if rest.isEmpty {
                    o[k] = newValue
                } else {
                    var child = o[k] ?? .object([:])
                    child[planPath: rest] = newValue
                    o[k] = child
                }
                self = .object(o)
            case .index(let i):
                guard case .array(var a) = self else { return }
                if rest.isEmpty {
                    if let newValue {
                        if a.indices.contains(i) { a[i] = newValue } else if i == a.count { a.append(newValue) }
                    } else if a.indices.contains(i) {
                        a.remove(at: i)
                    }
                } else if a.indices.contains(i) {
                    a[i][planPath: rest] = newValue
                }
                self = .array(a)
            }
        }
    }

    // MARK: Lenient reading

    var planObject: [String: JSONValue]? { if case .object(let o) = self { o } else { nil } }
    var planArray: [JSONValue]? { if case .array(let a) = self { a } else { nil } }
    var planString: String? { if case .string(let s) = self { s } else { nil } }
    var planNumber: Double? { if case .number(let n) = self { n } else { nil } }
    var planBool: Bool? { if case .bool(let b) = self { b } else { nil } }
    var planPoint: SIMD2<Double>? {
        guard case .array(let a) = self, a.count >= 2, let x = a[0].planNumber, let y = a[1].planNumber else { return nil }
        return SIMD2(x, y)
    }
    var planPoints: [SIMD2<Double>] { planArray?.compactMap(\.planPoint) ?? [] }

    // MARK: Writing tidy numbers

    /// A number rounded to `places` decimals, so files read well (centimetres for positions, tenths for grades).
    static func planRounded(_ x: Double, _ places: Int) -> JSONValue {
        let f = pow(10, Double(places))
        let r = (x * f).rounded() / f
        return .number(r == 0 ? 0 : r)
    }

    /// A point in metres, to the centimetre.
    static func planMetres(_ p: SIMD2<Double>) -> JSONValue { .array([planRounded(p.x, 2), planRounded(p.y, 2)]) }
    static func planMetresList(_ ps: [SIMD2<Double>]) -> JSONValue { .array(ps.map(planMetres)) }
}
