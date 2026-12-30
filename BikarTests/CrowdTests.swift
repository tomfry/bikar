import Foundation
import Metal
import SceneKit
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The crowds' authored people (`RouteDressing.crowdPerson`): the man, the woman and the child are in the bundle (the
/// base's man.obj, woman.obj and child.obj), made ready for the crowd's shader (`CrowdRig`: every corner carries where it
/// rests in its model, what it hangs from, and on the face where the face picture goes); the crowd is about nine men and
/// nine women to each child, dressed many ways, doing many things, the same every time; `base:spectator`, where a map
/// places it, is one of them; and a finish chunk's crowd is the people, full in its front row, lighter behind.
struct CrowdTests {
    /// A corner's numbers read back as the shader reads them (`CrowdRig.shaderBody`): its part, the two numbers under
    /// it, where it rests in the model (an arm's as if its shoulder were on the body's middle, front to back) and the
    /// neck's or the shoulder's height.
    static func decode(_ uv: SIMD2<Float>, _ n: SIMD3<Float>) -> (part: UInt32, a: UInt32, b: UInt32, p: SIMD3<Float>, w: Float) {
        var q = CrowdRig.unpack(uv.y)
        let xy = UInt32(n.x), zw = UInt32(n.y)
        let p = SIMD3(Float(xy >> 12) * 0.0005 - 1.024, Float(xy & 4095) * 0.00075 - 1.0, Float(zw >> 12) * 0.0005 - 1.024)
        // (A bare forearm or hand is on the arm on its side.)
        if q & 7 == CrowdRig.bare { q = (q & ~7) | (p.x < 0 ? 3 : 5) }
        let part = q & 7
        // (An arm's in millimetres, off its own layout.)
        if (2...5).contains(part) {
            let arm = CrowdRig.Arm(q, height: zw & 4095)
            return (part, arm.half * 4, arm.drop * 4, p, arm.shoulder)
        }
        return (part, (q >> 3) & 511, (q >> 12) & 511, p, Float(zw & 4095) * 0.0005)
    }

    /// A chunk's people as they're drawn beside you, in one mesh.
    static func mesh(_ ch: RouteDressing.Chunk) -> MeshData {
        var m = MeshData()
        for c in ch.people { c.put(c.detailed ? c.full : c.mid, into: &m) }
        return m
    }

    @Test func authoredPeopleAreReady() throws {
        #expect(RouteDressing.crowdPeople.count == 3, "man, woman and child")
        #expect(RouteDressing.crowdPeopleMid.count == 3, "man, woman and child, middle versions")
        for (i, person) in (RouteDressing.crowdPeople + RouteDressing.crowdPeopleMid).enumerated() {
            #expect(person.forearms, "person \(i): elbows that bend")
            var parts = Set<UInt32>(), faces = 0
            for part in person.parts {
                #expect(part.mesh.normals.count == part.mesh.positions.count)
                for k in part.mesh.positions.indices {
                    let uv = part.mesh.uvs[k]
                    #expect(uv.y >= -1 && uv.y < -0.5, "\(part.name): not one of the crowd's people")
                    let d = Self.decode(uv, part.mesh.normals[k])
                    parts.insert(d.part)
                    // Where it rests, to within the numbers' half millimetre (an arm's front to back as the shader has it).
                    var rest = part.mesh.positions[k]
                    if d.part >= 2 {
                        rest.z = d.p.z
                        // Its shoulder: half-width, height.
                        #expect(abs(Float(d.a) * 0.001 - 0.2 * person.height / 1.78) < 0.08, "\(part.name): shoulder \(d.a) mm")
                        #expect(d.w > person.height * 0.6 && d.w < person.height * 0.9)
                    }
                    #expect(simd_distance(rest, d.p) < 0.001, "\(part.name): \(rest) read back as \(d.p)")
                    if part.name == "skin-face" && (d.a > 0 || d.b > 0) { faces += 1 }
                }
            }
            // The body, the head, both upper arms and both forearms; the face mapped onto the picture.
            #expect(parts == [0, 1, 2, 3, 4, 5], "person \(i): parts \(parts.sorted())")
            #expect(faces > 6, "person \(i): \(faces) corners of the face on the picture")
            // A flag-holder's hand, over the head.
            #expect(person.flagHand.y > person.height && person.flagHand.x > 0.1, "person \(i): flag hand \(person.flagHand)")
        }
        // Cheering, the hands go over the head; waving, the right hand is up by the head, on the right.
        let man = try #require(ModelLibrary.model("base:man"))
        let armR = try #require(man.part("arm-right")), foreR = man.part("forearm-right")
        let height = RouteDressing.crowdPeople[0].height
        #expect(CrowdRig.hand(of: man, arm: armR, fore: foreR, pose: CrowdRig.cheering).y > height)
        let wave = CrowdRig.hand(of: man, arm: armR, fore: foreR, pose: CrowdRig.wave)
        #expect(wave.y > height * 0.85 && wave.x > 0.4)
        let relaxed = CrowdRig.hand(of: man, arm: armR, fore: foreR, pose: CrowdRig.relaxed)
        #expect(relaxed.y < height * 0.55)
        // (Baked in at one level, so a light one: in full they'd cost more than the crowd.)
        #expect(RouteDressing.crowdDog.map { $0.indices.count / 3 < 800 } ?? false)
    }

    /// Whoever claps, claps: at the contact the two palms are flat together on the body's middle, level with each other and not
    /// through each other, whatever the build, near and in the rows behind, whichever leg they stand on; between claps they're
    /// 15 to 25 cm apart, up in front of the chest, the elbows bent. Mars's people too.
    @Test func thePalmsMeetInAClap() throws {
        let mars = (1...6).flatMap { n in [ModelLibrary.model("base:spectator-mars-\(n)"), ModelLibrary.model("base:spectator-mars-\(n)", .mid)] }
        let all: [CrowdRig.Person] = RouteDressing.crowdPeople + RouteDressing.crowdPeopleMid + RouteDressing.crowdKinds.flatMap { $0 }.flatMap { [$0.full, $0.mid] }
            + mars.compactMap { $0 }.compactMap { CrowdRig.make($0) }
        #expect(all.count > 60, "\(all.count) people")
        for (i, person) in all.enumerated() where person.forearms {
            for (way, parts) in [person.parts, person.mirrored].enumerated() {
                // Each hand's corners (from the palm on) at a gap.
                func hands(_ gap: Float, _ raise: Float) -> [[SIMD3<Float>]] {
                    var out: [[SIMD3<Float>]] = [[], []]
                    for part in parts {
                        for k in part.mesh.positions.indices {
                            let uv = part.mesh.uvs[k], n = part.mesh.normals[k], q = CrowdRig.unpack(uv.y)
                            guard q & 7 == 3 || q & 7 == 5 else { continue }
                            let arm = CrowdRig.Arm(q, height: UInt32(n.y) & 4095), side: Float = q & 7 == 3 ? -1 : 1
                            let d = Self.decode(uv, n).p - SIMD3(side * arm.side, arm.shoulder, 0)
                            guard d.y < -(arm.upper + arm.fore) - 0.03 else { continue }
                            out[side < 0 ? 0 : 1].append(SIMD3(side * arm.side, arm.shoulder, 0)
                                + CrowdRig.clap(d, arm: arm, side: side, hand: true, gap: gap, raise: raise))
                        }
                    }
                    return out
                }
                for raise: Float in [0, 1] {
                    let shut = hands(0, raise)
                    let left = try #require(shut[0].map(\.x).max()), right = try #require(shut[1].map(\.x).min())
                    #expect(right - left < 0.02, "person \(i).\(way): palms \(right - left) m apart at the contact")
                    #expect(left < 0.003 && right > -0.003, "person \(i).\(way): one hand in the other, \(left) and \(right)")
                    func middle(_ h: [SIMD3<Float>]) -> SIMD3<Float> { h.reduce(.zero, +) / Float(h.count) }
                    let (a, b) = (middle(shut[0]), middle(shut[1]))
                    #expect(abs(a.y - b.y) < 0.025 && abs(a.z - b.z) < 0.025, "person \(i).\(way): hands past each other, \(a) and \(b)")
                    #expect(a.z < -0.15 && a.y > 0.45 * person.height && a.y < 0.85 * person.height, "person \(i).\(way): hands at \(a)")
                }
                for gap in [CrowdRig.clapParts.x, CrowdRig.clapParts.x + CrowdRig.clapParts.y] {
                    let open = hands(gap, 1)
                    let apart = (open[1].map(\.x).min() ?? 0) - (open[0].map(\.x).max() ?? 0)
                    #expect((0.15...0.25).contains(apart), "person \(i).\(way): palms \(apart) m apart between claps")
                }
            }
        }
        // Whoever has something in their hand doesn't clap.
        #expect(CrowdRig.Action.allCases.allSatisfy { $0.holds == nil || $0.shown != .clap })
    }

    /// What the crowd does: a third clap as the riders come, one in ten point them out with the arm on the side they come
    /// from, most of the rest watch, some with hands on hips or arms folded; a few wave, cheer or jump, and some of those hold up a flag; each copy's numbers (`CrowdRig.stamp`) say so, and
    /// face the way it stands.
    @Test func whatTheCrowdDoes() throws {
        var rng = SeededRNG(seed: 11)
        var counts = [Int](repeating: 0, count: CrowdRig.Action.allCases.count), flags = 0, n = 0
        for i in 0..<3000 {
            var ch = RouteDressing.Chunk()
            try #require(RouteDressing.crowdPerson(&ch, SIMD3(Float(i), 0, 0), toRoad: SIMD3(1, 0, 0), along: SIMD3(0, 0, 1),
                                                   rng: &rng, dog: false, full: i % 3 == 0) != nil)
            let drawn = Self.mesh(ch)
            let stamps = Set(drawn.uvs.filter { $0.y < -0.5 }.map { UInt32($0.x) })
            #expect(stamps.count == 1, "one copy, one set of numbers")
            let s = try #require(stamps.first)
            let action = Int((s >> 13) & 15)
            counts[action] += 1
            n += 1
            // Facing the road (+x): yaw -π/2 in 128ths of a turn.
            #expect(Int((s >> 6) & 127) == 96, "facing \((s >> 6) & 127)")
            if drawn.uvs.contains(where: { $0.y >= 5 && $0.y < 6 }) { flags += 1; #expect(action == CrowdRig.Action.flag.rawValue) }
        }
        let share = counts.map { Double($0) / Double(n) }
        print("[crowd] actions \(zip(CrowdRig.Action.allCases.map { "\($0)" }, counts).map { "\($0) \($1)" }), flags \(flags)")
        #expect((0.16...0.35).contains(share[CrowdRig.Action.watch.rawValue]))
        #expect((0.26...0.4).contains(share[CrowdRig.Action.clap.rawValue]))
        // The road runs along +z and they face +x, their right to +z: the riders come from their left.
        #expect((0.07...0.16).contains(share[Int(CrowdRig.Action.pointLeft.code)]) && share[CrowdRig.Action.pointRight.rawValue] == 0)
        #expect(CrowdRig.Action.pointRight.pointing(toRoad: SIMD3(1, 0, 0), along: SIMD3(0, 0, -1)) == .pointRight)
        #expect(CrowdRig.points.contains("act == \(CrowdRig.Action.pointLeft.code)u") && CrowdRig.points.contains("act == \(CrowdRig.Action.pointRight.code)u"))
        // Nobody on Smooth points, so its shader hasn't a line about it.
        #expect(WorldShaders.animatePoints.contains(CrowdRig.points) && !WorldShaders.animate.contains("act == 15u"))
        #expect(share[CrowdRig.Action.pockets.rawValue] > 0.06 && share[CrowdRig.Action.lean.rawValue] == 0, "nobody leans without a barrier")
        #expect(share[CrowdRig.Action.hips.rawValue] > 0.06 && share[CrowdRig.Action.folded.rawValue] > 0.05)
        let up = [CrowdRig.Action.waveLeft, .waveRight, .cheer, .jump, .flag].map { share[$0.rawValue] }.reduce(0, +)
        #expect((0.04...0.1).contains(up), "arms up: \(up)")
        #expect(flags > 0)
    }

    /// The crowd stands as people do: most of them with someone, a body's width apart, children only with others; turned
    /// towards each other and up the road, not a parade; the front of it at the barriers, some of them leaning there.
    @Test func theCrowdStandsInCompany() throws {
        let (w, finish) = try Self.trefoil()
        let line = w.route.main
        var people: [CrowdCopy] = []
        for job in RouteDressing.jobs(w) where job.road == 0 && job.a < finish + 60 && job.b > finish - 330 {
            var ch = RouteDressing.Chunk()
            var dice = SeededRNG(seed: 1)
            let road = RouteDressing.roads(w)[0]
            RouteDressing.boards(w, road, finish - 320, finish - 200, job.a, job.b, &ch, &dice)
            RouteDressing.crowdZone(w, road, finish - 330, finish - 5, job.a, job.b, &ch, density: { t in RouteDressing.finishCrowd(w, road, finish - 330 + 325 * Double(t), line: finish) }, barrier: true)
            people += ch.people
        }
        #expect(people.count > 150)
        var alone = 0, turned: [Float] = [], rail = 0, leaning = 0, close = 0, lonelyChildren = 0
        for (i, c) in people.enumerated() {
            let others = people.indices.filter { $0 != i }.map { simd_distance(people[$0].p, c.p) }
            let nearest = others.min() ?? 99
            if nearest > 1.1 { alone += 1; if c.ref?.hasPrefix("base:child") ?? false { lonelyChildren += 1 } }
            if nearest < 0.4 { close += 1 }
            let at = w.index.nearest(SIMD2(c.p.x, c.p.z), within: 20)?.foot ?? .zero
            let toRoad = yawFacing(at - SIMD2(c.p.x, c.p.z))
            turned.append(abs(atan2(sin(c.yaw - toRoad), cos(c.yaw - toRoad))))
            if simd_distance(at, SIMD2(c.p.x, c.p.z)) < RouteDressing.behindRail + 0.15 { rail += 1 }
            if c.action == .lean { leaning += 1; #expect((turned.last ?? 9) < 0.3, "leaning square to it") }
        }
        let spread = turned.filter { $0 > 0.15 }.count
        print("[crowd] finish: \(people.count) people, \(alone) alone, \(rail) at the front, \(leaning) leaning, \(spread) turned more than 9 degrees, \(close) in each other; \(Int(line.length)) m")
        #expect(close == 0)
        #expect(lonelyChildren == 0)
        #expect(Double(alone) < Double(people.count) * 0.25)
        // Packed over the last 150 m, two deep at least; nobody's child is behind a board.
        let packed = people.filter { simd_distance($0.p, line.point(finish - 75)) < 72 }
        print("[crowd] finish: \(packed.count) in the last 150 m")
        #expect(packed.count > 450)
        #expect(Double(spread) > Double(people.count) * 0.4)
        #expect(Double(rail) > Double(people.count) * 0.3)
        #expect(leaning > 30)
        // The sizes and the children add up: about one in ten of everyone.
        var rng = SeededRNG(seed: 5), all = 0, children = 0
        for _ in 0..<4000 {
            let g = CrowdGroup(fenced: false, locals: false, &rng)
            all += g.members.count
            children += g.members.filter(\.child).count
            #expect(!g.members[0].child)
        }
        #expect(abs(Float(all) / 4000 - CrowdGroup.mean) < 0.1)
        #expect((0.08...0.12).contains(Double(children) / Double(all)))
        // In company they come in threes to sixes, mostly, and there are as many people as if they came in threes.
        var sizes = [Int](repeating: 0, count: 7)
        for _ in 0..<4000 { sizes[CrowdGroup(fenced: false, locals: true, company: true, &rng).members.count] += 1 }
        #expect(sizes[1] == 0 && Double(sizes[3...6].reduce(0, +)) > 4000 * 0.8 && sizes[6] > 200, "\(sizes)")
        let each = Float(sizes.enumerated().reduce(0) { $0 + $1.offset * $1.element }) / 4000
        #expect(abs(each / CrowdGroup.companyShare - 3.02 / CrowdGroup.mean) < 0.05)
    }

    /// Someone far off has a face, the same picture as close to, all of it on the head; and whoever's behind the front row but
    /// has nobody in front of them is no box beside you.
    @Test func nobodyIsFaceless() throws {
        for kind in RouteDressing.crowdKinds.flatMap({ $0 }) {
            let face = try #require(kind.far.parts.first { $0.name == "skin-face" }, "\(kind.ref)")
            #expect(face.mesh.indices.count == (kind.carries ? 12 : 6))
            for uv in face.mesh.uvs {
                let q = CrowdRig.unpack(uv.y)
                #expect([1, 6].contains(q & 7) && (q >> 3) & 511 > 0 && (q >> 12) & 511 > 0, "\(kind.ref)")
            }
        }
        var rng = SeededRNG(seed: 4), ch = RouteDressing.Chunk()
        for x in [Float(0), 1, 9] { _ = RouteDressing.crowdPerson(&ch, SIMD3(x, 0, 2), toRoad: SIMD3(-1, 0, 0), along: SIMD3(0, 0, 1), rng: &rng, dog: false, full: false) }
        ch.people[1].back = true
        ch.people[2].back = true
        for i in ch.people.indices { ch.people[i].action = .watch; ch.people[i].flag = nil }
        func count(_ p: CrowdRig.Person) -> Int { p.parts.reduce(0) { $0 + $1.mesh.indices.count / 3 } }
        let cell = try #require(CrowdMesh.build(ch.people).first?.cells.first)
        #expect(cell.midTriangles == count(ch.people[0].mid) + count(ch.people[1].far) + count(ch.people[2].mid))
    }

    /// A long climb's crowd gathers in places rather than trickling evenly up it (`climbCrowds`), starts low down, and the
    /// ground kept clear for it is where it stands.
    @Test(arguments: ["geant", "summits"]) func aLongClimbsCrowdGathers(_ map: String) throws {
        let w = ClashTests.world(map, race: true)
        let road = RouteDressing.roads(w)[0]
        let climb = try #require(RouteDressing.climbs(w, road).max { $0.length < $1.length })
        let crowds = RouteDressing.climbCrowds(w, road, climb)
        let camps = crowds.filter { $0.sides.count == 1 }
        print("[crowd] \(map): a climb of \(Int(climb.length)) m, \(camps.count) camps, \(camps.filter(\.car).count) with a car")
        #expect(climb.length > 2000 && Double(camps.count) > climb.length * 0.6 / 350)
        #expect(crowds.map(\.from).min().map { $0 < climb.length * 0.16 } ?? false)
        #expect(crowds.allSatisfy { $0.to > $0.from && $0.to <= climb.length })
        // Each once, whatever course comes to it; the same every time.
        #expect(RouteDressing.climbCrowds(w, road, climb).map(\.from) == crowds.map(\.from))
        // Somebody's in most of them, and the band covers them.
        var people: [Footprint] = []
        for job in RouteDressing.jobs(w) where job.road == 0 { people += RouteDressing.buildChunk(w, job, units: .metric, record: true).footprints?.filter { $0.kind == "spectator" && $0.system == .race } ?? [] }
        let peopled = camps.filter { c in
            let at = road.line.position(climb.start + (c.from + c.to) / 2)
            return people.filter { simd_distance($0.centre, at) < 26 }.count >= 5
        }
        print("[crowd] \(map): \(peopled.count) of \(camps.count) camps with five or more people")
        #expect(Double(peopled.count) > Double(camps.count) * 0.8)
        // Hardly anyone's out there by themselves.
        let alone = people.filter { p in !people.contains { $0.centre != p.centre && simd_distance($0.centre, p.centre) < 1.6 } }.count
        print("[crowd] \(map): \(alone) of \(people.count) alone")
        #expect(Double(alone) < Double(people.count) * 0.12)
        let zones = RaceZones.of(w)
        let outside = people.filter { !zones.blocks(w, $0.centre, radius: 0.3) }
        #expect(outside.isEmpty, "\(outside.count) outside the ground kept for them: \(outside.prefix(5).compactMap { p in w.index.nearest(p.centre, within: 40).map { "\(Int($0.s)) m, \($0.dist * $0.side) out, \(p.y1 - p.y0) tall" } })")
    }

    /// Every timed sprint has a crowd, barriers and boards at its line, once, but where the finish's own are.
    @Test(arguments: ["lakeside", "london", "corniche"]) func sprintsAreWatched(_ map: String) throws {
        let w = ClashTests.world(map, race: true)
        let road = RouteDressing.roads(w)[0]
        let sprints = RouteDressing.sprintStretches(w, road)
        let timed = w.course.raceSegments.filter { $0.kind == .sprint }.count
        print("[crowd] \(map): \(timed) timed sprints, \(sprints.count) with a crowd of their own: \(sprints.map { Int($0.line) })")
        for (i, a) in sprints.enumerated() { for b in sprints.dropFirst(i + 1) { #expect(abs(a.line - b.line) > 40) } }
        for sprint in sprints where sprint.line > sprint.from {
            var all: [Footprint] = []
            for job in RouteDressing.jobs(w) where job.road == 0 && job.a < sprint.line + 30 && job.b > sprint.from {
                all += RouteDressing.buildChunk(w, job, units: .metric, record: true).footprints ?? []
            }
            let line = road.line.position(sprint.line - 25)
            let near = all.filter { simd_distance($0.centre, line) < 60 }
            #expect(near.filter { $0.kind == "spectator" }.count > 25, "\(map): the sprint at \(Int(sprint.line)) m")
            #expect(near.contains { $0.kind == "board" })
        }
    }

    /// Where one chunk of a real city's street meets the next (every 400 m, so at many a kilometre's mark) there are people behind the
    /// barriers as anywhere else.
    @Test(arguments: [("richmond", 4000.0), ("clapham", 2000.0)]) func noGapWhereChunksMeet(_ map: String, _ mark: Double) throws {
        let w = ClashTests.world(map, race: false)
        let road = RouteDressing.roads(w)[0]
        var people: [Footprint] = []
        for job in RouteDressing.jobs(w) where job.road == 0 && job.a <= mark + 60 && job.b >= mark {
            people += (RouteDressing.buildChunk(w, job, units: .metric, record: true).footprints ?? []).filter { $0.kind == "spectator" && $0.y1 - $0.y0 > 1 }
        }
        let along = people.compactMap { w.index.nearest($0.centre, within: 14) }.filter { $0.line == road.id }.map { Double($0.s) - mark }
        let near = along.filter { (0...30).contains($0) }.count, all = along.filter { (0...60).contains($0) }.count
        print("[crowd] \(map): \(near) people in the 30 m after \(Int(mark)) m, \(all) in 60 m")
        #expect(near >= 4 && all >= 10, "\(map): \(near), \(all)")
    }

    /// Behind London's miles of barriers there are people, most where there's most to come out of or to see; and on a map of a
    /// real place its people are by its own houses.
    @Test func theCitysPavementsArePeopled() throws {
        let w = ClashTests.world("london", race: true)
        let road = RouteDressing.roads(w)[0]
        let jobs = RouteDressing.jobs(w).filter { $0.road == 0 }
        let box = LockedBox<(people: [Footprint], barriers: [Footprint], near: Int, all: Int)>(([], [], 0, 0))
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let ch = RouteDressing.buildChunk(w, jobs[i], units: .metric, record: true)
            let cells = ch.crowdBlocks.flatMap(\.cells).reduce(0) { $0 + $1.nearTriangles }, far = ch.crowdBlocks.reduce(0) { $0 + $1.farTriangles }
            box.withLock { $0.people += (ch.footprints ?? []).filter { $0.kind == "spectator" && $0.y1 - $0.y0 > 1 }; $0.near += cells; $0.all += far
                $0.barriers += (ch.footprints ?? []).filter { $0.kind == "barrier" && $0.y1 - $0.y0 > 0.5 } }
        }
        let people = box.withLock { $0.people }, barriers = box.withLock { $0.barriers }, len = road.line.length
        // How many of the lap's 100 m have somebody in them.
        var seen = Set<Int>()
        for p in people { if let at = w.index.nearest(p.centre, within: 14), at.line == road.id { seen.insert(Int(at.s / 100)) } }
        let share = Double(seen.count) / (len / 100)
        print("[crowd] london: \(people.count) people over \(Int(len)) m, somebody in \(Int(share * 100))% of its 100 m; \(box.withLock { $0.near }) triangles all near, \(box.withLock { $0.all }) all far")
        #expect(Double(people.count) / (len / 1000) > 90)
        // Nor are its barriers bare for long: how far each section is from the nearest person on the pavement behind it.
        let bare = barriers.map { b in people.lazy.map { simd_distance($0.centre, b.centre) }.min() ?? .infinity }.sorted()
        func part(_ d: Float) -> Double { Double(bare.filter { $0 > d }.count) / Double(max(bare.count, 1)) }
        print("[crowd] london: \(barriers.count) barrier sections, \(Int(part(15) * 100))% over 15 m from anyone, \(Int(part(30) * 100))% over 30 m, the worst \(Int(bare.last ?? 0)) m")
        #expect(part(30) < 0.1)
        #expect(share > 0.8)
    }

    /// A fence with regular gaps in it is no fence: a city lap's barriers and boards run on unbroken down each side, whoever's
    /// behind them, and open only at another road (a junction, the other way down a street) or a landmark on the road.
    @Test(arguments: ["london", "richmond", "clapham", "hydepark", "regents", "city"]) func aFenceIsUnbroken(_ map: String) throws {
        let w = ClashTests.world(map, race: true)
        let road = RouteDressing.roads(w)[0], len = road.line.length, hw = RouteMap.halfWidth
        let jobs = RouteDressing.jobs(w).filter { $0.road == 0 }
        let box = LockedBox<[Footprint]>([])
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let up = (RouteDressing.buildChunk(w, jobs[i], units: .metric, record: true).footprints ?? []).filter { ($0.kind == "barrier" || $0.kind == "board") && $0.system == .race && $0.y1 - $0.y0 > 0.5 }
            box.withLock { $0 += up }
        }
        var near: [SIMD2<Int32>: [Footprint]] = [:]
        func key(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / 8).rounded(.down)), Int32((p.y / 8).rounded(.down))) }
        for f in box.withLock({ $0 }) { near[key(f.centre), default: []].append(f) }
        /// A section's two ends.
        func ends(_ f: Footprint) -> (SIMD2<Float>, SIMD2<Float>) {
            let c = f.corners, a = (c[0] + c[1]) / 2, b = (c[2] + c[3]) / 2, a2 = (c[1] + c[2]) / 2, b2 = (c[3] + c[0]) / 2
            return simd_distance(a, b) > simd_distance(a2, b2) ? (a, b) : (a2, b2)
        }
        /// Whether a section stands within `r` of `p`: along it, `half.y` (or `half.x`) either way of its middle.
        func fenced(_ p: SIMD2<Float>, _ r: Float) -> Bool {
            let k = key(p)
            for i in -1...1 { for j in -1...1 {
                for f in near[SIMD2(k.x + Int32(i), k.y + Int32(j))] ?? [] {
                    let (u, v) = ends(f)
                    let d = v - u, t = min(max(simd_dot(p - u, d) / max(simd_length_squared(d), 0.01), 0), 1)
                    if simd_distance(p, u + d * t) < r { return true }
                }
            } }
            return false
        }
        // What of the road each section runs beside, down each side. Round the outside of a bend a long board is a straight line
        // between two places on the curve, up to 0.8 m inside it: a rider looking out there sees board, not a gap, so a place on
        // the curve is fenced where a section runs past it, however far in. (That its ends meet the next is held to below.)
        var beside: [Bool: [Int: [ClosedRange<Float>]]] = [:]
        var least: (clear: Float, s: Float) = (.infinity, 0)
        for f in box.withLock({ $0 }) {
            let (u, v) = ends(f)
            guard let a = w.index.nearest(u, within: hw + 3), let b = w.index.nearest(v, within: hw + 3), a.line == road.id, b.line == road.id else { continue }
            for t: Float in [0.25, 0.5, 0.75] {
                if let c = w.index.nearest(u + (v - u) * t, within: hw + 3), c.dist - hw < least.clear { least = (c.dist - hw, a.s) }
            }
            guard a.side * b.side > 0, abs(a.s - b.s) < 7 else { continue }
            let range = min(a.s, b.s)...max(a.s, b.s)
            for k in Int(range.lowerBound / 10)...Int(range.upperBound / 10) { beside[a.side > 0, default: [:]][k, default: []].append(range) }
        }
        print("[fence] \(map): the nearest any section comes to the tarmac, along its length, is \(least.clear) m, at \(Int(least.s))")
        #expect(least.clear > 0.1)
        var gaps: [String] = [], open: [Int] = []
        for run in RouteDressing.lapBarriers(w, road) {
            for side: Float in [-1, 1] {
                for s in stride(from: run.lowerBound + 1, to: min(run.upperBound, len) - 1, by: 0.5) {
                    let f = road.frame(s), q = RouteDressing.off(f, side, hw + 1), p = SIMD2(q.x, q.z)
                    if fenced(p, 0.55) || beside[side > 0]?[Int(s / 10)]?.contains(where: { $0.contains(Float(s)) }) == true { continue }
                    // (Inside a corner tighter than the fence is from the middle of the road, its line comes back over the road:
                    // its two sides meet before here, which the ends below are held to.)
                    if !RouteDressing.offTarmac(w, q, 0.9) { continue }
                    // (A section that would reach into the other road isn't put up, so its own length either way.)
                    if w.index.otherRoad(p, within: hw + 3.6, line: road.id, s: Float(s)) != nil {
                        if open.last.map({ abs($0 - Int(s)) > 60 }) ?? true { open.append(Int(s)) }
                        continue
                    }
                    if road.site?.onBridge(s) ?? false { continue }
                    if road.site?.placed.contains(where: { $0.rects.contains { $0.contains(p, margin: 3) } }) ?? false { continue }
                    gaps.append("\(Int(s))\(side > 0 ? "R" : "L")")
                }
            }
        }
        print("[junctions] \(map) \(open.prefix(8).map(String.init).joined(separator: " "))")
        print("[fence] \(map): \(gaps.count) places with no fence and no reason: \(gaps.prefix(12).joined(separator: ", "))")
        #expect(gaps.isEmpty)
        // And end to end: each section, board or barrier, long or cut short, meets the next, but for the last before one of those.
        let all = box.withLock { $0 }.flatMap { f in [ends(f).0, ends(f).1] }
        var byCell: [SIMD2<Int32>: [Int]] = [:]
        for (i, p) in all.enumerated() { byCell[key(p), default: []].append(i) }
        var loose: [String] = [], checked = 0
        let runs = RouteDressing.lapBarriers(w, road)
        for (i, p) in all.enumerated() {
            guard let at = w.index.nearest(p, within: hw + 3), at.line == road.id, runs.contains(where: { Double(at.s) > $0.lowerBound + 3 && Double(at.s) < min($0.upperBound, len) - 3 }) else { continue }
            checked += 1
            let k = key(p)
            // (`i ^ 1`: its own other end.)
            if (-1...1).contains(where: { x in (-1...1).contains { y in (byCell[SIMD2(k.x + Int32(x), k.y + Int32(y))] ?? []).contains { $0 != i && $0 != i ^ 1 && simd_distance(all[$0], p) < 0.5 } } }) { continue }
            if w.index.otherRoad(p, within: hw + 3.6, line: road.id, s: at.s) != nil || road.site?.onBridge(Double(at.s)) ?? false { continue }
            if road.site?.placed.contains(where: { $0.rects.contains { $0.contains(p, margin: 3) } }) ?? false { continue }
            // (Or the next whole section would stand in the road the lap crosses there, by the rules that place them: `barrier`.)
            // (Its far end: sections start every 2.5 m and are 2.4 long, so 2.6 on from one's end, 2.5 back from one's start.)
            if [-2.5, 2.6].contains(where: { d in
                let on = Double(at.s) + d
                let q = RouteDressing.off(road.frame(on), at.side > 0 ? 1 : -1, hw + 1.1)
                return !RouteDressing.clear(w, road, on, q, 0.2) || !RouteDressing.offTarmac(w, q, 0.45)
            }) { continue }
            loose.append("\(Int(at.s))\(at.side > 0 ? "R" : "L")")
        }
        print("[fence] \(map): \(loose.count) of \(checked) ends meet nothing: \(loose.prefix(12).joined(separator: ", "))")
        #expect(checked > 500 && loose.isEmpty)
    }

    /// Past a few metres a barrier's bars are thinner than a pixel, so they're a panel two triangles a section, not bars.
    @Test func barsAreAPanel() {
        let w = ClashTests.world("trefoil", race: true)
        let road = RouteDressing.roads(w)[0]
        var ch = RouteDressing.Chunk()
        RouteDressing.barriers(w, road, 100, 200, 0, 400, &ch)
        let sections = ch.rails.count, bars = ch.close.values.reduce(0) { $0 + $1.indices.count / 3 }
        #expect(sections >= 76 && sections <= 84)
        #expect(bars > sections && bars <= sections * 2)
        // End to end: from where it's asked to start to where it's asked to stop.
        #expect(ch.rails.reduce(0) { $0 + simd_distance($1.a, $1.b) } > 2 * 100 * 0.95)
    }

    /// What's behind a barrier shows between its bars, and what's behind a turning wheel through its spokes: SceneKit blends by
    /// what a shader gives only when it's told to, and draws both as solid sheets otherwise.
    @MainActor @Test func barsAndSpokesAreSeenThrough() throws {
        let mats = WorldMaterials(Atmosphere.make(.day, .clear, azimuth: 0, snowy: false), fogBase: 0, grid: false, cloudShadows: false)
        let spokes = RiderModel.bladeMaterial(RiderModel.material(for: .init(jersey: .red)))
        mats.fog(spokes)
        spokes.set("wSmear", SIMD4(0.02, 0, 0, 0))
        func across(_ material: SCNMaterial, bars: Float, over back: UIColor = .green) throws -> [SIMD3<Double>] {
            var m = MeshData()
            m.panel(SIMD3(-1, 0.4, 0), SIMD3(1, 0.4, 0), SIMD3(-1, 1.2, 0), SIMD3(1, 1.2, 0), SIMD3(repeating: 0.2), uv: (.zero, SIMD2(bars, 0), .zero, SIMD2(bars, 0)))
            let scene = SCNScene(), behind = SCNNode(geometry: SCNPlane(width: 8, height: 8)), camera = SCNNode()
            behind.geometry?.firstMaterial?.lightingModel = .constant
            behind.geometry?.firstMaterial?.diffuse.contents = back
            behind.simdPosition.z = -1
            camera.camera = SCNCamera()
            camera.camera?.zNear = 0.1
            camera.simdPosition = SIMD3(0, 0.8, 1)
            let panel = try #require(m.makeGeometry()).node(material)
            for n in [behind, camera, panel] { scene.rootNode.addChildNode(n) }
            let renderer = SCNRenderer(device: try #require(MTLCreateSystemDefaultDevice()), options: nil)
            renderer.scene = scene
            renderer.pointOfView = camera
            let image = try #require(renderer.snapshot(atTime: 0, with: CGSize(width: 64, height: 64), antialiasingMode: .none).cgImage)
            let data = try #require(image.dataProvider?.data as Data?), row = 32 * image.bytesPerRow
            // (In linear light, as it's blended.)
            func light(_ v: UInt8) -> Double { let c = Double(v) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return (0..<64).map { x in let i = row + x * image.bitsPerPixel / 8; return SIMD3(light(data[i]), light(data[i + 1]), light(data[i + 2])) }
        }
        func through(_ material: SCNMaterial, bars: Float) throws -> Double {
            Double(try across(material, bars: bars).filter { $0.y > 0.3 }.count) / 64
        }
        let bars = try through(CrowdLevels.barMaterial(mats), bars: 6), wheel = try through(spokes, bars: 0)
        print("[crowd] behind the bars \(Int(bars * 100))% shows, behind the spokes \(Int(wheel * 100))%")
        #expect(bars > 0.6 && bars < 0.97)
        #expect(wheel > 0.9)
        // Far off they're no more of the picture than close to, and no brighter: the same light from them on the whole, and as much
        // hidden behind them, whether each is several pixels wide or there are several to a pixel.
        let panel = CrowdLevels.barMaterial(mats)
        func mean(_ n: Float, _ back: UIColor) throws -> Double { try across(panel, bars: n, over: back).reduce(0) { $0 + $1.y } / 64 }
        let own = (near: try mean(5, .black), far: try mean(200, .black)), hidden = (near: 1 - (try mean(5, .green)) + own.near, far: 1 - (try mean(200, .green)) + own.far)
        print("[crowd] the bars' own light \(own.near) near, \(own.far) far; hiding \(hidden.near) near, \(hidden.far) far, of \(2 * CrowdLevels.barHalf)")
        #expect(abs(hidden.far - Double(2 * CrowdLevels.barHalf)) < 0.03 && abs(hidden.near - hidden.far) < 0.05)
        #expect(own.far < own.near * 1.3 + 0.005)
    }

    /// From the road the bars are drawn before the riders' spokes; from the crowd's side, after them.
    @MainActor @Test func barsAreDrawnByTheSideYoureOn() throws {
        let w = ClashTests.world("trefoil", race: true)
        let road = RouteDressing.roads(w)[0], hw = RouteMap.halfWidth
        let s = road.line.length - 60, f = road.frame(s)
        func at(_ out: Float) -> SIMD3<Float> { RouteDressing.off(f, 1, out) + SIMD3(0, 1.5, 0) }
        #expect(!CrowdLevels.behindRail(w, at(0)) && !CrowdLevels.behindRail(w, at(hw - 0.35)) && CrowdLevels.behindRail(w, at(hw + 2)) && CrowdLevels.behindRail(w, at(-hw - 2)))
        let job = try #require(RouteDressing.jobs(w).first { $0.road == 0 && $0.a <= s && $0.b > s })
        let mats = WorldMaterials(w.atmosphere, fogBase: 0, grid: false)
        let crowd = CrowdLevels(GraphicsProfile(.balanced).crowdReach, mats)
        let root = try #require(crowd.node(RouteDressing.buildChunk(w, job, units: .metric)))
        func orders() -> Set<Int> { Set(root.childNodes.filter { $0.geometry?.firstMaterial?.name == "bars" }.map(\.renderingOrder)) }
        for (out, order) in [(Float(0), 1), (hw + 2, 3), (0, 1)] {
            crowd.update(camera: at(out), forward: SIMD3(1, 0, 0), now: 0, behindRail: CrowdLevels.behindRail(w, at(out)))
            #expect(orders() == [order])
        }
    }

    @Test func aRealPlacesPeopleAreByItsHouses() throws {
        try CrowdKeepOutTests.withMap("box-hill") { design in
            let w = ClashTests.world(design.id, race: true)
            let road = RouteDressing.roads(w)[0], homes = Homes.of(w)
            #expect(!homes.isEmpty)
            var by = 0
            for d in stride(from: 0.0, to: road.line.length - 50, by: 50) where RouteDressing.localCrowd(w, road, d) != nil {
                by += 1
                #expect(homes.near(road.line.position(d + 25)))
            }
            print("[crowd] box-hill: its people out along \(by * 50) of \(Int(road.line.length)) m")
            #expect(by > 3)
        }
        #expect(Homes.of(ClashTests.world("lakeside", race: true)).isEmpty)
    }

    /// The same person the other way round (`CrowdRig.mirrored`): their left arm where their right was, still facing out.
    @Test func halfTheCrowdStandTheOtherWay() throws {
        let person = RouteDressing.crowdPeople[0]
        for (a, b) in zip(person.parts, person.mirrored) {
            for k in a.mesh.positions.indices {
                let p = Self.decode(a.mesh.uvs[k], a.mesh.normals[k]), q = Self.decode(b.mesh.uvs[k], b.mesh.normals[k])
                #expect(simd_distance(q.p, SIMD3(-p.p.x, p.p.y, p.p.z)) < 0.0011)
                #expect(q.part == [0, 1, 4, 5, 2, 3][Int(p.part)] && q.a == p.a && q.b == p.b && q.w == p.w)
            }
        }
    }

    /// Who's in the crowd: about nine men and nine women in every twenty, and one in ten a child; in many outfits and
    /// looks; and the same people, dressed the same, for the same draws.
    @Test func crowdMixAndVariety() throws {
        func crowd(_ seed: UInt64, _ n: Int) throws -> (kinds: [Int], colours: [SIMD4<Float>]) {
            var rng = SeededRNG(seed: seed)
            var kinds: [Int] = [], colours: [SIMD4<Float>] = []
            for i in 0..<n {
                var ch = RouteDressing.Chunk()
                let kind = try #require(RouteDressing.crowdPerson(&ch, SIMD3(Float(i), 0, 0), toRoad: SIMD3(1, 0, 0), along: SIMD3(0, 0, 1),
                                                                    rng: &rng, dog: false, full: i % 3 == 0))
                kinds.append(kind)
                colours += Self.mesh(ch).colors
            }
            return (kinds, colours)
        }
        let a = try crowd(7, 4000)
        var counts = [0, 0, 0]
        for k in a.kinds { counts[k] += 1 }
        let share = counts.map { Double($0) / Double(a.kinds.count) }
        print("[crowd] men \(counts[0]), women \(counts[1]), children \(counts[2]) of \(a.kinds.count)")
        #expect((0.40...0.50).contains(share[0]), "men: \(share[0])")
        #expect((0.40...0.50).contains(share[1]), "women: \(share[1])")
        #expect((0.075...0.125).contains(share[2]), "children: \(share[2])")
        // The same draws give the same people in the same colours.
        let b = try crowd(7, 300)
        #expect(Array(a.kinds.prefix(300)) == b.kinds)
        #expect(Array(a.colours.prefix(b.colours.count)) == b.colours)

        // Dressed many ways: tops, trousers and hair drawn apart, each a shade of its own.
        var rng = SeededRNG(seed: 3), own = SeededRNG(seed: 4)
        var looks = Set<[Int]>(), hair = Set<[Int]>()
        for _ in 0..<500 {
            let c = try #require(RouteDressing.dress(child: false, top: Int.random(in: 0..<100, using: &rng), look: Int.random(in: 0..<100, using: &rng),
                                                     rng: &rng, own: &own))
            func q(_ v: SIMD3<Float>?) -> [Int] { let v = v ?? .zero; return [Int(v.x * 50), Int(v.y * 50), Int(v.z * 50)] }
            looks.insert(q(c["clothes"]) + q(c["clothes-legs"]))
            hair.insert(q(c["hair"]))
            #expect(c["skin"] != nil && c["clothes-sleeve"] != nil && c["clothes-shoes"] != nil)
        }
        print("[crowd] 500 grown-ups: \(looks.count) tops and trousers, \(hair.count) hair colours")
        #expect(looks.count > 300)
        #expect(hair.count > 12)
    }

    /// Up in the snow nobody has bare arms or legs, and dressing for it takes as many draws as ever, so nobody else changes.
    @Test func theyDressWarmlyInTheSnow() throws {
        var bare = 0, tops = Set<Int>()
        for i in 0..<400 {
            func dressed(cold: Bool) throws -> (colours: [String: SIMD3<Float>], next: [UInt64]) {
                var rng = SeededRNG(seed: UInt64(i)), own = SeededRNG(seed: UInt64(i) &+ 9000)
                let c = try #require(RouteDressing.dress(child: i % 10 == 0, top: i, look: i / 3, cold: cold, rng: &rng, own: &own))
                return (c, [rng.next(), own.next()])
            }
            let warm = try dressed(cold: true), usual = try dressed(cold: false)
            #expect(warm.next == usual.next)
            #expect(warm.colours["hair"] == usual.colours["hair"] && warm.colours["skin"] == usual.colours["skin"])
            #expect(warm.colours["skin-forearm"] != warm.colours["skin"] && warm.colours["clothes-shins"] != warm.colours["skin"], "\(i)")
            if usual.colours["skin-forearm"] == usual.colours["skin"] || usual.colours["clothes-shins"] == usual.colours["skin"] { bare += 1 }
            let c = warm.colours["clothes"] ?? .zero
            tops.insert(Int(c.x * 20) * 10_000 + Int(c.y * 20) * 100 + Int(c.z * 20))
        }
        print("[crowd] in the snow: \(tops.count) shades of top; \(bare) of 400 have bare arms or legs elsewhere")
        #expect(bare > 100)
        #expect(tops.count > 20)
    }

    /// The builds, coats and hats people come out in (outfits.json's `crowd`): every one of them has its three versions, light
    /// enough for a crowd, with elbows, and can hold a phone and an umbrella; coats alone in the snow, and no sun hats or
    /// summer dresses in the rain.
    @Test func theyComeOutInWhatTheWeatherCallsFor() throws {
        #expect(RouteDressing.crowdKinds.map(\.count) == [13, 13, 3])
        for kind in RouteDressing.crowdKinds.flatMap({ $0 }) {
            func triangles(_ p: CrowdRig.Person) -> Int { p.parts.reduce(0) { $0 + $1.mesh.indices.count / 3 } }
            let t = [kind.full, kind.mid, kind.far].map(triangles)
            // (Someone with a child on their shoulders is two people; a chair and a cooler come with whoever's sitting.)
            let most = kind.carries ? [1400, 520, 120] : kind.seated ? [860, 320, 100] : [800, 280, 64]
            #expect(zip(t, most).allSatisfy { $0 <= $1 }, "\(kind.ref): \(t)")
            #expect(kind.full.forearms && kind.mid.forearms && !kind.far.forearms, "\(kind.ref)")
            guard !kind.carries, !kind.seated else { continue }
            #expect(kind.full.held[.film] != nil && kind.mid.held[.film] != nil && kind.far.held[.umbrella] != nil, "\(kind.ref)")
        }
        for weather in RouteDressing.CrowdWeather.allCases {
            var rng = SeededRNG(seed: 21), who = [String: Int](), under = 0, filming = 0, ch = RouteDressing.Chunk()
            for i in 0..<2000 {
                _ = RouteDressing.crowdPerson(&ch, SIMD3(Float(i) * 0.6, 0, 0), toRoad: SIMD3(1, 0, 0), along: SIMD3(0, 0, 1), rng: &rng, dog: false, weather: weather)
            }
            for c in ch.people {
                who[c.ref ?? "", default: 0] += 1
                if c.action == .umbrella { under += 1 }
                if c.action == .film { filming += 1 }
            }
            print("[crowd] \(weather): \(who.sorted { $0.value > $1.value }.map { "\($0.key.dropFirst(5)) \($0.value)" }), \(under) umbrellas, \(filming) filming")
            #expect(who.count >= (weather == .cold ? 6 : 8))
            switch weather {
            case .cold: #expect(who["base:man"] == nil && who["base:woman"] == nil && who["base:child"] == nil && under == 0)
            case .wet:
                #expect(who["base:woman-sunhat"] == nil && who["base:woman-dress"] == nil && (300...700).contains(under))
                // Nobody's umbrella is in anybody else's.
                let up = ch.people.filter { $0.action == .umbrella }.map(\.p.x).sorted()
                #expect(zip(up, up.dropFirst()).allSatisfy { $1 - $0 > 1 })
            case .fair, .cool: #expect(under == 0 && filming > 40)
            }
        }
    }

    /// The eighties' clothes are for Bikar's own island in fair weather, on a good part of the crowd but not most of it; anywhere else
    /// a few still wear them, but nobody in a map's own kit, nor over anybody's winter coat.
    @Test func theEightiesAreMostlyTheIslands() throws {
        let retro = Set(RouteDressing.crowdKinds.flatMap { $0 }.filter(\.retro).map(\.ref))
        #expect(retro.count == 9)
        for weather in RouteDressing.CrowdWeather.allCases {
            for holiday in [false, true] {
                var rng = SeededRNG(seed: 8), ch = RouteDressing.Chunk()
                for i in 0..<2000 {
                    _ = RouteDressing.crowdPerson(&ch, SIMD3(Float(i) * 0.6, 0, 0), toRoad: SIMD3(1, 0, 0), along: SIMD3(0, 0, 1), rng: &rng, dog: false,
                                                  weather: weather, holiday: holiday)
                }
                let share = Double(ch.people.filter { retro.contains($0.ref ?? "") }.count) / Double(ch.people.count)
                print("[crowd] \(weather), \(holiday ? "on the island" : "elsewhere"): \(share) in the eighties' clothes")
                let mild = weather == .fair || weather == .cool
                #expect(mild ? (holiday ? 0.25...0.5 : 0.05...0.2).contains(share) : share == 0, "\(weather) \(holiday): \(share)")
            }
            var rng = SeededRNG(seed: 9), ch = RouteDressing.Chunk()
            for i in 0..<500 {
                _ = RouteDressing.crowdPerson(&ch, SIMD3(Float(i) * 0.6, 0, 0), toRoad: SIMD3(1, 0, 0), along: SIMD3(0, 0, 1), rng: &rng, dog: false,
                                              colours: [SIMD3(0.5, 0.1, 0.1)], weather: weather)
            }
            #expect(ch.people.count == 500 && !ch.people.contains { retro.contains($0.ref ?? "") })
        }
        // A T-shirt of theirs has bare forearms, not a windbreaker's.
        for i in 0..<100 {
            var rng = SeededRNG(seed: UInt64(i)), own = SeededRNG(seed: UInt64(i) &+ 9000)
            let c = try #require(RouteDressing.dress(child: false, top: i, look: i, retro: true, rng: &rng, own: &own))
            #expect(c["skin-forearm"] == c["skin"], "\(i)")
        }
        #expect(RouteDressing.isHoliday(ClashTests.world("geant", race: true)) && !RouteDressing.isHoliday(ClashTests.world("london", race: true)))
    }

    /// Someone with a child on their shoulders: the child's head and arms are what the shader moves, the grown-up's head goes with their
    /// body and wears a face too, and they only watch, wave and cheer.
    @Test func aChildOnTheirShoulders() throws {
        let carrying = RouteDressing.crowdKinds[0].first { $0.carries }
        let kind = try #require(carrying)
        for person in [kind.full, kind.mid] {
            var parts = Set<UInt32>(), heads = [UInt32: Float](), faces = Set<UInt32>()
            for part in person.parts {
                for k in part.mesh.uvs.indices {
                    let d = Self.decode(part.mesh.uvs[k], part.mesh.normals[k])
                    parts.insert(UInt32(d.part))
                    if part.name == "skin-face" { heads[UInt32(d.part)] = max(heads[UInt32(d.part)] ?? 0, d.p.y); if d.a > 0 { faces.insert(UInt32(d.part)) } }
                }
            }
            #expect(parts == [0, 1, 2, 3, 4, 5, 6] && faces == [1, 6], "\(parts.sorted()) \(faces.sorted())")
            #expect((heads[1] ?? 0) > (heads[6] ?? 9) + 0.2 && person.height < 2.07, "the child's over them: \(heads), \(person.height) m")
        }
        for action in CrowdRig.Action.allCases {
            #expect([.watch, .waveRight, .waveLeft, .cheer, .flag].contains(action.carrying) && [.clap, .folded, .waveRight, .waveLeft, .cheer, .flag].contains(action.sitting))
        }
    }

    /// Folding chairs only where there's room for one; painted signs here and there; cassette players on the island alone; and people
    /// standing together aren't in the same colour.
    @Test func whatTheyBring() throws {
        for (holiday, seat) in [(false, false), (true, true)] {
            var rng = SeededRNG(seed: 31), ch = RouteDressing.Chunk()
            for i in 0..<3000 {
                _ = RouteDressing.crowdPerson(&ch, SIMD3(Float(i) * 0.6, 0, 0), toRoad: SIMD3(1, 0, 0), along: SIMD3(0, 0, 1), rng: &rng, dog: false, seat: seat, holiday: holiday)
            }
            let sitting = ch.people.filter(\.seated).count
            let things = ch.people.filter { $0.action == .sign || $0.action == .stereo }, stereos = things.filter { $0.action == .stereo }.count
            let alike = zip(ch.people, ch.people.dropFirst()).filter { a, b in simd_distance(a.tints["clothes"] ?? .zero, b.tints["clothes"] ?? .one) < 0.1 }.count
            print("[crowd] \(holiday ? "island" : "elsewhere"): \(sitting) sitting, \(things.count) signs and cassette players, \(stereos) of them cassette players, \(alike) of 3000 beside someone in their colour")
            #expect(seat ? sitting > 40 : sitting == 0)
            #expect(things.count > 20 && holiday == (stereos > 0) && alike < 150)
            #expect(zip(things, things.dropFirst()).allSatisfy { $1.p.x - $0.p.x >= 5.9 })
        }
    }

    /// What's in a hand hangs from the arm at rest, and the pose the shader puts that arm in brings it upright into the hand: an
    /// umbrella over its holder's head and clear of it, a phone in front of their face.
    @Test func whatTheyHoldIsInTheirHand() throws {
        // (Children hold neither, nor anyone carrying one or sitting down.)
        for kind in RouteDressing.crowdKinds.dropLast().flatMap({ $0 }) where !kind.carries && !kind.seated {
            for (level, person) in [kind.full, kind.mid, kind.far].enumerated() {
                for action in [CrowdRig.Action.umbrella, .film] {
                    guard let held = person.held[action] else { #expect(level == 2 && action == .film, "\(kind.ref) \(level)"); continue }
                    var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
                    for part in held {
                        for k in part.mesh.positions.indices {
                            let d = Self.decode(part.mesh.uvs[k], part.mesh.normals[k])
                            // As `CrowdRig.shaderBody` poses a right arm.
                            let sh = SIMD3(Float(d.a) * 0.001, d.w, 0), el = SIMD3(0, -Float(d.b) * 0.001, 0)
                            var v = d.p - sh
                            if d.part == 5 { v = el + CrowdRig.rotX(v - el, action.holding.w) }
                            let at = sh + CrowdRig.shoulder(v, action.holding, side: 1)
                            lo = simd_min(lo, at); hi = simd_max(hi, at)
                        }
                    }
                    if action == .umbrella {
                        #expect(hi.y > person.height + 0.1 && hi.y < person.height + 0.75 && hi.x - lo.x > 0.8 && hi.x - lo.x < 1.05, "\(kind.ref) \(level): \(lo) \(hi)")
                        #expect(lo.x < 0 && hi.x > 0 && hi.z > -0.1, "\(kind.ref) \(level): over them, \(lo) \(hi)")
                    } else {
                        #expect(hi.y - lo.y > 0.14 && hi.y - lo.y < 0.17 && lo.y > person.height * 0.7 && hi.y < person.height * 1.02 && hi.z < -0.25, "\(kind.ref) \(level): \(lo) \(hi)")
                    }
                }
            }
        }
    }

    /// `base:spectator` (the plain figure) where a map places it: one of the crowd's people, the same at
    /// the same spot, in the placement's colours.
    @Test func codedSpectatorStandsIn() throws {
        #expect(RouteDressing.standIn(for: "base:man", at: .zero, tints: [:]) == nil)
        let red = SIMD3<Float>(0.8, 0.05, 0.05), navy = SIMD3<Float>(0.02, 0.03, 0.1)
        var counts = [String: Int]()
        for i in 0..<2000 {
            let at = SIMD2<Float>(Float(i % 50) * 22.3, Float(i / 50) * 7.1)
            let person = try #require(RouteDressing.standIn(for: "base:spectator", at: at, tints: ["clothes": red, "clothes-legs": navy]))
            counts[person.ref, default: 0] += 1
            #expect(person.tints["clothes"] == red && person.tints["clothes-sleeve"] == red && person.tints["clothes-legs"] == navy)
            let again = try #require(RouteDressing.standIn(for: "base:spectator", at: at, tints: ["clothes": red, "clothes-legs": navy]))
            #expect(again.ref == person.ref && again.tints == person.tints)
        }
        print("[crowd] base:spectator stands in as \(counts)")
        #expect(Set(counts.keys) == Set(RouteDressing.peopleModels))
        #expect((150...260).contains(counts["base:child"] ?? 0))
    }

    /// In a race (its finish is at the end of a lap, where the course wraps round: a crowd drawn as one stretch there
    /// would end before it starts, and not be drawn).
    @Test func spectatorsKeepTheirRiderThroughAnOvertake() {
        var focus = CrowdFocus()
        let me = SIMD3<Float>(0, 0, 0)
        focus.begin()
        #expect(focus.targets(player: me, dt: 1) == .zero)
        for x: Float in [1, 3] {
            focus.begin()
            focus.consider(slot: 0, at: SIMD3(x, 0, 2), player: me)
            focus.consider(slot: 1, at: SIMD3(-2, 0, -2), player: me)
            focus.consider(slot: 2, at: SIMD3(0, 8, 0), player: me)
            let points = focus.targets(player: me, dt: 1)
            #expect(points.x > 0 && points.y > 0 && points.z < 0 && points.w < 0)
        }
        focus.begin()
        #expect(simd_length(focus.targets(player: me, dt: 1)) < 0.001)
    }

    @Test func finishCrowdHasBoth() throws {
        // (Where the finish is on the road: ridden as laps, the course distance comes round to the one road.)
        let (w, finish) = try Self.trefoil()
        let c = w.course, length = w.route.main.length
        let jobs = RouteDressing.jobs(w).filter { $0.road == 0 && (($0.a <= finish + 60 && $0.b > finish - 330) || (w.route.wraps && $0.a < 150)) }
        print("[crowd] trefoil: finish at \(Int(c.raceFinish)) m of the course, \(Int(finish)) m of a \(Int(length)) m road (wraps: \(w.route.wraps)), \(jobs.count) chunks")
        #expect(!jobs.isEmpty)
        var footprints: [Footprint] = []
        var crowd = 0, tris = 0
        for job in jobs {
            let ch = RouteDressing.buildChunk(w, job, units: .metric, race: RouteDressing.Race.solo(c), record: true)
            footprints += ch.footprints ?? []
            crowd += ch.footprints?.filter { $0.kind == "spectator" }.count ?? 0
            tris += ch.crowdBlocks.flatMap(\.cells).reduce(0) { $0 + $1.nearTriangles }
        }
        print("[crowd] trefoil finish: \(crowd) spectators, \(tris) triangles if all were drawn as beside you")
        // (A barrier's feet, a few centimetres high, reach under the front row's toes.)
        let rails = footprints.filter { ($0.kind == "board" || $0.kind == "barrier") && $0.y1 - $0.y0 > 0.5 }
        #expect(!rails.isEmpty)
        let clips = footprints.filter { person in
            guard person.kind == "spectator" else { return false }
            // (Nobody stands in a barrier or a board: the front row is right at them, to lean on.)
            var body = person
            body.half = SIMD2(repeating: 0.24)
            return rails.contains { $0.overlaps(body) }
        }
        #expect(clips.isEmpty)
        #expect(crowd > 100)
    }

    /// A finish's crowd is drawn by how near it is (`CrowdMesh`, `CrowdLevels`): beside you the front row in full, then
    /// everyone in their middle version, then their far one; nobody missing at any of them, and far fewer triangles.
    @MainActor @Test func aFinishCrowdIsDrawnByDistance() throws {
        let (w, finish) = try Self.trefoil()
        let line = w.route.main
        let jobs = RouteDressing.jobs(w).filter { $0.road == 0 }
        var blocks: [CrowdMesh.Block] = [], finishing: [CrowdMesh.Block] = [], stands: [SIMD2<Float>] = []
        for job in jobs {
            let ch = RouteDressing.buildChunk(w, job, units: .metric, race: RouteDressing.Race.solo(w.course), record: true)
            blocks += ch.crowdBlocks
            // (The chunks `finishCrowdHasBoth` measures.)
            if (job.a <= finish + 60 && job.b > finish - 330) || job.a < 150 { finishing += ch.crowdBlocks }
            stands += (ch.footprints ?? []).filter { $0.kind == "spectator" && $0.y1 - $0.y0 > 1 }.map(\.centre)
        }
        let cells = blocks.flatMap(\.cells)
        // Everyone's there at every level: about 60 triangles a person in the far one, and fewer than the middle's.
        let far = blocks.reduce(0) { $0 + $1.farTriangles }, mid = cells.reduce(0) { $0 + $1.midTriangles }, near = cells.reduce(0) { $0 + $1.nearTriangles }
        print("[crowd] trefoil: \(stands.count) people, \(cells.count) cells in \(blocks.count) blocks; all near \(near), all mid \(mid), all far \(far) triangles")
        #expect(far >= stands.count * 55 && far <= stands.count * 85)
        // (Twice: a middle model is about four times a far one, but the rows behind the front two are in their far
        // versions in it.)
        #expect(mid > far * 2 && near > mid)
        func at(_ d: Double) -> SIMD3<Float> { line.point((finish + d + line.length).truncatingRemainder(dividingBy: line.length)) + SIMD3(0, 2, 0) }
        for quality in GraphicsQuality.allCases {
            let reach = GraphicsProfile(quality).crowdReach
            let whole = [-800.0, -400, -150, -40].map { d in (d, Self.drawn(blocks, at(d), reach)) }
            print("[crowd] \(quality): \(whole.map { "\(Int(-$0)) m out: \($1.tris) in \($1.draws)" }.joined(separator: "; "))")
            for (d, cost) in whole { #expect(cost.tris < near * 6 / 10, "\(quality), \(d) m") }
            // The finish itself, from the worst place on the way to it. At most 146,116 triangles on the lightest
            // level, and up to about twice that on the best.
            let most = switch quality { case .smooth: 146_116; case .balanced: 240_000; case .spectacular: 295_000; case .ultra: 305_000 }
            let own = stride(from: -300.0, through: 0, by: 10).map { d in (d, Self.drawn(finishing, at(d), reach)) }
            let worst = try #require(own.max { $0.1.tris < $1.1.tris })
            print("[crowd] \(quality), the finish alone: \(worst.1.tris) in \(worst.1.draws) at worst, \(Int(-worst.0)) m out (at most \(most))")
            #expect(worst.1.tris <= most, "\(quality): the finish from \(worst.0) m")
        }
        // Right beside you nobody's in their far version, on any level: it's a box for a body and a box for a head.
        #expect(GraphicsQuality.allCases.allSatisfy { GraphicsProfile($0).crowdReach.near >= 6 })
        #expect(cells.allSatisfy { $0.wholeTriangles >= $0.midTriangles && $0.nearTriangles >= $0.wholeTriangles } && cells.contains { $0.whole != nil })
        // Stepping down happens further out than stepping up.
        let reach = GraphicsProfile(.spectacular).crowdReach
        #expect(CrowdLevels.level(reach.near + 1, reach, now: .near) == .near && CrowdLevels.level(reach.near + 1, reach, now: .mid) == .mid)
        #expect(CrowdLevels.level(reach.end + 1, reach, now: .none) == .none)
    }

    /// What's drawn of a crowd from `eye`.
    @MainActor static func drawn(_ blocks: [CrowdMesh.Block], _ eye: SIMD3<Float>, _ reach: GraphicsProfile.CrowdReach) -> (tris: Int, draws: Int) {
        var tris = 0, draws = 0
        for b in blocks {
            switch CrowdLevels.level(b.bounds.distance(to: eye), reach, now: .none) {
            case .none: break
            case .far: tris += b.farTriangles; draws += 1
            default:
                for c in b.cells {
                    switch CrowdLevels.level(c.bounds.distance(to: eye), reach, now: .none) {
                    case .near: tris += reach.full ? c.nearTriangles : c.wholeTriangles
                    case .mid: tris += c.midTriangles
                    default: tris += c.far == nil ? c.midTriangles : c.farTriangles
                    }
                    draws += 1
                }
            }
        }
        return (tris, draws)
    }

    /// A race on Trefoil, and where its finish is on the road.
    static func trefoil() throws -> (WorldModel, Double) {
        var req = CourseRequest(type: .hilly, durationMin: 45, seed: 7, mapID: "trefoil")
        var plan = SoloPlan()
        plan.mode = .race
        req.solo = plan
        let c = CourseGenerator.make(req, ftp: 250, mass: 80)
        let w = WorldModel(course: c, choice: SceneryChoice())
        let length = w.route.main.length
        var finish = c.raceFinish
        if w.route.wraps { finish = finish.truncatingRemainder(dividingBy: length); if finish < 1 { finish = length } }
        return (w, finish)
    }
}
