import Foundation
import Testing
import BikarCore

struct OptionsTests {
    @Test func readsWhatItKnows() throws {
        let o = try Options(["verify", "--network", "test", "--port", "6881", "--sign", "--seed", "127.0.0.1:9000"],
                            values: ["--network", "--port", "--seed"], flags: ["--sign"], positional: 1)
        #expect(o.positional == ["verify"] && o.has("--sign"))
        #expect(try o.network() == BikarNetwork.test)
        #expect(try o.whole("--port", in: 0...65_535) == 6881)
        #expect(try o.seeds().count == 1)
        #expect(try Options([]).network() == BikarNetwork.main)
    }

    /// Each of these stops the command, rather than being ignored or read as something else.
    @Test(arguments: [["--netwrok", "test"], ["--port"], ["--port", "--no-ledger"], ["--port", "1", "--port", "2"], ["stray"], ["-x"]])
    func refusesTheRest(_ args: [String]) {
        #expect(throws: ToolFailure.self) { try Options(args, values: ["--network", "--port"], flags: ["--no-ledger"]) }
    }

    @Test func refusesValuesThatArent() throws {
        let o = try Options(["--network", "tset", "--port", "70000", "--links", "many", "--seed", "nowhere"], values: ["--network", "--port", "--links", "--seed"])
        #expect(throws: ToolFailure.self) { try o.network() }
        #expect(throws: ToolFailure.self) { try o.whole("--port", in: 0...65_535) }
        #expect(throws: ToolFailure.self) { try o.number("--links") }
        #expect(throws: ToolFailure.self) { try o.seeds() }
    }
}

/// `bikar hide`: the list every phone trusts.
struct HideCommandTests {
    private let rider = String(repeating: "ab", count: 32), map = String(repeating: "cd", count: 32)

    @Test func eachChangeIsTheNextVersionSigned() throws {
        let t = try TemporaryFolder(), file = t.file("hidelist.json"), key = throwawayKey()
        let trusted = [key.publicKey.hex]
        let one = try HideRequest(["--key", rider.uppercased(), "--name", "Rude Name", "--bar"]).add(to: file, by: key).list
        #expect(one.version == 1 && one.isValid(trusting: trusted))
        #expect(one.entries.first?.key == rider, "kept in lower case, as keys are compared")
        #expect(one.entries.first?.action == .bar)
        #expect(one.entries.first?.nameHash == ModerationBook.nameHash("Rude Name"))

        let two = try HideRequest(["--map", map]).add(to: file, by: key).list
        #expect(two.version == 2 && two.isValid(trusting: trusted) && two.mapsAreSigned)
        #expect(two.entries.count == 1 && two.hiddenMaps == [map], "the rider's still on it")

        let kept = try #require(JSONWire.decode(HideList.self, Data(contentsOf: file)))
        var book = ModerationBook()
        let byAStranger = book.adopt(kept, trusting: [throwawayKey().publicKey.hex]), byItsKey = book.adopt(kept, trusting: trusted)
        #expect(!byAStranger && byItsKey, "only the key that signed it makes it count")
        #expect(book.isBarred(key: rider))
    }

    @Test func aMisspeltOptionSignsNothing() {
        for args in [["--key", rider, "--baar"], ["--key", rider, "--name", "--bar"], ["--key", "ab"], ["--map", "ab"], ["--map", map, "--bar"], []] {
            #expect(throws: ToolFailure.self, "\(args)") { try HideRequest(args) }
        }
    }

    @Test func anUnreadableListIsLeftAlone() throws {
        let t = try TemporaryFolder(), file = t.file("hidelist.json")
        try Data("{".utf8).write(to: file)
        #expect(throws: ToolFailure.self) { try HideRequest(["--key", rider]).add(to: file, by: throwawayKey()) }
        #expect(try Data(contentsOf: file) == Data("{".utf8))
    }
}

/// `bikar gallery publish`: the index the app's gallery reads.
struct GalleryPublishTests {
    private func save(_ change: (inout [String: JSONValue]) -> Void = { _ in }, to file: URL) throws {
        var doc = MapGallery.emptyDocument()
        change(&doc)
        try gallerySave(doc, to: file)
    }

    @Test func eachPublishIsTheNextSerialSigned() throws {
        let t = try TemporaryFolder(), file = t.file("gallery.json"), key = throwawayKey(), curator = throwawayKey()
        try save({ $0["curators"] = .array([MapGallery.Curator.signed(key: curator.publicKey.hex, name: "Ash", by: key).json]) }, to: file)
        #expect(try galleryPublish(file, signer: key) == 0)
        #expect(try galleryPublish(file, signer: key) == 0)
        let data = try Data(contentsOf: file)
        let g = try MapGallery.read(data, trusting: [key.publicKey.hex])
        #expect(g.serial == 2 && g.curators.map(\.name) == ["Ash"] && g.problems.isEmpty)
        #expect(throws: (any Error).self) { try MapGallery.read(data, trusting: [curator.publicKey.hex]) }
    }

    /// A curator another key vouched for stops it, with the file as it was.
    @Test func aStrangersCuratorStopsIt() throws {
        let t = try TemporaryFolder(), file = t.file("gallery.json"), curator = throwawayKey()
        try save({ $0["curators"] = .array([MapGallery.Curator.signed(key: curator.publicKey.hex, name: "Mallory", by: throwawayKey()).json]) }, to: file)
        let before = try Data(contentsOf: file)
        #expect(try galleryPublish(file, signer: throwawayKey()) == 1)
        #expect(try Data(contentsOf: file) == before)
    }

    @Test func somethingElsesFileIsntAGallery() throws {
        let t = try TemporaryFolder(), file = t.file("status.json")
        try Data(#"{"format": "bikar-status"}"#.utf8).write(to: file)
        #expect(throws: (any Error).self) { try galleryPublish(file, signer: throwawayKey()) }
    }
}

/// Changing one part of the live status file, with the rest left as its author wrote it.
struct JSONEditTests {
    private let text = """
    {
      "format": "bikar-status",
      "note": "a \\"quoted\\" } brace",   \n  "network": { "minimum": "1.0" },
      "maps": []
    }

    """

    private func object(_ s: String) throws -> NSDictionary { try #require(try JSONSerialization.jsonObject(with: Data(s.utf8)) as? NSDictionary) }

    @Test func aPartIsReplacedWhereItIs() throws {
        let out = try JSONEdit.setting(["maps"], to: Data(#"[{"id":"a","url":"https://x/y"}]"#.utf8), in: text)
        #expect(out == text.replacingOccurrences(of: #""maps": []"#, with: #""maps": [{ "id": "a", "url": "https://x/y" }]"#))
        #expect(try JSONEdit.array(at: ["maps"], in: out)?.first?["id"] as? String == "a")
    }

    @Test func aMissingPartIsAddedWithItsParents() throws {
        let start = try JSONEdit.setting(["network", "start"], to: Data(#"{"version":3}"#.utf8), in: text)
        #expect(try JSONEdit.value(at: ["network", "start", "version"], in: start) == "3")
        #expect(try JSONEdit.value(at: ["network", "minimum"], in: start) == "1.0")
        let deep = try JSONEdit.setting(["a", "b"], to: Data("[1,2]".utf8), in: text)
        let expected = try object(text).mutableCopy() as! NSMutableDictionary
        expected["a"] = ["b": [1, 2]]
        #expect(try object(deep) == expected)
        #expect(deep.hasPrefix(String(text.prefix(60))), "what was there keeps its layout")
        #expect(try object(try JSONEdit.setting(["a"], to: Data("1".utf8), in: "{}")) == ["a": 1])
    }

    @Test func whatIsntAnObjectIsRefused() {
        for bad in ["", "[]", "{", #"{"a": 1} x"#, #"{"a" 1}"#] {
            #expect(throws: JSONEdit.Failure.self, "\(bad)") { try JSONEdit.setting(["a"], to: Data("1".utf8), in: bad) }
        }
    }
}
