import Foundation
import XCTest
@testable import BikarCore

/// The maps in Content/community/maps as a rider sees them, from their own files: nothing stands on a road, a wood's trees
/// are trees of a wood's height, the Blocklands' lakes have room for a beach; and Velora's ferry keeps to the water.
final class CommunityMapsTests: XCTestCase {
    static let content: URL = {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        return root.appendingPathComponent("Content")
    }()

    private func file(_ path: String) throws -> Data {
        let url = Self.content.appendingPathComponent(path)
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("no \(path) in this checkout") }
        return try Data(contentsOf: url)
    }

    private func map(_ name: String) throws -> MapFile {
        var warnings: [MapIssue] = []
        return try MapFile(data: try file("community/maps/\(name)/map.json"), warnings: &warnings)
    }

    // MARK: On the road

    private func shape(_ size: SIMD3<Float>, from y: Float = 0) -> ModelGround.Shape {
        ModelGround.Shape(lo: SIMD3(-size.x / 2, y, -size.z / 2), hi: SIMD3(size.x / 2, y + size.y, size.z / 2))
    }

    func testWhatStandsOnTheRoadIsWarnedOfAndWhatSpansItIsnt() throws {
        let roads = MapOnRoad.Roads([[SIMD2(0, -200), SIMD2(0, 200)]])
        let props = try MapProps.read(Data(#"""
            { "props": [ { "model": "post", "at": [4.6, 10] }, { "model": "post", "at": [8, 10] }, { "model": "arch", "at": [0, 0] },
                         { "model": "sign", "at": [2, 40], "lift": 5 }, { "model": "stud", "at": [0, 60] }, { "model": "base:scene-fingerpost", "at": [-5.2, 90] },
                         { "model": "base:sprint-arch", "at": [0, 120] }, { "scene": "corner", "at": [10, -50], "yaw": 180 } ] }
            """#.utf8))
        var scene = PropScene()
        scene.pieces = [PropScene.Piece(model: "post", at: SIMD2(7, 0))]
        let shapes = ["post": shape(SIMD3(0.2, 2, 0.2)), "arch": shape(SIMD3(14, 7, 1)), "sign": shape(SIMD3(2, 1, 0.1)),
                      "stud": shape(SIMD3(0.2, 0.05, 0.2), from: -0.6)]
        let issues = MapOnRoad.issues(props, scenes: ["corner": scene], shapes: shapes, roads: roads)
        XCTAssertEqual(issues.map(\.path), ["props.json props[0].at", "props.json props[5].at", "props.json props[7].at"], "\(issues)")
        XCTAssertTrue(issues.allSatisfy { !$0.isError }, "a warning: an arch or a door may stand there on purpose")
    }

    func testNothingStandsOnTheCommunityMapsRoads() throws {
        for name in ["box-hill", "cheddar-gorge", "blocklands", "inferno-run"] {
            let folder = Self.content.appendingPathComponent("community/maps/\(name)")
            guard FileManager.default.fileExists(atPath: folder.path) else { throw XCTSkip("no community maps in this checkout") }
            let report = MapValidation.check(wad: try MapWad.read(folder: folder))
            let onRoad = report.issues.filter { $0.message.contains("stands on the road") }
            XCTAssertTrue(onRoad.isEmpty, "\(name): \(onRoad.prefix(5))")
        }
    }

    // MARK: Trees

    /// Real woods aren't made of roadside trees grown to three times their size (a trunk nearly 3 m across), nor of ones left
    /// at 6 m: Box Hill's and Cheddar's are Bikar's forest trees, 12 m or taller.
    func testRealWoodsAreOfForestTrees() throws {
        let heights: [String: Double] = ["base:forest-beech": 24.2, "base:forest-oak": 20.2, "base:forest-pine": 26.2]
        for name in ["box-hill", "cheddar-gorge"] {
            let props = try MapProps.read(try file("community/maps/\(name)/props.json"))
            var forest = 0
            for (i, p) in props.props.enumerated() {
                guard case .model(let model) = p.thing else { continue }
                if model == "base:broadleaf-tree" {
                    let most = Double(p.vary?.scale?.upperBound ?? 1) * p.scale
                    XCTAssertLessThanOrEqual(most, 1.4, "\(name) props[\(i)]: a roadside tree at \(most) times its size")
                } else if let h = heights[model] {
                    if case .scatter(let s) = p.place {
                        forest += s.count
                        let most = Double(p.vary?.scale?.upperBound ?? 1) * (s.scale.map { Double($0.upperBound) } ?? 1)
                        XCTAssertGreaterThanOrEqual(h * most, 9, "\(name) props[\(i)]")
                    } else {
                        forest += 1
                    }
                }
            }
            XCTAssertGreaterThan(forest, 1000, "\(name)'s woods")
        }
    }

    func testBoxHillHasNoStillSpectators() throws {
        let props = try MapProps.read(try file("community/maps/box-hill/props.json"))
        XCTAssertFalse(props.props.contains { if case .model(let m) = $0.thing { return m == "base:spectator" || m == "base:crowd-flag" } else { return false } })
    }

    // MARK: The Blocklands' lakes

    /// The lakes' shores run along the blocks (4 m), step in and out, and lie well off every road.
    func testTheBlocklandsShoresStepAlongTheBlocks() throws {
        let map = try self.map("blocklands")
        let lake = try XCTUnwrap(map.world.terrain?.lakes.first { $0.name == "Lantern Lake" })
        for (a, b) in zip(lake.points, lake.points.dropFirst() + lake.points.prefix(1)) {
            XCTAssertTrue(a.x.truncatingRemainder(dividingBy: 4) == 0 && a.y.truncatingRemainder(dividingBy: 4) == 0, "\(a)")
            XCTAssertTrue((a.x == b.x) != (a.y == b.y), "\(a) to \(b) runs along the blocks")
            XCTAssertLessThanOrEqual(abs(a.x - b.x) + abs(a.y - b.y), 160, "no long straight shore: \(a) to \(b)")
        }
        XCTAssertGreaterThanOrEqual(lake.bank ?? 0, 30, "room for a beach")
    }

    // MARK: Velora's ground

    /// Velora's ground is shaped, not cut: no straight cliff runs along a line of the grid.
    func testVelorasGroundHasNoStraightCuts() throws {
        var warnings: [MapIssue] = []
        let map = try MapFile(data: try file("Maps/velora/map.json"), warnings: &warnings)
        let grid = try HeightGrid(try XCTUnwrap(map.world.terrain?.grid), png: try file("Maps/velora/heights.png"))
        let up = (grid.high - grid.low) / 65_535, w = grid.width, h = grid.height, z = grid.samples
        func step(_ a: Int, _ b: Int) -> Double { abs(Double(z[a]) - Double(z[b])) * up }
        // A cut: a step of over 6 m, three times the ground's either side of it, cell after cell along one line.
        var longest = 0
        func cut(_ at: Int, _ across: Int) -> Bool {
            let d = step(at, at - across)
            return d > 6 && d > 3 * max(step(at - across, at - 2 * across), step(at + across, at))
        }
        for j in 2..<h - 1 { var run = 0; for i in 0..<w { run = cut(j * w + i, w) ? run + 1 : 0; longest = max(longest, run) } }
        for i in 2..<w - 1 { var run = 0; for j in 0..<h { run = cut(j * w + i, 1) ? run + 1 : 0; longest = max(longest, run) } }
        XCTAssertLessThan(longest, 50, "a cliff straight along the grid for \(longest) cells")
    }

    // MARK: Velora's ferry

    /// Every point of the ferry's course is out at sea, with 1.5 m or more of water under it.
    func testVelorasFerryKeepsToTheWater() throws {
        var warnings: [MapIssue] = []
        let map = try MapFile(data: try file("Maps/velora/map.json"), warnings: &warnings)
        let terrain = try XCTUnwrap(map.world.terrain)
        let grid = try HeightGrid(try XCTUnwrap(terrain.grid), png: try file("Maps/velora/heights.png"))
        let life = try XCTUnwrap(JSONSerialization.jsonObject(with: try file("Maps/velora/life.json")) as? [String: Any])
        let ferry = try XCTUnwrap((life["movers"] as? [[String: Any]])?.first { $0["name"] as? String == "ferry" })
        let stops = try XCTUnwrap((ferry["path"] as? [String: Any])?["points"] as? [[Double]]).map { SIMD2($0[0], $0[1]) }
        func inside(_ p: SIMD2<Double>, _ ring: [SIMD2<Double>]) -> Bool {
            var hit = false
            for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (a.y > p.y) != (b.y > p.y) {
                if p.x < a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y) { hit.toggle() }
            }
            return hit
        }
        let n = stops.count
        for i in 0..<n {
            // The curve the ride draws through them (`MapLife.smooth`: a uniform Catmull-Rom).
            let a = stops[(i + n - 1) % n], b = stops[i], c = stops[(i + 1) % n], d = stops[(i + 2) % n]
            for k in 0..<48 {
                let t = Double(k) / 48
                let slope: SIMD2<Double> = (c - a) * t
                let bend: SIMD2<Double> = (a * 2 - b * 5 + c * 4 - d) * (t * t)
                let twist: SIMD2<Double> = (b * 3 - a - c * 3 + d) * (t * t * t)
                let p: SIMD2<Double> = (b * 2 + slope + bend + twist) * 0.5
                XCTAssertFalse(terrain.coasts.contains { inside(p, $0) }, "aground at \(p)")
                XCTAssertLessThanOrEqual(grid.height(atMetres: p), -1.5, "shallow at \(p)")
            }
        }
    }
}
