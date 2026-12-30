import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What's built round the road itself: its rows round a bend, a gallery's floor, a warp tunnel's outside, a bridge's deck
/// only where there's a drop, and a city street over a bank.
@Suite(.serialized)
struct RoadStructureTests {
    typealias RD = RouteDressing

    // MARK: Bends

    /// Round a hairpin the road's rows are close enough that no two turn far from each other; on the rest of it they're
    /// at their usual spacing.
    @Test func bendsAreRound() {
        let w = FenceRunTests.world("geant")
        let road = RD.roads(w)[0]
        // (From past the start line: this lap doubles back at its line, and its first and last points stay where the course
        // puts them, `roundCorners`' `pinHead` and `pinTail`.)
        var s = 15.0, rows = 0, close = 0, far = 0
        let most: Float = cos(15 * .pi / 180)
        while s < road.line.length - 15 {
            let step = RD.rowStep(road, s)
            #expect(step == 1 || step == 2 || step == 4)
            let turn = simd_dot(road.line.direction(s), road.line.direction(s + step))
            #expect(turn > most, "\(Int(s)) m: a row turns \(acos(min(turn, 1)) * 180 / .pi) degrees")
            rows += 1
            if step == 1 { close += 1 }
            if step == 4 { far += 1 }
            s += step
        }
        print("[road] geant: \(rows) rows, \(close) a metre apart, \(far) four; it had \(Int(road.line.length / 4))")
        #expect(close > 50, "the Col du Géant has hairpins")
        #expect(Double(rows) < road.line.length / 4 * 1.6)
    }

    // MARK: Galleries

    private func gallery(_ w: WorldModel) -> (road: RD.Road, s: Double, hill: Float)? {
        for road in RD.roads(w) {
            let g = RD.Galleries(w, road, 0, road.line.length)
            for s in stride(from: 0.0, to: road.line.length, by: 8) { if let hill = g.side(s) { return (road, s, hill) } }
        }
        return nil
    }

    /// Under its roof a gallery is floored from the road's edge to its wall on one side and its columns on the other, and
    /// nothing grows there.
    @Test func aGalleryHasAFloor() throws {
        let w = FenceRunTests.world("geant")
        let (road, s, hill) = try #require(gallery(w))
        let walk = try #require(VergeLook.book).galleries.walk
        var ch = RD.Chunk()
        let f = road.frame(s)
        RD.galleryStep(&ch, w, road, s, f, hill: hill, first: false, last: false)
        // Its walkways' corners at this frame: how far across, of those at the walkway's height.
        let across = ch.props.positions.filter { abs($0.y - f.p.y - walk) < 0.005 }.map { p in
            simd_dot(SIMD2(p.x - f.p.x, p.z - f.p.z), f.r) * hill
        }
        let hw = RouteMap.halfWidth
        for o in [hw + 0.05, RD.Galleries.wall, -(hw + 0.05), RD.Galleries.open + 0.35] {
            #expect(across.contains { abs($0 - o) < 0.05 }, "no floor \(o) m across")
        }
        #expect(ch.props.uvs.contains { $0.y <= -16 }, "it's drawn as concrete")
        for o: Float in [-(hw + 1), hw + 0.6] {
            let q = f.p + SIMD3(f.r.x, 0, f.r.y) * (o * hill)
            #expect(RoadsideTrees.inGallery(w, SIMD2(q.x, q.z)))
        }
        let out = f.p + SIMD3(f.r.x, 0, f.r.y) * (-(hw + 6) * hill)
        #expect(!RoadsideTrees.inGallery(w, SIMD2(out.x, out.z)))
    }

    /// A gallery is one design from one mouth to the other, whichever step asks, a mountain has several, and nothing of any
    /// of them, their portals too, hangs into the road.
    @Test func aGalleryIsWholeAndClear() throws {
        let w = FenceRunTests.world("geant")
        let book = try #require(VergeLook.book).galleries
        var seen: Set<String> = [], named: Set<String> = []
        for road in RD.roads(w) where road.site == nil {
            let g = RD.Galleries(w, road, 0, road.line.length)
            var s = 0.0
            while s < road.line.length {
                guard let hill = g.side(s), let run = RD.Galleries.run(w, road, s) else { s += 8; continue }
                #expect(run.hill == hill && run.from <= s && run.to > s)
                #expect(RD.Galleries.run(w, road, run.to - 1)?.from == run.from)
                #expect(RD.Galleries.run(w, road, run.from - 1)?.hill != hill && RD.Galleries.run(w, road, run.to + 1)?.hill != hill)
                #expect(run.design.snowy == nil || book.designs.filter { $0.snowy == nil || $0.snowy == run.design.snowy }.count > 1)
                if let name = run.name { named.insert(name) }
                print("[gallery] road \(road.id) \(Int(run.from))–\(Int(run.to)) \(run.design.name)")
                if seen.insert(run.design.name).inserted {
                    var clash = 0, solid = 0, fine = 0
                    for t in stride(from: run.from, to: run.to, by: 2) {
                        var ch = RD.Chunk()
                        RD.galleryStep(&ch, w, road, t, road.frame(t), hill: hill, first: t == run.from, last: t + 2 >= run.to)
                        #expect(!ch.props.isEmpty)
                        solid += (ch.props.indices.count + ch.glow.indices.count) / 3
                        fine += ch.fine.values.reduce(0) { $0 + $1.indices.count / 3 }
                        for m in [ch.props, ch.glow] + Array(ch.fine.values) {
                            #expect(m.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
                            for p in m.positions {
                                let f = road.frame(t + Double(simd_dot(SIMD2(p.x, p.z) - SIMD2(road.frame(t).p.x, road.frame(t).p.z), road.frame(t).d)))
                                let across = simd_dot(SIMD2(p.x - f.p.x, p.z - f.p.z), f.r), up = p.y - f.p.y
                                if abs(across) < RouteMap.halfWidth - 0.05, up > 0.1, up < GalleryDesign.headroom - 0.15 { clash += 1 }
                            }
                        }
                    }
                    print("[gallery] \(run.design.name): \(Int(Double(solid) * 8 / (run.to - run.from))) triangles in 8 m, and \(Int(Double(fine) * 8 / (run.to - run.from))) near you")
                    #expect(clash == 0, "\(run.design.name): \(clash) corners hang into the road")
                }
                s = run.to
            }
        }
        #expect(seen.count >= 3, "\(seen)")
        #expect(named.count > 10)
        print("[gallery] designs \(seen.sorted()), \(named.count) names")
    }

    // MARK: Warp tunnels

    /// A tunnel's outside lies wholly outside its inside, and stands clear of the road.
    @Test func aTunnelsSkinIsOutsideIt() {
        let skin = RD.TunnelShell.section()
        #expect(skin.count == 11)
        for (a, b) in zip(skin, skin.dropFirst()) {
            for t: Float in [0, 0.25, 0.5, 0.75] {
                let q = a + (b - a) * t
                // (The inside is 5.6 m round its middle.)
                #expect(simd_distance(q, SIMD2(0, RD.TunnelShell.centre)) > 5.65)
            }
        }
        #expect(skin.allSatisfy { $0.y > 3 || abs($0.x) > RouteMap.halfWidth + 0.5 })
    }

    /// Along the ground a tunnel lies in a bank on each side; over the sea it has none. Where it has one, nobody stands in it.
    @Test func tunnelsLieInTheLand() throws {
        let w = ClashTests.world("jezero", race: false)
        let out = try #require(VergeLook.book).tunnels.out
        var banked = 0, bare = 0
        for road in RD.roads(w) {
            for s in stride(from: 0.0, to: road.line.length, by: 4) where RD.tube(w, road, s) != nil {
                let f = road.frame(s)
                for side: Float in [-1, 1] {
                    let high = RD.tunnelBank(w, road, s, side: side)
                    let q = SIMD2(f.p.x, f.p.z) + f.r * (side * 10)
                    if high > 0 {
                        banked += 1
                        #expect(w.ground(q.x, q.y).h > f.p.y - 5)
                    } else {
                        bare += 1
                    }
                    if high > 1.5, banked % 25 == 0 {
                        let p = f.p + SIMD3(f.r.x, 0, f.r.y) * (side * (out - 0.6))
                        let person = Footprint.round(.race, "spectator", p, radius: 0.3, height: 1.9)
                        #expect(RD.spanGround(w, road, s, "tunnel").contains { $0.overlaps(person) })
                    }
                }
            }
        }
        print("[tunnel] jezero: \(banked) lengths of bank, \(bare) without")
        #expect(banked > 0)
        #expect(bare > 0)
    }

    // MARK: Bridges

    /// A deck where the ground falls, a little past it either way, whole to the bridge's own ends where it nearly reaches
    /// them, and two close together made one.
    @Test func decksAreWhereTheGroundFalls() {
        typealias D = BridgeDecks
        // 400 m, looked at every 4: level but for 160…240 m.
        var falls = [Float](repeating: 0.2, count: 101)
        for i in 40...60 { falls[i] = 12 }
        falls[39] = 1.5
        #expect(D.decks(falls, length: 400) == [Float(39 * 4) - D.pad...Float(60 * 4) + D.pad])
        // A dip beside the road that never comes to a drop is no bridge.
        #expect(D.decks([Float](repeating: 1.5, count: 101), length: 400).isEmpty)
        // Another drop 20 m on joins it; one far off doesn't.
        for i in 66...70 { falls[i] = 12 }
        #expect(D.decks(falls, length: 400).count == 1)
        for i in 86...88 { falls[i] = 12 }
        #expect(D.decks(falls, length: 400).count == 2)
        // One that all but reaches an end runs on to it.
        falls[4] = 12
        #expect((D.decks(falls, length: 400).first?.lowerBound ?? 0) < -1000)
    }

    /// On the course over Ponte Bianco the bridge has its deck over the water, and none where its road runs inland on level
    /// ground.
    @Test func noParapetsInTheMeadows() {
        let w = FenceRunTests.world("bianca")
        let sea = w.waterLevel ?? 0
        var ashore = 0, over = 0
        for road in RD.roads(w) {
            for s in stride(from: 0.0, to: road.line.length, by: 4) where RD.bridgeLine(w, road, s) != nil {
                let f = road.frame(s)
                let falls = [-1, 1].map { (side: Float) -> Float in
                    let q = SIMD2(f.p.x, f.p.z) + f.r * (side * 10)
                    let h = w.ground(q.x, q.y).h
                    return h < sea ? 100 : f.p.y - h
                }.max() ?? 0
                if RD.span(w, road, s) == nil {
                    ashore += 4
                    #expect(falls < 5, "road \(road.id) at \(Int(s)) m: a drop of \(falls) m and no parapet")
                    #expect(!w.onDeck(SIMD2(f.p.x, f.p.z), within: 5))
                    let made: RoadSurface = w.roadSurface(at: SIMD2(f.p.x, f.p.z), height: f.p.y)
                    #expect(made != .concrete || w.route.crossings.contains { simd_distance(SIMD2(f.p.x, f.p.z), $0.point) < 60 }, "road \(road.id) at \(Int(s)) m: concrete with no deck")
                } else if falls > 10 {
                    over += 4
                }
            }
        }
        print("[bridges] bianca: \(over) m of deck over a drop, \(ashore) m of bridge road on level ground")
        #expect(ashore > 200)
        #expect(over > 200)
    }

    // MARK: Streets

    /// A street's ribbon covers the ground under it, and never stands above the highest of it.
    @Test func aStreetLiesOnItsBank() {
        // The foot of a river's bank at one kerb, its top at the middle: the top end stays at the top.
        let (a, b) = StreetSection.over(-1, 0.7, between: [0.4, 0.7])
        #expect(b == Float(0.7))
        #expect(a <= 0.7 && a + (b - a) / 3 >= 0.4 - 1e-4)
        // With its top end held, the low end comes up only as far as it must.
        let steep = StreetSection.over(-1, 1, between: [0.7, 0.8])
        #expect(steep.1 == 1 && abs(steep.0 - 0.55) < 1e-3)
        // A rise between two level ends lifts them both to it.
        let rise = StreetSection.over(0, 0, between: [0.5])
        #expect(rise.0 == 0.5 && rise.1 == 0.5)
        // Level or hollow ground lifts nothing.
        let hollow = StreetSection.over(1, 1, between: [0.2, 0.9])
        #expect(hollow.0 == 1 && hollow.1 == 1)
    }
}
