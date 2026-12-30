import Foundation
import XCTest
@testable import BikarCore

/// The forests' recipe (`Base/forests.json`, `ForestBook`): the base's reads, every flavour has a forest, and what isn't
/// allowed is refused.
final class ForestBookTests: XCTestCase {
    static let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Content/\(BaseFolder.name)/forests.json")

    func testTheBasesForestsRead() throws {
        let book = try ForestBook.read(Data(contentsOf: Self.url))
        XCTAssertEqual(Set(book.forests.keys), Set(ForestBook.flavours))
        let temperate = try XCTUnwrap(book.forests["temperate"])
        // One main species a stand: the first tree of each kind is most of it.
        for stand in temperate.stands {
            let total = stand.trees.reduce(0) { $0 + $1.weight }
            XCTAssertGreaterThan(stand.trees[0].weight / total, 0.7, "\(stand.trees)")
        }
        // Tall trees: the old ones are 25 m or more.
        let beech = try XCTUnwrap(book.plants["beech"])
        XCTAssertEqual(beech.model, "forest-beech")
        XCTAssertNil(beech.or)
        // Wide crowns stand further apart than narrow ones.
        XCTAssertGreaterThan(temperate.stands[0].spacing ?? 0, temperate.stands[3].spacing ?? 99)
        XCTAssertGreaterThanOrEqual((beech.height ?? 0) * temperate.ages[0].size.lowerBound, 25)
        // The verge is grass and flowers, the shrubs beyond it, then the trunks.
        XCTAssertLessThan(temperate.roadside.verge.lowerBound, temperate.roadside.shrubs.lowerBound)
        XCTAssertLessThanOrEqual(temperate.roadside.shrubs.lowerBound, temperate.roadside.trees)
        let flowers = try XCTUnwrap(temperate.ground.flowers)
        XCTAssertFalse(flowers.palettes.isEmpty)
        XCTAssertEqual(flowers.palettes[0][0], ModelMaterials.colour("#f2efe4"))
        XCTAssertEqual(ForestBook.Pick.choose(temperate.stands[0].trees, 0), "beech")
        XCTAssertEqual(ForestBook.Pick.choose(temperate.stands[0].trees, 0.999), "birch")
        // Every forest's ground plants stand in a shade at their feet: darker than the ground, wider than the plant.
        for (flavour, forest) in book.forests {
            let contact = try XCTUnwrap(forest.ground.contact, flavour)
            XCTAssert((0.2...0.8).contains(contact.strength), "\(flavour): \(contact.strength)")
            XCTAssertGreaterThan(contact.size, 1, flavour)
        }
    }

    /// The meadows: grass and wild flowers on the open country's grass, a meadow for each flavour that has one, its
    /// flowers in drifts of several kinds, each a plant of the book's that takes its palette's colour.
    func testTheBasesMeadowsRead() throws {
        let book = try ForestBook.read(Data(contentsOf: Self.url))
        XCTAssertEqual(Set(book.meadows.keys), ["temperate", "mediterranean", "alpine"])
        for (flavour, m) in book.meadows {
            XCTAssertGreaterThanOrEqual(m.blooms.count, 3, flavour)
            XCTAssert(m.blooms.allSatisfy { book.plants[$0.plant] != nil && !$0.palettes.isEmpty }, flavour)
            XCTAssert(m.grass.allSatisfy { book.plants[$0.name] != nil }, flavour)
            XCTAssertLessThan(m.from, m.reach, flavour)
            XCTAssertLessThanOrEqual(m.fade, m.fill, flavour)
            // No shade at each patch's foot: under a sward it would darken the meadow to stubble.
            XCTAssertNil(m.contact, flavour)
        }
        // A meadow flower names a plant of the forest floor's to stand in if its model isn't there.
        XCTAssertEqual(book.plants["daisies"]?.or, "flowers")
        // A Mediterranean meadow has gone over more than a temperate one: more of its grass is dry.
        func dry(_ m: ForestBook.Meadow) -> Float {
            m.grass.filter { $0.name.hasSuffix("-dry") }.reduce(0) { $0 + $1.weight } / m.grass.reduce(0) { $0 + $1.weight }
        }
        XCTAssertGreaterThan(dry(try XCTUnwrap(book.meadows["mediterranean"])), dry(try XCTUnwrap(book.meadows["temperate"])))
        let good = try String(contentsOf: Self.url, encoding: .utf8)
        for (find, replace) in [(#"{ "plant": "daisies", "weight": 3"#, #"{ "plant": "tulips", "weight": 3"#),   // a flower that isn't a plant
                                (#""meadows": {\#n    "temperate""#, #""meadows": {\#n    "boreal""#),           // not a flavour
                                (#""dotted": 0.08"#, #""dotted": 1.5"#),                                            // more than all of them
                                (#""dotted": 0.08,"#, #""dotted": 0.08, "rows": 2,"#)] {                           // a field that isn't one
            guard let r = good.range(of: find) else { XCTFail("no \(find) in forests.json"); continue }
            XCTAssertThrowsError(try ForestBook.read(Data(good.replacingCharacters(in: r, with: replace).utf8)), replace)
        }
    }

    /// The country outside the woods: its trees' heights, hedges, Mars's stones and a far wood's colours; and the park, which
    /// plants no trees of its own among a city's.
    func testTheBasesCountryReads() throws {
        let book = try ForestBook.read(Data(contentsOf: Self.url))
        let oak = try XCTUnwrap(book.scatter["broadleaf-tree"])
        XCTAssertGreaterThan(oak.height, 9)
        XCTAssertLessThanOrEqual(oak.most, 2, "a small tree blown up further than that shows it")
        XCTAssertEqual(oak.tall.map(\.name), ["broadleaf-mid", "broadleaf-tall"])
        for (name, tree) in book.scatter { XCTAssert(tree.tall.isEmpty == (tree.share == 0), name) }
        let hedges = try XCTUnwrap(book.hedges)
        XCTAssertGreaterThan(hedges.far, hedges.spacing)
        XCTAssertGreaterThan(hedges.banks.gaps, hedges.gaps, "a hedge up a hillside is a straight row of balls")
        XCTAssertGreaterThan(hedges.banks.wander, 1)
        XCTAssertGreaterThan(try XCTUnwrap(book.stones).reach.lowerBound, 0)
        XCTAssertNotNil(book.crowns)
        let park = try XCTUnwrap(book.park)
        XCTAssertEqual(park.canopy.fill, 0)
        XCTAssertNil(park.snags)
        XCTAssertNil(park.ground.litter)
        XCTAssertFalse(park.stands.contains { $0.under.contains { $0.name.contains("spruce") || $0.name == "fern" } })
        // A wood's canopy closes: few glades, and most of its trees grown.
        for (flavour, f) in book.forests {
            XCTAssertLessThan(f.canopy.closed, 0, flavour)
            XCTAssertGreaterThan(f.ages[0].share / f.ages.reduce(0) { $0 + $1.share }, 0.5, flavour)
        }
        // A book of nothing but plants and a forest still reads.
        var old = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: Self.url)) as? [String: Any])
        for key in ["park", "scatter", "hedges", "stones", "crowns"] { old[key] = nil }
        let plain = try ForestBook.read(JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(plain.park)
        XCTAssertTrue(plain.scatter.isEmpty)
        XCTAssertNil(plain.hedges)
    }

    /// The other trees of a kind: names of models, each once, never the kind's own.
    func testTheFormsRead() throws {
        let book = try ForestBook.read(Data(contentsOf: Self.url))
        XCTAssertGreaterThanOrEqual(book.forms["plane-tree"]?.count ?? 0, 4)
        for (name, forms) in book.forms { XCTAssertFalse(forms.contains(name), name) }
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: Self.url)) as? [String: Any])
        for bad in [["pine": ["pine"]], ["pine": [String]()], ["pine": ["pine-2", "pine-2"]], ["pine": ["No Such Name"]]] {
            json["forms"] = bad
            XCTAssertThrowsError(try ForestBook.read(JSONSerialization.data(withJSONObject: json)), "\(bad)")
        }
    }

    /// A city's open parkland: broadleaved woods and long grass, most of it dry. And the farms' planted rows, a vineyard's as
    /// far apart as the ground's own stripes (`WorldModel.fieldColor`).
    func testTheBasesParklandAndRowsRead() throws {
        let book = try ForestBook.read(Data(contentsOf: Self.url))
        let parkland = try XCTUnwrap(book.parkland)
        XCTAssertEqual(parkland.stands.first?.trees.first?.name, "oak")
        let names = parkland.stands.flatMap { $0.trees + $0.under }.map(\.name) + (parkland.edges?.trees.map(\.name) ?? [])
        XCTAssertFalse(names.contains { $0.contains("spruce") || $0.contains("pine") }, "\(names)")
        let meadow = try XCTUnwrap(book.parklandMeadow)
        XCTAssertEqual(meadow.grass.max { $0.weight < $1.weight }?.name, "meadow-grass-dry")
        XCTAssertNil(book.meadows["parkland"])
        let planted = try XCTUnwrap(book.planted)
        XCTAssertEqual(planted.vines.row, 2.6)
        XCTAssertGreaterThan(planted.olives.row, planted.olives.spacing, "the rows show")
        XCTAssertGreaterThan(planted.vines.reach, planted.vines.thin)
        XCTAssertGreaterThan(planted.vines.thin, planted.vines.near)
        let good = try String(contentsOf: Self.url, encoding: .utf8)
        for (find, replace) in [(#""row": 2.6"#, #""row": 0.2"#), (#""posts": 3"#, #""posts": 3, "wires": 2"#), (#""olives": { "row""#, #""limes": { "row""#)] {
            guard let r = good.range(of: find) else { XCTFail("no \(find) in forests.json"); continue }
            XCTAssertThrowsError(try ForestBook.read(Data(good.replacingCharacters(in: r, with: replace).utf8)), replace)
        }
    }

    func testBushesLeanLakesAreSeenAndADryCoastsPinesAreTall() throws {
        let book = try ForestBook.read(Data(contentsOf: Self.url))
        XCTAssertGreaterThan(book.plants["bush"]?.leans ?? 0, 0.5)
        XCTAssertEqual(book.plants["fern"]?.leans ?? 0, 0)
        let views = try XCTUnwrap(book.forests["temperate"]?.water?.views)
        XCTAssertGreaterThan(views.every, views.length * 2, "more wood than gap")
        XCTAssertLessThan(views.keep, 0.3)
        XCTAssertEqual(book.scatter["pine"]?.flavours["mediterranean"]?.share, 1)
        XCTAssertNil(book.scatter["pine"]?.flavours["alpine"])
        let good = try String(contentsOf: Self.url, encoding: .utf8)
        for (find, replace) in [(#""leans": 0.7"#, #""leans": 1.7"#), (#""keep": 0.12"#, #""keep": 2"#), (#""low": 1.5 }"#, #""low": 1.5, "wide": 3 }"#),
                                (#""flavours": { "mediterranean""#, #""flavours": { "boreal""#), (#""size": [0.5, 0.7]"#, #""size": [0.7, 0.5]"#)] {
            guard let r = good.range(of: find) else { XCTFail("no \(find) in forests.json"); continue }
            XCTAssertThrowsError(try ForestBook.read(Data(good.replacingCharacters(in: r, with: replace).utf8)), replace)
        }
    }

    /// Every flavour's roadside banks have low growth of a few kinds, on ground steeper than its other plants grow on, close to the road.
    func testTheBanksRead() throws {
        let text = try String(contentsOf: Self.url, encoding: .utf8), book = try ForestBook.read(Data(text.utf8))
        XCTAssertEqual(Set(book.banks.keys), Set(ForestBook.flavours))
        for (flavour, b) in book.banks {
            XCTAssertGreaterThan(b.slope.upperBound, 0.55, flavour)
            XCTAssertLessThanOrEqual(b.reach, 25, flavour)
            XCTAssertGreaterThanOrEqual(b.kinds.count, 3, flavour)
            for k in b.kinds { XCTAssertNotNil(book.plants[k.name], "\(flavour): \(k.name)") }
        }
        XCTAssertEqual(book.plants["ivy"]?.leans, 1)
        for (find, replace, path) in [("\"reach\": 24", "\"reach\": 250", "reach"), ("[0.05, 0.62]", "[0.7, 0.62]", "slope"), ("\"gaps\": 0.4", "\"gaps\": 0.4, \"moss\": 1", "moss")] {
            guard let r = text.range(of: find) else { XCTFail("no \(find) in forests.json"); continue }
            XCTAssertThrowsError(try ForestBook.read(Data(text.replacingCharacters(in: r, with: replace).utf8)), replace) {
                XCTAssertTrue(($0 as? MapDecodeError)?.path.hasSuffix(path) ?? false, "\(replace): \($0)")
            }
        }
    }

    func testForestsRefuseWhatIsntAllowed() throws {
        let good = try String(contentsOf: Self.url, encoding: .utf8)
        XCTAssertNoThrow(try ForestBook.read(Data(good.utf8)))
        let bad: [(String, String)] = [
            (#"["beech", 86]"#, #"["ash", 86]"#),                           // a plant that isn't one
            (#""height": 30"#, #""height": 300"#),                          // too tall
            (#""temperate": {"#, #""boreal": {"#),                          // not a flavour
            (#""open": -0.46"#, #""open": 0.5"#),                           // glades above closed
            (#""size": [0.85, 1.18]"#, #""size": [1.18, 0.85]"#),           // a range the wrong way round
            (##""#f2efe4""##, #""white""#),                                 // a colour that isn't one
            (#""spacing": 9.5,"#, #""spacing": 9.5, "rows": 3,"#),          // a field that isn't one
            (#""strength": 0.55"#, #""strength": 1.5"#),                    // a shade darker than black
            (#""below": 1.5"#, #""below": 1.5, "fade": 2"#),                // a shade's field that isn't one
            (#""girth": 1.1"#, #""girth": 9"#),                             // wider than any tree
            (#""amount": 0.6"#, #""amount": 1.6"#),                         // more than all of the ground's colour
            (#""most": 1.6"#, #""most": 1.6, "least": 1"#),                 // a scattered tree's field that isn't one
            (#""across": [0.8, 1.7]"#, #""across": [1.7, 0.8]"#),           // a hedge's range the wrong way round
            (#""wander": 2.2"#, #""wander": 9"#),                           // a hedge that wanders off across the field
            (#""sunk": [0.3, 0.5]"#, #""sunk": [0.3, 2]"#),                 // a stone deeper than it's tall
            (##"["#29521f", "#477529"]"##, ##"["#29521f"]"##),              // one colour where there are two
            (#""park": {"#, #""parks": {"#),                                // not a section
        ]
        for (find, replace) in bad {
            guard let r = good.range(of: find) else { XCTFail("no \(find) in forests.json"); continue }
            let text = good.replacingCharacters(in: r, with: replace)
            XCTAssertThrowsError(try ForestBook.read(Data(text.utf8)), replace)
        }
    }
}
