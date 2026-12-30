import Foundation
import CryptoKit
import Testing
import BikarCore
@testable import Bikar_Maps
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Check mode's logic: where an issue is and where it's fixed, the text and its filter verdicts, the pictures, the
/// budgets, the signatures, the verdict and the details editor.
struct CheckTests {
    // MARK: Maps to check

    /// `bikar map new`'s map: one 2.8 km loop, unsigned.
    static func template() throws -> [String: Data] { try MapTemplate.make(id: "test-check").files }

    /// Inferno Run, the example map that comes with Bikar (8.1, 2.1 and 17.4 km routes, a cast, skins, textures).
    static func inferno() throws -> [String: Data] {
        let url = try #require(Bundle.main.urls(forResourcesWithExtension: MapWad.fileExtension, subdirectory: nil)?
            .first { $0.lastPathComponent == "inferno-run.bikarwad" })
        return try MapWad.read(contentsOf: url).files
    }

    static func setJSON(_ files: inout [String: Data], _ path: String, _ edit: (inout [String: JSONValue]) -> Void) throws {
        guard case .object(var o) = try JSONValue.parse(try #require(files[path])) else { Issue.record("\(path) isn't an object"); return }
        edit(&o)
        files[path] = JSONValue.object(o).prettyData
    }

    // MARK: Where issues are

    @Test func readsWhereAnIssueIs() {
        #expect(IssueLocation.of("") == IssueLocation(file: nil, inner: ""))
        #expect(IssueLocation.of("routes[0].legs[5].grade") == IssueLocation(file: "map.json", inner: "routes[0].legs[5].grade"))
        #expect(IssueLocation.of("name") == IssueLocation(file: "map.json", inner: "name"))
        #expect(IssueLocation.of("theme.json zones[2].sky") == IssueLocation(file: "theme.json", inner: "zones[2].sky"))
        #expect(IssueLocation.of("textures/lava.png") == IssueLocation(file: "textures/lava.png", inner: ""))
        #expect(IssueLocation.of("models/gate.far.obj") == IssueLocation(file: "models/gate.far.obj", inner: ""))
        #expect(IssueLocation.of("models") == IssueLocation(file: "models/", inner: ""))
        #expect(IssueLocation.of("skins/ash.json attach.helmet") == IssueLocation(file: "skins/ash.json", inner: "attach.helmet"))
        #expect(IssueLocation.of("theme.json plants.pine") == IssueLocation(file: "theme.json", inner: "plants.pine"))
        #expect(IssueLocation.of("signatures.json") == IssueLocation(file: "signatures.json", inner: ""))
        #expect(IssueLocation.of("world.terrain.base") == IssueLocation(file: "map.json", inner: "world.terrain.base"))
        #expect(pathIndex("legs", in: "routes[2].legs[14].grade") == 14)
        #expect(pathIndex("forks", in: "routes[2].legs[14]") == nil)
    }

    @Test func showGoesWhereEachIssueIsFixed() throws {
        let files = try Self.inferno()
        let report = MapValidation.check(wad: MapWad(files: files))
        let file = try #require(report.file)
        let props = try MapProps.read(try #require(files["props.json"]))
        func target(_ path: String, _ message: String = "") -> IssueTarget { IssueTarget.of(.error(path, message), file: file, props: props) }

        // A leg of a route: Plan, on that route, where the leg starts.
        guard case .plan(let f, nil) = target("routes[0].legs[2].grade") else { Issue.record("a leg goes to Plan"); return }
        #expect(f.route == file.routes[0].id)
        let legs = file.routes[0].legs
        #expect(abs((f.lap ?? -1) - (legs[0].length + legs[1].length) / legs.reduce(0) { $0 + $1.length }) < 1e-9)
        // A point of a route: Plan, at the point.
        guard case .plan(let p, nil) = target("routes[1].points[3]") else { Issue.record("a point goes to Plan"); return }
        #expect(p.point == file.routes[1].points[3])
        // A region: Plan at its centre.
        guard case .plan(let r, nil) = target("world.regions[0].name") else { Issue.record("a region goes to Plan"); return }
        #expect(r.point == file.world.regions[0].centre)
        // A placement: Plan with it selected.
        guard case .plan(_, let placement) = target("props.json props[4].model") else { Issue.record("a placement goes to Plan"); return }
        #expect(placement == 4)
        // The look, the materials, the cast, a texture, a model: Look, opened at the right thing.
        #expect(target("theme.json zones[2].sky") == .look(StudioFocus(path: "theme.json#zones[2]")))
        #expect(target("theme.json fog.far") == .look(StudioFocus(path: "theme.json")))
        #expect(target("materials.json stone.texture") == .look(StudioFocus(path: "materials.json#stone")))
        #expect(target("cast.json riders[3].lines.attack[0]") == .look(StudioFocus(path: "cast.json#riders[3]")))
        #expect(target("textures/lava.png") == .look(StudioFocus(path: "textures/lava.png")))
        #expect(target("models/gate.far.obj") == .look(StudioFocus(path: "models/gate.far.obj")))
        // The details here; the signature in Ride & Race; other books in Files.
        #expect(target("name") == .details)
        #expect(target("author.name") == .details)
        #expect(target("author.key") == .ride)
        #expect(target("signatures.json") == .ride)
        #expect(target("life.json movers[0].model") == .files("life.json"))
        #expect(target("") == .none)
        // How far the height grid strays from a road: Street View there.
        #expect(target("heights.png", "is up to 6 m from the road's own height (loop at 40%): the ground beside the road rises")
                == .street(StudioFocus(route: "loop", lap: 0.4)))
    }

    // MARK: Text

    @Test func everyPieceOfTextGetsTheFiltersVerdict() throws {
        var files = try Self.template()
        try Self.setJSON(&files, "map.json") { o in
            o["credits"] = .string("Drawn by Mark from York Road")
        }
        let cast: JSONValue = .object(["riders": .array([
            .object(["id": .string("ash"), "name": .string("Ash"), "emoji": .string("🔥"), "specialty": .string("climber"),
                     "personality": .string("deadpan"), "bio": .string("Find me at ashrides.com"),
                     "lines": .object(["attack": .array([.string("Heat's rising, {user}."), .string("fu{gap}ck this hill"), .string("Shit, {user}.")])])]),
        ])])
        files["cast.json"] = cast.prettyData
        files["skins/ash.json"] = JSONValue.object(["name": .string("Ash Legion"), "color": .string("#7a0c0c")]).prettyData
        files["chart.json"] = JSONValue.object(["title": .string("EMBER ISLES"), "picture": .string("chart.png")]).prettyData

        let texts = TextReview.texts(files)
        func verdict(_ text: String) -> ReviewText.Verdict? { texts.first { $0.text == text }?.verdict }

        #expect(verdict("Test Check") == .passes)                    // the map's name
        #expect(verdict("The Climb") == .passes)                     // a climb
        #expect(verdict("Drawn by Mark from York Road") == .passes)  // a k is fine (NameRules' squashing bug)
        #expect(verdict("Heat's rising, {user}.") == .passes)
        #expect(verdict("Find me at ashrides.com")?.refused == true)
        #expect(verdict("fu{gap}ck this hill")?.refused == true)     // split by a placeholder
        #expect(verdict("Shit, {user}.")?.refused == true)
        #expect(verdict("Ash Legion") == .passes)
        #expect(verdict("EMBER ISLES") == .passes)
        #expect(verdict("Your Name") == .passes)                     // the author

        let climb = try #require(texts.first { $0.text == "The Climb" })
        #expect(climb.group == "Route: Test Check")
        #expect(climb.label.hasPrefix("Climb"))
        let line = try #require(texts.first { $0.text == "Shit, {user}." })
        #expect(line.group == "Cast: Ash 🔥")
        #expect(line.label == "Line: attack")
        #expect(line.issuePath.hasPrefix("cast.json riders[0].lines.attack"))
        // Colours, ids and file names aren't text a rider reads.
        #expect(!texts.contains { $0.text == "#7a0c0c" || $0.text == "chart.png" || $0.text == "loop" })
    }

    @Test func hiddenStringsTheFilterRefusesAreShownToo() throws {
        var files = try Self.template()
        files["props.json"] = JSONValue.object(["props": .array([
            .object(["model": .string("base:shitty-shed"), "at": .array([.number(0), .number(0)])]),
        ])]).prettyData
        let texts = TextReview.texts(files)
        let hidden = try #require(texts.first { $0.text == "base:shitty-shed" })
        #expect(hidden.verdict.refused)
        #expect(hidden.kind == .data)
        // A file's or a symbol's name isn't a link (its own book checks what it may be); text a rider reads is checked
        // for links.
        #expect(ReviewText.verdict("lava.png", .data) == .passes)
        #expect(ReviewText.verdict("mountain.2.fill", .data) == .passes)
        #expect(ReviewText.verdict("base:street-lamp-ornate", .data) == .passes, "not squashed into one word")
        #expect(ReviewText.verdict("K2", .data) == .passes)
        #expect(ReviewText.verdict("ashrides.com", .label).refused)
    }

    @Test func bikarsOwnMapsMayUseTheirReservedName() throws {
        var files = try Self.template()
        try Self.setJSON(&files, "map.json") { o in o["author"] = .object(["name": .string("Bikar")]) }
        let rider = try #require(TextReview.texts(files).first { $0.text == "Bikar" })
        if case .rule = rider.verdict {} else { Issue.record("a rider's map can't go by Bikar's name") }
        #expect(TextReview.texts(files, ownName: true).first { $0.text == "Bikar" }?.verdict == .passes)
    }

    @Test func textRulesBesideTheFilter() {
        #expect(ReviewText.verdict(String(repeating: "a", count: 41), .title) == .rule("40 characters at most (this is 41)"))
        #expect(ReviewText.verdict("Hi there", .title) == .passes)
        if case .rule = ReviewText.verdict("{nope} here", .line) {} else { Issue.record("an unknown placeholder breaks a line's rule") }
        #expect(ReviewText.verdict("www.example", .other).refused)
    }

    // MARK: Pictures, budgets, signatures

    @Test func picturesAndWhereTheyreUsed() throws {
        let files = try Self.inferno()
        let pictures = ReviewPicture.all(files)
        #expect(pictures.first?.kind == .card)
        let lava = try #require(pictures.first { $0.path == "textures/lava.png" })
        #expect(lava.width > 0 && lava.width == lava.height)
        #expect(!lava.usedIn.isEmpty)
        #expect(pictures.filter { $0.kind == .texture }.count == files.keys.filter { $0.hasPrefix("textures/") }.count)
    }

    @Test func budgetsAgainstTheLimits() throws {
        let files = try Self.inferno()
        let report = MapValidation.check(wad: MapWad(files: files))
        let rows = Budgets.rows(files: files, report: report, packed: 3_000_000)
        let titles = Set(rows.map(\.title))
        for t in ["Map file", "Files", "Models", "Largest model", "Textures", "Texture memory", "Placements", "Routes", "Submit from Bikar"] {
            #expect(titles.contains(t), "a \(t) row")
        }
        #expect(!rows.contains { $0.over }, "Inferno Run is inside every limit")
        let models = try #require(rows.first { $0.title == "Models" })
        #expect(models.limit == 128 && models.used == Double(report.modelFamilies))
        let big = Budgets.rows(files: files, report: report, packed: 5_000_000).first { $0.title == "Submit from Bikar" }
        #expect(big?.over == true && big?.hard == false)
    }

    @Test func signaturesInWords() throws {
        let files = try Self.template()
        let unsigned = MapValidation.check(wad: MapWad(files: files))
        #expect(SignatureSummary.of(unsigned, files: files).status == .unsigned)

        // Signed by its author.
        let key = Curve25519.Signing.PrivateKey()
        let me = Identity(privateKey: key, nonce: 0)
        var withKey = files
        try Self.setJSON(&withKey, "map.json") { o in o["author"] = .object(["name": .string("Ash"), "key": .string(me.publicKey.hex)]) }
        let signed = MapWad(files: withKey).countersigned(by: me)
        let byAuthor = MapValidation.check(wad: signed)
        let s = SignatureSummary.of(byAuthor, files: signed.files)
        #expect(s.status == .signedByAuthor)
        #expect(s.title == "Signed by Ash")
        // Countersigned by a maintainer: Checked by Bikar.
        let maintainer = Identity(privateKey: Curve25519.Signing.PrivateKey(), nonce: 0)
        let both = signed.countersigned(by: maintainer)
        let checked = MapValidation.check(wad: both, maintainerKeys: [maintainer.publicKey.hex])
        let c = SignatureSummary.of(checked, files: both.files, maintainerKeys: [maintainer.publicKey.hex])
        #expect(c.status == .checkedByBikar)
        #expect(c.signers.count == 2)
        // Changed after signing: the signature no longer matches.
        let changed = both.replacing("theme.json", with: Data(#"{"time":"night"}"#.utf8))
        var broken = changed.files
        broken[MapWad.signaturesEntry] = both.files[MapWad.signaturesEntry]
        let b = SignatureSummary.of(MapValidation.check(wad: MapWad(files: broken)), files: broken)
        #expect(b.status == .unsigned && b.broken > 0)
    }

    // MARK: The verdict

    @Test func theVerdict() throws {
        // Inferno Run: passes, its text passes, a route of 8 km: ready, and the gallery's rules are met.
        let inferno = try Self.inferno()
        let report = MapValidation.check(wad: MapWad(files: inferno))
        let texts = TextReview.texts(inferno)
        let v = ReviewVerdict.make(report: report, texts: texts, pictures: 3, picturesSeen: false, packed: nil)
        #expect(texts.filter(\.verdict.refused).isEmpty, "Inferno Run's text all passes: \(texts.filter(\.verdict.refused).map(\.text))")
        #expect(v.level == .ready)
        #expect(v.headline == "Ready to ride")
        #expect(v.galleryReady)
        #expect(v.notes.contains { $0.text.contains("Checked by Bikar") })
        #expect(v.notes.contains { $0.text.contains("3 pictures to look at") })

        // The template: ready, but too short for the gallery.
        let t = try Self.template()
        let short = ReviewVerdict.make(report: MapValidation.check(wad: MapWad(files: t)), texts: TextReview.texts(t), pictures: 0, picturesSeen: false, packed: nil)
        #expect(short.level == .ready)
        #expect(!short.galleryReady)
        #expect(short.gallery.contains("5 km"))

        // A word the filter refuses in a bot's line: not ready.
        var rude = inferno
        try Self.setJSON(&rude, "cast.json") { o in
            guard case .array(var riders)? = o["riders"], case .object(var first) = riders[0] else { return }
            first["bio"] = .string("Total bastard on the climbs.")
            riders[0] = .object(first)
            o["riders"] = .array(riders)
        }
        let rudeReport = MapValidation.check(wad: MapWad(files: rude))
        let r = ReviewVerdict.make(report: rudeReport, texts: TextReview.texts(rude), pictures: 0, picturesSeen: true, packed: nil)
        #expect(r.level == .notReady)
        #expect(r.problems.contains { $0.text.contains("name filter refuses") })
        #expect(r.problems.contains { $0.text.contains("Bikar's check") }, "cast.json's own check refuses it too")
        #expect(!r.galleryReady)

        // The review in words, for the map's maker.
        let summary = ReviewSummary.text(report: rudeReport, verdict: r, texts: TextReview.texts(rude), mapID: "abc")
        #expect(summary.contains("Not ready to ride"))
        #expect(summary.contains("Map ID: abc"))
        #expect(summary.contains("“Total bastard on the climbs.”"))
        #expect(summary.contains("Errors (1):") || summary.contains("Errors ("))
    }

    // MARK: The details

    @Test func editingTheDetailsKeepsTheRest() throws {
        let files = try Self.template()
        let map = try JSONValue.parse(try #require(files["map.json"]))
        #expect(MapDetails.read(.name, map) == "Test Check")
        #expect(MapDetails.read(.version, map) == "1")
        #expect(MapDetails.read(.author, map) == "Your Name")

        var m = MapDetails.setting(.name, to: "Ember Loop", in: map)
        m = MapDetails.setting(.author, to: "Ash", in: m)
        m = MapDetails.setting(.version, to: "2", in: m)
        m = MapDetails.setting(.license, to: "", in: m)
        guard case .object(let o) = m else { Issue.record("map.json is an object"); return }
        #expect(o["license"] == nil, "an empty licence is left out")
        #expect(o["routes"] != nil && o["world"] != nil, "the rest is kept")
        var edited = files
        edited["map.json"] = m.prettyData
        let report = MapValidation.check(wad: MapWad(files: edited))
        #expect(report.ok)
        #expect(report.file?.name == "Ember Loop")
        #expect(report.file?.author.name == "Ash")
        #expect(report.file?.version == 2)

        #expect(MapDetails.changed(.name, to: "Test Check", files: files) == nil, "no change, nothing to write")
        #expect(MapDetails.changed(.name, to: "New", files: files) != nil)
        #expect(MapDetails.problem(.name, "X") != nil)
        #expect(MapDetails.problem(.name, "Ember Loop") == nil)
        #expect(MapDetails.problem(.version, "0") != nil)
        #expect(MapDetails.problem(.author, "Ash") == nil)
        #expect(MapDetails.problem(.license, "") == nil)
    }

    /// Details typed in Check: tidied, one undoable step each, signatures taken off; nothing for a read-only map.
    @MainActor @Test func detailsEditedInCheckUndo() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-check-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        var files = try Self.template()
        files[MapWad.signaturesEntry] = Data(#"{"signatures":[]}"#.utf8)
        let p = MapProject(source: .folder(folder), files: files)
        let m = CheckModel(project: p)
        #expect(m.setDetail(.name, to: "  Ember   Loop ") == "Ember Loop")
        #expect(MapDetails.read(.name, try #require(p.json("map.json"))) == "Ember Loop")
        #expect(p.data(MapWad.signaturesEntry) == nil, "an edit takes the signatures off")
        #expect(m.setDetail(.name, to: "Ember Loop") == nil, "the same name again changes nothing")
        p.undo.undo()
        #expect(MapDetails.read(.name, try #require(p.json("map.json"))) == "Test Check")
        #expect(p.data(MapWad.signaturesEntry) != nil, "undo puts them back")
        #expect(m.setDetail(.version, to: "2") == "2")
        #expect(MapDetails.read(.version, try #require(p.json("map.json"))) == "2")

        let readOnly = MapProject(source: .builtIn(pack: "test"), files: files)
        #expect(CheckModel(project: readOnly).setDetail(.name, to: "Other") == nil)
    }

    /// The author's key stays when the author's name changes.
    @Test func renamingTheAuthorKeepsTheirKey() throws {
        let map: JSONValue = .object(["name": .string("M"), "author": .object(["name": .string("Ash"), "key": .string("ab")])])
        guard case .object(let o) = MapDetails.setting(.author, to: "Cinder", in: map), case .object(let a)? = o["author"] else {
            Issue.record("author is an object"); return
        }
        #expect(a["name"] == .string("Cinder"))
        #expect(a["key"] == .string("ab"))
    }
}
