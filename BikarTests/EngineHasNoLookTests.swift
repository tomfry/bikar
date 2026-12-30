import Foundation
import XCTest

/// The engine draws no look of its own: every model, texture, colour and material Bikar shows is data, in
/// `Content/Base` or a map's folder, and the engine is only the code that reads it. This is the guard that keeps look
/// out of the engine.
///
/// It reads the engine's Swift (the folders in `engine`: all of the app's, its screens too, the monitor's, Bikar
/// Models' and every package's sources; not the tests, the bake tools or a map's own `tools/`) and counts, file by
/// file, three kinds of look:
///
/// - **colours**: a six-digit hex literal (`0x2C78E0`, however it's used: `UIColor(hex:)`, `Atmosphere.lin(…)`, a
///   table); a colour made of number literals (`UIColor(red: 0.2, …)`, `Color(white: 0.5)`, `CGColor(gray: …)`); and,
///   inside a string (the shaders are strings), a `float3(…)` or `half3(…)` of one or three number literals that
///   aren't all 0 and 1 (`float3(0.8)`, `float3(1.0, 0.94, 0.82)`);
/// - **pictures**: drawing one (`UIGraphicsImageRenderer`, `UIGraphicsBeginImageContext`, `CGContext(`,
///   `CGGradient(`, `UIBezierPath`, a `draw(in:)`, `draw(at:)` or `draw(with:)`, a texture's `replace(region:)`);
/// - **shapes**: geometry built in code (`MeshData`'s `.box(`, `.prism(`, `.frustum(`, `.panel(`, `.beam(`,
///   `.gable(`, and SceneKit's `SCNBox(`, `SCNCylinder(`, `SCNSphere(`, `SCNCone(`, `SCNTube(`, `SCNTorus(`,
///   `SCNCapsule(`, `SCNPyramid(`, `SCNPlane(`, `SCNText(`).
///
/// Comments don't count. `Fixtures/look-allowance.json` holds each file's allowance, one line per file so changes made
/// at once don't clash. It may only go down: the test fails when a file has more than its allowance, when a file not
/// on the list has any, and when an allowance is more than the file's count (so a change that takes look out lowers
/// it). Only the compositors and the generators are meant to stay on it.
///
/// To lower the allowances to today's counts after taking look out (it never raises one or adds a file):
///
///     TEST_RUNNER_BIKAR_LOOK_ALLOWANCE=lower xcodebuild test … -only-testing:BikarTests/EngineHasNoLookTests
///
/// `TEST_RUNNER_BIKAR_LOOK_DUMP=1` prints every hit, file by file.
final class EngineHasNoLookTests: XCTestCase {
    enum Kind: String, CaseIterable { case colours, pictures, shapes }

    /// One thing counted: its kind, its line and the text that matched.
    struct Hit { let kind: Kind; let line: Int; let text: String }

    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    static let allowanceFile = root.appendingPathComponent("BikarTests/Fixtures/look-allowance.json")

    /// The engine's source, as `EngineNamesNoPlaceTests` reads it, less the folders of data in the app (a map's own
    /// `tools/` under `Resources`, which draw its pictures by design).
    static var engine: [String] {
        let packages = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Packages").path)) ?? []
        return ["Bikar", "Monitor", "Tools/ModelViewer"] + packages.sorted().map { "Packages/\($0)/Sources" }
            .filter { FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path) }
    }

    // MARK: Reading the source

    /// Two views of a source, each the same length as it with its line breaks kept (so a match's line is its line):
    /// the code, with comments and string literals blanked; and the strings, with everything but their text blanked.
    static func views(_ src: String) -> (code: String, strings: String) {
        let s = Array(src.unicodeScalars)
        var code = String.UnicodeScalarView(), strings = String.UnicodeScalarView()
        func keep(_ c: Unicode.Scalar, inString: Bool) {
            let blank: Unicode.Scalar = c == "\n" ? "\n" : " "
            code.append(inString ? blank : c)
            strings.append(inString ? c : blank)
        }
        func blank(_ c: Unicode.Scalar) { keep(c == "\n" ? "\n" : " ", inString: false) }
        func at(_ k: Int, _ t: String) -> Bool {
            let u = Array(t.unicodeScalars)
            guard k + u.count <= s.count else { return false }
            for j in u.indices where s[k + j] != u[j] { return false }
            return true
        }
        var i = 0
        while i < s.count {
            if at(i, "//") {
                while i < s.count && s[i] != "\n" { blank(s[i]); i += 1 }
                continue
            }
            if at(i, "/*") {
                var depth = 0
                while i < s.count {
                    if at(i, "/*") { depth += 1; blank(s[i]); blank(s[i + 1]); i += 2 } else if at(i, "*/") {
                        depth -= 1; blank(s[i]); blank(s[i + 1]); i += 2
                    } else { blank(s[i]); i += 1 }
                    if depth == 0 { break }
                }
                continue
            }
            // A string: "…", """…""", and raw ones with #s. Its quotes stay in the code; its text goes to the strings.
            var k = i, hashes = 0
            while k < s.count && s[k] == "#" { hashes += 1; k += 1 }
            if k < s.count && s[k] == "\"" {
                let triple = at(k, "\"\"\"")
                let close = (triple ? "\"\"\"" : "\"") + String(repeating: "#", count: hashes)
                while i < k + (triple ? 3 : 1) { keep(s[i], inString: false); i += 1 }
                while i < s.count {
                    if hashes == 0 && s[i] == "\\" && i + 1 < s.count { keep(s[i], inString: true); keep(s[i + 1], inString: true); i += 2; continue }
                    if at(i, close) {
                        for _ in close.unicodeScalars { keep(s[i], inString: false); i += 1 }
                        break
                    }
                    keep(s[i], inString: true)
                    i += 1
                }
                continue
            }
            keep(s[i], inString: false)
            i += 1
        }
        return (String(code), String(strings))
    }

    /// A number literal, in Swift or in a shader.
    static let number = #"-?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?"#
    static let literalColour: String = #"\b(?:UI|NS|CG)?Colou?r\(\s*(?:red|white|gray|hue|displayP3Red)\s*:\s*"# + number + #"\s*[,)]"#
    static let shaderColour: String = #"\b(?:float|half)3\(\s*"# + number + #"\s*(?:,\s*"# + number + #"\s*,\s*"# + number + #"\s*)?\)"#

    /// What's counted: its kind, whether it's looked for in the strings (the shaders) rather than the code, and how.
    static let patterns: [(kind: Kind, inStrings: Bool, re: NSRegularExpression)] = {
        let list: [(Kind, Bool, String)] = [
            (.colours, false, #"\b0x[0-9A-Fa-f]{6}\b"#),
            (.colours, false, literalColour),
            (.colours, true, shaderColour),
            (.pictures, false, #"\bUIGraphicsImageRenderer\b|\bUIGraphicsBeginImageContext|\bCGContext\(|\bCGGradient\(|\bUIBezierPath\b"#),
            (.pictures, false, #"\bdraw\((?:in|at|with):|\.replace\(region:"#),
            (.shapes, false, #"\.(?:box|prism|frustum|panel|beam|gable)\((?!of:|holding:)"#),
            (.shapes, false, #"\bSCN(?:Box|Cylinder|Sphere|Cone|Tube|Torus|Capsule|Pyramid|Plane|Text)\("#),
        ]
        return list.map { (kind: $0.0, inStrings: $0.1, re: try! NSRegularExpression(pattern: $0.2)) }
    }()

    /// A shader's `float3` of literals that are all 0 and 1 is black, white or an axis, not a look.
    static func plain(_ match: String) -> Bool {
        let inside = match.drop { $0 != "(" }.dropFirst().dropLast()
        return inside.split(separator: ",").allSatisfy { Double($0.trimmingCharacters(in: .whitespaces)).map { $0 == 0 || $0 == 1 } ?? false }
    }

    /// The look in one file's source.
    static func hits(in src: String) -> [Hit] {
        let (code, strings) = views(src)
        var out: [Hit] = []
        for (kind, inStrings, re) in patterns {
            let text = inStrings ? strings : code
            let ns = text as NSString
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let found = ns.substring(with: m.range)
                if inStrings && plain(found) { continue }
                let line = ns.substring(to: m.range.location).reduce(1) { $0 + ($1 == "\n" ? 1 : 0) }
                out.append(Hit(kind: kind, line: line, text: found))
            }
        }
        return out
    }

    /// Every engine file's look, by its path from the repository's root.
    static func scan() throws -> [String: [Hit]] {
        var result: [String: [Hit]] = [:]
        for folder in engine {
            guard let walk = FileManager.default.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in walk where url.pathExtension == "swift" {
                // A checkout under /tmp: #filePath says /tmp/…, the enumerator /private/tmp/…, so trim whichever it is.
                let base = url.path.hasPrefix("/private" + root.path + "/") ? "/private" + root.path : root.path
                let rel = String(url.path.dropFirst(base.count + 1))
                if rel.contains("/Resources/") { continue }
                let found = hits(in: try String(contentsOf: url, encoding: .utf8))
                if !found.isEmpty { result[rel] = found }
            }
        }
        return result
    }

    // MARK: The allowance

    static func readAllowance() throws -> [String: [String: Int]] {
        let data = try Data(contentsOf: allowanceFile)
        return try JSONSerialization.jsonObject(with: data) as? [String: [String: Int]] ?? [:]
    }

    /// One line per file, sorted, the kinds a file has none of left out.
    static func write(_ allowance: [String: [String: Int]]) throws {
        let lines = allowance.keys.sorted().compactMap { file -> String? in
            let kinds = Kind.allCases.compactMap { k in allowance[file]?[k.rawValue].flatMap { $0 > 0 ? "\"\(k.rawValue)\": \($0)" : nil } }
            return kinds.isEmpty ? nil : "  \"\(file)\": { \(kinds.joined(separator: ", ")) }"
        }
        try Data(("{\n" + lines.joined(separator: ",\n") + "\n}\n").utf8).write(to: allowanceFile)
    }

    func testTheEngineHoldsNoMoreLookThanItsAllowance() throws {
        XCTAssertTrue(FileManager.default.fileExists(atPath: Self.root.appendingPathComponent("Packages/BikarEngine/Sources/BikarEngine/Ride3D").path),
                      "can't find the engine's source from \(Self.root.path)")
        let found = try Self.scan()
        let counts = found.mapValues { hits in Dictionary(grouping: hits, by: \.kind.rawValue).mapValues(\.count) }
        let env = ProcessInfo.processInfo.environment
        if env["BIKAR_LOOK_DUMP"] != nil {
            for (file, hits) in found.sorted(by: { $0.key < $1.key }) {
                for h in hits { print("[look-dump] \(file):\(h.line) \(h.kind.rawValue) \(h.text)") }
            }
        }
        // The first allowance is today's counts; after that, writing it only ever lowers it.
        if env["BIKAR_LOOK_ALLOWANCE"] == "lower" {
            if FileManager.default.fileExists(atPath: Self.allowanceFile.path) {
                var lowered = try Self.readAllowance()
                for (file, kinds) in lowered {
                    for (k, may) in kinds { lowered[file]?[k] = min(may, counts[file]?[k] ?? 0) }
                }
                try Self.write(lowered)
            } else {
                try Self.write(counts)
            }
        }
        let allowance = try Self.readAllowance()
        for file in Set(counts.keys).union(allowance.keys).sorted() {
            for kind in Kind.allCases {
                let have = counts[file]?[kind.rawValue] ?? 0, may = allowance[file]?[kind.rawValue] ?? 0
                if have > may {
                    let where_ = (found[file] ?? []).filter { $0.kind == kind }.prefix(6).map { "line \($0.line): \($0.text)" }.joined(separator: "; ")
                    XCTFail("""
                        \(file) has \(have) \(kind.rawValue) of look, and is allowed \(may) (\(where_)). Bikar's look is data: \
                        a colour or a number in Content/Base (theme.json, materials.json), a picture in its textures/, \
                        a model in its models/ (AGENTS.md, "What `base:` means"). The allowance only goes down.
                        """)
                } else if have < may {
                    XCTFail("\(file) has \(have) \(kind.rawValue) of look, and its allowance is \(may): lower it to \(have) in BikarTests/Fixtures/look-allowance.json (TEST_RUNNER_BIKAR_LOOK_ALLOWANCE=lower does it).")
                }
            }
        }
        let total = Kind.allCases.map { k in "\(counts.values.reduce(0) { $0 + ($1[k.rawValue] ?? 0) }) \(k.rawValue)" }
        print("[look-guard] \(counts.count) engine files hold look: \(total.joined(separator: ", "))")
    }

    /// The scanner itself: comments don't count, strings count only as shaders, a shader's black and white don't count.
    func testTheScannerReadsCodeAndShadersNotComments() {
        let src = """
        // let x = UIColor(hex: 0x112233)
        let a = UIColor(hex: 0x2C78E0) /* 0xABCDEF */
        let b = Color(red: 0.2, green: 0.3, blue: 0.4), c = UIColor(white: 0.5, alpha: 1), d = UIColor(red: r, green: g, blue: b)
        let shader = \"""
            float3 tint = float3(0.6, 0.66, 0.46); float3 line = float3(0.8); float3 up = float3(0, 1, 0); float3 v = float3(x, 0.2, 1);
        \"""
        let img = UIGraphicsImageRenderer(size: s).image { _ in text.draw(in: r); UIBezierPath(rect: r).fill() }
        m.box(p, s, 0); m.panel(a, b, c, d, 0); let n = SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0); Self.box(of: d)
        let note = "0x445566 isn't code"
        """
        let hits = Self.hits(in: src)
        func count(_ k: Kind) -> Int { hits.filter { $0.kind == k }.count }
        XCTAssertEqual(hits.filter { $0.kind == .colours }.map(\.text).sorted(),
                       ["0x2C78E0", "Color(red: 0.2,", "UIColor(white: 0.5,", "float3(0.6, 0.66, 0.46)", "float3(0.8)"].sorted())
        XCTAssertEqual(count(.pictures), 3, hits.filter { $0.kind == .pictures }.map(\.text).joined(separator: ", "))
        XCTAssertEqual(count(.shapes), 3, hits.filter { $0.kind == .shapes }.map(\.text).joined(separator: ", "))
        XCTAssertEqual(hits.first { $0.text == "0x2C78E0" }?.line, 2)
        XCTAssertEqual(hits.first { $0.text == "float3(0.8)" }?.line, 5)
    }
}
