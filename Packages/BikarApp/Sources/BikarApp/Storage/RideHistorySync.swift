import Foundation

// Ride history on every device you ride on, through iCloud Drive.
//
// XP, records and badges already sync through iCloud's key-value store (ProgressSync.swift). A ride and its
// per-second samples are far too big for the store's 1 MB, so rides go into the app's iCloud container instead,
// as `Rides/<id>.json` and `Rides/<id>.samples.json`. The folder is outside Documents, so it doesn't show in the
// Files app.
//
// - A ride saved on this device is copied up. The first time a device connects, it copies up every ride it has
//   that the container doesn't, unless another device deleted it.
// - A ride in the container that this device doesn't have is downloaded and added to its history. It's history
//   only: the XP and records it earned already arrived through ProgressSync, so nothing is scored twice.
// - Deleting a ride removes its files and leaves `Rides/<id>.deleted`, so the other devices delete it too and
//   nobody copies it up again.
// - A record that changes later (a Strava upload adds its activity id) is copied up again, and the other
//   devices take the newer copy.
//
// Without an iCloud account, or in a build without the iCloud container entitlement, none of this runs and
// rides stay on the device.

/// Where synced rides are kept: the iCloud container in the app, a plain folder in tests.
@MainActor protocol RideCloud: AnyObject {
    /// False until the first listing has arrived. Nothing is copied up before then, so a ride another device
    /// deleted can't come back.
    var isReady: Bool { get }
    /// Every file there now, downloaded or not, with when its contents last changed.
    func files() -> [String: Date]
    /// The file's contents, or nil if it isn't downloaded yet (asking for it starts the download).
    func read(_ name: String) -> Data?
    func write(_ data: Data, _ name: String)
    func remove(_ name: String)
    /// Calls back when the listing arrives or changes.
    func observe(_ onChange: @escaping @MainActor () -> Void)
}

/// Keeps `RideHistory` and a `RideCloud` in step.
@MainActor final class RideSync {
    private let cloud: RideCloud
    private weak var history: RideHistory?
    private var pushedAll = false
    private let defaults: UserDefaults
    /// Rides deleted before the container was ready. Their markers are written once it is, so a ride deleted
    /// offline doesn't come back from another device.
    private static let pendingKey = "bikar.rides.pendingDeletes"
    /// Rides saved or changed before the container was ready, written once it is.
    private static let pendingUploadsKey = "bikar.rides.pendingUploads"
    /// When each record file was last read, so a listing change only reads the files that changed. Kept across
    /// launches, so a change made on another device while this one was closed (a Strava upload) is still read.
    private static let seenKey = "bikar.rides.seen"
    private var seen: [String: Date] = [:]

    init(cloud: RideCloud, defaults: UserDefaults = .standard) {
        self.cloud = cloud
        self.defaults = defaults
        let stored = defaults.dictionary(forKey: Self.seenKey) as? [String: Double] ?? [:]
        seen = stored.mapValues { Date(timeIntervalSince1970: $0) }
    }

    private var pending: [String] {
        get { defaults.stringArray(forKey: Self.pendingKey) ?? [] }
        set { defaults.set(newValue, forKey: Self.pendingKey) }
    }

    private var pendingUploads: [String] {
        get { defaults.stringArray(forKey: Self.pendingUploadsKey) ?? [] }
        set { defaults.set(newValue, forKey: Self.pendingUploadsKey) }
    }

    func start(_ history: RideHistory) {
        self.history = history
        cloud.observe { [weak self] in self?.refresh() }
        refresh()
    }

    /// A ride was saved or changed on this device.
    func upload(_ id: UUID) {
        guard cloud.isReady else {
            if !pendingUploads.contains(id.uuidString) { pendingUploads.append(id.uuidString) }
            return
        }
        guard let history else { return }
        guard cloud.files()[Name.deleted(id)] == nil else { return }
        let local = history.localFiles(id)
        if let record = local.record { cloud.write(record, Name.record(id)) }
        if let samples = local.samples { cloud.write(samples, Name.samples(id)) }
    }

    /// A ride was deleted on this device.
    func deleted(_ id: UUID) {
        guard cloud.isReady else {
            if !pending.contains(id.uuidString) { pending.append(id.uuidString) }
            return
        }
        cloud.remove(Name.record(id))
        cloud.remove(Name.samples(id))
        cloud.write(Data(), Name.deleted(id))
    }

    /// Brings this device up to date with the container, and the container with this device.
    func refresh() {
        guard cloud.isReady, let history else { return }
        let waiting = pending
        if !waiting.isEmpty {
            pending = []
            for id in waiting.compactMap(UUID.init(uuidString:)) { deleted(id) }
        }
        let files = cloud.files()
        let before = seen
        defer {
            if seen != before {
                // Only files still in the container, so the list doesn't grow with deleted rides.
                defaults.set(seen.filter { files[$0.key] != nil }.mapValues(\.timeIntervalSince1970), forKey: Self.seenKey)
            }
        }

        let waitingUploads = pendingUploads
        if !waitingUploads.isEmpty {
            pendingUploads = []
            for id in waitingUploads.compactMap(UUID.init(uuidString:)) where history.has(id) { upload(id) }
        }

        // Deleted elsewhere.
        for name in files.keys {
            if let id = Name.id(name, suffix: Name.deletedSuffix), history.has(id) { history.removeLocally(id) }
        }

        // New or changed elsewhere.
        for (name, changed) in files {
            guard let id = Name.id(name, suffix: Name.recordSuffix), files[Name.deleted(id)] == nil else { continue }
            if history.has(id) {
                if !history.hasSamples(id), let samples = cloud.read(Name.samples(id)) { history.receiveSamples(samples, for: id) }
                guard let last = seen[name], changed > last else { seen[name] = changed; continue }
            }
            guard let data = cloud.read(name), let record = try? JSONDecoder().decode(RideRecord.self, from: data) else { continue }
            seen[name] = changed
            history.receive(record, samples: cloud.read(Name.samples(id)))
        }

        // Rides this device has that the container doesn't: once, when it first connects.
        if !pushedAll {
            pushedAll = true
            for ride in history.rides where files[Name.record(ride.id)] == nil && files[Name.deleted(ride.id)] == nil {
                upload(ride.id)
            }
        }
    }

    enum Name {
        static let recordSuffix = ".json"
        static let samplesSuffix = ".samples.json"
        static let deletedSuffix = ".deleted"
        static func record(_ id: UUID) -> String { id.uuidString + recordSuffix }
        static func samples(_ id: UUID) -> String { id.uuidString + samplesSuffix }
        static func deleted(_ id: UUID) -> String { id.uuidString + deletedSuffix }

        /// The ride id in a file name with this suffix ("<uuid>.json" for records, not samples).
        static func id(_ name: String, suffix: String) -> UUID? {
            guard name.hasSuffix(suffix) else { return nil }
            if suffix == recordSuffix, name.hasSuffix(samplesSuffix) { return nil }
            return UUID(uuidString: String(name.dropLast(suffix.count)))
        }
    }
}

/// The app's iCloud container, folder `Rides`, watched with a metadata query.
@MainActor final class ICloudRides: RideCloud {
    private var folder: URL?
    private let query = NSMetadataQuery()
    private var items: [String: Item] = [:]
    private var gathered = false
    private var onChange: (@MainActor () -> Void)?
    private var observers: [NSObjectProtocol] = []

    private struct Item {
        var url: URL
        var changed: Date
        var downloaded: Bool
    }

    var isReady: Bool { folder != nil && gathered }

    init() {
        // Apple asks for the container to be looked up off the main thread: the first lookup can take a while.
        Task.detached(priority: .utility) { [weak self] in
            let fm = FileManager.default
            let url = fm.url(forUbiquityContainerIdentifier: nil)?.appendingPathComponent("Rides", isDirectory: true)
            if let url { try? fm.createDirectory(at: url, withIntermediateDirectories: true) }
            await self?.connected(url)
        }
    }

    private func connected(_ url: URL?) {
        guard let url else { return }  // No iCloud account, or no container entitlement.
        folder = url
        query.searchScopes = [NSMetadataQueryUbiquitousDataScope]
        query.predicate = NSPredicate(format: "%K LIKE '*.json' OR %K LIKE '*.deleted'", NSMetadataItemFSNameKey, NSMetadataItemFSNameKey)
        let center = NotificationCenter.default
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            observers.append(center.addObserver(forName: name, object: query, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.gather() }
            })
        }
        query.start()
    }

    private func gather() {
        query.disableUpdates()
        var found: [String: Item] = [:]
        for case let item as NSMetadataItem in query.results {
            guard let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL,
                  url.deletingLastPathComponent().lastPathComponent == "Rides" else { continue }
            let status = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String
            let changed = item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date ?? .distantPast
            found[url.lastPathComponent] = Item(url: url, changed: changed, downloaded: status == NSMetadataUbiquitousItemDownloadingStatusCurrent)
        }
        query.enableUpdates()
        items = found
        gathered = true
        onChange?()
    }

    func files() -> [String: Date] { items.mapValues(\.changed) }

    func read(_ name: String) -> Data? {
        guard let item = items[name] else { return nil }
        guard item.downloaded else {
            try? FileManager.default.startDownloadingUbiquitousItem(at: item.url)
            return nil
        }
        var data: Data?
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: item.url, options: [], error: &error) { data = try? Data(contentsOf: $0) }
        return data
    }

    func write(_ data: Data, _ name: String) {
        guard let folder else { return }
        var error: NSError?
        NSFileCoordinator().coordinate(writingItemAt: folder.appendingPathComponent(name), options: .forReplacing, error: &error) {
            try? data.write(to: $0, options: .atomic)
        }
    }

    func remove(_ name: String) {
        guard let folder else { return }
        var error: NSError?
        NSFileCoordinator().coordinate(writingItemAt: folder.appendingPathComponent(name), options: .forDeleting, error: &error) {
            try? FileManager.default.removeItem(at: $0)
        }
    }

    func observe(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
}
