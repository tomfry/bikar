// pixels.swift: two sets of screenshots (BikarUITests/LookProofUITests), compared pixel for pixel, against the spread
// between two runs of the same build.
//
//   swiftc -O Tools/proof/pixels.swift -o build/pixels
//   build/pixels <baseline> <candidate> [--noise <baseline's second run>] [--heat <folder>] [--threshold 2] [--only a,b]
//
// For each shot in both folders: each pixel's largest channel difference (0 to 255), the share of pixels over the
// threshold, and the largest difference. Without --noise that's all (compare two runs of one build this way to see the
// spread). With --noise, the two baseline runs give the shot's noise: how many pixels differ between them (the noise
// floor), and where (the noise zones: the places that differ, gathered into boxes with a margin, since a turbine's
// rotor is somewhere else in each run). A zone found in three or more of the quiet shots is noise in every shot: it's
// on the screen, not in the world (the HUD's beating heart, the system's home indicator, a rider's blinking light).
// Each shot is then:
//
//   same    not a pixel differs from the baseline;
//   within  where the noise floor is quiet (under half a percent of the picture), no more than a fiftieth of a
//           percent of it (about 700 pixels of a phone's shot) differs from both baseline runs outside the noise zones:
//           room for the bots' blinking lights and a name tag's border, which run on the clock and which two runs
//           can't catch every place of; where it's busy (rain, a race's bots), no more pixels differ from the nearer
//           baseline run than twice the noise floor, plus 16 (rain's own spread between runs varies by half again);
//   over    anything more.
//
// So the quiet shots carry the precise proof, and the rain and race shots a looser one. A few shots are over now and
// then by chance alone: rain's lightning strikes at random (a flash lights most of the picture), the video board's
// slides and the home screen's map move on with the clock, and a race's bots shuffle their name tags. Take an over
// again (delete it from the candidate's folder and run the shots once more): if it's within the second time, it was
// chance; a change shows again.
//
// --heat writes a picture of each shot that differs: the baseline dimmed, red where it changed outside the noise zones,
// yellow within them. Exits 1 if any shot is over, or is missing from the candidate. The shots are as the simulator
// takes them (a landscape shot lies on its side: `sips -r 270` stands one up).
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Picture {
    var width = 0, height = 0
    var rgba: [UInt8] = []
}

/// A PNG's pixels as 8-bit RGBA, drawn in its own colour space so nothing is converted.
func load(_ url: URL) -> Picture? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
    var p = Picture(width: img.width, height: img.height, rgba: [UInt8](repeating: 0, count: img.width * img.height * 4))
    let space = img.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
    let ok = p.rgba.withUnsafeMutableBytes { buf -> Bool in
        guard let ctx = CGContext(data: buf.baseAddress, width: p.width, height: p.height, bitsPerComponent: 8, bytesPerRow: p.width * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: p.width, height: p.height))
        return true
    }
    return ok ? p : nil
}

/// Each pixel's largest channel difference.
func difference(_ a: Picture, _ b: Picture) -> [UInt8]? {
    guard a.width == b.width, a.height == b.height else { return nil }
    var d = [UInt8](repeating: 0, count: a.width * a.height)
    a.rgba.withUnsafeBufferPointer { pa in
        b.rgba.withUnsafeBufferPointer { pb in
            for i in 0..<d.count {
                var m: UInt8 = 0
                for c in 0..<3 {
                    let x = pa[4 * i + c], y = pb[4 * i + c]
                    m = max(m, x > y ? x - y : y - x)
                }
                d[i] = m
            }
        }
    }
    return d
}

/// Where two runs of one build differ: the pixels over the threshold, grown by 8 px to join a rotor's blades and a
/// sprite's specks, gathered into connected patches, and each patch's box grown by 16 px and a quarter of its size.
func zones(_ d: [UInt8], _ w: Int, _ h: Int, over t: UInt8) -> [Bool] {
    let r = 8
    var row = [Bool](repeating: false, count: d.count), grown = row
    for y in 0..<h {
        for x in 0..<w where d[y * w + x] > t {
            for k in max(0, x - r)...min(w - 1, x + r) { row[y * w + k] = true }
        }
    }
    for y in 0..<h {
        for x in 0..<w where row[y * w + x] {
            for k in max(0, y - r)...min(h - 1, y + r) { grown[k * w + x] = true }
        }
    }
    var seen = [Bool](repeating: false, count: d.count), out = seen
    var stack: [Int] = []
    for start in 0..<d.count where grown[start] && !seen[start] {
        var x0 = w, y0 = h, x1 = 0, y1 = 0
        seen[start] = true
        stack.append(start)
        while let i = stack.popLast() {
            let x = i % w, y = i / w
            x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
            for j in [x > 0 ? i - 1 : -1, x < w - 1 ? i + 1 : -1, y > 0 ? i - w : -1, y < h - 1 ? i + w : -1] where j >= 0 && grown[j] && !seen[j] {
                seen[j] = true
                stack.append(j)
            }
        }
        let m = 16 + max(x1 - x0, y1 - y0) / 4
        for y in max(0, y0 - m)...min(h - 1, y1 + m) {
            for x in max(0, x0 - m)...min(w - 1, x1 + m) { out[y * w + x] = true }
        }
    }
    return out
}

/// The baseline dimmed, the changes coloured over it.
func writeHeat(_ base: Picture, _ d: [UInt8], noise: [Bool]?, over t: UInt8, to url: URL) {
    var px = [UInt8](repeating: 255, count: base.rgba.count)
    for i in 0..<d.count {
        let grey = UInt8((Int(base.rgba[4 * i]) + Int(base.rgba[4 * i + 1]) + Int(base.rgba[4 * i + 2])) / 12)
        if d[i] > t {
            let k = UInt8(min(255, 120 + Int(d[i]) * 4))
            let quiet = !(noise?[i] ?? false)
            px[4 * i] = k
            px[4 * i + 1] = quiet ? 0 : k
            px[4 * i + 2] = 0
        } else {
            px[4 * i] = grey; px[4 * i + 1] = grey; px[4 * i + 2] = grey
        }
    }
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    px.withUnsafeMutableBytes { buf in
        guard let ctx = CGContext(data: buf.baseAddress, width: base.width, height: base.height, bitsPerComponent: 8, bytesPerRow: base.width * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let img = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
    }
}

// MARK: The command

var args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    defer { args.removeSubrange(i...(i + 1)) }
    return args[i + 1]
}
let noiseDir = option("--noise").map { URL(fileURLWithPath: $0) }
let heatDir = option("--heat").map { URL(fileURLWithPath: $0) }
let threshold = UInt8(option("--threshold").flatMap(Int.init) ?? 2)
let only = option("--only").map { $0.split(separator: ",").map(String.init) }
guard args.count == 2 else {
    print("usage: pixels <baseline> <candidate> [--noise <baseline's second run>] [--heat <folder>] [--threshold 2] [--only a,b]")
    exit(2)
}
let baseDir = URL(fileURLWithPath: args[0]), candDir = URL(fileURLWithPath: args[1])
if let heatDir { try? FileManager.default.createDirectory(at: heatDir, withIntermediateDirectories: true) }

let names = ((try? FileManager.default.contentsOfDirectory(atPath: baseDir.path)) ?? [])
    .filter { name in name.hasSuffix(".png") && (only.map { $0.contains { name.contains($0) } } ?? true) }
    .sorted()
func pct(_ n: Int, _ of: Int) -> String { String(format: "%.4f%%", 100 * Double(n) / Double(max(of, 1))) }

// The zones that recur in the quiet shots: on the screen, not in the world.
var recurring: [UInt16] = []
var sharedSize = (0, 0)
if let noiseDir {
    for name in names {
        guard let a = load(baseDir.appendingPathComponent(name)), let b = load(noiseDir.appendingPathComponent(name)),
              let nd = difference(a, b) else { continue }
        let over = nd.reduce(0) { $0 + ($1 > threshold ? 1 : 0) }
        guard over > 0, Double(over) < 0.005 * Double(nd.count) else { continue }
        if recurring.isEmpty { recurring = [UInt16](repeating: 0, count: nd.count); sharedSize = (a.width, a.height) }
        guard sharedSize == (a.width, a.height) else { continue }
        for (i, z) in zones(nd, a.width, a.height, over: threshold).enumerated() where z { recurring[i] += 1 }
    }
}
let shared = recurring.map { $0 >= 3 }

var tally: [String: Int] = [:]
var spreads: [(name: String, share: Double, max: UInt8)] = []
print("shot\tverdict\tover \(threshold)/255\tover, against the noise run\tlargest\tnoise over\tnoise largest\toutside the noise")
for name in names {
    let shot = String(name.dropLast(4))
    guard let a = load(baseDir.appendingPathComponent(name)) else { continue }
    guard let c = load(candDir.appendingPathComponent(name)) else {
        print("\(shot)\tmissing")
        tally["missing", default: 0] += 1
        continue
    }
    guard let d = difference(a, c) else {
        print("\(shot)\tover\tsize \(a.width)×\(a.height) against \(c.width)×\(c.height)")
        tally["over", default: 0] += 1
        continue
    }
    let n = d.count
    let over = d.reduce(0) { $0 + ($1 > threshold ? 1 : 0) }
    let largest = d.max() ?? 0
    var line = "\(shot)\t"
    var verdict = largest == 0 ? "same" : "differs"
    var noiseZones: [Bool]?
    if let noiseDir, let b = load(noiseDir.appendingPathComponent(name)), let nd = difference(a, b), let bd = difference(b, c) {
        let noiseOver = nd.reduce(0) { $0 + ($1 > threshold ? 1 : 0) }
        let overB = bd.reduce(0) { $0 + ($1 > threshold ? 1 : 0) }
        var zone = zones(nd, a.width, a.height, over: threshold)
        if sharedSize == (a.width, a.height) { for i in zone.indices where shared[i] { zone[i] = true } }
        noiseZones = zone
        var steady = 0
        for i in 0..<n where d[i] > threshold && bd[i] > threshold && !zone[i] { steady += 1 }
        let busy = Double(noiseOver) >= 0.005 * Double(n)
        if largest > 0 {
            let near = Double(min(over, overB))
            verdict = (busy ? near <= 2 * Double(noiseOver) + 16 : Double(steady) <= 0.0002 * Double(n)) ? "within" : "over"
        }
        spreads.append((shot, Double(noiseOver) / Double(n), nd.max() ?? 0))
        line += "\(verdict)\t\(pct(over, n))\t\(pct(overB, n))\t\(largest)\t\(pct(noiseOver, n))\t\(nd.max() ?? 0)\t\(steady)"
    } else {
        spreads.append((shot, Double(over) / Double(n), largest))
        line += "\(verdict)\t\(pct(over, n))\t\t\(largest)"
    }
    print(line)
    tally[verdict, default: 0] += 1
    if let heatDir, largest > threshold { writeHeat(a, d, noise: noiseZones, over: threshold, to: heatDir.appendingPathComponent(name)) }
}

// The spread: how far two runs of one build are apart, over every shot and by weather.
func summary(_ label: String, _ s: [(name: String, share: Double, max: UInt8)]) {
    guard !s.isEmpty else { return }
    let shares = s.map(\.share).sorted()
    let worst = s.max { $0.share < $1.share }!
    print(String(format: "%@: %d shots, %d identical; over %d/255: median %.4f%%, worst %.4f%% (%@); largest difference %d",
                 label, s.count, s.filter { $0.max == 0 }.count, threshold, 100 * shares[shares.count / 2], 100 * worst.share, worst.name,
                 s.map(\.max).max() ?? 0))
}
print("")
summary(noiseDir == nil ? "spread" : "noise floor", spreads)
summary("  clear", spreads.filter { !$0.name.contains("-rain-") })
summary("  rain", spreads.filter { $0.name.contains("-rain-") })
print(tally.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", "))
exit((tally["over"] ?? 0) + (tally["missing"] ?? 0) > 0 ? 1 : 0)
