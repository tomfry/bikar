import AVFoundation
import BikarCore

/// The workout coach's voice: short calls ("Go now!", "Last set!") in a Kokoro voice of its own, each cutting off the
/// one before so a countdown never lags behind the clock. A call that isn't generated within a moment is skipped
/// (it's kept, so the next time it's instant). Silent until Kokoro is ready; the calls still show on screen.
@MainActor
final class CoachVoice {
    /// The coach's voice, for Kokoro: not one of the riders'.
    static let profile: BotProfile = {
        var p = BotProfile.roster.first!
        p.kokoroVoice = "af_heart"
        p.kokoroSpeed = 1.05
        return p
    }()

    private var player: AVAudioPlayer?
    private var latest = 0

    func say(_ text: String, volume: Float) {
        guard !LaunchFlags.mute else { return }
        let kokoro = KokoroVoices.shared
        guard kokoro.isReady else { return }
        latest += 1
        let ticket = latest
        let asked = Date()
        Task {
            guard let url = try? await kokoro.clip(text, bot: Self.profile) else { return }
            // Stale (a newer call came, or it took too long to make): say nothing rather than say it late.
            guard !self.isStale(ticket, asked), let p = try? AVAudioPlayer(contentsOf: url) else { return }
            // Each call holds the session for itself, so one that's cut off can't let go of the next one's.
            let call = NSObject()
            await SpeechSession.shared.begin(call)
            if !self.isStale(ticket, asked) {
                self.player?.stop()
                p.volume = volume
                self.player = p
                if p.play() { try? await Task.sleep(for: .seconds(p.duration + 0.3)) }
            }
            SpeechSession.shared.end(call)
        }
    }

    private func isStale(_ ticket: Int, _ asked: Date) -> Bool { ticket != latest || Date().timeIntervalSince(asked) >= 1.5 }

    func stop() {
        latest += 1
        player?.stop()
        player = nil
    }
}
