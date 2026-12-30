import Foundation
import SwiftUI
import BikarCore

/// **Put Its Feet on the Ground**: the fix for the check's warning that a model stands sunk into the ground or floats
/// over it (`ModelGround`, AGENTS.md "Models": a model's origin is where it meets the ground). It moves the model up
/// (or down) so that its lowest point is at its origin, y 0, by rewriting its OBJ text, and its lighter versions' by
/// the same amount, so they still line up with it:
/// - every vertex that isn't in a part with a pivot is raised;
/// - a part with a pivot (`# pivot x y z` after its `o`) has its faces in its own frame, round its pivot, so its
///   vertices stay and its pivot's y is raised instead;
/// - each new number is written exactly (in decimal, never through a float), with as many decimal places as it had
///   or the amount has, and every other byte of the file is as it was.
///
/// The lowest point is the check's: the faces that stand where the model is placed (not `drape`, `light`,
/// `lamplight` or `halo`), each part at its pivot.
enum ModelFeet {
    struct Failure: Error, CustomStringConvertible, Equatable {
        var description: String
        init(_ d: String) { description = d }
    }

    /// The button's title and the undo step's name.
    static let title = "Put Its Feet on the Ground"

    /// A number as written: its value, exactly, and its decimal places.
    struct Number: Equatable {
        var value: Decimal
        var places: Int

        static func + (a: Number, b: Number) -> Number { Number(value: a.value + b.value, places: max(a.places, b.places)) }
        static prefix func - (a: Number) -> Number { Number(value: -a.value, places: a.places) }

        /// A number as OBJ writes them: a sign, digits with a point among them, an exponent (`-1.22`, `.5`, `3e-4`).
        init?(_ s: Substring) {
            var u = Array(s.utf8)[...]
            var negative = false
            if let c = u.first, c == 0x2B || c == 0x2D { negative = c == 0x2D; u = u.dropFirst() }
            var digits: [UInt8] = [], fraction = 0, point = false
            while let c = u.first, (c >= 0x30 && c <= 0x39) || c == 0x2E {
                if c == 0x2E {
                    if point { return nil }
                    point = true
                } else {
                    digits.append(c)
                    if point { fraction += 1 }
                }
                u = u.dropFirst()
            }
            var exponent = 0
            if let c = u.first, c == 0x65 || c == 0x45 {
                u = u.dropFirst()
                var minus = false
                if let c = u.first, c == 0x2B || c == 0x2D { minus = c == 0x2D; u = u.dropFirst() }
                guard !u.isEmpty, u.count <= 4, u.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }), let e = Int(String(decoding: u, as: UTF8.self)) else { return nil }
                exponent = minus ? -e : e
                u = u.dropFirst(u.count)
            }
            // At most 30 significant digits, so the sums stay exact in a Decimal's 38.
            let significant = digits.drop { $0 == 0x30 }
            guard u.isEmpty, !digits.isEmpty, significant.count <= 30, abs(exponent) <= 30,
                  let mantissa = Decimal(string: significant.isEmpty ? "0" : String(decoding: significant, as: UTF8.self)) else { return nil }
            value = Decimal(sign: .plus, exponent: exponent - fraction, significand: mantissa)
            // Negated only when it isn't zero: "-0.000000" (Blender writes them) is 0, not a Decimal's negative zero,
            // which is its NaN.
            if negative && !significant.isEmpty { value = -value }
            places = max(0, fraction - exponent)
        }

        init(value: Decimal, places: Int) {
            self.value = value
            self.places = places
        }

        /// Written with exactly `places` decimal places (`2.10`, `-0.30`, `4`), never in an exponent.
        var text: String {
            var scaled = value * Decimal(sign: .plus, exponent: places, significand: 1), whole = Decimal()
            NSDecimalRound(&whole, &scaled, 0, .plain)
            var digits = whole.magnitude.description
            if places > 0 {
                if digits.count <= places { digits = String(repeating: "0", count: places - digits.count + 1) + digits }
                digits.insert(".", at: digits.index(digits.endIndex, offsetBy: -places))
            }
            return (whole < 0 ? "-" : "") + digits
        }
    }

    // MARK: Reading the text

    /// One line of the file: where it is in the bytes (without its line break), and what it says.
    private struct Line {
        var range: Range<Int>
        enum Kind {
            /// A vertex: its y's place in the file's bytes and its value, and the part it's written in.
            case vertex(y: Range<Int>, Number, part: Int)
            /// A `# pivot` line of `part`: its y's place and value.
            case pivot(y: Range<Int>, Number, part: Int)
            case other
        }
        var kind: Kind = .other
    }

    /// What the reader needs of a model's text: its lines, its parts (whether each has a pivot, and its pivot's y), and
    /// which vertices the faces of each kind of part use, and the lowest of what stands.
    private struct Parsed {
        var lines: [Line] = []
        var vertices: [Int] = []
        var pivoted: [Bool] = [false]
        var pivotY: [Number] = [Number(value: 0, places: 0)]
        var usedInPivoted = Set<Int>(), usedInPlain = Set<Int>()
        var lowest: Number?
    }

    private static func isSpace(_ b: UInt8) -> Bool { b == 0x20 || b == 0x09 }

    /// The words of `bytes[range]` (runs of anything but spaces and tabs).
    private static func words(_ bytes: [UInt8], _ range: Range<Int>) -> [Range<Int>] {
        var out: [Range<Int>] = [], i = range.lowerBound
        while i < range.upperBound {
            while i < range.upperBound, isSpace(bytes[i]) { i += 1 }
            guard i < range.upperBound else { break }
            let a = i
            while i < range.upperBound, !isSpace(bytes[i]) { i += 1 }
            out.append(a..<i)
        }
        return out
    }

    private static func parse(_ data: Data) throws -> (bytes: [UInt8], parsed: Parsed) {
        let bytes = [UInt8](data)
        var p = Parsed()
        var part = 0, material = "", pivotDue = false
        // Each vertex's y, as written, for the lowest point.
        var ys: [Number] = []
        var start = 0, number = 0
        func text(_ r: Range<Int>) -> Substring { Substring(String(decoding: bytes[r], as: UTF8.self)) }
        func fail(_ m: String) -> Failure { Failure("line \(number): \(m)") }
        while start <= bytes.count {
            number += 1
            var end = start
            while end < bytes.count, bytes[end] != 0x0A { end += 1 }
            var stop = end
            if stop > start, bytes[stop - 1] == 0x0D { stop -= 1 }
            var line = Line(range: start..<stop)
            var i = start
            while i < stop, isSpace(bytes[i]) { i += 1 }
            if i < stop, bytes[i] == 0x23 {
                // A comment; straight after an `o`, `# pivot x y z` places the part.
                let w = words(bytes, (i + 1)..<stop)
                if pivotDue, let first = w.first, text(first) == "pivot" {
                    guard w.count == 4, let y = Number(text(w[2])) else { throw fail("# pivot takes x y z") }
                    line.kind = .pivot(y: w[2], y, part: part)
                    p.pivoted[part] = true
                    p.pivotY[part] = y
                }
            } else if i < stop {
                var cut = i
                while cut < stop, bytes[cut] != 0x23 { cut += 1 }
                let w = words(bytes, i..<cut)
                if let key = w.first {
                    pivotDue = false
                    switch text(key) {
                    case "v":
                        guard w.count == 4 || w.count == 7, let y = Number(text(w[2])) else { throw fail("v takes x y z, or x y z r g b") }
                        line.kind = .vertex(y: w[2], y, part: part)
                        p.vertices.append(p.lines.count)
                        ys.append(y)
                    case "usemtl":
                        if w.count > 1 { material = String(text(w[1])) }
                    case "o":
                        part = p.pivoted.count
                        p.pivoted.append(false)
                        p.pivotY.append(Number(value: 0, places: 0))
                        pivotDue = true
                    case "f":
                        let stands = ModelGround.stands(material: material)
                        for corner in w.dropFirst() {
                            let field = text(corner).split(separator: "/", omittingEmptySubsequences: false).first ?? ""
                            guard let k = Int(field), k != 0 else { throw fail("a face's corner isn't a vertex number") }
                            let v = k > 0 ? k - 1 : ys.count + k
                            guard v >= 0, v < ys.count else { throw fail("a face uses vertex \(k), which isn't there yet") }
                            if p.pivoted[part] { p.usedInPivoted.insert(v) } else { p.usedInPlain.insert(v) }
                            if stands {
                                let y = ys[v] + p.pivotY[part]
                                if p.lowest == nil || y.value < p.lowest!.value { p.lowest = y }
                            }
                        }
                    default: break
                    }
                }
            }
            p.lines.append(line)
            start = end + 1
        }
        return (bytes, p)
    }

    // MARK: The fix

    /// The model's lowest point as the check measures it, read exactly from its text; nil if none of its faces stand.
    static func lowest(_ data: Data) throws -> Number? { try parse(data).parsed.lowest }

    /// `data` with the model moved up by `amount` metres (down, if it's negative): its vertices outside parts with a
    /// pivot, and those parts' pivots. Fails (rather than move half a part) where a vertex is shared by a part with a
    /// pivot and one without.
    static func raised(_ data: Data, by amount: Number) throws -> Data {
        let (bytes, p) = try parse(data)
        if let v = p.usedInPivoted.intersection(p.usedInPlain).min() {
            let line = p.vertices.indices.contains(v) ? " (line \(p.vertices[v] + 1))" : ""
            throw Failure("vertex \(v + 1)\(line) is used both by a part with a pivot and by one without: it can't move for one and stay for the other")
        }
        var out = [UInt8](), at = 0
        out.reserveCapacity(bytes.count + p.vertices.count * 2)
        func put(_ y: Range<Int>, _ n: Number) {
            out += bytes[at..<y.lowerBound]
            out += Array((n + amount).text.utf8)
            at = y.upperBound
        }
        var vertex = 0
        for line in p.lines {
            switch line.kind {
            case .vertex(let y, let n, let part):
                // A vertex the faces use moves as their part does; one no face uses, as the part it's written in.
                let inPivoted = p.usedInPivoted.contains(vertex) || (!p.usedInPlain.contains(vertex) && p.pivoted[part])
                if !inPivoted { put(y, n) }
                vertex += 1
            case .pivot(let y, let n, _):
                put(y, n)
            case .other:
                break
            }
        }
        out += bytes[at...]
        return Data(out)
    }

    /// The changes that put model `name`'s feet on the ground: its file and each of its lighter versions, all moved by
    /// the full model's lowest point. Empty if its lowest point is at its origin already.
    static func fix(_ name: String, files: [String: Data]) throws -> [String: Data?] {
        guard let full = files["models/\(name).obj"] else { throw Failure("models/\(name).obj isn't in the map") }
        guard let low = try lowest(full) else { throw Failure("none of models/\(name).obj stands where it's placed (it's all drape or light)") }
        guard low.value != 0 else { return [:] }
        var out: [String: Data?] = [:]
        for level in MapWad.ModelLevel.allCases {
            let path = "models/\(name)\(level.rawValue).obj"
            guard let d = files[path] else { continue }
            do { out[path] = try raised(d, by: -low) } catch let f as Failure { throw Failure("\(path), \(f.description)") }
        }
        return out
    }

    /// Puts model `name`'s feet on the ground in `project`, as one step you can undo.
    @MainActor static func apply(_ name: String, to project: MapProject) throws {
        let changes = try fix(name, files: project.files)
        guard !changes.isEmpty else { return }
        project.set(changes, action: title)
    }
}

/// **Put Its Feet on the Ground** for a model the check warns stands sunk into the ground or floats over it: in Check's
/// issues and its file preview, and in Look's model panel.
struct FeetOnTheGroundButton: View {
    let project: MapProject
    let model: String
    @State private var problem: String?

    var body: some View {
        Button(ModelFeet.title) {
            do { try ModelFeet.apply(model, to: project) } catch { problem = "\(error)" }
        }
        .disabled(project.isReadOnly)
        .help(project.isReadOnly ? "This map is read-only: Edit a Copy to change its models"
              : "Move \(model) (and its lighter versions with it) so its lowest point is at its origin, where it meets the ground. ⌘Z undoes it.")
        .alert("\(model) can't be moved", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }
}
