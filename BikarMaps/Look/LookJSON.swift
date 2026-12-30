import Foundation
import Observation
import BikarCore

// MARK: - Reading and changing JSON by path

/// One step into a JSON value: an object's key or a list's index.
enum LookStep: Hashable, Sendable, ExpressibleByStringLiteral, ExpressibleByIntegerLiteral {
    case key(String)
    case index(Int)
    init(stringLiteral s: String) { self = .key(s) }
    init(integerLiteral i: Int) { self = .index(i) }
}

extension JSONValue {
    var objectValue: [String: JSONValue]? { if case .object(let o) = self { o } else { nil } }
    var arrayValue: [JSONValue]? { if case .array(let a) = self { a } else { nil } }
    var stringValue: String? { if case .string(let s) = self { s } else { nil } }
    var numberValue: Double? { if case .number(let d) = self { d } else { nil } }
    var boolValue: Bool? { if case .bool(let b) = self { b } else { nil } }

    /// The value at `path`, or nil if any step isn't there.
    subscript(_ path: [LookStep]) -> JSONValue? {
        var v: JSONValue? = self
        for step in path {
            switch (step, v) {
            case (.key(let k), .object(let o)?): v = o[k]
            case (.index(let i), .array(let a)?): v = a.indices.contains(i) ? a[i] : nil
            default: return nil
            }
        }
        if case .null? = v { return nil }
        return v
    }

    /// Sets the value at `path` (nil removes it), making the objects on the way. An object left empty by a removal is
    /// removed too, all the way up (a theme's `fog` with nothing in it goes), but never the top level.
    mutating func set(_ path: [LookStep], _ value: JSONValue?) {
        self = Self.setting(self, path[...], value, top: true) ?? .object([:])
    }

    private static func setting(_ v: JSONValue?, _ path: ArraySlice<LookStep>, _ value: JSONValue?, top: Bool) -> JSONValue? {
        guard let step = path.first else { return value }
        switch step {
        case .key(let k):
            var o = v?.objectValue ?? [:]
            o[k] = setting(o[k], path.dropFirst(), value, top: false)
            // An object a removal leaves empty goes (one never made goes too).
            return o.isEmpty && !top ? nil : .object(o)
        case .index(let i):
            var a = v?.arrayValue ?? []
            guard i >= 0 else { return v }
            let new = setting(i < a.count ? a[i] : nil, path.dropFirst(), value, top: false)
            if i < a.count {
                // Removing the item itself takes it out; emptying something inside it leaves an empty item.
                if let new { a[i] = new } else if path.count == 1 { a.remove(at: i) } else { a[i] = .object([:]) }
            } else if let new {
                a.append(new)
            }
            return .array(a)
        }
    }
}

/// Numbers as a map maker would write them: rounded to `places` decimals.
func lookRounded(_ x: Double, _ places: Int) -> Double {
    let k = pow(10, Double(places))
    return (x * k).rounded() / k
}

// MARK: - Colours

/// `#rrggbb` and the forms the editor shows.
enum LookColour {
    static func parse(_ v: JSONValue?) -> UInt32? { v?.stringValue.flatMap(MapColour.parse) }
    static func hex(_ c: UInt32) -> String { MapColour.hex(c) }

    /// A linear colour (an `Atmosphere`'s) as sRGB `0xRRGGBB`, clamped (a sun's colour carries its strength: divide it
    /// out first).
    static func srgb(_ c: SIMD3<Float>) -> UInt32 {
        func f(_ x: Float) -> UInt32 {
            let v = min(max(x, 0), 1)
            let s = v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
            return UInt32((min(max(s, 0), 1) * 255).rounded())
        }
        return f(c.x) << 16 | f(c.y) << 8 | f(c.z)
    }

    /// A linear colour scaled so its brightest channel is 1 (a light's colour without its strength), as sRGB.
    static func srgbHue(_ c: SIMD3<Float>) -> UInt32 { srgb(c / max(c.max(), 1e-4)) }
}

// MARK: - A file being edited

/// One JSON file of the map as an editor changes it: what it holds now (the project's, or the editor's own changes not
/// yet written), each change made at once on screen and written to the project a moment after the last one, as one
/// undoable step, so a slider's drag or a colour's sweep is one step and the map is checked once.
@MainActor @Observable
final class JSONDraft {
    let path: String
    private let project: MapProject
    /// Changes not yet written.
    private var local: JSONValue?
    /// The file's bytes when the changes not yet written began: if the file changes under them (an undo, another
    /// mode's edit), they're dropped rather than written over it.
    @ObservationIgnored private var base: Data?
    private var action = ""
    private var pending: Task<Void, Never>?
    /// The project's file parsed, kept while its bytes are the same.
    @ObservationIgnored private var parsed: (data: Data?, value: JSONValue?, error: String?) = (nil, nil, nil)

    init(project: MapProject, path: String) {
        self.project = project
        self.path = path
    }

    /// The file as it stands (with any changes not yet written); an empty object if it isn't there or doesn't read.
    var value: JSONValue {
        if let local, project.data(path) == base { return local }
        return file ?? .object([:])
    }

    /// The project's file, parsed (nil if it isn't there or doesn't read).
    var file: JSONValue? {
        let data = project.data(path)
        if data != parsed.data || (data == nil && parsed.value != nil) {
            if let data {
                do { parsed = (data, try JSONValue.parse(data), nil) } catch { parsed = (data, nil, "\(error)") }
            } else {
                parsed = (nil, nil, nil)
            }
        }
        return parsed.value
    }

    /// Whether the file is there.
    var exists: Bool { project.data(path) != nil }

    /// Why the file doesn't read as JSON, if it doesn't (the editor then won't write over it unless asked).
    var parseError: String? {
        _ = file
        return parsed.error
    }

    var canEdit: Bool { !project.isReadOnly && parseError == nil }

    /// Changes the file (on screen now, in the map a moment later), as the undoable step `action`.
    func update(_ action: String, _ body: (inout JSONValue) -> Void) {
        guard canEdit else { return }
        var v = value
        body(&v)
        guard v != value else { return }
        if local == nil || project.data(path) != base { base = project.data(path) }
        local = v
        self.action = action
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.commit()
        }
    }

    /// Sets one value (nil removes it).
    func set(_ path: [LookStep], _ v: JSONValue?, _ action: String) {
        update(action) { $0.set(path, v) }
    }

    /// Writes any changes now.
    func commit() {
        pending?.cancel()
        pending = nil
        guard let local else { return }
        self.local = nil
        guard project.data(path) == base else { return }
        project.setJSON(path, local, action: action)
    }

    /// Replaces the whole file at once (a preset, an import), as one step; not a file that doesn't read.
    func replace(_ v: JSONValue, _ action: String) {
        guard canEdit else { return }
        pending?.cancel()
        pending = nil
        local = nil
        project.setJSON(path, v, action: action)
    }
}

// MARK: - Look's own state, kept while the window switches modes

/// Which of Look's editors is showing and what's selected in each, per open map, so switching to Plan and back finds
/// Look as it was left.
@MainActor @Observable
final class LookState {
    enum Tab: String, CaseIterable, Identifiable {
        case theme, zones, textures, materials, models, yours, catalogue, skins, cast
        var id: String { rawValue }
        var title: String {
            switch self {
            case .theme: "Theme"
            case .zones: "Zones"
            case .textures: "Textures"
            case .materials: "Materials"
            case .models: "Models"
            case .yours: "Your Models"
            case .catalogue: "Bikar's Models"
            case .skins: "Skins"
            case .cast: "Cast"
            }
        }
        var symbol: String {
            switch self {
            case .theme: "sun.haze"
            case .zones: "square.split.diagonal.2x2"
            case .textures: "photo.on.rectangle"
            case .materials: "swatchpalette"
            case .models: "cube"
            case .yours: "tray.full"
            case .catalogue: "shippingbox"
            case .skins: "tshirt"
            case .cast: "person.3"
            }
        }
        var help: String {
            switch self {
            case .theme: "The map's sky, light, fog, ground, road, water and music"
            case .zones: "Stretches of a route with a look of their own, indoor stretches and gates"
            case .textures: "The map's pictures: for its ground, road, sky, models and jerseys"
            case .materials: "How the models' faces are drawn: colours, textures, glow"
            case .models: "The map's own 3D models"
            case .yours: "Models of yours, shared with Bikar Models (~/Documents/Bikar Models), to copy into any map"
            case .catalogue: "Models that come with Bikar, to place on any map"
            case .skins: "Rider kits: colours, jersey pictures and armour"
            case .cast: "The bots who ride the map, and its crowd"
            }
        }
    }

    var tab: Tab = .theme
    var zone: Int?
    var texture: String?
    var material: String?
    var model: String?
    var baseModel: String?
    /// The one chosen in Your Models.
    var yourModel: String?
    var skin: String?
    var rider: Int?
    var showCrowd = false
    /// Textures' "Add" was asked for from another tab (a theme's texture row): Textures opens its file chooser.
    var importing = false
    /// The preview shows the map in 3D (Street View's) rather than the quick look.
    var preview3D = true

    /// The theme's editors and the files' drafts, one per file.
    @ObservationIgnored private var drafts: [String: JSONDraft] = [:]
    func draft(_ project: MapProject, _ path: String) -> JSONDraft {
        if let d = drafts[path] { return d }
        let d = JSONDraft(project: project, path: path)
        drafts[path] = d
        return d
    }

    /// Writes every draft's changes now (before the mode changes or the map closes).
    func commitAll() { for d in drafts.values { d.commit() } }

    private static var states: [UUID: LookState] = [:]
    static func of(_ project: MapProject) -> LookState {
        if let s = states[project.id] { return s }
        let s = LookState()
        states[project.id] = s
        return s
    }

    /// Writes what Look has changed in a map but not yet written, if Look's been opened on it.
    static func commit(_ project: MapProject) { states[project.id]?.commitAll() }

    /// Opens what `path` names (from Check's "Show", or another mode): `theme.json`, `theme.json#zones[2]`,
    /// `materials.json#stone`, `textures/x.png`, `models/x.obj` (or a lighter version), `skins/x.json`, `cast.json`,
    /// `cast.json#riders[3]`, `crowds.json`. Returns whether it knew the path.
    @discardableResult
    func show(path: String) -> Bool {
        let (file, anchor) = path.firstIndex(of: "#").map { (String(path[..<$0]), String(path[path.index(after: $0)...])) } ?? (path, "")
        func index(_ key: String) -> Int? {
            guard anchor.hasPrefix(key + "["), let close = anchor.firstIndex(of: "]") else { return nil }
            return Int(anchor[anchor.index(anchor.startIndex, offsetBy: key.count + 1)..<close])
        }
        switch file {
        case "theme.json":
            if let z = index("zones") { tab = .zones; zone = z } else { tab = .theme }
        case "materials.json":
            tab = .materials
            if !anchor.isEmpty { material = anchor }
        case "cast.json":
            tab = .cast
            showCrowd = false
            if let r = index("riders") { rider = r }
        case "crowds.json":
            tab = .cast
            showCrowd = true
        default:
            switch MapWad.kind(of: file) {
            case .texture(let name)?: tab = .textures; texture = name
            case .model(let name, _)?: tab = .models; model = name
            case .skin(let name)?: tab = .skins; skin = name
            default: return false
            }
        }
        return true
    }
}
