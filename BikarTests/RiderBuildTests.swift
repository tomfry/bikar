import SceneKit
import simd
import Testing
import BikarCore
@testable import BikarEngine
@testable import BikarWorld

/// Riders of different builds (`RiderBuild`, `RiderShape`): the same on every phone, and looks alone.
@MainActor @Suite struct RiderBuildTests {
    @Test func goesWithTheHelmetEveryPhoneWorksOut() {
        #expect(RiderBuild.of(.climb) == .lean && RiderBuild.of(.aero) == .sprinter)
        #expect(RiderBuild.of(.road) == .average && RiderBuild.of(.round) == .average)
        #expect(HelmetShape.allCases.allSatisfy { RiderBuild.of($0, .woman) == .lean && RiderBuild.of($0, .man) == .of($0) })
    }

    /// A build moves the body's corners and nothing else: the bike, the hands, the head, the seat and the ankles stay, no corner goes far,
    /// and the rest of the mesh is the average rider's own.
    @Test func onlyTheBodyChanges() throws {
        guard let average = RiderModel.levels else { return }
        for b in [RiderBuild.lean, .sprinter] {
            let g = try #require(RiderShape.girth(b)), built = try #require(RiderModel.levels(b))
            #expect(built.map(\.triangles) == average.map(\.triangles))
            for (a, c) in zip(average, built) {
                let was = try #require(a.statics), now = try #require(c.statics)
                #expect(was.sources(for: .vertex)[0].vectorCount == now.sources(for: .vertex)[0].vectorCount)
                #expect(was.sources(for: .normal)[0] === now.sources(for: .normal)[0] || was.sources(for: .normal)[0].data == now.sources(for: .normal)[0].data)
                #expect(a.wheel === c.wheel && a.crank === c.crank && a.shoe[0] === c.shoe[0])
                #expect(Set(c.helmets.keys) == Set(a.helmets.keys))
            }
            for still in [SIMD3<Float>(0.2267, 0.95, -0.56), SIMD3(0.21, 0.90, -0.62), SIMD3(0, 1.62, -0.45), SIMD3(0.07, 1.50, -0.5), SIMD3(0.05, 0.99, 0.2)] {
                #expect(simd_distance(RiderShape.face(RiderShape.body(still, g), g), still) < 0.002, "\(b) \(still)")
            }
            // The thigh and the shin are as thick as each other at the knee, and the ankle doesn't change.
            let t = RiderShape.leg(SIMD3(0.05, 0.45, 0), thigh: true, inside: 1, g), s = RiderShape.leg(SIMD3(0.05, 0, 0), thigh: false, inside: 1, g)
            #expect(abs(t.x - s.x) < 0.0005)
            #expect(simd_distance(RiderShape.leg(SIMD3(0.03, 0.43, 0), thigh: false, inside: 1, g), SIMD3(0.03, 0.43, 0)) < 0.0005)
        }
        // Mirrored: a build has no lean of its own.
        let g = try #require(RiderShape.girth(.sprinter))
        for p in [SIMD3<Float>(0.2, 1.2, -0.28), SIMD3(0.14, 1.3, 0), SIMD3(0.24, 1.05, -0.33)] {
            let r = RiderShape.body(p, g), l = RiderShape.body(SIMD3(-p.x, p.y, p.z), g)
            #expect(simd_distance(r, SIMD3(-l.x, l.y, l.z)) < 1e-5)
        }
    }

    /// A build costs its corners' places and nothing more, and is quick to make.
    @Test func costsLittle() throws {
        guard let average = RiderModel.levels else { return }
        var bytes = 0
        let clock = ContinuousClock().measure {
            for level in average {
                let made = RiderShape.shaped(level, .sprinter)
                let own = [made.statics] + made.thigh.map { $0 } + made.shin.map { $0 }
                bytes += own.compactMap { $0?.sources(for: .vertex).first?.data.count }.reduce(0, +)
            }
        }
        print("RIDERBUILD bytes \(bytes) corners \(bytes / 16) made in \(clock)")
        #expect(bytes > 0 && bytes < 2_500_000)
    }

    /// Armour is made to the average rider; and a pooled rider handed someone else's look takes their build.
    @Test func armourKeepsTheAverageBuild() {
        guard RiderModel.levels != nil else { return }
        var look = RiderNode.Look(jersey: .red)
        let r = RiderNode(look: look, label: nil)
        #expect(r.built == .average)
        look.build = .lean
        r.setLook(look)
        #expect(r.built == .lean)
        look.armour = [.torso: "none:none"]
        r.setLook(look)
        #expect(r.built == .average)
    }

    /// Lenses and rims are the kit's own: the same colours, the same choice.
    @Test func lensesAndRimsGoByTheKit() {
        #expect(!RiderFinish.look.lenses.isEmpty)
        #expect(RiderNode.Look(jersey: .red).lens == RiderNode.Look(jersey: .red).lens)
        let kits = (0..<60).map { RiderNode.Look(jersey: UIColor(hue: CGFloat($0) / 60, saturation: 1, brightness: 1, alpha: 1)) }
        #expect(Set(kits.map(\.lens)).count > 3)
        // Hair too, dark on dark skin; and a helmet's stripes show on it whatever the kit.
        #expect(Set(kits.map(\.hair)).count > 3)
        for var k in kits {
            k.skin = .brown
            #expect(k.hair.brightness < 0.3)
            for shell in [UIColor.white, .black, .red, k.jersey] {
                k.helmet = shell
                #expect(k.helmetStripe.apart(from: shell) > 0.35)
            }
        }
    }

    /// A bunch's rims are dark carbon, the band on them only tinted: a bright pair is one bike in eight or so.
    @Test func fewRimsAreBright() {
        func brightest(_ c: UIColor) -> CGFloat {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
            c.getRed(&r, green: &g, blue: &b, alpha: nil)
            return max(r, g, b)
        }
        let rims = (0..<240).map {
            RiderNode.Look(jersey: UIColor(hue: CGFloat($0) / 240, saturation: 1, brightness: 1, alpha: 1)).rims(carbon: .black)
        }
        let bright = rims.filter { max(brightest($0.rim), brightest($0.band)) > 0.4 }.count
        #expect(bright > 0 && bright < rims.count / 4, "\(bright) of \(rims.count)")
    }
}
