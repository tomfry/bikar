import XCTest
@testable import BikarCore

/// What runs a `node` card (`PeerCard.node`, 2.7), so Bikar Server can count the network's servers and relays: the
/// field when it's there, the default name a node came with when it isn't, and nothing for riders.
final class NodeKindTests: XCTestCase {
    private func node(_ name: String, _ kind: String? = nil) -> PeerCard {
        var c = PeerCard.observer(name: name, network: BikarNetwork.main, pow: 1)
        c.role = .node
        c.node = kind
        return c
    }

    func testANodeSaysWhatRunsIt() throws {
        XCTAssertEqual(node("Ash's Mac", "server").nodeKind, "server")
        XCTAssertEqual(node("Example Relay", "relay").nodeKind, "relay", "a renamed relay")
        XCTAssertEqual(node("Bikar node 3F2A", "tool").nodeKind, "tool")
        // Before 2.7: by the default names.
        XCTAssertEqual(node("Bikar relay 3F2A").nodeKind, "relay")
        XCTAssertEqual(node("Bikar Server 3F2A").nodeKind, "server")
        XCTAssertNil(node("Somebody's node").nodeKind)
        // Riders and watchers aren't nodes, whatever their names.
        XCTAssertNil(PeerCard.observer(name: "Bikar Server", network: BikarNetwork.main, pow: 1).nodeKind)
        // It travels, and older readers don't mind it.
        let read = try XCTUnwrap(JSONWire.decode(PeerCard.self, JSONWire.encode(node("Ash's Mac", "server"))))
        XCTAssertEqual(read.node, "server")
        XCTAssertTrue(read.isPlausible)
        XCTAssertFalse(node("x", String(repeating: "y", count: 17)).isPlausible, "a short word")
    }
}
