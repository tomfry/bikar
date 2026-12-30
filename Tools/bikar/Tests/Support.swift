import CryptoKit
import Foundation
import Testing
import BikarCore

/// A folder of the test's own, gone when it's done with.
final class TemporaryFolder {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-tools-\(UUID().uuidString)", isDirectory: true)
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
    func file(_ name: String) -> URL { url.appendingPathComponent(name) }
    var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted() }
}

/// A key made for the test, with no proof of work.
func throwawayKey() -> Identity { Identity(privateKey: Curve25519.Signing.PrivateKey(), nonce: 0) }

func mode(_ file: URL) throws -> Int {
    try #require(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int)
}
