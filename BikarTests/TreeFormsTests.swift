import Foundation
import simd
import Testing
import BikarCore
@testable import BikarEngine
import BikarModelKit
import BikarWorld

/// Trees of one kind aren't one tree over and over (`TreeForms`, Base/forests.json's `forms`).
struct TreeFormsTests {
    /// Every form listed is there at all its levels, no heavier than its kind's own model, and stands about as tall.
    @Test func everyFormIsATreeOfItsKind() throws {
        let book = try #require(Forests.book)
        #expect(book.forms.count > 15)
        for (name, forms) in book.forms {
            #expect(TreeForms.of(name) == [name] + forms, "the base hasn't all of \(name)'s forms")
            for level in [ModelLibrary.Level.near, .far, .distant, .hi] {
                let own = try #require(ModelLibrary.model("base:" + name, exactly: level), "\(name) \(level)")
                for f in forms {
                    let m = try #require(ModelLibrary.model("base:" + f, exactly: level), "\(f) \(level)")
                    #expect(Float(m.triangles) <= Float(own.triangles) * 1.05, "\(f) \(level): \(m.triangles) triangles, \(name) has \(own.triangles)")
                    let k = m.bounds.hi.y / own.bounds.hi.y
                    #expect((0.8...1.2).contains(k), "\(f) \(level) is \(k) times as tall as \(name)")
                }
            }
        }
    }

    /// Down an avenue each form comes up, and a long run of one is rare; the same spot is always the same tree.
    @Test func anAvenueIsMixed() throws {
        let forms = TreeForms.of("plane-tree")
        #expect(forms.count >= 5)
        for spacing: Float in [7, 9.3, 12] {
            let row = (0..<400).map { TreeForms.pick(forms, TreeForms.roll(SIMD2(1200 + Float($0) * spacing, -310.4 + Float($0) * 1.7))) }
            #expect(row == (0..<400).map { TreeForms.pick(forms, TreeForms.roll(SIMD2(1200 + Float($0) * spacing, -310.4 + Float($0) * 1.7))) })
            for f in forms { #expect((40...130).contains(row.count { $0 == f }), "\(f) \(row.count { $0 == f }) of 400 at \(spacing) m") }
            var run = 1, longest = 1
            for i in 1..<row.count { run = row[i] == row[i - 1] ? run + 1 : 1; longest = max(longest, run) }
            #expect(longest <= 6, "\(longest) alike in a row at \(spacing) m")
        }
    }

    /// The city's tree at a spot is the same form near, far and further, at its surveyed height.
    @Test func aCityTreeKeepsItsFormAtEveryDistance() throws {
        let look = try #require(MapKits.city("london"))
        var seen = Set<Int>()
        for i in 0..<40 {
            let p = SIMD3<Float>(Float(i) * 8.5, 3, 40)
            let forms = TreeForms.of("plane-tree")
            let form = TreeForms.pick(forms, TreeForms.roll(SIMD2(p.x, p.z)))
            let model = try #require(CityTrees.model(form))
            seen.insert(try #require(forms.firstIndex(of: form)))
            for d in [PropKit.Detail.near, .far, .distant] {
                var m = MeshData()
                Landmarks.cityTree(&m, p, kind: 0, height: 24, spread: 0, detail: d, phase: 0.4, look: look)
                #expect(m.positions.count == model.mesh(d).positions.count)
                let top = m.positions.reduce(-Float.infinity) { max($0, $1.y) } - p.y
                #expect(abs(top - 24) < 4, "\(form) \(d): \(top) m")
            }
        }
        #expect(seen.count == TreeForms.of("plane-tree").count)
    }

    /// The scatter's trees and the woods' take their forms too.
    @Test func theCountrysTreesAreMixed() throws {
        let kind = try #require(PropKit.Kind.named("broadleaf-tree"))
        let copies = (0..<300).compactMap { ScatterTrees.grow(kind, roll: Float($0) / 300, size: 0.5) }
        #expect(copies.count == 300)
        #expect(Set(copies.map { $0.model?.near.positions.first.map { [$0.x, $0.y, $0.z] } ?? [] }).count >= 8)
    }
}
