import Foundation

/// The rules a map's textures (`textures/<name>.png`) keep (AGENTS.md, "Textures" and "Limits"), checked from each PNG's
/// header before any of it is decoded: square, power-of-two sides from 16 to 1024 px (2048 for the one texture
/// `theme.json`'s `ground.texture` names), and all of a map's textures together at most 64 MB once decoded (4 bytes a
/// pixel). `bikar map check` and the app's check use the same rules (`MapValidation`), and the app takes each texture
/// it draws through `admit` before it decodes it, so a map that grew past them since it was checked is still refused.
public struct MapTextureBudget: Sendable {
    public static let minSide = 16
    public static let maxSide = 1024
    /// The one ground texture's limit.
    public static let groundSide = 2048

    /// Decoded bytes the map's textures may take together.
    public let limit: Int
    /// Decoded bytes taken so far.
    public private(set) var used = 0

    public init(limit: Int = MapWadLimits.standard.textureBytes) { self.limit = limit }

    /// A sky picture's limits (theme.json's `sky.texture`): a strip round the horizon, power-of-two sides, at least as
    /// wide as it's tall, at most 2048 px wide.
    public static let skyWidth = 2048

    /// Why a texture of this size can't be in a map, or nil if it can. `sky`: a sky picture, which may be wider than
    /// it's tall.
    public static func problem(width: Int, height: Int, ground: Bool = false, sky: Bool = false) -> String? {
        func pow2(_ x: Int) -> Bool { x > 0 && x & (x - 1) == 0 }
        if sky, width != height {
            guard pow2(width), pow2(height), height >= minSide, height <= maxSide, width > height, width <= skyWidth else {
                return "is \(width)×\(height) px: a sky picture has power-of-two sides, \(minSide)–\(maxSide) px tall and as wide or wider, up to \(skyWidth) px"
            }
            return nil
        }
        let cap = ground || sky ? groundSide : maxSide
        guard width == height, width >= minSide, width <= cap, pow2(width) else {
            return "is \(width)×\(height) px: textures are square, with power-of-two sides from \(minSide) to \(cap) px"
        }
        return nil
    }

    /// Decoded bytes for a square texture of this side.
    public static func bytes(side: Int) -> Int { side * side * 4 }

    /// Checks a texture's PNG header against the rules and takes its decoded size from the budget. Returns its side in
    /// pixels; throws, taking nothing, if it isn't a PNG, breaks the rules, or would take the map past its budget.
    @discardableResult
    public mutating func admit(_ data: Data, name: String, ground: Bool = false) throws -> Int {
        try admit(data, name: name, ground: ground, sky: false).width
    }

    /// The same for any texture (`sky`: a sky picture, which may be wider than it's tall), returning its size.
    @discardableResult
    public mutating func admit(_ data: Data, name: String, ground: Bool = false, sky: Bool) throws -> (width: Int, height: Int) {
        guard let (w, h) = PNGHeader.size(data) else { throw MapWadError("textures/\(name) isn't a PNG") }
        if let p = Self.problem(width: w, height: h, ground: ground, sky: sky) { throw MapWadError("textures/\(name) \(p)") }
        let need = w * h * 4
        guard used + need <= limit else {
            throw MapWadError("textures/\(name) would take the map's textures to \(((used + need) >> 20).formatted()) MB decoded; at most \((limit >> 20).formatted()) MB")
        }
        used += need
        return (w, h)
    }

    /// Gives back what a texture took (it was let go of).
    public mutating func release(side: Int) { used = max(used - Self.bytes(side: side), 0) }
    public mutating func release(width: Int, height: Int) { used = max(used - width * height * 4, 0) }

    // MARK: Billboard pictures

    /// A billboard's picture (`billboards/<name>.jpg` or `.png`): any shape, each side 16–2048 px. It takes from the
    /// same budget as the textures.
    public static let pictureSide = 2048

    /// Why a billboard's picture of this size can't be in a map, or nil if it can.
    public static func pictureProblem(width: Int, height: Int) -> String? {
        guard (minSide...pictureSide).contains(width), (minSide...pictureSide).contains(height) else {
            return "is \(width)×\(height) px: a billboard's picture is \(minSide)–\(pictureSide) px each way"
        }
        return nil
    }

    /// Checks a billboard's picture (its JPEG or PNG header) and takes its decoded size from the budget. Returns its
    /// size; throws, taking nothing, if it isn't a JPEG or a PNG, breaks the rules, or would take the map past its budget.
    @discardableResult
    public mutating func admitPicture(_ data: Data, name: String) throws -> (width: Int, height: Int) {
        guard let (w, h) = PictureHeader.size(data) else { throw MapWadError("billboards/\(name) isn't a JPEG or a PNG") }
        if let p = Self.pictureProblem(width: w, height: h) { throw MapWadError("billboards/\(name) \(p)") }
        let need = w * h * 4
        guard used + need <= limit else {
            throw MapWadError("billboards/\(name) would take the map's pictures to \(((used + need) >> 20).formatted()) MB decoded; at most \((limit >> 20).formatted()) MB")
        }
        used += need
        return (w, h)
    }
}

/// A picture's size from its header alone: a PNG's (`PNGHeader`) or a JPEG's (its first frame header, SOF0–SOF15 but
/// not DHT, JPG or DAC), without decoding it.
public enum PictureHeader {
    public static func size(_ data: Data) -> (width: Int, height: Int)? {
        if let s = PNGHeader.size(data) { return s }
        let b = [UInt8](data.prefix(1 << 20))
        guard b.count > 4, b[0] == 0xFF, b[1] == 0xD8 else { return nil }
        var i = 2
        while i + 9 < b.count {
            guard b[i] == 0xFF else { return nil }
            let marker = b[i + 1]
            if marker == 0xFF { i += 1; continue }
            if marker == 0xD8 || marker == 0x01 || (0xD0...0xD7).contains(marker) { i += 2; continue }
            let length = Int(b[i + 2]) << 8 | Int(b[i + 3])
            guard length >= 2 else { return nil }
            if (0xC0...0xCF).contains(marker), marker != 0xC4, marker != 0xC8, marker != 0xCC {
                let h = Int(b[i + 5]) << 8 | Int(b[i + 6]), w = Int(b[i + 7]) << 8 | Int(b[i + 8])
                return w > 0 && h > 0 ? (w, h) : nil
            }
            if marker == 0xDA || marker == 0xD9 { return nil }
            i += 2 + length
        }
        return nil
    }
}
