import Foundation
import BikarCore

// The gallery's index (gallery.json; docs/map-gallery.md) as `bikar gallery` reads, signs and writes it.

func galleryPublish(_ file: URL, signer: Identity) throws -> Int32 {
    var doc = try galleryLoad(file, creating: false)
    let trusted = ModerationBook.maintainerKeys + [signer.publicKey.hex]
    let curators = galleryArray(doc["curators"]).compactMap { try? MapGallery.Curator(json: $0, "curator") }
    let badCurators = curators.filter { !$0.isValid(trusting: [signer.publicKey.hex]) }
    if !badCurators.isEmpty {
        return galleryFail("These curators' certificates aren't signed by this key: \(badCurators.map(\.name).joined(separator: ", ")). Vouch for them again (`bikar gallery curator <key> --name …`) or remove them.")
    }
    let ratings = doc["ratings"].flatMap { try? GalleryRatings(json: $0) }
    var maps: [JSONValue] = []
    for v in galleryArray(doc["maps"]) {
        var e = try galleryEntry(v)
        if e.status == .community, !curators.contains(where: { $0.key == e.reviewer && $0.isValid(trusting: trusted) }) {
            return galleryFail("\(e.name) is a community map, but its reviewer isn't a curator this key vouches for. Countersign it as a maintainer and add it again, or vouch for the curator.")
        }
        // The previous version's rating, as the latest summary has it.
        if let p = e.previous, let r = ratings?.maps[p.id] { e.previous = .init(id: p.id, version: p.version, mean: r.mean, count: r.count) }
        maps.append(e.json)
    }
    doc["maps"] = .array(maps)
    let signed = MapGallery.published(doc, by: signer)
    try gallerySave(signed, to: file)
    let back = try MapGallery.read(Data(contentsOf: file), trusting: [signer.publicKey.hex])
    print("gallery v\(back.serial): \(back.maps.count) map(s), \(back.curators.count) curator(s), signed by \(Identity.shortID(signer.publicKey)) → \(file.path)")
    for p in back.problems { print("    problem: \(p)") }
    print("    upload the maps and previews first, then: hs filemanager upload app/gallery.json bikar/app/gallery.json --account=<your-account> (from website/hubspot)")
    galleryWarnUntrusted(signer.publicKey.hex)
    return 0
}

func galleryFail(_ s: String) -> Int32 {
    FileHandle.standardError.write(Data((s + "\n").utf8))
    return 1
}

func galleryWarnUntrusted(_ key: String) {
    if !ModerationBook.maintainerKeys.contains(key) {
        print("    note: this build doesn't list \(Identity.shortID(Data(hex: key) ?? Data())) in ModerationBook.maintainerKeys, so apps ignore an index it signs")
    }
}

/// The index as JSON (an empty one if there's no file yet and `creating`).
func galleryLoad(_ file: URL, creating: Bool) throws -> [String: JSONValue] {
    guard let data = try? Data(contentsOf: file) else {
        if creating { return MapGallery.emptyDocument() }
        throw MapGallery.Failure("No gallery at \(file.path) (pass --gallery <file>, or add a map to start one).")
    }
    guard case .object(let doc) = try JSONValue.parse(data), doc["format"] == .string(MapGallery.format) else {
        throw MapGallery.Failure("\(file.path) isn't a gallery (format \(MapGallery.format)).")
    }
    return doc
}

func gallerySave(_ doc: [String: JSONValue], to file: URL) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data((GalleryLayout.text(.object(doc), indent: 0) + "\n").utf8).write(to: file, options: .atomic)
}

func galleryEntry(_ v: JSONValue) throws -> MapGallery.Entry { try MapGallery.Entry(json: v, "entry") }
func galleryArray(_ v: JSONValue?) -> [JSONValue] { if case .array(let a)? = v { a } else { [] } }
func galleryString(_ v: JSONValue, _ k: String) -> String? { if case .object(let o) = v, case .string(let s)? = o[k] { s } else { nil } }
func galleryNumber(_ v: JSONValue, _ k: String) -> Double? { if case .object(let o) = v, case .number(let n)? = o[k] { n } else { nil } }

/// gallery.json laid out for people (the signatures are over its canonical form, so the layout is free): objects one
/// member a line in a sensible order, short ones and lists of numbers on one line.
enum GalleryLayout {
    static let order = ["format", "version", "serial", "issued", "updated", "maintainer", "signature", "curators", "tallies", "maps", "ratings", "by"]
    /// A map's entry (or a route, a curator): who and what first, the long lists last.
    static let entryOrder = ["id", "slug", "name", "version", "author", "key", "status", "reviewer", "license", "added", "since", "tags", "bytes",
                             "urls", "url", "sha256", "preview", "kind", "start", "end", "length", "climb", "previous", "mean", "count", "segments",
                             "blurb", "routes", "profile", "maintainer", "signature"]

    static func text(_ v: JSONValue, indent: Int) -> String {
        let flat = String(decoding: v.canonicalData, as: UTF8.self)
        switch v {
        case .array(let a):
            if a.allSatisfy(isScalar) || indent + flat.count <= 110 {
                return oneLine(v)
            }
            let pad = String(repeating: " ", count: indent + 2)
            return "[\n" + a.map { pad + text($0, indent: indent + 2) }.joined(separator: ",\n") + "\n" + String(repeating: " ", count: indent) + "]"
        case .object(let o):
            if indent + flat.count <= 110 { return oneLine(v) }
            let pad = String(repeating: " ", count: indent + 2)
            return "{\n" + keys(o).map { pad + quote($0) + ": " + text(o[$0]!, indent: indent + 2) }.joined(separator: ",\n")
                + "\n" + String(repeating: " ", count: indent) + "}"
        default:
            return flat
        }
    }

    static func isScalar(_ v: JSONValue) -> Bool {
        switch v {
        case .array, .object: false
        default: true
        }
    }

    static func oneLine(_ v: JSONValue) -> String {
        switch v {
        case .array(let a): return "[" + a.map(oneLine).joined(separator: ", ") + "]"
        case .object(let o): return o.isEmpty ? "{}" : "{ " + keys(o).map { quote($0) + ": " + oneLine(o[$0]!) }.joined(separator: ", ") + " }"
        default: return String(decoding: v.canonicalData, as: UTF8.self)
        }
    }

    static func keys(_ o: [String: JSONValue]) -> [String] {
        let order = o["format"] != nil ? Self.order : entryOrder
        return o.keys.sorted { a, b in
            let ia = order.firstIndex(of: a) ?? order.count, ib = order.firstIndex(of: b) ?? order.count
            return ia != ib ? ia < ib : a < b
        }
    }

    static func quote(_ s: String) -> String { String(decoding: JSONValue.string(s).canonicalData, as: UTF8.self) }
}
