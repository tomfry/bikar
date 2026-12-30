import Foundation

/// What the app leaves in its temporary folder and its caches: clones of maps moved to the Trash (kept so Undo can put them back), maps
/// packed to share, maps being made, and the Look page's copies of armour being dressed. They're wanted only while the app runs, and a crash or a quit leaves them, so
/// old ones go when it next opens.
enum Leftovers {
    /// Another copy of the app may be running: nothing newer than this is touched.
    static let age: TimeInterval = 86_400
    static let deleted = "Recently Deleted"
    static let armour = "LookArmour"

    static func clear(_ dir: URL = FileManager.default.temporaryDirectory, caches: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
                      now: Date = Date()) {
        let fm = FileManager.default
        func inside(_ folder: URL) -> [URL] { (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.attributeModificationDateKey])) ?? [] }
        let ours = inside(dir.appendingPathComponent(deleted)) + inside(dir).filter {
            $0.lastPathComponent.hasPrefix("share-") || $0.lastPathComponent.hasPrefix("New Map ")
        } + (caches.map { inside($0.appendingPathComponent(armour)) } ?? [])
        for url in ours {
            // When it was put here: a clone keeps the dates of what it's a clone of.
            guard let put = (try? url.resourceValues(forKeys: [.attributeModificationDateKey]))?.attributeModificationDate,
                  now.timeIntervalSince(put) > age else { continue }
            try? fm.removeItem(at: url)
        }
    }
}
