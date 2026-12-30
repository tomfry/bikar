import CryptoKit
import FluidAudio
import Foundation
import Observation
import BikarCore

/// Free, natural voices that run on the phone: Kokoro (82M) through FluidAudio's Core ML pipeline.
/// The models download once from Hugging Face; every line synthesised is cached on disk, so a line
/// is only ever generated once.
@MainActor @Observable
public final class KokoroVoices {
    public static let shared = KokoroVoices()

    public enum State: Equatable {
        case notDownloaded, downloading, ready, failed(String)
    }

    public private(set) var state: State = .notDownloaded
    public private(set) var lastLatencyMs = 0
    @ObservationIgnored private var manager: KokoroAneManager?
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private var inFlight: [String: Task<URL, Error>] = [:]
    @ObservationIgnored private var warmedVoices: Set<String> = []

    private static let readyKey = "bikar.kokoro.ready"
    private static let runtimeKey = "bikar.kokoro.runtime"

    init() {
        folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("KokoroClips", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Downloaded before (FluidAudio keeps the models; if they've gone, preparing fetches them again).
        if UserDefaults.standard.bool(forKey: Self.readyKey) { markDownloaded = true }
    }

    /// Models were fetched before; loading them is quick and needs no network.
    public private(set) var markDownloaded = false
    public var isReady: Bool { state == .ready }

    /// Where FluidAudio keeps its models: Application Support/fluidaudio/Models (iOS is case-sensitive).
    static var modelsRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        for name in ["fluidaudio", "FluidAudio"] {
            let url = base.appendingPathComponent(name, isDirectory: true).appendingPathComponent("Models", isDirectory: true)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return base.appendingPathComponent("fluidaudio", isDirectory: true).appendingPathComponent("Models", isDirectory: true)
    }

    static var modelsOnDisk: Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: modelsRoot.path))?.contains { $0.lowercased().contains("kokoro") } ?? false
    }

    /// Size of the downloaded models on disk, in MB.
    public static var modelsMB: Double {
        guard let e = FileManager.default.enumerator(at: modelsRoot, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total = 0
        for case let url as URL in e {
            if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize { total += size }
        }
        return Double(total) / 1_048_576
    }

    /// Downloads (first time) and loads the models. Tries the newer v3 runtime first, then the legacy one.
    public func prepare(preloading bots: [BotProfile] = BotProfile.roster) async {
        guard state != .downloading, state != .ready else { return }
        state = .downloading
        let generation = loads
        let voices = Set(bots.map(\.kokoroVoice))
        let preferred = UserDefaults.standard.string(forKey: Self.runtimeKey)
        let order: [KokoroAneVersion] = preferred == "legacy" ? [.legacy, .v3] : [.v3, .legacy]
        var lastError = tr("Couldn't load the voices.")
        for version in order {
            let m = KokoroAneManager(variant: .english, version: version)
            do {
                try await m.initialize(preloadVoices: voices)
                // The ride ended while they loaded (`unload`): let them go again.
                guard generation == loads else {
                    await m.cleanup()
                    return
                }
                manager = m
                warmedVoices = voices
                state = .ready
                markDownloaded = true
                UserDefaults.standard.set(true, forKey: Self.readyKey)
                UserDefaults.standard.set(version == .legacy ? "legacy" : "v3", forKey: Self.runtimeKey)
                return
            } catch {
                lastError = tr("Couldn't load the voices: \(String(describing: error))", comment: "Settings › Rider voices: %@ is the technical reason (in English).")
            }
            guard generation == loads else { return }
        }
        state = .failed(lastError)
    }

    /// Loads the voice packs for today's riders so their first line doesn't wait.
    func warm(_ bots: [BotProfile]) async {
        guard state == .ready, let manager else { return }
        for bot in bots where !warmedVoices.contains(bot.kokoroVoice) {
            warmedVoices.insert(bot.kokoroVoice)
            _ = try? await manager.synthesize(text: "Ready.", voice: bot.kokoroVoice, speed: bot.kokoroSpeed)
        }
    }

    /// A WAV file for this line in this rider's voice: from the cache, or generated now.
    func clip(_ text: String, bot: BotProfile) async throws -> URL {
        guard let manager, state == .ready else { throw KokoroError.notReady }
        let key = Self.key(text, bot)
        let file = folder.appendingPathComponent(key + ".wav")
        if FileManager.default.fileExists(atPath: file.path) {
            // Used now, so it's among the last to be trimmed.
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
            return file
        }
        if let running = inFlight[key] { return try await running.value }
        let voice = bot.kokoroVoice, speed = bot.kokoroSpeed
        let task = Task<URL, Error> {
            let t0 = Date()
            let data = try await manager.synthesize(text: text, voice: voice, speed: speed)
            try data.write(to: file, options: .atomic)
            self.lastLatencyMs = Int(Date().timeIntervalSince(t0) * 1000)
            return file
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        return try await task.value
    }

    private static func key(_ text: String, _ bot: BotProfile) -> String {
        let digest = SHA256.hash(data: Data("\(bot.kokoroVoice)|\(bot.kokoroSpeed)|\(text)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined().prefix(32).description
    }

    public var cacheMB: Double {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0.0) { $0 + Double((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) } / 1_048_576
    }

    /// The most the kept lines take up: about 500 of them. Most lines are written for the moment and never said again.
    nonisolated static let mostKept = 100 * 1_048_576

    /// Deletes the lines unused for longest until the rest take up no more than `bytes`.
    nonisolated static func trim(_ folder: URL, to bytes: Int) {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
        let clips = files.compactMap { url -> (url: URL, size: Int, used: Date)? in
            guard let v = try? url.resourceValues(forKeys: keys), let size = v.fileSize else { return nil }
            return (url, size, v.contentModificationDate ?? .distantPast)
        }
        var total = 0
        for clip in clips.sorted(by: { $0.used > $1.used }) {
            total += clip.size
            if total > bytes { try? FileManager.default.removeItem(at: clip.url) }
        }
    }

    public func clearCache() {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// Bumped by `unload`, so a load still under way when a ride ends lets its models go when it finishes.
    @ObservationIgnored private var loads = 0

    /// Lets the loaded models go when a ride ends (they take a few hundred MB). They stay downloaded
    /// (`markDownloaded`), so the next voiced ride loads them again without the network.
    func unload() async {
        loads += 1
        let m = manager
        manager = nil
        warmedVoices = []
        for t in inFlight.values { t.cancel() }
        inFlight = [:]
        if state == .ready || state == .downloading { state = .notDownloaded }
        await m?.cleanup()
        let folder = folder
        await Task.detached(priority: .utility) { Self.trim(folder, to: Self.mostKept) }.value
    }

    /// Deletes the downloaded models (they download again next time).
    public func removeModels() async {
        await manager?.cleanup()
        manager = nil
        try? FileManager.default.removeItem(at: Self.modelsRoot)
        UserDefaults.standard.removeObject(forKey: Self.readyKey)
        markDownloaded = false
        state = .notDownloaded
    }

    enum KokoroError: Error { case notReady }
}
