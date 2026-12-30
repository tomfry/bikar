import Foundation

/// Changes one member of a JSON file and leaves the rest of its text as it is, so a hand-written file keeps its
/// order, spacing and line breaks. A small parser that records where each value is in the text.
enum JSONEdit {
    struct Failure: Error, CustomStringConvertible { let description: String }

    /// A parsed value and where it is (byte offsets in the UTF-8 text).
    final class Node {
        enum Kind { case object, array, scalar }
        let kind: Kind
        var range: Range<Int>
        var members: [(key: String, keyStart: Int, value: Node)] = []
        var items: [Node] = []
        init(_ kind: Kind, _ range: Range<Int>) { self.kind = kind; self.range = range }
        func member(_ key: String) -> Node? { members.first { $0.key == key }?.value }
    }

    /// The text with `path` set to `json` (compact JSON, which is laid out to fit), adding the member, and any
    /// objects on the way to it, if they aren't there.
    static func setting(_ path: [String], to json: Data, in text: String) throws -> String {
        let bytes = Array(text.utf8)
        var parser = Parser(bytes)
        let root = try parser.parseDocument()
        guard root.kind == .object, !path.isEmpty else { throw Failure(description: "the file isn't a JSON object") }
        var node = root
        for (depth, key) in path.enumerated() {
            let last = depth == path.count - 1
            if let child = node.member(key), last || child.kind == .object {
                if last {
                    let indent = lineIndent(bytes, at: node.members.first { $0.key == key }!.keyStart)
                    return splice(bytes, child.range, try layout(json, indent: indent))
                }
                node = child
                continue
            }
            // Not there (or not an object on the way): add it here, with the rest of the path inside it.
            let wrapped = wrap(json, in: Array(path[(depth + 1)...]))
            if let existing = node.members.first(where: { $0.key == key }) {
                return splice(bytes, existing.value.range, try layout(wrapped, indent: lineIndent(bytes, at: existing.keyStart)))
            }
            if let lastMember = node.members.last {
                let indent = lineIndent(bytes, at: lastMember.keyStart)
                let insert = ",\n" + String(repeating: " ", count: indent) + "\(quote(key)): " + (try layout(wrapped, indent: indent))
                return splice(bytes, lastMember.value.range.upperBound..<lastMember.value.range.upperBound, insert)
            }
            let indent = lineIndent(bytes, at: node.range.lowerBound)
            let body = "{\n" + String(repeating: " ", count: indent + 2) + "\(quote(key)): "
                + (try layout(wrapped, indent: indent + 2)) + "\n" + String(repeating: " ", count: indent) + "}"
            return splice(bytes, node.range, body)
        }
        throw Failure(description: "nothing to set")
    }

    /// The scalar at `path` as text (a number or a string's contents), or nil.
    static func value(at path: [String], in text: String) throws -> String? {
        let bytes = Array(text.utf8)
        var parser = Parser(bytes)
        var node: Node? = try parser.parseDocument()
        for key in path { node = node?.member(key) }
        guard let node, node.kind == .scalar else { return nil }
        return String(decoding: bytes[node.range], as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }

    /// The array of objects at `path`, or nil.
    static func array(at path: [String], in text: String) throws -> [[String: Any]]? {
        var v: Any? = try JSONSerialization.jsonObject(with: Data(text.utf8))
        for key in path { v = (v as? [String: Any])?[key] }
        return v as? [[String: Any]]
    }

    /// `json` inside objects named by `path`, keeping its own key order (the wrapping goes round its text).
    private static func wrap(_ json: Data, in path: [String]) -> Data {
        var text = String(decoding: json, as: UTF8.self)
        for k in path.reversed() { text = "{\(quote(k)):\(text)}" }
        return Data(text.utf8)
    }

    private static func quote(_ s: String) -> String {
        String(decoding: (try? JSONSerialization.data(withJSONObject: [s], options: [.withoutEscapingSlashes])) ?? Data("[\"\"]".utf8), as: UTF8.self)
            .dropFirst().dropLast().description
    }

    private static func splice(_ bytes: [UInt8], _ range: Range<Int>, _ text: String) -> String {
        String(decoding: bytes[..<range.lowerBound], as: UTF8.self) + text + String(decoding: bytes[range.upperBound...], as: UTF8.self)
    }

    /// The spaces at the start of the line holding offset `at`.
    private static func lineIndent(_ bytes: [UInt8], at: Int) -> Int {
        var start = at
        while start > 0, bytes[start - 1] != 0x0A { start -= 1 }
        var n = 0
        while start + n < bytes.count, bytes[start + n] == 0x20 { n += 1 }
        return n
    }

    /// Compact JSON laid out like the status file: an object or array on one line when it's short, otherwise one
    /// member per line, two spaces deeper than the line it's on.
    static func layout(_ json: Data, indent: Int) throws -> String {
        let bytes = Array(json)
        var parser = Parser(bytes)
        let root = try parser.parseDocument()
        func text(_ n: Node) -> String { String(decoding: bytes[n.range], as: UTF8.self) }
        func oneLine(_ n: Node) -> String {
            switch n.kind {
            case .scalar: return text(n)
            case .array: return n.items.isEmpty ? "[]" : "[" + n.items.map(oneLine).joined(separator: ", ") + "]"
            case .object: return n.members.isEmpty ? "{}" : "{ " + n.members.map { "\(quote($0.key)): \(oneLine($0.value))" }.joined(separator: ", ") + " }"
            }
        }
        func render(_ n: Node, _ indent: Int) -> String {
            let flat = oneLine(n)
            if n.kind == .scalar || indent + flat.count <= 100 { return flat }
            let pad = String(repeating: " ", count: indent + 2), end = String(repeating: " ", count: indent)
            switch n.kind {
            case .array: return "[\n" + n.items.map { pad + render($0, indent + 2) }.joined(separator: ",\n") + "\n" + end + "]"
            case .object: return "{\n" + n.members.map { pad + "\(quote($0.key)): " + render($0.value, indent + 2) }.joined(separator: ",\n") + "\n" + end + "}"
            case .scalar: return flat
            }
        }
        return render(root, indent)
    }

    /// Just enough JSON to find where things are: strict about structure, and scalars kept as written.
    struct Parser {
        let b: [UInt8]
        var i = 0
        init(_ b: [UInt8]) { self.b = b }

        mutating func parseDocument() throws -> Node {
            let n = try parseValue()
            skip()
            guard i == b.count else { throw Failure(description: "unexpected text after the JSON at byte \(i)") }
            return n
        }

        mutating func skip() { while i < b.count, [0x20, 0x0A, 0x0D, 0x09].contains(b[i]) { i += 1 } }

        mutating func parseValue() throws -> Node {
            skip()
            guard i < b.count else { throw Failure(description: "the JSON ends early") }
            switch b[i] {
            case UInt8(ascii: "{"):
                let n = Node(.object, i..<i)
                i += 1
                skip()
                if i < b.count, b[i] == UInt8(ascii: "}") { i += 1; n.range = n.range.lowerBound..<i; return n }
                while true {
                    skip()
                    let keyStart = i
                    let key = try parseString()
                    skip()
                    guard i < b.count, b[i] == UInt8(ascii: ":") else { throw Failure(description: "expected : at byte \(i)") }
                    i += 1
                    n.members.append((key, keyStart, try parseValue()))
                    skip()
                    guard i < b.count else { throw Failure(description: "an object isn't closed") }
                    if b[i] == UInt8(ascii: ",") { i += 1; continue }
                    guard b[i] == UInt8(ascii: "}") else { throw Failure(description: "expected , or } at byte \(i)") }
                    i += 1
                    n.range = n.range.lowerBound..<i
                    return n
                }
            case UInt8(ascii: "["):
                let n = Node(.array, i..<i)
                i += 1
                skip()
                if i < b.count, b[i] == UInt8(ascii: "]") { i += 1; n.range = n.range.lowerBound..<i; return n }
                while true {
                    n.items.append(try parseValue())
                    skip()
                    guard i < b.count else { throw Failure(description: "an array isn't closed") }
                    if b[i] == UInt8(ascii: ",") { i += 1; continue }
                    guard b[i] == UInt8(ascii: "]") else { throw Failure(description: "expected , or ] at byte \(i)") }
                    i += 1
                    n.range = n.range.lowerBound..<i
                    return n
                }
            case UInt8(ascii: "\""):
                let start = i
                _ = try parseString()
                return Node(.scalar, start..<i)
            default:
                let start = i
                while i < b.count, !",}] \n\r\t".utf8.contains(b[i]) { i += 1 }
                guard i > start else { throw Failure(description: "expected a value at byte \(i)") }
                return Node(.scalar, start..<i)
            }
        }

        mutating func parseString() throws -> String {
            guard i < b.count, b[i] == UInt8(ascii: "\"") else { throw Failure(description: "expected a string at byte \(i)") }
            let start = i
            i += 1
            while i < b.count, b[i] != UInt8(ascii: "\"") { i += b[i] == UInt8(ascii: "\\") ? 2 : 1 }
            guard i < b.count else { throw Failure(description: "a string isn't closed") }
            i += 1
            let raw = Data(b[start..<i])
            return (try? JSONSerialization.jsonObject(with: raw, options: .fragmentsAllowed) as? String) ?? ""
        }
    }
}
