import SceneKit
import SwiftUI
import UIKit
import simd
import BikarCore
import BikarEngine
import BikarApp

// MARK: - XP and level

struct RewardsCard: View {
    let rewards: RideRewards
    @Environment(AppModel.self) private var app

    var body: some View {
        let xp = app.progress.progress.xp
        let level = app.progress.level
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("+\(rewards.xp) XP").font(Theme.display(30)).foregroundStyle(Theme.sunset)
                Spacer()
                if rewards.levelAfter > rewards.levelBefore {
                    Label("LEVEL UP · \(rewards.levelAfter)", systemImage: "arrow.up.circle.fill").font(Theme.mono(12, .black)).foregroundStyle(.black)
                        .padding(.horizontal, 10).padding(.vertical, 6).background(Capsule().fill(Theme.yellow))
                }
            }
            LevelBar(xp: xp, level: level)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 4) {
                ForEach(rewards.lines) { l in
                    HStack {
                        Text(l.title).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).lineLimit(2)
                        Spacer(minLength: 2)
                        Text("+" + Format.integer(l.xp)).font(Theme.mono(12, .heavy)).foregroundStyle(Theme.lime)
                    }
                }
            }
            if rewards.challengeDone {
                Label("DAILY CHALLENGE COMPLETE", systemImage: "checkmark.seal.fill").font(Theme.mono(11, .heavy)).foregroundStyle(Theme.lime)
            }
            if rewards.courseRecord {
                Label("COURSE RECORD", systemImage: "stopwatch.fill").font(Theme.mono(11, .heavy)).foregroundStyle(Theme.yellow)
            }
            if !rewards.unlocked.isEmpty {
                Label(tr("UNLOCKED: \(rewards.unlocked.map(trData).joined(separator: ", ").inCapitals) JERSEY", comment: "Ride results: the jersey design (or designs) this ride unlocked; %@ is its name."), systemImage: "tshirt.fill")
                    .font(Theme.mono(11, .heavy)).foregroundStyle(Theme.cyan)
            }
        }
        .neonCard(Theme.yellow, padding: 14)
    }
}

struct LevelBar: View {
    let xp: Int
    let level: Int
    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text("LEVEL \(level) · \(Levels.title(level).inCapitals)").font(Theme.mono(11, .heavy)).foregroundStyle(.white)
                Spacer()
                Text("\(xp - Levels.xpNeeded(level)) / \(Levels.xpNeeded(level + 1) - Levels.xpNeeded(level)) XP").font(Theme.mono(10, .bold)).foregroundStyle(Theme.dim)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.faint)
                    Capsule().fill(Theme.neon).frame(width: max(geo.size.width * Levels.fraction(for: xp), 6))
                }
            }
            .frame(height: 8)
        }
    }
}

// MARK: - Badges

struct BadgesRow: View {
    let ids: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: ids.count == 1 ? tr("New badge", comment: "Ride results: the heading over one badge you earned. Short.")
                                                : tr("New badges", comment: "Ride results: the heading over the badges you earned. Short."))
            ForEach(ids.compactMap(Badge.find)) { b in
                HStack(spacing: 12) {
                    BadgeIcon(badge: b, earned: true, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.title.inCapitals).font(Theme.mono(13, .black)).foregroundStyle(.white)
                        Text(b.blurb).font(Theme.body(12)).foregroundStyle(Theme.dim)
                    }
                    Spacer()
                    Text("+" + Format.integer(100)).font(Theme.mono(12, .heavy)).foregroundStyle(Theme.lime)
                }
            }
        }
        .neonCard(Theme.magenta, padding: 14)
    }
}

struct BadgeIcon: View {
    let badge: Badge
    let earned: Bool
    var size: CGFloat = 44
    var body: some View {
        ZStack {
            Circle().fill(earned ? AnyShapeStyle(Theme.sunset) : AnyShapeStyle(Theme.faint))
            Image(systemName: badge.symbol).font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(earned ? .black : Theme.dim.opacity(0.5))
        }
        .frame(width: size, height: size)
        .overlay(Circle().strokeBorder(earned ? Theme.yellow.opacity(0.8) : Color.white.opacity(0.1), lineWidth: 1.5))
        .shadow(color: earned ? Theme.orange.opacity(0.5) : .clear, radius: 8)
    }
}

// MARK: - Segments, intervals, records

struct SegmentsCard: View {
    let segments: [SegmentResult]
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: tr("Climbs and sprints", comment: "Ride results: the heading over your times on timed climbs and sprints. Short."))
            ForEach(segments) { s in
                HStack(spacing: 10) {
                    Image(systemName: s.kind == .kom ? "mountain.2.fill" : "bolt.fill").foregroundStyle(s.kind == .kom ? Theme.orange : Theme.lime).frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.name.uppercased()).font(Theme.mono(12, .heavy)).foregroundStyle(.white).lineLimit(2)
                        Text(s.wonOverall ? tr("Fastest of everyone", comment: "Ride results: you were the fastest rider on this climb or sprint.") : (s.leaderName.map { "\($0) \(Format.clock(s.leaderTime ?? 0))" } ?? ""))
                            .font(Theme.body(11)).foregroundStyle(s.wonOverall ? Theme.lime : Theme.dim)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(Format.clock(s.time)).font(Theme.mono(14, .black)).monospacedDigit().foregroundStyle(.white)
                        if let pb = s.previousBest {
                            Text(s.time < pb ? "PB −\(Int(pb - s.time))s" : "+\(Int(s.time - pb))s").font(Theme.mono(9, .heavy)).foregroundStyle(s.time < pb ? Theme.yellow : Theme.dim)
                        } else {
                            Text("FIRST TIME").font(Theme.mono(9, .heavy)).foregroundStyle(Theme.dim)
                        }
                    }
                }
            }
        }
        .neonCard(Theme.orange, padding: 14)
    }
}

struct IntervalsCard: View {
    let intervals: [IntervalScore]
    var body: some View {
        let total = intervals.reduce(0) { $0 + $1.stars }
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: tr("Interval accuracy", comment: "Ride results: the heading over how closely you held each effort's target. Short."),
                          trailing: "\(Format.integer(total))/\(Format.integer(intervals.count * 3)) ★")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 2), spacing: 6) {
                ForEach(intervals) { i in
                    HStack {
                        Text("REP \(i.rep)").font(Theme.mono(11, .heavy)).foregroundStyle(.white)
                        Spacer()
                        Text(Format.integer(Int((i.onTarget * 100).rounded())) + "%").font(Theme.mono(11, .bold)).foregroundStyle(Theme.dim)
                        Stars(count: i.stars, size: 10)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.faint))
                }
            }
            Text("Stars for the share of each rep spent within 5% of target: 45%, 72% and 90%.").font(Theme.body(11)).foregroundStyle(Theme.dim)
        }
        .neonCard(Theme.cyan, padding: 14)
    }
}

struct PowerBestsCard: View {
    let bests: [Int: Double]
    let records: [Int: PowerBest]
    let date: Date
    /// Each power window's short name, in the rider's language.
    static var names: [Int: String] {
        [5: tr("5 S", comment: "Best power: over 5 seconds. Very short, in capitals."),
         30: tr("30 S", comment: "Best power: over 30 seconds. Very short, in capitals."),
         60: tr("1 MIN", comment: "Best power: over 1 minute. Very short, in capitals."),
         300: tr("5 MIN", comment: "Best power: over 5 minutes. Very short, in capitals."),
         1200: tr("20 MIN", comment: "Best power: over 20 minutes. Very short, in capitals."),
         3600: tr("1 HR", comment: "Best power: over 1 hour. Very short, in capitals.")]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: tr("Best power", comment: "Ride results: the heading over your best average power over 5 s, 1 min, 20 min… Short."))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                ForEach(Progress.powerWindows.filter { bests[$0] != nil }, id: \.self) { w in
                    let v = bests[w] ?? 0
                    let isRecord = records[w].map { abs($0.date.timeIntervalSince(date)) < 60 && $0.watts <= v + 0.5 } ?? false
                    VStack(spacing: 1) {
                        Text(Format.integer(Int(v.rounded()))).font(Theme.mono(18, .black)).monospacedDigit().foregroundStyle(isRecord ? Theme.yellow : .white)
                        Text(Self.names[w] ?? tr("\(w) S", comment: "A power record's length in seconds, in NEW 45 S RECORD. Very short, in capitals.")).font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim)
                        if isRecord { Text("RECORD").font(Theme.mono(8, .heavy)).foregroundStyle(Theme.yellow) }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.faint))
                }
            }
        }
        .neonCard(Theme.lime, padding: 14)
    }
}

// MARK: - 3D podium

/// The top three on the podium, in a spotlight, with confetti.
struct PodiumView: UIViewRepresentable {
    let record: RideRecord
    let kit: Kit
    /// Ride in the map's kit (Settings).
    let mapKit: Bool

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView(frame: .zero)
        v.backgroundColor = UIColor(hex: 0x0A0618)
        v.antialiasingMode = .multisampling4X
        v.isPlaying = true
        v.scene = PodiumScene.make(record, kit: kit, mapKit: mapKit)
        v.pointOfView = v.scene?.rootNode.childNode(withName: "camera", recursively: false)
        return v
    }

    func updateUIView(_ uiView: SCNView, context: Context) {}
}

@MainActor
enum PodiumScene {
    static func make(_ record: RideRecord, kit: Kit, mapKit: Bool) -> SCNScene {
        let scene = SCNScene()
        let top = record.results.sorted { $0.position < $1.position }.prefix(3)
        let slots: [(Float, Float)] = [(0, 1.0), (-2.3, 0.65), (2.3, 0.4)]
        for (i, r) in top.enumerated() {
            let (x, h) = slots[i]
            let block = SCNNode(geometry: SCNBox(width: 2.0, height: CGFloat(h), length: 1.6, chamferRadius: 0.05))
            let m = SCNMaterial()
            m.lightingModel = .blinn
            m.diffuse.contents = UIColor(hex: 0x24183F)
            m.emission.contents = UIColor(hex: r.isUser ? 0x22E4FF : r.colorHex).withAlphaComponent(0.25)
            block.geometry?.materials = [m]
            block.simdPosition = SIMD3(x, h / 2, 0)
            scene.rootNode.addChildNode(block)
            let num = SCNNode(geometry: SCNPlane(width: 0.9, height: 0.45))
            num.geometry?.materials = [Materials.unlit(RetroTextures.sign("\(r.position)", color: UIColor(hex: r.position == 1 ? 0xFFE45E : 0xFFFFFF), size: CGSize(width: 256, height: 128)))]
            num.simdPosition = SIMD3(x, h / 2, 0.81)
            scene.rootNode.addChildNode(num)
            var look: RiderNode.Look
            if r.isUser {
                var yours = record.mapLook(r, mapKit: mapKit) ?? RiderLook(kit)
                MyHelmet.dress(&yours)
                look = RiderNode.Look(yours)
            } else if var map = record.mapLook(r, mapKit: mapKit) {
                if let raced = r.helmet.flatMap(HelmetShape.init) { map.helmetShape = raced; map.build = .of(raced, BotProfile.genders[r.id]) }
                look = RiderNode.Look(map)
            } else {
                let bot = BotProfile.find(r.id)
                let wear = bot.flatMap { BotKits.shared.wear($0.id) }
                look = RiderNode.Look(jersey: UIColor(hex: r.colorHex), helmet: wear?.helmet.map { UIColor(hex: $0) }, robot: r.id == "unit7",
                                      pattern: wear?.design ?? bot?.pattern ?? .solid, accent: UIColor(hex: wear?.trim ?? RiderLook.Plain.accent),
                                      helmetShape: r.helmet.flatMap(HelmetShape.init) ?? bot.map(HelmetShape.of) ?? .of(id: r.id))
            }
            look.build = .of(look.helmetShape, r.isUser ? nil : BotProfile.genders[r.id])
            // (On the bike they raced.)
            if !r.isUser { look.mount(id: r.id) }
            let rider = RiderNode(look: look, label: r.isUser ? nil : RetroTextures.label(emoji: r.emoji, name: r.name, color: UIColor(hex: r.colorHex)), scale: 1)
            rider.update(position: SIMD3(x, h, 0), forward: SIMD3(0.15 * x / 2.3, 0, 1), speed: 0, cadence: 0, dt: 0)
            rider.setSun(SIMD3(0.3, 1, 0.5), night: 0)
            scene.rootNode.addChildNode(rider.root)
        }
        // Floor and lights.
        let floor = SCNFloor()
        floor.reflectivity = 0.3
        floor.reflectionFalloffEnd = 5
        let fm = Materials.unlit(RetroTextures.floorGrid, repeatTexture: true)
        fm.diffuse.contentsTransform = SCNMatrix4MakeScale(30, 30, 1)
        floor.materials = [fm]
        scene.rootNode.addChildNode(SCNNode(geometry: floor))
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.color = UIColor(hex: 0x6A5A9A)
        ambient.light?.intensity = 500
        scene.rootNode.addChildNode(ambient)
        for (x, hex) in [(Float(-3), UInt32(0xFF2E88)), (0, 0xFFE45E), (3, 0x22E4FF)] {
            let spot = SCNNode()
            spot.light = SCNLight()
            spot.light?.type = .spot
            spot.light?.color = UIColor(hex: hex)
            spot.light?.intensity = 1600
            spot.light?.spotInnerAngle = 20
            spot.light?.spotOuterAngle = 55
            spot.simdPosition = SIMD3(x, 6, 4)
            spot.simdLook(at: SIMD3(x * 0.5, 1, 0), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
            scene.rootNode.addChildNode(spot)
        }
        let confetti = SCNParticleSystem()
        confetti.particleImage = RetroTextures.white
        confetti.birthRate = 90
        confetti.particleLifeSpan = 6
        confetti.emitterShape = SCNBox(width: 9, height: 0.2, length: 4, chamferRadius: 0)
        confetti.birthLocation = .volume
        confetti.particleVelocity = 0.4
        confetti.particleVelocityVariation = 0.3
        confetti.particleSize = 0.09
        confetti.particleColor = UIColor(hex: 0xFFE45E)
        confetti.particleColorVariation = SCNVector4(0.3, 0.6, 0.6, 0)
        confetti.particleAngularVelocity = 120
        confetti.particleAngularVelocityVariation = 90
        confetti.acceleration = SCNVector3(0, -0.6, 0)
        confetti.isLightingEnabled = false
        let emitter = SCNNode()
        emitter.simdPosition = SIMD3(0, 6, 0)
        emitter.addParticleSystem(confetti)
        scene.rootNode.addChildNode(emitter)
        let cam = SCNCamera()
        cam.fieldOfView = 36
        cam.wantsHDR = true
        cam.bloomIntensity = 0.7
        cam.bloomThreshold = 0.85
        cam.vignettingIntensity = 0.5
        let camNode = SCNNode()
        camNode.name = "camera"
        camNode.camera = cam
        camNode.simdPosition = SIMD3(0, 2.6, 9.5)
        camNode.simdLook(at: SIMD3(0, 1.1, 0))
        scene.rootNode.addChildNode(camNode)
        let turntable = SCNNode()
        if !UIAccessibility.isReduceMotionEnabled { turntable.runAction(.repeatForever(.sequence([.rotateBy(x: 0, y: 0.35, z: 0, duration: 7), .rotateBy(x: 0, y: -0.35, z: 0, duration: 7)]))) }
        scene.rootNode.addChildNode(turntable)
        scene.background.contents = UIColor(hex: 0x0A0618)
        return scene
    }
}
