import Foundation
import BikarCore

/// Reading and writing what the server keeps, in its folder. Files are written one after another on a queue of their own, so
/// the window never waits for a disk, and the last one asked for is the one that stays.
enum ServerFiles {
    private static let queue = DispatchQueue(label: "bikar.server.files", qos: .utility)

    /// A test run has a folder of its own, so it never reads or writes a server's.
    static let directory: URL = {
        let env = ProcessInfo.processInfo.environment
        let testing = ["XCTestConfigurationFilePath", "XCTestBundlePath", "XCTestSessionIdentifier"].contains { env[$0] != nil }
        let base = testing ? FileManager.default.temporaryDirectory.appendingPathComponent("bikar-server-tests-\(ProcessInfo.processInfo.processIdentifier)")
            : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("BikarMonitor")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// What went wrong reading the files, in words, for the log: said once (`problems()`).
    private static let found = LockedBox<[String]>([])

    static func problems() -> [String] {
        found.withLock { list in
            defer { list = [] }
            return list
        }
    }

    /// A file's value, or nil if there's no such file. One that's there and doesn't read is moved aside, beside where it
    /// was, rather than written over by the empty one that takes its place: a year of lap records may be in it.
    static func load<T: Decodable>(_ type: T.Type, _ name: String, in dir: URL = directory) -> T? {
        let file = dir.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        do { return try JSONDecoder().decode(T.self, from: Data(contentsOf: file)) } catch {
            let aside = dir.appendingPathComponent("\(name).unreadable-\(asideStamp())")
            let moved = (try? FileManager.default.moveItem(at: file, to: aside)) != nil
            found.withLock {
                $0.append(moved ? "\(name) couldn't be read. It's kept as \(aside.lastPathComponent), and a new one started."
                          : "\(name) couldn't be read or moved aside: a new one takes its place.")
            }
            return nil
        }
    }

    /// `done` (on the queue) says whether it was written.
    static func save<T: Encodable & Sendable>(_ value: T, _ name: String, in dir: URL = directory, done: (@Sendable (Bool) -> Void)? = nil) {
        queue.async {
            let saved = (try? JSONEncoder().encode(value).write(to: dir.appendingPathComponent(name), options: .atomic)) != nil
            done?(saved)
        }
    }

    /// Waits for everything asked for so far to be on disk (on quitting).
    static func finish() { queue.sync {} }
}
