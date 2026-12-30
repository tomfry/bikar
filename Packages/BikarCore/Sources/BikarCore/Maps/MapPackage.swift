#if canImport(Compression)
import Compression
#else
import CZlib
#endif
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

/// A `.bikarmap` package: one file holding `map.json`, any data lumps it names, and the signatures, like a Doom
/// WAD. The container is deliberately simple (a magic, a count, then length-prefixed entries; docs/map-format.md
/// has the byte layout and a Python packer), so any tool in any language can write one. It's only an envelope:
///
/// - the map's **ID** is the SHA-256 of the map.json bytes as stored (`contentHash`);
/// - map.json names every lump with its SHA-256 and size, so that one hash covers the lumps too;
/// - `signatures.json` (outside the hash, or it couldn't hold the signature) signs the ID with the author's key.
///
/// Reading checks the container only; `MapValidation.check` does the rest (hashes, signatures, the map itself).
public struct MapPackage: Sendable {
    public static let fileExtension = "bikarmap"
    public static let magic: [UInt8] = Array("BIKARMAP".utf8)
    public static let containerVersion: UInt32 = 1
    public static let mapEntry = "map.json"
    public static let signaturesEntry = "signatures.json"

    /// map.json exactly as stored. Its SHA-256 is the map's ID.
    public private(set) var mapJSON: Data
    /// The data lumps by name, uncompressed.
    public private(set) var lumps: [String: Data]
    /// Signatures over `signedMessage` (the author's, and anyone vouching for the map).
    public private(set) var signatures: [Signature]

    public struct Signature: Hashable, Sendable {
        /// Ed25519 public key, 32 bytes.
        public var key: Data
        /// 64 bytes.
        public var signature: Data
    }

    public init(mapJSON: Data, lumps: [String: Data] = [:], signatures: [Signature] = []) {
        self.mapJSON = mapJSON
        self.lumps = lumps
        self.signatures = signatures
    }

    /// A package for a map: writes its canonical map.json, with each lump's SHA-256 and size filled in.
    /// Every lump given must be named in `file.world.lumps`, and every one named must be given.
    public init(file: MapFile, lumps: [String: Data] = [:]) throws {
        var file = file
        let named = Set(file.world.lumps.map(\.name))
        if let extra = lumps.keys.sorted().first(where: { !named.contains($0) }) {
            throw MapDecodeError(path: "world.lumps", message: "the lump \"\(extra)\" isn't named in world.lumps")
        }
        for i in file.world.lumps.indices {
            let name = file.world.lumps[i].name
            guard let data = lumps[name] else { throw MapDecodeError(path: "world.lumps[\(i)]", message: "no data given for the lump \"\(name)\"") }
            file.world.lumps[i].sha256 = data.sha256().hex
            file.world.lumps[i].bytes = data.count
        }
        self.init(mapJSON: file.canonicalData, lumps: lumps)
    }

    /// The map's ID on the network: SHA-256 of map.json as stored.
    public var contentHash: Data { mapJSON.sha256() }
    public var contentID: String { contentHash.hex }

    /// What a signature signs: ASCII `bikar-map-v1:` and the content hash in lower-case hex.
    public static func signedMessage(for contentHash: Data) -> Data { Data(("bikar-map-v1:" + contentHash.hex).utf8) }
    public var signedMessage: Data { Self.signedMessage(for: contentHash) }

    /// map.json, read. Throws with where the problem is; warnings for things it ignored.
    public func file() throws -> (MapFile, [MapIssue]) {
        var warnings: [MapIssue] = []
        let f = try MapFile(data: mapJSON, warnings: &warnings)
        return (f, warnings)
    }

    // MARK: Signing

    /// Signed by its author. If map.json doesn't already name this key as the author's, it's set (which makes a
    /// new map.json, so a new ID, and drops signatures made before).
    public func signed(by author: Identity) throws -> MapPackage {
        var (file, _) = try self.file()
        var pkg = self
        let key = author.publicKey.hex
        if file.author.key != key {
            file.author.key = key
            pkg = try MapPackage(file: file, lumps: lumps)
        }
        return pkg.countersigned(by: author)
    }

    /// Adds a signature without touching map.json (a curator vouching for it, or the author re-signing).
    public func countersigned(by identity: Identity) -> MapPackage {
        var pkg = self
        pkg.signatures.removeAll { $0.key == identity.publicKey }
        pkg.signatures.append(Signature(key: identity.publicKey, signature: identity.sign(signedMessage)))
        return pkg
    }

    /// The signatures that verify against this map.json; the rest are forged, or older than a change.
    public func signatureCheck() -> (good: [Signature], bad: [Signature]) {
        let msg = signedMessage
        var good: [Signature] = [], bad: [Signature] = []
        for s in signatures {
            if Identity.verify(s.signature, msg, key: s.key) { good.append(s) } else { bad.append(s) }
        }
        return (good, bad)
    }

    // MARK: The container

    /// The package's bytes. Entries are map.json, then the lumps in the order map.json names them (any others
    /// by name), then signatures.json. Each is deflated if that makes it smaller.
    public func encoded(compress: Bool = true) -> Data {
        var order = [Self.mapEntry]
        let named = (try? file().0.world.lumps.map(\.name)) ?? []
        order += named.filter { lumps[$0] != nil }
        order += lumps.keys.filter { !named.contains($0) }.sorted()
        var entries: [(String, Data)] = order.map { ($0, $0 == Self.mapEntry ? mapJSON : lumps[$0]!) }
        if !signatures.isEmpty { entries.append((Self.signaturesEntry, signaturesJSON)) }

        var out = Data(Self.magic)
        out.appendBE(Self.containerVersion)
        out.appendBE(UInt32(entries.count))
        for (name, raw) in entries {
            let packed = compress ? Self.deflate(raw) : nil
            let useDeflate = packed.map { $0.count < raw.count } ?? false
            let stored = useDeflate ? packed! : raw
            let n = Array(name.utf8)
            out.appendBE(UInt16(n.count))
            out.append(contentsOf: n)
            out.append(useDeflate ? 1 : 0)
            out.appendBE(UInt32(stored.count))
            out.appendBE(UInt32(raw.count))
            out.append(stored)
        }
        return out
    }

    public var signaturesJSON: Data {
        JSONValue.object(["signatures": .array(signatures.map { .object(["key": .string($0.key.hex), "signature": .string($0.signature.hex)]) })]).canonicalData
    }

    public func write(to url: URL, compress: Bool = true) throws { try encoded(compress: compress).write(to: url, options: .atomic) }

    public static func read(contentsOf url: URL, limits: MapLimits = .standard) throws -> MapPackage {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        if let size = attrs?[.size] as? Int, size > limits.packageBytes {
            throw MapPackageError("the file is \(size.formatted()) bytes; packages can be at most \(limits.packageBytes.formatted())")
        }
        return try decode(try Data(contentsOf: url), limits: limits)
    }

    /// Reads a package's container, checking its shape and sizes. Nothing in it is run or trusted yet.
    public static func decode(_ data: Data, limits: MapLimits = .standard) throws -> MapPackage {
        guard data.count <= limits.packageBytes else {
            throw MapPackageError("the file is \(data.count.formatted()) bytes; packages can be at most \(limits.packageBytes.formatted())")
        }
        var r = MapByteReader(data)
        guard let m = r.bytes(8), m.elementsEqual(magic) else { throw MapPackageError("this isn't a Bikar map (a .bikarmap file starts with BIKARMAP)") }
        guard let version = r.u32() else { throw MapPackageError("the file ends inside its header") }
        guard version == containerVersion else {
            throw MapPackageError("the package is container version \(version); this version of Bikar reads version \(containerVersion). Update Bikar to open it.")
        }
        guard let count = r.u32() else { throw MapPackageError("the file ends inside its header") }
        guard count >= 1, count <= limits.entries else { throw MapPackageError("the package has \(count) entries; it must have 1 to \(limits.entries)") }
        var mapJSON: Data?
        var lumps: [String: Data] = [:]
        var sigs: Data?
        var seen = Set<String>()
        var total = 0
        for k in 0..<Int(count) {
            guard let nlen = r.u16(), let nameBytes = r.bytes(Int(nlen)) else { throw MapPackageError("entry \(k + 1): the file ends inside its name") }
            guard let name = String(bytes: nameBytes, encoding: .ascii), isEntryName(name) else {
                throw MapPackageError("entry \(k + 1): its name isn't allowed (1–64 characters: a–z, 0–9, '.', '_' and '-')")
            }
            guard seen.insert(name).inserted else { throw MapPackageError("\(name) appears twice") }
            if k == 0, name != mapEntry { throw MapPackageError("the first entry must be map.json, not \(name)") }
            guard let encoding = r.u8(), let storedLen = r.u32(), let rawLen = r.u32() else { throw MapPackageError("\(name): the file ends inside its header") }
            let cap = name == mapEntry ? limits.mapJSONBytes : limits.lumpBytes
            guard Int(rawLen) <= cap else { throw MapPackageError("\(name) is \(Int(rawLen).formatted()) bytes; it can be at most \(cap.formatted())") }
            total += Int(rawLen)
            guard total <= limits.totalRawBytes else { throw MapPackageError("the package unpacks to more than \(limits.totalRawBytes.formatted()) bytes") }
            guard let stored = r.bytes(Int(storedLen)) else { throw MapPackageError("\(name): the file ends inside its data (it's cut short)") }
            let raw: Data
            switch encoding {
            case 0:
                guard storedLen == rawLen else { throw MapPackageError("\(name): stored and unpacked sizes differ for an entry that isn't compressed") }
                raw = Data(stored)
            case 1:
                guard rawLen > 0, let d = inflate(Data(stored), rawLength: Int(rawLen)) else {
                    throw MapPackageError("\(name): its compressed data is damaged (or isn't the size it says)")
                }
                raw = d
            default:
                throw MapPackageError("\(name): unknown encoding \(encoding) (0 is stored, 1 is deflate)")
            }
            switch name {
            case mapEntry: mapJSON = raw
            case signaturesEntry: sigs = raw
            default: lumps[name] = raw
            }
        }
        guard r.atEnd else { throw MapPackageError("there are \(r.remaining) bytes after the last entry") }
        guard let mapJSON else { throw MapPackageError("there's no map.json") }
        return MapPackage(mapJSON: mapJSON, lumps: lumps, signatures: try sigs.map(parseSignatures) ?? [])
    }

    public static func isEntryName(_ s: String) -> Bool {
        let b = Array(s.utf8)
        guard (1...64).contains(b.count), b[0] != UInt8(ascii: "."), b[0] != UInt8(ascii: "-") else { return false }
        return b.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: "_") || $0 == UInt8(ascii: "-") }
    }

    /// Reads signatures.json.
    public static func parseSignatures(_ data: Data) throws -> [Signature] {
        let path = signaturesEntry
        let v: JSONValue
        do { v = try JSONValue.parse(data, limits: JSONValue.ParseLimits(depth: 4, values: 1000, stringBytes: 256)) } catch {
            throw MapPackageError("\(path) isn't valid JSON (\(error))")
        }
        do {
            var o = try JSONFields(v, path)
            let list = try o.list("signatures") { v, p -> Signature in
                var s = try JSONFields(v, p)
                guard let key = Data(hex: try s.string("key")), key.count == 32 else { throw MapDecodeError(path: s.at("key"), message: "expected 64 hex characters") }
                guard let sig = Data(hex: try s.string("signature")), sig.count == 64 else { throw MapDecodeError(path: s.at("signature"), message: "expected 128 hex characters") }
                return Signature(key: key, signature: sig)
            }
            guard list.count <= 16 else { throw MapDecodeError(path: path, message: "more than 16 signatures") }
            return list
        } catch let e as MapDecodeError {
            throw MapPackageError(e.description)
        }
    }

    // MARK: Deflate (raw RFC 1951, as zlib's deflate with negative window bits)

    #if canImport(Compression)
    public static func deflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        let cap = data.count + data.count / 8 + 1024
        var dst = [UInt8](repeating: 0, count: cap)
        let n = data.withUnsafeBytes { src -> Int in
            guard let base = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_encode_buffer(&dst, cap, base, data.count, nil, COMPRESSION_ZLIB)
        }
        return n > 0 ? Data(dst[0..<n]) : nil
    }

    /// Inflates into exactly `rawLength` bytes; a stream that makes more or fewer is refused.
    public static func inflate(_ data: Data, rawLength: Int) -> Data? {
        guard !data.isEmpty, rawLength > 0 else { return nil }
        var dst = [UInt8](repeating: 0, count: rawLength + 1)
        let n = data.withUnsafeBytes { src -> Int in
            guard let base = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(&dst, rawLength + 1, base, data.count, nil, COMPRESSION_ZLIB)
        }
        return n == rawLength ? Data(dst[0..<n]) : nil
    }
    #else
    // Without Apple's Compression framework (Linux, Android, Windows): zlib itself, which Apple's COMPRESSION_ZLIB is
    // too (raw deflate at level 5, a 32 KB window). Any deflate stream inflates to the same bytes whoever made it, and a
    // map's ID is of its files' own bytes, never the zip's, so a .bikarwad packed here is the same map.

    public static func deflate(_ data: Data) -> Data? {
        guard !data.isEmpty, data.count <= Int(UInt32.max) / 2 else { return nil }
        var z = z_stream()
        guard deflateInit2_(&z, 5, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { deflateEnd(&z) }
        let cap = Int(deflateBound(&z, UInt(data.count)))
        var dst = [UInt8](repeating: 0, count: cap)
        let n = data.withUnsafeBytes { src -> Int in
            guard let base = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return dst.withUnsafeMutableBufferPointer { out -> Int in
                z.next_in = UnsafeMutablePointer(mutating: base)
                z.avail_in = UInt32(data.count)
                z.next_out = out.baseAddress
                z.avail_out = UInt32(cap)
                return CZlib.deflate(&z, Z_FINISH) == Z_STREAM_END ? cap - Int(z.avail_out) : 0
            }
        }
        return n > 0 ? Data(dst[0..<n]) : nil
    }

    /// Inflates into exactly `rawLength` bytes; a stream that makes more or fewer is refused.
    public static func inflate(_ data: Data, rawLength: Int) -> Data? {
        guard !data.isEmpty, rawLength > 0, data.count <= Int(UInt32.max), rawLength < Int(UInt32.max) else { return nil }
        var z = z_stream()
        guard inflateInit2_(&z, -15, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { inflateEnd(&z) }
        var dst = [UInt8](repeating: 0, count: rawLength + 1)
        let n = data.withUnsafeBytes { src -> Int in
            guard let base = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return dst.withUnsafeMutableBufferPointer { out -> Int in
                z.next_in = UnsafeMutablePointer(mutating: base)
                z.avail_in = UInt32(data.count)
                z.next_out = out.baseAddress
                z.avail_out = UInt32(rawLength + 1)
                // The whole stream, and nothing after its end that would make more.
                return CZlib.inflate(&z, Z_FINISH) == Z_STREAM_END ? rawLength + 1 - Int(z.avail_out) : -1
            }
        }
        return n == rawLength ? Data(dst[0..<n]) : nil
    }
    #endif
}

/// The package's container is broken (or too big): the message says how, for a map maker to show.
public struct MapPackageError: Error, CustomStringConvertible, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}

/// Big-endian reads that never run off the end.
private struct MapByteReader {
    let data: [UInt8]
    var i = 0
    init(_ d: Data) { data = [UInt8](d) }
    var atEnd: Bool { i == data.count }
    var remaining: Int { data.count - i }
    mutating func bytes(_ n: Int) -> ArraySlice<UInt8>? {
        guard n >= 0, data.count - i >= n else { return nil }
        defer { i += n }
        return data[i..<(i + n)]
    }
    mutating func u8() -> UInt8? { bytes(1).map { $0.first! } }
    mutating func u16() -> UInt16? { bytes(2).map { $0.reduce(0) { $0 << 8 | UInt16($1) } } }
    mutating func u32() -> UInt32? { bytes(4).map { $0.reduce(0) { $0 << 8 | UInt32($1) } } }
}
