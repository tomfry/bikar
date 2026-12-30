import Foundation

/// A JSON value, as map files use it: parsed strictly (map files come from strangers) and written in the
/// canonical form of RFC 8785 (JCS), so the same map always makes the same bytes, and so the same content hash.
/// See docs/map-format.md, "Canonical JSON".
public indirect enum JSONValue: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public var kindName: String {
        switch self {
        case .null: "null"
        case .bool: "true or false"
        case .number: "a number"
        case .string: "a string"
        case .array: "a list [ … ]"
        case .object: "an object { … }"
        }
    }
}

/// Where a file's JSON is broken, for a map maker to show.
public struct JSONParseError: Error, CustomStringConvertible, Sendable {
    public var line: Int
    public var column: Int
    public var message: String
    public var description: String { "line \(line), column \(column): \(message)" }
}

// MARK: - Parsing

extension JSONValue {
    public struct ParseLimits: Sendable {
        /// Deepest nesting of lists and objects.
        public var depth = 48
        /// Most values in one document (numbers, strings, lists, objects…).
        public var values = 8_000_000
        /// Longest string, in bytes.
        public var stringBytes = 64 * 1024

        public init(depth: Int = 48, values: Int = 8_000_000, stringBytes: Int = 64 * 1024) {
            self.depth = depth
            self.values = values
            self.stringBytes = stringBytes
        }
    }

    /// Parses RFC 8259 JSON strictly: no comments, trailing commas, NaN or infinities, duplicate keys,
    /// unescaped control characters, invalid UTF-8 or lone surrogates. Nothing in the file is ever executed.
    public static func parse(_ data: Data, limits: ParseLimits = ParseLimits()) throws -> JSONValue {
        var p = JSONByteParser(bytes: [UInt8](data), limits: limits)
        // A UTF-8 byte order mark isn't JSON (RFC 8259 §8.1); say so plainly.
        if p.bytes.starts(with: [0xEF, 0xBB, 0xBF]) { throw p.fail("the file starts with a byte order mark; save it as UTF-8 without one") }
        let v = try p.value()
        p.skipSpace()
        guard p.i == p.bytes.count else { throw p.fail("unexpected text after the end of the JSON") }
        return v
    }
}

private struct JSONByteParser {
    let bytes: [UInt8]
    let limits: JSONValue.ParseLimits
    var i = 0
    var depth = 0
    var count = 0

    init(bytes: [UInt8], limits: JSONValue.ParseLimits) {
        self.bytes = bytes
        self.limits = limits
    }

    func fail(_ message: String) -> JSONParseError {
        var line = 1, col = 1
        for b in bytes[..<min(i, bytes.count)] {
            if b == 0x0A { line += 1; col = 1 } else if b & 0xC0 != 0x80 { col += 1 }
        }
        return JSONParseError(line: line, column: col, message: message)
    }

    mutating func skipSpace() {
        while i < bytes.count, bytes[i] == 0x20 || bytes[i] == 0x0A || bytes[i] == 0x0D || bytes[i] == 0x09 { i += 1 }
    }

    mutating func value() throws -> JSONValue {
        skipSpace()
        guard i < bytes.count else { throw fail("the JSON ends too soon") }
        count += 1
        guard count <= limits.values else { throw fail("too many values (more than \(limits.values))") }
        switch bytes[i] {
        case UInt8(ascii: "{"): return try object()
        case UInt8(ascii: "["): return try array()
        case UInt8(ascii: "\""): return .string(try string())
        case UInt8(ascii: "t"): try literal("true"); return .bool(true)
        case UInt8(ascii: "f"): try literal("false"); return .bool(false)
        case UInt8(ascii: "n"): try literal("null"); return .null
        case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"): return .number(try number())
        default: throw fail("unexpected character '\(Character(Unicode.Scalar(bytes[i])))'")
        }
    }

    mutating func literal(_ word: String) throws {
        let w = Array(word.utf8)
        guard bytes.count - i >= w.count, Array(bytes[i..<(i + w.count)]) == w else { throw fail("expected \(word)") }
        i += w.count
    }

    mutating func object() throws -> JSONValue {
        depth += 1
        guard depth <= limits.depth else { throw fail("nested more than \(limits.depth) deep") }
        i += 1
        var out: [String: JSONValue] = [:]
        skipSpace()
        if i < bytes.count, bytes[i] == UInt8(ascii: "}") { i += 1; depth -= 1; return .object(out) }
        while true {
            skipSpace()
            guard i < bytes.count, bytes[i] == UInt8(ascii: "\"") else { throw fail("expected a key in double quotes") }
            let key = try string()
            guard out[key] == nil else { throw fail("the key \"\(key)\" appears twice in one object") }
            skipSpace()
            guard i < bytes.count, bytes[i] == UInt8(ascii: ":") else { throw fail("expected ':' after the key \"\(key)\"") }
            i += 1
            out[key] = try value()
            skipSpace()
            guard i < bytes.count else { throw fail("the JSON ends inside an object") }
            if bytes[i] == UInt8(ascii: ",") { i += 1; continue }
            if bytes[i] == UInt8(ascii: "}") { i += 1; break }
            throw fail("expected ',' or '}' in an object")
        }
        depth -= 1
        return .object(out)
    }

    mutating func array() throws -> JSONValue {
        depth += 1
        guard depth <= limits.depth else { throw fail("nested more than \(limits.depth) deep") }
        i += 1
        var out: [JSONValue] = []
        skipSpace()
        if i < bytes.count, bytes[i] == UInt8(ascii: "]") { i += 1; depth -= 1; return .array(out) }
        while true {
            out.append(try value())
            skipSpace()
            guard i < bytes.count else { throw fail("the JSON ends inside a list") }
            if bytes[i] == UInt8(ascii: ",") { i += 1; continue }
            if bytes[i] == UInt8(ascii: "]") { i += 1; break }
            throw fail("expected ',' or ']' in a list")
        }
        depth -= 1
        return .array(out)
    }

    mutating func string() throws -> String {
        i += 1
        let start = i
        // Fast path: no escapes.
        while i < bytes.count {
            let c = bytes[i]
            if c == UInt8(ascii: "\"") {
                guard i - start <= limits.stringBytes else { throw fail("a string longer than \(limits.stringBytes) bytes") }
                guard let s = String(bytes: bytes[start..<i], encoding: .utf8) else { throw fail("a string that isn't valid UTF-8") }
                i += 1
                return s
            }
            if c == UInt8(ascii: "\\") { break }
            if c < 0x20 { throw fail("a control character (such as a line break) inside a string; write it as an escape") }
            i += 1
        }
        var out = Array(bytes[start..<i])
        while true {
            guard i < bytes.count else { throw fail("a string that never ends") }
            guard out.count <= limits.stringBytes else { throw fail("a string longer than \(limits.stringBytes) bytes") }
            let c = bytes[i]
            if c == UInt8(ascii: "\"") { i += 1; break }
            if c < 0x20 { throw fail("a control character (such as a line break) inside a string; write it as an escape") }
            if c != UInt8(ascii: "\\") { out.append(c); i += 1; continue }
            i += 1
            guard i < bytes.count else { throw fail("a string that never ends") }
            let e = bytes[i]
            i += 1
            switch e {
            case UInt8(ascii: "\""): out.append(0x22)
            case UInt8(ascii: "\\"): out.append(0x5C)
            case UInt8(ascii: "/"): out.append(0x2F)
            case UInt8(ascii: "b"): out.append(0x08)
            case UInt8(ascii: "f"): out.append(0x0C)
            case UInt8(ascii: "n"): out.append(0x0A)
            case UInt8(ascii: "r"): out.append(0x0D)
            case UInt8(ascii: "t"): out.append(0x09)
            case UInt8(ascii: "u"):
                var v = try hex4()
                if (0xD800...0xDBFF).contains(v) {
                    guard bytes.count - i >= 6, bytes[i] == UInt8(ascii: "\\"), bytes[i + 1] == UInt8(ascii: "u") else { throw fail("a lone surrogate in a \\u escape") }
                    i += 2
                    let lo = try hex4()
                    guard (0xDC00...0xDFFF).contains(lo) else { throw fail("a lone surrogate in a \\u escape") }
                    v = 0x10000 + ((v - 0xD800) << 10) + (lo - 0xDC00)
                } else if (0xDC00...0xDFFF).contains(v) {
                    throw fail("a lone surrogate in a \\u escape")
                }
                guard let scalar = Unicode.Scalar(v) else { throw fail("an invalid \\u escape") }
                out.append(contentsOf: Array(String(Character(scalar)).utf8))
            default: throw fail("an unknown escape '\\\(Character(Unicode.Scalar(e)))' in a string")
            }
        }
        guard let s = String(bytes: out, encoding: .utf8) else { throw fail("a string that isn't valid UTF-8") }
        return s
    }

    mutating func hex4() throws -> UInt32 {
        guard bytes.count - i >= 4 else { throw fail("a \\u escape needs four hex digits") }
        var v: UInt32 = 0
        for _ in 0..<4 {
            let c = bytes[i]
            let d: UInt32
            switch c {
            case 48...57: d = UInt32(c - 48)
            case 65...70: d = UInt32(c - 55)
            case 97...102: d = UInt32(c - 87)
            default: throw fail("a \\u escape needs four hex digits")
            }
            v = v << 4 | d
            i += 1
        }
        return v
    }

    mutating func number() throws -> Double {
        let start = i
        func digits() -> Int {
            let s = i
            while i < bytes.count, (48...57).contains(bytes[i]) { i += 1 }
            return i - s
        }
        if bytes[i] == UInt8(ascii: "-") { i += 1 }
        guard i < bytes.count, (48...57).contains(bytes[i]) else { throw fail("a number needs a digit") }
        if bytes[i] == UInt8(ascii: "0") {
            i += 1
            if i < bytes.count, (48...57).contains(bytes[i]) { throw fail("a number with a leading zero") }
        } else {
            _ = digits()
        }
        if i < bytes.count, bytes[i] == UInt8(ascii: ".") {
            i += 1
            guard digits() > 0 else { throw fail("a number needs digits after the decimal point") }
        }
        if i < bytes.count, bytes[i] == UInt8(ascii: "e") || bytes[i] == UInt8(ascii: "E") {
            i += 1
            if i < bytes.count, bytes[i] == UInt8(ascii: "+") || bytes[i] == UInt8(ascii: "-") { i += 1 }
            guard digits() > 0 else { throw fail("a number needs digits in its exponent") }
        }
        guard i - start <= 64 else { throw fail("a number written with more than 64 characters") }
        guard let text = String(bytes: bytes[start..<i], encoding: .ascii), let d = Double(text), d.isFinite else {
            throw fail("a number too big to hold")
        }
        return d
    }
}

// MARK: - Canonical writing (RFC 8785)

extension JSONValue {
    /// The canonical bytes: keys sorted by UTF-16 code units, no whitespace, numbers as ECMAScript writes them,
    /// strings with only the escapes JSON requires. Same value, same bytes, on every device.
    public var canonicalData: Data {
        var out: [UInt8] = []
        out.reserveCapacity(4096)
        writeCanonical(&out)
        return Data(out)
    }

    /// For people: the same order, indented two spaces per level. Not canonical; `bikar map pack` re-canonicalises.
    public var prettyData: Data {
        var out: [UInt8] = []
        writePretty(&out, indent: 0)
        out.append(0x0A)
        return Data(out)
    }

    private static func sortedKeys(_ o: [String: JSONValue]) -> [String] {
        o.keys.sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }
    }

    private func writeCanonical(_ out: inout [UInt8]) {
        switch self {
        case .null: out.append(contentsOf: Array("null".utf8))
        case .bool(let b): out.append(contentsOf: Array((b ? "true" : "false").utf8))
        case .number(let d): out.append(contentsOf: Array(JSONValue.canonicalNumber(d).utf8))
        case .string(let s): JSONValue.writeString(s, &out)
        case .array(let a):
            out.append(UInt8(ascii: "["))
            for (k, v) in a.enumerated() {
                if k > 0 { out.append(UInt8(ascii: ",")) }
                v.writeCanonical(&out)
            }
            out.append(UInt8(ascii: "]"))
        case .object(let o):
            out.append(UInt8(ascii: "{"))
            for (k, key) in JSONValue.sortedKeys(o).enumerated() {
                if k > 0 { out.append(UInt8(ascii: ",")) }
                JSONValue.writeString(key, &out)
                out.append(UInt8(ascii: ":"))
                o[key]!.writeCanonical(&out)
            }
            out.append(UInt8(ascii: "}"))
        }
    }

    private func writePretty(_ out: inout [UInt8], indent: Int) {
        func newline(_ n: Int) {
            out.append(0x0A)
            out.append(contentsOf: [UInt8](repeating: 0x20, count: n * 2))
        }
        // Short lists of numbers (points) stay on one line.
        func isFlat(_ a: [JSONValue]) -> Bool { a.count <= 4 && a.allSatisfy { if case .number = $0 { true } else { false } } }
        switch self {
        case .array(let a) where !a.isEmpty && !isFlat(a):
            out.append(UInt8(ascii: "["))
            for (k, v) in a.enumerated() {
                if k > 0 { out.append(UInt8(ascii: ",")) }
                newline(indent + 1)
                v.writePretty(&out, indent: indent + 1)
            }
            newline(indent)
            out.append(UInt8(ascii: "]"))
        case .object(let o) where !o.isEmpty:
            out.append(UInt8(ascii: "{"))
            for (k, key) in JSONValue.sortedKeys(o).enumerated() {
                if k > 0 { out.append(UInt8(ascii: ",")) }
                newline(indent + 1)
                JSONValue.writeString(key, &out)
                out.append(contentsOf: [UInt8(ascii: ":"), 0x20])
                o[key]!.writePretty(&out, indent: indent + 1)
            }
            newline(indent)
            out.append(UInt8(ascii: "}"))
        default:
            writeCanonical(&out)
        }
    }

    private static func writeString(_ s: String, _ out: inout [UInt8]) {
        out.append(UInt8(ascii: "\""))
        let hex = Array("0123456789abcdef".utf8)
        for b in s.utf8 {
            switch b {
            case 0x22: out.append(contentsOf: [0x5C, 0x22])
            case 0x5C: out.append(contentsOf: [0x5C, 0x5C])
            case 0x08: out.append(contentsOf: [0x5C, UInt8(ascii: "b")])
            case 0x09: out.append(contentsOf: [0x5C, UInt8(ascii: "t")])
            case 0x0A: out.append(contentsOf: [0x5C, UInt8(ascii: "n")])
            case 0x0C: out.append(contentsOf: [0x5C, UInt8(ascii: "f")])
            case 0x0D: out.append(contentsOf: [0x5C, UInt8(ascii: "r")])
            case 0..<0x20: out.append(contentsOf: [0x5C, UInt8(ascii: "u"), 0x30, 0x30, hex[Int(b >> 4)], hex[Int(b & 15)]])
            default: out.append(b)
            }
        }
        out.append(UInt8(ascii: "\""))
    }

    /// A number as ECMAScript's Number.prototype.toString writes it (RFC 8785 §3.2.2.3): the shortest digits
    /// that read back as the same double, integers without a decimal point, exponents only below 1e-6 or from 1e21.
    public static func canonicalNumber(_ x: Double) -> String {
        precondition(x.isFinite, "map files never hold NaN or infinities")
        if x == 0 { return "0" }
        if x == x.rounded(), x.magnitude < 1e15 { return String(Int64(x)) }
        // Swift's description is the shortest round-trip form ("0.3515", "1e-05", "2.5e+16"); re-lay its digits.
        let text = "\(x.magnitude)"
        var mantissa = Substring(text), exponent = 0
        if let e = text.firstIndex(where: { $0 == "e" || $0 == "E" }) {
            mantissa = text[..<e]
            exponent = Int(text[text.index(after: e)...]) ?? 0
        }
        let parts = mantissa.split(separator: ".", omittingEmptySubsequences: false)
        let whole = String(parts[0]), frac = parts.count > 1 ? String(parts[1]) : ""
        var digits = Array(whole + frac)
        var n = whole.count + exponent // value = 0.d1d2… × 10^n
        while digits.first == "0" { digits.removeFirst(); n -= 1 }
        while digits.last == "0" { digits.removeLast() }
        let k = digits.count
        let d = String(digits)
        var out: String
        if k <= n && n <= 21 {
            out = d + String(repeating: "0", count: n - k)
        } else if 0 < n && n <= 21 {
            out = String(digits[..<n]) + "." + String(digits[n...])
        } else if -6 < n && n <= 0 {
            out = "0." + String(repeating: "0", count: -n) + d
        } else {
            let e = n - 1
            let es = e < 0 ? "-\(-e)" : "+\(e)"
            out = k == 1 ? d + "e" + es : String(digits[0]) + "." + String(digits[1...]) + "e" + es
        }
        return x < 0 ? "-" + out : out
    }
}

// MARK: - Codable

/// Lets map files go through JSONEncoder/JSONDecoder too (the canonical bytes come from `canonicalData`).
extension JSONValue: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let d = try? c.decode(Double.self) {
            self = .number(d)
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let a = try? c.decode([JSONValue].self) {
            self = .array(a)
        } else {
            self = .object(try c.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let d): try c.encode(d)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }
}

// MARK: - Reading fields with paths

/// A problem in a map file at a place a map maker can find: `routes[0].legs[5].grade`.
public struct MapDecodeError: Error, CustomStringConvertible, Sendable {
    public var path: String
    public var message: String
    public var description: String { path.isEmpty ? message : "\(path): \(message)" }
}

/// Reads one JSON object's fields, remembering which it used, so unknown fields can be reported.
public struct JSONFields {
    public let path: String
    private let dict: [String: JSONValue]
    private var used: Set<String> = []

    public init(_ v: JSONValue, _ path: String) throws {
        guard case .object(let d) = v else { throw MapDecodeError(path: path, message: "expected an object { … }, found \(v.kindName)") }
        dict = d
        self.path = path
    }

    public func at(_ key: String) -> String { path.isEmpty ? key : "\(path).\(key)" }

    /// A field's value; an explicit null counts as absent.
    public mutating func value(_ key: String) -> JSONValue? {
        used.insert(key)
        guard let v = dict[key] else { return nil }
        if case .null = v { return nil }
        return v
    }

    public mutating func need(_ key: String) throws -> JSONValue {
        guard let v = value(key) else { throw MapDecodeError(path: at(key), message: "is missing (it's required)") }
        return v
    }

    public mutating func string(_ key: String) throws -> String { try JSONValue.string(need(key), at(key)) }
    public mutating func optString(_ key: String) throws -> String? { try value(key).map { try JSONValue.string($0, at(key)) } }
    public mutating func number(_ key: String) throws -> Double { try JSONValue.number(need(key), at(key)) }
    public mutating func number(_ key: String, default d: Double) throws -> Double { try value(key).map { try JSONValue.number($0, at(key)) } ?? d }
    public mutating func integer(_ key: String) throws -> Int { try JSONValue.integer(need(key), at(key)) }
    public mutating func optInteger(_ key: String) throws -> Int? { try value(key).map { try JSONValue.integer($0, at(key)) } }
    public mutating func bool(_ key: String, default d: Bool) throws -> Bool { try value(key).map { try JSONValue.bool($0, at(key)) } ?? d }
    public mutating func point(_ key: String) throws -> SIMD2<Double> { try JSONValue.point(need(key), at(key)) }
    public mutating func points(_ key: String) throws -> [SIMD2<Double>] { try JSONValue.list(need(key), at(key), JSONValue.point) }
    public mutating func optPoints(_ key: String) throws -> [SIMD2<Double>] { try value(key).map { try JSONValue.list($0, at(key), JSONValue.point) } ?? [] }
    public mutating func strings(_ key: String) throws -> [String] { try value(key).map { try JSONValue.list($0, at(key), JSONValue.string) } ?? [] }
    public mutating func list<T>(_ key: String, _ f: (JSONValue, String) throws -> T) throws -> [T] { try JSONValue.list(need(key), at(key), f) }
    public mutating func optList<T>(_ key: String, _ f: (JSONValue, String) throws -> T) throws -> [T] { try value(key).map { try JSONValue.list($0, at(key), f) } ?? [] }

    /// Fields this reader never asked for: a newer map maker's additions, or typos.
    public func unknownKeys() -> [String] { dict.keys.filter { !used.contains($0) }.sorted() }
}

extension JSONValue {
    public static func string(_ v: JSONValue, _ path: String) throws -> String {
        guard case .string(let s) = v else { throw MapDecodeError(path: path, message: "expected a string, found \(v.kindName)") }
        return s
    }

    public static func number(_ v: JSONValue, _ path: String) throws -> Double {
        guard case .number(let d) = v else { throw MapDecodeError(path: path, message: "expected a number, found \(v.kindName)") }
        return d
    }

    public static func integer(_ v: JSONValue, _ path: String) throws -> Int {
        let d = try number(v, path)
        guard d == d.rounded(), d.magnitude <= 9_007_199_254_740_992 else { throw MapDecodeError(path: path, message: "expected a whole number, found \(canonicalNumber(d))") }
        return Int(d)
    }

    public static func bool(_ v: JSONValue, _ path: String) throws -> Bool {
        guard case .bool(let b) = v else { throw MapDecodeError(path: path, message: "expected true or false, found \(v.kindName)") }
        return b
    }

    public static func array(_ v: JSONValue, _ path: String) throws -> [JSONValue] {
        guard case .array(let a) = v else { throw MapDecodeError(path: path, message: "expected a list [ … ], found \(v.kindName)") }
        return a
    }

    public static func list<T>(_ v: JSONValue, _ path: String, _ f: (JSONValue, String) throws -> T) throws -> [T] {
        try array(v, path).enumerated().map { try f($0.element, "\(path)[\($0.offset)]") }
    }

    /// `[x, y]`.
    public static func point(_ v: JSONValue, _ path: String) throws -> SIMD2<Double> {
        let a = try array(v, path)
        guard a.count == 2 else { throw MapDecodeError(path: path, message: "expected a point [x, y], found a list of \(a.count)") }
        return SIMD2(try number(a[0], path + "[0]"), try number(a[1], path + "[1]"))
    }

    /// `[x, y, height]`.
    public static func point3(_ v: JSONValue, _ path: String) throws -> SIMD3<Double> {
        let a = try array(v, path)
        guard a.count == 3 else { throw MapDecodeError(path: path, message: "expected a point [x, y, height], found a list of \(a.count)") }
        return SIMD3(try number(a[0], path + "[0]"), try number(a[1], path + "[1]"), try number(a[2], path + "[2]"))
    }

    // Building values.
    public static func num(_ d: Double) -> JSONValue { .number(d) }
    public static func pt(_ p: SIMD2<Double>) -> JSONValue { .array([.number(p.x), .number(p.y)]) }
    public static func pt3(_ p: SIMD3<Double>) -> JSONValue { .array([.number(p.x), .number(p.y), .number(p.z)]) }
    public static func pts(_ p: [SIMD2<Double>]) -> JSONValue { .array(p.map(pt)) }
    public static func strs(_ s: [String]) -> JSONValue { .array(s.map { .string($0) }) }
}

/// Builds an object, leaving out fields at their defaults (which is what canonical form does).
public struct JSONObjectBuilder {
    public private(set) var fields: [String: JSONValue] = [:]
    public mutating func set(_ key: String, _ v: JSONValue) { fields[key] = v }
    public mutating func set(_ key: String, _ s: String?) { if let s { fields[key] = .string(s) } }
    public mutating func set(_ key: String, _ d: Double, default def: Double) { if d != def { fields[key] = .number(d) } }
    public mutating func setList(_ key: String, _ a: [JSONValue]) { if !a.isEmpty { fields[key] = .array(a) } }
    public var value: JSONValue { .object(fields) }
}
