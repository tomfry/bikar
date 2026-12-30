#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

/// A `.bikarwad`: format 2 of Bikar's maps, a zip of one folder of ordinary files (AGENTS.md is the specification).
///
/// ```
/// my-map/
///   map.json  theme.json  props.json  materials.json  cast.json  preview.png  signatures.json  heights.png
///   roadside.json  villages.json  life.json  structures.json  landmarks.json  city-kit.json  signs.json  viewpoints.json
///   chart.json  chart.png (or chart.jpg)
///   models/<name>.obj (and .far.obj, .mid.obj, .distant.obj)  textures/<name>.png  skins/<name>.json  scenes/<name>.json
/// ```
///
/// Only those paths are part of a map. A Mac's extras (`__MACOSX/`, `.DS_Store`), the pictures `bikar map preview`
/// leaves in the folder (`preview-profile.png`, `preview-map.png`) and the maker's own `tools/` folder are skipped,
/// unread; anything else refuses the map.
///
/// **The map's ID** doesn't depend on the container: it's the SHA-256 of the list of its files (`identityList`), so the
/// same map has the same ID zipped, unzipped, or passed file by file, and nobody writes a hash by hand.
public struct MapWad: Sendable, Equatable {
    public static let fileExtension = "bikarwad"
    public static let mapEntry = "map.json"
    public static let signaturesEntry = "signatures.json"
    public static let format = 2
    /// The files that may sit at the top of the folder.
    public static let topFiles: Set<String> = ["map.json", "theme.json", "props.json", "materials.json", "cast.json", "preview.png", "signatures.json", "heights.png",
                                               "roadside.json", "villages.json", "life.json", "structures.json", "landmarks.json", "city-kit.json", "signs.json",
                                               "viewpoints.json", "chart.json", "chart.png", "chart.jpg", "crowds.json"]
    /// Files `bikar map preview` writes beside the map's own, which are never part of it.
    public static let toolFiles: Set<String> = ["preview-profile.png", "preview-map.png"]
    /// The maker's own folder beside the map's files (the scripts or sources it was made with): never part of the map.
    public static let makersFolder = "tools"

    /// Every file of the map by its path in the folder, signatures.json included.
    public private(set) var files: [String: Data]

    /// A map from its files, as they are (`MapValidation.check(wad:)` checks them).
    public init(files: [String: Data]) { self.files = files }

    // MARK: What a path may be

    /// What a file in the folder is.
    public enum Kind: Hashable, Sendable {
        case map, theme, props, materials, cast, preview, signatures
        /// `heights.png`: the ground's heights, as map.json's `world.terrain.base` describes them (HeightGrid).
        case heights
        /// `roadside.json`: the scenes the ride sets down along every road (`RoadsideBook`).
        case roadside
        /// `villages.json`: how the map's villages are built (`VillageBook`).
        case villages
        /// `life.json`: what moves (`LifeBook`).
        case life
        /// `structures.json`: what the roads build by rule, numbered bends and avalanche galleries (`StructureBook`).
        case structures
        /// `landmarks.json`: what the map's landmarks are and where they stand (`LandmarkBook`).
        case landmarks
        /// `city-kit.json`: how a city is raised from its footprints (`CityKit`).
        case cityKit
        /// `signs.json`: how the map's signs are drawn (`SignKit`).
        case signs
        /// `viewpoints.json`: the roadside's viewpoints and picnic spots (`RoadsideBoards`).
        case viewpoints
        /// `chart.json`: the drawn map (`ChartBook`), and its picture, `chart.png` or `chart.jpg`.
        case chart
        case chartPicture
        /// `crowds.json`: the map's own crowd, by country (`CrowdBook`).
        case crowds
        /// `models/<name>.obj`, or one of its lighter versions (`models/<name>.far.obj`, `.mid.obj`, `.distant.obj`).
        case model(name: String, level: ModelLevel)
        case texture(name: String)
        case skin(name: String)
        /// `scenes/<name>.json`: a layout of models that props.json places as one (`PropScene`).
        case scene(name: String)
        /// `billboards/<name>.jpg` or `.png`: a picture props.json's billboards show (its file name, extension and all).
        case billboard(name: String)
    }

    /// The kind of file a path is, or nil if it isn't part of a map.
    public static func kind(of path: String) -> Kind? {
        switch path {
        case "map.json": return .map
        case "theme.json": return .theme
        case "props.json": return .props
        case "materials.json": return .materials
        case "cast.json": return .cast
        case "preview.png": return .preview
        case "signatures.json": return .signatures
        case "heights.png": return .heights
        case "roadside.json": return .roadside
        case "villages.json": return .villages
        case "life.json": return .life
        case "structures.json": return .structures
        case "landmarks.json": return .landmarks
        case "city-kit.json": return .cityKit
        case "signs.json": return .signs
        case "viewpoints.json": return .viewpoints
        case "chart.json": return .chart
        case "chart.png", "chart.jpg": return .chartPicture
        case "crowds.json": return .crowds
        default: break
        }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let file = parts[1]
        switch parts[0] {
        case "models":
            guard file.hasSuffix(".obj") else { break }
            let stem = file.dropLast(4)
            for level in ModelLevel.allCases where level != .near && stem.hasSuffix(level.rawValue) {
                let name = stem.dropLast(level.rawValue.count)
                return isName(name) ? .model(name: String(name), level: level) : nil
            }
            if isName(stem) { return .model(name: String(stem), level: .near) }
        case "textures":
            if file.hasSuffix(".png"), isName(file.dropLast(4)) { return .texture(name: String(file)) }
        case "skins":
            if file.hasSuffix(".json"), isName(file.dropLast(5)) { return .skin(name: String(file.dropLast(5))) }
        case "scenes":
            if file.hasSuffix(".json"), isName(file.dropLast(5)) { return .scene(name: String(file.dropLast(5))) }
        case "billboards":
            if file.hasSuffix(".jpg") || file.hasSuffix(".png"), isName(file.dropLast(4)) { return .billboard(name: String(file)) }
        default: break
        }
        return nil
    }

    /// A file's own name (before its extension): 1–64 of `a–z 0–9 - _`, starting with a letter or digit. Lower case
    /// only, so two names can never be one file on a disk that ignores case.
    public static func isName<S: StringProtocol>(_ s: S) -> Bool {
        let b = Array(s.utf8)
        guard (1...64).contains(b.count), b[0] != UInt8(ascii: "-"), b[0] != UInt8(ascii: "_") else { return false }
        return b.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: "_") }
    }

    /// Paths that are skipped wherever they turn up: a Mac's extras, the preview tool's pictures and the maker's own
    /// `tools/` folder.
    public static func isSkipped(_ path: String) -> Bool {
        MapZip.isSkipped(path) || toolFiles.contains(path) || path == makersFolder || path.hasPrefix(makersFolder + "/")
    }

    /// Why a path can't be in a map, or nil if it can.
    public static func pathProblem(_ path: String) -> String? {
        if kind(of: path) != nil { return nil }
        if path.lowercased() != path, kind(of: path.lowercased()) != nil { return "names are lower case: \(path.lowercased())" }
        return "isn't part of a map: a map holds map.json, theme.json, props.json, materials.json, cast.json, preview.png, signatures.json, heights.png, "
            + "roadside.json, villages.json, life.json, structures.json, landmarks.json, city-kit.json, signs.json, viewpoints.json, chart.json, "
            + "chart.png or chart.jpg, crowds.json, models/<name>.obj "
            + "(and its .far.obj, .mid.obj, .distant.obj and .hi.obj), textures/<name>.png, skins/<name>.json, scenes/<name>.json and "
            + "billboards/<name>.jpg or .png (names of a–z, 0–9, - and _)"
    }

    /// A model's versions: the model itself, its lighter ones, and its most detailed (`.hi`, drawn on Ultra in its
    /// place), by their files' suffix before `.obj`.
    public enum ModelLevel: String, CaseIterable, Sendable {
        case near = "", far = ".far", mid = ".mid", distant = ".distant", hi = ".hi"
    }

    /// The model a model's file counts as (AGENTS.md, "Limits"): its lighter versions and its bakes for particular
    /// routes (`<name>--<route>`, as landmarks.json's `fitted` names them; a ride draws one) are the same model.
    public static func family(_ name: String) -> String {
        name.range(of: "--").map { String(name[..<$0.lowerBound]) } ?? name
    }

    // MARK: Reading

    /// A `.bikarwad`'s bytes: the zip read under MapZip's rules, then every path checked against the folder's layout.
    public static func decode(_ data: Data, limits: MapWadLimits = .standard) throws -> MapWad {
        let raw: [String: Data]
        do { raw = try MapZip.read(data, limits: limits.zip) } catch let e as MapZip.ZipError {
            throw MapWadError(e.message)
        }
        var files: [String: Data] = [:]
        for (path, d) in raw where !isSkipped(path) {
            if let p = pathProblem(path) { throw MapWadError("\(path) \(p)") }
            files[path] = d
        }
        return MapWad(files: files)
    }

    /// A map's folder, read under the same rules as a zip: the same paths, sizes and counts, no links, and the Mac's
    /// extras and the preview tool's pictures skipped.
    public static func read(folder: URL, limits: MapWadLimits = .standard) throws -> MapWad {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey]
        let root = folder.standardizedFileURL.resolvingSymlinksInPath()
        guard (try? root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { throw MapWadError("\(folder.path) isn't a folder") }
        guard let walk = fm.enumerator(at: root, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in false }) else {
            throw MapWadError("\(folder.path) can't be read")
        }
        var files: [String: Data] = [:]
        var seen = 0, total = 0
        let base = root.path.hasSuffix("/") ? root.path : root.path + "/"
        while let item = walk.nextObject() as? URL {
            seen += 1
            guard seen <= limits.zip.records else { throw MapWadError("the folder has more than \(limits.zip.records) things in it") }
            let full = item.standardizedFileURL.path
            guard full.hasPrefix(base) else { continue }
            let path = String(full.dropFirst(base.count))
            let v = try item.resourceValues(forKeys: Set(keys))
            if isSkipped(path) {
                if v.isDirectory == true { walk.skipDescendants() }
                continue
            }
            if v.isSymbolicLink == true { throw MapWadError("\(path) is a link, which isn't allowed") }
            if v.isDirectory == true {
                guard ["models", "textures", "skins", "scenes", "billboards"].contains(path) else {
                    throw MapWadError("\(path)/ isn't a folder a map has (models/, textures/, skins/, scenes/ and billboards/)")
                }
                continue
            }
            guard v.isRegularFile == true else { throw MapWadError("\(path) isn't an ordinary file") }
            if let p = pathProblem(path) { throw MapWadError("\(path) \(p)") }
            let size = v.fileSize ?? 0
            let cap = path == mapEntry ? limits.zip.mapJSONBytes : limits.zip.entryBytes
            guard size <= cap else { throw MapWadError("\(path) is \(size.formatted()) bytes; it can be at most \(cap.formatted())") }
            total += size
            guard total <= limits.zip.totalRawBytes else { throw MapWadError("the map's files add up to more than \(limits.zip.totalRawBytes.formatted()) bytes") }
            guard files.count < limits.zip.files else { throw MapWadError("the map has more than \(limits.zip.files) files") }
            let data = try Data(contentsOf: item)
            guard data.count <= cap else { throw MapWadError("\(path) grew while it was read") }
            files[path] = data
        }
        return MapWad(files: files)
    }

    /// A folder or a `.bikarwad` file.
    public static func read(contentsOf url: URL, limits: MapWadLimits = .standard) throws -> MapWad {
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { return try read(folder: url, limits: limits) }
        if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > limits.zip.fileBytes {
            throw MapWadError("the file is \(size.formatted()) bytes; a map can be at most \(limits.zip.fileBytes.formatted())")
        }
        return try decode(try Data(contentsOf: url), limits: limits)
    }

    // MARK: Writing

    /// The `.bikarwad`'s bytes: every file as it is, so its ID is the folder's.
    public func zipped() -> Data { MapZip.write(files) }

    public func write(to url: URL) throws { try zipped().write(to: url, options: .atomic) }

    /// Writes the files into a folder (made if need be), as they are.
    public func writeFolder(_ url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        for (path, data) in files {
            guard MapWad.kind(of: path) != nil else { continue }
            let file = url.appendingPathComponent(path)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        }
    }

    // MARK: Identity

    /// What the map's ID is the hash of: a line for every file but signatures.json, sorted by path (byte order),
    /// each `<path> <size in bytes> <SHA-256 in lower-case hex>` and a line feed. AGENTS.md has a Python version.
    public var identityList: Data {
        var out = Data()
        let paths = files.keys.filter { $0 != MapWad.signaturesEntry }.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
        for path in paths {
            let d = files[path]!
            out.append(contentsOf: Array("\(path) \(d.count) \(d.sha256().hex)\n".utf8))
        }
        return out
    }

    /// The map's ID: the SHA-256 of `identityList`.
    public var contentHash: Data { identityList.sha256() }
    public var contentID: String { contentHash.hex }

    // MARK: Signing (the same signatures.json, and the same message, as format 1)

    public var signedMessage: Data { MapPackage.signedMessage(for: contentHash) }

    public func signatures() throws -> [MapPackage.Signature] {
        guard let d = files[MapWad.signaturesEntry] else { return [] }
        return try MapPackage.parseSignatures(d)
    }

    /// The signatures that verify against this map's ID; the rest are forged, or older than a change.
    public func signatureCheck() -> (good: [MapPackage.Signature], bad: [MapPackage.Signature]) {
        let msg = signedMessage
        var good: [MapPackage.Signature] = [], bad: [MapPackage.Signature] = []
        for s in (try? signatures()) ?? [] {
            if Identity.verify(s.signature, msg, key: s.key) { good.append(s) } else { bad.append(s) }
        }
        return (good, bad)
    }

    /// Signed by its author: map.json must already name this key as `author.key` (otherwise the signature couldn't
    /// cover it; `bikar map sign` sets it first). Earlier signatures that still verify are kept.
    public func countersigned(by identity: Identity) -> MapWad {
        var sigs = signatureCheck().good
        sigs.removeAll { $0.key == identity.publicKey }
        sigs.append(MapPackage.Signature(key: identity.publicKey, signature: identity.sign(signedMessage)))
        var out = self
        out.files[MapWad.signaturesEntry] = MapPackage(mapJSON: Data(), signatures: sigs).signaturesJSON
        return out
    }

    /// The same map with one file changed (a new ID, and no signatures: they were over the old one).
    public func replacing(_ path: String, with data: Data) -> MapWad {
        var out = self
        out.files[path] = data
        out.files[MapWad.signaturesEntry] = nil
        return out
    }
}

/// How big and how many, for a `.bikarwad` (AGENTS.md, "Limits").
public struct MapWadLimits: Sendable {
    public var zip = MapZip.Limits.standard
    /// Models, each counted with its lighter versions and its bakes for particular routes (`MapWad.family`).
    public var models = 128
    public var textures = 128
    public var skins = 32
    public var scenes = 128
    public var castRiders = 32
    /// Every texture decoded, at 4 bytes a pixel.
    public var textureBytes = 64 << 20
    public var skinBytes = 64 * 1024
    public var castBytes = 4 << 20
    public var props = 20_000
    public var materials = 4_096
    /// The triangles of the map's own models once they're all placed, each copy in full, on its busiest route
    /// (`MapPlacedTriangles`): over it is a warning, and a ride may leave copies out.
    public var placedTriangles = 5_000_000
    public static let standard = MapWadLimits()
    public init() {}
}

/// Why a `.bikarwad` (or its folder) couldn't be read.
public struct MapWadError: Error, CustomStringConvertible, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}

// MARK: - PNG

/// The size a PNG says it is (its IHDR), without decoding it.
public enum PNGHeader {
    public static func size(_ d: Data) -> (width: Int, height: Int)? {
        let b = [UInt8](d.prefix(24))
        guard b.count == 24, b[0..<8].elementsEqual([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
              b[8..<16].elementsEqual([0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52]) else { return nil }
        func u32(_ i: Int) -> Int { Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3]) }
        let w = u32(16), h = u32(20)
        guard w > 0, h > 0, w < 1 << 20, h < 1 << 20 else { return nil }
        return (w, h)
    }
}
