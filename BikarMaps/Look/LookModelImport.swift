import Foundation
import BikarCore

/// Bringing OBJ models into a map: files chosen together are grouped into models by name (`gate.obj` with
/// `gate.far.obj`, `gate.mid.obj`, `gate.distant.obj`, its lighter versions, and `gate.hi.obj`, its most detailed), each read through the same bounded
/// reader the ride uses, and the colours an `.mtl` file beside them gives their materials offered for materials.json.
enum LookModelImport {
    /// A file chosen: its name as it was (`Gate.far.obj`) and its bytes.
    struct Source: Sendable {
        var name: String
        var data: Data
    }

    /// One model to add: its name in the map, its versions' files, what they hold, and what's wrong.
    struct Planned: Identifiable, Sendable {
        var id: String { name }
        /// The name it'll have in models/ (editable before it's added).
        var name: String
        /// Its versions' OBJ bytes by level.
        var versions: [MapWad.ModelLevel: Data] = [:]
        var triangles: [MapWad.ModelLevel: Int] = [:]
        /// The materials its faces use.
        var materials: Set<String> = []
        /// Problems that stop a version being added (it doesn't read, it's over the limits), and notes.
        var problems: [String] = []
        var notes: [String] = []
        var size: SIMD3<Float> = .zero

        var ok: Bool { problems.isEmpty && versions[.near] != nil }

        /// The files it adds to the map.
        func files(named n: String) -> [String: Data] {
            var out: [String: Data] = [:]
            for (level, data) in versions { out["models/" + n + level.rawValue + ".obj"] = data }
            return out
        }
    }

    /// A version's level from a file's stem (`gate.far`, `gate-far`, `gate_far`), and the stem without it.
    static func level(of stem: String) -> (String, MapWad.ModelLevel) {
        let lower = stem.lowercased()
        // Its most detailed version only as a map writes it: a model may well be called `sky-hi`.
        if lower.hasSuffix(".hi") { return (String(stem.dropLast(3)), .hi) }
        for level in [MapWad.ModelLevel.far, .mid, .distant] {
            let word = String(level.rawValue.dropFirst())
            for sep in [".", "-", "_"] where lower.hasSuffix(sep + word) {
                return (String(stem.dropLast(word.count + 1)), level)
            }
        }
        return (stem, .near)
    }

    /// The models in `sources` (OBJ files, and any MTL files with them), named for the map and checked; `taken` is the
    /// map's model names already in use (a new one gets `-2` added).
    static func plan(_ sources: [Source], taken: Set<String>) -> [Planned] {
        var byName: [String: Planned] = [:]
        var order: [String] = []
        var used = taken
        // Names given in this batch, by the source's own stem.
        var given: [String: String] = [:]
        for s in sources where s.name.lowercased().hasSuffix(".obj") {
            let stem = String(s.name.dropLast(4))
            let (base, level) = level(of: stem)
            let key = base.lowercased()
            if given[key] == nil {
                let n = LookPictures.unique(LookPictures.name(from: base), taken: used)
                given[key] = n
                used.insert(n)
                order.append(n)
                byName[n] = Planned(name: n)
            }
            let n = given[key]!
            var p = byName[n]!
            if p.versions[level] != nil { p.notes.append("\(s.name): a second \(label(level)) version; the first is kept") }
            else {
                do {
                    let obj = try OBJModel.read(s.data, limits: level == .near || level == .hi ? .model : .far)
                    p.versions[level] = s.data
                    p.triangles[level] = obj.triangles
                    p.materials.formUnion(obj.materials)
                    if level == .near { let b = obj.bounds; p.size = b.hi - b.lo }
                    for w in obj.warnings.prefix(3) { p.notes.append("\(s.name): \(w)") }
                    if obj.triangles == 0 { p.problems.append("\(s.name) has no faces") }
                } catch {
                    p.problems.append("\(s.name) doesn't read: \(error)")
                }
            }
            byName[n] = p
        }
        for n in order where byName[n]!.versions[.near] == nil && byName[n]!.problems.isEmpty {
            byName[n]!.problems.append("Only lighter versions: add the full model (\(n).obj) with them")
        }
        return order.map { byName[$0]! }
    }

    static func label(_ level: MapWad.ModelLevel) -> String {
        switch level {
        case .near: "full"
        case .far: "far"
        case .mid: "mid"
        case .distant: "distant"
        case .hi: "hi (Ultra)"
        }
    }

    // MARK: MTL

    /// A material an MTL file describes: its diffuse colour (`Kd`, 0–1 in sRGB as Blender writes it), whether it
    /// glows (`Ke` brighter than black), and its picture's file name (`map_Kd`).
    struct MTLMaterial: Equatable, Sendable {
        var colour: UInt32?
        var glow = false
        var picture: String?
    }

    /// The materials in MTL text, by name.
    static func mtl(_ data: Data) -> [String: MTLMaterial] {
        var out: [String: MTLMaterial] = [:]
        var current: String?
        for raw in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let key = parts.first else { continue }
            switch key {
            case "newmtl":
                current = parts.count > 1 ? parts[1...].joined(separator: " ") : nil
                if let c = current { out[c] = MTLMaterial() }
            case "Kd" where parts.count >= 4:
                if let c = current, let r = Double(parts[1]), let g = Double(parts[2]), let b = Double(parts[3]) {
                    func byte(_ x: Double) -> UInt32 { UInt32((min(max(x, 0), 1) * 255).rounded()) }
                    out[c]?.colour = byte(r) << 16 | byte(g) << 8 | byte(b)
                }
            case "Ke" where parts.count >= 4:
                if let c = current, let r = Double(parts[1]), let g = Double(parts[2]), let b = Double(parts[3]), r + g + b > 0.05 { out[c]?.glow = true }
            case "map_Kd" where parts.count >= 2:
                // Just the file's name, whichever way its path was written (`C:\art\lamp.png`, `art/lamp.png`).
                if let c = current { out[c]?.picture = parts.last!.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) }
            default: break
            }
        }
        return out
    }

    /// materials.json's entries for the materials `models` use that it hasn't got, from the MTL files' colours (white
    /// where there's none; the game's own names, tints and looks, left out: they need none).
    static func materials(for models: [Planned], mtl: [String: MTLMaterial], existing: Set<String>) -> [String: JSONValue] {
        var out: [String: JSONValue] = [:]
        for m in models where m.ok {
            for name in m.materials.sorted() where !existing.contains(name) && out[name] == nil && ModelNames.isValid(name) {
                guard let mt = mtl[name] else { continue }
                var o: [String: JSONValue] = ["color": .string(MapColour.hex(mt.colour ?? 0xFFFFFF))]
                if mt.glow { o["glow"] = .number(1) }
                out[name] = .object(o)
            }
        }
        return out
    }
}
