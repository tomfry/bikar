import CryptoKit
import Foundation
import BikarCore

/// The private keys people sign with (the maintainers', a map author's): 64 hex characters in a file only this user can read.
enum KeyFile {
    /// Makes a key at `file`. One that's there already is replaced only if `replacing`, and is kept beside the new one: a lost
    /// key can't be made again.
    static func make(at file: URL, replacing: Bool) throws -> (key: Curve25519.Signing.PrivateKey, kept: URL?) {
        var kept: URL?
        if FileManager.default.fileExists(atPath: file.path) {
            guard replacing else { throw ToolFailure("\(file.path) already exists (use --force to replace it)") }
            let old = file.deletingLastPathComponent().appendingPathComponent("\(file.lastPathComponent).old-\(asideStamp())")
            // Copied, then replaced in one step, so there's a key at `file` all along.
            try writePrivate(Data(contentsOf: file), to: old)
            kept = old
        }
        let key = Curve25519.Signing.PrivateKey()
        try writePrivate(Data(key.rawRepresentation.hex.utf8), to: file)
        return (key, kept)
    }
}
