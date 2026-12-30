import Foundation

/// The song for one seed, written once before playback starts: a minor key, chord progressions for the
/// verse, pre-chorus and chorus, a two-bar hook with its answer, a verse line and a rising pre-chorus line,
/// all laid out as 8-bar blocks. `SynthCore` plays through the blocks on the audio thread and decides,
/// from the rider's effort, which instruments play them; nothing in here runs on that thread except
/// the small pure helpers (`semitones`).
public struct SongPlan {
    /// A map's mood for its music (theme.json's `music`, by the same names).
    public enum Mood: String { case bright, driving, dark, spacey }

    /// The kinds of 8-bar block a song is built from.
    enum Block: Int, CaseIterable {
        case intro, verseA, verseB, pre, chorusA, chorusB, breakdown, build
    }

    /// A chord as a degree of the natural minor scale (0 = i, 5 = VI, 6 = VII ...). Triads are stacked
    /// from the scale, so the quality comes out right on its own; `raised` sharpens the leading tone,
    /// turning v into the major V of harmonic minor.
    struct Chord: Equatable {
        var degree: Int
        var raised = false
    }

    /// One note of a melody line: a MIDI pitch and a length in 16ths. `midi == 0` means nothing starts here.
    struct Note: Equatable {
        var midi = 0
        var length = 0
    }

    static let barsPerBlock = 8
    static let stepsPerBar = 16
    static let stepsPerBlock = barsPerBlock * stepsPerBar

    /// The running order. After the last block the song goes back to `loopStart`; the intro plays once.
    static let form: [Block] = [.intro, .verseA, .verseB, .pre, .chorusA, .chorusB, .breakdown, .build,
                                .chorusA, .chorusB, .verseA, .verseB, .pre, .chorusA, .chorusB]
    static let loopStart = 1

    let tonic: Int                       // the key, as a pitch class (0 = C); always minor
    let melodyTonic: Int                 // MIDI note the melodies are written around
    private(set) var chords: [Chord]     // [block * barsPerBlock + bar]
    private(set) var melody: [Note]      // [block * stepsPerBlock + step]: the tune (hook, verse line, ...)
    private(set) var answer: [Note]      // [block * stepsPerBlock + step]: the bell's replies to the lead
    let arpVerse: [Int]                  // 16 indices into the chord's arpeggio notes
    let arpChorus: [Int]
    let leadTone: Int                    // 0: three detuned saws, 1: two saws over a square an octave down
    let fillSeed: Int
    let tresilloBass: Bool               // verses ride a 3-3-2 bass instead of octave eighths

    /// `mood` (a map's theme.json `music`) narrows the keys and chords the seed picks from: `dark` keeps to low keys and
    /// the brooding progressions (with the raised fifth), `bright` to high keys and progressions that lift, `spacey` to
    /// open, floating ones; `driving` (or none) is the full set, as every built-in map has it.
    init(seed: UInt64, mood: Mood? = nil) {
        var rng = SongRNG(seed: seed)
        let keys: [Int] = switch mood {
        case .dark: [2, 0, 1, 11]                      // D, C, C#, B minor: low
        case .bright: [9, 4, 7, 6]                     // A, E, G, F# minor: high
        case .spacey: [4, 11, 6, 9]                    // E, B, F#, A minor
        case .driving?, nil: [9, 4, 2, 0, 7, 11, 5, 6, 1]          // A, E, D, C, G, B, F, F#, C# minor
        }
        tonic = keys[Int(seed % UInt64(keys.count))]
        melodyTonic = 56 + (tonic - 8 + 12) % 12         // G#3 ... G4: the hook sits above the arpeggio, around A4-A5

        let i = Chord(degree: 0), iv = Chord(degree: 3), v = Chord(degree: 4), V = Chord(degree: 4, raised: true)
        let III = Chord(degree: 2), VI = Chord(degree: 5), VII = Chord(degree: 6)
        let choruses: [[Chord]] = [
            [i, VI, III, VII], [VI, VII, v, i], [i, VII, VI, VII], [i, iv, VI, V],
            [VI, III, VII, i], [i, III, VII, VI], [i, VI, iv, VII],
        ]
        let verses: [[Chord]] = [[i, VI, i, VII], [i, v, VI, III], [i, iv, i, VI], [VI, i, VI, VII], [i, VII, iv, VI]]
        let pres: [[Chord]] = [[iv, v, VI, VII], [VI, VII, iv, V], [iv, VI, VII, VII], [VI, iv, VII, V]]
        // Each mood's own pick of the progressions above (indices into them).
        let (cs, vs, ps): ([Int], [Int], [Int]) = switch mood {
        case .dark: ([3, 6, 1], [2, 0], [1, 3])               // i iv VI V, i VI iv VII, VI VII v i…
        case .bright: ([4, 0, 2], [3, 0], [0, 2])             // VI III VII i, i VI III VII…
        case .spacey: ([5, 0, 4], [1, 3], [2, 0])             // i III VII VI…
        case .driving?, nil: (Array(choruses.indices), Array(verses.indices), Array(pres.indices))
        }
        let cp = choruses[cs[rng.int(cs.count)]]
        var vp = verses[vs[rng.int(vs.count)]]
        if vp == cp { vp = verses[(verses.firstIndex(of: vp)! + 1) % verses.count] }
        let pp = pres[ps[rng.int(ps.count)]]

        let arps: [[Int]] = [
            [0, 1, 2, 3, 1, 2, 3, 4, 2, 3, 4, 5, 3, 4, 5, 6],   // climbing
            [0, 2, 1, 3, 2, 4, 3, 5, 0, 2, 1, 3, 2, 4, 3, 5],   // broken thirds
            [0, 3, 1, 3, 2, 3, 1, 3, 0, 3, 1, 3, 2, 3, 4, 3],   // pedal on the octave
            [0, 1, 2, 3, 4, 5, 4, 3, 2, 1, 0, 1, 2, 3, 4, 5],   // up and down
            [0, 2, 4, 2, 1, 3, 5, 3, 0, 2, 4, 2, 1, 3, 5, 3],
        ]
        let a = rng.int(arps.count)
        arpVerse = arps[a]
        arpChorus = arps[(a + 1 + rng.int(arps.count - 1)) % arps.count]
        leadTone = rng.int(2)
        fillSeed = rng.int(4)
        tresilloBass = rng.int(2) == 0

        let blocks = Block.allCases.count
        chords = Array(repeating: i, count: blocks * Self.barsPerBlock)
        melody = Array(repeating: Note(), count: blocks * Self.stepsPerBlock)
        answer = Array(repeating: Note(), count: blocks * Self.stepsPerBlock)
        for block in Block.allCases {
            for bar in 0..<Self.barsPerBlock {
                let c: Chord
                switch block {
                case .intro, .breakdown: c = cp[bar / 2]              // the chorus chords, half speed
                case .verseA, .verseB: c = vp[bar / 2]
                case .pre: c = pp[bar / 2]
                case .chorusA, .chorusB, .build: c = cp[bar % 4]       // a chord a bar
                }
                chords[block.rawValue * Self.barsPerBlock + bar] = c
            }
        }

        // The hook: two bars over the first two chorus chords, then an answering bar and a final cadence.
        let hook = Self.writeHook(over: cp[0], cp[1], rng: &rng)
        let hookA = hook.filter { $0.step < 16 }
        let hookEnd = hook.last!.degree
        let lift = hook.map(\.degree).max()! <= 11 ? 2 : 1     // the last time round, the hook goes up a third
        let response = Self.writeEnding(from: hookA.last!.degree, landing: cp[3], onRoot: true, floor: 4,
                                        rhythm: Self.endingRhythms[rng.int(Self.endingRhythms.count)], rng: &rng)
        let cadence = Self.writeEnding(from: hookEnd + lift, landing: cp[3], onRoot: false, floor: 4,
                                       rhythm: Self.cadenceRhythms[rng.int(Self.cadenceRhythms.count)], rng: &rng)

        // The verse line: lower and sparser, two bars a chord.
        let verse = Self.writeVerse(over: vp[0], rng: &rng)
        let verseA = verse.filter { $0.step < 16 }
        let verseEnd = Self.writeEnding(from: verseA.last!.degree, landing: vp[3], onRoot: true, floor: 1,
                                        rhythm: Self.verseEndings[rng.int(Self.verseEndings.count)], rng: &rng)
        let verseTwist = Self.writeEnding(from: verseA.last!.degree + 1, landing: vp[2], onRoot: false, floor: 1,
                                          rhythm: Self.verseEndings[rng.int(Self.verseEndings.count)], rng: &rng)
        let verseHome = Self.writeEnding(from: verseA.last!.degree, landing: vp[3], onRoot: false, floor: 1,
                                         rhythm: Self.cadenceRhythms[rng.int(Self.cadenceRhythms.count)], rng: &rng)

        // The pre-chorus: a one-bar figure that climbs a step each time it comes round.
        let cell = Self.writePreCell(over: pp[0], rng: &rng)
        let cellTop = cell.last!.degree

        func at(_ tones: [Tone], bar: Int, shift: Int = 0) -> [Tone] {
            tones.map { Tone(step: $0.step + bar * 16, length: $0.length, degree: $0.degree + shift, strong: $0.strong) }
        }
        func held(_ degree: Int, bar: Int, length: Int) -> [Tone] {
            [Tone(step: bar * 16, length: length, degree: degree, strong: true)]
        }
        var lines = [[Tone]](repeating: [], count: blocks)
        lines[Block.intro.rawValue] = at(hook, bar: 4) + at(hookA, bar: 6) + at(response, bar: 7)
        lines[Block.verseA.rawValue] = at(verse, bar: 0) + at(verse, bar: 2) + at(verse, bar: 4)
            + at(verseA, bar: 6) + at(verseEnd, bar: 7)
        lines[Block.verseB.rawValue] = at(verse, bar: 0) + at(verse, bar: 2) + at(verseA, bar: 4)
            + at(verseTwist, bar: 5) + at(verseA, bar: 6) + at(verseHome, bar: 7)
        lines[Block.pre.rawValue] = at(cell, bar: 0) + held(cellTop, bar: 1, length: 8)
            + at(cell, bar: 2, shift: 1) + held(cellTop + 1, bar: 3, length: 8)
            + at(cell, bar: 4, shift: 2) + held(cellTop + 2, bar: 5, length: 8)
            + at(cell, bar: 6, shift: 3) + held(cellTop + 4, bar: 7, length: 12)
        let chorusA = at(hook, bar: 0) + at(hookA, bar: 2) + at(response, bar: 3)
            + at(hook, bar: 4) + at(hookA, bar: 6) + at(response, bar: 7)
        lines[Block.chorusA.rawValue] = chorusA
        lines[Block.chorusB.rawValue] = at(hook, bar: 0) + at(hookA, bar: 2) + at(response, bar: 3)
            + at(hook, bar: 4, shift: lift) + at(hookA, bar: 6, shift: lift) + at(cadence, bar: 7)
        lines[Block.breakdown.rawValue] = chorusA
        lines[Block.build.rawValue] = at(hookA, bar: 0) + at(hookA, bar: 2) + at(hookA, bar: 4) + at(hookA, bar: 6, shift: lift)
        for block in Block.allCases { realize(lines[block.rawValue], in: block) }

        // The bell answers the lead in the gaps the hook leaves at the end of its phrases.
        let answerShape = rng.int(3)
        for block in [Block.chorusA, .chorusB] {
            for (n, bar) in [1, 3, 5, 7].enumerated() where !(block == .chorusB && bar == 7) {
                writeAnswer(block: block, bar: bar, shape: (answerShape + n) % 3)
            }
        }
    }

    // MARK: Theory

    /// Semitones above the tonic for a degree of the natural minor scale (any octave).
    @inline(__always)
    static func semitones(_ degree: Int, raised: Bool = false) -> Int {
        let octave = degree >= 0 ? degree / 7 : (degree - 6) / 7
        let s: Int
        switch degree - octave * 7 {
        case 0: s = 0
        case 1: s = 2
        case 2: s = 3
        case 3: s = 5
        case 4: s = 7
        case 5: s = 8
        default: s = raised ? 11 : 10
        }
        return octave * 12 + s
    }

    static func isChordTone(_ degree: Int, _ c: Chord) -> Bool {
        let x = ((degree - c.degree) % 7 + 7) % 7
        return x == 0 || x == 2 || x == 4
    }

    /// The nearest chord tone, leaning the way the melody is moving.
    static func snap(_ degree: Int, to c: Chord, toward dir: Int) -> Int {
        let pref = dir >= 0 ? 1 : -1
        for dist in 0...3 {
            if isChordTone(degree + pref * dist, c) { return degree + pref * dist }
            if isChordTone(degree - pref * dist, c) { return degree - pref * dist }
        }
        return degree
    }

    /// Notes that rub against the chord if held: a semitone above a chord tone, or a tritone off the root.
    static func clashes(_ degree: Int, _ c: Chord) -> Bool {
        let s = semitones(degree, raised: c.raised)
        for t in [c.degree, c.degree + 2, c.degree + 4] {
            let d = ((s - semitones(t, raised: c.raised)) % 12 + 12) % 12
            if d == 1 { return true }
        }
        return ((s - semitones(c.degree, raised: c.raised)) % 12 + 12) % 12 == 6
    }

    // MARK: Writing melodies

    /// A melody note before it meets the chords: a scale degree above `melodyTonic`, placed in 16ths.
    struct Tone {
        var step: Int
        var length: Int
        var degree: Int
        var strong: Bool
    }

    // Rhythms as (start, length) in 16ths within a bar.
    static let hookRhythms: [[(Int, Int)]] = [
        [(0, 2), (2, 2), (4, 2), (6, 4), (10, 2), (12, 4)],
        [(0, 3), (3, 3), (6, 2), (8, 2), (10, 2), (12, 4)],
        [(0, 2), (2, 1), (3, 3), (6, 2), (8, 4), (12, 2), (14, 2)],
        [(0, 4), (4, 2), (6, 2), (8, 3), (11, 3), (14, 2)],
        [(0, 3), (3, 3), (6, 4), (10, 2), (12, 2), (14, 2)],
        [(2, 2), (4, 2), (6, 2), (8, 4), (12, 4)],
        [(0, 2), (2, 2), (4, 4), (8, 2), (10, 2), (12, 4)],   // two matching cells: the second repeats the first's shape
    ]
    static let endingRhythms: [[(Int, Int)]] = [
        [(0, 2), (2, 2), (4, 4), (8, 8)],
        [(0, 3), (3, 3), (6, 10)],
        [(0, 2), (2, 2), (4, 2), (6, 10)],
        [(0, 6), (6, 2), (8, 8)],
        [(0, 4), (4, 4), (8, 8)],
    ]
    static let cadenceRhythms: [[(Int, Int)]] = [
        [(0, 2), (2, 2), (4, 12)],
        [(0, 4), (4, 12)],
        [(0, 3), (3, 3), (6, 10)],
        [(0, 2), (2, 2), (4, 4), (8, 8)],
    ]
    static let verseRhythms: [[(Int, Int)]] = [
        [(0, 4), (4, 2), (6, 6), (12, 2), (14, 2)],
        [(2, 2), (4, 4), (8, 2), (10, 6)],
        [(0, 6), (6, 2), (8, 8)],
        [(0, 2), (2, 2), (4, 4), (10, 2), (12, 4)],
        [(0, 3), (3, 3), (6, 2), (8, 8)],
    ]
    static let verseEndings: [[(Int, Int)]] = [
        [(0, 12)],
        [(0, 4), (4, 10)],
        [(0, 2), (2, 2), (4, 8)],
        [(0, 8), (10, 2), (12, 4)],
    ]
    static let preRhythms: [[(Int, Int)]] = [
        [(0, 2), (2, 2), (4, 2), (6, 2), (8, 8)],
        [(0, 3), (3, 3), (6, 2), (8, 8)],
        [(0, 2), (2, 2), (4, 4), (8, 8)],
        [(0, 4), (4, 2), (6, 2), (8, 8)],
    ]

    /// Walks a line over a rhythm: mostly steps, the odd leap, shaped as an arch that peaks at `peak`
    /// (0…1 through the line), and landing on chord tones on the beats and on anything held.
    static func walk(_ rhythm: [(Int, Int)], chords: (Int) -> Chord, start: Int, range: ClosedRange<Int>,
                     peak: Double, rng: inout SongRNG) -> [Tone] {
        var tones: [Tone] = []
        var d = start
        var repeats = 0
        for (n, (s, len)) in rhythm.enumerated() {
            var dir = 1
            if n > 0 {
                dir = Double(n) / Double(max(rhythm.count - 1, 1)) < peak ? 1 : -1
                if rng.chance(0.2) { dir = -dir }
                let r = rng.unit()
                var size = r < 0.2 ? 0 : r < 0.68 ? 1 : r < 0.9 ? 2 : r < 0.97 ? 3 : 4
                if size == 0 && repeats >= 1 { size = 1 }
                repeats = size == 0 ? repeats + 1 : 0
                d += dir * size
                if d > range.upperBound { d = range.upperBound - (d - range.upperBound) }
                if d < range.lowerBound { d = range.lowerBound + (range.lowerBound - d) }
            }
            let strong = s % 8 == 0 || len >= 3 || n == rhythm.count - 1
            let c = chords(s / 16)
            if strong || clashes(d, c) { d = snap(d, to: c, toward: dir) }
            if tones.count >= 2 && d == tones[tones.count - 1].degree && d == tones[tones.count - 2].degree {
                d = moveOff(d, c, dir: dir, strong: strong, range: range)
            }
            tones.append(Tone(step: s, length: len, degree: d, strong: strong))
        }
        return tones
    }

    /// A third note in a row on the same pitch: step (or, on a beat, jump to the next chord tone) away.
    static func moveOff(_ d: Int, _ c: Chord, dir: Int, strong: Bool, range: ClosedRange<Int>) -> Int {
        var up = d + 1, down = d - 1
        if strong || clashes(up, c) { up = chordTone(above: d, c) }
        if strong || clashes(down, c) { down = chordTone(below: d, c) }
        if !range.contains(up) { return down }
        if !range.contains(down) { return up }
        return dir >= 0 ? up : down
    }

    /// Two bars that should stick: a busy first bar, a second that lands on a long note left hanging
    /// (the third or fifth, not the root) for the answer to resolve.
    static func writeHook(over c0: Chord, _ c1: Chord, rng: inout SongRNG) -> [Tone] {
        let r = rng.int(hookRhythms.count)
        let rhythm = hookRhythms[r] + endingRhythms[rng.int(endingRhythms.count)].map { ($0.0 + 16, $0.1) }
        let starts = (6...9).filter { isChordTone($0, c0) }
        let start = starts[rng.int(starts.count)]
        var tones = walk(rhythm, chords: { $0 == 0 ? c0 : c1 }, start: start, range: 4...11,
                         peak: [0.35, 0.5, 0.65][rng.int(3)], rng: &rng)
        if r == hookRhythms.count - 1 {
            // Make the second cell a sequence of the first: same shape, moved.
            let shift = [1, 2, -1, 0][rng.int(4)]
            for k in 0..<3 {
                var d = min(tones[k].degree + shift, 11)
                if tones[k + 3].strong { d = snap(d, to: c0, toward: shift) }
                tones[k + 3].degree = d
            }
        }
        // Leave the last note open: the third or fifth of the chord, not its root.
        var last = tones[tones.count - 1]
        if (last.degree - c1.degree) % 7 == 0 {
            let prev = tones[tones.count - 2].degree
            let up = last.degree + 2, down = last.degree - 3
            last.degree = abs(up - prev) <= abs(down - prev) && up <= 11 ? up : down
        }
        tones[tones.count - 1] = last
        return tones
    }

    /// A bar that answers: steps down from `from` and lands on the chord's root (or the nearest
    /// chord tone to the tonic for a cadence) on a long note.
    static func writeEnding(from: Int, landing c: Chord, onRoot: Bool, floor: Int, rhythm: [(Int, Int)],
                            rng: inout SongRNG) -> [Tone] {
        var target: Int
        if onRoot {
            // The root two to eight steps below where the bar starts, unless that drops out of range.
            target = c.degree
            while target + 7 <= from - 2 { target += 7 }
            while target > from - 2 { target -= 7 }
            if target < floor { target += 7 }
        } else {
            target = snap(7, to: c, toward: -1)
        }
        // Start on a chord tone next to where the last bar left off, and at least a couple of steps above
        // the landing note, so the bar falls into it rather than sitting on one pitch.
        var top = rng.chance(0.5) ? chordTone(above: from, c) : chordTone(below: from, c)
        if top - target < 2 { top = target + (rhythm.count >= 3 ? 4 : 2) }
        var tones: [Tone] = []
        var prev = Int.min
        for (n, (s, len)) in rhythm.enumerated() {
            let last = n == rhythm.count - 1
            let strong = s % 8 == 0 || len >= 3 || last
            var d = target
            if !last {
                let t = Double(n) / Double(rhythm.count - 1)
                d = top - Int((Double(top - target) * t).rounded())
                if strong { d = snap(d, to: c, toward: -1) }
                if d == prev { d = strong ? chordTone(below: d, c) : d - 1 }
                if d <= target { d = strong ? chordTone(above: target, c) : target + 1 }
            }
            tones.append(Tone(step: s, length: len, degree: d, strong: strong))
            prev = d
        }
        return tones
    }

    static func chordTone(below d: Int, _ c: Chord) -> Int {
        var x = d - 1
        while !isChordTone(x, c) { x -= 1 }
        return x
    }

    static func chordTone(above d: Int, _ c: Chord) -> Int {
        var x = d + 1
        while !isChordTone(x, c) { x += 1 }
        return x
    }

    static func writeVerse(over c: Chord, rng: inout SongRNG) -> [Tone] {
        let rhythm = verseRhythms[rng.int(verseRhythms.count)]
            + verseEndings[rng.int(verseEndings.count)].map { ($0.0 + 16, $0.1) }
        let starts = (3...6).filter { isChordTone($0, c) }
        return walk(rhythm, chords: { _ in c }, start: starts[rng.int(starts.count)], range: 1...9, peak: 0.45, rng: &rng)
    }

    /// A short figure that only climbs; the pre-chorus repeats it a step higher every two bars.
    static func writePreCell(over c: Chord, rng: inout SongRNG) -> [Tone] {
        let rhythm = preRhythms[rng.int(preRhythms.count)]
        let starts = (1...4).filter { isChordTone($0, c) }
        var d = starts[rng.int(starts.count)]
        var tones: [Tone] = []
        for (n, (s, len)) in rhythm.enumerated() {
            let strong = s % 8 == 0 || n == rhythm.count - 1
            if n > 0 {
                let last = tones[n - 1].degree
                d = last + (rng.chance(0.7) ? 1 : 2)
                if strong || clashes(d, c) {
                    d = snap(d, to: c, toward: 1)
                    if d <= last { d = chordTone(above: last, c) }
                }
            }
            tones.append(Tone(step: s, length: len, degree: d, strong: strong))
        }
        return tones
    }

    /// Fits a line to a block's chords and writes it out as MIDI notes.
    private mutating func realize(_ tones: [Tone], in block: Block) {
        var prev = 0, last1 = 0, last2 = 0, phrase = -1
        for t in tones where t.step < Self.stepsPerBlock {
            if t.step / 32 != phrase {
                // Each two-bar phrase is fitted on its own, so a hook over the same chords comes out the same.
                phrase = t.step / 32
                prev = t.degree; last1 = Int.min; last2 = Int.max
            }
            let c = chords[block.rawValue * Self.barsPerBlock + t.step / 16]
            var d = t.degree
            if t.strong || (t.length >= 2 && Self.clashes(d, c)) { d = Self.snap(d, to: c, toward: d - prev) }
            if d == last1 && d == last2 { d = Self.moveOff(d, c, dir: t.degree - prev, strong: t.strong, range: 1...14) }
            last2 = last1
            last1 = d
            prev = t.degree
            let length = min(t.length, Self.stepsPerBlock - t.step)
            melody[block.rawValue * Self.stepsPerBlock + t.step] = Note(midi: melodyTonic + Self.semitones(d, raised: c.raised), length: length)
        }
    }

    /// A short bell figure in the second half of a bar, in the space after the lead's last note.
    private mutating func writeAnswer(block: Block, bar: Int, shape: Int) {
        let base = block.rawValue * Self.stepsPerBlock + bar * 16
        var last = -1
        for s in 0..<16 where melody[base + s].midi > 0 { last = s }
        let start = max(8, (last + 3) & ~1)
        guard start <= 12 else { return }
        let c = chords[block.rawValue * Self.barsPerBlock + bar]
        let count = (16 - start + 1) / 2
        var falling: [Int] = [Self.snap(13, to: c, toward: -1)]
        while falling.count < max(count, 3) { falling.append(Self.chordTone(below: falling[falling.count - 1], c)) }
        let tones: [Int]
        switch shape {
        case 1: tones = falling[0..<count].reversed()                                       // climbing to the top
        case 2: tones = Array([falling[1], falling[0], falling[1], falling[2]][0..<count])  // up and back
        default: tones = Array(falling[0..<count])                                          // falling from the top
        }
        var s = start, n = 0
        while s < 16 {
            let len = s + 2 >= 16 ? 16 - s : 2
            answer[base + s] = Note(midi: melodyTonic + Self.semitones(tones[n], raised: c.raised), length: len)
            s += 2
            n += 1
        }
    }
}

/// SplitMix64, so a seed always writes the same song.
struct SongRNG {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x2545_F491_4F6C_DD1D &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func int(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    mutating func chance(_ p: Double) -> Bool { unit() < p }
}
