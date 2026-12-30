import Foundation
import XCTest
@testable import BikarCore

/// The engine names no map and no place: only the engine is code, every map (London's and Velora's included) is data,
/// and nothing in the engine is there for one map only.
///
/// This reads the engine's Swift source (the folders in `engine`: all of the app's, the server's, Bikar Models' and every
/// package's) and fails if a file's name, or an identifier in its code (a type, a function, a variable: comments and
/// string literals aren't code), contains the name of a map or a place: London, Velora, Thames, Piccadilly, a village, a
/// landmark. The names come from the maps themselves
/// (`MapLibrary`'s ids and names, Velora's regions, villages and streets, London's and Richmond Park's landmarks and
/// streets), less the ordinary words among them (a harbour, a saddle, a terrace), so a new map's names are caught
/// too.
///
/// A string literal that is a built-in map's or route's id (`"london"`, `"lakeside"`: `ids`) is caught too: code that
/// asks for one map by name. Such choices are the packs' index's (maps.json: the calendar's home maps, the map screen's
/// worlds).
///
/// There's no allow-list, and there mustn't be one: no engine file may name a place, whatever the reason.
final class EngineNamesNoPlaceTests: XCTestCase {
    /// The engine's source, from the repository's root: all of the app's Swift (its screens too), the server's, Bikar
    /// Models', and every package's sources (`Packages/*/Sources`, so a new package is read too). Not read: the tests,
    /// and the map tools, which name their maps by design (London's and Velora's, in Content/tools, beside the packs'
    /// map.json they write), and the bake tools in BikarTests.
    static var engine: [String] {
        let packages = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Packages").path)) ?? []
        return ["Bikar", "Monitor", "Tools/ModelViewer"] + packages.sorted().map { "Packages/\($0)/Sources" }
            .filter { FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path) }
    }

    /// Ordinary words that are also maps' or places' names (or words in them): the engine uses them in their plain
    /// sense (a harbour crane, a bike's saddle, a neon sign, a road's terrace), so they aren't caught. The places are
    /// caught by their other names (Velora, Thames, Lakeside…).
    static let ordinary: Set<String> = [
        // Route ids and words in maps' names.
        "eight", "harbour", "highway", "neon", "islands", "tour", "saddle", "orchard", "orchards", "terrace", "summits", "corona",
        "figure", "of", "the", "and", "to", "loop", "circuit", "common", "park", "grand", "desert", "rim", "three", "two", "sea",
        "shore", "docks", "mars", "warp", "cima", "col", "du", "di", "del", "isola", "regent",
        // Words in the island's regions, villages and streets.
        "quarter", "south", "east", "north", "west", "alps", "lake", "vineyard", "hills", "hill", "flats", "city", "alpine",
        "valley", "glacier", "shoulder", "porto", "san", "boathouse", "cala", "marina", "pian", "ponte", "passerella",
        "lungomare", "salita", "lighthouse", "pulse", "volt", "grid", "crater", "dune", "foothill", "quay", "quayside",
        "promenade", "seafront", "market", "mill", "vine", "leaf", "salt", "dark", "ridge", "spur", "headland", "mesa",
        "track", "climb", "drag", "rise", "sprint", "approach", "causeway", "cedars", "cresta", "tunnel", "crane", "zoo",
        // Words in London's streets and landmarks.
        "road", "street", "lane", "avenue", "boulevard", "drive", "walk", "place", "square", "circus", "circle", "row",
        "gardens", "gate", "bridge", "embankment", "arcade", "arch", "palace", "memorial", "power", "station", "us",
        "embassy", "abbey", "eye", "house", "column", "pagoda", "peace", "guards", "horse", "royal", "hall", "marble",
        "lights", "central", "mosque", "bt", "tower", "big", "ben", "deer", "first", "second", "third", "great", "outer",
        "cross", "carriage", "constitution", "exhibition", "consort", "gore", "pavement", "queen", "queens", "prince",
        "duke", "george", "wales", "nine", "roundabout", "dock", "side", "amp", "strand",
        // A park's tennis and basketball courts (the Royal Courts of Justice is caught by its whole name, royalCourts).
        "courts",
        // The shine of cloth (Sheen Cross is caught by its whole name, sheenCross: `extra`).
        "sheen",
        // The City Loop's landmarks: a river's bank, a building, the network's key exchange. The landmarks are caught
        // by their whole names (bankOfEngland, lloydsBuilding, leadenhallBuilding, royalExchange).
        "bank", "building", "exchange",
        // Words in Jezero's roads (Delta Top, Delta Front, Jezero Floor, Landing Road, Rim Descent), in their plain
        // sense everywhere in the engine (a bar's top, a camera's front, a building's floor, a landing, a descent, a
        // change). Jezero, Kodiak, Neretva, Belva and Séítah are caught.
        "top", "front", "floor", "landing", "descent", "delta",
        // Words in their plain sense that are also a route's id: a grand tour is a ride through more than one country
        // (the Grand Tourist badge, saved with the ride as `isGrandTour`), whichever map it's on.
        "grandtour",
    ]

    /// Names to catch beyond those the maps give: a few more places' names, and the landmarks' short names.
    static let extra: Set<String> = ["sheencross", "london", "velora", "richmond", "thames", "piccadilly", "westminster", "serpentine", "lakeside", "nelson"]

    /// Folded to lower-case letters and digits ("Col du Géant" → "coldugeant").
    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// A name's words, folded ("Regent's Park" → regent, park; "buckinghamPalace" → buckingham, palace).
    static func words(_ s: String) -> [String] {
        var out: [String] = [], cur = ""
        let chars = Array(s.replacingOccurrences(of: "'s", with: "").replacingOccurrences(of: "’s", with: ""))
        for (i, ch) in chars.enumerated() {
            if !(ch.isLetter || ch.isNumber) {
                if !cur.isEmpty { out.append(cur); cur = "" }
                continue
            }
            // A new word at a capital after a small letter or a digit, or before a small letter after capitals (URLSession).
            if ch.isUppercase, !cur.isEmpty {
                let prev = chars[i - 1]
                let next = i + 1 < chars.count ? chars[i + 1] : " "
                if prev.isLowercase || prev.isNumber || (prev.isUppercase && next.isLowercase) { out.append(cur); cur = "" }
            } else if ch.isNumber != (cur.last?.isNumber ?? ch.isNumber), !cur.isEmpty {
                out.append(cur); cur = ""
            }
            cur.append(ch)
        }
        if !cur.isEmpty { out.append(cur) }
        return out.map(fold).filter { !$0.isEmpty }
    }

    /// Every map's and place's name the test looks for.
    static let names: Set<String> = {
        var places: [String] = []
        var whole: [String] = []
        for d in MapLibrary.all {
            whole.append(d.id)
            places.append(d.name)
            places += d.streets.map(\.name)
            places += d.legs.compactMap(\.name)
        }
        // The packs' worlds: their regions, villages, lakes and rivers, and their landmarks' kinds.
        for p in BuiltInPacks.packs {
            let w = p.file.world
            places += w.regions.map(\.name) + w.villages.map(\.name) + w.rivers.compactMap(\.name) + (w.terrain?.lakes ?? []).compactMap(\.name)
        }
        let kinds = BuiltInPacks.packs.flatMap { $0.file.world.landmarks.map(\.kind) }
        let generic: Set<String> = ["parkgate", "deer"]
        for k in kinds where !generic.contains(fold(k)) {
            whole.append(k)
            places.append(k)
        }
        var out = extra
        for w in whole.map(fold) where !ordinary.contains(w) { out.insert(w) }
        for p in places { for w in words(p) where w.count > 2 && !ordinary.contains(w) && !w.allSatisfy(\.isNumber) { out.insert(w) } }
        return out
    }()

    /// The built-in maps' ids and their routes' (`MapLibrary`'s, the packs' names), less the ordinary words among them: a
    /// string in engine code that is one of these (`"london"`, `"lakeside"`) asks for that map, so it's caught too.
    static let ids: Set<String> = {
        Set(MapLibrary.all.map(\.id) + BuiltInPacks.index.packs).subtracting(ordinary)
    }()

    /// The repository's root, from this file's place in it.
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The source with its comments and string literals blanked out (a string's interpolations go with it).
    static func code(_ src: String) -> String {
        var strings: [String] = []
        return code(src, strings: &strings)
    }

    /// The same, and each string literal's text (as written, escapes and all) in `strings`.
    static func code(_ src: String, strings: inout [String]) -> String {
        let s = Array(src.unicodeScalars)
        var out = String.UnicodeScalarView()
        var i = 0
        func at(_ k: Int, _ t: String) -> Bool {
            let u = Array(t.unicodeScalars)
            guard k + u.count <= s.count else { return false }
            for j in u.indices where s[k + j] != u[j] { return false }
            return true
        }
        while i < s.count {
            if at(i, "//") {
                while i < s.count && s[i] != "\n" { i += 1 }
                continue
            }
            if at(i, "/*") {
                var depth = 0
                while i < s.count {
                    if at(i, "/*") { depth += 1; i += 2 } else if at(i, "*/") { depth -= 1; i += 2 } else { i += 1 }
                    if depth == 0 { break }
                }
                out.append(" ")
                continue
            }
            // A string: "…", """…""", and raw ones with #s.
            var k = i, hashes = 0
            while k < s.count && s[k] == "#" { hashes += 1; k += 1 }
            if k < s.count && s[k] == "\"" {
                let triple = at(k, "\"\"\"")
                let close = (triple ? "\"\"\"" : "\"") + String(repeating: "#", count: hashes)
                i = k + (triple ? 3 : 1)
                let begin = i
                var end = s.count
                while i < s.count {
                    if hashes == 0 && s[i] == "\\" { i += 2; continue }
                    if at(i, close) { end = i; i += close.unicodeScalars.count; break }
                    i += 1
                }
                var text = String.UnicodeScalarView()
                text.append(contentsOf: s[begin..<min(max(end, begin), s.count)])
                strings.append(String(text))
                out.append(contentsOf: " \"\" ".unicodeScalars)
                continue
            }
            out.append(s[i])
            i += 1
        }
        return String(out)
    }

    /// The names in an identifier's (or a file name's) words: any run of its words that spells one ("hydeParkGate"
    /// has "hydepark").
    static func found(in identifier: String) -> Set<String> {
        let w = words(identifier)
        var out = Set<String>()
        for a in w.indices {
            var run = ""
            for b in a..<w.count {
                run += w[b]
                if names.contains(run) { out.insert(run) }
            }
        }
        return out
    }

    /// What each engine file names: the place's name and where (its file name, the identifiers, or a string that is a
    /// built-in map's or route's id).
    static func scan() throws -> [String: [String: Set<String>]] {
        var result: [String: [String: Set<String>]] = [:]
        let fm = FileManager.default
        for folder in engine {
            let dir = root.appendingPathComponent(folder)
            guard let walk = fm.enumerator(at: dir, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in walk where url.pathExtension == "swift" {
                let rel = String(url.path.dropFirst(root.path.count + 1))
                var hits: [String: Set<String>] = [:]
                for n in found(in: url.deletingPathExtension().lastPathComponent) { hits[n, default: []].insert("its file name") }
                let src = try String(contentsOf: url, encoding: .utf8)
                var ident = ""
                func flush() {
                    if !ident.isEmpty, let first = ident.unicodeScalars.first, !CharacterSet.decimalDigits.contains(first) {
                        for n in found(in: ident) { hits[n, default: []].insert(ident) }
                    }
                    ident = ""
                }
                var strings: [String] = []
                for ch in code(src, strings: &strings) {
                    if ch.isLetter || ch.isNumber || ch == "_" { ident.append(ch) } else { flush() }
                }
                flush()
                for t in strings where ids.contains(t) { hits[t, default: []].insert("\"\(t)\"") }
                if !hits.isEmpty { result[rel] = hits }
            }
        }
        return result
    }

    func testTheEngineNamesNoMapOrPlace() throws {
        XCTAssertTrue(FileManager.default.fileExists(atPath: Self.root.appendingPathComponent("Packages/BikarEngine/Sources/BikarEngine/Ride3D").path),
                      "can't find the engine's source from \(Self.root.path)")
        for n in ["london", "velora", "thames", "piccadilly", "westminster", "serpentine", "lakeside", "trefoil", "geant", "buckingham", "sheencross"] {
            XCTAssertTrue(Self.names.contains(n), "\(n) isn't among the names looked for")
        }
        for n in ["eight", "height", "saddle", "harbour", "neon", "mars", "road", "bridge"] {
            XCTAssertFalse(Self.names.contains(n), "\(n) is an ordinary word")
        }
        let hits = try Self.scan()
        if ProcessInfo.processInfo.environment["BIKAR_NAMES_DUMP"] != nil {
            for (file, names) in hits.sorted(by: { $0.key < $1.key }) {
                print("[names-dump] \(file): " + names.sorted { $0.key < $1.key }.map { "\($0.key) (\($0.value.sorted().joined(separator: ", ")))" }.joined(separator: "; "))
            }
        }
        for (file, names) in hits.sorted(by: { $0.key < $1.key }) {
            let what = names.sorted { $0.key < $1.key }.map { "\($0.key) (\($0.value.sorted().prefix(4).joined(separator: ", ")))" }.joined(separator: "; ")
            XCTFail("""
                \(file) names a map or a place: \(what). The engine is only code every map can use: make this a generic \
                feature that takes what it needs from the map's data (its .bikarwad folder: models, props, scenes, theme), \
                and keep the place's names in that data (AGENTS.md, "Bikar's own maps"). There's \
                no allow-list to put it on, and there won't be one.
                """)
        }
        XCTAssertTrue(Self.ids.isSuperset(of: ["london", "lakeside", "velora", "richmond", "geant"]))
        XCTAssertFalse(Self.ids.contains("city"), "a city is an ordinary word (London's City course's id is one)")
        print("[engine-names] \(Self.names.count) names and \(Self.ids.count) maps' ids looked for; \(hits.count) engine files name one")
    }

    /// The scanner itself: code only, whole words, runs of words.
    func testTheScannerReadsCodeNotCommentsOrStrings() {
        let src = """
        // London's own
        let x = "Velora \\(londonThing)"
        /* thames /* nested */ westminster */
        func buildHydeParkGate() { weight += height }
        let raw = #"piccadilly \\"#
        """
        var strings: [String] = []
        let code = Self.code(src, strings: &strings)
        XCTAssertEqual(strings, ["Velora \\(londonThing)", "piccadilly \\"])
        XCTAssertFalse(code.lowercased().contains("london"))
        XCTAssertFalse(code.lowercased().contains("velora"))
        XCTAssertFalse(code.lowercased().contains("thames"))
        XCTAssertFalse(code.lowercased().contains("westminster"))
        XCTAssertFalse(code.lowercased().contains("piccadilly"))
        XCTAssertTrue(code.contains("buildHydeParkGate"))
        XCTAssertTrue(Self.found(in: "buildHydeParkGate").contains("hydepark"))
        XCTAssertEqual(Self.found(in: "weightHeight"), [])
        XCTAssertEqual(Self.words("VeloraLifeV2"), ["velora", "life", "v", "2"])
        XCTAssertEqual(Self.words("URLSession"), ["url", "session"])
    }
}
