import AVFoundation
#if targetEnvironment(macCatalyst)
import CoreAudio // UnsafeMutableAudioBufferListPointer, which AVFoundation doesn't bring in on the Mac
#endif
import Synchronization

/// A Double the main thread can write and the audio thread can read without locks.
final class AtomicDouble: Sendable {
    private let bits: Atomic<UInt64>
    init(_ v: Double) { bits = Atomic(v.bitPattern) }
    var value: Double { Double(bitPattern: bits.load(ordering: .relaxed)) }
    func set(_ v: Double) { bits.store(v.bitPattern, ordering: .relaxed) }
}

/// A small synthwave band playing a song written for the ride's seed (see `SongPlan`): detuned saw pads
/// on chords that move, a bass that follows the roots and walks into each change, an arpeggio through a
/// ping-pong delay, a saw lead with the hook, an FM bell that answers it, and gated 80s drums with fills.
///
/// The song runs in 8-bar blocks (intro, verse, pre-chorus, chorus, breakdown, build). `intensity`,
/// sampled on each bar line, decides who plays: pads and a bell carrying the tune when you're easing off,
/// drums, bass and arpeggio as the effort builds, the lead with the hook in the chorus when it's hard,
/// gallop bass, open hats and doubled arps near the top. A sudden jump in effort cuts to the end of the
/// build and drops into the chorus; a sudden drop goes to the breakdown.
///
/// Everything in `render` runs on the realtime audio thread: no allocation, no locks, no Swift arrays.
final class SynthCore: @unchecked Sendable {
    // Controls, written from the main thread.
    let intensity = AtomicDouble(0.3)
    let tempo = AtomicDouble(100)
    let volume = AtomicDouble(0.55)
    let duck = AtomicDouble(1)
    /// 1 plays the music; 0 leaves only the crowd (when you've turned the music off).
    let music = AtomicDouble(1)
    /// How loud the roadside crowd is cheering (0…1).
    let crowd = AtomicDouble(0)

    /// Takes over from another song mid-ride: as hard and as fast, as far down under a rider talking, the same crowd.
    func follow(_ other: SynthCore) {
        intensity.set(other.intensity.value)
        tempo.set(other.tempo.value)
        duck.set(other.duck.value)
        crowd.set(other.crowd.value)
    }

    typealias Block = SongPlan.Block
    typealias Chord = SongPlan.Chord

    private let sr: Double
    private let tonic: Int

    // The song, copied into plain buffers so the audio thread never touches a Swift array.
    private let form: UnsafeMutablePointer<Block>
    private let formCount: Int
    private let buildIndex: Int
    private let breakdownIndex: Int
    private let chords: UnsafeMutablePointer<Chord>
    private let melody: UnsafeMutablePointer<SongPlan.Note>
    private let answer: UnsafeMutablePointer<SongPlan.Note>
    private let arpVerse: UnsafeMutablePointer<Int>
    private let arpChorus: UnsafeMutablePointer<Int>
    private let leadTone: Int
    private let fillSeed: Int
    private let tresillo: Bool

    // Clock, place in the song, and smoothed controls.
    private var stepPos = 0.0
    private var step = -1
    private var bpm = 100.0
    private var samplesPerStep = 7200.0
    private var layer = 0.3                 // intensity, sampled on each bar line
    private var smoothI = 0.3
    private var gain = 0.0
    private var duckGain = 1.0
    private var musicGain = -1.0            // below 0: not rendered yet
    private var lfo = 0.0
    private(set) var songBar = -1
    private var formIndex = 0
    private var barInBlock = -1
    private var block = Block.intro
    private var energyRef = 0.3
    private var jumpCooldown = 0
    private var chord = Chord(degree: 0)
    private var nextChord = Chord(degree: 0)
    private var leadPlays = false, bellPlaysTune = false, bellAnswers = false

    // Sidechain: a duck on every kick that the pads and bass breathe back out of.
    private var pump = 0.0, pumpRising = false

    // Pad: 4 notes x 2 detuned saws.
    private let padPhase: UnsafeMutablePointer<Double>
    private let padFreq: UnsafeMutablePointer<Double>
    private let padNote: UnsafeMutablePointer<Int>
    private var padL = SVF(), padR = SVF()
    private var padG = 0.1, padCut = 700.0, padCutTarget = 700.0
    private var padLevel = 0.0, padLevelTarget = 0.075, padTrem = 1.0
    private var drive = 0.8                 // drums and bass hit harder as the effort rises

    // Bass: saw and sine through an enveloped filter.
    private var bassPhase = 0.0, bassFreq = 55.0, bassFEnv = 0.0, bassAccent = 1.0
    private var bassAmp: Env
    private var bassF = SVF(), bassG = 0.1
    private var bassRoot = 36, bassApproach = 36

    // Arpeggio: a plucked pulse over the chord's notes.
    private let arpNotes: UnsafeMutablePointer<Int>
    private var arpPhase = 0.0, arpPhase2 = 0.0, arpFreq = 440.0, arpEnv = 0.0, arpDecay = 0.999
    private var arpDouble = false, arpLP = 0.0, arpA = 0.3, arpLevel = 0.0

    // Lead: detuned saws (or saws over a square an octave down), with glide and delayed vibrato.
    private var leadPh1 = 0.0, leadPh2 = 0.0, leadPh3 = 0.0
    private var leadFreq = 440.0, leadTarget = 440.0, leadGlide = 1.0
    private var leadAmp: Env
    private var leadFEnv = 0.0, leadAge = 0.0, leadVib = 0.0, leadVibDepth = 0.0
    private var leadF = SVF(), leadG = 0.3

    // Bell: two-operator FM, bright on the strike and mellow as it rings.
    private var bellCar = 0.0, bellMod = 0.0, bellFreq = 440.0, bellIndex = 0.0, bellVel = 1.0
    private var bellAmp: Env

    // Ping-pong delay for arp, lead and bell.
    private let delayL: UnsafeMutablePointer<Float>
    private let delayR: UnsafeMutablePointer<Float>
    private let delayCap: Int
    private var delayPos = 0

    // Drums.
    private var kickPhase = 0.0, kickEnv = 0.0, kickPitch = 0.0, kickClick = 0.0
    private var snareEnv = 0.0, snareTail = 0.0, snareGate = 0, snarePhase = 0.0, tailLP = 0.0
    private var snareF = SVF()
    private var clapEnv = 0.0, clapTail = 0.0, clapT = Int.max
    private var clapF = SVF()
    private var hatEnv = 0.0, openEnv = 0.0, hatLP = 0.0, hatLP2 = 0.0
    private var tomPhase = 0.0, tomEnv = 0.0, tomPitch = 0.0, tomFreq = 110.0
    private var crashEnv = 0.0, crashLPL = 0.0, crashLPR = 0.0
    private var riserLevel = 0.0, riserTarget = 0.0, riserCut = 300.0, riserCutTarget = 300.0, riserG = 0.02
    private var riserF = SVF()

    // Crowd: two bands of noise that swell and fall like people cheering.
    private var crowdLevel = 0.0, crowdMod = 0.8, crowdModTarget = 0.8
    private var crowdF1 = SVF(), crowdF2 = SVF(), crowdF3 = SVF(), crowdF4 = SVF()

    private var rng: UInt32

    // Per-sample decay factors and fixed filter coefficients.
    private let kickDecay, kickPitchDecay, clickDecay, snareDecay, tailHold, tailCut: Double
    private let clapDecay, clapTailDecay, hatDecay, openDecay, tomDecay, tomPitchDecay, crashDecay: Double
    private let pumpAttack, pumpRelease, bassFDecay, leadFDecay, bellIndexDecay, arpAttack: Double
    private let snareG, clapG, glide: Double
    private let gateSamples, clapGap: Int

    #if SYNTH_TRACE
    /// Offline audition only (never compiled into the app): every bar and note the band plays.
    struct TraceEvent {
        var voice: String
        var bar: Int
        var step: Int
        var block: Block
        var midi: Int
        var length: Double
        var energy: Double
        var chord: Chord
    }
    var trace: ((TraceEvent) -> Void)?
    var peakBeforeLimiter = 0.0
    var samplesOverOne = 0
    /// Sum of squares per voice group: pad, bass, arp, lead, bell, drums, hats+crash, delay, riser.
    var voiceEnergy = [Double](repeating: 0, count: 9)
    private func note(_ voice: String, _ midi: Int, _ length: Double) {
        trace?(TraceEvent(voice: voice, bar: songBar, step: step & 15, block: block, midi: midi,
                          length: length, energy: layer, chord: chord))
    }
    #else
    @inline(__always) private func note(_ voice: StaticString, _ midi: Int, _ length: Double) {}
    #endif

    init(sampleRate: Double, seed: UInt64, mood: SongPlan.Mood? = nil) {
        sr = sampleRate
        let plan = SongPlan(seed: seed, mood: mood)
        tonic = plan.tonic
        formCount = SongPlan.form.count
        form = .allocate(capacity: formCount)
        form.initialize(from: SongPlan.form, count: formCount)
        buildIndex = SongPlan.form.firstIndex(of: .build) ?? 0
        breakdownIndex = SongPlan.form.firstIndex(of: .breakdown) ?? 0
        chords = .allocate(capacity: plan.chords.count)
        chords.initialize(from: plan.chords, count: plan.chords.count)
        melody = .allocate(capacity: plan.melody.count)
        melody.initialize(from: plan.melody, count: plan.melody.count)
        answer = .allocate(capacity: plan.answer.count)
        answer.initialize(from: plan.answer, count: plan.answer.count)
        arpVerse = .allocate(capacity: 16)
        arpVerse.initialize(from: plan.arpVerse, count: 16)
        arpChorus = .allocate(capacity: 16)
        arpChorus.initialize(from: plan.arpChorus, count: 16)
        leadTone = plan.leadTone
        fillSeed = plan.fillSeed
        tresillo = plan.tresilloBass

        rng = UInt32(truncatingIfNeeded: seed &* 2_654_435_761) | 1
        padPhase = .allocate(capacity: 8)
        padFreq = .allocate(capacity: 8)
        padNote = .allocate(capacity: 4)
        padPhase.initialize(repeating: 0, count: 8)
        for k in 0..<8 { padPhase[k] = Double(k) * 0.137 }
        padFreq.initialize(repeating: 220, count: 8)
        padNote.initialize(repeating: 60, count: 4)
        arpNotes = .allocate(capacity: 8)
        arpNotes.initialize(repeating: 60, count: 8)
        delayCap = Int(sampleRate * 1.5)
        delayL = .allocate(capacity: delayCap)
        delayL.initialize(repeating: 0, count: delayCap)
        delayR = .allocate(capacity: delayCap)
        delayR.initialize(repeating: 0, count: delayCap)

        func decay(_ seconds: Double) -> Double { exp(-1 / (seconds * sampleRate)) }
        func coef(_ hz: Double) -> Double { tan(Double.pi * hz / sampleRate) }
        kickDecay = decay(0.2); kickPitchDecay = decay(0.032); clickDecay = decay(0.0025)
        snareDecay = decay(0.07); tailHold = decay(0.6); tailCut = decay(0.006)
        clapDecay = decay(0.004); clapTailDecay = decay(0.07)
        hatDecay = decay(0.024); openDecay = decay(0.2)
        tomDecay = decay(0.2); tomPitchDecay = decay(0.06); crashDecay = decay(0.9)
        pumpAttack = 1 - decay(0.003); pumpRelease = decay(0.13); arpAttack = 1 - decay(0.0012)
        bassFDecay = decay(0.09); leadFDecay = decay(0.22); bellIndexDecay = decay(0.25)
        snareG = coef(1900); clapG = coef(1300)
        glide = 1 - decay(0.018)
        gateSamples = Int(0.24 * sampleRate)
        clapGap = Int(0.011 * sampleRate)
        bassAmp = Env(attack: 0.002, decay: 0.16, sustain: 0.6, release: 0.03, sampleRate: sampleRate)
        leadAmp = Env(attack: 0.004, decay: 0.25, sustain: 0.72, release: 0.09, sampleRate: sampleRate)
        bellAmp = Env(attack: 0.0015, decay: 0.45, sustain: 0.28, release: 0.16, sampleRate: sampleRate)

        setChord(plan.chords[0], lush: true)
    }

    deinit {
        form.deallocate(); chords.deallocate(); melody.deallocate(); answer.deallocate()
        arpVerse.deallocate(); arpChorus.deallocate(); arpNotes.deallocate()
        padPhase.deallocate(); padFreq.deallocate(); padNote.deallocate()
        delayL.deallocate(); delayR.deallocate()
    }

    /// Built outside any actor so Swift doesn't insert main-thread checks on the audio thread.
    static func renderBlock(_ core: SynthCore) -> AVAudioSourceNodeRenderBlock {
        return { _, _, frameCount, bufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            guard let l = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let r = buffers.count > 1 ? buffers[1].mData?.assumingMemoryBound(to: Float.self) ?? l : l
            core.render(Int(frameCount), l, r)
            return noErr
        }
    }

    // MARK: Render

    func render(_ frames: Int, _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>) {
        let targetI = intensity.value.clamped(0, 1)
        let targetBPM = tempo.value.clamped(70, 140)
        let vol = volume.value
        let duckTarget = duck.value
        let crowdTarget = crowd.value.clamped(0, 1)
        let musicTarget = music.value
        let cg1 = tan(Double.pi * 650 / sr), cg2 = tan(Double.pi * 1700 / sr)
        let twoPi = 2.0 * Double.pi
        let invSR = 1 / sr

        if musicGain < 0 { musicGain = musicTarget }
        if musicTarget <= 0 && musicGain < 0.0001 {
            // The music's off: the band isn't worked out only to be silenced, which would cost battery all ride.
            for n in 0..<frames {
                gain += (vol - gain) * 0.00004
                duckGain += (duckTarget - duckGain) * 0.0004
                let (cl, cr) = crowdSample(n, crowdTarget, cg1, cg2)
                let master = gain * duckGain
                left[n] = Float(tanh(cl * 1.1) * master)
                right[n] = Float(tanh(cr * 1.1) * master)
            }
            return
        }

        for n in 0..<frames {
            bpm += (targetBPM - bpm) * 0.00003
            smoothI += (targetI - smoothI) * 0.00004
            gain += (vol - gain) * 0.00004
            duckGain += (duckTarget - duckGain) * 0.0004
            musicGain += (musicTarget - musicGain) * 0.0002

            stepPos += bpm / 15 * invSR
            let s = Int(stepPos)
            if s != step { step = s; onStep(s, targetI) }
            if n & 31 == 0 { controlRate() }
            let noise = nextNoise()

            if pumpRising {
                pump += (1 - pump) * pumpAttack
                if pump > 0.96 { pumpRising = false }
            } else {
                pump *= pumpRelease
            }

            // Pads, pumped by the kick like every good synthwave record.
            var pl = 0.0, pr = 0.0
            for k in 0..<8 {
                let dt = padFreq[k] * invSR
                var ph = padPhase[k] + dt
                if ph >= 1 { ph -= 1 }
                padPhase[k] = ph
                let v = 2 * ph - 1 - Self.blep(ph, dt)
                if k & 1 == 0 { pl += v } else { pr += v }
            }
            let padAmp = padLevel * (1 - 0.55 * pump) * padTrem
            let padOutL = padL.lowpass(pl, g: padG, k: 1.0) * padAmp
            let padOutR = padR.lowpass(pr, g: padG, k: 1.0) * padAmp

            // Bass: a saw with its fundamental doubled by a sine, through a plucked filter.
            var bass = 0.0
            if bassAmp.active {
                let env = bassAmp.tick()
                bassFEnv *= bassFDecay
                let dt = bassFreq * invSR
                bassPhase += dt
                if bassPhase >= 1 { bassPhase -= 1 }
                let raw = (2 * bassPhase - 1 - Self.blep(bassPhase, dt)) * 0.55 - sin(bassPhase * twoPi) * 0.6
                bass = bassF.lowpass(raw, g: bassG, k: 0.75) * env * bassAccent * 0.28 * drive * (1 - 0.3 * pump)
            }

            // Arpeggio: a 25% pulse, plus a square an octave up near the top.
            var arp = 0.0
            if arpEnv > 0.0003 || arpLevel > 0.0003 {
                arpEnv *= arpDecay
                arpLevel += (arpEnv - arpLevel) * arpAttack      // a 1-2 ms attack, so each pluck starts without a click
                let dt = arpFreq * invSR
                arpPhase += dt
                if arpPhase >= 1 { arpPhase -= 1 }
                var shifted = arpPhase + 0.75
                if shifted >= 1 { shifted -= 1 }
                var p = (arpPhase < 0.25 ? 1.0 : -1.0) + 0.5 + Self.blep(arpPhase, dt) - Self.blep(shifted, dt)
                if arpDouble {
                    let dt2 = dt * 2
                    arpPhase2 += dt2
                    if arpPhase2 >= 1 { arpPhase2 -= 1 }
                    var half = arpPhase2 + 0.5
                    if half >= 1 { half -= 1 }
                    p += ((arpPhase2 < 0.5 ? 1.0 : -1.0) + Self.blep(arpPhase2, dt2) - Self.blep(half, dt2)) * 0.4
                }
                arpLP += (p - arpLP) * arpA
                arp = arpLP * arpLevel * 0.095
            }

            // Lead.
            var lead = 0.0
            if leadAmp.active {
                let env = leadAmp.tick()
                leadFreq += (leadTarget - leadFreq) * leadGlide
                leadFEnv *= leadFDecay
                leadAge += 1
                leadVib += 5.3 * invSR
                if leadVib >= 1 { leadVib -= 1 }
                let f = leadFreq * (1 + leadVibDepth * sin(leadVib * twoPi))
                let d1 = f * 0.9952 * invSR, d2 = f * 1.0048 * invSR
                leadPh1 += d1
                if leadPh1 >= 1 { leadPh1 -= 1 }
                leadPh2 += d2
                if leadPh2 >= 1 { leadPh2 -= 1 }
                var raw = (2 * leadPh1 - 1 - Self.blep(leadPh1, d1)) + (2 * leadPh2 - 1 - Self.blep(leadPh2, d2))
                if leadTone == 0 {
                    let d3 = f * invSR
                    leadPh3 += d3
                    if leadPh3 >= 1 { leadPh3 -= 1 }
                    raw += (2 * leadPh3 - 1 - Self.blep(leadPh3, d3)) * 0.8
                } else {
                    let d3 = f * 0.5 * invSR
                    leadPh3 += d3
                    if leadPh3 >= 1 { leadPh3 -= 1 }
                    var half = leadPh3 + 0.5
                    if half >= 1 { half -= 1 }
                    raw += ((leadPh3 < 0.5 ? 1.0 : -1.0) + Self.blep(leadPh3, d3) - Self.blep(half, d3)) * 0.7
                }
                lead = leadF.lowpass(raw, g: leadG, k: 0.85) * env * 0.12
            }

            // Bell.
            var bell = 0.0
            if bellAmp.active {
                let env = bellAmp.tick()
                bellIndex *= bellIndexDecay
                bellCar += bellFreq * invSR
                if bellCar >= 1 { bellCar -= 1 }
                bellMod += bellFreq * 2 * invSR
                if bellMod >= 1 { bellMod -= 1 }
                bell = sin(bellCar * twoPi + sin(bellMod * twoPi) * (0.35 + 1.9 * bellIndex)) * env * bellVel * 0.14
            }

            // Drums.
            var drums = 0.0
            if kickEnv > 0.0003 {
                kickEnv *= kickDecay
                kickPitch *= kickPitchDecay
                kickClick *= clickDecay
                kickPhase += (47 + 125 * kickPitch) * invSR
                if kickPhase >= 1 { kickPhase -= 1 }
                drums += sin(kickPhase * twoPi) * kickEnv * 0.62 + noise * kickClick * 0.1
            }
            if snareEnv > 0.0003 || snareTail > 0.0003 {
                snareEnv *= snareDecay
                if snareGate > 0 { snareGate -= 1; snareTail *= tailHold } else { snareTail *= tailCut }
                snarePhase += 186 * invSR
                if snarePhase >= 1 { snarePhase -= 1 }
                tailLP += (noise - tailLP) * 0.3
                drums += snareF.bandpass(noise, g: snareG, k: 1.0) * snareEnv * 0.42
                    + sin(snarePhase * twoPi) * snareEnv * 0.15 + tailLP * snareTail * 0.17
            }
            if clapT < 4 * clapGap {
                // Three quick slaps and a short tail.
                if clapT == clapGap || clapT == 2 * clapGap { clapEnv = 1 }
                clapT += 1
                clapEnv *= clapDecay
                clapTail *= clapTailDecay
                drums += clapF.bandpass(noise, g: clapG, k: 1.3) * (clapEnv + clapTail * 0.5) * 0.22
            } else if clapTail > 0.0003 {
                clapTail *= clapTailDecay
                drums += clapF.bandpass(noise, g: clapG, k: 1.3) * clapTail * 0.11
            }
            if tomEnv > 0.0003 {
                tomEnv *= tomDecay
                tomPitch *= tomPitchDecay
                tomPhase += tomFreq * (1 + 0.6 * tomPitch) * invSR
                if tomPhase >= 1 { tomPhase -= 1 }
                drums += sin(tomPhase * twoPi) * tomEnv * 0.32
            }
            var hats = 0.0
            if hatEnv > 0.0003 || openEnv > 0.0003 {
                hatEnv *= hatDecay
                openEnv *= openDecay
                hatLP += (noise - hatLP) * 0.45
                let hp = noise - hatLP
                hatLP2 += (hp - hatLP2) * 0.45
                hats = (hp - hatLP2) * (hatEnv * 0.3 + openEnv * 0.2)
            }
            var crashL = 0.0, crashR = 0.0
            if crashEnv > 0.0003 {
                crashEnv *= crashDecay
                let other = nextNoise()
                crashLPL += (noise - crashLPL) * 0.55
                crashLPR += (other - crashLPR) * 0.55
                crashL = (noise - crashLPL) * crashEnv * 0.075
                crashR = (other - crashLPR) * crashEnv * 0.075
            }
            var riser = 0.0
            if riserLevel > 0.0003 || riserTarget > 0 {
                riser = riserF.bandpass(noise, g: riserG, k: 0.7) * riserLevel
            }

            // Ping-pong delay (a dotted eighth) for arp, lead and bell.
            let delaySamples = min(Int(45 / bpm * sr), delayCap - 1)
            var readPos = delayPos - delaySamples
            if readPos < 0 { readPos += delayCap }
            let dl = Double(delayL[readPos]), dr = Double(delayR[readPos])
            let send = arp + lead * 0.3 + bell * 0.45
            delayL[delayPos] = Float(send + dr * 0.4)
            delayR[delayPos] = Float(dl * 0.4)
            delayPos += 1
            if delayPos >= delayCap { delayPos = 0 }

            drums *= drive
            var outL = (padOutL + bass + arp * 0.85 + dl * 0.5 + lead + bell * 1.1 + drums + hats * 0.75 + crashL + riser) * musicGain
            var outR = (padOutR + bass + arp * 0.65 + dr * 0.5 + lead + bell * 0.8 + drums + hats + crashR + riser) * musicGain

            let (cl, cr) = crowdSample(n, crowdTarget, cg1, cg2)
            outL += cl
            outR += cr
            #if SYNTH_TRACE
            voiceEnergy[0] += padOutL * padOutL; voiceEnergy[1] += bass * bass; voiceEnergy[2] += arp * arp
            voiceEnergy[3] += lead * lead; voiceEnergy[4] += bell * bell; voiceEnergy[5] += drums * drums
            voiceEnergy[6] += hats * hats + crashL * crashL; voiceEnergy[7] += dl * dl; voiceEnergy[8] += riser * riser
            let big = max(abs(outL), abs(outR)) * 1.1
            peakBeforeLimiter = max(peakBeforeLimiter, big)
            if big > 1 { samplesOverOne += 1 }
            #endif
            let master = gain * duckGain
            outL = tanh(outL * 1.1) * master
            outR = tanh(outR * 1.1) * master
            left[n] = Float(outL)
            right[n] = Float(outR)
        }
    }

    /// The roadside crowd's next sample, left and right: silence with nobody there.
    @inline(__always)
    private func crowdSample(_ n: Int, _ target: Double, _ g1: Double, _ g2: Double) -> (Double, Double) {
        crowdLevel += (target - crowdLevel) * 0.00003
        guard crowdLevel > 0.002 else { return (0, 0) }
        if n & 2047 == 0 { crowdModTarget = 0.45 + Double(nextRandom() % 1000) / 1000 * 0.55 }
        crowdMod += (crowdModTarget - crowdMod) * 0.0003
        let nl = nextNoise(), nr = nextNoise()
        let l = crowdF1.bandpass(nl, g: g1, k: 0.8) * 0.65 + crowdF2.bandpass(nl, g: g2, k: 1.1) * 0.35
        let r = crowdF3.bandpass(nr, g: g1, k: 0.8) * 0.65 + crowdF4.bandpass(nr, g: g2, k: 1.1) * 0.35
        let amp = crowdLevel * crowdMod * 0.42
        return (l * amp, r * amp)
    }

    /// Filter cutoffs and slow modulation, every 32 samples.
    @inline(__always)
    private func controlRate() {
        let twoPi = 2.0 * Double.pi
        lfo += 0.07 * 32 / sr
        if lfo > 1 { lfo -= 1 }
        padCut += (padCutTarget - padCut) * 0.02
        padLevel += (padLevelTarget - padLevel) * 0.01
        padTrem = 0.9 + 0.1 * sin(lfo * twoPi * 3)
        drive = 0.72 + 0.28 * smoothI
        padG = tan(Double.pi * min(padCut * (1 + 0.12 * sin(lfo * twoPi)), sr * 0.45) / sr)
        let bassCut = 110 + (500 + 1700 * smoothI) * bassFEnv * bassAccent
        bassG = tan(Double.pi * min(bassCut, sr * 0.45) / sr)
        let leadCut = 700 + (1500 + 2600 * smoothI) * (0.3 + 0.7 * leadFEnv)
        leadG = tan(Double.pi * min(leadCut, sr * 0.45) / sr)
        leadVibDepth = min(max((leadAge - 0.15 * sr) / (0.35 * sr), 0), 1) * 0.0055
        arpA = 1 - exp(-twoPi * (1400 + 3600 * smoothI) / sr)
        riserLevel += (riserTarget - riserLevel) * (riserTarget < riserLevel ? 0.08 : 0.01)
        riserCut += (riserCutTarget - riserCut) * 0.02
        riserG = tan(Double.pi * min(riserCut, sr * 0.45) / sr)
    }

    // MARK: Sequencer

    private func onStep(_ s: Int, _ target: Double) {
        let i = s & 15
        samplesPerStep = sr * 15 / bpm
        if i == 0 { newBar(target) }
        let e = layer
        playDrums(i, e)
        playBass(i, e)
        playArp(i, e)
        playTune(i)
        setSweeps(i, e)
    }

    private func newBar(_ target: Double) {
        layer = target
        songBar += 1
        barInBlock += 1
        if barInBlock >= SongPlan.barsPerBlock {
            barInBlock = 0
            formIndex = formIndex + 1 < formCount ? formIndex + 1 : SongPlan.loopStart
        }
        if jumpCooldown > 0 { jumpCooldown -= 1 }
        let kind = form[formIndex]
        if jumpCooldown == 0 && barInBlock & 3 == 0 {
            if layer - energyRef >= 0.22 && layer >= 0.55
                && (kind == .intro || kind == .verseA || kind == .verseB || kind == .breakdown) {
                // The effort just went up: the last four bars of the build, then the chorus drops.
                formIndex = buildIndex
                barInBlock = 4
                jumpCooldown = 8
                energyRef = layer
            } else if energyRef - layer >= 0.25 && layer < 0.5
                        && (kind == .pre || kind == .chorusA || kind == .chorusB || kind == .build) {
                // Easing off: strip back to the breakdown.
                formIndex = breakdownIndex
                barInBlock = 0
                jumpCooldown = 8
            }
        }
        if barInBlock == 0 { energyRef = layer }
        block = form[formIndex]
        let bars = SongPlan.barsPerBlock
        if barInBlock < bars - 1 {
            nextChord = chords[block.rawValue * bars + barInBlock + 1]
        } else {
            let next = formIndex + 1 < formCount ? formIndex + 1 : SongPlan.loopStart
            nextChord = chords[form[next].rawValue * bars]
        }
        let chorus = block == .chorusA || block == .chorusB
        setChord(chords[block.rawValue * bars + barInBlock], lush: !(chorus || block == .build))

        // Who carries the tune this bar.
        let e = layer
        switch block {
        case .intro, .breakdown:
            leadPlays = false
            bellPlaysTune = e >= (block == .intro ? 0.18 : 0.12)
        case .verseA:
            leadPlays = e >= 0.8
            bellPlaysTune = false
        case .verseB:
            leadPlays = e >= 0.8
            bellPlaysTune = !leadPlays && e >= 0.3
        case .pre:
            leadPlays = e >= 0.65
            bellPlaysTune = !leadPlays && e >= 0.25
        case .chorusA, .chorusB:
            leadPlays = e >= 0.55
            bellPlaysTune = !leadPlays && e >= 0.12
        case .build:
            leadPlays = e >= 0.6
            bellPlaysTune = !leadPlays && e >= 0.25
        }
        bellAnswers = chorus && leadPlays && e >= 0.62
        padLevelTarget = block == .breakdown || block == .intro ? 0.085 : chorus && e >= 0.55 ? 0.062 : 0.072
        #if SYNTH_TRACE
        note("bar", 0, 0)
        #endif
    }

    private func playDrums(_ i: Int, _ e: Double) {
        let bar = barInBlock
        let chorus = block == .chorusA || block == .chorusB
        var kick = 0.0, snare = 0.0, clap = false, hat = 0.0, open = 0.0, tom = 0

        switch block {
        case .build:
            guard e >= 0.3 else { break }
            if bar < 6 { if i & 3 == 0 { kick = 1 } } else if bar == 6 && i & 7 == 0 { kick = 0.9 }
            // The roll: quarters, then eighths, then sixteenths, louder all the way; the last beat is held back.
            let roll = bar < 4 ? i & 3 == 0 : bar < 6 ? i & 1 == 0 : !(bar == 7 && i >= 12)
            if roll { snare = 0.2 + 0.8 * Double(bar * 16 + i) / 128 }
            if bar < 6 {
                if e >= 0.6 { hat = i & 3 == 2 ? 1 : 0.5 } else if i & 3 == 2 { hat = 0.8 }
            }
        case .breakdown:
            if e >= 0.7 && bar >= 4 {
                if i == 0 || i == 8 { kick = 0.7 }
                if i & 3 == 2 { hat = 0.5 }
            }
        case .intro:
            if bar >= 4 {
                if e >= 0.45 { if i & 3 == 0 { kick = 1 } } else if e >= 0.3 && (i == 0 || i == 8) { kick = 0.8 }
                if e >= 0.55 && i & 3 == 2 { hat = 0.8 }
            }
        case .verseA, .verseB, .pre, .chorusA, .chorusB:
            let full = chorus ? 0.4 : 0.45
            if e >= full {
                if i & 3 == 0 { kick = 1 }
            } else if e >= 0.3 && (i == 0 || i == 8 || (i == 10 && bar & 1 == 1)) {
                kick = 0.85                                             // half-time while it's easy
            }
            if e >= full && (i == 4 || i == 12) {
                snare = 1
                clap = chorus && e >= 0.7
            }
            if e >= 0.75 && ((i == 15 && bar & 1 == 1) || (i == 7 && bar & 3 == 2)) { snare = max(snare, 0.22) }
            if chorus && e >= 0.85 && i & 3 == 2 {
                open = 1
            } else if e >= (chorus ? 0.65 : 0.72) {
                hat = i & 3 == 2 ? 1 : i & 1 == 0 ? 0.4 : 0.6
            } else if e >= 0.38 && i & 3 == 2 {
                hat = 1
            }
        }

        // A fill to close each 8-bar block, and a two-hit pickup halfway through.
        let grooving = block != .build && block != .breakdown
        if bar == 7 && i >= 8 && e >= 0.4 && grooving {
            kick = i == 8 ? 1 : 0
            snare = 0; clap = false; open = 0
            hat = i & 3 == 2 ? 0.5 : 0
            switch e < 0.6 ? -1 : (fillSeed + formIndex) & 3 {
            case -1:
                if i == 12 { snare = 0.5 } else if i == 14 { snare = 0.7 } else if i == 15 { snare = 0.85 }
            case 0:
                snare = 0.35 + 0.65 * Double(i - 8) / 7
            case 1:
                switch i {
                case 8, 10: tom = 1
                case 11, 12: tom = 2
                case 14, 15: tom = 3
                default: break
                }
            case 2:
                switch i {
                case 10, 12, 14: snare = 0.8
                case 11: kick = 0.9
                case 13: snare = 0.5
                case 15: snare = 1
                default: break
                }
            default:
                switch i {
                case 8: snare = 0.6
                case 10: snare = 0.75
                case 12: tom = 1
                case 13: tom = 2
                case 14: tom = 3
                case 15: snare = 1
                default: break
                }
            }
        } else if bar == 3 && i >= 14 && e >= 0.55 && grooving && block != .intro {
            snare = i == 14 ? 0.45 : 0.7
        }
        if bar == 0 && i == 0 && e >= 0.45 && block != .build && block != .intro {
            crashEnv = 1
            note("crash", 0, 0)
        }

        if kick > 0 {
            kickEnv = kick; kickPitch = 1; kickPhase = 0; kickClick = kick
            pumpRising = true
            note("kick", 0, kick)
        }
        if snare > 0 {
            snareEnv = snare
            snareTail = snare * snare
            snareGate = gateSamples
            note("snare", 0, snare)
        }
        if clap { clapT = 0; clapEnv = 1; clapTail = 1 }
        if tom > 0 {
            tomFreq = tom == 1 ? 210 : tom == 2 ? 160 : 118
            tomEnv = 1; tomPitch = 1; tomPhase = 0
            note("tom", tom, 1)
        }
        if open > 0 {
            openEnv = open
            note("open", 0, open)
        } else if hat > 0 {
            hatEnv = hat
            openEnv *= 0.05                          // a closed hat chokes the open one
            note("hat", 0, hat)
        }
    }

    private func playBass(_ i: Int, _ e: Double) {
        guard e >= 0.15 else { return }
        let bar = barInBlock
        let tier: Int
        switch block {
        case .breakdown: tier = 0
        case .intro: tier = bar < 2 ? -1 : e >= 0.45 && bar >= 4 ? 1 : 0
        case .build: tier = e < 0.3 ? 0 : bar >= 6 ? 4 : e >= 0.55 ? 2 : 1
        case .verseA, .verseB: tier = e >= 0.55 ? (tresillo ? 5 : 2) : e >= 0.3 ? 1 : 0
        case .pre, .chorusA, .chorusB: tier = e >= 0.8 ? 3 : e >= 0.55 ? 2 : e >= 0.3 ? 1 : 0
        }
        var hit = false, length = 2.0, kind = 0      // kind: 0 root, 1 octave, 2 fifth, 3 walk into the next chord
        switch tier {
        case 0:
            if i == 0 { hit = true; length = 7.5 } else if i == 8 { hit = true; length = 5.5 }
        case 1:
            if i & 1 == 0 { hit = true; length = 1.5 }
        case 2:
            if i & 1 == 0 { hit = true; length = 1.4; kind = i & 3 == 2 ? 1 : 0 }
        case 3:
            if i & 3 != 1 { hit = true; length = 0.85; kind = i == 6 || i == 14 ? 1 : 0 }   // the gallop
        case 4:
            if !(bar == 7 && i >= 12) { hit = true; length = 0.8 }
        case 5:
            if i == 0 || i == 3 || i == 6 || i == 8 || i == 11 || i == 14 {
                hit = true; length = 2.4; kind = i == 6 || i == 14 ? 1 : 0
            }
        default:
            break
        }
        if tier >= 0 && nextChord != chord && tier != 4 {
            if tier == 0 && i == 14 {
                hit = true; length = 2; kind = 3
            } else if hit && tier > 0 {
                if i == 12 { kind = 2 } else if i >= 14 { kind = 3 }
            }
        }
        guard hit else { return }
        var midi = bassRoot
        switch kind {
        case 1: midi += 12
        case 2: midi += 7
        case 3: midi = bassApproach
        default: break
        }
        bassFreq = Self.hz(midi)
        bassAmp.start(gate: length * samplesPerStep)
        bassFEnv = 1
        bassAccent = i & 3 == 0 ? 1 : 0.8
        note("bass", midi, length)
    }

    private func playArp(_ i: Int, _ e: Double) {
        var on = false, sixteenths = false
        switch block {
        case .breakdown: on = e >= 0.5
        case .intro: on = e >= 0.35 && barInBlock >= 2
        case .build: on = e >= 0.4; sixteenths = true
        case .verseA, .verseB: on = e >= 0.5; sixteenths = e >= 0.7
        case .pre, .chorusA, .chorusB: on = e >= 0.45; sixteenths = e >= 0.6
        }
        guard on && (sixteenths || i & 1 == 0) else { return }
        let lively = block == .chorusA || block == .chorusB || block == .build
        let index = (lively ? arpChorus : arpVerse)[i]
        let midi = arpNotes[index & 7]
        arpFreq = Self.hz(midi)
        arpEnv = i & 3 == 0 ? 1 : 0.72
        arpDecay = exp(-1 / ((0.06 + 0.09 * e) * sr))
        arpDouble = lively && e >= 0.88
        note("arp", midi, 1)
    }

    private func playTune(_ i: Int) {
        let at = block.rawValue * SongPlan.stepsPerBlock + barInBlock * SongPlan.stepsPerBar + i
        let m = melody[at]
        if m.midi > 0 {
            if leadPlays {
                let f = Self.hz(m.midi)
                if leadAmp.level > 0.08 { leadGlide = glide } else { leadGlide = 1; leadFreq = f }
                leadTarget = f
                leadAmp.start(gate: Double(m.length) * samplesPerStep - 0.012 * sr)
                leadFEnv = 1
                leadAge = 0
                note("lead", m.midi, Double(m.length))
            } else if bellPlaysTune {
                ringBell(m.midi, m.length, 1)
                note("bell", m.midi, Double(m.length))
            }
        }
        let a = answer[at]
        if a.midi > 0 && bellAnswers {
            ringBell(a.midi, a.length, 0.75)
            note("answer", a.midi, Double(a.length))
        }
    }

    private func ringBell(_ midi: Int, _ length: Int, _ velocity: Double) {
        bellFreq = Self.hz(midi)
        bellIndex = 1
        bellVel = velocity
        bellAmp.start(gate: Double(length) * samplesPerStep - 0.01 * sr)
    }

    /// Filter sweeps and the riser that carry a build into the chorus.
    private func setSweeps(_ i: Int, _ e: Double) {
        let p = Double(barInBlock * 16 + i) / Double(SongPlan.stepsPerBlock)
        var rise = 0.0, level = 0.0
        if block == .build && e >= 0.3 {
            rise = p; level = 0.1
        } else if block == .pre && e >= 0.45 && barInBlock >= 4 {
            rise = (p - 0.5) * 2; level = 0.06
        }
        riserTarget = level * rise * rise
        riserCutTarget = 250 * pow(20, rise)
        var cut = 450 + 2400 * pow(smoothI, 1.1)
        switch block {
        case .breakdown: cut = 320 + 2400 * p
        case .build: cut = 420 + (1300 + 1500 * e) * p
        case .intro: cut *= 0.55 + 0.45 * p
        case .chorusA, .chorusB: cut += 450
        default: break
        }
        padCutTarget = cut
    }

    /// Voices the chord on the pads (triad in one octave, a seventh or the root above), and lays out
    /// the arpeggio's notes and the bass root for it.
    private func setChord(_ c: Chord, lush: Bool) {
        chord = c
        let a = window(c.degree, c, 53), b = window(c.degree + 2, c, 53), d = window(c.degree + 4, c, 53)
        // Give each oscillator pair the new note nearest its old one, so the pads glide between chords.
        var best = Int.max, pa = 0, pb = 1, pc = 2
        for x in 0..<3 {
            for y in 0..<3 where y != x {
                let z = 3 - x - y
                let cost = abs(Self.pick(x, a, b, d) - padNote[0]) + abs(Self.pick(y, a, b, d) - padNote[1])
                    + abs(Self.pick(z, a, b, d) - padNote[2])
                if cost < best { best = cost; pa = x; pb = y; pc = z }
            }
        }
        padNote[0] = Self.pick(pa, a, b, d)
        padNote[1] = Self.pick(pb, a, b, d)
        padNote[2] = Self.pick(pc, a, b, d)
        padNote[3] = window(c.degree + (lush ? 6 : 7), c, 65)
        for k in 0..<4 {
            let f = Self.hz(padNote[k])
            padFreq[2 * k] = f * 0.9954
            padFreq[2 * k + 1] = f * 1.0046
        }

        let x = window(c.degree, c, 52), y = window(c.degree + 2, c, 52), z = window(c.degree + 4, c, 52)
        let lo = min(min(x, y), z), hi = max(max(x, y), z), mid = x + y + z - lo - hi
        arpNotes[0] = lo; arpNotes[1] = mid; arpNotes[2] = hi
        for k in 3..<8 { arpNotes[k] = arpNotes[k - 3] + 12 }

        bassRoot = 31 + ((tonic + SongPlan.semitones(c.degree) - 31) % 12 + 12) % 12
        var next = 31 + ((tonic + SongPlan.semitones(nextChord.degree) - 31) % 12 + 12) % 12
        if next - bassRoot > 6 { next -= 12 } else if bassRoot - next > 6 { next += 12 }
        let nd = nextChord.degree
        if next >= bassRoot {
            bassApproach = next - (SongPlan.semitones(nd) - SongPlan.semitones(nd - 1, raised: c.raised))
        } else {
            bassApproach = next + (SongPlan.semitones(nd + 1, raised: c.raised) - SongPlan.semitones(nd))
        }
    }

    /// A chord tone placed in the octave starting at `low`.
    private func window(_ degree: Int, _ c: Chord, _ low: Int) -> Int {
        low + ((tonic + SongPlan.semitones(degree, raised: c.raised) - low) % 12 + 12) % 12
    }

    @inline(__always)
    private static func pick(_ i: Int, _ a: Int, _ b: Int, _ c: Int) -> Int { i == 0 ? a : i == 1 ? b : c }

    // MARK: DSP helpers

    static func hz(_ midi: Int) -> Double { 440 * pow(2, Double(midi - 69) / 12) }

    /// PolyBLEP: rounds off the steps in saw and pulse waves so they don't alias into a harsh fizz.
    @inline(__always)
    static func blep(_ t: Double, _ dt: Double) -> Double {
        if t < dt { let x = t / dt; return x + x - x * x - 1 }
        if t > 1 - dt { let x = (t - 1) / dt; return x * x + x + x + 1 }
        return 0
    }

    private func nextRandom() -> UInt32 {
        rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5
        return rng
    }

    private func nextNoise() -> Double { Double(nextRandom()) / Double(UInt32.max) * 2 - 1 }
}

/// Attack, decay to a sustain level, and release once the note's gate runs out (one-pole segments).
struct Env {
    private(set) var level = 0.0
    private var stage = 3                     // 0 attack, 1 decay/sustain, 2 release, 3 idle
    private var gate = 0.0
    private let attack: Double, decay: Double, sustain: Double, release: Double

    init(attack: Double, decay: Double, sustain: Double, release: Double, sampleRate: Double) {
        self.attack = 1 - exp(-1 / (attack * sampleRate))
        self.decay = 1 - exp(-1 / (decay * sampleRate))
        self.sustain = sustain
        self.release = exp(-1 / (release * sampleRate))
    }

    var active: Bool { stage != 3 }

    /// Starts a note from wherever the envelope is now (no click), holding for `gate` samples.
    mutating func start(gate samples: Double) {
        stage = 0
        gate = samples
    }

    @inline(__always)
    mutating func tick() -> Double {
        switch stage {
        case 0:
            level += (1.3 - level) * attack
            if level >= 1 { level = 1; stage = 1 }
        case 1:
            level += (sustain - level) * decay
        case 2:
            level *= release
            if level < 0.0002 { level = 0; stage = 3 }
            return level
        default:
            return 0
        }
        gate -= 1
        if gate <= 0 { stage = 2 }
        return level
    }
}

/// Zavalishin's topology-preserving state-variable filter.
struct SVF {
    private var ic1 = 0.0, ic2 = 0.0

    @inline(__always)
    private mutating func tick(_ x: Double, g: Double, k: Double) -> (bp: Double, lp: Double) {
        let a1 = 1 / (1 + g * (g + k)), a2 = g * a1, a3 = g * a2
        let v3 = x - ic2
        let v1 = a1 * ic1 + a2 * v3
        let v2 = ic2 + a2 * ic1 + a3 * v3
        ic1 = 2 * v1 - ic1
        ic2 = 2 * v2 - ic2
        return (v1, v2)
    }

    mutating func lowpass(_ x: Double, g: Double, k: Double) -> Double { tick(x, g: g, k: k).lp }
    mutating func bandpass(_ x: Double, g: Double, k: Double) -> Double { tick(x, g: g, k: k).bp }
}
