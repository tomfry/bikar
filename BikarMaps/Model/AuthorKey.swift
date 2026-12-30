import CryptoKit
import Foundation
import Security
import BikarCore
import BikarNet

/// Your signing key as a map's author: an Ed25519 key made once and kept in the Keychain, the same kind of key as
/// `bikar map keygen` writes (64 hex characters). Signing a map with it puts its public key in map.json as `author.key`
/// and adds `signatures.json` (AGENTS.md, "Sign it"), so riders see your maps as signed by you. Never the maintainer's
/// key: that stays in the command line tool.
enum AuthorKey {
    /// The Keychain item's account.
    static let account = "map-author.key"

    /// What's known of your key: it's here, there isn't one, or there may be one that can't be read just now (the
    /// Keychain is locked, or it was told not to let this app in).
    enum State {
        case key(Identity)
        case none
        case refused(String)

        var identity: Identity? { if case .key(let id) = self { id } else { nil } }
        var problem: String? { if case .refused(let why) = self { why } else { nil } }
    }

    static func state(_ account: String = AuthorKey.account) -> State {
        do {
            guard let hex = try SecretStore.read(account) else { return .none }
            guard let id = identity(hex: hex) else { return .refused("What's kept as your key isn't one.") }
            return .key(id)
        } catch {
            return .refused("\(error)")
        }
    }

    /// Your key, if you've made or imported one and it can be read.
    static func load() -> Identity? { state().identity }

    /// Makes your key and keeps it in the Keychain, or returns the one you have. Throws, and changes nothing, unless
    /// it's sure there's none: a key made over one that can't be read would lose it.
    @discardableResult
    static func make(_ account: String = AuthorKey.account) throws -> Identity {
        switch state(account) {
        case .key(let have): return have
        case .refused(let why): throw MapWadError("Your key couldn't be read, so a new one wasn't made in its place. \(why)")
        case .none: break
        }
        let key = Curve25519.Signing.PrivateKey()
        try SecretStore.add(key.rawRepresentation.hex, account)
        changed()
        return Identity(privateKey: key, nonce: 0)
    }

    /// Keeps a key from a `bikar map keygen` file (64 hex characters) in place of yours.
    @discardableResult
    static func importKey(_ text: String) throws -> Identity {
        let hex = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let id = identity(hex: hex) else {
            throw MapWadError("That isn't a key file: it should hold 64 hex characters, as `bikar map keygen` writes.")
        }
        try SecretStore.set(hex, account)
        changed()
        return id
    }

    /// The key as a key file's text (64 hex characters and a line feed), for `bikar map sign --key`.
    static func exportText() -> String? { load().map { $0.privateKey.rawRepresentation.hex + "\n" } }

    /// Forgets your key. Maps you signed with it stay signed, but you can't sign new versions of them as the same
    /// author unless you import it again.
    static func delete() {
        try? SecretStore.set(nil, account)
        changed()
    }

    /// Where your key is kept (Settings says).
    static var whereKept: SecretStore.Place { SecretStore.place(of: account) }

    /// The author's name from Settings ("" if you haven't given one).
    static var authorName: String { StudioSettings.savedAuthorName }

    /// `wad` signed by `identity` as its author, as `bikar map sign` does: map.json's `author.key` set to the key (a new
    /// ID if it named another, and the author's name filled in if it had none), then the signature over it.
    static func signed(_ wad: MapWad, by identity: Identity) throws -> MapWad {
        var out = wad
        guard let data = wad.files[MapWad.mapEntry], case .object(var o) = try JSONValue.parse(data) else {
            throw MapWadError("map.json isn't readable, so the map can't be signed")
        }
        var a: [String: JSONValue] = [:]
        if case .object(let had)? = o["author"] { a = had }
        if a["key"] != .string(identity.publicKey.hex) || a["name"] == nil {
            a["key"] = .string(identity.publicKey.hex)
            if a["name"] == nil || a["name"] == .string("") { a["name"] = .string(StudioSettings.authorName) }
            o["author"] = .object(a)
            out = out.replacing(MapWad.mapEntry, with: JSONValue.object(o).prettyData)
        }
        return out.countersigned(by: identity)
    }

    /// Posted when the key is made, imported or deleted (Settings and Ride & Race show it).
    static let didChange = Notification.Name("BikarMaps.AuthorKey.didChange")

    private static func changed() { NotificationCenter.default.post(name: didChange, object: nil) }

    private static func identity(hex: String) -> Identity? {
        guard hex.count == 64, let d = Data(hex: hex), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: d) else { return nil }
        return Identity(privateKey: key, nonce: 0)
    }
}

/// Where the app keeps a secret (your signing key): the Keychain, or, where the Keychain won't serve this build (an app
/// signed to run on this Mac without a developer team has no Keychain of its own), a file only you can read in the app's
/// own private folder. A key kept in the file moves into the Keychain as soon as a build can use it.
enum SecretStore {
    enum Place: Equatable {
        case keychain
        case privateFile(URL)
        case nowhere
    }

    /// The secret, or nil if there's none (or it can't be read: `read` tells which).
    static func get(_ account: String) -> String? { try? read(account) }

    /// The secret, or nil if there's none. Throws if there may be one that can't be read.
    static func read(_ account: String) throws -> String? {
        let refused: Error?
        do {
            if let v = try KeychainStore.read(account) { return v }
            refused = nil
        } catch {
            refused = error
        }
        guard FileManager.default.fileExists(atPath: file(account).path) else {
            if let refused { throw refused }
            return nil
        }
        let v = String(decoding: try Data(contentsOf: file(account)), as: UTF8.self)
        // Into the Keychain, if it'll have it now (and there's nothing there that couldn't be read).
        if refused == nil, (try? KeychainStore.add(v, account)) != nil { try? FileManager.default.removeItem(at: file(account)) }
        return v
    }

    /// Keeps a new secret, never in place of one that's there.
    static func add(_ value: String, _ account: String) throws {
        do {
            try KeychainStore.add(value, account)
        } catch let failure as KeychainStore.Failure where failure.status == errSecMissingEntitlement {
            try keepInFile(value, account)
        }
    }

    /// Keeps a secret in place of any that's there (nil: forgets it).
    static func set(_ value: String?, _ account: String) throws {
        guard let value else {
            try? KeychainStore.set(nil, account)
            try? FileManager.default.removeItem(at: file(account))
            return
        }
        do {
            try KeychainStore.set(value, account)
            try? FileManager.default.removeItem(at: file(account))
        } catch let failure as KeychainStore.Failure where failure.status == errSecMissingEntitlement {
            try keepInFile(value, account)
        }
    }

    private static func keepInFile(_ value: String, _ account: String) throws {
        let url = file(account)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        // Only you can read it, from the moment it exists.
        if !FileManager.default.createFile(atPath: url.path, contents: Data(value.utf8), attributes: [.posixPermissions: 0o600]) {
            throw MapWadError("Your key couldn't be kept: the app's private folder couldn't be written")
        }
    }

    static func place(of account: String) -> Place {
        if (try? KeychainStore.read(account)) != nil { return .keychain }
        if FileManager.default.fileExists(atPath: file(account).path) { return .privateFile(file(account)) }
        return .nowhere
    }

    /// The file, in the app's own Application Support (inside its sandbox container).
    static func file(_ account: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Bikar Maps/Keys", isDirectory: true).appendingPathComponent(account)
    }
}

/// The app's own Keychain items (its signing key). Bikar Maps is signed to run on this Mac without a team, so where the
/// Keychain that needs one (the data protection keychain) refuses it, the login keychain keeps them.
enum KeychainStore {
    static let service = (Bundle.main.bundleIdentifier ?? "org.bikar.maps") + ".keys"

    struct Failure: Error, CustomStringConvertible {
        let status: OSStatus
        var description: String {
            let why = SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
            return "The Keychain refused: \(why)"
        }
    }

    /// The Keychain's own calls, so a test can stand in for a Keychain that refuses.
    struct Calls: Sendable {
        var copy: @Sendable (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = { SecItemCopyMatching($0, $1) }
        var add: @Sendable (CFDictionary) -> OSStatus = { SecItemAdd($0, nil) }
        var update: @Sendable (CFDictionary, CFDictionary) -> OSStatus = { SecItemUpdate($0, $1) }
        var delete: @Sendable (CFDictionary) -> OSStatus = { SecItemDelete($0) }
    }
    @TaskLocal static var calls = Calls()

    /// An item's text, or nil if there's no such item. Throws if a Keychain wouldn't say (it's locked, or refused):
    /// there may be one.
    static func read(_ account: String) throws -> String? {
        var refused: OSStatus?
        for modern in [true, false] {
            var q = base(account, modern: modern)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: AnyObject?
            let status = calls.copy(q as CFDictionary, &out)
            switch status {
            case errSecSuccess:
                if let d = out as? Data, let v = String(data: d, encoding: .utf8) { return v }
                refused = errSecDecode
            case errSecItemNotFound: continue
            // A build without a team can't use this Keychain at all, so it's kept nothing there (`SecretStore`'s file).
            case errSecMissingEntitlement: continue
            default: refused = status
            }
        }
        if let refused { throw Failure(status: refused) }
        return nil
    }

    /// Adds a new item: refused if there's one already (`errSecDuplicateItem`), which is left as it is.
    static func add(_ value: String, _ account: String) throws {
        var last: OSStatus = errSecSuccess
        for modern in [true, false] {
            last = calls.add(adding(Data(value.utf8), account, modern: modern))
            if last == errSecSuccess { return }
            if last == errSecDuplicateItem { break }
        }
        throw Failure(status: last)
    }

    private static func adding(_ data: Data, _ account: String, modern: Bool) -> CFDictionary {
        var q = base(account, modern: modern)
        q[kSecValueData as String] = data
        q[kSecAttrLabel as String] = "Bikar Maps author key"
        if modern { q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock }
        return q as CFDictionary
    }

    /// Sets (or with nil removes) an item.
    static func set(_ value: String?, _ account: String) throws {
        guard let value, let data = value.data(using: .utf8) else {
            for modern in [true, false] { _ = calls.delete(base(account, modern: modern) as CFDictionary) }
            return
        }
        var last: OSStatus = errSecSuccess
        for modern in [true, false] {
            let q = base(account, modern: modern)
            let attrs: [String: Any] = [kSecValueData as String: data]
            var status = calls.update(q as CFDictionary, attrs as CFDictionary)
            if status == errSecItemNotFound {
                status = calls.add(adding(data, account, modern: modern))
            }
            if status == errSecSuccess {
                // Only one copy: drop the other keychain's, if an older run left one there.
                _ = calls.delete(base(account, modern: !modern) as CFDictionary)
                return
            }
            last = status
        }
        throw Failure(status: last)
    }

    private static func base(_ account: String, modern: Bool) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account,
         kSecUseDataProtectionKeychain as String: modern]
    }
}
