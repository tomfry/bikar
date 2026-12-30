import Foundation
import Testing
import simd
import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The street by night: the lights that streak the road (`NightSmear`), the edge lines that stand back, and rain that keeps
/// off the camera.
@MainActor @Suite struct NightStreetTests {
    private let forward = SIMD3<Float>(0, 0, -1)
    private func lamp(_ z: Float, _ colour: SIMD3<Float> = .one) -> NightSmear { NightSmear(at: SIMD3(4, 5, z), colour: colour, half: 0.3) }

    /// Each streak keeps its light's own colour; one behind you is off, and the spare texels are dark.
    @Test func streaksKeepTheirColours() {
        let pink = SIMD3<Float>(1, 0.1, 0.4)
        let t = NightSmear.texels([lamp(-20, pink), lamp(10)], eye: .zero, forward: forward, level: 1)
        #expect(t.count == NightSmear.count * 2)
        #expect(t[0].w == 1 && t[1] == SIMD4(pink, 0.3))
        #expect(t[2].w == 0)
        #expect(t.dropFirst(4).enumerated().allSatisfy { $0.element.w == 0 })
    }

    /// Riding down a street with more lights than the road draws, none comes or goes in a jump.
    @Test func noStreakPops() {
        let street = (0..<60).map { lamp(-Float($0) * 6 - 5, SIMD3(Float($0), 0, 0)) }
        var last: [Float: Float] = [:]
        for step in 0..<600 {
            let eye = SIMD3<Float>(0, 1, -Float(step) * 0.2)
            let t = NightSmear.texels(NightSmear.pick(street, eye: eye, forward: forward), eye: eye, forward: forward, level: 1)
            var now: [Float: Float] = [:]
            for i in 0..<NightSmear.count where t[i * 2].w > 0 { now[t[i * 2 + 1].x] = t[i * 2].w }
            if step > 0 { for k in Set(now.keys).union(last.keys) { #expect(abs((now[k] ?? 0) - (last[k] ?? 0)) < 0.1, "light \(k) at step \(step)") } }
            last = now
        }
    }

    /// Nor on Smooth, which has room for fewer; nor does a bike's tail as riders pass one another ahead of you.
    @Test func noneChangesHandsLit() {
        for room in [NightSmear.count - 2, NightSmear.count] {
            for k in 0...40 {
                let s = NightSmear.share(of: room, neon: Float(k) / 40)
                #expect(Int(s.ahead.rounded(.up)) + Int(s.tails.rounded(.up)) <= room && s.tails >= 1)
            }
        }
        let street = (0..<60).map { lamp(-Float($0) * 6 - 5, SIMD3(Float($0), 0, 0)) }
        var last: [[Float: Float]] = [[:], [:]]
        for step in 0..<900 {
            let t = Float(step) / 60, eye = SIMD3<Float>(0, 1, -t * 10)
            // Nine riders, each drifting up and down the bunch at a pace of its own.
            let riders = (0..<9).map { i in
                NightSmear(at: eye + SIMD3(Float(i % 3) - 1, -0.2, -7 - Float(i) * 2 - 5 * sin(t * 0.3 + Float(i) * 1.7)), colour: SIMD3(Float(i) + 1, 0, 0), half: 0.07)
            }
            // Into a neon country and out again, a border every five seconds.
            let share = NightSmear.share(of: NightSmear.count - 2, neon: 0.5 - 0.5 * cos(t * 0.63))
            let shown = [NightSmear.texels(street, eye: eye, forward: forward, level: 1, count: share.ahead),
                         NightSmear.tails(riders, eye: eye, forward: forward, level: 1, count: share.tails)]
            // Yours is always there.
            #expect(shown[1][1].x == 1 && shown[1][0].w > 0)
            for (n, t) in shown.enumerated() {
                var now: [Float: Float] = [:]
                for i in 0..<(t.count / 2) where t[i * 2].w > 0 { now[t[i * 2 + 1].x] = t[i * 2].w }
                if step > 0 { for k in Set(now.keys).union(last[n].keys) { #expect(abs((now[k] ?? 0) - (last[n][k] ?? 0)) < 0.12, "light \(k) of \(n) at step \(step)") } }
                last[n] = now
            }
        }
    }

    /// The lines are well under full brightness, and still there to read.
    @Test func edgeLinesStandBackAtNight() {
        #expect((0.1...0.5).contains(WorldShaders.night.line))
        #expect(WorldShaders.night.wet > 0)
    }

    /// The glows inside a hall are dimmed and drawn smaller; one over its roof, one beyond its wall and one out on the road aren't.
    @Test func glowsAreHushedIndoorsOnly() throws {
        try CrowdKeepOutTests.withMap("inferno-run") { design in
            let w = ClashTests.world(design.id, race: false), lap = w.route.main.length
            func glow(_ at: Double, right: Float, up: Float) -> SIMD4<Float> {
                let line = w.route.main, p = line.position(at * lap), d = line.direction(at * lap)
                var m = MeshData()
                _ = m.vertex(SIMD3(p.x - d.y * right, line.height(at * lap) + up, p.y + d.x * right), SIMD3(0.5, 0.5, 0.5), uv: .zero, alpha: 0.9)
                MapPlacements.hushIndoors(&m, from: 0, w)
                return m.colors[0]
            }
            let night = WorldShaders.night, asDrawn = SIMD4<Float>(0.5, 0.5, 0.5, 0.9)
            #expect(night.indoors < 1 && night.indoorsSize < 1)
            let hall = glow(0.24, right: 10.5, up: 4)
            #expect(abs(hall.x - 0.5 * Float(night.indoors)) < 1e-3 && abs(hall.w - 0.9 * Float(night.indoorsSize)) < 1e-3)
            #expect(glow(0.24, right: 10.5, up: 20) == asDrawn)
            #expect(glow(0.24, right: 25, up: 4) == asDrawn)
            #expect(glow(0.5, right: 10.5, up: 4) == asDrawn)
        }
    }

    /// Whichever way it looks and however fast it goes, every drop is past the camera's clear space when it's fallen that far.
    @Test func rainKeepsOffTheCamera() {
        for angle in stride(from: Float(0), to: 6.2, by: 0.7) {
            let f = SIMD3(sin(angle), -0.2, -cos(angle)), level = simd_normalize(SIMD3(f.x, 0, f.z))
            for speed: Float in [0, 8, 20] {
                let at = SkyRig.rainAt(camera: SIMD3(3, 2, 1), forward: f, speed: speed)
                let ahead = simd_quatf(angle: at.yaw, axis: SIMD3(0, 1, 0)).act(SIMD3(0, 0, -1))
                #expect(simd_distance(ahead, level) < 1e-3)
                let camera = SIMD3<Float>(3, 2, 1) + level * speed * 16 / 24
                #expect(simd_dot(at.position - ahead * SkyRig.rainDeep / 2 - camera, level) >= SkyRig.rainClear - 0.01)
            }
        }
    }
}
