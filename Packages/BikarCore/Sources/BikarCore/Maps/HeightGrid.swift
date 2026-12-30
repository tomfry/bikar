import Foundation
#if canImport(simd)
import simd
#endif

/// A map's ground as a grid of heights (map.json's `world.terrain.base` as an object, its samples in `heights.png`;
/// AGENTS.md, "The ground's heights"). Sample (i, j) stands at `origin + (i, j) × cell` in the map's metres (x east, y
/// south), and its height is `low + (high − low) × v / 65535` for a 16-bit sample `v` (an 8-bit PNG's samples are scaled
/// to 16 bits). Between samples the ground is bilinear; beyond the grid it keeps its edge's height.
public struct HeightGrid: Sendable {
    public let width: Int
    public let height: Int
    public let origin: SIMD2<Double>
    public let cell: Double
    public let low: Double
    public let high: Double
    /// Row by row from the north-west corner.
    public let samples: [UInt16]

    /// The most samples a side may have.
    public static let maxSide = 4096
    /// The file's name in the map's folder.
    public static let fileName = "heights.png"

    public init(width: Int, height: Int, origin: SIMD2<Double>, cell: Double, low: Double, high: Double, samples: [UInt16]) {
        self.width = width
        self.height = height
        self.origin = origin
        self.cell = cell
        self.low = low
        self.high = high
        self.samples = samples
    }

    /// The grid a map describes (`base`) from its PNG's bytes. Throws if the PNG isn't a greyscale one the rules allow, or
    /// if no ground could be as `base` says (numbers so big, or a cell so small, that its heights couldn't be worked
    /// out): the check has already said what's wrong with those.
    public init(_ base: MapFile.TerrainBase, png: Data) throws {
        let most = 1e7
        guard [base.origin.x, base.origin.y, base.low, base.high].allSatisfy({ abs($0) <= most }), base.cell >= 0.01, base.cell <= most else {
            throw PNGError("can't be laid out: world.terrain.base's origin, cell, low or high is out of range")
        }
        let (w, h, s) = try Self.decodePNG(png)
        self.init(width: w, height: h, origin: base.origin, cell: base.cell, low: base.low, high: base.high, samples: s)
    }

    /// The bytes the samples take in memory.
    public var bytes: Int { samples.count * 2 }

    /// The north-west and south-east corners the grid covers (metres).
    public var lo: SIMD2<Double> { origin }
    public var hi: SIMD2<Double> { origin + SIMD2(Double(width - 1), Double(height - 1)) * cell }

    /// The ground's height (metres above the sea) at a point of the map (metres).
    public func height(atMetres p: SIMD2<Double>) -> Double {
        let g = (p - origin) / cell
        return Double(height(gx: Float(g.x), gy: Float(g.y)))
    }

    /// The height at grid coordinates (samples from the origin), bilinear, kept to the grid's edge.
    @inline(__always) public func height(gx: Float, gy: Float) -> Float {
        let x = min(max(gx, 0), Float(width - 1)), y = min(max(gy, 0), Float(height - 1))
        let i = min(Int(x), width - 2), j = min(Int(y), height - 2)
        let fx = x - Float(i), fy = y - Float(j)
        let k = j * width + i
        let a = Float(samples[k]), b = Float(samples[k + 1]), c = Float(samples[k + width]), d = Float(samples[k + width + 1])
        let v = (a + (b - a) * fx) + ((c + (d - c) * fx) - (a + (b - a) * fx)) * fy
        return Float(low) + Float(high - low) * v / 65535
    }

    // MARK: PNG

    public struct PNGError: Error, CustomStringConvertible, Sendable {
        public var description: String
        init(_ s: String) { description = s }
    }

    /// A PNG's width, height, bit depth and colour type, from its header alone.
    public static func pngHeader(_ d: Data) -> (width: Int, height: Int, depth: Int, colour: Int)? {
        let b = [UInt8](d.prefix(29))
        guard b.count == 29, b[0..<8].elementsEqual(signature), b[8..<16].elementsEqual([0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52]) else { return nil }
        func u32(_ i: Int) -> Int { Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3]) }
        return (u32(16), u32(20), Int(b[24]), Int(b[25]))
    }

    private static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    /// Decodes a greyscale PNG (colour type 0, 8 or 16 bits, not interlaced) into 16-bit samples. Every chunk's CRC
    /// is checked, and the image data must inflate to exactly the rows its header says.
    public static func decodePNG(_ data: Data, maxSide: Int = HeightGrid.maxSide) throws -> (width: Int, height: Int, samples: [UInt16]) {
        let b = [UInt8](data)
        guard b.count > 8, b[0..<8].elementsEqual(signature) else { throw PNGError("isn't a PNG") }
        var i = 8
        var w = 0, h = 0, depth = 0
        var idat = Data()
        var ended = false
        func u32(_ k: Int) -> Int { Int(b[k]) << 24 | Int(b[k + 1]) << 16 | Int(b[k + 2]) << 8 | Int(b[k + 3]) }
        while i + 12 <= b.count {
            let len = u32(i)
            guard len >= 0, len <= b.count - i - 12 else { throw PNGError("a chunk runs past the end of the file") }
            let type = String(decoding: b[(i + 4)..<(i + 8)], as: UTF8.self)
            let body = Data(b[(i + 8)..<(i + 8 + len)])
            let crc = UInt32(truncatingIfNeeded: u32(i + 8 + len))
            guard MapZip.crc32(Data(b[(i + 4)..<(i + 8 + len)])) == crc else { throw PNGError("its \(type) chunk's CRC is wrong (the file is damaged)") }
            switch type {
            case "IHDR":
                guard len == 13, w == 0 else { throw PNGError("its header is wrong") }
                let hb = [UInt8](body)
                w = Int(hb[0]) << 24 | Int(hb[1]) << 16 | Int(hb[2]) << 8 | Int(hb[3])
                h = Int(hb[4]) << 24 | Int(hb[5]) << 16 | Int(hb[6]) << 8 | Int(hb[7])
                depth = Int(hb[8])
                guard hb[9] == 0 else { throw PNGError("isn't greyscale (it must be a greyscale PNG with no alpha)") }
                guard depth == 8 || depth == 16 else { throw PNGError("must have 8 or 16 bits a sample (it has \(depth))") }
                guard hb[10] == 0, hb[11] == 0 else { throw PNGError("uses a compression or filter method PNG doesn't define") }
                guard hb[12] == 0 else { throw PNGError("is interlaced (save it without interlacing)") }
                guard w >= 2, h >= 2, w <= maxSide, h <= maxSide else { throw PNGError("is \(w) × \(h): each side must be 2 to \(maxSide) samples") }
            case "IDAT":
                guard w > 0 else { throw PNGError("its image data comes before its header") }
                idat.append(body)
                guard idat.count <= 64 << 20 else { throw PNGError("its image data is too big") }
            case "IEND":
                ended = true
            default:
                // Ancillary chunks (lower-case first letter) are skipped; a critical one we don't know is refused.
                guard let first = type.utf8.first, first & 0x20 != 0 else { throw PNGError("has a chunk (\(type)) a greyscale PNG doesn't") }
            }
            i += 12 + len
            if ended { break }
        }
        guard ended, w > 0 else { throw PNGError("ends early") }
        // The image data is a zlib stream: a two-byte header, raw deflate, and its Adler-32.
        guard idat.count > 6 else { throw PNGError("has no image data") }
        let cmf = idat[idat.startIndex], flg = idat[idat.startIndex + 1]
        guard cmf & 0x0F == 8, (UInt16(cmf) << 8 | UInt16(flg)) % 31 == 0, flg & 0x20 == 0 else { throw PNGError("its image data isn't a zlib stream") }
        let bpp = depth / 8
        let stride = w * bpp
        let raw = h * (stride + 1)
        guard let rows = MapPackage.inflate(idat.dropFirst(2).dropLast(4), rawLength: raw) else {
            throw PNGError("its image data doesn't inflate to its \(w) × \(h) samples")
        }
        let r = [UInt8](rows)
        var out = [UInt16](repeating: 0, count: w * h)
        var prev = [UInt8](repeating: 0, count: stride), cur = [UInt8](repeating: 0, count: stride)
        for y in 0..<h {
            let o = y * (stride + 1) + 1
            let filter = r[o - 1]
            guard filter <= 4 else { throw PNGError("row \(y) has an unknown filter (\(filter))") }
            r.withUnsafeBufferPointer { src in
                prev.withUnsafeBufferPointer { up in
                    cur.withUnsafeMutableBufferPointer { c in
                        // Each filter's own loop: the byte to the left is `bpp` back, the byte above is the row before's.
                        switch filter {
                        case 0: for x in 0..<stride { c[x] = src[o + x] }
                        case 1:
                            for x in 0..<stride { c[x] = src[o + x] &+ (x >= bpp ? c[x - bpp] : 0) }
                        case 2: for x in 0..<stride { c[x] = src[o + x] &+ up[x] }
                        case 3:
                            for x in 0..<stride {
                                let a = x >= bpp ? Int(c[x - bpp]) : 0
                                c[x] = src[o + x] &+ UInt8((a + Int(up[x])) / 2)
                            }
                        default:
                            for x in 0..<stride {
                                let a = x >= bpp ? Int(c[x - bpp]) : 0, b = Int(up[x]), d = x >= bpp ? Int(up[x - bpp]) : 0
                                let e = a + b - d, pa = abs(e - a), pb = abs(e - b), pc = abs(e - d)
                                c[x] = src[o + x] &+ UInt8(pa <= pb && pa <= pc ? a : (pb <= pc ? b : d))
                            }
                        }
                    }
                }
            }
            out.withUnsafeMutableBufferPointer { dst in
                cur.withUnsafeBufferPointer { c in
                    let row = y * w
                    if bpp == 2 {
                        for x in 0..<w { dst[row + x] = UInt16(c[2 * x]) << 8 | UInt16(c[2 * x + 1]) }
                    } else {
                        for x in 0..<w { dst[row + x] = UInt16(c[x]) * 257 }
                    }
                }
            }
            swap(&prev, &cur)
        }
        return (w, h, out)
    }

    /// A 16-bit greyscale PNG of the samples (row by row from the north-west corner), each row filtered by its
    /// left neighbour (PNG's Sub filter, byte by byte), which suits a smooth ground.
    public static func encodePNG(width w: Int, height h: Int, samples: [UInt16]) -> Data {
        precondition(samples.count == w * h)
        var bytewise = [UInt8]()
        bytewise.reserveCapacity(h * (w * 2 + 1))
        for y in 0..<h {
            bytewise.append(1)
            var hi: UInt8 = 0, lo: UInt8 = 0
            for x in 0..<w {
                let v = samples[y * w + x]
                let vh = UInt8(v >> 8), vl = UInt8(v & 0xFF)
                bytewise.append(vh &- hi)
                bytewise.append(vl &- lo)
                hi = vh
                lo = vl
            }
        }
        let raw = Data(bytewise)
        var z = Data([0x78, 0x9C])
        z.append(MapPackage.deflate(raw) ?? Data())
        var s1: UInt32 = 1, s2: UInt32 = 0
        for byte in bytewise {
            s1 = (s1 + UInt32(byte)) % 65521
            s2 = (s2 + s1) % 65521
        }
        let adler = s2 << 16 | s1
        z.append(contentsOf: [UInt8(adler >> 24), UInt8(adler >> 16 & 0xFF), UInt8(adler >> 8 & 0xFF), UInt8(adler & 0xFF)])
        var out = Data(signature)
        func chunk(_ type: String, _ body: Data) {
            var len = UInt32(body.count).bigEndian
            out.append(Data(bytes: &len, count: 4))
            var c = Data(type.utf8)
            c.append(body)
            out.append(c)
            var crc = MapZip.crc32(c).bigEndian
            out.append(Data(bytes: &crc, count: 4))
        }
        var ihdr = Data()
        for v in [UInt32(w), UInt32(h)] { var be = v.bigEndian; ihdr.append(Data(bytes: &be, count: 4)) }
        ihdr.append(contentsOf: [16, 0, 0, 0, 0])
        chunk("IHDR", ihdr)
        chunk("IDAT", z)
        chunk("IEND", Data())
        return out
    }
}
