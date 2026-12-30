import SceneKit
import SwiftUI
import UIKit
import simd
import BikarCore
import BikarEngine
import BikarApp

/// Level, XP, streak, the weekly goal and today's challenge, at the top of the setup screen.
struct ProgressCard: View {
    @Environment(AppModel.self) private var app
    let onTrophies: () -> Void
    /// Opens the Fitness page, from the fitness and form line (`FitnessStrip`) under the challenge.
    var onFitness: (() -> Void)? = nil

    var body: some View {
        let store = app.progress
        let p = store.progress
        let week = store.weekDistance(app.history.rides)
        let goal = p.weeklyGoalKm
        // The goal is kept in kilometres; it shows in the rider's units.
        let units = app.settings.units
        let done = Format.distance(week * 1000, units, decimals: 0), target = Format.distance(goal * 1000, units, decimals: 0)
        let challenge = DailyChallenge.today()
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(Theme.faint, lineWidth: 5)
                    Circle().trim(from: 0, to: min(week / max(goal, 1), 1))
                        .stroke(Theme.lime, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text(done).font(Theme.mono(15, .black)).foregroundStyle(.white)
                        Text(verbatim: "/\(target) \(Format.distanceUnit(units).inCapitals)").font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim)
                            .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: 48)
                    }
                }
                .frame(width: 62, height: 62)
                .accessibilityLabel("Weekly goal \(done) of \(target) \(Format.distanceUnit(units))")
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("LEVEL \(store.level)").font(Theme.mono(14, .black)).foregroundStyle(Theme.yellow)
                        Text(store.title.inCapitals).font(Theme.mono(11, .heavy)).foregroundStyle(.white)
                        if p.streak() >= 2 {
                            Label(Format.integer(p.streak()), systemImage: "flame.fill").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.orange)
                        }
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.faint)
                            Capsule().fill(Theme.neon).frame(width: max(geo.size.width * Levels.fraction(for: p.xp), 6))
                        }
                    }
                    .frame(height: 7)
                    Text("\(p.xp) XP · \(Levels.xpNeeded(store.level + 1) - p.xp) to level \(store.level + 1) · \(p.badges.count)/\(Badge.all.count) badges")
                        .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).lineLimit(2)
                }
                Button(action: onTrophies) {
                    Image(systemName: "trophy.fill").font(.system(size: 16, weight: .bold))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Theme.faint))
                        .overlay(Circle().strokeBorder(Theme.yellow.opacity(0.6)))
                }
                .foregroundStyle(Theme.yellow)
                .accessibilityLabel(tr("Trophy room"))
                .accessibilityIdentifier("trophies")
            }
            HStack(spacing: 8) {
                Image(systemName: store.challengeDoneToday ? "checkmark.seal.fill" : challenge.symbol)
                    .foregroundStyle(store.challengeDoneToday ? Theme.lime : Theme.cyan).frame(width: 20)
                // The label over the challenge, so neither has to share a line with the other in a longer language.
                VStack(alignment: .leading, spacing: 2) {
                    Text("TODAY'S CHALLENGE").font(Theme.mono(9, .heavy)).labelTracking(1).foregroundStyle(Theme.dim)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(store.challengeDoneToday ? tr("Done!", comment: "Home screen: today's challenge is done. Short.") : challenge.title).font(Theme.body(13, .semibold)).foregroundStyle(.white)
                        .lineLimit(2).minimumScaleFactor(0.85)
                }
                Spacer(minLength: 0)
                Text("+\(DailyChallenge.xp) XP").font(Theme.mono(10, .heavy)).foregroundStyle(store.challengeDoneToday ? Theme.dim : Theme.lime)
                    .fixedSize()
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.faint))
            if let onFitness { FitnessStrip(action: onFitness) }
        }
        .neonCard(Theme.yellow, padding: 12)
    }
}

/// Your record against a rival, for the peloton picker.
struct RivalryTag: View {
    let bot: BotProfile
    @Environment(AppModel.self) private var app
    var body: some View {
        let h = app.progress.record(against: bot.id)
        let form = app.progress.form(for: bot.id)
        HStack(spacing: 4) {
            if h.wins + h.losses > 0 {
                Text(verbatim: "\(Format.integer(h.wins))–\(Format.integer(h.losses))").font(Theme.mono(10, .heavy)).foregroundStyle(h.wins >= h.losses ? Theme.lime : Theme.magenta)
            }
            if form > 0.02 {
                Image(systemName: "arrow.up.right").font(.system(size: 8, weight: .black)).foregroundStyle(Theme.orange)
                    .accessibilityLabel("On form")
            }
            if app.progress.nemesis == bot.id {
                Image(systemName: "flame.fill").font(.system(size: 9, weight: .black)).foregroundStyle(Theme.magenta)
                    .accessibilityLabel("Your nemesis")
            }
            if let t = bot.team {
                Text(t.uppercased()).font(Theme.mono(8, .heavy)).foregroundStyle(Theme.dim)
                    .padding(.horizontal, 4).padding(.vertical, 1).background(Capsule().fill(Theme.faint))
            }
        }
    }
}

// MARK: - Trophy room

struct TrophiesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// The badge tapped, while what it's for is up.
    @State private var reading: Badge?

    var body: some View {
        let store = app.progress
        let p = store.progress
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("LEVEL \(store.level) · \(store.title.inCapitals)").font(Theme.display(24)).foregroundStyle(Theme.sunset)
                    LevelBar(xp: p.xp, level: store.level)
                    HStack(spacing: 0) {
                        stat(Format.distance(p.totalDistance, app.settings.units), Format.distanceUnit(app.settings.units).inCapitals)
                        stat(Format.elevation(p.totalAscent, app.settings.units), tr("CLIMBED", comment: "Trophy room: under the total height climbed. Very short, in capitals."))
                        stat(Format.clock(p.totalTime), tr("RIDDEN", comment: "Trophy room: under the total time ridden. Very short, in capitals."))
                        stat(Format.integer(p.rideCount), tr("RIDES", comment: "Trophy room: under the number of rides. Very short, in capitals."))
                        stat(Format.integer(p.streak()), tr("STREAK", comment: "Trophy room: under the number of days in a row you've ridden. Very short, in capitals."))
                    }
                }
                .neonCard(Theme.yellow, padding: 14)

                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: tr("Badges", comment: "Trophy room: the heading over the badges."),
                                  trailing: "\(Format.integer(p.badges.count))/\(Format.integer(Badge.all.count))")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72 * Theme.textScale), alignment: .top)], spacing: 12) {
                        ForEach(Badge.all) { b in
                            // A tap says what it's for.
                            Button { reading = b } label: {
                                VStack(spacing: 4) {
                                    BadgeIcon(badge: b, earned: p.badges[b.id] != nil, size: 50)
                                    Text(b.title).font(Theme.body(10, .semibold)).foregroundStyle(p.badges[b.id] != nil ? .white : Theme.dim)
                                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(p.badges[b.id] != nil ? tr("\(b.title): \(b.blurb), earned", comment: "Trophy room, VoiceOver: a badge you have. Placeholder 1 is its name, 2 what it's for.")
                                                : "\(b.title): \(b.blurb)")
                        }
                    }
                }
                .neonCard(Theme.magenta, padding: 14)

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: tr("Power records", comment: "Trophy room: the heading over your best powers (5 s, 1 min, 20 min…)."))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                        ForEach(Progress.powerWindows, id: \.self) { w in
                            VStack(spacing: 1) {
                                Text(verbatim: p.powerRecords[w].map { Format.integer(Int($0.watts.rounded())) } ?? "--").font(Theme.mono(18, .black)).foregroundStyle(.white)
                                Text(PowerBestsCard.names[w] ?? "").font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.faint))
                        }
                    }
                }
                .neonCard(Theme.lime, padding: 14)

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: tr("Rivalries", comment: "Trophy room: the heading over your record against each rival."))
                    ForEach(BotProfile.roster) { bot in
                        let h = store.record(against: bot.id)
                        HStack(spacing: 10) {
                            Avatar(emoji: bot.emoji, hex: bot.colorHex, size: 30)
                            Text(bot.short.uppercased()).font(Theme.mono(12, .heavy)).foregroundStyle(.white)
                            if store.nemesis == bot.id { Text("NEMESIS").font(Theme.mono(8, .heavy)).foregroundStyle(Theme.magenta) }
                            Spacer()
                            Text(h.wins + h.losses == 0 ? tr("not raced", comment: "Trophy room: you haven't raced this rival yet. Short.")
                                 : tr("you \(h.wins) · \(bot.short.lowercased()) \(h.losses)", comment: "Trophy room: your wins against a rival, then the rival's name and their wins against you. Short."))
                                .font(Theme.mono(11, .bold)).foregroundStyle(h.wins >= h.losses ? Theme.lime : Theme.magenta)
                            if store.form(for: bot.id) > 0.02 {
                                Text(verbatim: "+\(Format.number(store.form(for: bot.id) * 100))%").font(Theme.mono(9, .heavy)).foregroundStyle(Theme.orange)
                            }
                        }
                    }
                    Text("A rival you keep beating raises their game by a percent or two next time. Lose, and they relax a little.")
                        .font(Theme.body(11)).foregroundStyle(Theme.dim)
                }
                .neonCard(Theme.violet, padding: 14)
            }
            .padding(16)
        }
        .background(Theme.bg)
        .bikarDialog(reading?.title ?? "", isPresented: Binding(get: { reading != nil }, set: { if !$0 { reading = nil } }), message: reading?.blurb) {
            BikarDialogButton(tr("OK"), role: .cancel) {}
        }
        .navigationTitle("Trophy room")
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) { PageHeader(title: tr("Trophy room")) { dismiss() } }
    }

    private func stat(_ v: String, _ l: String) -> some View { StatCell(v, l, size: 14) }
}

// MARK: - Kit

/// Your rider in their kit, turning slowly. The scene is built once: a change of kit dresses a new rider on the same
/// turntable, so the turn carries on where it was.
struct KitPreview: UIViewRepresentable {
    let kit: Kit
    /// A world champion's neon cuffs, on any jersey.
    var cuffs = false

    final class Coordinator {
        var kit: Kit?
        var cuffs = false
        var turntable: SCNNode?
        var rider: RiderNode?
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Frames the rider whatever the view's shape: by height in a wide strip, by width in a tall iPad pane.
    final class FittingView: SCNView {
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let cam = pointOfView?.camera, bounds.width > 0 else { return }
            let tall = bounds.height > bounds.width
            cam.projectionDirection = tall ? .horizontal : .vertical
            cam.fieldOfView = tall ? 30 : 32
        }
    }

    func makeUIView(context: Context) -> SCNView {
        let v = FittingView(frame: .zero)
        v.backgroundColor = UIColor(hex: 0x0A0618)
        v.antialiasingMode = .multisampling4X
        v.isPlaying = true
        install(v, context)
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) {
        guard context.coordinator.kit != kit || context.coordinator.cuffs != cuffs else { return }
        dress(context)
    }

    /// The rider in this kit, on the turntable (replacing the last one, mid-turn).
    private func dress(_ context: Context) {
        guard let turntable = context.coordinator.turntable else { return }
        context.coordinator.kit = kit
        context.coordinator.cuffs = cuffs
        context.coordinator.rider?.root.removeFromParentNode()
        var look = RiderLook(kit)
        look.cuffs = cuffs
        MyHelmet.dress(&look)
        let rider = RiderNode(look: RiderNode.Look(look), label: nil, scale: 1)
        rider.update(position: .zero, forward: SIMD3(0, 0, 1), speed: 0, cadence: 0, dt: 0)
        rider.setSun(SIMD3(0.4, 1, 0.3), night: 0)
        turntable.addChildNode(rider.root)
        context.coordinator.rider = rider
    }

    private func install(_ v: SCNView, _ context: Context) {
        let scene = SCNScene()
        let spin = SCNNode()
        if let angle = JerseyTesting.angle {
            // Screenshots: standing still, turned this far.
            spin.eulerAngles.y = Float(angle * .pi / 180)
        } else if !UIAccessibility.isReduceMotionEnabled {
            spin.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 12)))
        }
        scene.rootNode.addChildNode(spin)
        context.coordinator.turntable = spin
        dress(context)
        // Neutral light, as on the road: a tinted, strong ambient light washes the kit's colours out.
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.color = UIColor(hex: 0xB8B4CC)
        ambient.light?.intensity = 380
        scene.rootNode.addChildNode(ambient)
        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.color = UIColor(hex: 0xFFF4EA)
        key.light?.intensity = 1000
        key.simdLook(at: SIMD3(-0.4, -1, -0.3), up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        scene.rootNode.addChildNode(key)
        let floor = SCNFloor()
        floor.reflectivity = 0.25
        let fm = Materials.unlit(RetroTextures.floorGrid, repeatTexture: true)
        fm.diffuse.contentsTransform = SCNMatrix4MakeScale(30, 30, 1)
        floor.materials = [fm]
        scene.rootNode.addChildNode(SCNNode(geometry: floor))
        let cam = SCNCamera()
        cam.fieldOfView = 32
        cam.wantsHDR = true
        // Fixed exposure, as the ride's camera has: adapting to the dark background brightens the rider until the
        // colours look washed out.
        cam.wantsExposureAdaptation = false
        cam.bloomIntensity = 0.2
        cam.bloomThreshold = 1
        let camNode = SCNNode()
        camNode.camera = cam
        camNode.simdPosition = SIMD3(2.6, 1.6, 3.4)
        camNode.simdLook(at: SIMD3(0, 0.9, 0))
        scene.rootNode.addChildNode(camNode)
        scene.background.contents = UIColor(hex: 0x0A0618)
        v.scene = scene
        v.pointOfView = camNode
        v.setNeedsLayout()
    }
}
