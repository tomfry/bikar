import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What the villages rely on in their house files (Tools/models/gen/houses.py makes them): each house of each family of
/// roofs is there, keeps the plot the villages lay out by, has footings that reach down a slope, and takes its look's
/// colours and building materials. Reads the files from the repository (Content/Base/models), so it checks what's there,
/// not what the app was built with.
@MainActor struct HouseFileTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    static let resources = root.appendingPathComponent("Content")

    static func materials() throws -> ModelMaterials {
        try ModelMaterials.read(Data(contentsOf: BaseFolder.book("materials.json", in: resources)))
    }

    static func house(_ file: String, _ level: String, _ mats: ModelMaterials) -> ModelLibrary.Model? {
        ModelLibrary.load(resources.appendingPathComponent("\(HouseBake.folder)/\(file)\(level).obj"), name: file, materials: mats)
    }

    /// The extent of a house's walls (its `paint-wall…` faces) in its own frame, or of the whole model where it has none.
    static func walls(_ m: ModelLibrary.Model) -> (lo: SIMD3<Float>, hi: SIMD3<Float>) {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        for part in m.parts {
            for piece in part.pieces where piece.material.hasPrefix("paint-wall") {
                for p in piece.mesh.positions { lo = simd_min(lo, p + part.pivot); hi = simd_max(hi, p + part.pivot) }
            }
        }
        return lo.x > hi.x ? m.bounds : (lo, hi)
    }

    /// The plots (Fixtures/house-plots.json: each house's walls' x from, x to, z from, z to in metres), the same in the full,
    /// detailed and far versions, so a house neither moves nor overlaps its neighbour when its version changes.
    @Test func housesKeepTheirPlots() throws {
        let mats = try Self.materials()
        let plots = try JSONDecoder().decode([String: [Float]].self, from: Data(contentsOf: Self.root.appendingPathComponent("BikarTests/Fixtures/house-plots.json")))
        #expect(Set(plots.keys) == Set(HouseBake.bakes.map(\.file)))
        for (file, plot) in plots {
            for level in ["", ".hi", ".far"] {
                guard let model = Self.house(file, level, mats) else { Issue.record("\(file)\(level): no file"); continue }
                let e = Self.walls(model)
                let off = zip([e.lo.x, e.hi.x, e.lo.z, e.hi.z], plot).map { abs($0 - $1) }.max() ?? .infinity
                #expect(off < (level == ".far" ? 0.2 : 0.06), "\(file)\(level): its walls are \(off) m off its plot")
            }
        }
    }

    /// Each house's walls go 4.5 m under its floor, the most a plot may fall, so none stands in the air on a slope.
    @Test func housesReachDownASlope() throws {
        let mats = try Self.materials()
        for b in HouseBake.bakes {
            for level in ["", ".hi", ".far"] {
                guard let model = Self.house(b.file, level, mats) else { Issue.record("\(b.file)\(level): no file"); continue }
                #expect(model.bounds.lo.y < -4.4, "\(b.file)\(level): its footings stop at \(model.bounds.lo.y) m")
            }
        }
    }

    /// Every `paint-…` and `build-…` material is one a house's look colours or builds, and every other is in Base's
    /// materials.json, so no wall or door is drawn in the grey of an unknown material.
    @Test func housesTakeTheirLooks() throws {
        let mats = try Self.materials()
        let look = HouseStyles.look(try #require(HouseStyles.base.styles.values.first), seed: 7919)
        for b in HouseBake.bakes {
            guard let model = Self.house(b.file, "", mats) else { Issue.record("\(b.file): no file"); continue }
            let p = look.paints(model.materialNames)
            for name in model.materialNames where !name.isEmpty {
                if name.hasPrefix("paint-") { #expect(p.tints[name] != nil, "\(b.file): \(name) takes no colour") }
                else if name.hasPrefix("build-") { #expect(p.builds[name] != nil, "\(b.file): \(name) has no building material") }
                else { #expect(mats.materials[name] != nil || mats.materials[b.file + "/" + name] != nil, "\(b.file): no material \(name)") }
            }
        }
    }

    /// Every model of Base's and the built-in maps' stands about its own origin. (One baked where it stands on the
    /// island would be kilometres from its origin, and never show.)
    @Test func modelsStandAtTheirOrigins() throws {
        var checked = 0
        for folder in [BaseFolder.name, "Maps"] {
            let at = Self.resources.appendingPathComponent(folder)
            for case let url as URL in try #require(FileManager.default.enumerator(at: at, includingPropertiesForKeys: nil)) where url.pathExtension == "obj" {
                guard let model = ModelLibrary.load(url, name: url.lastPathComponent, materials: ModelMaterials()) else { Issue.record("\(url.lastPathComponent): can't be read"); continue }
                let b = model.bounds
                let gap = simd_length(simd_max(simd_max(b.lo, -b.hi), .zero))
                #expect(gap < 30, "\(url.lastPathComponent): \(gap) m from its origin")
                checked += 1
            }
        }
        #expect(checked > 1000)
    }
}
