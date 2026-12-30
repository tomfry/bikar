import Foundation
import BikarCore

/// Writes a secret (a key, an identity) readable by this user only, from the moment it exists: written and then
/// made private, it could be read in between.
func writePrivate(_ data: Data, to url: URL) throws {
    let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString)")
    guard FileManager.default.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    if rename(tmp.path, url.path) != 0 { try? FileManager.default.removeItem(at: tmp); throw CocoaError(.fileWriteUnknown) }
}

/// "2026-12-22-214530" (UTC), for the name of a file kept aside.
func asideStamp(_ date: Date = Date()) -> String {
    let c = Calendar(identifier: .iso8601).dateComponents(in: .gmt, from: date)
    return String(format: "%04d-%02d-%02d-%02d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
}

/// A server's identity (its private key) on disk. The key may be a tally key the gallery names, so a file that's there is
/// never written over with a new one.
enum IdentityFile {
    struct Loaded {
        var identity: Identity
        /// Where a file that wasn't an identity went, if a new identity took its place.
        var setAside: URL?
    }

    struct Failure: Error, CustomStringConvertible { let description: String }

    /// The identity kept in `file`, made the first time.
    /// - One made when less proof of work was asked keeps its key and gets a new nonce (a fraction of a second, once).
    /// - A file that can't be read (its permissions, a failing disk) is left alone, and this throws: the key may be fine.
    /// - A file that reads but isn't an identity is moved aside, beside where it was, and a new identity made.
    static func load(_ file: URL, bits: Int = Identity.powBits) throws -> Loaded {
        var aside: URL?
        do {
            let data = try Data(contentsOf: file)
            if let stored = Identity(exported: data) {
                chmod(file.path, 0o600)
                let id = stored.meetingWork(bits: bits)
                // The key is safe either way: a nonce that isn't saved is found again next time.
                if id.nonce != stored.nonce { try? writePrivate(id.exported, to: file) }
                return Loaded(identity: id)
            }
            let to = file.deletingLastPathComponent().appendingPathComponent("\(file.lastPathComponent).unreadable-\(asideStamp())")
            do { try FileManager.default.moveItem(at: file, to: to) } catch {
                throw Failure(description: "\(file.path) isn't an identity file and couldn't be moved aside (\(error.localizedDescription)): nothing was changed.")
            }
            aside = to
        } catch let e as CocoaError where e.code == .fileReadNoSuchFile {
            // The first time.
        } catch let e as Failure {
            throw e
        } catch {
            throw Failure(description: "\(file.path) can't be read (\(error.localizedDescription)): it was left as it is, and no new identity was made.")
        }
        let id = Identity.generate(bits: bits)
        do { try writePrivate(id.exported, to: file) } catch {
            throw Failure(description: "A new identity couldn't be saved at \(file.path): is the disk full?")
        }
        return Loaded(identity: id, setAside: aside)
    }
}
