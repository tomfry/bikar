import SwiftUI
import Testing
import UIKit
@testable import BikarApp
@testable import BikarCore
import BikarTrainers
@testable import BikarUI

/// What's over a ride with others, laid out in each iPhone's window. No network: the node never starts, and the riders
/// near you are the test's own. With `TEST_RUNNER_BIKAR_SHOTS=<folder>` each layout is written there as a picture too.
@MainActor @Suite(.serialized)
struct GroupRideHUDTests {
    private func peer(_ n: UInt8, _ name: String, s: Double) -> PeerSnapshot {
        var st = RiderState()
        st.map = 1
        st.s = Float(s)
        st.progress = Float(s)
        let card = PeerCard(name: name, flag: "", role: .rider, jersey: 0, accent: 0, helmet: 0, pattern: "solid", category: "C", massKg: 84,
                            app: "bikar/1", network: BikarNetwork.main, pow: 0, nameSince: 0)
        return PeerSnapshot(key: Data(repeating: n, count: 32), card: card, state: st, stateAge: 0, connected: true, viaRelay: false, onLAN: false,
                            lastHeardAge: 0, source: "test")
    }

    private func session() async throws -> MultiplayerSession {
        let net = NetworkService()
        net.snapshot.peers = [peer(7, "Ann", s: 4_020), peer(8, "Bartholomew", s: 4_010), peer(9, "Cleo", s: 3_985)]
        var settings = AppSettings()
        settings.music = .off
        settings.voiceEnabled = false
        let hub = TrainerHub()
        hub.useDemo = true
        let s = MultiplayerSession(event: EventSpec(mode: .freeRide, mapID: "lakeside", laps: 0, start: Date()), profile: RiderProfile(), settings: settings,
                                   kit: Kit(), mp: MultiplayerProfile(), hub: hub, net: net)
        s.start()
        s.worldReady()
        for _ in 0..<60 where s.speed < 2 { try await Task.sleep(for: .milliseconds(100)) }
        return s
    }

    @Test func theOverlayFitsEveryPhoneAndLeavesTheRoad() async throws {
        let s = try await session()
        defer { s.shutdown() }
        for (w, h) in [(375.0, 667.0), (390, 797), (402, 812), (440, 894)] {
            for level in HUDLevel.allCases {
                let at = try await HUDPage.lay(MPDash(session: s, window: CGSize(width: w, height: h), level: .constant(level), pause: {}) { _ in },
                                               CGSize(width: w, height: h), picture: "group \(level)")
                HUDPage.check(at, in: CGSize(width: w, height: h), "\(w) \(level)")
                #expect(MPDash.panelHeight(h, level) <= h * 0.6)
            }
        }
        // On its side: the smallest iPhone is 375 points tall, and at least 40% of that is the road's between the panels.
        for (w, h) in [(667.0, 375.0), (712, 354), (734, 372), (832, 419), (1133, 744), (744, 1133)] {
            for level in HUDLevel.allCases {
                let at = try await HUDPage.lay(MPDash(session: s, window: CGSize(width: w, height: h), level: .constant(level), pause: {}) { _ in },
                                               CGSize(width: w, height: h), picture: "group \(level)")
                HUDPage.check(at, in: CGSize(width: w, height: h), "\(w) \(level)")
                let strip = try #require(at["ride"]), controls = try #require(at["controls"])
                #expect(strip.height + controls.height <= h * 0.4, "\(w): \(strip.height) and \(controls.height)")
                #expect(["pause", "camera", "level"].allSatisfy { min(at[$0]?.width ?? 0, at[$0]?.height ?? 0) >= 44 }, "\(w): \(at)")
            }
        }
    }
}
