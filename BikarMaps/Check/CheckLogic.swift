import Foundation
import BikarCore

// What Check works out from a map's files and its latest check (`MapReport`), with no UI: where each issue is and where
// to fix it, every piece of text a rider could read with the name filter's verdict, every picture, the budgets against
// the limits, and the reviewer's verdict. Made off the main thread (`CheckAnalysis.make`).

// MARK: - Where an issue is

/// Where an issue is: the map's file it's in, and where in that file.
struct IssueLocation: Hashable, Sendable {
    /// The file (`map.json`, `theme.json`, `textures/lava.png`), a folder of them (`models/`), or nil for the whole map.
    var file: String?
    /// Where in that file (`routes[0].legs[5].grade`, `props[3].model`, `zones[2].sky`), or empty.
    var inner: String

    /// The folders a map's files sit in: an issue about one of them as a whole is under its name (`models`).
    static let folders: Set<String> = ["models", "textures", "skins", "scenes", "billboards"]

    /// Reads an issue's path as MapValidation writes it: map.json's own paths bare (`routes[0].legs[5].grade`, `name`),
    /// another file's as its path and then where in it (`theme.json zones[2].sky`), a file alone (`textures/lava.png`),
    /// a folder alone (`models`), or empty for the whole map.
    static func of(_ path: String) -> IssueLocation {
        let p = path.trimmingCharacters(in: .whitespaces)
        if p.isEmpty { return IssueLocation(file: nil, inner: "") }
        if let space = p.firstIndex(of: " ") {
            let head = String(p[..<space]), rest = String(p[p.index(after: space)...]).trimmingCharacters(in: .whitespaces)
            if MapWad.kind(of: head) != nil || head.contains("/") || head.hasSuffix(".json") || head.hasSuffix(".png") || head.hasSuffix(".obj") {
                return IssueLocation(file: head, inner: rest)
            }
            if folders.contains(head) { return IssueLocation(file: head + "/", inner: rest) }
        }
        if MapWad.kind(of: p) != nil || p.hasSuffix(".json") || p.hasSuffix(".png") || p.hasSuffix(".jpg") || p.hasSuffix(".obj") {
            return IssueLocation(file: p, inner: "")
        }
        if folders.contains(p) { return IssueLocation(file: p + "/", inner: "") }
        return IssueLocation(file: MapWad.mapEntry, inner: p)
    }

    /// The heading the Issues list files it under.
    var group: String { file ?? "The whole map" }
}

/// Reads `name[3]` style indexes out of a path: `index(of: "routes", in: "routes[2].legs[4]")` is 2.
func pathIndex(_ key: String, in path: String) -> Int? {
    guard let r = path.range(of: key + "[") else { return nil }
    let digits = path[r.upperBound...].prefix { $0.isNumber }
    return Int(digits)
}

// MARK: - Where to fix it

/// Where "Show" on an issue goes: the mode that fixes it, looking at the right thing.
enum IssueTarget: Equatable, Sendable {
    /// Plan, looking at a route, a spot or a part of the world; `placement` selects one of props.json's.
    case plan(StudioFocus, placement: Int?)
    /// Street View at a place round a route.
    case street(StudioFocus)
    /// Look, with the file (and the part of it) to open.
    case look(StudioFocus)
    /// Ride & Race, for signing.
    case ride
    /// Check's own map details (name, blurb, author, version, licence, credits).
    case details
    /// Check's file browser, with this file selected.
    case files(String)
    /// Nowhere in particular.
    case none

    var title: String {
        switch self {
        case .plan: "Show in Plan"
        case .street: "Show in Street View"
        case .look: "Show in Look"
        case .ride: "Show in Ride & Race"
        case .details: "Edit Details"
        case .files: "Show File"
        case .none: ""
        }
    }

    var symbol: String {
        switch self {
        case .plan: WorkspaceMode.plan.symbol
        case .street: WorkspaceMode.street.symbol
        case .look: WorkspaceMode.look.symbol
        case .ride: WorkspaceMode.ride.symbol
        case .details: "pencil"
        case .files: "doc.text.magnifyingglass"
        case .none: ""
        }
    }

    /// Where an issue is fixed. `file` is the map (to name a route by its id and find a spot); `props` is props.json
    /// read (to find a placement's spot), when it reads.
    static func of(_ issue: MapIssue, file: MapFile?, props: MapProps?) -> IssueTarget {
        let loc = IssueLocation.of(issue.path)
        guard let f = loc.file else { return .none }
        let inner = loc.inner
        switch f {
        case MapWad.mapEntry: return mapTarget(inner, file: file)
        case "theme.json":
            if let z = pathIndex("zones", in: inner) { return .look(StudioFocus(path: "theme.json#zones[\(z)]")) }
            return .look(StudioFocus(path: "theme.json"))
        case "materials.json":
            var name = inner
            for suffix in [".texture", ".color", ".glow", ".build", ".doubleSided", ".roughness", ".metal"] where name.hasSuffix(suffix) {
                name = String(name.dropLast(suffix.count))
            }
            return .look(StudioFocus(path: name.isEmpty ? "materials.json" : "materials.json#\(name)"))
        case "cast.json":
            if let r = pathIndex("riders", in: inner) { return .look(StudioFocus(path: "cast.json#riders[\(r)]")) }
            return .look(StudioFocus(path: "cast.json"))
        case "crowds.json": return .look(StudioFocus(path: "crowds.json"))
        case "props.json":
            guard let i = pathIndex("props", in: inner) else { return .plan(StudioFocus(path: "props.json"), placement: nil) }
            var focus = StudioFocus(path: "props.json")
            if let props, i < props.props.count {
                switch props.props[i].place {
                case .at(let p): focus.point = p
                case .scatter(let s): focus.point = s.centre
                case .along(let a):
                    focus.route = a.route
                    focus.lap = a.from
                }
            }
            return .plan(focus, placement: i)
        case MapWad.signaturesEntry: return .ride
        case HeightGrid.fileName:
            // "…from the road's own height (loop at 40%)": Street View there.
            if let at = roadGap(issue.message) { return .street(StudioFocus(route: at.route, lap: at.lap)) }
            return .files(f)
        case "models/", "textures/", "skins/": return .look(StudioFocus())
        default:
            if f.hasPrefix("models/") || f.hasPrefix("textures/") || f.hasPrefix("skins/") { return .look(StudioFocus(path: f)) }
            if f.hasSuffix("/") { return .files(f) }
            return .files(f)
        }
    }

    /// A route and where round it, from a message that ends "(<route> at <n>%)".
    static func roadGap(_ message: String) -> (route: String, lap: Double)? {
        guard let open = message.range(of: "(", options: .backwards), let close = message.range(of: ")", options: .backwards),
              open.upperBound < close.lowerBound else { return nil }
        let inside = message[open.upperBound..<close.lowerBound]
        guard let at = inside.range(of: " at ") else { return nil }
        let route = String(inside[..<at.lowerBound])
        let pct = inside[at.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: "% "))
        guard MapText.isIdentifier(route), let n = Double(pct) else { return nil }
        return (route, n / 100)
    }

    private static func mapTarget(_ inner: String, file: MapFile?) -> IssueTarget {
        let head = inner.split(separator: ".").first.map(String.init) ?? inner
        switch head {
        case "name", "blurb", "version", "license", "credits", "created", "id": return .details
        case "author":
            return inner.hasPrefix("author.key") ? .ride : .details
        case "format", "requires": return .files(MapWad.mapEntry)
        default: break
        }
        if inner.hasPrefix("routes") {
            var focus = StudioFocus(path: inner)
            guard let i = pathIndex("routes", in: inner), let file, i < file.routes.count else { return .plan(focus, placement: nil) }
            let r = file.routes[i]
            focus.route = r.id
            let total = r.legs.reduce(0) { $0 + $1.length }
            if let k = pathIndex("forks", in: inner), k < r.forks.count {
                focus.lap = r.forks[k].start
            } else if let j = pathIndex("legs", in: inner), j < r.legs.count, total > 0 {
                focus.lap = r.legs[..<j].reduce(0) { $0 + $1.length } / total
            } else if let j = pathIndex("points", in: inner), j < r.points.count {
                focus.point = r.points[j]
            } else if let k = pathIndex("streets", in: inner), k < r.streets.count {
                focus.lap = r.streets[k].start
            } else if let k = pathIndex("wind", in: inner), k < r.wind.count {
                focus.lap = r.wind[k].start
            }
            return .plan(focus, placement: nil)
        }
        if inner.hasPrefix("world") {
            var focus = StudioFocus(path: inner)
            if let w = file?.world { focus.point = worldSpot(inner, w) }
            return .plan(focus, placement: nil)
        }
        return .files(MapWad.mapEntry)
    }

    /// The middle of the part of the world a path names (a region's centre, a lake's middle).
    static func worldSpot(_ inner: String, _ w: MapFile.World) -> SIMD2<Double>? {
        func middle(_ pts: [SIMD2<Double>]) -> SIMD2<Double>? {
            pts.isEmpty ? nil : pts.reduce(.zero, +) / Double(pts.count)
        }
        let t = w.terrain
        if let i = pathIndex("regions", in: inner), i < w.regions.count { return w.regions[i].centre }
        if let i = pathIndex("villages", in: inner), i < w.villages.count { return w.villages[i].centre }
        if let i = pathIndex("landmarks", in: inner), i < w.landmarks.count { return w.landmarks[i].at }
        if let i = pathIndex("rivers", in: inner), i < w.rivers.count { return middle(w.rivers[i].points) }
        if let t {
            if let i = pathIndex("hills", in: inner), i < t.hills.count { return t.hills[i].centre }
            if let i = pathIndex("lakes", in: inner), i < t.lakes.count { return middle(t.lakes[i].points) }
            if let i = pathIndex("coasts", in: inner), i < t.coasts.count { return middle(t.coasts[i]) }
            if let i = pathIndex("islets", in: inner), i < t.islets.count { return t.islets[i].at }
            if let i = pathIndex("rocks", in: inner), i < t.rocks.count { return t.rocks[i].at }
        }
        if let n = w.network {
            if let i = pathIndex("nodes", in: inner), i < n.nodes.count { return n.nodes[i].at }
            if let i = pathIndex("roads", in: inner), i < n.roads.count, let p = n.roads[i].points.first { return SIMD2(p.x, p.y) }
        }
        if inner.hasPrefix("world.box") { return w.box.origin + SIMD2(w.box.size, w.box.size) / 2 }
        return nil
    }
}

// MARK: - Text

/// One piece of text in a map that a rider could read, and the name filter's verdict on it.
struct ReviewText: Identifiable, Hashable, Sendable {
    /// What kind of text it is: which rules it's held to.
    enum Kind: String, Sendable {
        /// The map's, a route's or a skin's name: 2–40 characters.
        case title
        /// A climb, sprint, street, region, lake, sign: 1–48 characters.
        case label
        /// A blurb: up to 600 characters of sentences.
        case blurb
        /// Licence and credits.
        case credits
        /// A rider's name (the author's, a bot's): the rider-name rules.
        case riderName
        /// A bot's bio: up to 200 characters.
        case bio
        /// A bot's line: up to 140 characters, with `{user}`-style placeholders.
        case line
        /// Anything else a rider reads: only the filter.
        case other
        /// A value a rider never reads (an id, a model's, a file's or a symbol's name): shown only if it has a word the
        /// filter refuses. Its own book checks what it may be, so "lava.png" or "mountain.2.fill" isn't taken for a link.
        case data
    }

    /// The name filter's verdict: whether it passes, the filter refuses it (a word, a link), or it breaks a rule of
    /// its kind (too long, characters that aren't allowed) though the filter passes it.
    enum Verdict: Hashable, Sendable {
        case passes
        case refused(String)
        case rule(String)

        var passes: Bool { if case .passes = self { true } else { false } }
        var refused: Bool { if case .refused = self { true } else { false } }
        var message: String {
            switch self {
            case .passes: "Passes"
            case .refused(let s), .rule(let s): s
            }
        }
    }

    /// The file it's in.
    var file: String
    /// Where in the file (`routes[0].legs[3].name`), as an issue's path names it.
    var path: String
    /// The heading it's listed under ("The map", "Route: Inferno Run", "Cast: Gorehound 🔥", "Drawn map").
    var group: String
    /// What it is there ("Name", "Climb", "Line: attack").
    var label: String
    var text: String
    var kind: Kind
    var verdict: Verdict

    var id: String { file + " " + path }
    /// Its path as an issue would give it (map.json's bare, another file's after its name).
    var issuePath: String { file == MapWad.mapEntry ? path : "\(file) \(path)" }

    /// The filter's verdict and the rules of `kind`.
    static func verdict(_ s: String, _ kind: Kind) -> Verdict {
        // A value is read word by word, each of three letters or more: "street-lamp-ornate" isn't squashed into one
        // word, and "K2" isn't taken for a word.
        if kind == .data {
            let words = s.split { !$0.isLetter }.map(String.init).filter { $0.count >= 3 }
            return words.contains { MapText.isOffensive($0, whole: true) } ? .refused("Has a word Bikar doesn't allow") : .passes
        }
        // The filter first: a link, or a word Bikar doesn't allow (bots' lines with their placeholders left out too).
        var plain = s
        if kind == .line { for key in MapCastRider.placeholders { plain = plain.replacingOccurrences(of: "{\(key)}", with: "") } }
        let link = kind == .data ? false : MapText.hasLink(plain)
        if link || (kind == .riderName && NameRules.check(s) == .looksLikeLink) {
            return .refused("Has a link, address or handle")
        }
        let whole = kind == .title || kind == .label || kind == .riderName || plain.count <= 48
        if MapText.isOffensive(plain, whole: whole) || (kind == .line && MapText.isOffensive(s, whole: false)) {
            return .refused("Has a word Bikar doesn't allow")
        }
        // Then the rules of its kind.
        let problem: String? = switch kind {
        case .title: MapText.problem(s, .title)
        case .label: MapText.problem(s, .label)
        case .blurb: MapText.problem(s, .blurb)
        case .credits: MapText.problem(s, .credits)
        case .riderName: MapCastRider.riderNameProblem(s)
        case .bio: MapText.problem(s, .blurb) ?? (s.count > MapCastRider.bioLength ? "\(MapCastRider.bioLength) characters at most (this is \(s.count))" : nil)
        case .line: MapCastRider.lineProblem(s)
        case .other, .data: nil
        }
        if let problem { return .rule(sentence(problem)) }
        return .passes
    }

    /// "at least 2 characters" → "At least 2 characters".
    static func sentence(_ s: String) -> String {
        guard let f = s.first else { return s }
        return f.uppercased() + s.dropFirst()
    }
}

/// Every piece of text in a map's files that a rider could read, each with the filter's verdict: map.json's names,
/// blurbs, credits and labels, the skins' names, the cast's names, bios and lines, the drawn map's title, the signs'
/// words, the viewpoints' places, the shops; and any other string anywhere that the filter refuses.
enum TextReview {
    /// Keys whose strings are shown to riders, in any JSON file.
    static let textKeys: Set<String> = ["name", "blurb", "bio", "title", "subtitle", "text", "sub", "here", "credits", "license", "names", "shops", "area"]

    /// `ownName`: the map is Bikar's own or signed by its maintainer, so its author may go by a name kept for Bikar's
    /// own maps (as the check allows).
    static func texts(_ files: [String: Data], ownName: Bool = false) -> [ReviewText] {
        var out: [ReviewText] = []
        for path in files.keys.sorted() where path.hasSuffix(".json") && path != MapWad.signaturesEntry {
            guard let v = try? JSONValue.parse(files[path]!) else { continue }
            out += texts(in: v, file: path, all: v)
        }
        if ownName {
            for i in out.indices where out[i].kind == .riderName && out[i].file == MapWad.mapEntry && NameRules.check(out[i].text) == .reserved {
                out[i].verdict = .passes
            }
        }
        return out
    }

    /// One file's text.
    static func texts(in v: JSONValue, file: String, all: JSONValue) -> [ReviewText] {
        var out: [ReviewText] = []
        walk(v, []) { keys, s in
            if let t = classify(file: file, keys: keys, text: s, root: all) { out.append(t) }
        }
        return out
    }

    /// A step into a JSON document.
    enum Step: Hashable { case key(String), index(Int) }

    /// Every string in a document (and each key of signs.json's `areas`, which are street names), with where it is.
    static func walk(_ v: JSONValue, _ at: [Step], _ visit: ([Step], String) -> Void) {
        switch v {
        case .string(let s): visit(at, s)
        case .array(let a): for (i, x) in a.enumerated() { walk(x, at + [.index(i)], visit) }
        case .object(let o):
            for k in o.keys.sorted() {
                if case .key("areas")? = at.last { visit(at + [.key(k), .key("(street)")], k) }
                walk(o[k]!, at + [.key(k)], visit)
            }
        default: break
        }
    }

    static func pathString(_ steps: [Step]) -> String {
        var s = ""
        for step in steps {
            switch step {
            case .key(let k): s += s.isEmpty ? k : ".\(k)"
            case .index(let i): s += "[\(i)]"
            }
        }
        return s
    }

    /// The last key on a path (an array's items count as their key's).
    static func lastKey(_ steps: [Step]) -> String? { steps.reversed().lazy.compactMap(keyName).first }

    static func keyName(_ step: Step) -> String? {
        if case .key(let k) = step { return k }
        return nil
    }

    static func string(_ v: JSONValue?) -> String? { if case .string(let s)? = v { s } else { nil } }

    static func value(_ root: JSONValue, _ steps: [Step]) -> JSONValue? {
        var v: JSONValue? = root
        for step in steps {
            switch (step, v) {
            case (.key(let k), .object(let o)?): v = o[k]
            case (.index(let i), .array(let a)?): v = i < a.count ? a[i] : nil
            default: return nil
            }
        }
        return v
    }

    /// What a string is, or nil if it isn't text a rider reads (and the filter passes it).
    static func classify(file: String, keys: [Step], text: String, root: JSONValue) -> ReviewText? {
        let path = pathString(keys)
        let key = lastKey(keys) ?? ""
        func make(_ group: String, _ label: String, _ kind: ReviewText.Kind) -> ReviewText {
            ReviewText(file: file, path: path, group: group, label: label, text: text, kind: kind, verdict: ReviewText.verdict(text, kind))
        }
        switch file {
        case MapWad.mapEntry:
            if let t = mapText(keys, key, root, make) { return t }
        case "cast.json":
            if case .key("riders")? = keys.first, keys.count > 1, case .index(let i) = keys[1] {
                let rider = value(root, [.key("riders"), .index(i)])
                let name = string(value(rider ?? .null, [.key("name")])) ?? "rider \(i + 1)"
                let emoji = string(value(rider ?? .null, [.key("emoji")])).map { " " + $0 } ?? ""
                let group = "Cast: \(name)\(emoji)"
                if keys.count == 3, key == "name" { return make(group, "Name", .riderName) }
                if keys.count == 3, key == "bio" { return make(group, "Bio", .bio) }
                if keys.count >= 4, case .key("lines") = keys[2], case .key(let event) = keys[3] { return make(group, "Line: \(event)", .line) }
            }
        default:
            if file.hasPrefix("skins/"), keys == [.key("name")] {
                return make("Skins", "Skin \(file.dropFirst(6).dropLast(5))", .title)
            }
            if textKeys.contains(key) || isChainName(keys) {
                return make(groupName(file), label(file: file, keys: keys, key: key), kindOf(file: file, key: key))
            }
        }
        // Anything else is shown only when the filter refuses it (an id or a file name a rider never reads, but a
        // reviewer should still see what it says).
        let t = make(groupName(file), path.isEmpty ? "Text" : path, .data)
        return t.verdict.refused ? t : nil
    }

    /// city-kit.json's `palettes.fascia.chains`: each chain's name (the first of its three strings).
    static func isChainName(_ keys: [Step]) -> Bool {
        keys.count == 4 && keys[0] == .key("palettes") && keys[1] == .key("fascia.chains") && keys[3] == .index(0)
    }

    static func kindOf(file: String, key: String) -> ReviewText.Kind {
        switch key {
        case "blurb": .blurb
        case "credits", "license": .credits
        case "bio": .bio
        case "name", "names", "title":
            // A mover's name is for the screenshot camera; the rest are on screen.
            file == "life.json" ? .other : .label
        // The drawn map's subtitle may hold " · " and {route}.
        case "subtitle": .other
        default: .other
        }
    }

    static func groupName(_ file: String) -> String {
        switch file {
        case "chart.json": "Drawn map"
        case "villages.json": "Villages"
        case "landmarks.json": "Landmarks"
        case "signs.json": "Signs"
        case "viewpoints.json": "Viewpoints"
        case "city-kit.json": "City"
        case "life.json": "What moves"
        case "theme.json": "Theme"
        case "props.json": "Placements"
        case "cast.json": "Cast"
        case "crowds.json": "Crowd"
        default: file.hasPrefix("skins/") ? "Skins" : file
        }
    }

    static func label(file: String, keys: [Step], key: String) -> String {
        let nice: [String: String] = ["name": "Name", "names": "Place", "title": "Title", "subtitle": "Subtitle", "text": "Sign",
                                      "sub": "Sign, second line", "here": "“You are here”", "shops": "Shop", "area": "Area",
                                      "blurb": "Blurb", "credits": "Credits", "license": "Licence", "bio": "Bio"]
        if case .key("(street)")? = keys.last { return "Street" }
        if isChainName(keys) { return "Shop chain" }
        // The thing it belongs to, when it's in a named part: "beacon · Name".
        let containers: Set<String> = ["landmarks", "signs", "viewpoints", "picnics", "kinds", "board", "movers", "timelines", "flocks",
                                       "sites", "bridges", "palettes", "squares", "crowds", "styles"]
        let owners = keys.dropLast().compactMap(keyName).filter { !containers.contains($0) && !textKeys.contains($0) }
        let what = nice[key] ?? key
        if let owner = owners.last { return "\(owner) · \(what)" }
        return what
    }

    /// map.json's text: the map's own, each route's, and the world's labels.
    static func mapText(_ keys: [Step], _ key: String, _ root: JSONValue,
                        _ make: (String, String, ReviewText.Kind) -> ReviewText) -> ReviewText? {
        switch keys {
        case [.key("name")]: return make("The map", "Name", .title)
        case [.key("blurb")]: return make("The map", "Blurb", .blurb)
        case [.key("license")]: return make("The map", "Licence", .credits)
        case [.key("credits")]: return make("The map", "Credits", .credits)
        case [.key("author"), .key("name")]: return make("The map", "Author", .riderName)
        default: break
        }
        if case .key("routes")? = keys.first, keys.count > 1, case .index(let i) = keys[1] {
            let route = value(root, [.key("routes"), .index(i)]) ?? .null
            let group = "Route: " + (string(value(route, [.key("name")])) ?? "\(i + 1)")
            let rest = Array(keys.dropFirst(2))
            switch rest {
            case [.key("name")]: return make(group, "Name", .title)
            case [.key("blurb")]: return make(group, "Blurb", .blurb)
            default: break
            }
            guard key == "name" else { return nil }
            if case .key("legs")? = rest.first, rest.count == 3, case .index(let j) = rest[1] {
                let leg = value(route, [.key("legs"), .index(j)]) ?? .null
                let sprint = string(value(leg, [.key("kind")])) == "sprint"
                return make(group, sprint ? "Sprint (leg \(j + 1))" : "Climb (leg \(j + 1))", .label)
            }
            if case .key("forks")? = rest.first {
                if rest.count == 3 { return make(group, "Fork", .label) }
                return make(group, "Fork's climb", .label)
            }
            if case .key("streets")? = rest.first { return make(group, "Street", .label) }
            return make(group, pathString(rest), .label)
        }
        if case .key("world")? = keys.first, key == "name" {
            let names: [String: String] = ["regions": "Region", "lakes": "Lake", "rivers": "River", "villages": "Village", "roads": "Road",
                                           "landmarks": "Landmark", "islets": "Islet", "coasts": "Coast"]
            let part = keys.compactMap(keyName).compactMap { names[$0] }.last ?? "Name"
            return make("The world", part, .label)
        }
        return nil
    }
}

// MARK: - Pictures

/// One picture in a map: a texture, a billboard's picture, the card, the drawn map, the ground's heights.
struct ReviewPicture: Identifiable, Hashable, Sendable {
    enum Kind: String, Sendable {
        case card = "The map's card"
        case chart = "The drawn map"
        case texture = "Texture"
        case billboard = "Billboard"
        case heights = "The ground's heights"
    }
    var path: String
    var kind: Kind
    var width: Int
    var height: Int
    var bytes: Int
    /// The files that name it (a texture's materials, theme, skins); empty if nothing uses it.
    var usedIn: [String]
    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }

    /// Whether anything shows it (a billboard picture is used by any board that doesn't name its own).
    var used: Bool { kind != .texture || !usedIn.isEmpty }

    static func all(_ files: [String: Data]) -> [ReviewPicture] {
        // Every string in every JSON file, once (a big map's books are megabytes: searching each for each picture's
        // name would be slow).
        var named: [String: Set<String>] = [:]
        for (path, d) in files where path.hasSuffix(".json") && path != MapWad.signaturesEntry {
            guard let v = try? JSONValue.parse(d) else { continue }
            TextReview.walk(v, []) { _, s in
                if s.hasSuffix(".png") || s.hasSuffix(".jpg") { named[s, default: []].insert(path) }
            }
        }
        func users(_ name: String) -> [String] { (named[name] ?? []).sorted() }
        var out: [ReviewPicture] = []
        for path in files.keys.sorted() {
            let d = files[path]!
            let kind: Kind
            switch MapWad.kind(of: path) {
            case .preview?: kind = .card
            case .chartPicture?: kind = .chart
            case .texture?: kind = .texture
            case .billboard?: kind = .billboard
            case .heights?: kind = .heights
            default: continue
            }
            let size = PictureHeader.size(d) ?? (0, 0)
            var used: [String] = []
            switch kind {
            case .texture, .billboard: used = users((path as NSString).lastPathComponent)
            case .card: used = ["The map's card in Bikar"]
            case .chart: used = files[ChartBook.entry] == nil ? [] : [ChartBook.entry]
            case .heights: used = [MapWad.mapEntry]
            }
            out.append(ReviewPicture(path: path, kind: kind, width: size.0, height: size.1, bytes: d.count, usedIn: used))
        }
        // The card first, then the drawn map, the textures, the billboards and the heights.
        let order: [Kind] = [.card, .chart, .texture, .billboard, .heights]
        return out.sorted { (order.firstIndex(of: $0.kind)!, $0.path) < (order.firstIndex(of: $1.kind)!, $1.path) }
    }
}

// MARK: - Budgets

/// One limit, and how much of it the map uses.
struct BudgetRow: Identifiable, Hashable, Sendable {
    var title: String
    var used: Double
    var limit: Double
    /// "12.4 MB of 64 MB", "37 of 128".
    var amount: String
    /// What it counts, or the biggest part of it.
    var detail: String
    /// Whether going over refuses the map (a hard limit) or is advice (the in-app gallery submission's size).
    var hard = true
    var id: String { title }
    var fraction: Double { limit > 0 ? used / limit : 0 }
    var over: Bool { used > limit }
    /// Over four-fifths: worth knowing on a phone.
    var near: Bool { !over && fraction >= 0.8 }
}

enum Budgets {
    static func count(_ n: Int) -> String { n.formatted() }
    static func mb(_ bytes: Double) -> String {
        bytes < 1_048_576 * 0.1 && bytes > 0 ? String(format: "%.0f KB", bytes / 1024) : String(format: "%.1f MB", bytes / 1_048_576)
    }

    /// The map's budgets. `packed` is the `.bikarwad`'s size once zipped (nil while it's being worked out).
    static func rows(files: [String: Data], report: MapReport, packed: Int?, pictures: [ReviewPicture]? = nil) -> [BudgetRow] {
        let wl = MapWadLimits.standard
        var rows: [BudgetRow] = []
        let raw = files.values.reduce(0) { $0 + $1.count }
        if let packed {
            rows.append(BudgetRow(title: "Map file", used: Double(packed), limit: Double(wl.zip.fileBytes),
                                  amount: "\(mb(Double(packed))) of \(mb(Double(wl.zip.fileBytes)))", detail: "The .bikarwad, zipped"))
        }
        rows.append(BudgetRow(title: "Unzipped", used: Double(raw), limit: Double(wl.zip.totalRawBytes),
                              amount: "\(mb(Double(raw))) of \(mb(Double(wl.zip.totalRawBytes)))",
                              detail: biggestFile(files).map { "Largest file: \($0.0), \(mb(Double($0.1)))" } ?? ""))
        rows.append(BudgetRow(title: "Files", used: Double(files.count), limit: Double(wl.zip.files),
                              amount: "\(count(files.count)) of \(count(wl.zip.files))", detail: ""))
        rows.append(BudgetRow(title: "Routes", used: Double(report.file?.routes.count ?? 0), limit: Double(MapLimits.standard.routes),
                              amount: "\(report.file?.routes.count ?? 0) of \(MapLimits.standard.routes)",
                              detail: report.routes.map { String(format: "%@ %.1f km", $0.name, $0.lapLength / 1000) }.joined(separator: " · ")))
        rows.append(BudgetRow(title: "Models", used: Double(report.modelFamilies), limit: Double(wl.models),
                              amount: "\(report.modelFamilies) of \(wl.models)",
                              detail: report.models.isEmpty ? "No models of its own" : "\(report.triangles.values.reduce(0, +).formatted()) triangles in all, each model once"))
        if let big = report.triangles.max(by: { $0.value < $1.value }) {
            rows.append(BudgetRow(title: "Largest model", used: Double(big.value), limit: Double(OBJLimits.model.triangles),
                                  amount: "\(big.value.formatted()) of \(OBJLimits.model.triangles.formatted()) triangles", detail: big.key))
        }
        let lighter = report.farTriangles.map { ($0.key + ".far", $0.value) } + report.lighterTriangles.map { ($0.key, $0.value) }
        if let big = lighter.max(by: { $0.1 < $1.1 }) {
            rows.append(BudgetRow(title: "Largest lighter version", used: Double(big.1), limit: Double(OBJLimits.far.triangles),
                                  amount: "\(big.1.formatted()) of \(OBJLimits.far.triangles.formatted()) triangles",
                                  detail: "\(big.0) (\(report.farTriangles.count) far versions)"))
        }
        let pics = (pictures ?? ReviewPicture.all(files)).filter { $0.kind == .texture || $0.kind == .billboard }
        let decoded = pics.reduce(0) { $0 + $1.width * $1.height * 4 }
        let textures = pics.filter { $0.kind == .texture }.count, boards = pics.count - textures
        rows.append(BudgetRow(title: "Textures", used: Double(textures), limit: Double(wl.textures), amount: "\(textures) of \(wl.textures)",
                              detail: boards > 0 ? "and \(boards) billboard picture\(boards == 1 ? "" : "s") (of \(wl.textures))" : ""))
        rows.append(BudgetRow(title: "Texture memory", used: Double(decoded), limit: Double(wl.textureBytes),
                              amount: "\(mb(Double(decoded))) of \(mb(Double(wl.textureBytes)))",
                              detail: pics.max { $0.width * $0.height < $1.width * $1.height }.map { "Largest: \($0.name), \($0.width) × \($0.height) px" } ?? "Decoded, 4 bytes a pixel"))
        if let d = files["props.json"], let props = try? MapProps.read(d) {
            rows.append(BudgetRow(title: "Placements", used: Double(props.props.count), limit: Double(wl.props),
                                  amount: "\(props.props.count.formatted()) of \(wl.props.formatted())", detail: "In props.json"))
            var copies = 0, biggest = 0
            for p in props.props {
                switch p.place {
                case .scatter(let s):
                    copies += s.count
                    biggest = max(biggest, s.count)
                default: copies += 1
                }
            }
            let l = MapProps.Limits.standard
            rows.append(BudgetRow(title: "Copies placed", used: Double(copies), limit: Double(l.copies),
                                  amount: "\(copies.formatted()) of \(l.copies.formatted())",
                                  detail: biggest > 0 ? "Largest scatter: \(biggest.formatted()) of \(l.scatter.formatted())"
                                                      : "Each placement counts once, a scatter its copies"))
        }
        let scenes = files.keys.filter { if case .scene? = MapWad.kind(of: $0) { true } else { false } }.count
        if scenes > 0 {
            rows.append(BudgetRow(title: "Scenes", used: Double(scenes), limit: Double(wl.scenes), amount: "\(scenes) of \(wl.scenes)", detail: ""))
        }
        if !report.skins.isEmpty || files.keys.contains(where: { $0.hasPrefix("skins/") }) {
            let n = files.keys.filter { $0.hasPrefix("skins/") }.count
            rows.append(BudgetRow(title: "Skins", used: Double(n), limit: Double(wl.skins), amount: "\(n) of \(wl.skins)", detail: ""))
        }
        if files["cast.json"] != nil {
            rows.append(BudgetRow(title: "Cast", used: Double(report.cast.count), limit: Double(wl.castRiders),
                                  amount: "\(report.cast.count) of \(wl.castRiders)", detail: report.cast.map(\.name).joined(separator: ", ")))
        }
        if let d = files["materials.json"], let m = try? ModelMaterials.read(d) {
            rows.append(BudgetRow(title: "Materials", used: Double(m.materials.count), limit: Double(wl.materials),
                                  amount: "\(m.materials.count) of \(wl.materials.formatted())", detail: ""))
        }
        if let h = report.heights {
            rows.append(BudgetRow(title: "Height grid", used: Double(h.width * h.height), limit: 4096 * 4096,
                                  amount: "\(h.width.formatted()) × \(h.height.formatted()) samples",
                                  detail: String(format: "Every %g m, %@ in memory; up to %.1f m from the roads", h.cell, mb(Double(h.bytes)), h.roadGap)))
        }
        if let packed {
            rows.append(BudgetRow(title: "Submit from Bikar", used: Double(packed), limit: Double(MapSubmission.maxBytes),
                                  amount: "\(mb(Double(packed))) of 4 MB",
                                  detail: packed > MapSubmission.maxBytes ? "Too big for “Submit to gallery” in the app: email it to \(MapSubmission.email) instead"
                                                                          : "“Submit to gallery” in the app takes it", hard: false))
        }
        return rows
    }

    static func biggestFile(_ files: [String: Data]) -> (String, Int)? {
        files.max { $0.value.count < $1.value.count }.map { ($0.key, $0.value.count) }
    }
}

// MARK: - The analysis

/// Everything Check shows beyond the report, worked out together off the main thread.
struct CheckAnalysis: Sendable {
    var texts: [ReviewText]
    var pictures: [ReviewPicture]
    var props: MapProps?
    /// The `.bikarwad`'s size zipped.
    var packed: Int
    var budgets: [BudgetRow]

    static func make(files: [String: Data], report: MapReport, builtIn: Bool = false) -> CheckAnalysis {
        let packed = MapZip.write(files).count
        let pictures = ReviewPicture.all(files)
        return CheckAnalysis(texts: TextReview.texts(files, ownName: builtIn || report.checkedByBikar), pictures: pictures,
                             props: files["props.json"].flatMap { try? MapProps.read($0) }, packed: packed,
                             budgets: Budgets.rows(files: files, report: report, packed: packed, pictures: pictures))
    }
}

// MARK: - The verdict

/// The reviewer's verdict on a map: whether it's ready to ride, what stops it, and whether the gallery can list it.
struct ReviewVerdict: Equatable, Sendable {
    enum Level: Sendable { case ready, notReady }
    /// One line of it.
    struct Line: Equatable, Sendable, Identifiable {
        var text: String
        var symbol: String
        /// Where to look: a tab of Check, and a part of it.
        var tab: CheckTab?
        var part: ReviewPart?
        var id: String { text }
    }

    var level: Level
    var headline: String
    var summary: String
    /// What stops it.
    var problems: [Line]
    /// Worth knowing, but nothing stops it.
    var notes: [Line]
    /// Whether the gallery can list it (with a maintainer's or curator's signature).
    var galleryReady: Bool
    var gallery: String

    static func make(report: MapReport, texts: [ReviewText], pictures: Int, picturesSeen: Bool, packed: Int?, builtIn: Bool = false) -> ReviewVerdict {
        var problems: [Line] = [], notes: [Line] = []
        let errors = report.errors.count
        if report.file == nil {
            problems.append(Line(text: "Bikar can't read it: \(report.errors.first?.message ?? "map.json is missing")", symbol: "xmark.octagon.fill", tab: .issues))
        } else if errors > 0 {
            problems.append(Line(text: "\(errors) error\(errors == 1 ? "" : "s") in Bikar's check: riders' phones refuse it until \(errors == 1 ? "it's" : "they're") fixed",
                                 symbol: "xmark.octagon.fill", tab: .issues))
        }
        let refused = texts.filter(\.verdict.refused)
        if !refused.isEmpty {
            problems.append(Line(text: "\(refused.count) piece\(refused.count == 1 ? "" : "s") of text the name filter refuses", symbol: "text.badge.xmark", tab: .review, part: .text))
        }
        let ruled = texts.filter { if case .rule = $0.verdict { true } else { false } }
        if !ruled.isEmpty, errors == 0 {
            notes.append(Line(text: "\(ruled.count) piece\(ruled.count == 1 ? "" : "s") of text break\(ruled.count == 1 ? "s" : "") a rule of \(ruled.count == 1 ? "its" : "their") kind", symbol: "textformat", tab: .review, part: .text))
        }
        let warnings = report.warnings.count
        if warnings > 0 {
            notes.append(Line(text: "\(warnings) warning\(warnings == 1 ? "" : "s"): worth reading, but nothing stops it", symbol: "exclamationmark.triangle", tab: .issues))
        }
        if builtIn {
            notes.append(Line(text: "One of Bikar's own maps: it comes with the app", symbol: "globe.europe.africa", tab: .overview))
        } else if report.checkedByBikar {
            notes.append(Line(text: "Checked by Bikar: signed by the maintainer", symbol: "checkmark.seal.fill", tab: .overview))
        } else if report.isSigned {
            notes.append(Line(text: "Signed by its author, not checked by Bikar: riders see a warning before they add it", symbol: "signature", tab: .overview))
        } else {
            notes.append(Line(text: "Unsigned: riders see a warning before they add it", symbol: "seal", tab: .overview))
        }
        if pictures > 0 && !picturesSeen {
            notes.append(Line(text: "\(pictures) picture\(pictures == 1 ? "" : "s") to look at: the check can't judge pictures", symbol: "photo.on.rectangle", tab: .review, part: .pictures))
        }

        let lengths = report.routes.map(\.lapLength)
        let listing = MapGallery.listingProblem(lapLengths: lengths)
        let galleryReady = problems.isEmpty && listing == nil
        let longest = lengths.max() ?? 0
        var needs: [String] = []
        if report.file == nil || errors > 0 { needs.append("no errors") }
        if !refused.isEmpty { needs.append("text that passes the filter") }
        if listing != nil {
            needs.append(lengths.isEmpty ? "a route of 5 km or more" : String(format: "a route of 5 km or more (its longest is %.1f km)", longest / 1000))
        }
        let gallery: String
        if needs.isEmpty {
            gallery = String(format: "Meets the gallery's rules: a route of %.1f km, and no errors.", longest / 1000)
        } else {
            let list = needs.count == 1 ? needs[0] : needs.dropLast().joined(separator: ", ") + " and " + needs.last!
            gallery = "For the gallery it needs \(list)."
        }

        let level: Level = problems.isEmpty ? .ready : .notReady
        let headline = level == .ready ? "Ready to ride" : "Not ready to ride"
        let summary: String
        if level == .ready {
            var bits = ["It passes Bikar's check"]
            bits.append(texts.isEmpty ? "it has no text of its own" : "all \(texts.count) piece\(texts.count == 1 ? "" : "s") of text pass the name filter")
            summary = bits.joined(separator: ", and ") + "."
        } else {
            summary = problems.count == 1 ? "Fix this before it goes to riders:" : "Fix these \(problems.count) things before it goes to riders:"
        }
        return ReviewVerdict(level: level, headline: headline, summary: summary, problems: problems, notes: notes,
                             galleryReady: galleryReady, gallery: gallery)
    }
}

/// The parts of the Review tab, to scroll to.
enum ReviewPart: String, Hashable, Sendable { case pictures, text }

/// Check's tabs.
enum CheckTab: String, CaseIterable, Identifiable, Sendable {
    case overview, review, issues, budgets, files, details
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: "Overview"
        case .review: "Review"
        case .issues: "Issues"
        case .budgets: "Budgets"
        case .files: "Files"
        case .details: "Details"
        }
    }
    var symbol: String {
        switch self {
        case .overview: "info.circle"
        case .review: "person.badge.shield.checkmark"
        case .issues: "exclamationmark.triangle"
        case .budgets: "gauge.with.dots.needle.50percent"
        case .files: "folder"
        case .details: "pencil"
        }
    }
}

// MARK: - Signatures

/// Who has signed a map, in words.
struct SignatureSummary: Equatable, Sendable {
    enum Status: Equatable, Sendable { case checkedByBikar, signedByAuthor, unsigned, builtIn }
    struct Signer: Equatable, Sendable, Identifiable {
        var key: String
        var short: String
        var role: String
        var id: String { key }
    }
    var status: Status
    var title: String
    var detail: String
    var signers: [Signer]
    /// Signatures that no longer match (changed after signing).
    var broken: Int

    static func of(_ report: MapReport, files: [String: Data], maintainerKeys: [String] = ModerationBook.maintainerKeys,
                   builtIn: Bool = false) -> SignatureSummary {
        let author = report.file?.author.name ?? "its author"
        var signers: [Signer] = []
        if let k = report.signedBy {
            signers.append(Signer(key: k.hex, short: Identity.shortID(k), role: maintainerKeys.contains(k.hex) ? "The author (a maintainer)" : "The author, \(author)"))
        }
        for k in report.endorsedBy {
            signers.append(Signer(key: k.hex, short: Identity.shortID(k), role: maintainerKeys.contains(k.hex) ? "Bikar's maintainer" : "A countersignature (a curator, if the gallery lists them)"))
        }
        let broken = report.issues.filter { $0.path == MapWad.signaturesEntry && $0.isError }.count
        if builtIn {
            return SignatureSummary(status: .builtIn, title: "Bikar's own map",
                                    detail: "It comes with Bikar, so riders never add it and it needs no signature. Its routes keep their ids and network numbers on every phone.",
                                    signers: signers, broken: broken)
        }
        if report.checkedByBikar {
            return SignatureSummary(status: .checkedByBikar, title: "Checked by Bikar",
                                    detail: "Bikar's maintainer has signed this exact map: riders add it without a warning.", signers: signers, broken: broken)
        }
        if report.isSigned {
            return SignatureSummary(status: .signedByAuthor, title: "Signed by \(author)",
                                    detail: "Its author's key vouches that this is their map, unchanged. Bikar hasn't checked it, so riders see a warning before they add it.",
                                    signers: signers, broken: broken)
        }
        let detail: String
        if broken > 0 {
            detail = "It was signed, but changed after: the signature no longer matches. Sign it again in Ride & Race."
        } else if report.file?.author.key != nil {
            detail = "map.json names the author's key, but there's no signature from it. Riders see a warning before they add it."
        } else {
            detail = "Nobody has signed it. Fine for trying out; riders see a warning before they add it. Sign it in Ride & Race."
        }
        return SignatureSummary(status: .unsigned, title: "Unsigned", detail: detail, signers: signers, broken: broken)
    }
}

// MARK: - Editing the details

/// The map's details in map.json: its name, blurb, author's name, version, licence and credits.
enum MapDetails {
    enum Field: String, CaseIterable, Sendable {
        case name, blurb, author, version, license, credits
        var title: String {
            switch self {
            case .name: "Name"
            case .blurb: "Blurb"
            case .author: "Author"
            case .version: "Version"
            case .license: "Licence"
            case .credits: "Credits"
            }
        }
    }

    /// The common licences, for the picker.
    struct Licence: Identifiable, Sendable {
        var id: String
        var title: String
    }
    static let licences: [Licence] = [
        Licence(id: "CC-BY-4.0", title: "Creative Commons Attribution 4.0"),
        Licence(id: "CC-BY-SA-4.0", title: "Creative Commons Attribution-ShareAlike 4.0"),
        Licence(id: "CC0-1.0", title: "Public domain (CC0)"),
        Licence(id: "ODbL-1.0", title: "Open Database Licence (OpenStreetMap data)"),
    ]
    /// The credit OpenStreetMap's licence asks for.
    static let osmCredit = "Map data © OpenStreetMap contributors (ODbL)."

    static func read(_ field: Field, _ map: JSONValue) -> String {
        guard case .object(let o) = map else { return "" }
        switch field {
        case .author:
            if case .object(let a)? = o["author"], case .string(let s)? = a["name"] { return s }
            return ""
        case .version:
            if case .number(let n)? = o["version"] { return String(Int(clamped: n)) }
            return ""
        default:
            if case .string(let s)? = o[field.rawValue] { return s }
            return ""
        }
    }

    /// The version after `version` (1 after one that isn't a number).
    static func next(_ version: String) -> Int { Swift.min(Swift.max(Int(version) ?? 0, 0), 1_000_000_000_000_000) + 1 }

    /// What's wrong with a value, or nil: the same rules as the check.
    static func problem(_ field: Field, _ value: String) -> String? {
        let p: String?
        switch field {
        case .name: p = MapText.problem(value, .title)
        case .blurb: p = MapText.problem(value, .blurb)
        case .author: p = value.isEmpty ? "Can't be empty" : StudioSettings.authorNameProblem(value)
        case .version:
            guard let n = Int(value) else { return "A whole number, 1 or more" }
            p = n < 1 ? "Starts at 1" : nil
        case .license, .credits: p = value.isEmpty ? nil : MapText.problem(value, .credits)
        }
        return p.map(ReviewText.sentence)
    }

    /// map.json with one field set (an empty licence or credits is left out).
    static func setting(_ field: Field, to value: String, in map: JSONValue) -> JSONValue {
        guard case .object(var o) = map else { return map }
        switch field {
        case .author:
            var a: [String: JSONValue] = [:]
            if case .object(let old)? = o["author"] { a = old }
            a["name"] = .string(value)
            o["author"] = .object(a)
        case .version:
            o["version"] = .number(Double(Int(value) ?? 1))
        case .license, .credits:
            o[field.rawValue] = value.isEmpty ? nil : .string(value)
        default:
            o[field.rawValue] = .string(value)
        }
        return .object(o)
    }

    /// map.json with a new value, or nil if it's the same (or map.json can't be read). The project drops the map's
    /// signatures in the same step, since they were over the old ID.
    static func changed(_ field: Field, to value: String, files: [String: Data]) -> Data? {
        guard let d = files[MapWad.mapEntry], let map = try? JSONValue.parse(d) else { return nil }
        guard read(field, map) != value else { return nil }
        return setting(field, to: value, in: map).prettyData
    }
}

// MARK: - The review in words

/// The review as plain text, to paste into a reply to the map's maker: the verdict, what stops it, every error and
/// every piece of text the filter refuses.
enum ReviewSummary {
    static func text(report: MapReport, verdict: ReviewVerdict, texts: [ReviewText], mapID: String?) -> String {
        var out: [String] = []
        let f = report.file
        out.append("\(f?.name ?? "A map")\(f.map { " by \($0.author.name), version \($0.version)" } ?? "")")
        if let mapID { out.append("Map ID: \(mapID)") }
        out.append("")
        out.append("\(verdict.headline). \(verdict.summary)")
        for p in verdict.problems { out.append("- \(p.text)") }
        out.append("Gallery: \(verdict.gallery)")
        let errors = report.errors
        if !errors.isEmpty {
            out.append("")
            out.append("Errors (\(errors.count)):")
            for e in errors.prefix(50) { out.append("- \(e.path.isEmpty ? "" : e.path + ": ")\(e.message)") }
            if errors.count > 50 { out.append("- and \(errors.count - 50) more") }
        }
        let refused = texts.filter(\.verdict.refused)
        if !refused.isEmpty {
            out.append("")
            out.append("Text the name filter refuses (\(refused.count)):")
            for t in refused { out.append("- \(t.group), \(t.label.lowercased()): “\(t.text)” (\(t.verdict.message.lowercased()))") }
        }
        let warnings = report.warnings.count
        if warnings > 0 {
            out.append("")
            out.append("And \(warnings) warning\(warnings == 1 ? "" : "s"), which don't stop it.")
        }
        return out.joined(separator: "\n")
    }
}
