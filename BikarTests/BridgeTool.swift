import Foundation
import simd
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The bake's bridge builders (BikarTests/BridgeBake.swift): a real city's bridges drawn from its data and a look per
/// bridge, which the bake writes as models where they stand. They're the tool that makes a city's bridge files, and
/// name no bridge: which look a bridge has, by (part of) its name in the city's data, and where the railway bridges
/// with footbridges are, is the map's own (`Maps/<map>/tools/bridges.json`, `BridgeLooks`).
///
/// Arch bridges share one builder (`Landmarks.archBridge`) and differ by their look: their paint and stone, widths,
/// spans, spandrels, parapets, lamps and what stands on them. Every one has its footways, kerbs, parapets, lamp
/// standards, granite piers with cutwaters down to the river bed and abutments where it meets the embankment. Beside
/// them: a suspension bridge (its deck along the ride's road, its towers and cables), a cable-stayed one, lattice and
/// plated railway bridges, plain decks on piers, and a stone bridge over a lake.

extension Landmarks {
    /// A crossing of water as the bridge builders take it: where the deck and the water are along the road (as
    /// `Crossing`), and how it's built (`style`: an arch look's id, `suspension`, `lake` for a stone bridge over a lake,
    /// or empty for the ridden default; `BridgeLooks.Ridden`).
    struct BridgeCrossing: Sendable {
        var s0: Double
        var s1: Double
        var wa: Double
        var wb: Double
        var mid: Double
        var style: String
        /// The arch look's carriageway and outer edge, over the road's half width.
        var carriage: Float = 2
        var outside: Float = 3.5
        var extras = false
    }

    fileprivate static func bc(_ hex: UInt32, _ k: Float = 1) -> SIMD3<Float> { Atmosphere.lin(hex, k) }

    /// How one of the river's arch bridges looks: its paint and stone, its widths, its spans, and what stands on it.
    struct ArchLook {
        enum Spandrel: String { case gothic, posts, lattice, roundels, plated, solid }
        enum Parapet: String { case balustrade, lattice, solid }
        enum Lamp: String { case none, triple, double, single, plain }
        /// What stands on it: shields on the piers and statues at the ends, obelisks at the ends, figures on the piers,
        /// roundels on the piers.
        enum Extra: String { case none, shieldsAndStatues = "shields-and-statues", obelisks, pierFigures = "pier-figures", pierRoundels = "pier-roundels" }
        var paint: SIMD3<Float>
        var trim: SIMD3<Float>
        var parapetCol: SIMD3<Float>
        var stone: SIMD3<Float>
        var lampCol: SIMD3<Float>
        /// Centre line to the outer face, and to the kerb.
        var halfWidth: Float
        var carriage: Float
        /// Relative span lengths, bank to bank, and the piers' thickness along the bridge.
        var spans: [Float]
        var pier: Float
        /// The arches spring this far above the water, or (if set) this far below the deck at the pier: haunched girders.
        var springUp: Float
        var springBelowDeck: Float = 0
        /// The deck's edge (fascia) depth, and the arch rib's depth at the crown.
        var depth: Float
        var rib: Float
        /// A bridge you don't ride: how far its deck rises mid-river above the banks.
        var crown: Float
        var spandrel: Spandrel
        var parapet: Parapet
        var lamp: Lamp
        /// Lamps stand over the piers and abutments, and mid-span on spans longer than this.
        var lampSpacing: Float
        var innerRibs: Int
        var ribEdge: SIMD3<Float>? = nil
        /// Open underneath between edge girders this wide, rather than a closed soffit.
        var edgeGirder: Float = 0
        var roundCutwater = false
        var extra: Extra = .none
        /// A railway: a ballast deck from parapet to parapet instead of a roadway and footways.
        var trackBed: SIMD3<Float>? = nil
        /// How far the abutments reach inland from the water.
        var abutment: Float = 16
        var abutmentCol: SIMD3<Float>? = nil
    }

    // MARK: The builder

    /// An arch bridge `length` metres long whose river runs from `water.0` to `water.1` metres along it. `frame`
    /// gives the deck (road level) anywhere along it; only the stretch `range` is drawn (a ridden bridge is built a
    /// chunk at a time: each arch, pier and lamp by the chunk its middle falls in). `roadFrom` > 0 leaves the middle
    /// of the roadway to the ride's own road surface. `light` hears of each lamp head.
    static func archBridge(_ k: inout Landmarks.Kit, _ look: ArchLook, length: Float, water: (Float, Float), wl: Float, roadFrom: Float,
                           range: (Float, Float), frame: (Float) -> DeckFrame, ground: (Float, Float) -> Float,
                           underpass: ((DeckFrame) -> Bool)? = nil, light: ((SIMD3<Float>, DeckFrame, Float) -> Void)? = nil) {
        let (fa, fb) = water
        let hwd = look.halfWidth
        let bed = wl - 7.5
        // What stands off either end belongs to the stretch that holds that end.
        func keep(_ s: Float) -> Bool { (s >= range.0 || range.0 <= 0) && (s < range.1 || range.1 >= length) }
        // Spans and piers, bank to bank.
        let n = look.spans.count
        let weights = look.spans.reduce(0, +)
        let clearRiver = max(fb - fa - Float(n - 1) * look.pier, 10)
        var arches: [(l: Float, r: Float)] = []
        var piers: [Float] = []
        var at = fa
        for (i, wgt) in look.spans.enumerated() {
            let len = clearRiver * wgt / weights
            arches.append((at, at + len))
            at += len
            if i < n - 1 { piers.append(at + look.pier / 2); at += look.pier }
        }
        func spring(_ s: Float) -> Float {
            let up = wl + look.springUp
            guard look.springBelowDeck > 0 else { return up }
            return max(frame(s).p.y - look.springBelowDeck, wl + 0.8)
        }
        let tarmac = bc(0x45474D), kerbCol = bc(0xC8C4BA), pave = bc(0xA9A59E), under = bc(0x383E3C)
        let undersideY: Float = look.edgeGirder > 0 ? -1.0 : -look.depth

        // The deck: roadway, kerbs and footways, the edge with its cornice, the parapets.
        var s = range.0
        while s < range.1 - 0.01 {
            let s1 = min(s + 4, range.1)
            let f0 = frame(s), f1 = frame(s1)
            func q(_ f: DeckFrame, _ o: Float, _ dy: Float) -> SIMD3<Float> { f.at(o, f.p.y + dy) }
            let pin = hwd - 0.35
            if let bedCol = look.trackBed {
                k.props.panel(q(f0, -pin, 0.05), q(f0, pin, 0.05), q(f1, -pin, 0.05), q(f1, pin, 0.05), bedCol)
            } else if roadFrom <= 0 {
                k.props.panel(q(f0, -look.carriage, 0.02), q(f0, look.carriage, 0.02), q(f1, -look.carriage, 0.02), q(f1, look.carriage, 0.02), tarmac)
            }
            for sd: Float in [-1, 1] {
                let kc = sd * look.carriage, pi = sd * pin, o = sd * hwd
                if look.trackBed == nil {
                    if roadFrom > 0, look.carriage > roadFrom + 0.1 {
                        k.props.panel(q(f0, sd * roadFrom, 0.02), q(f1, sd * roadFrom, 0.02), q(f0, kc, 0.02), q(f1, kc, 0.02), tarmac)
                    }
                    k.props.panel(q(f0, kc, -0.05), q(f1, kc, -0.05), q(f0, kc, 0.16), q(f1, kc, 0.16), kerbCol)
                    k.props.panel(q(f0, kc, 0.16), q(f1, kc, 0.16), q(f0, pi, 0.16), q(f1, pi, 0.16), pave)
                }
                // The edge: fascia, then a cornice standing a little proud.
                k.props.panel(q(f0, o, -look.depth), q(f1, o, -look.depth), q(f0, o, -0.3), q(f1, o, -0.3), look.paint)
                let oc = sd * (hwd + 0.14)
                k.props.panel(q(f0, oc, -0.36), q(f1, oc, -0.36), q(f0, oc, 0.2), q(f1, oc, 0.2), look.trim)
                k.props.panel(q(f0, o, 0.2), q(f1, o, 0.2), q(f0, oc, 0.2), q(f1, oc, 0.2), look.trim)
                k.props.panel(q(f0, o, -0.36), q(f1, o, -0.36), q(f0, oc, -0.36), q(f1, oc, -0.36), look.trim * 0.7)
                switch look.parapet {
                case .solid:
                    k.props.panel(q(f0, pi, 0.1), q(f1, pi, 0.1), q(f0, pi, 1.1), q(f1, pi, 1.1), look.parapetCol * 0.9)
                    k.props.panel(q(f0, o, 0.2), q(f1, o, 0.2), q(f0, o, 1.1), q(f1, o, 1.1), look.parapetCol)
                    k.props.panel(q(f0, pi - sd * 0.06, 1.1), q(f1, pi - sd * 0.06, 1.1), q(f0, o + sd * 0.08, 1.16), q(f1, o + sd * 0.08, 1.16), look.trim)
                case .balustrade, .lattice:
                    // A low plinth and a top rail with balusters (or a lattice) between.
                    k.props.panel(q(f0, pi, 0.1), q(f1, pi, 0.1), q(f0, pi, 0.42), q(f1, pi, 0.42), look.parapetCol * 0.88)
                    k.props.panel(q(f0, pi, 0.42), q(f1, pi, 0.42), q(f0, o, 0.42), q(f1, o, 0.42), look.parapetCol)
                    k.props.panel(q(f0, o, 0.2), q(f1, o, 0.2), q(f0, o, 0.42), q(f1, o, 0.42), look.parapetCol)
                    let m = sd * (hwd - 0.17)
                    k.props.beam(q(f0, m, 1.08), q(f1, m, 1.08), width: 0.17, look.parapetCol)
                    let count = max(Int(((s1 - s) / 1.0).rounded()), 1)
                    for b in 0..<count {
                        let u0 = Float(b) / Float(count), u1 = Float(b + 1) / Float(count)
                        let fa0 = DeckFrame.mix(f0, f1, u0), fa1 = DeckFrame.mix(f0, f1, u1)
                        if look.parapet == .balustrade {
                            k.props.beam(q(fa0, m, 0.42), q(fa0, m, 1.0), width: 0.11, look.parapetCol)
                        } else {
                            k.props.beam(q(fa0, m, 0.45), q(fa1, m, 1.0), width: 0.07, look.parapetCol)
                            k.props.beam(q(fa0, m, 1.0), q(fa1, m, 0.45), width: 0.07, look.parapetCol)
                        }
                    }
                }
            }
            k.props.panel(q(f0, -hwd, undersideY), q(f0, hwd, undersideY), q(f1, -hwd, undersideY), q(f1, hwd, undersideY), under)
            s = s1
        }

        // The arches: segmental, springing from the piers, the rib on each face, the spandrel above it and the soffit.
        for a in arches where keep((a.l + a.r) / 2) {
            let c = (a.r - a.l) / 2, m = (a.l + a.r) / 2
            let sp = (spring(a.l) + spring(a.r)) / 2
            let crownI = frame(m).p.y - look.depth - look.rib
            let rise = max(crownI - sp, 0.8)
            let big = (c * c + rise * rise) / (2 * rise)
            func yI(_ s: Float) -> Float { let x = s - m; return sp + sqrt(max(big * big - x * x, 0)) - (big - rise) }
            func yE(_ s: Float, _ top: Float) -> Float { let x = (s - m) / c; return min(yI(s) + look.rib * (1 + 0.7 * x * x), top) }
            let segs = max(10, Int(2 * c / 3.5))
            var prev: (f: DeckFrame, yi: Float, ye: Float, top: Float)?
            for j in 0...segs {
                let sj = a.l + (a.r - a.l) * Float(j) / Float(segs)
                let fj = frame(sj)
                let top = fj.p.y - look.depth
                let yi = yI(sj), ye = yE(sj, top)
                if let p = prev {
                    for sd: Float in [-1, 1] {
                        let o = sd * hwd
                        k.props.panel(p.f.at(o, p.yi), fj.at(o, yi), p.f.at(o, p.ye), fj.at(o, ye), look.paint)
                        if let edge = look.ribEdge {
                            let oe = o + sd * 0.05
                            k.props.panel(p.f.at(oe, p.ye - 0.16), fj.at(oe, ye - 0.16), p.f.at(oe, p.ye), fj.at(oe, ye), edge)
                        }
                        switch look.spandrel {
                        case .solid, .plated:
                            k.props.panel(p.f.at(o, p.ye), fj.at(o, ye), p.f.at(o, p.top), fj.at(o, top), look.paint)
                        default:
                            // Open spandrels: the shadowed inside, seen between the posts.
                            let oi = sd * (hwd - 0.55)
                            k.props.panel(p.f.at(oi, p.ye), fj.at(oi, ye), p.f.at(oi, p.top), fj.at(oi, top), look.paint * 0.3)
                        }
                    }
                    if look.edgeGirder > 0 {
                        let e = hwd - look.edgeGirder
                        for sd: Float in [-1, 1] {
                            k.props.panel(p.f.at(sd * hwd, p.yi), p.f.at(sd * e, p.yi), fj.at(sd * hwd, yi), fj.at(sd * e, yi), look.paint * 0.8)
                            k.props.panel(p.f.at(sd * e, p.yi), fj.at(sd * e, yi), p.f.at(sd * e, p.f.p.y - 1.0), fj.at(sd * e, fj.p.y - 1.0), look.paint * 0.7)
                        }
                    } else {
                        k.props.panel(p.f.at(-hwd, p.yi), p.f.at(hwd, p.yi), fj.at(-hwd, yi), fj.at(hwd, yi), under * 1.2)
                        for i in 0..<look.innerRibs {
                            let o = -hwd + 2 * hwd * Float(i + 1) / Float(look.innerRibs + 1)
                            k.props.beam(p.f.at(o, p.yi - 0.25), fj.at(o, yi - 0.25), width: 0.5, look.paint * 0.8)
                        }
                    }
                }
                prev = (fj, yi, ye, top)
            }
            // The spandrel's ironwork on each face: posts, and Gothic arcading, a lattice or gilded roundels between.
            guard look.spandrel != .solid else { continue }
            let pitch: Float = look.spandrel == .plated ? 3.4 : 2.6
            let count = max(Int((a.r - a.l) / pitch), 2)
            var posts: [(f: DeckFrame, bot: Float, top: Float)] = []
            for i in 1..<count {
                let ps = a.l + (a.r - a.l) * Float(i) / Float(count)
                let fp = frame(ps)
                let top = fp.p.y - look.depth
                posts.append((fp, yE(ps, top), top))
            }
            for sd: Float in [-1, 1] {
                let o = sd * (hwd + 0.03)
                for (i, pst) in posts.enumerated() {
                    guard pst.top - pst.bot > 0.25 else { continue }
                    let plated = look.spandrel == .plated
                    k.props.beam(pst.f.at(o, pst.bot), pst.f.at(o, pst.top), width: plated ? 0.14 : 0.3, plated ? look.paint * 0.82 : look.paint)
                    guard i + 1 < posts.count else { continue }
                    let nx = posts[i + 1]
                    let mf = DeckFrame.mix(pst.f, nx.f, 0.5)
                    switch look.spandrel {
                    case .gothic:
                        let h = min(1.1, min(pst.top - pst.bot, nx.top - nx.bot) * 0.65)
                        guard h > 0.3 else { continue }
                        let ay = (pst.top + nx.top) / 2 - 0.08
                        k.props.beam(pst.f.at(o, pst.top - h), mf.at(o, ay), width: 0.15, look.paint)
                        k.props.beam(mf.at(o, ay), nx.f.at(o, nx.top - h), width: 0.15, look.paint)
                    case .lattice:
                        k.props.beam(pst.f.at(o, pst.bot), nx.f.at(o, nx.top), width: 0.16, look.paint)
                        k.props.beam(pst.f.at(o, pst.top), nx.f.at(o, nx.bot), width: 0.16, look.paint)
                    case .roundels:
                        let bot = (pst.bot + nx.bot) / 2, top = (pst.top + nx.top) / 2
                        let rad = min((top - bot) * 0.36, pitch * 0.3, 0.85)
                        if rad > 0.18 {
                            Landmarks.disc(&k.props, mf.at(o + sd * 0.04, (bot + top) / 2), radius: rad, sides: 10, u: mf.along,
                                           v: SIMD3(0, 1, 0), look.trim)
                        }
                    default: break
                    }
                }
            }
        }

        // Piers: granite from the river bed with cutwaters both sides; above the springing, the pier's head on each face.
        for (pi, sp) in piers.enumerated() where keep(sp) {
            let f = frame(sp)
            let fl = frame(sp - look.pier / 2), fr = frame(sp + look.pier / 2)
            let capY = spring(sp)
            k.props.box(SIMD3(f.p.x, bed, f.p.z), SIMD3(2 * hwd - 0.4, capY - bed, look.pier), yaw: f.yaw, look.stone)
            k.props.box(SIMD3(f.p.x, capY - 0.45, f.p.z), SIMD3(2 * hwd + 0.5, 0.45, look.pier + 0.5), yaw: f.yaw, look.stone * 1.06)
            let twist = atan2(f.r.z, f.r.x)
            let cutTop = max(capY - 0.45, wl + 1.2)
            for sd: Float in [-1, 1] {
                let tip = f.at(sd * hwd, bed)
                if look.roundCutwater {
                    k.props.prism(tip, r0: look.pier / 2, r1: look.pier / 2, height: cutTop - bed, sides: 12, look.stone * 0.97)
                    k.props.prism(tip + SIMD3(0, cutTop - bed, 0), r0: look.pier / 2 + 0.15, r1: look.pier / 2 * 0.8, height: 0.4, sides: 12, look.stone)
                } else if look.extra == .pierFigures {
                    k.props.prism(tip, r0: look.pier / 2, r1: look.pier / 2, height: cutTop - bed, sides: 4, look.stone, twist: twist)
                    // A granite pedestal over the cutwater and one of the bronzes on it, facing out over the river.
                    let ped = f.at(sd * (hwd + 0.9), cutTop)
                    k.props.box(ped, SIMD3(1.9, 1.7, 2.4), yaw: f.yaw, look.stone * 1.04)
                    k.props.box(ped + SIMD3(0, 1.7, 0), SIMD3(2.2, 0.25, 2.7), yaw: f.yaw, look.stone * 1.1)
                    figure(&k, ped + SIMD3(0, 1.95, 0), out: f.r * sd, along: f.along, scale: 1.6, pose: pi * 2 + (sd > 0 ? 1 : 0), bc(0x4A3E2E))
                } else {
                    k.props.prism(tip, r0: look.pier / 2, r1: look.pier / 2, height: cutTop - bed, sides: 4, look.stone, twist: twist)
                    k.props.prism(tip + SIMD3(0, cutTop - bed, 0), r0: look.pier / 2, r1: 0, height: look.pier * 0.45, sides: 4, look.stone * 0.92, twist: twist)
                }
                // The pier's head on the face, up to the deck.
                let o = sd * hwd
                let topL = fl.p.y - look.depth, topR = fr.p.y - look.depth
                k.props.panel(fl.at(o, capY), fr.at(o, capY), fl.at(o, topL), fr.at(o, topR), look.spandrel == .solid ? look.paint : look.paint * 0.95)
                switch look.extra {
                case .shieldsAndStatues:
                    // A Gothic pilaster with a gilded shield: the arms on the bridge.
                    let pil = f.at(sd * (hwd + 0.15), capY)
                    k.props.box(pil, SIMD3(0.3, f.p.y - look.depth - capY, look.pier * 0.55), yaw: f.yaw, look.paint * 1.08)
                    let shield = f.at(sd * (hwd + 0.34), (capY + f.p.y - look.depth) / 2 - 0.5)
                    k.props.box(shield, SIMD3(0.1, 1.0, 0.85), yaw: f.yaw, bc(0xD9B24C))
                    k.props.box(shield + SIMD3(0, 0.25, 0), SIMD3(0.12, 0.3, 0.4), yaw: f.yaw, bc(0xB0283A))
                case .pierRoundels:
                    Landmarks.disc(&k.props, f.at(sd * (hwd + 0.04), (capY + f.p.y - look.depth) / 2), radius: min(look.pier * 0.22, 0.9), sides: 12,
                                   u: f.along, v: SIMD3(0, 1, 0), look.trim)
                default: break
                }
            }
        }

        // Abutments where the bridge meets the embankment walls, reaching inland until a street passes under.
        for (edge, dir) in [(fa, Float(-1)), (fb, Float(1))] where keep(edge) {
            let room = dir < 0 ? fa : length - fb
            var reach = max(min(room, look.abutment), 4)
            if let underpass {
                var t: Float = 2
                while t < reach, !underpass(frame(edge + dir * t)) { t += 1 }
                reach = max(t - 1, 2)
            }
            let len = reach + 0.6
            let f = frame(edge + dir * (len / 2 - 0.6))
            let low = min(frame(edge).p.y, frame(edge + dir * (len - 0.6)).p.y) - look.depth
            k.props.box(SIMD3(f.p.x, bed, f.p.z), SIMD3(2 * hwd + 3, low - bed, len), yaw: f.yaw, look.abutmentCol ?? look.stone * 0.97)
        }

        // Lamp standards over the piers and abutments, and mid-span on the long spans.
        if look.lamp != .none {
            var lamps: [Float] = [fa - 2] + piers + [fb + 2]
            for a in arches where a.r - a.l > look.lampSpacing { lamps.append((a.l + a.r) / 2) }
            for ls in lamps where keep(ls) && ls > -3 && ls < length + 3 {
                let f = frame(ls)
                for sd: Float in [-1, 1] {
                    let head = lampStandard(&k, look, f, side: sd)
                    light?(head, f, sd)
                }
            }
        }

        // What stands at the ends.
        switch look.extra {
        case .obelisks:
            // The obelisks with their pine cones, either side of each end.
            for e in [fa - 3, fb + 3] where keep(e) {
                let f = frame(e)
                for sd: Float in [-1, 1] {
                    let foot = f.at(sd * (hwd + 0.2), f.p.y + 0.1)
                    obelisk(&k, foot, yaw: f.yaw, stone: bc(0xB9B3A6), cone: bc(0xDCD2B8))
                }
            }
        case .shieldsAndStatues:
            // A lion on its plinth at the south side of the east end; a chariot group at the north side of the west end.
            let f0 = frame(1), f1 = frame(length - 1)
            let east = f1.p.x > f0.p.x ? (f1, length + 8) : (f0, Float(-8))
            let west = f1.p.x > f0.p.x ? (f0, Float(-8)) : (f1, length + 8)
            if keep(east.1) {
                let f = frame(east.1)
                let sd: Float = f.r.z > 0 ? 1 : -1
                let at = f.at(sd * (hwd + 3.2), 0)
                let toWest = SIMD2(west.0.p.x - east.0.p.x, west.0.p.z - east.0.p.z)
                lionOnPlinth(&k, SIMD3(at.x, ground(at.x, at.z) - 0.3, at.z), facing: simd_normalize(toWest))
            }
            if keep(west.1) {
                let f = frame(west.1)
                let sd: Float = f.r.z > 0 ? -1 : 1
                let at = f.at(sd * (hwd + 4.5), 0)
                let toEast = SIMD2(east.0.p.x - west.0.p.x, east.0.p.z - west.0.p.z)
                chariotGroup(&k, SIMD3(at.x, ground(at.x, at.z) - 0.3, at.z), facing: simd_normalize(toEast))
            }
        default: break
        }
    }

    /// One lamp standard on a parapet, its lanterns and their glow; returns the main lantern's position.
    @discardableResult
    fileprivate static func lampStandard(_ k: inout Landmarks.Kit, _ look: ArchLook, _ f: DeckFrame, side sd: Float) -> SIMD3<Float> {
        var base = f.at(sd * (look.halfWidth - 0.2), f.p.y + 0.12)
        let col = look.lampCol
        let al = f.along
        // A pedestal through the parapet.
        k.props.box(base, SIMD3(0.75, 1.3, 0.75), yaw: f.yaw, col)
        k.props.box(base + SIMD3(0, 1.3, 0), SIMD3(0.85, 0.16, 0.85), yaw: f.yaw, col * 1.15)
        base.y += 1.46
        switch look.lamp {
        case .none:
            return base
        case .triple:
            // A fluted column, a collar, an arm each way along the bridge, three lanterns.
            k.props.prism(base, r0: 0.22, r1: 0.13, height: 4.3, sides: 8, col)
            k.props.prism(base + SIMD3(0, 1.1, 0), r0: 0.27, r1: 0.27, height: 0.22, sides: 8, look.trim)
            let top = base + SIMD3(0, 4.3, 0)
            k.props.beam(top - al * 1.0, top + al * 1.0, width: 0.11, col)
            k.props.beam(top - al * 0.9, top - SIMD3(0, 0.7, 0), width: 0.07, col)
            k.props.beam(top + al * 0.9, top - SIMD3(0, 0.7, 0), width: 0.07, col)
            lantern(&k, top - al * 1.0 + SIMD3(0, 0.15, 0), col, f.yaw)
            lantern(&k, top + al * 1.0 + SIMD3(0, 0.15, 0), col, f.yaw)
            return lantern(&k, top + SIMD3(0, 0.55, 0), col, f.yaw)
        case .double:
            // A shorter column with a crossbar and two lanterns, gilded finials.
            k.props.prism(base, r0: 0.2, r1: 0.12, height: 3.6, sides: 8, col)
            k.props.prism(base + SIMD3(0, 0.8, 0), r0: 0.25, r1: 0.25, height: 0.2, sides: 8, look.trim)
            let top = base + SIMD3(0, 3.6, 0)
            k.props.beam(top - al * 0.7, top + al * 0.7, width: 0.1, col)
            k.props.prism(top, r0: 0.1, r1: 0.02, height: 0.7, sides: 6, look.trim)
            let a = lantern(&k, top - al * 0.7 + SIMD3(0, 0.12, 0), col, f.yaw)
            lantern(&k, top + al * 0.7 + SIMD3(0, 0.12, 0), col, f.yaw)
            return a
        case .single:
            k.props.prism(base, r0: 0.2, r1: 0.12, height: 4.0, sides: 8, col)
            k.props.prism(base + SIMD3(0, 0.9, 0), r0: 0.24, r1: 0.24, height: 0.2, sides: 8, look.paint)
            return lantern(&k, base + SIMD3(0, 4.15, 0), col, f.yaw)
        case .plain:
            // A tall plain column, its lamp leaning out over the road.
            k.props.prism(base, r0: 0.16, r1: 0.1, height: 6.2, sides: 6, col)
            let head = base + SIMD3(0, 6.3, 0) - f.r * sd * 0.9
            k.props.beam(base + SIMD3(0, 6.1, 0), head, width: 0.1, col)
            k.props.box(head - SIMD3(0, 0.18, 0), SIMD3(0.5, 0.18, 0.9), yaw: f.yaw, col)
            k.glow.box(head - SIMD3(0, 0.3, 0), SIMD3(0.42, 0.12, 0.8), yaw: f.yaw, bc(0xFFE6B4, 1.5))
            k.halo(head - SIMD3(0, 0.35, 0), bc(0xFFD08A, 1.8), size: 0.8)
            return head - SIMD3(0, 0.3, 0)
        }
    }

    /// A lantern centred on `c`: a glass box that glows, a pointed cap and the night halo. Returns the light's position.
    @discardableResult
    fileprivate static func lantern(_ k: inout Landmarks.Kit, _ c: SIMD3<Float>, _ col: SIMD3<Float>, _ yaw: Float) -> SIMD3<Float> {
        k.props.box(c - SIMD3(0, 0.38, 0), SIMD3(0.24, 0.1, 0.24), yaw: yaw, col)
        k.glow.box(c - SIMD3(0, 0.28, 0), SIMD3(0.36, 0.52, 0.36), yaw: yaw, bc(0xFFE0A0, 1.5))
        k.props.prism(c + SIMD3(0, 0.24, 0), r0: 0.3, r1: 0.02, height: 0.36, sides: 4, col, twist: -yaw + .pi / 4)
        k.halo(c, bc(0xFFC878, 1.8), size: 0.7)
        return c
    }

    /// An obelisk: granite on a plinth, topped with a stone pine cone.
    fileprivate static func obelisk(_ k: inout Landmarks.Kit, _ foot: SIMD3<Float>, yaw: Float, stone: SIMD3<Float>, cone: SIMD3<Float>) {
        let sq = -yaw + .pi / 4
        k.props.box(foot, SIMD3(1.8, 1.3, 1.8), yaw: yaw, stone * 0.94)
        k.props.box(foot + SIMD3(0, 1.3, 0), SIMD3(1.5, 0.3, 1.5), yaw: yaw, stone)
        k.props.prism(foot + SIMD3(0, 1.6, 0), r0: 0.64, r1: 0.4, height: 5.4, sides: 4, stone, twist: sq)
        k.props.prism(foot + SIMD3(0, 7.0, 0), r0: 0.46, r1: 0.46, height: 0.22, sides: 4, stone * 1.06, twist: sq)
        k.props.prism(foot + SIMD3(0, 7.22, 0), r0: 0.2, r1: 0.42, height: 0.38, sides: 8, cone)
        k.props.prism(foot + SIMD3(0, 7.6, 0), r0: 0.42, r1: 0.32, height: 0.42, sides: 8, cone * 0.94)
        k.props.prism(foot + SIMD3(0, 8.02, 0), r0: 0.32, r1: 0.04, height: 0.6, sides: 8, cone)
    }

    /// A robed bronze figure about twice life size, standing on `base`, facing `out`; `pose` varies the arms.
    fileprivate static func figure(_ k: inout Landmarks.Kit, _ base: SIMD3<Float>, out: SIMD3<Float>, along: SIMD3<Float>, scale s: Float, pose: Int, _ col: SIMD3<Float>) {
        let up = SIMD3<Float>(0, 1, 0)
        k.props.prism(base, r0: 0.5 * s, r1: 0.33 * s, height: 1.7 * s, sides: 8, col)
        k.props.prism(base + up * 1.7 * s, r0: 0.34 * s, r1: 0.26 * s, height: 0.45 * s, sides: 8, col * 1.05)
        k.props.prism(base + up * 2.15 * s, r0: 0.17 * s, r1: 0.15 * s, height: 0.36 * s, sides: 6, col * 1.12)
        let shoulder = base + up * 1.95 * s
        let l = shoulder - along * 0.3 * s, r = shoulder + along * 0.3 * s
        switch pose % 4 {
        case 0:   // a wreath held up
            k.props.beam(r, r + up * 0.85 * s + out * 0.2 * s, width: 0.12 * s, col)
            k.props.prism(r + up * 0.9 * s + out * 0.2 * s, r0: 0.2 * s, r1: 0.2 * s, height: 0.06 * s, sides: 8, col)
            k.props.beam(l, l - up * 0.8 * s + out * 0.15 * s, width: 0.12 * s, col)
        case 1:   // a model held out in front
            k.props.beam(l, l + out * 0.6 * s - up * 0.25 * s, width: 0.12 * s, col)
            k.props.beam(r, r + out * 0.6 * s - up * 0.25 * s, width: 0.12 * s, col)
            k.props.box(shoulder + out * 0.75 * s - up * 0.45 * s, SIMD3(0.5, 0.5, 0.5) * s, col * 0.95)
        case 2:   // a staff
            k.props.beam(r, r + out * 0.35 * s, width: 0.12 * s, col)
            k.props.beam(base + along * 0.3 * s + out * 0.35 * s, base + along * 0.3 * s + out * 0.35 * s + up * 2.9 * s, width: 0.07 * s, col)
            k.props.beam(l, l - up * 0.8 * s, width: 0.12 * s, col)
        default:  // a tablet at the hip
            k.props.beam(l, l + out * 0.3 * s - up * 0.6 * s, width: 0.12 * s, col)
            k.props.beam(r, r + out * 0.3 * s - up * 0.6 * s, width: 0.12 * s, col)
            k.props.box(shoulder + out * 0.4 * s - up * 0.95 * s, SIMD3(0.7, 0.55, 0.12) * s, col * 1.08)
        }
    }

    /// A standing stone lion on a tall plinth.
    fileprivate static func lionOnPlinth(_ k: inout Landmarks.Kit, _ foot: SIMD3<Float>, facing: SIMD2<Float>) {
        let stone = bc(0xD8D1C0), coade = bc(0xEAE2D0)
        var m = MeshData()
        m.box(.zero, SIMD3(2.8, 3.4, 4.6), stone)
        m.box(SIMD3(0, 3.4, 0), SIMD3(3.1, 0.35, 4.9), stone * 1.05)
        let t: Float = 3.75
        for x: Float in [-0.42, 0.42] { for z: Float in [-1.15, 1.05] { m.box(SIMD3(x, t, z), SIMD3(0.42, 1.0, 0.46), coade * 0.96) } }
        m.box(SIMD3(0, t + 0.9, 0.2), SIMD3(1.15, 1.0, 2.7), coade)
        m.box(SIMD3(0, t + 0.85, -1.05), SIMD3(1.45, 1.5, 0.95), coade * 0.94)
        m.box(SIMD3(0, t + 1.65, -1.55), SIMD3(0.85, 0.85, 0.8), coade)
        m.box(SIMD3(0, t + 1.7, -2.05), SIMD3(0.5, 0.42, 0.35), coade * 0.97)
        m.beam(SIMD3(0, t + 1.7, 1.5), SIMD3(0, t + 0.7, 2.1), width: 0.16, coade)
        k.props.append(m, .place(foot, yaw: yawFacing(facing)))
    }

    /// A bronze chariot group: a figure with a raised spear, two crouched behind, two rearing horses, on a granite plinth.
    fileprivate static func chariotGroup(_ k: inout Landmarks.Kit, _ foot: SIMD3<Float>, facing: SIMD2<Float>) {
        let granite = bc(0x8E8B84), bronze = bc(0x3F473A)
        var m = MeshData()
        m.box(.zero, SIMD3(3.8, 4.4, 6.4), granite)
        m.box(SIMD3(0, 4.4, 0), SIMD3(4.2, 0.4, 6.8), granite * 1.08)
        let t: Float = 4.8
        // The chariot, its scythed wheels.
        m.box(SIMD3(0, t + 0.5, 1.2), SIMD3(1.8, 1.0, 1.7), bronze)
        for x: Float in [-1.0, 1.0] {
            Landmarks.disc(&m, SIMD3(x, t + 0.75, 1.3), radius: 0.75, sides: 12, u: SIMD3(0, 0, 1), v: SIMD3(0, 1, 0), bronze * 0.9)
            m.beam(SIMD3(x, t + 0.75, 1.3), SIMD3(x * 1.9, t + 0.7, 1.3), width: 0.08, bronze)
        }
        // Two horses rearing.
        for x: Float in [-0.6, 0.6] {
            m.beam(SIMD3(x, t + 1.3, -0.2), SIMD3(x, t + 2.0, -1.9), width: 0.72, bronze)
            m.beam(SIMD3(x, t + 2.0, -1.9), SIMD3(x, t + 2.9, -2.3), width: 0.42, bronze)
            m.beam(SIMD3(x, t + 2.9, -2.3), SIMD3(x, t + 2.6, -2.85), width: 0.32, bronze)
            for dx: Float in [-0.2, 0.2] {
                m.beam(SIMD3(x + dx, t + 1.3, -0.25), SIMD3(x + dx, t, 0.05), width: 0.18, bronze)
                m.beam(SIMD3(x + dx, t + 1.9, -1.85), SIMD3(x + dx, t + 1.35, -2.45), width: 0.16, bronze)
            }
            m.beam(SIMD3(x, t + 1.4, -0.1), SIMD3(x, t + 0.6, 0.4), width: 0.14, bronze)
        }
        // The figure, her spear raised, and two crouched behind.
        m.prism(SIMD3(0, t + 1.0, 1.0), r0: 0.42, r1: 0.26, height: 1.6, sides: 8, bronze)
        m.prism(SIMD3(0, t + 2.6, 1.0), r0: 0.17, r1: 0.15, height: 0.34, sides: 6, bronze * 1.1)
        m.beam(SIMD3(0.25, t + 2.3, 1.0), SIMD3(0.35, t + 3.2, 0.6), width: 0.11, bronze)
        m.beam(SIMD3(0.35, t + 1.6, 0.9), SIMD3(0.35, t + 4.4, 0.1), width: 0.06, bronze)
        for x: Float in [-0.45, 0.45] { m.prism(SIMD3(x, t + 1.0, 1.75), r0: 0.26, r1: 0.16, height: 0.9, sides: 8, bronze) }
        k.props.append(m, .place(foot, yaw: yawFacing(facing)))
    }

    // MARK: Ridden bridges, a chunk at a time

    /// The road deck of a crossing you ride, for one chunk's stretch (a ≤ s < b), as an arch bridge in `look`, with
    /// its lamps lighting the road.
    static func riddenArches(_ ch: inout RouteDressing.Chunk, _ w: WorldModel, _ line: RoutePolyline, _ x: BridgeCrossing, look: ArchLook,
                             from a: Double, to b: Double) {
        let hw = RouteMap.halfWidth
        let wl = w.waterLevel ?? (line.height(x.mid) - 8)
        let length = Float(x.s1 - x.s0)
        let lo = Float(max(a - x.s0, 0)), hi = Float(min(b - x.s0, x.s1 - x.s0))
        guard hi > lo || (a <= x.s1 && b > x.s0) else { return }
        var kit = Landmarks.Kit()
        var lamps: [(SIMD3<Float>, SIMD3<Float>)] = []
        archBridge(&kit, look, length: length, water: (Float(x.wa - x.s0), Float(x.wb - x.s0)), wl: wl, roadFrom: hw + 0.05,
                   range: (lo, max(hi, lo)),
                   frame: { s in
                       let at = x.s0 + Double(s)
                       let r = line.right(at)
                       return DeckFrame(p: line.point(at), r: SIMD3(r.x, 0, r.y), d: line.direction(at))
                   },
                   ground: { w.ground($0, $1).h },
                   underpass: { f in w.city.map { CityBuild.streetUnder(w, $0, f, look.halfWidth) } ?? false },
                   light: { head, f, sd in lamps.append((head, f.p + f.r * sd * (hw - 1) + SIMD3(0, 0.08, 0))) })
        ch.props.append(kit.props)
        ch.glow.append(kit.glow)
        ch.halos.append(kit.halos)
        for (head, poolAt) in lamps {
            ch.lamps.append(head)
            RouteDressing.pool(&ch, poolAt, radius: 7, color: bc(0xFFB061, 3) * 0.07)
        }
        if LaunchFlags.perf, a <= x.s0, b > x.s0 {
            print(String(format: "[bridges] ridden crossing %.0f–%.0f m: deck %.1f…%.1f…%.1f, water level %.1f",
                         x.s0, x.s1, line.height(x.s0), line.height(x.mid), line.height(x.s1), wl))
        }
    }

    /// A suspension bridge's main cables, towers and stiffening girders stand this far either side of the middle of the road.
    static let suspensionCable: Float = RouteMap.halfWidth + 2.0

    /// A suspension bridge's deck, for one chunk's stretch: the roadway runs between the stiffening girders (the landmark
    /// draws them, the towers and the cables); outside them, past the tower legs, the footways are cantilevered out on
    /// brackets, with a cream railing at the edge. Lamp standards on the girders light the road. Abutments at the river walls.
    static func suspensionDeck(_ ch: inout RouteDressing.Chunk, _ w: WorldModel, _ line: RoutePolyline, _ x: BridgeCrossing, from a: Double, to b: Double) {
        let hw = RouteMap.halfWidth
        let wl = w.waterLevel ?? (line.height(x.mid) - 8)
        let girder = suspensionCable, walkIn = suspensionCable + 1.6, outer = suspensionCable + 5.2
        let cream = bc(0xE9E4DA), red = bc(0xB8322E), pave = bc(0xA9A59E), tarmac = bc(0x45474D), under = bc(0x383E3C),
            stone = bc(0xA8A296), kerb = bc(0xC8C4BA)
        func frame(_ s: Double) -> DeckFrame {
            let r = line.right(s)
            return DeckFrame(p: line.point(s), r: SIMD3(r.x, 0, r.y), d: line.direction(s))
        }
        let lo = max(x.s0, a), hi = min(x.s1, b)
        if hi > lo {
            var s = lo
            while s < hi - 0.01 {
                let s1 = min(s + 3, hi)
                let f0 = frame(s), f1 = frame(s1)
                func q(_ f: DeckFrame, _ o: Float, _ dy: Float) -> SIMD3<Float> { f.at(o, f.p.y + dy) }
                for sd: Float in [-1, 1] {
                    // The strip under the girder, the footway's kerb and the footway.
                    ch.props.panel(q(f0, sd * (hw + 0.05), 0.02), q(f1, sd * (hw + 0.05), 0.02), q(f0, sd * walkIn, 0.02), q(f1, sd * walkIn, 0.02), tarmac)
                    ch.props.panel(q(f0, sd * walkIn, 0.02), q(f1, sd * walkIn, 0.02), q(f0, sd * walkIn, 0.18), q(f1, sd * walkIn, 0.18), kerb)
                    ch.props.panel(q(f0, sd * walkIn, 0.18), q(f1, sd * walkIn, 0.18), q(f0, sd * outer, 0.18), q(f1, sd * outer, 0.18), pave)
                    // The footway's edge: a cream fascia with a red line, and an open railing.
                    let o = sd * (outer + 0.1)
                    ch.props.panel(q(f0, o, -0.9), q(f1, o, -0.9), q(f0, o, 0.25), q(f1, o, 0.25), cream)
                    ch.props.beam(q(f0, o, 0.0), q(f1, o, 0.0), width: 0.22, red)
                    ch.props.beam(q(f0, o - sd * 0.1, 1.15), q(f1, o - sd * 0.1, 1.15), width: 0.09, cream)
                    ch.props.beam(q(f0, o - sd * 0.1, 0.65), q(f1, o - sd * 0.1, 0.65), width: 0.05, cream)
                    ch.props.beam(q(f0, o - sd * 0.1, 0.25), q(f0, o - sd * 0.1, 1.15), width: 0.08, cream)
                    ch.props.beam(q(DeckFrame.mix(f0, f1, 0.5), o - sd * 0.1, 0.25), q(DeckFrame.mix(f0, f1, 0.5), o - sd * 0.1, 1.15), width: 0.06, cream)
                    // The cantilever brackets under the footway, every 6 m.
                    if Int(s / 6) != Int(s1 / 6) {
                        ch.props.beam(q(f1, sd * girder, -2.3), q(f1, o, -0.85), width: 0.28, cream * 0.9)
                    }
                }
                // Underneath: the deck between the girders, and the footways' undersides.
                ch.props.panel(q(f0, -girder, -2.35), q(f0, girder, -2.35), q(f1, -girder, -2.35), q(f1, girder, -2.35), under)
                for sd: Float in [-1, 1] {
                    ch.props.panel(q(f0, sd * girder, -0.9), q(f0, sd * (outer + 0.1), -0.9), q(f1, sd * girder, -0.9), q(f1, sd * (outer + 0.1), -0.9), under * 1.3)
                }
                s = s1
            }
            // Lamp standards on the girders: a fluted cream column with a red collar and a lantern, lighting the road.
            var ls = (lo / 24).rounded(.up) * 24
            while ls < hi {
                let f = frame(ls)
                for sd: Float in [-1, 1] {
                    let foot = f.at(sd * girder, f.p.y + 0.2)
                    ch.props.prism(foot, r0: 0.22, r1: 0.14, height: 5.2, sides: 8, cream)
                    ch.props.prism(foot + SIMD3(0, 2.2, 0), r0: 0.24, r1: 0.24, height: 0.3, sides: 8, red)
                    let head = foot + SIMD3(0, 5.5, 0)
                    ch.props.box(head - SIMD3(0, 0.35, 0), SIMD3(0.5, 0.12, 0.5), yaw: f.yaw, bc(0x4A4A52))
                    ch.glow.box(head - SIMD3(0, 0.25, 0), SIMD3(0.36, 0.5, 0.36), yaw: f.yaw, bc(0xFFE0A0, 1.5))
                    ch.props.prism(head + SIMD3(0, 0.25, 0), r0: 0.32, r1: 0.04, height: 0.4, sides: 4, red, twist: -f.yaw + .pi / 4)
                    RouteDressing.halo(&ch, head, color: bc(0xFFC878, 1.8), size: 0.8)
                    RouteDressing.pool(&ch, f.p + f.r * sd * (hw - 1) + SIMD3(0, 0.08, 0), radius: 7, color: bc(0xFFB061, 3) * 0.07)
                    ch.lamps.append(head)
                }
                ls += 24
            }
        }
        // Abutments at the river walls (the landmark's stone pylons stand on them).
        for s in [x.wa, x.wb] where s >= a && s < b {
            let f = frame(s)
            ch.props.box(SIMD3(f.p.x, wl - 7.5, f.p.z), SIMD3(2 * outer + 1.6, f.p.y - 2.4 - (wl - 7.5), 9), yaw: f.yaw, stone)
        }
    }
}

// MARK: - The bridges you don't ride, and the railway's

extension Landmarks.CityBuild {
    /// A road bridge from the data that the ride doesn't use, drawn from its bank-to-bank line: the deck leaves each bank
    /// at the street's height and rises a little to mid-river.
    static func unriddenArchBridge(_ k: inout Landmarks.Kit, _ w: WorldModel, _ city: CityWorld, name: String, _ line: [SIMD2<Float>], _ wl: Float,
                                _ look: Landmarks.ArchLook) {
        guard line.count >= 2 else { return }
        var length: Float = 0
        for i in 0..<(line.count - 1) { length += simd_distance(line[i], line[i + 1]) }
        guard length > 40 else { return }
        // The water along it.
        var wa: Float = -1, wb: Float = -1
        var s: Float = 0
        while s <= length {
            if city.inRiver(point(on: line, at: s).0) { if wa < 0 { wa = s }; wb = s }
            s += 1
        }
        if wa < 0 || wb - wa < 40 { wa = length * 0.06; wb = length * 0.94 }
        // The banks' heights: the street just beyond each end (the data's lines run from wall to wall).
        let dA = simd_normalize(point(on: line, at: 0).0 - point(on: line, at: 6).0)
        let dB = simd_normalize(point(on: line, at: length).0 - point(on: line, at: length - 6).0)
        let (yA, yB) = bankHeights(w, city, line, wl)
        let need = wl + look.springUp + look.rib + look.depth + 3.4
        let rise = max(look.crown, need - (yA + yB) / 2)
        func deck(_ s: Float) -> Float {
            let u = s / length
            return yA + (yB - yA) * u + rise * 4 * u * (1 - u) + 0.06
        }
        // Beyond the ends the frame runs on straight, level with the street.
        let frame: (Float) -> Landmarks.DeckFrame = { s in
            let c = min(max(s, 0), length)
            var q = point(on: line, at: c).0
            let d = simd_normalize(point(on: line, at: min(c + 3, length)).0 - point(on: line, at: max(c - 3, 0)).0)
            if s < 0 { q += dA * -s } else if s > length { q += dB * (s - length) }
            return Landmarks.DeckFrame(p: SIMD3(q.x, deck(c), q.y), r: SIMD3(-d.y, 0, d.x), d: d)
        }
        Landmarks.archBridge(&k, look, length: length, water: (wa, wb), wl: wl, roadFrom: 0, range: (0, length), frame: frame,
                             ground: { w.ground($0, $1).h }, underpass: { f in streetUnder(w, city, f, look.halfWidth) })
        if LaunchFlags.perf {
            let m = frame(length / 2)
            print(String(format: "[bridges] %@: %.0f m, water %.0f–%.0f, banks %.1f / %.1f, rise %.1f, water level %.1f, middle %.0f %.1f %.0f, along %.2f %.2f, %d triangles",
                         name, length, wa, wb, yA, yB, rise, wl, m.p.x, m.p.y, m.p.z, m.d.x, m.d.y, (k.props.indices.count + k.glow.indices.count) / 3))
        }
    }

    /// Whether a street (or the ride) runs under a bridge's deck here, across it: probed beside the deck, so the street
    /// the bridge carries doesn't count.
    static func streetUnder(_ w: WorldModel, _ city: CityWorld, _ f: Landmarks.DeckFrame, _ half: Float) -> Bool {
        for sd: Float in [-1, 1] {
            let p = f.at(sd * (half + 2.5), 0)
            let q = SIMD2(p.x, p.z)
            if let st = city.streets.nearest(q, within: 30), st.dist < st.halfWidth + 1, st.halfWidth > 2 {
                // The bridge's own street, seen from beside the deck, is farther off than its half width.
                return true
            }
        }
        return false
    }

    /// The street's height just beyond each end of a bridge's bank-to-bank line (the data's lines run from wall to wall).
    static func bankHeights(_ w: WorldModel, _ city: CityWorld, _ line: [SIMD2<Float>], _ wl: Float) -> (Float, Float) {
        var length: Float = 0
        for i in 0..<(line.count - 1) { length += simd_distance(line[i], line[i + 1]) }
        func bank(_ q: SIMD2<Float>, _ out: SIMD2<Float>) -> Float {
            for step: Float in [2, 5, 9, 14, 20] {
                let p = q + out * step
                let g = w.ground(p.x, p.y).h
                if !city.inRiver(p) && g > wl + 1.5 { return g }
            }
            return wl + 4
        }
        let dA = simd_normalize(point(on: line, at: 0).0 - point(on: line, at: min(6, length)).0)
        let dB = simd_normalize(point(on: line, at: length).0 - point(on: line, at: max(length - 6, 0)).0)
        return (bank(line[0], dA), bank(line[line.count - 1], dB))
    }

    /// The railway bridges: the tracks in the data that cross the water, where the viaducts leave off (`rails` stops a
    /// few metres short of each bank), grouped into bridges. Each is drawn as the rail look nearest it (within 300 m)
    /// says: lattice girders with footbridges, or plated steel arches with its spans and piers.
    static func railBridges(_ w: WorldModel, _ city: CityWorld, looks: BridgeLooks, _ add: (Landmarks.Kit, SIMD2<Float>) -> Void) {
        guard let wl = w.waterLevel else { return }
        // Each crossing track and the pieces of it the viaducts leave to the bridge (the same test `rails` uses).
        struct Track { var line: [SIMD2<Float>]; var formation: [Float]; var pieces: [Int]; var centre: SIMD2<Float> }
        var tracks: [Track] = []
        for r in city.rails where r.bridge && r.line.count >= 2 && r.line.contains(where: { city.bankDistance($0) < 0 }) {
            var pieces: [Int] = []
            var centre = SIMD2<Float>.zero
            for j in 0..<(r.line.count - 1) {
                let a = r.line[j], b = r.line[j + 1]
                if city.bankDistance((a + b) / 2) < 3 || city.bankDistance(a) < 1 || city.bankDistance(b) < 1 {
                    pieces.append(j)
                    centre += (a + b) / 2
                }
            }
            guard !pieces.isEmpty else { continue }
            let tops = railTops(w, city, r)
            tracks.append(Track(line: r.line, formation: tops.map { $0 - railHeight }, pieces: pieces, centre: centre / Float(pieces.count)))
        }
        var groups: [[Track]] = []
        for t in tracks {
            if let gi = groups.firstIndex(where: { g in simd_distance(g[0].centre, t.centre) < 160 }) { groups[gi].append(t) } else { groups.append([t]) }
        }
        let design = w.course.request.design
        func world(_ p: (Double, Double)) -> SIMD2<Float> { w.route.world(design.unit(metres: BridgeLooks.metres(p, design))) }
        for g in groups {
            // The bridge's axis: the tracks' mean heading over the water, through the middle of them all.
            let ref = g[0].line[g[0].pieces.last! + 1] - g[0].line[g[0].pieces.first!]
            var dir = SIMD2<Float>.zero, centre = SIMD2<Float>.zero, count: Float = 0
            for t in g {
                var v = t.line[t.pieces.last! + 1] - t.line[t.pieces.first!]
                if simd_dot(v, ref) < 0 { v = -v }
                dir += simd_normalize(v)
                for j in t.pieces { centre += t.line[j]; centre += t.line[j + 1]; count += 2 }
            }
            let d = simd_normalize(dir)
            let n = SIMD2(-d.y, d.x)
            centre /= count
            var sMin = Float.greatestFiniteMagnitude, sMax = -Float.greatestFiniteMagnitude
            var oMin = Float.greatestFiniteMagnitude, oMax = -Float.greatestFiniteMagnitude
            // Each track's formation against distance along the axis.
            var profiles: [[(s: Float, y: Float)]] = []
            for t in g {
                var prof: [(s: Float, y: Float)] = []
                for j in t.pieces {
                    for k in [j, j + 1] {
                        let q = t.line[k] - centre
                        let s = simd_dot(q, d), o = simd_dot(q, n)
                        sMin = min(sMin, s); sMax = max(sMax, s); oMin = min(oMin, o); oMax = max(oMax, o)
                        prof.append((s, t.formation[k]))
                    }
                }
                profiles.append(prof.sorted { $0.s < $1.s })
            }
            guard sMax - sMin > 60 else { continue }
            let mid = centre + d * sMin + n * ((oMin + oMax) / 2)
            let length = sMax - sMin
            let half = (oMax - oMin) / 2 + 2.3 + 0.6
            func formation(_ s: Float) -> Float {
                var sum: Float = 0
                for prof in profiles {
                    let x = s + sMin
                    if x <= prof[0].s { sum += prof[0].y; continue }
                    if x >= prof[prof.count - 1].s { sum += prof[prof.count - 1].y; continue }
                    var i = 1
                    while prof[i].s < x { i += 1 }
                    let a = prof[i - 1], b = prof[i]
                    sum += a.y + (b.y - a.y) * (x - a.s) / max(b.s - a.s, 1e-3)
                }
                return sum / Float(profiles.count)
            }
            let r3 = SIMD3(n.x, 0, n.y)
            let frame: (Float) -> Landmarks.DeckFrame = { s in
                let q = mid + d * s
                return Landmarks.DeckFrame(p: SIMD3(q.x, formation(s) - 0.05, q.y), r: r3, d: d)
            }
            // The water along it.
            var wa: Float = -1, wb: Float = -1
            var s: Float = 0
            while s <= length {
                if city.inRiver(mid + d * s) { if wa < 0 { wa = s }; wb = s }
                s += 1
            }
            guard wa >= 0, wb - wa > 60 else { continue }
            var kit = Landmarks.Kit()
            let rail = looks.rail.first { simd_distance(mid + d * (length / 2), world(($0.near.x, $0.near.y))) < 300 }
            if let rail, !rail.footbridges.isEmpty {
                latticeRailBridge(&kit, w, city, length: length, half: half, water: (wa, wb), wl: wl, frame: frame, world: world,
                                  footbridges: rail.footbridges.map { $0.map { ($0.x, $0.y) } })
            } else {
                let grey = col(0xD3D8D8), brick = col(0x8E5A44), granite = col(0xA9A69C)
                // Plated steel arch bridges side by side on their piers, pale grey, on granite piers with cutwaters,
                // brick abutments at the banks.
                let look = Landmarks.ArchLook(paint: grey, trim: col(0xBFC6C8), parapetCol: grey, stone: granite, lampCol: grey,
                                              halfWidth: half, carriage: 0, spans: rail?.spans ?? looks.railSpans,
                                              pier: rail?.pier ?? looks.railPier, springUp: 1.4, depth: 1.7, rib: 1.3, crown: 0, spandrel: .plated,
                                              parapet: .solid, lamp: .none, lampSpacing: 999, innerRibs: max(Int(half / 3), 2),
                                              trackBed: col(0x5C5A58), abutment: 4.5, abutmentCol: brick)
                Landmarks.archBridge(&kit, look, length: length, water: (wa, wb), wl: wl, roadFrom: 0, range: (0, length), frame: frame,
                                     ground: { w.ground($0, $1).h })
                landFooting(&kit, w, city, length: length, half: half, water: (wa, wb), frame: frame, brick: brick)
            }
            for t in g { trackOnBridge(&kit, t.line, t.formation, t.pieces) }
            add(kit, mid + d * (length / 2))
            if LaunchFlags.perf {
                let m = frame(length / 2)
                print(String(format: "[bridges] rail bridge (%@) of %d tracks: %.0f m, %.0f m wide, water %.0f–%.0f, formation %.1f / %.1f, water level %.1f, middle %.0f %.1f %.0f, along %.2f %.2f, %d triangles",
                             rail?.footbridges.isEmpty == false ? "lattice" : "arches", g.count, length, 2 * half, wa, wb, formation(0), formation(length), wl, m.p.x, m.p.y, m.p.z, d.x, d.y,
                             (kit.props.indices.count + kit.glow.indices.count) / 3))
            }
        }
    }

    /// Under the ends of a railway bridge on land: brick walls and piers down to the ground, open where a street or the
    /// ride passes under (the deck's edge girders carry the tracks over it).
    static func landFooting(_ k: inout Landmarks.Kit, _ w: WorldModel, _ city: CityWorld, length: Float, half: Float, water: (Float, Float),
                            frame: (Float) -> Landmarks.DeckFrame, brick: SIMD3<Float>) {
        let hw = RouteMap.halfWidth
        for (from, to) in [(Float(0), water.0 - 4.5), (water.1 + 4.5, length)] where to - from > 1 {
            var run: Float?
            func flush(_ end: Float) {
                guard let r = run, end - r > 0.5 else { run = nil; return }
                let f = frame((r + end) / 2)
                let pa = frame(r).p, pb = frame(end).p
                let g = min(w.ground(pa.x, pa.z).h, w.ground(pb.x, pb.z).h)
                if f.p.y - 1.7 > g { k.props.box(SIMD3(f.p.x, g - 0.5, f.p.z), SIMD3(2 * half, f.p.y - 1.7 - g + 0.5, end - r), yaw: f.yaw, brick) }
                run = nil
            }
            var t = from
            while t <= to {
                let p = frame(t).p
                let q = SIMD2(p.x, p.z)
                var open = false
                if let st = city.streets.nearest(q, within: 30), st.dist < st.halfWidth + 1.5 { open = true }
                if let hit = w.index.nearest(q, within: hw + 3), hit.dist < hw + 2.5 { open = true }
                if open { flush(t) } else if run == nil { run = t }
                t += 1
            }
            flush(to)
        }
    }

    /// One track over a bridge, in the viaducts' look: ballast, a hint of sleepers, two rails.
    static func trackOnBridge(_ k: inout Landmarks.Kit, _ line: [SIMD2<Float>], _ formation: [Float], _ pieces: [Int]) {
        let ballast = col(0x6E665C), sleeperTint = col(0x5A4E44), steel = col(0x9C9A96)
        let halfBed: Float = 1.55, gauge: Float = 0.72
        for i in pieces {
            let a = line[i], b = line[i + 1]
            let l = simd_distance(a, b)
            guard l > 0.3 else { continue }
            let d = (b - a) / l
            let nrm = SIMD2(-d.y, d.x)
            func q(_ p: SIMD2<Float>, _ o: Float, _ y: Float) -> SIMD3<Float> { SIMD3(p.x + nrm.x * o, y, p.y + nrm.y * o) }
            let fa = formation[i], fb = formation[i + 1]
            let bedA = fa + 0.35, bedB = fb + 0.35
            k.props.panel(q(a, -halfBed, bedA), q(b, -halfBed, bedB), q(a, halfBed, bedA), q(b, halfBed, bedB), ballast)
            k.props.panel(q(a, -0.95, bedA + 0.03), q(b, -0.95, bedB + 0.03), q(a, 0.95, bedA + 0.03), q(b, 0.95, bedB + 0.03), sleeperTint)
            for s: Float in [-1, 1] {
                k.props.panel(q(a, s * halfBed, fa), q(b, s * halfBed, fb), q(a, s * halfBed, bedA), q(b, s * halfBed, bedB), ballast * 0.8)
                let o = s * gauge
                k.props.panel(q(a, o - 0.04, fa + railHeight), q(b, o - 0.04, fb + railHeight), q(a, o + 0.04, fa + railHeight), q(b, o + 0.04, fb + railHeight), steel)
                k.props.panel(q(a, o - 0.04 * s, bedA + 0.03), q(b, o - 0.04 * s, bedB + 0.03), q(a, o - 0.04 * s, fa + railHeight), q(b, o - 0.04 * s, fb + railHeight), steel * 0.6)
            }
        }
    }

    /// A railway bridge of wrought-iron lattice girders over nine spans, carried on pairs of cast-iron cylinders and on
    /// two brick piers; and either side of it a footbridge (`footbridges`: each a line from bank to bank, in degrees of
    /// latitude and longitude), each hung by fans of slender stays from white pylons leaning out over the river.
    static func latticeRailBridge(_ k: inout Landmarks.Kit, _ w: WorldModel, _ city: CityWorld, length: Float, half: Float, water: (Float, Float),
                                  wl: Float, frame: (Float) -> Landmarks.DeckFrame, world: ((Double, Double)) -> SIMD2<Float>,
                                  footbridges: [[(Double, Double)]]) {
        let iron = col(0x5C6166), ironDark = col(0x40454A), brick = col(0x8A5440), stone = col(0xC9C1AE), under = col(0x383E3C)
        let bed = wl - 7.5
        let (fa, fb) = water
        // The deck and its two lattice girders, a step at a time.
        var s: Float = 0
        while s < length - 0.01 {
            let s1 = min(s + 4, length)
            let f0 = frame(s), f1 = frame(s1)
            func q(_ f: Landmarks.DeckFrame, _ o: Float, _ dy: Float) -> SIMD3<Float> { f.at(o, f.p.y + dy) }
            k.props.panel(q(f0, -half, 0.05), q(f0, half, 0.05), q(f1, -half, 0.05), q(f1, half, 0.05), col(0x5C5A58))
            k.props.panel(q(f0, -half, -1.6), q(f0, half, -1.6), q(f1, -half, -1.6), q(f1, half, -1.6), under)
            for sd: Float in [-1, 1] {
                let o = sd * half
                k.props.panel(q(f0, o, -1.6), q(f1, o, -1.6), q(f0, o, -0.6), q(f1, o, -0.6), ironDark)
                k.props.beam(q(f0, o, -0.5), q(f1, o, -0.5), width: 0.45, iron)
                k.props.beam(q(f0, o, 2.6), q(f1, o, 2.6), width: 0.4, iron)
                k.props.beam(q(f0, o, -0.4), q(f1, o, 2.5), width: 0.14, iron)
                k.props.beam(q(f0, o, 2.5), q(f1, o, -0.4), width: 0.14, iron)
                k.props.beam(q(f0, o, -0.4), q(f0, o, 2.5), width: 0.2, iron)
            }
            s = s1
        }
        // Piers: nine spans; the second and seventh piers are brick towers, the rest pairs of iron cylinders.
        let spans = 9
        let step = (fb - fa) / Float(spans)
        for i in 1..<spans {
            let ps = fa + step * Float(i)
            let f = frame(ps)
            let top = f.p.y - 1.6
            if i == 1 || i == spans - 2 {
                k.props.box(SIMD3(f.p.x, bed, f.p.z), SIMD3(2 * half + 8, top + 3.2 - bed, 9), yaw: f.yaw, brick)
                k.props.box(SIMD3(f.p.x, top + 3.2, f.p.z), SIMD3(2 * half + 8.6, 0.5, 9.6), yaw: f.yaw, stone)
                for sd: Float in [-1, 1] {
                    // The arched openings in the towers' faces.
                    let face = f.at(sd * (half + 4.05), 0)
                    k.props.box(SIMD3(face.x, wl + 1.5, face.z), SIMD3(0.12, top - wl - 2, 3.2), yaw: f.yaw, col(0x3A2A22))
                }
            } else {
                for sd: Float in [-1, -0.33, 0.33, 1] {
                    let c = f.at(sd * (half - 1.2), bed)
                    k.props.prism(c, r0: 1.3, r1: 1.3, height: top - bed, sides: 12, ironDark)
                    k.props.prism(c + SIMD3(0, top - bed - 1.2, 0), r0: 1.45, r1: 1.45, height: 0.5, sides: 12, iron)
                }
                k.props.box(f.at(0, top - 1.0), SIMD3(2 * half, 1.0, 1.6), yaw: f.yaw, ironDark)
            }
        }
        // Abutments at the walls.
        for e in [fa, fb] {
            let f = frame(e)
            k.props.box(SIMD3(f.p.x, bed, f.p.z), SIMD3(2 * half + 2, f.p.y - 1.6 - bed, 8), yaw: f.yaw, brick)
        }
        // The footbridges: a slim deck either side, its pylons leaning out, and the fans of stays.
        let white = col(0xF2F2EE), deckCol = col(0xB8B6B0), glass = col(0xCFD8DC)
        for line in footbridges {
            let a = world(line[0]), b = world(line[1])
            let len = simd_distance(a, b)
            guard len > 100 else { continue }
            let d = (b - a) / len
            let n = SIMD2(-d.y, d.x)
            // Which side of the railway, and the deck's height there (the railway's, a little lower).
            let railMid = frame(length / 2)
            let side: Float = simd_dot((a + b) / 2 - SIMD2(railMid.p.x, railMid.p.z), SIMD2(railMid.r.x, railMid.r.z)) > 0 ? 1 : -1
            func y(_ t: Float) -> Float {
                let p = a + d * t
                let rs = simd_dot(p - SIMD2(frame(0).p.x, frame(0).p.z), railMid.d)
                return frame(min(max(rs, 0), length)).p.y - 0.4
            }
            let hwF: Float = 2.4
            func q(_ t: Float, _ o: Float, _ dy: Float) -> SIMD3<Float> { let p = a + d * t + n * o; return SIMD3(p.x, y(t) + dy, p.y) }
            var t: Float = 0
            while t < len - 0.01 {
                let t1 = min(t + 5, len)
                k.props.panel(q(t, -hwF, 0), q(t, hwF, 0), q(t1, -hwF, 0), q(t1, hwF, 0), deckCol)
                k.props.panel(q(t, -hwF, -0.9), q(t, hwF, -0.9), q(t1, -hwF, -0.9), q(t1, hwF, -0.9), white * 0.8)
                for sd: Float in [-1, 1] {
                    k.props.panel(q(t, sd * hwF, -0.9), q(t1, sd * hwF, -0.9), q(t, sd * hwF, 0.1), q(t1, sd * hwF, 0.1), white)
                    k.props.panel(q(t, sd * (hwF - 0.1), 0.1), q(t1, sd * (hwF - 0.1), 0.1), q(t, sd * (hwF - 0.1), 1.2), q(t1, sd * (hwF - 0.1), 1.2), glass)
                    k.props.beam(q(t, sd * (hwF - 0.1), 1.2), q(t1, sd * (hwF - 0.1), 1.2), width: 0.1, white)
                }
                // A row of lights along the deck's edge.
                if Int(t / 10) != Int(t1 / 10) { k.halo(q(t1, 0, 1.3), col(0xE8F0FF, 1.6), size: 0.5) }
                t = t1
            }
            // Pylons over the railway's piers, leaning out from it, each with a fan of stays to both sides of the deck.
            for i in 1..<spans {
                let ps = fa + step * Float(i)
                let rp = frame(ps).p
                let tAt = simd_dot(SIMD2(rp.x, rp.z) - a, d)
                guard tAt > 8, tAt < len - 8 else { continue }
                let foot = q(tAt, 0, -0.9)
                let lean = railMid.r * (side * 6)
                let top = foot + SIMD3(0, 24, 0) + lean
                k.props.frustum(foot - SIMD3(0, 1, 0), top, r0: 0.55, r1: 0.25, sides: 8, white)
                // The strut and collar that tie it back to the railway's pier.
                let pierTop = frame(ps).at(side * (half - 1.2), rp.y - 2.2)
                k.props.beam(foot - SIMD3(0, 1, 0), pierTop, width: 0.45, white * 0.9)
                k.halo(top + SIMD3(0, 0.6, 0), col(0xE8F0FF, 1.4), size: 0.8)
                for dt: Float in stride(from: -21, through: 21, by: 3.5) where abs(dt) > 1 {
                    let ta = tAt + dt
                    guard ta > 1, ta < len - 1 else { continue }
                    for sd: Float in [-1, 1] { k.props.beam(top - SIMD3(0, 1.2 + abs(dt) * 0.12, 0), q(ta, sd * (hwF + 0.1), 0.1), width: 0.05, white * 0.92) }
                }
            }
        }
    }
}

// MARK: - The bridges you don't ride, and a suspension bridge's towers

extension Landmarks.CityBuild {
        // MARK: The other bridges (the railway is in CityRails.swift)

        /// The bridges over the river that the road doesn't use, from bank to bank: the cable-stayed ones, the arch
        /// bridges each in its own look, anything else as a plain deck on piers (all by name, `looks`); then the railway
        /// bridges.
        static func otherBridges(_ w: WorldModel, _ city: CityWorld, looks: BridgeLooks, _ add: (Landmarks.Kit, SIMD2<Float>) -> Void) {
            guard let wl = w.waterLevel else { return }
            defer { railBridges(w, city, looks: looks, add) }
            for br in city.bridges where !br.ridden && br.line.count >= 2 {
                if looks.lowSuspension.contains(where: { br.name.contains($0) }) {
                    var kit = Landmarks.Kit()
                    lowSuspensionFootbridge(&kit, w, city, br.line, wl)
                    add(kit, (br.line[0] + br.line[br.line.count - 1]) / 2)
                    continue
                }
                if looks.cableStayed.contains(where: { br.name.contains($0) }) {
                    var kit = Landmarks.Kit()
                    cableStayedBridge(&kit, w, city, br.line, wl)
                    add(kit, br.line[br.line.count / 2])
                    continue
                }
                if br.kind != "foot", let arch = looks.arch(named: br.name) {
                    var kit = Landmarks.Kit()
                    unriddenArchBridge(&kit, w, city, name: br.name, br.line, wl, arch)
                    add(kit, br.line[br.line.count / 2])
                    continue
                }
                let look = looks.plain(named: br.name)
                let half: Float = br.kind == "foot" ? 3.5 : 12.5
                let a = br.line[0], b = br.line[br.line.count - 1]
                let deck = max(w.ground(a.x, a.y).h, w.ground(b.x, b.y).h, wl + 5.5) + 1.8
                var kit = Landmarks.Kit()
                var length: Float = 0
                for i in 0..<(br.line.count - 1) { length += simd_distance(br.line[i], br.line[i + 1]) }
                let spans = max(Int(length / 45), 3)
                var s: Float = 0
                var pierAt: Float = length / Float(spans)
                for i in 0..<(br.line.count - 1) {
                    let p = br.line[i], q = br.line[i + 1]
                    let l = simd_distance(p, q)
                    guard l > 0.5 else { continue }
                    let d = (q - p) / l
                    let nrm = SIMD2(-d.y, d.x)
                    var t: Float = 0
                    while t < l - 0.01 {
                        let step = min(6, l - t)
                        let p0 = p + d * t, p1 = p + d * (t + step)
                        func v(_ pt: SIMD2<Float>, _ o: Float, _ y: Float) -> SIMD3<Float> { SIMD3(pt.x + nrm.x * o, y, pt.y + nrm.y * o) }
                        kit.props.panel(v(p0, -half, deck), v(p1, -half, deck), v(p0, half, deck), v(p1, half, deck), col(0x9EA09C))
                        kit.props.panel(v(p0, -half, deck - look.depth), v(p1, -half, deck - look.depth), v(p0, half, deck - look.depth), v(p1, half, deck - look.depth), col(0x3E4A44))
                        for sd: Float in [-1, 1] {
                            let o = sd * (half + 0.3)
                            kit.props.panel(v(p0, o, deck - look.depth), v(p1, o, deck - look.depth), v(p0, o, deck - 0.3), v(p1, o, deck - 0.3), look.fascia)
                            kit.props.panel(v(p0, o, deck - 0.3), v(p1, o, deck - 0.3), v(p0, o, deck + 0.2), v(p1, o, deck + 0.2), look.band)
                            kit.props.panel(v(p0, o, deck + 0.2), v(p1, o, deck + 0.2), v(p0, o, deck + 1.3), v(p1, o, deck + 1.3), look.parapet)
                        }
                        // Lamps every 24 m.
                        if Int(s / 24) != Int((s + step) / 24) {
                            for sd: Float in [-1, 1] {
                                let foot = v(p1, sd * (half + 0.1), deck)
                                kit.props.prism(foot, r0: 0.2, r1: 0.12, height: 5.6, sides: 6, look.parapet * 0.8)
                                let head = foot + SIMD3(0, 6, 0)
                                kit.glow.box(head - SIMD3(0, 0.25, 0), SIMD3(0.36, 0.5, 0.36), col(0xFFE0A0, 1.4))
                                kit.halo(head, col(0xFFC878, 1.8), size: 0.7)
                            }
                        }
                        // Piers with cutwaters, and an arch face between them.
                        if s + step >= pierAt && pierAt < length - 10 {
                            let pp = p + d * min(t + step, l)
                            let bottom = city.inRiver(pp) ? wl - 3 : w.ground(pp.x, pp.y).h - 1
                            kit.props.box(SIMD3(pp.x, bottom, pp.y), SIMD3(2 * half + 1.2, deck - look.depth - bottom, 4.6), yaw: yawFacing(d), look.stone)
                            for sd: Float in [-1, 1] {
                                let tip = v(pp, sd * (half + 0.9), bottom)
                                kit.props.prism(tip, r0: 2.3, r1: 2.3, height: wl + 2.6 - bottom, sides: 4, look.stone, twist: atan2(nrm.y, nrm.x))
                                kit.props.prism(tip + SIMD3(0, wl + 2.6 - bottom, 0), r0: 2.3, r1: 0, height: 1.6, sides: 4, look.stone * 0.9, twist: atan2(nrm.y, nrm.x))
                            }
                            pierAt += length / Float(spans)
                        }
                        s += step
                        t += step
                    }
                }
                // Arches: elliptical spandrel faces between the piers on both sides.
                let span = length / Float(spans)
                for k in 0..<spans {
                    let s0 = Float(k) * span + 2.3, s1 = Float(k + 1) * span - 2.3
                    var prev: (SIMD3<Float>, SIMD3<Float>, Float)?
                    for j in 0...10 {
                        let u = Float(j) / 10
                        let at = s0 + (s1 - s0) * u
                        let (pt, dir) = point(on: br.line, at: at)
                        let nrm = SIMD2(-dir.y, dir.x)
                        let bottom = deck - look.depth
                        let apex = bottom - 0.6
                        let spring = wl + 1.0
                        let y = min(spring + (apex - spring) * sqrt(max(0, 1 - (2 * u - 1) * (2 * u - 1))), bottom - 0.2)
                        let left = SIMD3(pt.x - nrm.x * (half + 0.3), y, pt.y - nrm.y * (half + 0.3))
                        let right = SIMD3(pt.x + nrm.x * (half + 0.3), y, pt.y + nrm.y * (half + 0.3))
                        if let (pl, pr, py) = prev {
                            for (q0, q1) in [(pl, left), (pr, right)] {
                                kit.props.panel(SIMD3(q0.x, py, q0.z), SIMD3(q1.x, y, q1.z), SIMD3(q0.x, bottom, q0.z), SIMD3(q1.x, bottom, q1.z), look.fascia * 0.92)
                            }
                            kit.props.panel(SIMD3(pl.x, py, pl.z), SIMD3(pr.x, py, pr.z), left, right, col(0x3E4A44))
                        }
                        prev = (left, right, y)
                    }
                }
                add(kit, (a + b) / 2)
            }
        }

        /// A cable-stayed bridge with suspension chains, its towers' cast-iron columns and gilt finials, painted as
        /// it is (and lit along its cables at night).
        static func cableStayedBridge(_ k: inout Landmarks.Kit, _ w: WorldModel, _ city: CityWorld, _ line: [SIMD2<Float>], _ wl: Float) {
            let pink = col(0xE6A9B9), green = col(0xA9D4C4), blue = col(0x9EC3E6), white = col(0xF2EEE6), iron = col(0x6E6A72), stone = col(0xA8A296)
            let bulb = col(0xFFE6B0, 2.2)
            var length: Float = 0
            for i in 0..<(line.count - 1) { length += simd_distance(line[i], line[i + 1]) }
            let banks = bankHeights(w, city, line, wl)
            let deck = max(banks.0, banks.1, wl + 6.5) + 0.3
            let half: Float = 6.4
            // The towers stand on the two river piers, about a quarter of the way in from each bank.
            let towers: [Float] = [length * 0.26, length * 0.74]
            func at(_ s: Float, _ o: Float, _ y: Float) -> SIMD3<Float> {
                let (q, d) = point(on: line, at: s)
                let n = SIMD2(-d.y, d.x)
                return SIMD3(q.x + n.x * o, y, q.y + n.y * o)
            }
            // Deck: slab, fascia girders in green with a pink band, parapet rails with posts, lamps every 15 m.
            var s: Float = 0
            while s < length - 0.01 {
                let step = min(4, length - s)
                let (q0, d) = point(on: line, at: s)
                let (q1, _) = point(on: line, at: s + step)
                let n = SIMD2(-d.y, d.x)
                func v(_ q: SIMD2<Float>, _ o: Float, _ y: Float) -> SIMD3<Float> { SIMD3(q.x + n.x * o, y, q.y + n.y * o) }
                k.props.panel(v(q0, -half, deck), v(q1, -half, deck), v(q0, half, deck), v(q1, half, deck), col(0x8E8C86))
                k.props.panel(v(q0, -half, deck - 1.6), v(q1, -half, deck - 1.6), v(q0, half, deck - 1.6), v(q1, half, deck - 1.6), col(0x4A4A50))
                for sd: Float in [-1, 1] {
                    let o = sd * (half + 0.25)
                    k.props.panel(v(q0, o, deck - 1.6), v(q1, o, deck - 1.6), v(q0, o, deck - 0.4), v(q1, o, deck - 0.4), green)
                    k.props.panel(v(q0, o, deck - 0.4), v(q1, o, deck - 0.4), v(q0, o, deck + 0.1), v(q1, o, deck + 0.1), pink)
                    k.props.beam(v(q0, o, deck + 1.15), v(q1, o, deck + 1.15), width: 0.08, white)
                    k.props.beam(v(q0, o, deck + 0.7), v(q1, o, deck + 0.7), width: 0.05, white)
                    if Int(s / 4) % 2 == 0 { k.props.box(v(q0, o, deck), SIMD3(0.14, 1.2, 0.14), yaw: yawFacing(d), white) }
                    // The bulbs along the parapet.
                    k.glow.box(v(q0, o, deck + 1.25), SIMD3(0.12, 0.12, 0.12), bulb)
                }
                if Int(s / 15) != Int((s + step) / 15) {
                    for sd: Float in [-1, 1] {
                        let foot = v(q1, sd * (half + 0.2), deck)
                        k.props.prism(foot, r0: 0.22, r1: 0.14, height: 4.4, sides: 8, iron)
                        k.props.prism(foot + SIMD3(0, 4.4, 0), r0: 0.5, r1: 0.3, height: 0.9, sides: 8, white)
                        k.glow.box(foot + SIMD3(0, 4.5, 0), SIMD3(0.4, 0.55, 0.4), col(0xFFE0A0, 1.6))
                        k.halo(foot + SIMD3(0, 4.8, 0), col(0xFFC878, 1.6), size: 0.8)
                    }
                }
                s += step
            }
            // Towers, stays and chains.
            var tops: [[SIMD3<Float>]] = []
            for ts in towers {
                var pair: [SIMD3<Float>] = []
                let (q, d) = point(on: line, at: ts)
                // The piers: a cast-iron cylinder from the river bed under each tower, a cross girder between them.
                let bottom = city.inRiver(q) ? wl - 7.5 : w.ground(q.x, q.y).h - 1
                for sd: Float in [-1, 1] {
                    let foot = at(ts, sd * (half + 0.9), bottom)
                    k.props.prism(foot, r0: 2.4, r1: 2.4, height: deck - 1.9 - bottom, sides: 12, iron * 0.9)
                    k.props.prism(foot + SIMD3(0, deck - 1.9 - bottom, 0), r0: 2.6, r1: 2.2, height: 0.5, sides: 12, pink)
                }
                k.props.box(SIMD3(q.x, deck - 2.6, q.y), SIMD3(2 * half + 2, 1.0, 1.2), yaw: yawFacing(d), green * 0.8)
                for sd: Float in [-1, 1] {
                    let foot = at(ts, sd * (half + 0.9), deck - 1.6)
                    let h: Float = 21
                    // Octagonal cast-iron leg, banded in the three colours, with its ornate cap and finial.
                    k.props.prism(foot, r0: 1.35, r1: 1.2, height: h, sides: 8, pink)
                    for (y, c) in [(Float(3), green), (7, blue), (11, green), (15, blue)] { k.props.prism(foot + SIMD3(0, y, 0), r0: 1.32, r1: 1.32, height: 0.9, sides: 8, c) }
                    k.props.prism(foot + SIMD3(0, h, 0), r0: 1.6, r1: 1.3, height: 1.4, sides: 8, white)
                    k.props.prism(foot + SIMD3(0, h + 1.4, 0), r0: 1.2, r1: 0.1, height: 3.2, sides: 8, green)
                    k.props.prism(foot + SIMD3(0, h + 4.6, 0), r0: 0.35, r1: 0.3, height: 0.7, sides: 8, col(0xE8C860))
                    k.halo(foot + SIMD3(0, h + 5.2, 0), bulb * 0.5, size: 1.2)
                    pair.append(foot + SIMD3(0, h, 0))
                }
                // The fan of stays: from the tower top down to the deck both ways, every 3.5 m to 50 m out.
                for sd in 0..<2 {
                    let top = pair[sd]
                    let o = (sd == 0 ? -1 : 1) * (half + 0.6)
                    var dIdx: Float = 3.5
                    while dIdx <= 52 {
                        for dir: Float in [-1, 1] {
                            let sDeck = ts + dir * dIdx
                            guard sDeck > 2, sDeck < length - 2 else { continue }
                            let anchor = at(sDeck, o, deck + 1.0)
                            k.props.beam(top + SIMD3(0, -0.8, 0), anchor, width: 0.09, white)
                            // A bulb halfway down each stay.
                            k.glow.box((top + anchor) / 2, SIMD3(0.12, 0.12, 0.12), bulb)
                        }
                        dIdx += 3.5
                    }
                }
                tops.append(pair)
            }
            // The chains between the towers, sagging to a little above the deck, with hangers every 6 m.
            for sd in 0..<2 {
                let t0 = tops[0][sd], t1 = tops[1][sd]
                let sag: Float = 14
                var prev = t0
                for j in 1...24 {
                    let u = Float(j) / 24
                    let sMid = towers[0] + (towers[1] - towers[0]) * u
                    let o = (sd == 0 ? -1 : 1) * (half + 0.9)
                    let y = t0.y + (t1.y - t0.y) * u - sag * 4 * u * (1 - u)
                    let p = at(sMid, o, y)
                    k.props.beam(prev, p, width: 0.28, blue)
                    if j % 2 == 0, j < 24 {
                        k.props.beam(p, at(sMid, o, deck + 1.0), width: 0.07, white)
                        k.glow.box(p, SIMD3(0.14, 0.14, 0.14), bulb)
                    }
                    prev = p
                }
                // From each tower down to the abutments.
                for (ti, ts) in towers.enumerated() {
                    let end: Float = ti == 0 ? 3 : length - 3
                    let o = (sd == 0 ? -1 : 1) * (half + 0.9)
                    var prev2 = tops[ti][sd]
                    for j in 1...8 {
                        let u = Float(j) / 8
                        let sMid = ts + (end - ts) * u
                        let y = tops[ti][sd].y + (deck + 1.2 - tops[ti][sd].y) * (u * u)
                        let p = at(sMid, o, y)
                        k.props.beam(prev2, p, width: 0.28, blue)
                        prev2 = p
                    }
                }
            }
            // Abutments at the banks, wide enough for the toll booths; the 1973 pier: two concrete columns and a crosshead.
            for (s0, s1) in [(Float(-3), Float(9)), (length - 9, length + 3)] {
                let (q, d) = point(on: line, at: min(max((s0 + s1) / 2, 0), length))
                k.props.box(SIMD3(q.x, wl - 7.5, q.y), SIMD3(2 * half + 9, deck - 0.05 - (wl - 7.5), s1 - s0), yaw: yawFacing(d), stone)
            }
            let midS = (towers[0] + towers[1]) / 2
            let (mq, md) = point(on: line, at: midS)
            for sd: Float in [-1, 1] {
                k.props.box(at(midS, sd * (half - 1.6), wl - 7.5), SIMD3(1.8, deck - 2.4 - (wl - 7.5), 2.4), yaw: yawFacing(md), col(0xB9B5AB))
            }
            k.props.box(SIMD3(mq.x, deck - 2.4, mq.y), SIMD3(2 * half + 0.4, 0.8, 2.6), yaw: yawFacing(md), col(0xB0ACA2))
            // Toll booths at each end: octagonal huts with pointed roofs.
            for (sEnd, dir) in [(Float(4), Float(1)), (length - 4, -1)] {
                for sd: Float in [-1, 1] {
                    let foot = at(sEnd, sd * (half + 2.4), deck)
                    k.props.prism(foot, r0: 1.5, r1: 1.5, height: 2.9, sides: 8, white)
                    k.props.prism(foot + SIMD3(0, 1.2, 0), r0: 1.52, r1: 1.52, height: 0.9, sides: 8, green)
                    k.props.prism(foot + SIMD3(0, 2.9, 0), r0: 1.9, r1: 0.1, height: 1.9, sides: 8, pink)
                    k.props.prism(foot + SIMD3(0, 4.8, 0), r0: 0.2, r1: 0.05, height: 0.8, sides: 6, col(0xE8C860))
                    _ = dir
                }
            }
        }

        /// A point and direction `at` metres along a polyline.
        static func point(on line: [SIMD2<Float>], at s: Float) -> (SIMD2<Float>, SIMD2<Float>) {
            var acc: Float = 0
            for i in 0..<(line.count - 1) {
                let l = simd_distance(line[i], line[i + 1])
                if acc + l >= s || i == line.count - 2 {
                    let d = l > 1e-4 ? (line[i + 1] - line[i]) / l : SIMD2(1, 0)
                    return (line[i] + d * min(max(s - acc, 0), l), d)
                }
                acc += l
            }
            return (line[0], SIMD2(1, 0))
        }

        /// A self-anchored suspension bridge, drawn along the road where it crosses the water (`e` = mid, water start,
        /// water end): steel towers in cream with red bands and lattice bracing over the main span, the red main cables
        /// sagging between them and running down to the abutments, cream hangers every 3 m, the stiffening girders with
        /// a railing along the carriageway, granite piers with cutwaters under the towers, and the stone abutment pylons
        /// at the banks with the gilt lamps at each entrance. The deck, its footways outside the towers and its lamp
        /// standards are `Landmarks.suspensionDeck`.
        static func suspensionBridge(_ k: inout Landmarks.Kit, _ w: WorldModel, _ e: [Float]) {
            guard e.count >= 3 else { return }
            let line = w.route.main
            let hw = RouteMap.halfWidth
            let wl = w.waterLevel ?? (line.height(Double(e[0])) - 8)
            let cream = col(0xE9E4DA), red = col(0xB8322E), steel = col(0xD8D4CA), stone = col(0xA8A296), lattice = col(0x4A4A52), gilt = col(0xE2BC50)
            let wa = Double(e[1]), wb = Double(e[2])
            let towers = [wa + 62, wb - 62]
            let cable = Landmarks.suspensionCable
            func frame(_ s: Double) -> (p: SIMD3<Float>, r: SIMD3<Float>, d: SIMD2<Float>) {
                let r = line.right(s)
                return (line.point(s), SIMD3(r.x, 0, r.y), line.direction(s))
            }
            let towerH: Float = 17
            // The stiffening girders under the cables, with a railing on them.
            var s = wa - 10
            while s < wb + 10 {
                let f = frame(s), g = frame(min(s + 4, wb + 10))
                for sd: Float in [-1, 1] {
                    let o = cable
                    let a0 = f.p + f.r * sd * o, a1 = g.p + g.r * sd * o
                    // Deep plate girder along each edge, cream, with a red band at the deck line.
                    k.props.panel(a0 - SIMD3(0, 2.4, 0), a1 - SIMD3(0, 2.4, 0), a0 + SIMD3(0, 0.2, 0), a1 + SIMD3(0, 0.2, 0), cream)
                    k.props.beam(a0 + SIMD3(0, 0.25, 0), a1 + SIMD3(0, 0.25, 0), width: 0.3, red)
                    // Railings: posts every 2 m, two rails.
                    k.props.beam(a0 + SIMD3(0, 1.15, 0), a1 + SIMD3(0, 1.15, 0), width: 0.07, steel)
                    k.props.beam(a0 + SIMD3(0, 0.7, 0), a1 + SIMD3(0, 0.7, 0), width: 0.05, steel)
                    for q: Float in [0, 0.5] {
                        let post = a0 + (a1 - a0) * q
                        k.props.box(post + SIMD3(0, 0.2, 0), SIMD3(0.1, 1.0, 0.1), yaw: yawFacing(f.d), steel)
                    }
                }
                s += 4
            }
            var tops: [[SIMD3<Float>]] = []
            for ts in towers {
                let f = frame(ts)
                var side: [SIMD3<Float>] = []
                // The pier: granite from the river bed, with pointed cutwaters each side.
                k.props.box(SIMD3(f.p.x, wl - 7.5, f.p.z), SIMD3(2 * cable + 9, f.p.y - 2.6 - (wl - 7.5), 10), yaw: yawFacing(f.d), stone)
                for sd: Float in [-1, 1] {
                    let tip = f.p + f.r * sd * (cable + 4.5)
                    k.props.prism(SIMD3(tip.x, wl - 7.5, tip.z), r0: 5, r1: 5, height: 9.7, sides: 4, stone, twist: atan2(f.r.z, f.r.x))
                    k.props.prism(SIMD3(tip.x, wl + 2.2, tip.z), r0: 5, r1: 0, height: 2.2, sides: 4, stone * 0.92, twist: atan2(f.r.z, f.r.x))
                }
                for sd: Float in [-1, 1] {
                    let foot = f.p + f.r * sd * cable
                    let legBase = foot - SIMD3(0, 2.4, 0)
                    // The leg: a cream steel box with dark lattice panels on its faces, red bands, the top in red.
                    k.props.box(legBase, SIMD3(2.4, towerH + 2.4, 2.4), yaw: yawFacing(f.d), cream)
                    for face in 0..<4 {
                        let a = yawFacing(f.d) + Float(face) * .pi / 2
                        let out = SIMD3<Float>(sin(a), 0, cos(a)) * 1.22
                        var y: Float = 1.0
                        while y < towerH - 2 {
                            k.props.box(foot + out + SIMD3(0, y, 0), SIMD3(1.7, 1.8, 0.08), yaw: a, lattice)
                            k.props.box(foot + out * 1.02 + SIMD3(0, y + 0.85, 0), SIMD3(1.7, 0.16, 0.06), yaw: a, cream)
                            y += 2.6
                        }
                    }
                    for band: Float in [4, 9, 14] { k.props.box(foot + SIMD3(0, band, 0), SIMD3(2.55, 0.7, 2.55), yaw: yawFacing(f.d), red) }
                    k.props.box(foot + SIMD3(0, towerH, 0), SIMD3(2.9, 1.0, 2.9), yaw: yawFacing(f.d), red)
                    // The cap: a cream lantern under a red roof and a gilt finial.
                    k.props.prism(foot + SIMD3(0, towerH + 1, 0), r0: 0.9, r1: 0.75, height: 1.1, sides: 8, cream)
                    k.glow.box(foot + SIMD3(0, towerH + 1.25, 0), SIMD3(1.3, 0.6, 1.3), yaw: yawFacing(f.d), col(0xFFE6B4, 1.2))
                    k.props.prism(foot + SIMD3(0, towerH + 2.1, 0), r0: 0.95, r1: 0.1, height: 1.0, sides: 8, red)
                    k.props.prism(foot + SIMD3(0, towerH + 3.1, 0), r0: 0.18, r1: 0.04, height: 0.9, sides: 6, gilt)
                    k.halo(foot + SIMD3(0, towerH + 1.5, 0), col(0xFFE0A8, 1.5), size: 1.0)
                    side.append(foot + SIMD3(0, towerH, 0))
                }
                // Portal beam between the legs with a lattice panel under it.
                k.props.beam(side[0] + SIMD3(0, -1.2, 0), side[1] + SIMD3(0, -1.2, 0), width: 1.2, cream)
                k.props.panel(side[0] + SIMD3(0, -3.6, 0), side[1] + SIMD3(0, -3.6, 0), side[0] + SIMD3(0, -1.8, 0), side[1] + SIMD3(0, -1.8, 0), lattice)
                tops.append(side)
            }
            // Main cables: sag between the towers, then down to the deck ends on the side spans; hangers every 3 m.
            for sd in 0..<2 {
                let t0 = tops[0][sd], t1 = tops[1][sd]
                let sag: Float = towerH - 2.6
                var prev = t0
                let steps = 48
                for j in 1...steps {
                    let u = Float(j) / Float(steps)
                    let s = towers[0] + (towers[1] - towers[0]) * Double(u)
                    let f = frame(s)
                    let y = t0.y + (t1.y - t0.y) * u - sag * 4 * u * (1 - u)
                    let p = SIMD3(f.p.x, 0, f.p.z) + f.r * (sd == 0 ? -1 : 1) * cable + SIMD3(0, y, 0)
                    k.props.beam(prev, p, width: 0.4, red)
                    if j < steps { k.props.beam(p, SIMD3(p.x, f.p.y + 0.2, p.z), width: 0.08, steel) }
                    prev = p
                }
                for (ti, ts) in towers.enumerated() {
                    let end = ti == 0 ? wa - 6 : wb + 6
                    let fe = frame(end)
                    let anchor = SIMD3(fe.p.x, fe.p.y + 1.3, fe.p.z) + fe.r * (sd == 0 ? -1 : 1) * cable
                    var prev2 = tops[ti][sd]
                    for j in 1...16 {
                        let u = Float(j) / 16
                        let s = ts + (end - ts) * Double(u)
                        let f = frame(s)
                        let y = tops[ti][sd].y + (anchor.y - tops[ti][sd].y) * (u * u)
                        let p = SIMD3(f.p.x, 0, f.p.z) + f.r * (sd == 0 ? -1 : 1) * cable + SIMD3(0, y, 0)
                        k.props.beam(prev2, p, width: 0.4, red)
                        if j < 16 { k.props.beam(p, SIMD3(p.x, f.p.y + 0.2, p.z), width: 0.08, steel) }
                        prev2 = p
                    }
                    // The abutment pylon the cable anchors into: a stone block, and on it one of the entrance lamps, a
                    // lantern under a gilt galleon.
                    let fa = frame(end)
                    let pylon = fa.p + fa.r * (sd == 0 ? -1 : 1) * cable
                    k.props.box(SIMD3(pylon.x, fa.p.y - 1.5, pylon.z), SIMD3(3.0, 4.4, 5.0), yaw: yawFacing(fa.d), stone)
                    k.props.box(SIMD3(pylon.x, fa.p.y + 2.9, pylon.z), SIMD3(3.4, 0.4, 5.4), yaw: yawFacing(fa.d), stone * 1.05)
                    let post = SIMD3(pylon.x, fa.p.y + 3.3, pylon.z)
                    k.props.prism(post, r0: 0.3, r1: 0.18, height: 3.4, sides: 8, cream)
                    k.props.prism(post + SIMD3(0, 1.2, 0), r0: 0.33, r1: 0.33, height: 0.3, sides: 8, red)
                    k.glow.box(post + SIMD3(0, 3.4, 0), SIMD3(0.6, 0.8, 0.6), yaw: yawFacing(fa.d), col(0xFFE0A0, 1.5))
                    k.props.prism(post + SIMD3(0, 4.2, 0), r0: 0.45, r1: 0.1, height: 0.4, sides: 8, red)
                    k.halo(post + SIMD3(0, 3.8, 0), col(0xFFC878, 1.8), size: 1.0)
                    // The galleon: hull, three masts, sails.
                    let gy = yawFacing(fa.d) + .pi / 2
                    k.props.box(post + SIMD3(0, 4.6, 0), SIMD3(0.5, 0.4, 1.6), yaw: gy, gilt)
                    k.props.box(post + SIMD3(0, 4.85, 0), SIMD3(0.06, 1.2, 0.06), yaw: gy, gilt)
                    k.props.box(post + SIMD3(0, 5.15, 0), SIMD3(0.75, 0.55, 0.05), yaw: gy + .pi / 2, gilt * 1.08)
                }
            }
        }
}

// MARK: - The ridden road's deck over the river

extension Landmarks {
    private static func rc(_ hex: UInt32, _ k: Float = 1) -> SIMD3<Float> { Atmosphere.lin(hex, k) }

    /// The road deck over the river for one chunk's stretch (a ≤ s < b): a suspension deck, or arches in a look
    /// (`BridgeLooks`, the crossing's own carriageway and edge); a crossing without a style is a painted deck with
    /// footways, parapets and lamps. A lake's bridge is built whole (`lakeBridge`).
    static func riverBridge(_ ch: inout RouteDressing.Chunk, _ w: WorldModel, _ line: RoutePolyline, _ x: BridgeCrossing, looks: BridgeLooks,
                            from a: Double, to b: Double) {
        let hw = RouteMap.halfWidth
        switch x.style {
        case lakeBridgeStyle:
            return
        case "suspension":
            suspensionDeck(&ch, w, line, x, from: a, to: b)
            return
        default:
            if var look = looks.arches[x.style] {
                if !x.extras { look.extra = .none }
                look.carriage = hw + x.carriage
                look.halfWidth = look.carriage + x.outside
                riddenArches(&ch, w, line, x, look: look, from: a, to: b)
                return
            }
        }
        let outer = hw + 3.5
        let wl = w.waterLevel ?? (line.height(x.mid) - 8)
        let fascia = rc(0x6FB2E2), band = rc(0xF2F5F8), parapet = rc(0x6FB2E2), rail = rc(0xF2F5F8)
        let pave = rc(0xA9A59E), under = rc(0x3E4A44), stone = rc(0xA8A296)
        let depth: Float = 2.4
        func frame(_ s: Double) -> (p: SIMD3<Float>, r: SIMD3<Float>, d: SIMD2<Float>) {
            let r = line.right(s)
            return (line.point(s), SIMD3(r.x, 0, r.y), line.direction(s))
        }
        let lo = max(x.s0, a), hi = min(x.s1, b)
        if hi > lo {
            var s = lo
            while s < hi - 0.01 {
                let s1 = min(s + 3, hi)
                let f0 = frame(s), f1 = frame(s1)
                for side: Float in [-1, 1] {
                    let r0 = f0.r * side, r1 = f1.r * side
                    let foot0 = f0.p + SIMD3(0, 0.16, 0), foot1 = f1.p + SIMD3(0, 0.16, 0)
                    ch.props.panel(foot0 + r0 * (hw + 0.05), foot1 + r1 * (hw + 0.05), foot0 + r0 * outer, foot1 + r1 * outer, pave)
                    ch.props.panel(f0.p + r0 * (hw + 0.05) - SIMD3(0, 0.2, 0), f1.p + r1 * (hw + 0.05) - SIMD3(0, 0.2, 0),
                                   foot0 + r0 * (hw + 0.05), foot1 + r1 * (hw + 0.05), rc(0xD0CCC4))
                    // Outer face: the deck's fascia, a cornice band, then the parapet.
                    let o0 = f0.p + r0 * (outer + 0.3), o1 = f1.p + r1 * (outer + 0.3)
                    ch.props.panel(o0 - SIMD3(0, depth, 0), o1 - SIMD3(0, depth, 0), o0 - SIMD3(0, 0.35, 0), o1 - SIMD3(0, 0.35, 0), fascia)
                    ch.props.panel(o0 - SIMD3(0, 0.35, 0), o1 - SIMD3(0, 0.35, 0), o0 + SIMD3(0, 0.2, 0), o1 + SIMD3(0, 0.2, 0), band)
                    ch.props.panel(o0 + SIMD3(0, 0.2, 0), o1 + SIMD3(0, 0.2, 0), o0 + SIMD3(0, 1.25, 0), o1 + SIMD3(0, 1.25, 0), parapet)
                    let i0 = f0.p + r0 * (outer - 0.05), i1 = f1.p + r1 * (outer - 0.05)
                    ch.props.panel(i0 + SIMD3(0, 0.16, 0), i1 + SIMD3(0, 0.16, 0), i0 + SIMD3(0, 1.25, 0), i1 + SIMD3(0, 1.25, 0), parapet * 0.9)
                    ch.props.panel(i0 + SIMD3(0, 1.25, 0), i1 + SIMD3(0, 1.25, 0), o0 + SIMD3(0, 1.25, 0), o1 + SIMD3(0, 1.25, 0), rail)
                }
                // Underside.
                ch.props.panel(f0.p - f0.r * (outer + 0.3) - SIMD3(0, depth, 0), f0.p + f0.r * (outer + 0.3) - SIMD3(0, depth, 0),
                               f1.p - f1.r * (outer + 0.3) - SIMD3(0, depth, 0), f1.p + f1.r * (outer + 0.3) - SIMD3(0, depth, 0), under)
                s = s1
            }
            // Parapet posts and lamp standards.
            let spacing = 30.0
            var ls = (lo / spacing).rounded(.up) * spacing
            while ls < hi {
                let f = frame(ls)
                for side: Float in [-1, 1] {
                    let foot = f.p + f.r * side * (outer + 0.1)
                    let yaw = yawFacing(f.d)
                    ch.props.box(foot + SIMD3(0, 0.1, 0), SIMD3(0.5, 1.5, 0.5), yaw: yaw, rail)
                    let top = foot + SIMD3(0, 6.6, 0)
                    ch.props.prism(foot + SIMD3(0, 1.4, 0), r0: 0.2, r1: 0.12, height: 5.2, sides: 6, rc(0x1E2228))
                    let h = top + SIMD3(0, 0.45, 0)
                    ch.glow.box(h - SIMD3(0, 0.25, 0), SIMD3(0.36, 0.5, 0.36), yaw: yaw, rc(0xFFE0A0, 1.4))
                    RouteDressing.halo(&ch, h, color: rc(0xFFC878, 1.8), size: 0.7)
                    let poolAt = f.p + f.r * side * (hw - 1) + SIMD3(0, 0.08, 0)
                    let pc = rc(0xFFB061, 3) * 0.07, rr: Float = 7
                    let q0 = ch.pools.vertex(poolAt + SIMD3(-rr, 0, -rr), pc, uv: SIMD2(0, 0)), q1 = ch.pools.vertex(poolAt + SIMD3(rr, 0, -rr), pc, uv: SIMD2(1, 0))
                    let q2 = ch.pools.vertex(poolAt + SIMD3(-rr, 0, rr), pc, uv: SIMD2(0, 1)), q3 = ch.pools.vertex(poolAt + SIMD3(rr, 0, rr), pc, uv: SIMD2(1, 1))
                    ch.pools.quad(q0, q1, q2, q3)
                    ch.lamps.append(top)
                }
                ls += spacing
            }
        }
        // Abutments at the river walls (each drawn by the chunk it falls in).
        func inChunk(_ s: Double) -> Bool { s >= a && s < b }
        for s in [x.wa, x.wb] where inChunk(s) {
            let f = frame(s)
            let p = f.p
            ch.props.box(SIMD3(p.x, wl - 4, p.z), SIMD3(2 * outer + 1.6, p.y - depth - (wl - 4) + 0.05, 9), yaw: yawFacing(f.d), stone)
        }
    }
}

extension Landmarks {
    /// A crossing of a lake, built whole as a stone bridge (`BridgeCrossing.style`).
    static let lakeBridgeStyle = "lake"

    /// A stone bridge over a lake: five segmental arches on piers with semicircular cutwaters, channelled spandrels
    /// and scrolled keystones, and a cornice on consoles under a balustraded parapet with a die over every pier. At
    /// each end, past a pilaster-buttress, a small round arch spans the lakeside path. The road rises a little to the
    /// middle (the hump is in the course's profile, so the deck and the riders follow the same road heights). Built
    /// along the ride's own road, with a full version for near (about 6,500 triangles) and a light one for far off
    /// (about 1,000); the road itself is the ride's.
    static func lakeBridge(_ k: inout Landmarks.Kit, far: inout Landmarks.Kit, _ w: WorldModel, _ x: BridgeCrossing) {
        let line = w.route.main
        let L = Float(x.s1 - x.s0)
        guard L > 30 else { return }
        func frame(_ s: Float) -> DeckFrame {
            let at = x.s0 + Double(s)
            let r = line.right(at)
            return DeckFrame(p: line.point(at), r: SIMD3(r.x, 0, r.y), d: line.direction(at))
        }
        func deck(_ s: Float) -> Float { frame(s).p.y }
        // The water it stands in: the lake under its middle, else the nearest one.
        let mid = line.position(x.mid)
        var wl = deck(L / 2) - 5.3
        if let i = w.lakes.first(containing: mid), i < w.lakeLevels.count {
            wl = w.lakeLevels[i]
        } else {
            var best = Float.greatestFiniteMagnitude
            w.lakes.forEachCandidate(mid, margin: 60) { i in
                let d = w.lakes.polys[Int(i)].signedDistance(mid)
                if d < best, Int(i) < w.lakeLevels.count { best = d; wl = w.lakeLevels[Int(i)] }
            }
        }

        let lin = { (hex: UInt32) in Atmosphere.lin(hex) }
        let stone = lin(0xD9C8A0), pale = lin(0xE4D6B4), weathered = lin(0xB9A886), soffit = lin(0x8C836C), dark = lin(0x24221E)
        let pave = lin(0xA9A59E), kerbCol = lin(0xC8C4BA)
        // Ashlar courses laid over the stone by the lit shader (VernacularShader), in world metres.
        let ash = BuildMat.uv(wall: .ashlar, roof: .stoneSlab, seed: 0.37)
        let ashes = (ash, ash, ash, ash)

        // Widths: the outer face of the spandrel walls, the parapet's inner face, the kerb.
        let HW: Float = 8.3, inner = HW - 0.5, kerb = RouteMap.halfWidth + 0.05
        // Along the bridge (its real 105 m, scaled to the road's): end abutment, path arch, buttress, then five arches
        // and four piers over the water, and the same again at the far end.
        let u = L / 105
        let endA = 3.0 * u, pathSpan = 5.0 * u, buttress = 3.0 * u, pier = 3.2 * u
        let r0 = endA + pathSpan + buttress, r1 = L - r0
        let span = (r1 - r0 - 4 * pier) / 5
        var arches: [(l: Float, r: Float)] = []
        var piers: [Float] = []
        var at = r0
        for i in 0..<5 {
            arches.append((at, at + span))
            at += span
            if i < 4 { piers.append(at + pier / 2); at += pier }
        }
        let pathArches: [(l: Float, r: Float)] = [(endA, endA + pathSpan), (L - endA - pathSpan, L - endA)]
        let buttresses: [Float] = [endA + pathSpan + buttress / 2, L - endA - pathSpan - buttress / 2]
        let bed = wl - 2.0, foot = wl - 1.5
        let cornice: Float = 0.45, ring: Float = 0.75

        // An arch's intrados and extrados between springings at `sp`: segmental over the water (its crown under the
        // cornice and the ring), a half circle over a path.
        struct Arch { var l: Float; var r: Float; var sp: Float; var big: Float; var rise: Float }
        func riverArch(_ a: (l: Float, r: Float)) -> Arch {
            let c = (a.r - a.l) / 2
            let crown = deck((a.l + a.r) / 2) - cornice - 0.35 - ring
            // Springing just above the water; if the deck sits low over it, the arch keeps its shape and dips in.
            let sp = min(wl + 0.7, crown - 0.22 * (a.r - a.l))
            let rise = max(crown - sp, 0.8)
            return Arch(l: a.l, r: a.r, sp: sp, big: (c * c + rise * rise) / (2 * rise), rise: rise)
        }
        func pathArch(_ a: (l: Float, r: Float)) -> Arch {
            let c = (a.r - a.l) / 2
            let top = deck((a.l + a.r) / 2) - cornice - 0.35 - ring * 0.8
            let sp = min(wl + 0.9, top - c)
            return Arch(l: a.l, r: a.r, sp: sp, big: c, rise: c)
        }
        func yI(_ a: Arch, _ s: Float) -> Float {
            let m = (a.l + a.r) / 2, xx = s - m
            return a.sp + sqrt(max(a.big * a.big - xx * xx, 0)) - (a.big - a.rise)
        }
        let river = arches.map(riverArch), paths = pathArches.map(pathArch)

        func q(_ f: DeckFrame, _ o: Float, _ y: Float) -> SIMD3<Float> { f.at(o, y) }

        // MARK: Deck: kerbs, footways, cornice, string course, parapet

        var s: Float = -2
        while s < L + 2 - 0.01 {
            let s1 = min(s + 4, L + 2)
            let f0 = frame(s), f1 = frame(s1)
            let d0 = f0.p.y, d1 = f1.p.y
            for sd: Float in [-1, 1] {
                let kc = sd * kerb, ic = sd * inner
                k.props.panel(q(f0, kc, d0 - 0.05), q(f1, kc, d1 - 0.05), q(f0, kc, d0 + 0.15), q(f1, kc, d1 + 0.15), kerbCol)
                k.props.panel(q(f0, kc, d0 + 0.15), q(f1, kc, d1 + 0.15), q(f0, ic, d0 + 0.15), q(f1, ic, d1 + 0.15), pave)
                far.props.panel(q(f0, kc, d0 + 0.15), q(f1, kc, d1 + 0.15), q(f0, ic, d0 + 0.15), q(f1, ic, d1 + 0.15), pave)
                guard s >= -0.01, s1 <= L + 0.01 else { continue }
                let o = sd * HW, oc = sd * (HW + 0.42), op = sd * (HW + 0.06)
                // The cornice, standing out on its consoles, and the string course under them.
                k.props.panel(q(f0, oc, d0 - cornice), q(f1, oc, d1 - cornice), q(f0, oc, d0 + 0.05), q(f1, oc, d1 + 0.05), pale, uv: ashes)
                k.props.panel(q(f0, o, d0 - cornice), q(f1, o, d1 - cornice), q(f0, oc, d0 - cornice), q(f1, oc, d1 - cornice), stone * 0.7)
                k.props.panel(q(f0, oc, d0 + 0.05), q(f1, oc, d1 + 0.05), q(f0, o, d0 + 0.12), q(f1, o, d1 + 0.12), pale)
                k.props.panel(q(f0, op, d0 - 1.12), q(f1, op, d1 - 1.12), q(f0, op, d0 - 0.98), q(f1, op, d1 - 0.98), pale)
                far.props.panel(q(f0, oc, d0 - cornice), q(f1, oc, d1 - cornice), q(f0, oc, d0 + 0.05), q(f1, oc, d1 + 0.05), pale)
                // The parapet: a plinth, the balusters (below) and a coping, its inner face over the footway.
                k.props.panel(q(f0, ic, d0 + 0.15), q(f1, ic, d1 + 0.15), q(f0, ic, d0 + 0.42), q(f1, ic, d1 + 0.42), stone * 0.94, uv: ashes)
                k.props.panel(q(f0, o, d0 + 0.12), q(f1, o, d1 + 0.12), q(f0, o, d0 + 0.42), q(f1, o, d1 + 0.42), stone, uv: ashes)
                k.props.panel(q(f0, ic, d0 + 0.42), q(f1, ic, d1 + 0.42), q(f0, o, d0 + 0.42), q(f1, o, d1 + 0.42), pale)
                let ci = sd * (inner - 0.05), co = sd * (HW + 0.05)
                k.props.panel(q(f0, ci, d0 + 1.0), q(f1, ci, d1 + 1.0), q(f0, ci, d0 + 1.2), q(f1, ci, d1 + 1.2), pale)
                k.props.panel(q(f0, co, d0 + 1.0), q(f1, co, d1 + 1.0), q(f0, co, d0 + 1.2), q(f1, co, d1 + 1.2), pale)
                k.props.panel(q(f0, ci, d0 + 1.2), q(f1, ci, d1 + 1.2), q(f0, co, d0 + 1.2), q(f1, co, d1 + 1.2), pale * 1.04)
                k.props.panel(q(f0, ci, d0 + 1.0), q(f1, ci, d1 + 1.0), q(f0, co, d0 + 1.0), q(f1, co, d1 + 1.0), stone * 0.75)
                // Far off, the parapet is one solid band.
                far.props.panel(q(f0, ic, d0 + 0.15), q(f1, ic, d1 + 0.15), q(f0, ic, d0 + 1.2), q(f1, ic, d1 + 1.2), stone * 0.94)
                far.props.panel(q(f0, o, d0 + 0.05), q(f1, o, d1 + 0.05), q(f0, o, d0 + 1.2), q(f1, o, d1 + 1.2), stone)
                far.props.panel(q(f0, ic, d0 + 1.2), q(f1, ic, d1 + 1.2), q(f0, o, d0 + 1.2), q(f1, o, d1 + 1.2), pale)
            }
            s = s1
        }

        // The consoles under the cornice, all along both faces.
        let consoles = max(Int(L / 1.75), 2)
        for i in 0...consoles {
            let cs = L * Float(i) / Float(consoles)
            let f = frame(cs)
            for sd: Float in [-1, 1] {
                k.props.box(q(f, sd * (HW + 0.16), f.p.y - 0.98), SIMD3(0.32, 0.53, 0.3), yaw: f.yaw, pale * 0.96)
            }
        }

        // Dies on the parapet: big pedestals at the ends, and one over each buttress and pier; balusters between.
        var dies: [(s: Float, len: Float, h: Float, wide: Float)] = [(endA / 2, endA * 0.9, 1.5, 1.0), (L - endA / 2, endA * 0.9, 1.5, 1.0)]
        for b in buttresses { dies.append((b, buttress * 0.75, 1.35, 0.78)) }
        for p in piers { dies.append((p, pier * 0.62, 1.35, 0.78)) }
        dies.sort { $0.s < $1.s }
        for die in dies {
            let f = frame(die.s)
            for sd: Float in [-1, 1] {
                let base = q(f, sd * (HW - 0.25), f.p.y + 0.12)
                k.props.box(base, SIMD3(die.wide, die.h - 0.12, die.len), yaw: f.yaw, stone, top: pale, uv: ash)
                k.props.box(base + SIMD3(0, die.h - 0.12, 0), SIMD3(die.wide + 0.14, 0.12, die.len + 0.14), yaw: f.yaw, pale)
                far.props.box(base, SIMD3(die.wide, die.h, die.len), yaw: f.yaw, stone)
            }
        }
        for (a, b) in zip(dies, dies.dropFirst()) {
            let from = a.s + a.len / 2 + 0.2, to = b.s - b.len / 2 - 0.2
            guard to > from else { continue }
            let n = max(Int(((to - from) / 0.42).rounded()), 1)
            for i in 0...n {
                let bs = from + (to - from) * Float(i) / Float(n)
                let f = frame(bs)
                for sd: Float in [-1, 1] {
                    let o = sd * (HW - 0.25), y = f.p.y
                    // A vase-shaped baluster, flat to the road: foot, belly, neck.
                    let along = f.along
                    func v(_ w: Float, _ h: Float) -> SIMD3<Float> { q(f, o, y + h) + along * w }
                    k.props.panel(v(-0.07, 0.42), v(0.07, 0.42), v(-0.12, 0.62), v(0.12, 0.62), stone * 0.97)
                    k.props.panel(v(-0.12, 0.62), v(0.12, 0.62), v(-0.05, 1.0), v(0.05, 1.0), stone * 0.97)
                }
            }
        }

        // MARK: The faces: spandrels over the arches, solid walls over the piers, buttresses and abutments

        /// A strip of each face wall from `lo(s)` up to the cornice, from `a` to `b` in `n` steps (and `nFar` far off).
        func face(_ a: Float, _ b: Float, _ n: Int, nFar: Int? = nil, lo: (Float) -> Float) {
            for (count, near) in [(n, true), (nFar ?? n, false)] {
                var prev: (f: DeckFrame, lo: Float)?
                for j in 0...count {
                    let sj = a + (b - a) * Float(j) / Float(count)
                    let fj = frame(sj)
                    let lj = lo(sj)
                    if let p = prev {
                        for sd: Float in [-1, 1] {
                            let o = sd * HW
                            let pa = q(p.f, o, p.lo), pb = q(fj, o, lj), pc = q(p.f, o, p.f.p.y - cornice), pd = q(fj, o, fj.p.y - cornice)
                            if near { k.props.panel(pa, pb, pc, pd, stone, uv: ashes) } else { far.props.panel(pa, pb, pc, pd, stone) }
                        }
                    }
                    prev = (fj, lj)
                }
            }
        }
        // The abutments, from just short of the bridge's ends, and their ends across, under the road.
        face(-2, endA, 2, lo: { _ in foot })
        face(L - endA, L + 2, 2, lo: { _ in foot })
        for e: Float in [-2, L + 2] {
            let f = frame(e)
            k.props.panel(q(f, -HW, foot), q(f, HW, foot), q(f, -HW, f.p.y - 0.3), q(f, HW, f.p.y - 0.3), weathered, uv: ashes)
        }
        for b in buttresses {
            face(b - buttress / 2, b + buttress / 2, 1, lo: { _ in foot })
            // The pilaster-buttress, standing out from the face from the water to the cornice.
            let f = frame(b)
            for sd: Float in [-1, 1] {
                let base = q(f, sd * (HW + 0.22), foot)
                k.props.box(base, SIMD3(0.48, f.p.y - cornice - foot, buttress * 0.72), yaw: f.yaw, stone * 1.02, uv: ash)
                far.props.box(base, SIMD3(0.48, f.p.y - cornice - foot, buttress * 0.72), yaw: f.yaw, stone)
            }
        }
        for p in piers { face(p - pier / 2, p + pier / 2, 1, lo: { _ in wl - 0.4 }) }
        for a in river { face(a.l, a.r, max(12, Int((a.r - a.l) / 1.1)), nFar: 6, lo: { yI(a, $0) + ring }) }
        for a in paths { face(a.l, a.r, 8, nFar: 4, lo: { yI(a, $0) + ring * 0.8 }) }

        // MARK: The arches: the ring of voussoirs on each face (alternate stones a shade apart), the soffit under the
        // road, and a keystone at each crown

        func archwork(_ a: Arch, depth: Float, segs: Int, keystone: Bool, opening: Bool) {
            var prev: (f: DeckFrame, yi: Float)?
            for j in 0...segs {
                let sj = a.l + (a.r - a.l) * Float(j) / Float(segs)
                let fj = frame(sj)
                let yi = yI(a, sj)
                if let p = prev {
                    let shade: Float = j % 2 == 0 ? 1.06 : 0.86
                    for sd: Float in [-1, 1] {
                        let o = sd * (HW + 0.06)
                        k.props.panel(q(p.f, o, p.yi), q(fj, o, yi), q(p.f, o, p.yi + depth), q(fj, o, yi + depth), pale * shade, uv: ashes)
                        // The ring's own depth, where it stands proud of the face.
                        k.props.panel(q(p.f, sd * HW, p.yi), q(fj, sd * HW, yi), q(p.f, o, p.yi), q(fj, o, yi), soffit)
                    }
                    k.props.panel(q(p.f, -HW - 0.06, p.yi), q(fj, -HW - 0.06, yi), q(p.f, HW + 0.06, p.yi), q(fj, HW + 0.06, yi), soffit, uv: ashes)
                    if opening {
                        // The path through: dark under the arch, down to the ground.
                        for sd: Float in [-1, 1] {
                            let o = sd * (HW - 0.7)
                            k.props.panel(q(p.f, o, foot), q(fj, o, foot), q(p.f, o, p.yi), q(fj, o, yi), dark)
                        }
                    }
                }
                prev = (fj, yi)
            }
            // Far off: the soffit and the ring in a few pieces.
            let segsFar = segs > 9 ? 6 : 4
            var last: (f: DeckFrame, yi: Float)?
            for j in 0...segsFar {
                let sj = a.l + (a.r - a.l) * Float(j) / Float(segsFar)
                let fj = frame(sj)
                let yi = yI(a, sj)
                if let p = last {
                    far.props.panel(q(p.f, -HW, p.yi), q(fj, -HW, yi), q(p.f, HW, p.yi), q(fj, HW, yi), soffit)
                    for sd: Float in [-1, 1] {
                        far.props.panel(q(p.f, sd * HW, p.yi), q(fj, sd * HW, yi), q(p.f, sd * HW, p.yi + depth), q(fj, sd * HW, yi + depth), pale)
                    }
                }
                last = (fj, yi)
            }
            if keystone {
                // A scrolled keystone: narrow in the ring, wider where it rises into the spandrel.
                let m = (a.l + a.r) / 2
                let f = frame(m)
                let crown = yI(a, m)
                let upper = min(0.6, f.p.y - 1.12 - (crown + 0.7))
                for sd: Float in [-1, 1] {
                    k.props.box(q(f, sd * (HW + 0.14), crown - 0.05), SIMD3(0.36, 0.78, 0.72), yaw: f.yaw, pale * 1.05)
                    if upper > 0.15 {
                        k.props.box(q(f, sd * (HW + 0.17), crown + 0.7), SIMD3(0.42, upper, 1.0), yaw: f.yaw, pale * 1.05)
                    }
                }
            }
        }
        for a in river { archwork(a, depth: ring, segs: max(13, Int((a.r - a.l) / 1.05) | 1), keystone: true, opening: false) }
        for a in paths { archwork(a, depth: ring * 0.8, segs: 9, keystone: false, opening: true) }

        // MARK: Piers: from the lake bed, with a semicircular cutwater on each face and a domed cap to it

        for p in piers {
            let f = frame(p)
            let sp = min(river.map(\.sp).min() ?? wl + 0.7, wl + 0.7)
            k.props.box(SIMD3(f.p.x, bed, f.p.z), SIMD3(2 * HW - 0.2, sp - bed, pier), yaw: f.yaw, weathered, uv: ash)
            far.props.box(SIMD3(f.p.x, bed, f.p.z), SIMD3(2 * HW - 0.2, sp - bed, pier), yaw: f.yaw, weathered)
            for sd: Float in [-1, 1] {
                let c = q(f, sd * HW, bed)
                let top = sp + 0.25
                k.props.prism(c, r0: pier / 2, r1: pier / 2, height: top - bed, sides: 12, weathered, uv: ash, cap: false)
                k.props.prism(c + SIMD3(0, top - bed, 0), r0: pier / 2 + 0.08, r1: pier / 2 + 0.08, height: 0.22, sides: 12, pale, cap: false)
                k.props.prism(c + SIMD3(0, top - bed + 0.22, 0), r0: pier / 2 + 0.02, r1: 0.18, height: 1.0, sides: 12, stone, uv: ash)
                far.props.prism(c, r0: pier / 2, r1: pier / 2, height: top - bed, sides: 6, weathered, cap: false)
                far.props.prism(c + SIMD3(0, top - bed, 0), r0: pier / 2, r1: 0.2, height: 1.1, sides: 6, stone)
            }
        }

        if LaunchFlags.perf {
            print(String(format: "[bridges] lake bridge %.0f–%.0f m (%.0f m): deck %.2f…%.2f…%.2f, water %.2f, arches %.1f m spans rising %.1f m; %d triangles near, %d far",
                         x.s0, x.s1, L, deck(0), deck(L / 2), deck(L), wl, span, river.first?.rise ?? 0,
                         (k.props.indices.count + k.glow.indices.count) / 3, far.props.indices.count / 3))
        }
    }
}

/// A map's bridge looks, for the bake (`Maps/<map>/tools/bridges.json`, kept with the map as the source its bridge
/// files are made from, not read by the game):
///
/// - `arches`: arch looks by id (`ArchLook`'s fields; colours `#rrggbb`).
/// - `named`: the city data's unridden road bridges by (part of) their name: an arch look, and the plain deck's colours
///   (`plain`, also `plainDefault`) for those drawn as a plain deck on piers.
/// - `ridden`: a ridden crossing's style by the name of the city data's bridge nearest it (within 220 m): an arch
///   look with the road's carriageway and edge (over its half width) and whether what stands on it is drawn, or
///   `suspension`; `riddenDefault` for any other.
/// - `cableStayed`: the unridden bridges drawn cable-stayed, by name.
/// - `lowSuspension`: the unridden footbridges hung from cables beside their decks (`lowSuspensionFootbridge`), by name.
/// - `rail`: railway bridges by where they are (`near`, latitude and longitude): lattice girders with `footbridges`
///   either side, or plated arches with their `spans` and `pier`; `railSpans` and `railPier` for any other.
struct BridgeLooks {
    struct Plain { var fascia: SIMD3<Float>; var band: SIMD3<Float>; var parapet: SIMD3<Float>; var stone: SIMD3<Float>; var depth: Float }
    struct Ridden { var name: String; var style: String; var carriage: Float; var outside: Float; var extras: Bool }
    struct Rail { var near: SIMD2<Double>; var spans: [Float]?; var pier: Float?; var footbridges: [[SIMD2<Double>]] }
    var arches: [String: Landmarks.ArchLook] = [:]
    var named: [(name: String, arch: String?, plain: Plain?)] = []
    var plainDefault = Plain(fascia: .zero, band: .zero, parapet: .zero, stone: .zero, depth: 1.6)
    var ridden: [Ridden] = []
    var riddenDefault = Ridden(name: "", style: "", carriage: 2, outside: 3.5, extras: false)
    var cableStayed: [String] = []
    var lowSuspension: [String] = []
    var rail: [Rail] = []
    var railSpans: [Float] = [1, 1, 1]
    var railPier: Float = 6

    func arch(named name: String) -> Landmarks.ArchLook? {
        named.first { $0.arch != nil && name.contains($0.name) }.flatMap { arches[$0.arch!] }
    }
    func plain(named name: String) -> Plain { named.first { $0.plain != nil && name.contains($0.name) }?.plain ?? plainDefault }
    func ridden(named name: String) -> Ridden? { ridden.first { name.contains($0.name) } }

    /// A point in degrees (latitude, longitude) in a map's metres, as its data was made (east and south of its origin).
    static func metres(_ p: (Double, Double), _ design: RouteDesign) -> SIMD2<Double> {
        design.metres(latitude: p.0, longitude: p.1) ?? .zero
    }

    /// A map folder's, read from the source tree (the bake runs on the Mac's simulator, which sees it).
    static func of(_ folder: String, resources: URL) throws -> BridgeLooks {
        try read(resources.appendingPathComponent("Maps").appendingPathComponent(folder).appendingPathComponent("tools/bridges.json"))
    }

    static func read(_ url: URL) throws -> BridgeLooks {
        let json = try JSONSerialization.jsonObject(with: try Data(contentsOf: url))
        let top = try #require(json as? [String: Any])
        func col(_ v: Any?) throws -> SIMD3<Float> {
            let s = try #require(v as? String, "a colour")
            let hex = try #require(UInt32(s.dropFirst(), radix: 16), "\(s)")
            return Atmosphere.lin(hex)
        }
        func num(_ v: Any?) throws -> Float { Float(try #require(v as? Double ?? (v as? Int).map(Double.init), "a number")) }
        func plain(_ v: Any?) throws -> Plain? {
            guard let d = v as? [String: Any] else { return nil }
            return Plain(fascia: try col(d["fascia"]), band: try col(d["band"]), parapet: try col(d["parapet"]), stone: try col(d["stone"]), depth: try num(d["depth"]))
        }
        var out = BridgeLooks()
        for (id, v) in try #require(top["arches"] as? [String: [String: Any]]) {
            func c(_ k: String) throws -> SIMD3<Float> { try col(v[k]) }
            func n(_ k: String) throws -> Float { try num(v[k]) }
            var look = Landmarks.ArchLook(
                paint: try c("paint"), trim: try c("trim"), parapetCol: try c("parapetColor"), stone: try c("stone"), lampCol: try c("lampColor"),
                halfWidth: try n("halfWidth"), carriage: try n("carriage"), spans: try #require(v["spans"] as? [Double]).map { Float($0) },
                pier: try n("pier"), springUp: try n("springUp"), depth: try n("depth"), rib: try n("rib"), crown: try n("crown"),
                spandrel: try #require(Landmarks.ArchLook.Spandrel(rawValue: v["spandrel"] as? String ?? "")),
                parapet: try #require(Landmarks.ArchLook.Parapet(rawValue: v["parapet"] as? String ?? "")),
                lamp: try #require(Landmarks.ArchLook.Lamp(rawValue: v["lamp"] as? String ?? "")),
                lampSpacing: try n("lampSpacing"), innerRibs: try #require(v["innerRibs"] as? Int))
            if v["springBelowDeck"] != nil { look.springBelowDeck = try n("springBelowDeck") }
            if v["ribEdge"] != nil { look.ribEdge = try c("ribEdge") }
            if v["edgeGirder"] != nil { look.edgeGirder = try n("edgeGirder") }
            look.roundCutwater = v["roundCutwater"] as? Bool ?? false
            look.extra = try #require(Landmarks.ArchLook.Extra(rawValue: v["extra"] as? String ?? "none"))
            out.arches[id] = look
        }
        for v in top["named"] as? [[String: Any]] ?? [] {
            out.named.append((try #require(v["name"] as? String), v["arch"] as? String, try plain(v["plain"])))
        }
        out.plainDefault = try #require(try plain(top["plainDefault"]))
        func ridden(_ v: [String: Any]) throws -> Ridden {
            Ridden(name: v["name"] as? String ?? "", style: v["style"] as? String ?? "", carriage: try num(v["carriage"] ?? 2.0),
                   outside: try num(v["outside"] ?? 3.5), extras: v["extras"] as? Bool ?? false)
        }
        out.ridden = try (top["ridden"] as? [[String: Any]] ?? []).map(ridden)
        out.riddenDefault = try ridden(try #require(top["riddenDefault"] as? [String: Any]))
        out.cableStayed = top["cableStayed"] as? [String] ?? []
        out.lowSuspension = (top["lowSuspension"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        for v in top["rail"] as? [[String: Any]] ?? [] {
            let near = try #require(v["near"] as? [Double])
            let lines = (v["footbridges"] as? [[[Double]]] ?? []).map { $0.map { SIMD2($0[0], $0[1]) } }
            out.rail.append(Rail(near: SIMD2(near[0], near[1]), spans: (v["spans"] as? [Double])?.map { Float($0) },
                                 pier: (v["pier"] as? Double).map { Float($0) }, footbridges: lines))
        }
        if let s = top["railSpans"] as? [Double] { out.railSpans = s.map { Float($0) } }
        if top["railPier"] != nil { out.railPier = try num(top["railPier"]) }
        return out
    }
}

// MARK: - A bascule bridge between two towers (a ridden crossing's `bascule` style)

/// A frame on a bridge, in the world's metres: `x` across the road (along `r`), `y` up from `o`, `z` along it (`a`).
fileprivate struct BridgeFrame {
    var o: SIMD3<Float>
    var r: SIMD3<Float>
    var a: SIMD3<Float>
    func p(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { o + r * x + a * z + SIMD3(0, y, 0) }
    /// `MeshData.prism`'s twist that squares a ring of `sides` with the frame: a face across each of its axes.
    func twist(_ sides: Int) -> Float { atan2(r.z, r.x) + .pi / Float(sides) }
}

fileprivate extension MeshData {
    /// A flat face through four corners in turn round it (every lit face is drawn from both sides).
    mutating func face(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ col: SIMD3<Float>,
                       uv: (SIMD2<Float>, SIMD2<Float>, SIMD2<Float>, SIMD2<Float>) = (.zero, .zero, .zero, .zero)) {
        let i0 = vertex(a, col, uv: uv.0), i1 = vertex(b, col, uv: uv.1), i2 = vertex(c, col, uv: uv.2), i3 = vertex(d, col, uv: uv.3)
        tri(i0, i1, i2)
        tri(i0, i2, i3)
    }

    mutating func face(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ col: SIMD3<Float>) {
        let i0 = vertex(a, col), i1 = vertex(b, col), i2 = vertex(c, col)
        tri(i0, i1, i2)
    }

    /// A box in frame `f`: `x` across, `y` up and `z` along it (each from low to high), with its top, and its bottom if asked.
    mutating func box(_ f: BridgeFrame, _ x: (Float, Float), _ y: (Float, Float), _ z: (Float, Float), _ col: SIMD3<Float>,
                      top: Bool = true, bottom: Bool = false) {
        let b0 = f.p(x.0, y.0, z.0), b1 = f.p(x.1, y.0, z.0), b2 = f.p(x.1, y.0, z.1), b3 = f.p(x.0, y.0, z.1)
        let t0 = f.p(x.0, y.1, z.0), t1 = f.p(x.1, y.1, z.0), t2 = f.p(x.1, y.1, z.1), t3 = f.p(x.0, y.1, z.1)
        face(b0, b1, t1, t0, col)
        face(b1, b2, t2, t1, col)
        face(b2, b3, t3, t2, col)
        face(b3, b0, t0, t3, col)
        if top { face(t0, t1, t2, t3, col) }
        if bottom { face(b0, b3, b2, b1, col) }
    }

    /// A plan (x, z in frame `f`) stood up from `y0` to `y1`, with its top.
    mutating func extrude(_ f: BridgeFrame, _ plan: [SIMD2<Float>], _ y0: Float, _ y1: Float, _ col: SIMD3<Float>, top: Bool = true) {
        for i in plan.indices {
            let a = plan[i], b = plan[(i + 1) % plan.count]
            face(f.p(a.x, y0, a.y), f.p(b.x, y0, b.y), f.p(b.x, y1, b.y), f.p(a.x, y1, a.y), col)
        }
        guard top else { return }
        let ring = plan.map { q -> SIMD2<Float> in
            let w = f.p(q.x, 0, q.y)
            return SIMD2(w.x, w.z)
        }
        cap(ring, y: f.o.y + y1, col)
    }

    /// A wall `thick` through, from plan point `a` to `b` (x, z in frame `f`), `y0` to `y1`.
    mutating func wall(_ f: BridgeFrame, _ a: SIMD2<Float>, _ b: SIMD2<Float>, _ y0: Float, _ y1: Float, thick: Float, _ col: SIMD3<Float>) {
        let d = b - a
        let l = simd_length(d)
        guard l > 1e-3 else { return }
        let n = SIMD2(-d.y, d.x) / l * (thick / 2)
        extrude(f, [a - n, b - n, b + n, a + n], y0, y1, col)
    }

    /// A hipped roof over x ±`hx`, z ±`hz` about (`cx`, `cz`) in frame `f`, from `y0` up `rise` to a ridge along its
    /// longer side (a pyramid over a square).
    mutating func hipRoof(_ f: BridgeFrame, cx: Float = 0, cz: Float = 0, hx: Float, hz: Float, y0: Float, rise: Float, _ col: SIMD3<Float>) {
        let y1 = y0 + rise
        let c0 = f.p(cx - hx, y0, cz - hz), c1 = f.p(cx + hx, y0, cz - hz), c2 = f.p(cx + hx, y0, cz + hz), c3 = f.p(cx - hx, y0, cz + hz)
        if hx >= hz {
            let r0 = f.p(cx - (hx - hz), y1, cz), r1 = f.p(cx + (hx - hz), y1, cz)
            face(c0, c1, r1, r0, col)
            face(c2, c3, r0, r1, col)
            face(c1, c2, r1, col)
            face(c3, c0, r0, col)
        } else {
            let r0 = f.p(cx, y1, cz - (hz - hx)), r1 = f.p(cx, y1, cz + (hz - hx))
            face(c1, c2, r1, r0, col)
            face(c3, c0, r0, r1, col)
            face(c0, c1, r0, col)
            face(c2, c3, r1, col)
        }
    }
}

extension Landmarks.CityBuild {
    /// What a `bascule` crossing's towers, walkways and chains are made of: each a material of the model's own
    /// (`BakeKit`, written as `<model>/<name>` in the folder's materials.json), its colour the material's and its faces'
    /// vertex colours only their shade. The stone is laid in courses by the lit shader (`build`, as the villages' walls
    /// are): Portland stone over the steel frame, Cornish granite for the piers, plinths, string courses and mouldings,
    /// slate on the roofs; the ironwork in the pale blue and white it's painted (the deck's own blue), gilt on the
    /// finials, dark glass in the walkways.
    static let towerBridgeMaterials: [String: ModelMaterials.Material] = [
        "stone": ModelMaterials.Material(hex: "#d8d1bf", build: ModelMaterials.Build(wall: "ashlar", roof: "stone-slab", seed: 0.21)),
        "granite": ModelMaterials.Material(hex: "#a6a39b", build: ModelMaterials.Build(wall: "ashlar", roof: "stone-slab", seed: 0.63)),
        "slate": ModelMaterials.Material(hex: "#59606b", build: ModelMaterials.Build(wall: "slate", roof: "slate", seed: 0.4)),
        "iron": ModelMaterials.Material(hex: "#6fb2e2"),
        "iron-white": ModelMaterials.Material(hex: "#f1f4f7"),
        "gilt": ModelMaterials.Material(hex: "#d9b24a"),
        "glass": ModelMaterials.Material(hex: "#2f3d4c"),
    ]

    /// What stands on a `bascule` crossing besides its deck (`riverBridge` paints the deck itself, pale blue and white),
    /// to the sizes of the one real bridge of this kind on a map so far (which bridge has it is the map's data,
    /// `bridges.json`), fitted to the crossing: its middle halfway between the river walls (`wa`, `wb`), the abutment
    /// towers at the walls.
    ///
    /// - Two towers on granite piers in the river, 61 m apart at the piers' faces, each pier 21 m along the road and
    ///   56 m across it with pointed cutwaters up and down stream and a parapet round its ends. Each tower is a leg
    ///   either side of the road and the block over it, the road through a pointed (Tudor) arch with a granite moulding;
    ///   octagonal turrets at its four corners (string courses, a corbelled parapet, slate spires, gilt finials); lancet
    ///   windows with pointed heads and granite hood moulds up its faces; a cornice and parapet, and over the middle a
    ///   steep hipped slate roof with dormers, gilt cresting and a gilt finial 65 m above the water.
    /// - The two high walkways, 44 m above the water, one each side in line with the turrets: lattice girders, blue
    ///   with white chords, dark glass behind, the cantilevers' curved brackets under each end.
    /// - The bascules' soffits under the opening span, deepest at the piers, with the joint where the leaves meet.
    /// - The side spans: a curved lattice chain each side from each tower's walkway level down to 4 m over the road and
    ///   up to an abutment tower, hangers to a stiffening girder along the deck's edge.
    /// - The abutment towers, a pair at each river wall either side of the road: smaller towers with corner turrets,
    ///   spires and a hipped roof, where the chains end.
    /// - At night: floodlight washes up the towers' faces, the walkways lit within, and the windows (`windows`).
    ///
    /// Its far version is the same masses without the lattice, hangers, mouldings, windows and lights. The road and the
    /// deck are the crossing's own and stay as they are: everything here stands clear of the deck's parapets (and its
    /// lamp standards, which the arches clear) and under nothing a rider passes through.
    static func towerBridge(_ near: inout BakeKit, far: inout BakeKit, _ w: WorldModel, _ x: Landmarks.BridgeCrossing) {
        let line = w.route.main
        let hw = RouteMap.halfWidth
        let edge = hw + 3.8                                          // the painted deck's outer face (riverBridge)
        let wl = w.waterLevel ?? (line.height(x.mid) - 9)
        // The bridge's middle: halfway between the river walls, as the real one stands between its abutments.
        let c = (x.wa + x.wb) / 2
        let deck = line.point(c).y                                   // what the towers' heights are measured from
        let reach = Float(x.wb - x.wa) / 2                           // from the middle to each river wall
        func road(_ s: Double) -> Float { line.point(s).y }
        func frame(_ s: Double, out: Float, y: Float? = nil) -> BridgeFrame {
            let p = line.point(s), r = line.right(s), d = line.direction(s)
            return BridgeFrame(o: SIMD3(p.x, y ?? p.y, p.z), r: SIMD3(r.x, 0, r.y), a: SIMD3(d.x, 0, d.y) * out)
        }
        func g(_ k: Float) -> SIMD3<Float> { SIMD3(repeating: k) }
        let up = SIMD3<Float>(0, 1, 0)

        // Along the road (from the middle): the opening between the piers' faces, each pier, each tower on its pier.
        let gap: Float = 30.5, pierHalf: Float = 10.5, towerAt = gap + pierHalf, tz: Float = 8
        // Across it: each leg from just outside the deck's parapet, the turrets' middles in from the corners.
        let legIn = edge + 0.3, legOut = legIn + 5.1, hx = legOut, tIn: Float = 1.9, turretR: Float = 2.6
        // Up (above `deck`): the arch, the walkways, the top.
        let spring: Float = 7, apex: Float = 14.5
        let walkLo: Float = 33, walkHi: Float = 38.5, walkX = hx - tIn, walkHalf: Float = 1.8
        let cornice: Float = 43.4, parapetTop: Float = 45.4, roofTop: Float = 52.5
        // The side spans' chains and stiffening girders, and the abutment towers at the river walls.
        let chainX = edge + 1.1, girderIn = edge + 0.05, girderOut = edge + 2.15
        let shoreAt = reach + 2, shoreHalf: Float = 4, shoreIn = legIn + 0.3, shoreOut = shoreIn + 6.4

        var stone = MeshData(), granite = MeshData(), slate = MeshData(), iron = MeshData(), white = MeshData(), gilt = MeshData()
        var glass = MeshData()
        var fStone = MeshData(), fGranite = MeshData(), fSlate = MeshData(), fIron = MeshData(), fWhite = MeshData(), fGilt = MeshData()
        var k = Landmarks.Kit()

        // A window: the world's window texture over its glass and frame (lit from inside at night), `at` the middle of
        // its sill, `u` along the wall, `n` out of it; a pointed head over it and a granite hood mould round that.
        let tint = col(0xDCD6C8)
        var cell = 5
        func lancet(_ at: SIMD3<Float>, u: SIMD3<Float>, n: SIMD3<Float>, wd: Float, ht: Float, head: Bool = true) {
            let i = cell % 16, j = (cell / 16) % 16
            cell = (cell + 37) % 256
            let u0 = (Float(i) * 32 + 3.5) / 512, u1 = (Float(i) * 32 + 28.5) / 512
            let v0 = (Float(j) * 32 + 6) / 512, v1 = (Float(j) * 32 + 30.5) / 512
            let o = at + n * 0.04
            let bl = o - u * (wd / 2), br = o + u * (wd / 2), rise = up * ht
            k.windows.face(bl, br, br + rise, bl + rise, tint, uv: (SIMD2(u0, v1), SIMD2(u1, v1), SIMD2(u1, v0), SIMD2(u0, v0)))
            guard head else { return }
            let hh = wd * 0.62
            let ia = k.windows.vertex(bl + rise, tint, uv: SIMD2(u0, v0 + 0.002))
            let ib = k.windows.vertex(br + rise, tint, uv: SIMD2(u1, v0 + 0.002))
            let ic = k.windows.vertex(o + up * (ht + hh), tint, uv: SIMD2((u0 + u1) / 2, v0 + 0.002))
            k.windows.tri(ia, ib, ic)
            let h0 = at + n * 0.1
            for side: Float in [-1, 1] {
                let foot = h0 + u * (side * (wd / 2 + 0.3)) + up * (ht - 0.25)
                let peak = h0 + up * (ht + hh + 0.3)
                granite.face(foot, peak, peak + up * 0.32, foot + up * 0.32, g(0.96))
            }
        }
        // A floodlight's wash up a wall at night: brightest at the middle of its foot.
        func wash(_ foot: SIMD3<Float>, u: SIMD3<Float>, n: SIMD3<Float>, wd: Float, ht: Float, _ c: SIMD3<Float>) {
            let o = foot + n * 0.15
            k.pools.face(o - u * (wd / 2), o + u * (wd / 2), o + u * (wd / 2) + up * ht, o - u * (wd / 2) + up * ht, c,
                         uv: (SIMD2(0, 0.5), SIMD2(1, 0.5), SIMD2(1, 0), SIMD2(0, 0)))
        }
        // A dormer in a roof whose slope runs `run` in for each metre up: `eave` the middle of its foot on the eave.
        func dormer(_ eave: SIMD3<Float>, n: SIMD3<Float>, u: SIMD3<Float>, run: Float) {
            let wd: Float = 1.8, top: Float = 2.7, peak: Float = 3.7, fo: Float = 0.3
            func at(_ across: Float, _ out: Float, _ y: Float) -> SIMD3<Float> { eave + u * across + n * out + up * y }
            stone.face(at(-wd / 2, fo, 0), at(wd / 2, fo, 0), at(wd / 2, fo, top), at(-wd / 2, fo, top), g(1))
            stone.face(at(-wd / 2, fo, top), at(wd / 2, fo, top), at(0, fo, peak), g(1))
            lancet(at(0, fo, 0.6), u: u, n: n, wd: wd - 0.6, ht: top - 0.95, head: false)
            for side: Float in [-1, 1] {
                let s = side * wd / 2
                stone.face(at(s, fo, 0), at(s, fo, top), at(s, -top * run, top), at(s, 0, 0), g(0.92))
                slate.face(at(s + side * 0.15, fo + 0.2, top - 0.1), at(0, fo + 0.2, peak + 0.1), at(0, -peak * run, peak + 0.1),
                           at(s + side * 0.15, -top * run, top - 0.1), g(1))
            }
            gilt.prism(at(0, fo, peak), r0: 0.1, r1: 0.02, height: 1.0, sides: 4, g(1))
        }
        // A band of granite round a tower's walls between its turrets (the turrets carry their own rings).
        func band(_ f: BridgeFrame, hx: Float, hz: Float, inset: Float, _ y0: Float, _ y1: Float, proud: Float, _ m: inout MeshData) {
            for sx: Float in [-1, 1] {
                m.box(f, sx < 0 ? (-hx - proud, -hx + 0.05) : (hx - 0.05, hx + proud), (y0, y1), (-hz + inset, hz - inset), g(0.97))
            }
            for sz: Float in [-1, 1] {
                m.box(f, (-hx + inset, hx - inset), (y0, y1), sz < 0 ? (-hz - proud, -hz + 0.05) : (hz - 0.05, hz + proud), g(0.97))
            }
        }

        // MARK: The towers
        for out: Float in [-1, 1] {
            let ts = c + Double(out * towerAt)
            let f = frame(ts, out: out, y: deck)                      // its z runs out towards its own bank
            let low = min(road(ts - Double(pierHalf)), road(ts + Double(pierHalf))) - deck
            let pierTop = low - 0.6, bed = wl - deck - 6

            // The pier, and a projecting course a metre under its top; a parapet round its ends beyond the tower.
            let pier: [SIMD2<Float>] = [SIMD2(-19, -pierHalf), SIMD2(19, -pierHalf), SIMD2(27, 0), SIMD2(19, pierHalf), SIMD2(-19, pierHalf), SIMD2(-27, 0)]
            let course: [SIMD2<Float>] = [SIMD2(-19.3, -pierHalf - 0.45), SIMD2(19.3, -pierHalf - 0.45), SIMD2(27.7, 0), SIMD2(19.3, pierHalf + 0.45),
                                          SIMD2(-19.3, pierHalf + 0.45), SIMD2(-27.7, 0)]
            granite.extrude(f, pier, bed, pierTop, g(0.92))
            granite.extrude(f, course, pierTop - 1.6, pierTop - 0.9, g(1))
            fGranite.extrude(f, pier, bed, pierTop, g(0.92))
            for sx: Float in [-1, 1] {
                let pts: [SIMD2<Float>] = [SIMD2(sx * (hx + 1), -pierHalf + 0.25), SIMD2(sx * 19, -pierHalf + 0.25), SIMD2(sx * 26.6, 0),
                                           SIMD2(sx * 19, pierHalf - 0.25), SIMD2(sx * (hx + 1), pierHalf - 0.25)]
                for i in 0..<(pts.count - 1) { granite.wall(f, pts[i], pts[i + 1], pierTop, pierTop + 1.1, thick: 0.5, g(0.97)) }
            }

            // The legs and the block over the arch; a granite plinth round each leg, inside the arch as well.
            for sx: Float in [-1, 1] {
                let span: (Float, Float) = sx < 0 ? (-legOut, -legIn) : (legIn, legOut)
                stone.box(f, span, (pierTop, cornice), (-tz, tz), g(1))
                fStone.box(f, span, (pierTop, parapetTop), (-tz, tz), g(1))
                granite.box(f, sx < 0 ? (-legOut - 0.3, -legIn + 0.2) : (legIn - 0.2, legOut + 0.3), (pierTop, pierTop + 1.8), (-tz - 0.3, tz + 0.3), g(0.95))
            }
            stone.box(f, (-legIn, legIn), (apex, cornice), (-tz, tz), g(1), top: false)
            fStone.box(f, (-legIn, legIn), (apex - 2, parapetTop), (-tz, tz), g(1))

            // The road's arch: its soffit through the tower, the spandrels on both faces, the granite moulding round it.
            let n = 12
            var prof: [SIMD2<Float>] = []
            for i in 0...(2 * n) {
                let ax = -legIn + 2 * legIn * Float(i) / Float(2 * n)
                let t = 1 - abs(ax) / legIn
                let shape = 0.55 * sqrt(max(1 - (1 - t) * (1 - t), 0)) + 0.45 * t
                prof.append(SIMD2(ax, spring + (apex - spring) * shape))
            }
            var rim: [SIMD2<Float>] = []
            for i in prof.indices {
                let t = prof[min(i + 1, prof.count - 1)] - prof[max(i - 1, 0)]
                rim.append(prof[i] + simd_normalize(SIMD2(-t.y, t.x)) * 0.9)
            }
            for i in 0..<(2 * n) {
                let a = prof[i], b = prof[i + 1]
                stone.face(f.p(a.x, a.y, -tz), f.p(b.x, b.y, -tz), f.p(b.x, b.y, tz), f.p(a.x, a.y, tz), g(0.82))
                for zz in [-tz, tz] {
                    stone.face(f.p(a.x, a.y, zz), f.p(b.x, b.y, zz), f.p(b.x, apex, zz), f.p(a.x, apex, zz), g(1))
                }
            }
            for zIn in [-tz, tz] {
                let zz = zIn + (zIn < 0 ? -0.35 : 0.35)
                for i in 0..<(2 * n) {
                    let a = prof[i], b = prof[i + 1], ra = rim[i], rb = rim[i + 1]
                    granite.face(f.p(a.x, a.y, zz), f.p(b.x, b.y, zz), f.p(rb.x, rb.y, zz), f.p(ra.x, ra.y, zz), g(0.97))
                    granite.face(f.p(a.x, a.y, zIn), f.p(b.x, b.y, zIn), f.p(b.x, b.y, zz), f.p(a.x, a.y, zz), g(0.85))
                    granite.face(f.p(ra.x, ra.y, zIn), f.p(rb.x, rb.y, zIn), f.p(rb.x, rb.y, zz), f.p(ra.x, ra.y, zz), g(0.97))
                }
                for sx: Float in [-1, 1] {
                    let x0 = sx * legIn, x1 = sx * (legIn + 0.9)
                    granite.face(f.p(x0, pierTop + 1.8, zz), f.p(x1, pierTop + 1.8, zz), f.p(x1, spring, zz), f.p(x0, spring, zz), g(0.97))
                    granite.face(f.p(x0, pierTop + 1.8, zIn), f.p(x0, pierTop + 1.8, zz), f.p(x0, spring, zz), f.p(x0, spring, zIn), g(0.85))
                }
            }

            // String courses, the sill course, the cornice; the parapet over it all, pinnacles at its middles.
            band(f, hx: hx, hz: tz, inset: tIn, apex + 1.0, apex + 1.6, proud: 0.3, &granite)
            band(f, hx: hx, hz: tz, inset: tIn, 29.6, 30.1, proud: 0.22, &granite)
            band(f, hx: hx, hz: tz, inset: tIn, cornice, cornice + 0.9, proud: 0.45, &granite)
            stone.box(f, (-hx - 0.1, hx + 0.1), (cornice + 0.9, parapetTop), (-tz - 0.1, tz + 0.1), g(1))
            for (px, pz) in [(hx, Float(0)), (-hx, 0), (0, tz), (0, -tz)] {
                stone.prism(f.p(px, parapetTop, pz), r0: 0.55, r1: 0.05, height: 2.4, sides: 4, g(1.02), twist: f.twist(4))
                gilt.prism(f.p(px, parapetTop + 2.4, pz), r0: 0.08, r1: 0.01, height: 0.6, sides: 4, g(1))
            }

            // The corner turrets.
            for sx: Float in [-1, 1] {
                for sz: Float in [-1, 1] {
                    let cx = sx * (hx - tIn), cz = sz * (tz - tIn)
                    let foot = f.p(cx, pierTop, cz), t8 = f.twist(8)
                    stone.prism(foot, r0: turretR, r1: turretR, height: cornice - 1.2 - pierTop, sides: 8, g(1.03), twist: t8, cap: false)
                    granite.prism(foot, r0: turretR + 0.3, r1: turretR + 0.3, height: 1.8, sides: 8, g(0.95), twist: t8, cap: false)
                    for y in [apex + 1.0, 29.6] {
                        granite.prism(f.p(cx, y, cz), r0: turretR + 0.22, r1: turretR + 0.22, height: 0.6, sides: 8, g(0.97), twist: t8, cap: false)
                    }
                    granite.prism(f.p(cx, cornice - 1.2, cz), r0: turretR, r1: turretR + 0.35, height: 1.2, sides: 8, g(0.97), twist: t8, cap: false)
                    stone.prism(f.p(cx, cornice, cz), r0: turretR + 0.35, r1: turretR + 0.35, height: parapetTop + 0.8 - cornice, sides: 8, g(1.03), twist: t8)
                    slate.prism(f.p(cx, parapetTop + 0.8, cz), r0: turretR - 0.1, r1: 0.12, height: 6.2, sides: 8, g(1), twist: t8)
                    gilt.prism(f.p(cx, parapetTop + 7.0, cz), r0: 0.28, r1: 0.28, height: 0.5, sides: 6, g(1))
                    gilt.prism(f.p(cx, parapetTop + 7.5, cz), r0: 0.14, r1: 0.02, height: 1.8, sides: 4, g(1))
                    fStone.prism(foot, r0: turretR, r1: turretR, height: parapetTop + 0.8 - pierTop, sides: 6, g(1.03), twist: f.twist(6))
                    fSlate.prism(f.p(cx, parapetTop + 0.8, cz), r0: turretR - 0.1, r1: 0.1, height: 6.2, sides: 6, g(1), twist: f.twist(6))
                    fGilt.prism(f.p(cx, parapetTop + 7.0, cz), r0: 0.2, r1: 0.02, height: 2.2, sides: 3, g(1))
                    // Slits up its three outward faces.
                    let ri = turretR * cos(Float.pi / 8)
                    for (dx, dz) in [(sx, Float(0)), (0, sz), (sx * 0.7071, sz * 0.7071)] {
                        let dir = simd_normalize(f.r * dx + f.a * dz)
                        let along = SIMD3(-dir.z, 0, dir.x)
                        for y: Float in [9.5, 21, 35.5] {
                            lancet(f.p(cx, y, cz) + dir * ri, u: along, n: dir, wd: 0.55, ht: 1.8, head: false)
                        }
                    }
                }
            }

            // The roof: steep and hipped over the middle, dormers in it, gilt cresting along its ridge and finials.
            let rx: Float = 7.8, rz: Float = 5.6, run = rz / (roofTop - parapetTop), ridge = rx - rz
            slate.hipRoof(f, hx: rx, hz: rz, y0: parapetTop, rise: roofTop - parapetTop, g(1))
            fSlate.hipRoof(f, hx: rx, hz: rz, y0: parapetTop, rise: roofTop - parapetTop, g(1))
            gilt.beam(f.p(-ridge, roofTop + 0.12, 0), f.p(ridge, roofTop + 0.12, 0), width: 0.3, g(1))
            gilt.prism(f.p(0, roofTop, 0), r0: 0.5, r1: 0.35, height: 0.8, sides: 6, g(1))
            gilt.prism(f.p(0, roofTop + 0.8, 0), r0: 0.3, r1: 0.03, height: 3.0, sides: 6, g(1))
            fGilt.prism(f.p(0, roofTop, 0), r0: 0.4, r1: 0.03, height: 3.6, sides: 4, g(1))
            for sx: Float in [-1, 1] { gilt.prism(f.p(sx * ridge, roofTop, 0), r0: 0.18, r1: 0.02, height: 1.6, sides: 4, g(1)) }
            for sz: Float in [-1, 1] {
                for dx: Float in [-3.0, 3.0] { dormer(f.p(dx, parapetTop, sz * rz), n: f.a * sz, u: f.r, run: run) }
            }
            for sx: Float in [-1, 1] { dormer(f.p(sx * rx, parapetTop, 0), n: f.r * sx, u: f.a, run: run) }

            // The windows: lancets in pairs up the river faces, in threes over the arch on the road faces.
            for sx: Float in [-1, 1] {
                for zz: Float in [-2.4, 2.4] {
                    for (y, h) in [(2.4, 3.0), (9.0, 3.6), (17.4, 4.4), (23.6, 4.4), (31.0, 4.0), (39.2, 2.9)] as [(Float, Float)] where y > pierTop + 2 {
                        lancet(f.p(sx * hx, y, zz), u: f.a, n: f.r * sx, wd: 1.5, ht: h)
                    }
                }
                wash(f.p(sx * hx, pierTop + 1.8, 0), u: f.a, n: f.r * sx, wd: 2 * (tz - tIn), ht: 34, col(0xFFF0D8) * 0.32)
            }
            for sz: Float in [-1, 1] {
                for ax: Float in [-3.4, 0, 3.4] {
                    for (y, h) in [(17.4, 4.4), (23.6, 4.4), (31.0, 4.0), (39.2, 2.9)] as [(Float, Float)] {
                        lancet(f.p(ax, y, sz * tz), u: f.r, n: f.a * sz, wd: 1.5, ht: h)
                    }
                }
                wash(f.p(0, apex + 1.6, sz * tz), u: f.r, n: f.a * sz, wd: 2 * (hx - tIn), ht: 26, col(0xFFF0D8) * 0.3)
            }
        }

        // MARK: The high walkways
        let f0 = frame(c - Double(towerAt), out: -1, y: deck), f1 = frame(c + Double(towerAt), out: 1, y: deck)
        for sx: Float in [-1, 1] {
            func at(_ u: Float, _ o: Float, _ y: Float) -> SIMD3<Float> {
                let a = f0.p(sx * (walkX + o), y, -tz), b = f1.p(sx * (walkX + o), y, -tz)
                return a + (b - a) * u
            }
            let length = simd_distance(at(0, 0, 0), at(1, 0, 0))
            let panels = max(Int((length / 3.3).rounded()), 4)
            let bracket = 16.8 / length                              // the cantilevers' reach, as a share of the span
            for o in [-walkHalf, walkHalf] {
                white.beam(at(0, o, walkHi - 0.3), at(1, o, walkHi - 0.3), width: 0.6, g(1))
                white.beam(at(0, o, walkLo + 0.3), at(1, o, walkLo + 0.3), width: 0.6, g(1))
                glass.face(at(0, o * 0.9, walkLo + 0.6), at(1, o * 0.9, walkLo + 0.6), at(1, o * 0.9, walkHi - 0.6), at(0, o * 0.9, walkHi - 0.6), g(1))
                for i in 0...panels {
                    let u = Float(i) / Float(panels)
                    iron.beam(at(u, o, walkLo + 0.6), at(u, o, walkHi - 0.6), width: 0.3, g(1))
                    guard i < panels else { continue }
                    let u1 = Float(i + 1) / Float(panels)
                    iron.beam(at(u, o, walkLo + 0.6), at(u1, o, walkHi - 0.6), width: 0.22, g(0.92))
                    iron.beam(at(u, o, walkHi - 0.6), at(u1, o, walkLo + 0.6), width: 0.22, g(0.92))
                }
                // The cantilevers' brackets: a curved plate under each end, from low on the tower out to the girder.
                for end in 0..<2 {
                    var prev: SIMD3<Float>?
                    for j in 0...8 {
                        let t = Float(j) / 8
                        let u = end == 0 ? bracket * t : 1 - bracket * t
                        let y = walkLo - 4.2 * (1 - sqrt(max(0, 1 - (1 - t) * (1 - t))))
                        let p = at(u, o, y)
                        if let q = prev {
                            white.beam(q, p, width: 0.4, g(1))
                            iron.face(q, p, SIMD3(p.x, deck + walkLo, p.z), SIMD3(q.x, deck + walkLo, q.z), g(0.95))
                        }
                        prev = p
                    }
                }
                // Far: the girder's face with its white chords.
                fIron.face(at(0, o, walkLo), at(1, o, walkLo), at(1, o, walkHi), at(0, o, walkHi), g(1))
                fWhite.face(at(0, o * 1.03, walkHi - 0.6), at(1, o * 1.03, walkHi - 0.6), at(1, o * 1.03, walkHi), at(0, o * 1.03, walkHi), g(1))
                fWhite.face(at(0, o * 1.03, walkLo), at(1, o * 1.03, walkLo), at(1, o * 1.03, walkLo + 0.6), at(0, o * 1.03, walkLo + 0.6), g(1))
                // Lit within at night.
                let parts = 6
                for i in 0..<parts {
                    let u0 = Float(i) / Float(parts), u1 = Float(i + 1) / Float(parts), oo = o * 1.2
                    k.pools.face(at(u0, oo, walkLo + 0.2), at(u1, oo, walkLo + 0.2), at(u1, oo, walkHi - 0.2), at(u0, oo, walkHi - 0.2),
                                 col(0xD2E4FF) * 0.24, uv: (SIMD2(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0)))
                }
            }
            iron.face(at(0, -walkHalf, walkLo), at(1, -walkHalf, walkLo), at(1, walkHalf, walkLo), at(0, walkHalf, walkLo), g(0.7))
            iron.face(at(0, -walkHalf, walkHi), at(1, -walkHalf, walkHi), at(1, walkHalf, walkHi), at(0, walkHalf, walkHi), g(0.85))
            fIron.face(at(0, -walkHalf, walkLo), at(1, -walkHalf, walkLo), at(1, walkHalf, walkLo), at(0, walkHalf, walkLo), g(0.7))
            fIron.face(at(0, -walkHalf, walkHi), at(1, -walkHalf, walkHi), at(1, walkHalf, walkHi), at(0, walkHalf, walkHi), g(0.85))
        }

        // MARK: The bascules' soffits, deepest at the piers, the joint where the leaves meet
        for out: Float in [-1, 1] {
            let sP = c + Double(out * gap)
            var prev: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)?
            for j in 0...10 {
                let t = Float(j) / 10
                let s = sP + (c - sP) * Double(t)
                let p = line.point(s), r = line.right(s)
                let rr = SIMD3(r.x, 0, r.y)
                let depth = 0.4 + 2.5 * pow(1 - t, 1.5)
                let top = p.y - 2.4, bottom = top - depth
                let lt = p - rr * edge + up * (top - p.y), lb = p - rr * edge + up * (bottom - p.y)
                let rt = p + rr * edge + up * (top - p.y), rb = p + rr * edge + up * (bottom - p.y)
                if let pv = prev {
                    let (plt, plb, prt, prb) = pv
                    iron.face(plt, lt, lb, plb, g(1))
                    iron.face(prt, rt, rb, prb, g(1))
                    iron.face(plb, lb, rb, prb, g(0.72))
                    white.face(plb - rr * 0.02, lb - rr * 0.02, lb - rr * 0.02 + up * 0.3, plb - rr * 0.02 + up * 0.3, g(1))
                    white.face(prb + rr * 0.02, rb + rr * 0.02, rb + rr * 0.02 + up * 0.3, prb + rr * 0.02 + up * 0.3, g(1))
                    fIron.face(plt, lt, lb, plb, g(1))
                    fIron.face(prt, rt, rb, prb, g(1))
                    fIron.face(plb, lb, rb, prb, g(0.72))
                }
                prev = (lt, lb, rt, rb)
            }
        }
        do {
            let p = line.point(c), r = line.right(c), d = line.direction(c)
            let rr = SIMD3(r.x, 0, r.y), dd = SIMD3(d.x, 0, d.y)
            for sx: Float in [-1, 1] {
                let o = p + rr * (sx * (edge + 0.04))
                glass.face(o - dd * 0.07 + up * -2.8, o + dd * 0.07 + up * -2.8, o + dd * 0.07 + up * 1.25, o - dd * 0.07 + up * 1.25, g(0.8))
            }
        }

        // MARK: The side spans: the chains, their hangers, the stiffening girders
        for out: Float in [-1, 1] {
            let ts = c + Double(out * towerAt)
            let sA = ts + Double(out * tz)                            // the tower's outer face
            let sB = c + Double(out * (shoreAt - shoreHalf))          // the abutment tower's inner face
            let sP = ts + Double(out * pierHalf)                      // the pier's outer face
            let y0 = deck + walkHi, y1 = road(sB) + 10.5
            func roadAt(_ u: Float) -> Float { road(sA + (sB - sA) * Double(u)) }
            func depth(_ u: Float) -> Float { 2.6 - 1.0 * u }
            // The sag that brings the chain's top chord down to 4 m over the road at its lowest.
            var lo: Float = 0, hi: Float = 60
            for _ in 0..<40 {
                let S = (lo + hi) / 2
                var least = Float.greatestFiniteMagnitude
                for j in 0...100 {
                    let u = Float(j) / 100
                    least = min(least, y0 + (y1 - y0) * u - 4 * S * u * (1 - u) - roadAt(u))
                }
                if least > 4 { lo = S } else { hi = S }
            }
            let sag = (lo + hi) / 2
            func chain(_ u: Float) -> Float { y0 + (y1 - y0) * u - 4 * sag * u * (1 - u) }
            func at(_ u: Float, _ xo: Float, _ y: Float) -> SIMD3<Float> {
                let s = sA + (sB - sA) * Double(u)
                let p = line.point(s), r = line.right(s)
                return SIMD3(p.x + r.x * xo, y, p.z + r.y * xo)
            }
            for sx: Float in [-1, 1] {
                let segments = 24
                var prev: (SIMD3<Float>, SIMD3<Float>)?
                for j in 0...segments {
                    let u = Float(j) / Float(segments)
                    let yt = chain(u), yb = yt - depth(u)
                    let pt = at(u, sx * chainX, yt), pb = at(u, sx * chainX, yb)
                    white.beam(pb, pt, width: 0.24, g(1))
                    if let pv = prev {
                        let (qt, qb) = pv
                        iron.beam(qt, pt, width: 0.6, g(1))
                        iron.beam(qb, pb, width: 0.6, g(0.95))
                        white.beam(qt + up * 0.37, pt + up * 0.37, width: 0.14, g(1))
                        iron.beam(j % 2 == 0 ? qb : qt, j % 2 == 0 ? pt : pb, width: 0.2, g(0.9))
                        fIron.face(qt, pt, pb, qb, g(1))
                    }
                    prev = (pt, pb)
                }
                let span = Float(abs(sB - sA))
                let count = Int(span / 4.5)
                for h in 1..<max(count, 1) {
                    let u = Float(h) / Float(count)
                    let yb = chain(u) - depth(u), foot = roadAt(u) + 1.55
                    guard yb > foot + 0.6 else { continue }
                    iron.beam(at(u, sx * chainX, yb), at(u, sx * chainX, foot), width: 0.16, g(0.9))
                }
                // The stiffening girder along the deck's edge, from the pier to the abutment tower.
                var s = sP
                while (out > 0 ? s < sB - 0.01 : s > sB + 0.01) {
                    let s1 = out > 0 ? min(s + 4, sB) : max(s - 4, sB)
                    let a0 = line.point(s), a1 = line.point(s1), r0 = line.right(s), r1 = line.right(s1)
                    func q(_ p: SIMD3<Float>, _ r: SIMD2<Float>, _ xo: Float, _ dy: Float) -> SIMD3<Float> { SIMD3(p.x + r.x * xo, p.y + dy, p.z + r.y * xo) }
                    let xi = sx * girderIn, xo = sx * girderOut
                    iron.face(q(a0, r0, xo, -2.4), q(a1, r1, xo, -2.4), q(a1, r1, xo, 1.55), q(a0, r0, xo, 1.55), g(1))
                    iron.face(q(a0, r0, xi, 0.9), q(a1, r1, xi, 0.9), q(a1, r1, xi, 1.55), q(a0, r0, xi, 1.55), g(0.9))
                    iron.face(q(a0, r0, xi, -2.4), q(a1, r1, xi, -2.4), q(a1, r1, xo, -2.4), q(a0, r0, xo, -2.4), g(0.7))
                    white.face(q(a0, r0, xi, 1.55), q(a1, r1, xi, 1.55), q(a1, r1, xo, 1.55), q(a0, r0, xo, 1.55), g(1))
                    let xw = xo + sx * 0.02
                    white.face(q(a0, r0, xw, 0.95), q(a1, r1, xw, 0.95), q(a1, r1, xw, 1.25), q(a0, r0, xw, 1.25), g(1))
                    white.face(q(a0, r0, xw, -2.15), q(a1, r1, xw, -2.15), q(a1, r1, xw, -1.95), q(a0, r0, xw, -1.95), g(1))
                    fIron.face(q(a0, r0, xo, -2.4), q(a1, r1, xo, -2.4), q(a1, r1, xo, 1.55), q(a0, r0, xo, 1.55), g(1))
                    s = s1
                }
            }
        }

        // MARK: The abutment towers, a pair at each river wall
        for out: Float in [-1, 1] {
            let f = frame(c + Double(out * shoreAt), out: out)        // its y from the road there
            let base = wl - 3 - f.o.y
            let inset: Float = 0.9, small: Float = 1.25
            for sx: Float in [-1, 1] {
                let span: (Float, Float) = sx < 0 ? (-shoreOut, -shoreIn) : (shoreIn, shoreOut)
                let mid = sx * (shoreIn + shoreOut) / 2, half = (shoreOut - shoreIn) / 2
                stone.box(f, span, (base, 12.0), (-shoreHalf, shoreHalf), g(1))
                granite.box(f, sx < 0 ? (-shoreOut - 0.25, -shoreIn + 0.2) : (shoreIn - 0.2, shoreOut + 0.25), (base, 1.2), (-shoreHalf - 0.25, shoreHalf + 0.25), g(0.95))
                fStone.box(f, span, (base, 12.8), (-shoreHalf, shoreHalf), g(1))
                // Its cornice and parapet, its corner turrets, its roof.
                let local = BridgeFrame(o: f.p(mid, 0, 0), r: f.r, a: f.a)
                band(local, hx: half, hz: shoreHalf, inset: inset, 11.3, 12.0, proud: 0.3, &granite)
                stone.box(local, (-half - 0.08, half + 0.08), (12.0, 12.8), (-shoreHalf - 0.08, shoreHalf + 0.08), g(1))
                for (tx, tzz) in [(Float(-1), Float(-1)), (-1, 1), (1, -1), (1, 1)] {
                    let foot = local.p(tx * (half - inset), base, tzz * (shoreHalf - inset)), t8 = local.twist(8)
                    let px = tx * (half - inset), pz = tzz * (shoreHalf - inset)
                    stone.prism(foot, r0: small, r1: small, height: 12.4 - base, sides: 8, g(1.03), twist: t8, cap: false)
                    granite.prism(local.p(px, 6.2, pz), r0: small + 0.15, r1: small + 0.15, height: 0.45, sides: 8, g(0.97), twist: t8, cap: false)
                    stone.prism(local.p(px, 12.4, pz), r0: small + 0.2, r1: small + 0.2, height: 1.0, sides: 8, g(1.03), twist: t8)
                    slate.prism(local.p(px, 13.4, pz), r0: small, r1: 0.08, height: 4.0, sides: 8, g(1), twist: t8)
                    gilt.prism(local.p(px, 17.4, pz), r0: 0.09, r1: 0.01, height: 1.1, sides: 4, g(1))
                    fSlate.prism(local.p(px, 12.8, pz), r0: small, r1: 0.08, height: 4.6, sides: 4, g(1), twist: local.twist(4))
                }
                slate.hipRoof(local, hx: half - 1.0, hz: shoreHalf - 1.0, y0: 12.8, rise: 5.5, g(1))
                fSlate.hipRoof(local, hx: half - 1.0, hz: shoreHalf - 1.0, y0: 12.8, rise: 5.5, g(1))
                gilt.prism(local.p(0, 18.3, 0), r0: 0.16, r1: 0.02, height: 1.7, sides: 4, g(1))
                // Windows on its four faces (the chain comes in high on the bridge's side, near the road).
                for (y, h) in [(2.0, 3.0), (6.8, 3.0)] as [(Float, Float)] {
                    lancet(local.p(-half, y, 0), u: local.a, n: -local.r, wd: 1.3, ht: h)
                    lancet(local.p(half, y, 0), u: local.a, n: local.r, wd: 1.3, ht: h)
                    lancet(local.p(sx * 0.8, y, shoreHalf), u: local.r, n: local.a, wd: 1.3, ht: h)
                }
                lancet(local.p(sx * 0.8, 2.0, -shoreHalf), u: local.r, n: -local.a, wd: 1.3, ht: 3.0)
                wash(local.p(0, 1.2, -shoreHalf), u: local.r, n: -local.a, wd: 2 * half, ht: 11, col(0xFFF0D8) * 0.3)
            }
        }

        near.kit = k
        near.named = ["stone": stone, "granite": granite, "slate": slate, "iron": iron, "iron-white": white, "gilt": gilt, "glass": glass]
        near.materials = towerBridgeMaterials
        far.named = ["stone": fStone, "granite": fGranite, "slate": fSlate, "iron": fIron, "iron-white": fWhite, "gilt": fGilt]
        far.materials = towerBridgeMaterials
    }
}

// MARK: - A low suspension footbridge (bridges.json `lowSuspension`)

extension Landmarks.CityBuild {
    /// A footbridge hung from cables that run beside its deck rather than over it, from bank to bank over two river
    /// piers, to the sizes of the one real bridge of this kind on a map so far (which bridge has it is the map's data,
    /// `bridges.json`): a 4 m aluminium deck, its edge a thin silver blade, with stainless balustrades; its three spans
    /// in the shares 108 : 144 : 81 from its first end; four cables a side, two pairs here, carried 2.2 m over the deck
    /// on the tips of a steel Y on each pier and splayed out round them, dipping to the deck's own level between (2.3 m
    /// in the main span), anchored into concrete abutments at both ends; the deck on transverse arms clamped to them
    /// every 8 m. Its deck rises in a shallow arc from one bank's ground to the other's, a little over 9 m above the
    /// water. At night, light along its deck. About 6,000 triangles.
    static func lowSuspensionFootbridge(_ k: inout Landmarks.Kit, _ w: WorldModel, _ city: CityWorld, _ line: [SIMD2<Float>], _ wl: Float) {
        var length: Float = 0
        for i in 0..<(line.count - 1) { length += simd_distance(line[i], line[i + 1]) }
        guard length > 60 else { return }
        let a = line[0], b = line[line.count - 1]
        let yA = w.ground(a.x, a.y).h + 0.5, yB = w.ground(b.x, b.y).h + 0.5
        let rise = max(0, wl + 9.5 - (yA + yB) / 2) + 1.0
        func deckY(_ s: Float) -> Float {
            let t = min(max(s / length, 0), 1)
            return yA + (yB - yA) * t + rise * 4 * t * (1 - t)
        }
        let piers = [length * 108 / 333, length * 252 / 333]
        let supports: [Float] = [0, piers[0], piers[1], length]
        let sags: [Float] = [1.6, 2.3, 1.4]
        let atPier: Float = 2.2, atEnd: Float = 0.45, half: Float = 2.0
        // The cables' height over the deck and how far out from its middle, along it.
        func cableUp(_ s: Float) -> Float {
            let i = s < piers[0] ? 0 : s < piers[1] ? 1 : 2
            let u = (s - supports[i]) / (supports[i + 1] - supports[i])
            let h0 = i == 0 ? atEnd : atPier, h1 = i == 2 ? atEnd : atPier
            return h0 + (h1 - h0) * u - 4 * sags[i] * u * (1 - u)
        }
        func cableOut(_ s: Float) -> Float {
            var o: Float = 2.75
            for sp in piers { o += 1.85 * exp(-((s - sp) / 22) * ((s - sp) / 22)) }
            return o
        }
        func frame(_ s: Float) -> BridgeFrame {
            let (p, d) = point(on: line, at: s)
            return BridgeFrame(o: SIMD3(p.x, deckY(s), p.y), r: SIMD3(-d.y, 0, d.x), a: SIMD3(d.x, 0, d.y))
        }
        let top = col(0x9FA3A7), blade = col(0xD5D9DD), under = col(0x7C8086), steel = col(0xB9BDC2), cable = col(0x8A8F96)
        let rail = col(0xDCDFE2), concrete = col(0xB3AFA6)

        // The deck, its blade edges and its balustrades, 4 m at a time; light along it at night.
        let step: Float = 4
        var s: Float = 0
        var n = 0
        while s < length - 0.01 {
            let s1 = min(s + step, length)
            let f0 = frame(s), f1 = frame(s1)
            k.props.face(f0.p(-half, 0, 0), f1.p(-half, 0, 0), f1.p(half, 0, 0), f0.p(half, 0, 0), top)
            k.props.face(f0.p(-half, -0.5, 0), f1.p(-half, -0.5, 0), f1.p(half, -0.5, 0), f0.p(half, -0.5, 0), under)
            for sx: Float in [-1, 1] {
                let e = sx * half
                k.props.face(f0.p(e, -0.5, 0), f1.p(e, -0.5, 0), f1.p(e, 0.05, 0), f0.p(e, 0.05, 0), blade)
                k.props.face(f0.p(e * 0.98, 1.1, 0), f1.p(e * 0.98, 1.1, 0), f1.p(e * 0.98, 1.16, 0), f0.p(e * 0.98, 1.16, 0), rail)
                k.props.face(f0.p(e * 0.94, 1.16, 0), f1.p(e * 0.94, 1.16, 0), f1.p(e * 1.02, 1.16, 0), f0.p(e * 1.02, 1.16, 0), rail)
                k.props.face(f0.p(e * 0.98, 0.18, 0), f1.p(e * 0.98, 0.18, 0), f1.p(e * 0.98, 0.26, 0), f0.p(e * 0.98, 0.26, 0), rail)
                if n % 2 == 0 { k.props.beam(f0.p(e * 0.98, 0, 0), f0.p(e * 0.98, 1.12, 0), width: 0.07, rail) }
            }
            if n % 2 == 0 {
                let m1 = frame(min(s + 8, length))
                k.pools.face(f0.p(-half, 0.06, 0), m1.p(-half, 0.06, 0), m1.p(half, 0.06, 0), f0.p(half, 0.06, 0), col(0xE6EEFF) * 0.16,
                             uv: (SIMD2(0, 0), SIMD2(0, 1), SIMD2(1, 1), SIMD2(1, 0)))
            }
            s = s1
            n += 1
        }

        // The cables: two pairs a side, 4 m at a time.
        s = 0
        while s < length - 0.01 {
            let s1 = min(s + step, length)
            let f0 = frame(s), f1 = frame(s1)
            for sx: Float in [-1, 1] {
                for (dx, dy) in [(Float(-0.17), Float(-0.14)), (0.17, 0.14)] {
                    k.props.beam(f0.p(sx * (cableOut(s) + dx), cableUp(s) + dy, 0), f1.p(sx * (cableOut(s1) + dx), cableUp(s1) + dy, 0), width: 0.2, cable)
                }
            }
            s = s1
        }

        // The transverse arms every 8 m, clamped to the cables either side, under the deck.
        s = 8
        while s < length - 4 {
            let f = frame(s), cx = cableOut(s), cy = cableUp(s)
            k.props.beam(f.p(-cx, cy, 0), f.p(-half - 0.3, -0.6, 0), width: 0.16, steel)
            k.props.beam(f.p(-half - 0.3, -0.6, 0), f.p(half + 0.3, -0.6, 0), width: 0.16, steel)
            k.props.beam(f.p(half + 0.3, -0.6, 0), f.p(cx, cy, 0), width: 0.16, steel)
            s += 8
        }

        // The piers: concrete, oval to the river's flow, under a steel Y whose arms carry the cables' saddles.
        for sp in piers {
            let f = frame(sp)
            let foot = wl - 3 - f.o.y, pierTop: Float = -5.6
            let oval = (0..<12).map { i -> SIMD2<Float> in
                let t = Float(i) / 12 * 2 * .pi
                return SIMD2(3.2 * cos(t), 1.4 * sin(t))
            }
            k.props.extrude(f, oval, foot, pierTop, concrete)
            k.props.beam(f.p(0, pierTop, 0), f.p(0, -4.4, 0), width: 1.1, steel)
            for sx: Float in [-1, 1] {
                let tip = SIMD2(sx * cableOut(sp), atPier)
                for dz: Float in [-0.3, 0.3] {
                    k.props.beam(f.p(sx * 0.3, -4.4, dz), f.p(tip.x, tip.y - 0.25, dz), width: 0.5, steel)
                }
                k.props.box(f, (tip.x - 0.35, tip.x + 0.35), (tip.y - 0.55, tip.y + 0.3), (-0.6, 0.6), steel * 0.9)
            }
        }

        // The abutments, where the cables are anchored: a concrete block under each end, a raised anchorage either side.
        for (sEnd, inward) in [(Float(0), Float(1)), (length, -1)] {
            let f = frame(sEnd + inward * 3)
            let g = w.ground(f.o.x, f.o.z).h - f.o.y
            k.props.box(f, (-3.9, 3.9), (min(g, -0.6) - 1, -0.52), (-3, 3), concrete)
            for sx: Float in [-1, 1] {
                k.props.box(f, sx < 0 ? (-3.9, -2.3) : (2.3, 3.9), (min(g, -0.6) - 1, 1.0), (-3, 3), concrete * 1.04)
            }
        }
        print(String(format: "[bridges] low suspension footbridge: %.0f m, ends %.1f and %.1f, water %.1f, rise %.1f, %ld triangles",
                     length, yA, yB, wl, rise, k.props.indices.count / 3))
        _ = city
    }
}
