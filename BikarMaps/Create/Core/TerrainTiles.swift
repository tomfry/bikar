import Foundation
import simd
import BikarCore

// The ground's real heights from the public AWS Terrain Tiles (Mapzen's Terrarium PNGs: no key, open data). Tiles are
// fetched gently (a few at a time, retried with backoff), kept in an on-disk cache, decoded here (no image framework:
// the PNG reader below), and stitched into a `TerrainDEM` covering a box. Foundation only.

/// Where the ground's heights come from: the terrain tiles, or (in tests) heights made up for a box.
protocol TerrainSource: Sendable {
    func dem(south: Double, west: Double, north: Double, east: Double, metresPerPixel: Double,
             progress: @escaping @Sendable (Double) -> Void) async throws -> TerrainDEM
}

struct TerrainTiles: TerrainSource, Sendable {
    /// Where the tiles come from: `{z}/{x}/{y}.png`, each pixel's height `R × 256 + G + B / 256 − 32768` metres.
    static let base = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium"
    /// What a map built on them says in its credits.
    static let credit = "Heights: Terrain Tiles (Mapzen, AWS Open Data; SRTM, GMTED2010, ETOPO1)."
    /// The finest zoom fetched (about 10 m a pixel at 50°; the data underneath is 10–30 m in most places).
    static let maxZoom = 14
    static let minZoom = 8

    /// Folder for the tiles (`<cache>/terrarium/z/x/y.png`); nil keeps nothing.
    var cache: URL?
    /// At most this many tiles for one box (the zoom drops until the box fits).
    var maxTiles = 144
    var session: URLSession = .shared

    init(cache: URL?) { self.cache = cache }

    /// A raster of heights covering the latitude and longitude bounds, at the finest zoom whose tiles fit `maxTiles` and
    /// that's no finer than `metresPerPixel` needs. `progress` gets the share of tiles done.
    func dem(south: Double, west: Double, north: Double, east: Double, metresPerPixel: Double,
             progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> TerrainDEM {
        let lat = (south + north) / 2
        var z = Self.maxZoom
        // The finest zoom that fits the tile budget, but none finer than half the cell asked for.
        while z > Self.minZoom {
            let mpp = 156_543.03392 * cos(lat * .pi / 180) / pow(2, Double(z))
            let (x0, y0, x1, y1) = Self.tileRange(south: south, west: west, north: north, east: east, zoom: z)
            if (x1 - x0 + 1) * (y1 - y0 + 1) <= maxTiles && mpp >= metresPerPixel * 0.5 { break }
            z -= 1
        }
        let (x0, y0, x1, y1) = Self.tileRange(south: south, west: west, north: north, east: east, zoom: z)
        let tiles = (y0...y1).flatMap { y in (x0...x1).map { SIMD2(Int32($0), Int32(y)) } }
        let w = (x1 - x0 + 1) * 256, h = (y1 - y0 + 1) * 256
        var samples = [Float](repeating: 0, count: w * h)
        var done = 0
        let zoom = z, me = self
        try await withThrowingTaskGroup(of: (SIMD2<Int32>, [Float]).self) { group in
            var next = 0
            func add() {
                guard next < tiles.count else { return }
                let t = tiles[next]
                next += 1
                group.addTask { (t, try await me.tile(z: zoom, x: Int(t.x), y: Int(t.y))) }
            }
            for _ in 0..<min(6, tiles.count) { add() }
            while let (t, px) = try await group.next() {
                try Task.checkCancellation()
                let ox = (Int(t.x) - x0) * 256, oy = (Int(t.y) - y0) * 256
                for row in 0..<256 {
                    let dst = (oy + row) * w + ox
                    for col in 0..<256 { samples[dst + col] = px[row * 256 + col] }
                }
                done += 1
                progress(Double(done) / Double(tiles.count))
                add()
            }
        }
        return TerrainDEM(zoom: z, px0: x0 * 256, py0: y0 * 256, width: w, height: h, samples: samples)
    }

    /// One tile's 256 × 256 heights (row by row from the north-west), from the cache or the network.
    func tile(z: Int, x: Int, y: Int) async throws -> [Float] {
        let file = cache?.appendingPathComponent("terrarium/\(z)/\(x)/\(y).png")
        if let file, let d = try? Data(contentsOf: file), let px = try? Self.decode(d) { return px }
        let url = URL(string: "\(Self.base)/\(z)/\(x)/\(y).png")!
        var lastError: Error?
        for attempt in 0..<4 {
            try Task.checkCancellation()
            if attempt > 0 { try await Task.sleep(for: .milliseconds(Int(600 * pow(2, Double(attempt - 1))))) }
            do {
                var req = URLRequest(url: url, timeoutInterval: 30)
                req.setValue("Bikar Maps", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await session.data(for: req)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 200
                if status == 404 || status == 403 { return [Float](repeating: 0, count: 256 * 256) }   // no land there: the sea
                guard status == 200 else { throw TerrainError("the terrain server answered \(status)") }
                let px = try Self.decode(data)
                if let file {
                    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? data.write(to: file, options: .atomic)
                }
                return px
            } catch is CancellationError {
                throw CancellationError()
            } catch let e as URLError where e.code == .cancelled {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }
        throw TerrainError("Couldn't download the terrain's heights (\(Self.describe(lastError))). Check the internet connection, or use the heights in the GPX file.")
    }

    static func describe(_ e: Error?) -> String {
        guard let e else { return "no answer" }
        if let u = e as? URLError {
            switch u.code {
            case .notConnectedToInternet: return "not connected to the internet"
            case .timedOut: return "the server took too long"
            case .cannotFindHost, .dnsLookupFailed: return "the server couldn't be found"
            default: return u.localizedDescription
            }
        }
        return "\(e)"
    }

    // MARK: Tiles and pixels

    /// The tiles (inclusive) covering the bounds at a zoom.
    static func tileRange(south: Double, west: Double, north: Double, east: Double, zoom z: Int) -> (Int, Int, Int, Int) {
        let n = 1 << z
        let a = pixel(lat: north, lon: west, zoom: z) / 256, b = pixel(lat: south, lon: east, zoom: z) / 256
        func c(_ v: Double) -> Int { min(max(Int(v.rounded(.down)), 0), n - 1) }
        return (c(a.x), c(a.y), c(b.x), c(b.y))
    }

    /// Web Mercator: a latitude and longitude as global pixels at a zoom (256 a tile).
    static func pixel(lat: Double, lon: Double, zoom z: Int) -> SIMD2<Double> {
        let n = Double(1 << z) * 256
        let la = min(max(lat, -85.05), 85.05) * .pi / 180
        return SIMD2((lon + 180) / 360 * n, (1 - log(tan(la) + 1 / cos(la)) / .pi) / 2 * n)
    }

    /// A Terrarium PNG's heights (metres).
    static func decode(_ data: Data) throws -> [Float] {
        let img = try RGBPNG.decode(data)
        guard img.width == 256, img.height == 256 else { throw TerrainError("a terrain tile is \(img.width) × \(img.height), not 256 × 256") }
        var out = [Float](repeating: 0, count: 256 * 256)
        let c = img.channels
        img.pixels.withUnsafeBufferPointer { p in
            for i in 0..<(256 * 256) {
                let r = Float(p[i * c]), g = Float(p[i * c + 1]), b = Float(p[i * c + 2])
                out[i] = r * 256 + g + b / 256 - 32768
            }
        }
        return out
    }
}

struct TerrainError: Error, CustomStringConvertible, Sendable {
    var description: String
    init(_ s: String) { description = s }
}

/// Heights stitched from terrain tiles: a raster in Web Mercator pixels at one zoom.
struct TerrainDEM: Sendable {
    let zoom: Int
    /// The raster's north-west corner, in global pixels.
    let px0: Int
    let py0: Int
    let width: Int
    let height: Int
    let samples: [Float]

    /// The height (metres above the sea) at a latitude and longitude, bilinear between pixel centres.
    func height(lat: Double, lon: Double) -> Double {
        let p = TerrainTiles.pixel(lat: lat, lon: lon, zoom: zoom)
        let x = min(max(p.x - Double(px0) - 0.5, 0), Double(width - 1)), y = min(max(p.y - Double(py0) - 0.5, 0), Double(height - 1))
        let i = min(Int(x), width - 2), j = min(Int(y), height - 2)
        let fx = x - Double(i), fy = y - Double(j)
        let k = j * width + i
        let a = Double(samples[k]), b = Double(samples[k + 1]), c = Double(samples[k + width]), d = Double(samples[k + width + 1])
        return (a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy
    }

    /// Metres a pixel at a latitude.
    func metresPerPixel(lat: Double) -> Double { 156_543.03392 * cos(lat * .pi / 180) / pow(2, Double(zoom)) }
}

/// A minimal PNG reader for 8-bit RGB and RGBA images (what terrain tiles are): every chunk's CRC checked, the image
/// data inflated to exactly its rows, and PNG's five row filters undone. Interlaced or paletted files are refused.
enum RGBPNG {
    struct Image: Sendable {
        var width: Int
        var height: Int
        /// 3 (RGB) or 4 (RGBA).
        var channels: Int
        var pixels: [UInt8]
    }

    static func decode(_ data: Data) throws -> Image {
        let b = [UInt8](data)
        let sig: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        guard b.count > 8, b[0..<8].elementsEqual(sig) else { throw TerrainError("isn't a PNG") }
        func u32(_ k: Int) -> Int { Int(b[k]) << 24 | Int(b[k + 1]) << 16 | Int(b[k + 2]) << 8 | Int(b[k + 3]) }
        var i = 8, w = 0, h = 0, channels = 0
        var idat = Data()
        while i + 12 <= b.count {
            let len = u32(i)
            guard len <= b.count - i - 12 else { throw TerrainError("a PNG chunk runs past the end") }
            let type = String(decoding: b[(i + 4)..<(i + 8)], as: UTF8.self)
            guard MapZip.crc32(Data(b[(i + 4)..<(i + 8 + len)])) == UInt32(truncatingIfNeeded: u32(i + 8 + len)) else { throw TerrainError("a PNG chunk's CRC is wrong") }
            if type == "IHDR" {
                w = u32(i + 8); h = u32(i + 12)
                let depth = b[i + 16], colour = b[i + 17], interlace = b[i + 20]
                guard depth == 8, colour == 2 || colour == 6, interlace == 0 else { throw TerrainError("isn't an 8-bit RGB PNG") }
                channels = colour == 2 ? 3 : 4
                guard w > 0, h > 0, w <= 8192, h <= 8192 else { throw TerrainError("has an odd size") }
            } else if type == "IDAT" {
                idat.append(contentsOf: b[(i + 8)..<(i + 8 + len)])
            } else if type == "IEND" {
                break
            }
            i += 12 + len
        }
        guard w > 0, idat.count > 6 else { throw TerrainError("has no image") }
        let stride = w * channels
        guard let rows = MapPackage.inflate(idat.dropFirst(2).dropLast(4), rawLength: h * (stride + 1)) else { throw TerrainError("its image doesn't inflate") }
        let r = [UInt8](rows)
        guard r.count >= h * (stride + 1) else { throw TerrainError("its image is short") }
        var out = [UInt8](repeating: 0, count: h * stride)
        let bpp = channels
        for y in 0..<h {
            let o = y * (stride + 1) + 1
            let filter = r[o - 1]
            let row = y * stride, up = row - stride
            for x in 0..<stride {
                let raw = r[o + x]
                let a = x >= bpp ? Int(out[row + x - bpp]) : 0
                let u = y > 0 ? Int(out[up + x]) : 0
                let c = (x >= bpp && y > 0) ? Int(out[up + x - bpp]) : 0
                let v: Int
                switch filter {
                case 0: v = 0
                case 1: v = a
                case 2: v = u
                case 3: v = (a + u) / 2
                case 4:
                    let p = a + u - c, pa = abs(p - a), pb = abs(p - u), pc = abs(p - c)
                    v = pa <= pb && pa <= pc ? a : (pb <= pc ? u : c)
                default: throw TerrainError("row \(y) has an unknown filter")
                }
                out[row + x] = raw &+ UInt8(truncatingIfNeeded: v)
            }
        }
        return Image(width: w, height: h, channels: channels, pixels: out)
    }
}
