import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
import BikarTrainers

/// A ride with others, from this phone's side: where it starts, what it says about itself, and whose names it shows. No
/// network: the riders it sees are the test's own.
@MainActor
struct RaceSessionTests {
    private func session(_ event: EventSpec, demo: Bool = false, net: NetworkService = NetworkService()) -> MultiplayerSession {
        var settings = AppSettings()
        settings.music = .off
        settings.voiceEnabled = false
        let hub = TrainerHub()
        hub.useDemo = demo
        return MultiplayerSession(event: event, profile: RiderProfile(), settings: settings, kit: Kit(), mp: MultiplayerProfile(), hub: hub, net: net)
    }

    private func race(in seconds: Double, isPrivate: Bool = false) -> EventSpec {
        EventSpec(mode: .scratch, mapID: "lakeside", laps: 2, start: Date().addingTimeInterval(seconds), isPrivate: isPrivate)
    }

    private func peer(_ key: Data, name: String, s: Double) -> PeerSnapshot {
        var st = RiderState()
        st.map = 1
        st.s = Float(s)
        st.progress = Float(s)
        let card = PeerCard(name: name, flag: "", role: .rider, jersey: 0, accent: 0, helmet: 0, pattern: "solid", category: "C", massKg: 84,
                            app: "bikar/1", network: BikarNetwork.main, pow: 0, nameSince: 0)
        return PeerSnapshot(key: key, card: card, state: st, stateAge: 0, connected: true, viaRelay: false, onLAN: false, lastHeardAge: 0, source: "test")
    }

    /// On a map that dresses its riders, everyone riding with you there wears one of its skins, as this phone draws them:
    /// people, bots (still robots) and your ghost. In their own kit on any other map, and where you keep yours.
    @Test func aMapThatDressesItsRidersDressesThoseWithYou() throws {
        let lake = try #require(MapLibrary.find("lakeside"))
        var design = RouteDesign(id: "dressed-lakeside", index: 0, name: lake.name, blurb: "", isLoop: true, lockedTo: lake.lockedTo, suits: lake.suits,
                                 points: lake.points, splits: [], startAt: lake.startAt, legs: lake.legs, metresPerUnit: lake.metresPerUnit)
        design.skins = [MapSkin(id: "you", name: "You", color: 0x111111), MapSkin(id: "them", name: "Them", color: 0x222222, attach: [.helmet: "tin"])]
        var theme = MapTheme()
        theme.youWear = "you"
        design.theme = theme
        MapLibrary.addCustom([design])
        defer { MapLibrary.removeCustom(ids: [design.id]) }
        func ride(_ map: String, mapKit: Bool = true) -> MultiplayerSession {
            var settings = AppSettings()
            settings.mapKit = mapKit
            return MultiplayerSession(event: EventSpec(mode: .scratch, mapID: map, laps: 2, start: Date().addingTimeInterval(300), isPrivate: true),
                                      profile: RiderProfile(), settings: settings, kit: Kit(), mp: MultiplayerProfile(), hub: TrainerHub(), net: NetworkService())
        }
        func rider(_ id: String, _ kind: MultiplayerSession.Kind) -> MultiplayerSession.Rider {
            .init(id: id, key: kind == .ghost ? nil : Data([1]), name: id, flag: "", category: "", jersey: 0xABCDEF, accent: 0, helmet: 0, pattern: .solid, kind: kind)
        }
        let there = ride(design.id)
        #expect(there.design.id == design.id)
        for r in [rider("ann", .human), rider("bot", .bot), rider("ghost", .ghost)] {
            let look = there.look(r)
            #expect(look.jersey == 0x222222 && look.armour == [.helmet: "tin"] && look.robot == (r.kind == .bot), "\(r.id)")
            #expect(ride(design.id, mapKit: false).look(r).jersey == 0xABCDEF, "\(r.id): you keep your own kit, so everyone does")
            #expect(ride("lakeside").look(r).jersey == 0xABCDEF, "\(r.id)")
        }
    }

    /// The JOIN button is there for 20 s after the start, and what it joins is the race.
    @Test func joiningJustAfterTheStartIsJoiningTheRace() async throws {
        let s = session(race(in: -10))
        s.start()
        defer { s.shutdown() }
        try await Task.sleep(for: .milliseconds(400))
        #expect(s.phase == .racing)
        #expect(s.lastSent?.race == s.race64 && s.race64 != 0)
        #expect(!s.toasts.contains { ["10", "5", "3", "2", "1"].contains($0.title) }, "no countdown after the start")
        let late = session(race(in: -25))
        late.start()
        defer { late.shutdown() }
        #expect(late.phase == .finished, "after that you ride along")
    }

    /// On the demo bike a calendar race's riders don't see you in it; friends in a private race do.
    @Test func aDemoBikeIsOnlyInAPrivateRace() async throws {
        let calendar = session(race(in: 300), demo: true), friends = session(race(in: 300, isPrivate: true), demo: true)
        let real = session(race(in: 300))
        for s in [calendar, friends, real] { s.start() }
        defer { for s in [calendar, friends, real] { s.shutdown() } }
        try await Task.sleep(for: .milliseconds(400))
        #expect(calendar.lastSent?.race == 0)
        #expect(friends.lastSent?.race == friends.race64)
        #expect(real.lastSent?.race == real.race64)
    }

    /// Set down behind a bunch near the end of the lap, the road to the line isn't a lap.
    @Test func theRoadToTheLineFromPartWayRoundIsNoLap() async throws {
        let net = NetworkService()
        net.snapshot.peers = [peer(Data(repeating: 7, count: 32), name: "Ann", s: 9_640)]
        let s = session(EventSpec(mode: .freeRide, mapID: "lakeside", laps: 0, start: Date()), demo: true, net: net)
        s.start()
        defer { s.shutdown() }
        #expect(s.you.s > 9_600)
        s.worldReady()
        for _ in 0..<300 where s.lapsDone == 0 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(s.lapsDone == 1)
        #expect(s.lapTimes.isEmpty)
    }

    /// A name is filtered once, and again when you hide its rider or it changes.
    @Test func aNameFollowsItsRiderAndYourHiding() async throws {
        let net = NetworkService(), key = Data(repeating: 9, count: 32)
        let before = net.moderation
        defer { net.moderation = before }
        net.snapshot.peers = [peer(key, name: "Ann Lee", s: 100)]
        let s = session(EventSpec(mode: .freeRide, mapID: "lakeside", laps: 0, start: Date()), net: net)
        s.start()
        defer { s.shutdown() }
        func name() async throws -> String? {
            try await Task.sleep(for: .milliseconds(300))
            return s.riders.first { $0.key == key }?.name
        }
        #expect(try await name() == "Ann Lee")
        net.snapshot.peers = [peer(key, name: "Bea Lee", s: 100)]
        #expect(try await name() == "Bea Lee")
        net.hide(key)
        #expect(try await name() == "Rider \(Identity.shortID(key))")
        net.unhide(key.hex)
        #expect(try await name() == "Bea Lee")
    }

    @Test func aGhostTimedFromPartWayRoundIsntOne() {
        let map = "ghost-test-\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: "bikar.ghost.\(map)") }
        MultiplayerSession.saveGhost(map, ScriptedTrace(times: [Double](repeating: 0, count: 860) + (0...105).map(Double.init)))
        #expect(MultiplayerSession.loadGhost(map) == nil)
        MultiplayerSession.saveGhost(map, ScriptedTrace(times: (0...965).map { Double($0) * 1.1 }))
        #expect(MultiplayerSession.loadGhost(map) != nil)
    }
}
