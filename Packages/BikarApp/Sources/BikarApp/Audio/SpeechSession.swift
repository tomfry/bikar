import AVFoundation

/// The audio session for spoken lines: the riders' (`VoiceBox`) and the coach's (`CoachVoice`). Speech turns other apps'
/// audio (Spotify, say) down while it's spoken rather than stopping it, and lets go once nobody is speaking. While Bikar's
/// soundtrack plays, the session is the soundtrack's and is left alone.
@MainActor
final class SpeechSession {
    static let shared = SpeechSession()

    private var speakers: Set<ObjectIdentifier> = []
    /// Taking and letting go of the session are slow, so they're off the main thread, and in order: a line that starts
    /// just as the last one lets go keeps the session.
    private let queue = DispatchQueue(label: "bikar.speech-session", qos: .userInitiated)

    /// Someone's about to speak: the session's ready once this returns.
    func begin(_ speaker: AnyObject) async {
        speakers.insert(ObjectIdentifier(speaker))
        guard !Soundtrack.isSounding else { return }
        await withCheckedContinuation { done in
            queue.async {
                let session = AVAudioSession.sharedInstance()
                try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
                try? session.setActive(true)
                done.resume()
            }
        }
    }

    /// They've finished, or won't speak after all.
    func end(_ speaker: AnyObject) {
        guard speakers.remove(ObjectIdentifier(speaker)) != nil, speakers.isEmpty, !Soundtrack.isSounding else { return }
        queue.async { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
}
