import Foundation

/// The zip a `.bikarwad` is: Bikar's own small reader and writer, with no third-party code, because a zip from a
/// stranger is where file tricks hide. The rules are AGENTS.md's ("What a `.bikarwad` is", "Limits"):
///
/// - only stored and deflate entries (deflate through Apple's Compression framework, or zlib where there isn't one); no encryption, no zip64, no
///   archives split over disks;
/// - no links, absolute paths, `..`, backslashes or empty parts in a name, nothing but printable ASCII, and no name
///   twice;
/// - the file must be laid out the ordinary way, with nothing that can be read two ways: entries one after another
///   from the first byte, each local header agreeing with its central directory record, then the central directory,
///   then its end record (and any comment) to the last byte. No gaps, overlaps or prepended bytes;
/// - every size and count is checked against the limits before anything is inflated, and each entry must inflate to
///   exactly its stated size with the right CRC-32 (no zip bombs);
/// - `__MACOSX/` and `.DS_Store` entries are skipped, unread, so a Mac's **Compress** makes a working file; folder
///   entries are skipped too;
/// - a zip whose files all sit inside one folder (what compressing the folder itself makes) is read as that folder.
///
/// Which paths a map may hold is `MapWad`'s rule, not the container's.
public enum MapZip {
    public struct Limits: Sendable {
        /// The whole file.
        public var fileBytes = 64 << 20
        /// Records in the central directory, skipped ones included (a Mac's `__MACOSX` doubles them).
        public var records = 2048
        /// Files read (not skipped).
        public var files = 512
        /// Everything read, unzipped.
        public var totalRawBytes = 128 << 20
        /// One file, unzipped.
        public var entryBytes = 16 << 20
        /// `map.json`, unzipped.
        public var mapJSONBytes = 4 << 20
        public static let standard = Limits()
        public init() {}
    }

    public struct ZipError: Error, CustomStringConvertible, Sendable {
        public var message: String
        public init(_ message: String) { self.message = message }
        public var description: String { message }
    }

    /// Whether these bytes start like a zip (a local file header, or an empty zip's end record).
    public static func looksLikeZip(_ data: Data) -> Bool {
        let b = [UInt8](data.prefix(4))
        return b == [0x50, 0x4B, 0x03, 0x04] || b == [0x50, 0x4B, 0x05, 0x06]
    }

    // MARK: Reading

    /// The files in a zip by path (any one top folder taken off), unzipped and checked. Throws on anything outside
    /// the rules above, saying what.
    public static func read(_ data: Data, limits: Limits = .standard) throws -> [String: Data] {
        guard data.count <= limits.fileBytes else {
            throw ZipError("the file is \(data.count.formatted()) bytes; a map can be at most \(limits.fileBytes.formatted())")
        }
        let b = [UInt8](data)
        let n = b.count
        func u16(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }

        // The end record: the last one whose comment runs exactly to the end of the file.
        guard n >= 22 else { throw ZipError("this isn't a zip (it's too short)") }
        var eocd = -1
        var i = n - 22
        let lowest = max(0, n - 22 - 0xFFFF)
        while i >= lowest {
            if b[i] == 0x50, b[i + 1] == 0x4B, b[i + 2] == 0x05, b[i + 3] == 0x06, i + 22 + u16(i + 20) == n { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError("this isn't a zip (no end of central directory record)") }
        if eocd >= 20, u32(eocd - 20) == 0x0706_4B50 { throw ZipError("it's a zip64 file; maps are far smaller than that needs, so it isn't read") }
        let disk = u16(eocd + 4), cdDisk = u16(eocd + 6), here = u16(eocd + 8), total = u16(eocd + 10)
        let cdSize = u32(eocd + 12), cdOffset = u32(eocd + 16)
        guard disk == 0, cdDisk == 0, here == total else { throw ZipError("it's a zip split over several files, which isn't read") }
        guard total != 0xFFFF, cdSize != 0xFFFF_FFFF, cdOffset != 0xFFFF_FFFF else { throw ZipError("it's a zip64 file, which isn't read") }
        guard total <= limits.records else { throw ZipError("the zip has \(total) entries; at most \(limits.records)") }
        guard cdOffset + cdSize == eocd else {
            throw ZipError("the zip's central directory isn't where its end record says (bytes before or after it)")
        }

        struct Record {
            var name: String
            var flags: Int
            var method: Int
            var crc: UInt32
            var stored: Int
            var raw: Int
            var offset: Int
            var mode: Int?
        }
        var records: [Record] = []
        var p = cdOffset
        for k in 0..<total {
            guard p + 46 <= eocd, u32(p) == 0x0201_4B50 else { throw ZipError("entry \(k + 1): its central directory record is damaged") }
            let madeBy = u16(p + 4) >> 8
            let nameLen = u16(p + 28), extraLen = u16(p + 30), commentLen = u16(p + 32)
            let next = p + 46 + nameLen + extraLen + commentLen
            guard next <= eocd else { throw ZipError("entry \(k + 1): its central directory record runs past the directory") }
            guard u16(p + 34) == 0 else { throw ZipError("entry \(k + 1): it's on another disk") }
            let name = try entryName(b[(p + 46)..<(p + 46 + nameLen)], k)
            let stored = u32(p + 20), raw = u32(p + 24), offset = u32(p + 42)
            guard stored != 0xFFFF_FFFF, raw != 0xFFFF_FFFF, offset != 0xFFFF_FFFF else { throw ZipError("\(name): it's a zip64 entry, which isn't read") }
            // Unix and macOS record the file's mode in the top half of the external attributes: no links.
            let mode = madeBy == 3 || madeBy == 19 ? u32(p + 38) >> 16 : nil
            records.append(Record(name: name, flags: u16(p + 8), method: u16(p + 10), crc: UInt32(u32(p + 16)), stored: stored, raw: raw,
                                  offset: offset, mode: mode))
            p = next
        }
        guard p == eocd else { throw ZipError("the central directory has bytes after its last record") }

        // The entries, in the order they lie in the file: one after another from the first byte, each where the last
        // ended, the last ending where the central directory starts.
        var seen = Set<String>()
        var spans: [(start: Int, record: Int)] = records.indices.map { (records[$0].offset, $0) }
        spans.sort { $0.start < $1.start }
        var at = 0
        var dataStart = [Int](repeating: 0, count: records.count)
        for (start, k) in spans {
            let r = records[k]
            guard seen.insert(r.name).inserted else { throw ZipError("\(r.name) appears twice") }
            guard start == at else {
                throw ZipError(start < at ? "\(r.name) overlaps the entry before it" : "there are bytes before \(r.name) that belong to no entry")
            }
            if r.flags & 0x0001 != 0 || r.flags & 0x0040 != 0 || r.flags & 0x2000 != 0 { throw ZipError("\(r.name) is encrypted, which isn't read") }
            guard r.method == 0 || r.method == 8 else {
                throw ZipError("\(r.name) is compressed with method \(r.method); only stored (0) and deflate (8) are read")
            }
            if let mode = r.mode, mode & 0o170000 == 0o120000 { throw ZipError("\(r.name) is a link, which isn't allowed") }
            guard start + 30 <= cdOffset, u32(start) == 0x0403_4B50 else { throw ZipError("\(r.name): its local header is damaged") }
            let lFlags = u16(start + 6), lMethod = u16(start + 8)
            let lNameLen = u16(start + 26), lExtraLen = u16(start + 28)
            let body = start + 30 + lNameLen + lExtraLen
            guard body <= cdOffset, b[(start + 30)..<(start + 30 + lNameLen)].elementsEqual(r.name.utf8) else {
                throw ZipError("\(r.name): its local header names another file")
            }
            guard lFlags == r.flags, lMethod == r.method else { throw ZipError("\(r.name): its local header and its directory record disagree") }
            let descriptor = r.flags & 0x0008 != 0
            if !descriptor {
                guard UInt32(u32(start + 14)) == r.crc, u32(start + 18) == r.stored, u32(start + 22) == r.raw else {
                    throw ZipError("\(r.name): its local header and its directory record give different sizes")
                }
            }
            var end = body + r.stored
            guard end <= cdOffset else { throw ZipError("\(r.name): its data runs into the central directory") }
            if descriptor {
                // The sizes after the data (what streaming zippers, a Mac's Compress among them, write): with or
                // without their signature, and the same as the directory's.
                var d = end
                if d + 4 <= cdOffset, u32(d) == 0x0807_4B50 { d += 4 }
                guard d + 12 <= cdOffset, UInt32(u32(d)) == r.crc, u32(d + 4) == r.stored, u32(d + 8) == r.raw else {
                    throw ZipError("\(r.name): the sizes after its data don't match its directory record")
                }
                end = d + 12
            }
            dataStart[k] = body
            at = end
        }
        guard at == cdOffset else { throw ZipError("there are bytes after the last entry that belong to no entry") }

        // What's read: files, not folders or a Mac's extras.
        var kept: [Int] = []
        for (k, r) in records.enumerated() {
            if r.name.hasSuffix("/") {
                guard r.raw == 0 else { throw ZipError("\(r.name) is a folder with data in it") }
                continue
            }
            if isSkipped(r.name) { continue }
            kept.append(k)
        }
        guard kept.count <= limits.files else { throw ZipError("the map has \(kept.count) files; at most \(limits.files)") }

        // One folder round everything is taken off.
        let names = kept.map { records[$0].name }
        let strip = commonFolder(names)
        var totalRaw = 0
        for k in kept {
            let r = records[k]
            let path = String(r.name.dropFirst(strip.count))
            let cap = path == "map.json" ? limits.mapJSONBytes : limits.entryBytes
            guard r.raw <= cap else { throw ZipError("\(path) is \(r.raw.formatted()) bytes unzipped; it can be at most \(cap.formatted())") }
            totalRaw += r.raw
            guard totalRaw <= limits.totalRawBytes else { throw ZipError("the map unzips to more than \(limits.totalRawBytes.formatted()) bytes") }
            if r.method == 0, r.stored != r.raw { throw ZipError("\(path): stored, but its two sizes differ") }
        }

        var out: [String: Data] = [:]
        for k in kept {
            let r = records[k]
            let path = String(r.name.dropFirst(strip.count))
            let packed = Data(b[dataStart[k]..<(dataStart[k] + r.stored)])
            let file: Data
            if r.method == 0 || r.raw == 0 {
                guard r.method == 0 || r.stored <= 16 else { throw ZipError("\(path): an empty file with \(r.stored) bytes of data") }
                file = r.method == 0 ? packed : Data()
            } else {
                guard let d = MapPackage.inflate(packed, rawLength: r.raw) else {
                    throw ZipError("\(path): its compressed data is damaged, or doesn't unzip to the \(r.raw.formatted()) bytes it says")
                }
                file = d
            }
            guard crc32(file) == r.crc else { throw ZipError("\(path): its CRC-32 is wrong (the file is damaged)") }
            guard out[path] == nil else { throw ZipError("\(path) appears twice") }
            out[path] = file
        }
        return out
    }

    /// A name from the zip: printable ASCII, relative, no `..`, `.` or empty parts, no backslash.
    private static func entryName(_ bytes: ArraySlice<UInt8>, _ k: Int) throws -> String {
        guard (1...255).contains(bytes.count), bytes.allSatisfy({ $0 >= 0x20 && $0 < 0x7F }), let s = String(bytes: bytes, encoding: .ascii) else {
            throw ZipError("entry \(k + 1): its name isn't allowed (1–255 characters of printable ASCII)")
        }
        guard !s.contains("\\") else { throw ZipError("\(s): a backslash isn't allowed in a name") }
        guard !s.hasPrefix("/"), !(s.count >= 2 && Array(s)[1] == ":") else { throw ZipError("\(s): an absolute path isn't allowed") }
        let parts = s.split(separator: "/", omittingEmptySubsequences: false)
        // A folder entry ends with "/" (an empty last part); nothing else may be empty.
        for (i, part) in parts.enumerated() where part.isEmpty && !(i == parts.count - 1 && i > 0) {
            throw ZipError("\(s): an empty part in a name isn't allowed")
        }
        guard !parts.contains(where: { $0 == ".." || $0 == "." }) else { throw ZipError("\(s): “.” and “..” aren't allowed in a name") }
        return s
    }

    /// A Mac's extras: the `__MACOSX` folder of resource forks, and Finder's `.DS_Store`s.
    public static func isSkipped(_ path: String) -> Bool {
        path.hasPrefix("__MACOSX/") || path == "__MACOSX" || path.split(separator: "/").last == ".DS_Store"
    }

    /// The one folder every name sits in ("my-map/"), or "" when they don't all share one or one is at the top.
    static func commonFolder(_ names: [String]) -> String {
        guard let first = names.first, let slash = first.firstIndex(of: "/") else { return "" }
        let folder = String(first[...slash])
        return names.allSatisfy { $0.hasPrefix(folder) && $0.count > folder.count } ? folder : ""
    }

    // MARK: Writing

    /// The files as a zip: in path order, each deflated if that makes it smaller, with no timestamps (1 Jan 1980)
    /// or extra fields, so the same files always make the same bytes. Any zip tool reads it.
    public static func write(_ files: [String: Data]) -> Data {
        var out = Data()
        var central = Data()
        let paths = files.keys.sorted { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }
        for path in paths {
            let raw = files[path]!
            let packed = MapPackage.deflate(raw)
            let deflate = packed.map { $0.count < raw.count } ?? false
            let body = deflate ? packed! : raw
            let crc = crc32(raw)
            let name = Data(path.utf8)
            let offset = out.count
            out.le32(0x0403_4B50)
            out.le16(deflate ? 20 : 10)                      // version needed
            out.le16(0)                                      // flags
            out.le16(deflate ? 8 : 0)
            out.le16(0); out.le16(0x0021)                    // 00:00, 1 Jan 1980
            out.le32(crc)
            out.le32(UInt32(body.count)); out.le32(UInt32(raw.count))
            out.le16(UInt16(name.count)); out.le16(0)
            out.append(name)
            out.append(body)
            central.le32(0x0201_4B50)
            central.le16(0x0314)                             // made by Unix, zip 2.0
            central.le16(deflate ? 20 : 10)
            central.le16(0)
            central.le16(deflate ? 8 : 0)
            central.le16(0); central.le16(0x0021)
            central.le32(crc)
            central.le32(UInt32(body.count)); central.le32(UInt32(raw.count))
            central.le16(UInt16(name.count)); central.le16(0); central.le16(0)
            central.le16(0); central.le16(0)                 // disk, internal attributes
            central.le32(UInt32(0o100644) << 16)             // a plain file, rw-r--r--
            central.le32(UInt32(offset))
            central.append(name)
        }
        let cdOffset = out.count
        out.append(central)
        out.le32(0x0605_4B50)
        out.le16(0); out.le16(0)
        out.le16(UInt16(paths.count)); out.le16(UInt16(paths.count))
        out.le32(UInt32(central.count)); out.le32(UInt32(cdOffset))
        out.le16(0)
        return out
    }

    // MARK: CRC-32 (ISO 3309, as zip uses it)

    private static let crcTable: [UInt32] = (0..<256).map { n in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    public static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        let table = crcTable
        data.withUnsafeBytes { buf in
            for byte in buf { c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        }
        return c ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func le16(_ v: UInt16) { append(UInt8(v & 0xFF)); append(UInt8(v >> 8)) }
    mutating func le32(_ v: UInt32) { le16(UInt16(v & 0xFFFF)); le16(UInt16(v >> 16)) }
    mutating func le16(_ v: Int) { le16(UInt16(truncatingIfNeeded: v)) }
}
