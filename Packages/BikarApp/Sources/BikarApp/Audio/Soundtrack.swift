import AVFoundation
import BikarCore
#if canImport(UIKit)
import UIKit
#endif

/// Plays the generated synthwave soundtrack and follows the ride: how hard you're working
/// sets which instruments play, and your cadence sets the tempo.
@MainActor
public final class Soundtrack {
    private let engine = AVAudioEngine()
    private let reverb = AVAudioUnitReverb()
    private var source: AVAudioSourceNode?
    private var core: SynthCore?
    private var observers: [NSObjectProtocol] = []
    private var lastBPM = 100.0
    private(set) var isPlaying = false
    /// Soundtracks playing right now, across instances: the shared audio session is released only when the last
    /// one stops, so stopping one tune and starting the next (NEW TUNE) doesn't cut the new one off.
    private static var playing = 0
    /// A soundtrack is playing, so the audio session is its own.
    static var isSounding: Bool { playing > 0 }

    public init() {}

    /// `mood`: a map's theme.json `music` (`SongPlan`).
    public func start(seed: UInt64, volume: Double, music: Bool = true, mood: SongPlan.Mood? = nil) {
        // Testing, muted: nothing starts, not even the crowd.
        guard !isPlaying, !LaunchFlags.mute else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)

        var sampleRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        if sampleRate < 8000 { sampleRate = 48000 }
        let core = SynthCore(sampleRate: sampleRate, seed: seed, mood: mood)
        core.volume.set(volume)
        core.music.set(music ? 1 : 0)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }
        song = (seed, volume, music, mood, sampleRate, format)
        let node = AVAudioSourceNode(format: format, renderBlock: SynthCore.renderBlock(core))
        engine.attach(node)
        engine.attach(reverb)
        reverb.loadFactoryPreset(.largeHall2)
        reverb.wetDryMix = 20
        engine.connect(node, to: reverb, format: format)
        engine.connect(reverb, to: engine.mainMixerNode, format: format)
        self.core = core
        source = node
        do {
            try engine.start()
            isPlaying = true
            Self.playing += 1
        } catch {
            engine.detach(node)
            engine.detach(reverb)
            self.core = nil
            source = nil
            song = nil
            return
        }

        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let ended = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.ended.rawValue
            MainActor.assumeIsolated { if ended { self?.restart() } }
        })
        observers.append(nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restart() }
        })
        #if canImport(UIKit)
        // The system doesn't promise to say when an interruption ends: back in front, the music is too.
        observers.append(nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restart() }
        })
        #endif
    }

    private func restart() {
        guard isPlaying, !engine.isRunning else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        try? engine.start()
    }

    /// Fades out, then releases the audio session so other apps' audio comes back up.
    public func stop() {
        guard isPlaying else { return }
        isPlaying = false
        Self.playing -= 1
        core?.volume.set(0)
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        let engine = self.engine
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            engine.stop()
            guard Soundtrack.playing == 0 else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// 0 = paused, ~0.3 easy, ~0.6 tempo, ~0.85 threshold, 1 = all-out.
    public func update(intensity: Double, cadence: Double?) {
        guard let core else { return }
        core.intensity.set(intensity)
        if let c = cadence, c >= 60 {
            lastBPM = c.clamped(80, 116)
        }
        core.tempo.set(lastBPM)
    }

    func setVolume(_ v: Double) {
        core?.volume.set(v)
        song?.volume = v
    }

    /// What's playing: its seed, volume, whether the music plays (or only the crowd), its mood, and its format.
    private var song: (seed: UInt64, volume: Double, music: Bool, mood: SongPlan.Mood?, rate: Double, format: AVAudioFormat)?
    private var moodChange: Task<Void, Never>?

    /// The music's mood changes mid-ride (a map's zone: theme.json's `music`): the song fades out and starts again,
    /// from the same seed, in the new mood.
    func setMood(_ mood: SongPlan.Mood?) {
        guard isPlaying, var s = song, s.mood != mood, let old = source else { return }
        s.mood = mood
        song = s
        let next = SynthCore(sampleRate: s.rate, seed: s.seed, mood: mood)
        next.music.set(s.music ? 1 : 0)
        core?.volume.set(0)
        let node = AVAudioSourceNode(format: s.format, renderBlock: SynthCore.renderBlock(next))
        moodChange?.cancel()
        moodChange = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1400))
            guard let self, !Task.isCancelled, self.isPlaying else { return }
            // As the controls stand now: the volume, a rider talking over it, the crowd.
            next.volume.set(self.song?.volume ?? s.volume)
            if let c = self.core { next.follow(c) }
            self.engine.attach(node)
            self.engine.disconnectNodeOutput(old)
            self.engine.detach(old)
            self.engine.connect(node, to: self.reverb, format: s.format)
            self.core = next
            self.source = node
        }
    }

    /// Roadside cheering, 0…1.
    func crowd(_ level: Double) { core?.crowd.set(level) }

    /// Drops the music while a rider is talking.
    func duck(_ on: Bool) { core?.duck.set(on ? 0.3 : 1) }
}
