import AVFoundation
import BikarCore
#if canImport(UIKit)
import UIKit
#endif

/// Speaks opponents' lines one at a time in their Kokoro voices (on the phone; see KokoroVoices). There's no other
/// voice: until Kokoro is ready, or if a line isn't generated in time, the line shows in the chat without being said.
@MainActor
public final class VoiceBox: NSObject {
    private var player: AVAudioPlayer?
    private var queue: [(text: String, bot: BotProfile, asked: ContinuousClock.Instant)] = []
    private var busy = false
    /// The line being generated, by its ticket: it may have been stopped, or dropped as too late, since.
    private var making: Int?
    /// A line's being said (or the session taken for it): the music's down.
    private var saying = false
    /// The line being made or said: moved on whenever it's stopped or done, so a late clip or callback for it is ignored.
    private var ticket = 0
    /// A call or an alarm has the sound: nothing's said until it's over.
    private var interrupted = false

    var enabled = true
    public var volume: Float = 0.9
    public var settings = AppSettings()
    var onSpeaking: ((Bool) -> Void)?

    /// Where the lines' sound comes from. Tests give their own.
    struct Source {
        var muted = LaunchFlags.mute
        /// The longest a line may take to generate, and how much longer before one that hasn't ended is given up on.
        var limit: Duration = .seconds(8)
        var patience: Duration = .seconds(60)
        var ready: @MainActor () -> Bool = {
            let kokoro = KokoroVoices.shared
            // Switched on but not loaded yet (it loads at ride start): start it, and let this line go by unsaid.
            if !kokoro.isReady, kokoro.state == .notDownloaded { Task { await kokoro.prepare() } }
            return kokoro.isReady
        }
        /// Generated on the phone and kept, so a repeat is instant.
        var clip: @MainActor (String, BotProfile) async throws -> URL = { try await KokoroVoices.shared.clip($0, bot: $1) }
    }
    var source = Source()

    public override init() {
        super.init()
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(sessionInterrupted), name: AVAudioSession.interruptionNotification, object: nil)
        #if canImport(UIKit)
        // The system doesn't promise to say when an interruption ends: back in front, the voices are too.
        nc.addObserver(self, selector: #selector(cameBack), name: UIApplication.didBecomeActiveNotification, object: nil)
        #endif
    }

    @objc private nonisolated func sessionInterrupted(_ note: Notification) {
        let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
        Task { @MainActor in self.interruption(began: type == AVAudioSession.InterruptionType.began.rawValue) }
    }

    @objc private nonisolated func cameBack() { Task { @MainActor in self.interruption(began: false) } }

    /// The system pauses the line being said and never says it finished, so it's dropped here, with any that were waiting.
    func interruption(began: Bool) {
        interrupted = began
        if began { stop() }
    }

    public func speak(_ text: String, as bot: BotProfile) {
        guard enabled, !interrupted, !source.muted else { return }
        queue.append((text, bot, .now))
        if queue.count > 3 { queue.removeFirst() }
        next()
    }

    public func stop() {
        ticket += 1
        queue.removeAll()
        player?.stop()
        player = nil
        busy = false
        saying = false
        end()
    }

    private func next() {
        while !busy, making == nil, !queue.isEmpty {
            let line = queue.removeFirst()
            guard source.ready() else { continue }
            busy = true
            ticket += 1
            make(line.text, line.bot, ticket)
        }
    }

    /// Has a line generated, one at a time. One that takes too long is dropped rather than said late, but it can't be
    /// stopped, so the next waits for it to end: a slow or hot phone would only fall further behind making two at once.
    /// One that never ends is given up on, in the end.
    private func make(_ text: String, _ bot: BotProfile, _ mine: Int) {
        making = mine
        let source = source
        let clock = Task { [weak self] in
            guard (try? await Task.sleep(for: source.limit)) != nil else { return }
            self?.finished(mine)
            guard (try? await Task.sleep(for: source.patience)) != nil else { return }
            self?.made(mine)
        }
        Task {
            let url = try? await source.clip(text, bot)
            clock.cancel()
            // Stopped or too late (and so no longer this line's turn): not said, and whatever's waiting goes on.
            guard mine == self.ticket, let url else {
                self.finished(mine)
                return self.made(mine)
            }
            self.made(mine)
            await self.say(url, mine)
        }
    }

    /// A line's generating is over: the next can start, but for any that waited too long behind it.
    private func made(_ mine: Int) {
        guard making == mine else { return }
        making = nil
        guard !busy else { return }
        queue.removeAll { ContinuousClock.now - $0.asked > source.limit }
        next()
    }

    private func say(_ url: URL, _ mine: Int) async {
        // The music goes down only now there's something to say.
        saying = true
        onSpeaking?(true)
        await SpeechSession.shared.begin(self)
        // Stopped as the session was taken: it's let go again.
        guard mine == ticket else {
            if !saying { SpeechSession.shared.end(self) }
            return
        }
        if !play(url, mine) { finished(mine) }
    }

    private func play(_ url: URL, _ mine: Int) -> Bool {
        guard let p = try? AVAudioPlayer(contentsOf: url) else { return false }
        p.delegate = self
        p.volume = volume
        player = p
        guard p.play() else { return false }
        // In case the player never says it's finished.
        let length = p.duration
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(length + 2))
            self?.finished(mine)
        }
        return true
    }

    /// This line's done, however it ended.
    private func finished(_ mine: Int) {
        guard mine == ticket, busy else { return }
        ticket += 1
        busy = false
        saying = false
        player = nil
        next()
        guard busy else { return end() }
        // Another line follows: the music stays down if it's ready at once, and comes back up while it's generated.
        let following = ticket
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, self.ticket == following, !self.saying else { return }
            self.end()
        }
    }

    private func end() {
        onSpeaking?(false)
        SpeechSession.shared.end(self)
    }

    /// A player's done: this line's, unless it's one already stopped.
    private func playerDone(_ id: ObjectIdentifier) {
        guard let player, ObjectIdentifier(player) == id else { return }
        finished(ticket)
    }
}

extension VoiceBox: AVAudioPlayerDelegate {
    public nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor in self.playerDone(id) }
    }

    public nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let id = ObjectIdentifier(player)
        Task { @MainActor in self.playerDone(id) }
    }
}
