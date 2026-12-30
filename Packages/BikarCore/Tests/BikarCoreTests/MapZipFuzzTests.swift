import Foundation
import XCTest
@testable import BikarCore

/// Junk, and almost-right zips, at the `.bikarwad` reader: a map file comes from a stranger. Swift stops the program on
/// an out-of-range read or an overflow, so a reader that trusted an offset, a length or a count would crash these
/// tests; one that inflated without a bound would run out of memory. Whatever reads must keep within its limits.
final class MapZipFuzzTests: XCTestCase {
    private var rng = SeededRNG(seed: 0x21B)

    private func pick(_ n: Int) -> Int { n <= 0 ? 0 : Int(rng.next() % UInt64(n)) }

    private func randomData(_ n: Int) -> Data { Data((0..<n).map { _ in UInt8(truncatingIfNeeded: rng.next()) }) }

    /// A valid sample, changed: bits flipped, cut short, extended, a stretch replaced, or a byte that a length, count
    /// or offset lives in set to an extreme.
    private func mutate(_ d: Data) -> Data {
        var out = d
        switch pick(6) {
        case 0:
            for _ in 0...pick(4) where !out.isEmpty { out[pick(out.count)] ^= UInt8(1 << pick(8)) }
        case 1:
            out = out.prefix(pick(out.count + 1))
        case 2:
            out.append(randomData(pick(64)))
        case 3:
            guard !out.isEmpty else { break }
            let at = pick(out.count), n = min(out.count - at, 1 + pick(12))
            out.replaceSubrange(at..<(at + n), with: randomData(n))
        case 4:
            // Next to a header's signature: its sizes, offsets and counts.
            let bytes = [UInt8](out)
            let sigs = (0..<max(bytes.count - 3, 0)).filter { bytes[$0] == 0x50 && bytes[$0 + 1] == 0x4B }
            if let s = sigs.randomElement(using: &rng) {
                let at = min(s + 4 + pick(40), out.count - 1)
                if at >= 0 { out[at] = [0, 0xFF, 0x7F, 0x80, 0x01][pick(5)] }
            }
        default:
            if !out.isEmpty { out[pick(out.count)] = [0, 0xFF, 0x7F, 0x80][pick(4)] }
        }
        return out
    }

    private func samples() throws -> [Data] {
        let wad = try MapWadTests.sample()
        let map = Data(##"{"format":2}"##.utf8)
        let big = Data(repeating: 0x2A, count: 40_000)
        return [
            wad.zipped(),
            MapZip.write(["map.json": map]),
            MapZip.write(["map.json": map, "cast.json": big, "textures/a.png": MapWadTests.png(16)]),
            MapWadTests.rawZip([MapWadTests.RawEntry(name: "map.json", data: map),
                                MapWadTests.RawEntry(name: "cast.json", data: big, deflate: true, descriptor: true)]),
            MapWadTests.rawZip([MapWadTests.RawEntry(name: "my-map/", data: Data()), MapWadTests.RawEntry(name: "my-map/map.json", data: map, deflate: true),
                                MapWadTests.RawEntry(name: "__MACOSX/my-map/._map.json", data: Data([1, 2, 3]))]),
        ]
    }

    func testTheZipReaderSurvivesJunk() throws {
        var limits = MapWadLimits()
        limits.zip.totalRawBytes = 1 << 20
        limits.zip.entryBytes = 512 << 10
        let samples = try samples()
        var read = 0
        for k in 0..<6000 {
            let d: Data
            if k % 10 == 0 {
                d = randomData(pick(400))
            } else {
                var m = samples[pick(samples.count)]
                for _ in 0...pick(3) { m = mutate(m) }
                d = m
            }
            if let wad = try? MapWad.decode(d, limits: limits) {
                read += 1
                XCTAssertLessThanOrEqual(wad.files.values.reduce(0) { $0 + $1.count }, limits.zip.totalRawBytes)
                XCTAssertTrue(wad.files.values.allSatisfy { $0.count <= limits.zip.entryBytes })
                XCTAssertTrue(wad.files.keys.allSatisfy { MapWad.kind(of: $0) != nil })
                // And whatever is read checks without trapping.
                _ = MapValidation.check(wad: wad)
            }
            _ = try? MapZip.read(d)
        }
        // Some mutations leave a zip readable (a flipped bit in a file's data is caught by its CRC, but not all of them
        // are in the data); the test is that nothing crashed.
        XCTAssertGreaterThan(read, 0)
    }

    func testTheMapChecksSurviveJunkFiles() throws {
        let wad = try MapWadTests.sample()
        for k in 0..<700 {
            var files = wad.files
            let path = ["map.json", "theme.json", "cast.json", "skins/red-team.json", "textures/ground.png", "props.json", "signatures.json"][k % 7]
            let base = files[path] ?? Data("{\"props\":[{\"model\":\"post\"}]}".utf8)
            var m = base
            for _ in 0...pick(3) { m = mutate(m) }
            files[path] = m
            _ = MapValidation.check(wad: MapWad(files: files))
        }
    }
}
