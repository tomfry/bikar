import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// A made-up town's blocks and streets (`TownBlock`, `RouteDressing.townStreet`, `WaterQuay`, `Backstreets.ribbons`,
/// `TownYards`): ground floors and windows that start at the ground, signs on their fascias, towers of a few shapes within
/// their plots, and the quay, street trees and yards round the harbour.
@Suite(.serialized)
struct TownBlockTests {
    private static func kit() throws -> CityLook { try #require(MapKits.city("velora")) }

    private static func build(_ block: TownBlock, height: Float, base: Float = -0.5, side: Float = 1) -> (chunk: RouteDressing.Chunk, made: TownBlock.Made) {
        var ch = RouteDressing.Chunk()
        let made = block.walls(&ch, base: SIMD3(0, base, 0), width: 24, depth: 16, height: height, yaw: 0, tint: .one, facing: side, dice: (3, 5))
        return (ch, made)
    }

    /// On ground from 0 to 2 m with its pavement at 2.16: no window or shop front starts under either, and the sign sits on
    /// its shop front.
    @Test func aBlockStandsOnItsPavement() throws {
        var block = TownBlock(kit: try Self.kit(), low: 0, high: 2, hash: 11)
        block.street = true
        block.heart = true
        block.pavement = { _ in 2.16 }
        let (ch, made) = Self.build(block, height: 20)
        let shops = ch.textured.filter { $0.key.hasPrefix("facade:shopfront") }.flatMap(\.value.positions)
        try #require(!shops.isEmpty, "a shop front in the town's heart")
        #expect(shops.allSatisfy { abs($0.x + 8) < 0.01 }, "on its front alone")
        #expect(shops.map(\.y).min()! > 2.15, "a shop front under the pavement")
        // Its storeys' windows, the world's or in the town's own facade.
        let storeys = ch.windows.positions + ch.textured.filter { !$0.key.hasPrefix("facade:shopfront") }.flatMap(\.value.positions)
        #expect(!storeys.isEmpty && storeys.map(\.y).min()! > 1.99, "windows in the ground")
        let sign = try #require(made.sign)
        #expect(abs(sign.z) + sign.width / 2 < 12 && sign.width <= 2.61)
        #expect(sign.y > 2.16 + 1.8 && sign.y + sign.height < 2.16 + 4.2 * 1.3 + 0.8)
        // The other side of the street's faces the other way.
        let other = Self.build(block, height: 20, side: -1).chunk.textured.filter { $0.key.hasPrefix("facade:shopfront") }.flatMap(\.value.positions)
        #expect(!other.isEmpty && other.allSatisfy { abs($0.x - 8) < 0.01 })
    }

    /// The town's blocks wear its fronts: a few kinds of storey each, a stack of balconies that never reaches an end or the
    /// top storey, and different ones from block to block.
    @Test func aTownsBlocksDiffer() throws {
        let kit = try Self.kit()
        var fronts: Set<String> = [], kinds: [Int] = []
        for hash in UInt32(0)..<40 {
            var block = TownBlock(kit: kit, low: 0, high: 0, hash: hash &* 7919)
            block.street = true
            let (ch, made) = Self.build(block, height: 22)
            let front = try #require(made.front)
            fronts.insert(front.middle.joined() + front.first.joined())
            let uvs = ch.textured.first { $0.key.hasPrefix("facade:windows-town") }?.value.uvs ?? []
            let rows = Set(stride(from: 0, to: uvs.count - 3, by: 4).map { i in ((uvs[i..<i + 4].map(\.y).min()! * 8).rounded()).truncatingRemainder(dividingBy: 8) })
            kinds.append(rows.count)
            #expect(ch.textured.values.flatMap(\.positions).allSatisfy { abs($0.x) < 8.05 && abs($0.z) < 12.05 && $0.y < 21.6 })
        }
        #expect(fronts.count > 4, "\(fronts)")
        #expect(kinds.allSatisfy { $0 > 2 }, "\(kinds)")
        let facade = try #require(kit.facade("windows-town"))
        var s = Landmarks.CityBuild.Section(.zero, SIMD2(28, 0), hash: 5)
        s.front = try #require(kit.kit.fronts["shutters"])
        for n in 3...12 {
            #expect(!s.between(0, of: n) && !s.between(n - 1, of: n))
            let runs = s.runs(n, 0, 1)
            #expect(abs(runs.reduce(0) { $0 + $1.t1 - $1.t0 } - 1) < 0.001 && (n < 4 || runs.contains(where: \.between)), "\(n) bays")
        }
        #expect(s.storeys(5, facade, floored: true, between: true).last.map { _ in s.kind(4, of: 5, facade, floored: true, between: true)?.name } == "attic")
    }

    /// Without a kit (a lit town, any other map) it has the world's windows, down to its highest ground.
    @Test func aBlockWithoutAKit() {
        let (ch, made) = Self.build(TownBlock(low: 0, high: 1.5, hash: 11), height: 20)
        #expect(ch.textured.isEmpty && made.mast && made.sign == nil && made.half == SIMD2(8, 12))
        #expect(!ch.windows.isEmpty && ch.windows.positions.map(\.y).min()! > 1.49)
    }

    /// Towers wear a facade, stay within their plots whatever their shape, and don't all have the same top or a mast.
    @Test func towersAreOfAFewShapes() throws {
        let kit = try Self.kit()
        var setIn = 0, masts = 0
        for hash in UInt32(0)..<80 {
            let (ch, made) = Self.build(TownBlock(kit: kit, low: 0, high: 0, hash: hash &* 7919), height: 95)
            #expect(ch.textured.keys.contains { $0.hasPrefix("facade:curtain") || $0.hasPrefix("facade:ribbon") })
            for p in ch.props.positions + ch.textured.values.flatMap(\.positions) {
                #expect(abs(p.x) < 8.25 && abs(p.z) < 12.25 && p.y < 94.6)
            }
            #expect(made.half.x <= 8 && made.half.y <= 12)
            if made.half.x < 7.9 { setIn += 1 }
            if made.mast { masts += 1 }
        }
        #expect((25...75).contains(setIn), "\(setIn) of 80 set in")
        #expect((8...35).contains(masts), "\(masts) of 80 with a mast")
    }

    /// The water's edge is found wherever it is from 44 to 130 m, straight on or at an angle, and nowhere else.
    @Test func theQuayFindsTheWater() throws {
        for (shore, slant) in [(Float(60), Float(1)), (108, 1), (117, 0.7), (128, 0.9)] {
            let edge = try #require(WaterQuay.edge({ (shore - $0) * slant }))
            #expect(edge > shore - 1.6 / slant && edge < shore + 1, "\(edge) for \(shore)")
        }
        let near = WaterQuay.edge({ 30 - $0 }), far = WaterQuay.edge({ 200 - $0 }), none = WaterQuay.edge({ _ in 130 })
        #expect(near == nil, "a quay by the road is its own")
        #expect(far == nil && none == nil)
    }

    /// A street's ribbon runs as far as it's open, from whichever end is.
    @Test func ribbonsStopAtARoad() throws {
        let whole = try #require(Backstreets.stretch(0, 12, open: { _ in true })), none = Backstreets.stretch(0, 12, open: { _ in false })
        #expect(whole.0 == 0 && whole.1 == 12)
        #expect(none == nil)
        let a = try #require(Backstreets.stretch(0, 12, open: { $0 < 7 })), b = try #require(Backstreets.stretch(0, 12, open: { $0 > 7 }))
        #expect(a.0 == 0 && a.1 < 7 && a.1 > 6.5)
        #expect(b.1 == 12 && b.0 > 7 && b.0 < 7.5)
    }

    /// Along the harbour's front there's a quay at the water's edge, trees and cars along the street, and something on the
    /// empty blocks; the yards are level, dry and off every road.
    @Test func theHarbourHasAQuay() throws {
        let w = WarpGateTests.world("harbour")
        var found: [String: Int] = [:]
        for job in RouteDressing.jobs(w) where RouteDressing.roads(w)[job.road].id == -1 && job.b > 2000 && job.a < 4400 {
            let chunk = RouteDressing.buildChunk(w, job, units: .metric, record: true)
            for f in chunk.footprints ?? [] {
                found[f.kind, default: 0] += 1
                if f.kind == "bollard" {
                    #expect(w.shoreDistance(f.centre, limit: 60) < 4, "a bollard away from the water")
                    #expect(f.y0 > (w.waterLevel ?? 0) + 1)
                }
                if f.kind == "yard" {
                    #expect(w.index.nearest(f.centre, within: RouteMap.halfWidth + 8) == nil, "a yard on the road")
                    #expect(w.shoreDistance(f.centre, limit: 60) > 8)
                }
            }
        }
        #expect(found["bollard", default: 0] > 60, "\(found)")
        #expect(found["boat", default: 0] > 5 && found["crane", default: 0] > 2)
        #expect(found["tree", default: 0] > 40)
        #expect(found["car", default: 0] > 10)
        #expect(found["yard", default: 0] > 20)
        // Trade and people: awnings, things outside the shops, scooters, and people out in twos.
        print("[town] \(found.sorted { $0.key < $1.key })")
        #expect(found["awning", default: 0] > 20 && found["shop", default: 0] > 10 && found["scooter", default: 0] > 5)
        #expect(found["spectator", default: 0] > 40)
    }
}
