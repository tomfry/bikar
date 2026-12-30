import Foundation

/// The network's verdict on itself, in words a rider can act on. The same text is used by the app, the Mac
/// server and `bikar doctor`.
extension NetHealth {
    /// Whether something is wrong that the rider should know about.
    public var isProblem: Bool { state == .offline || state == .blocked }

    public var headline: String {
        switch state {
        case .stopped: tr("Offline", comment: "Riding with others: the network's state. Short.")
        case .starting: tr("Connecting…", comment: "Riding with others: the network's state. Short.")
        case .offline: tr("No internet connection", comment: "Riding with others: the network's state. Short.")
        case .blocked: tr("This network is blocking Bikar", comment: "Riding with others: the Wi-Fi blocks Bikar's traffic. Short.")
        case .searching: noRelayFree ? tr("Every relay is full", comment: "Riding with others: every relay (a rider or server passing on traffic) is busy. Short.")
            : tr("Looking for riders…", comment: "Riding with others: the network's state. Short.")
        case .connected: relayedLinks > 0 && directLinks <= anchors
            ? tr("Connected through relays", comment: "Riding with others: connected, through relays (riders or servers passing on traffic). Short.")
            : tr("Connected", comment: "Riding with others: the network's state. Short.")
        }
    }

    /// What it means and what to do about it.
    public var advice: String {
        switch state {
        case .stopped: return tr("Riding with others is off.")
        case .starting: return tr("Finding the network.")
        case .offline: return tr("Connect to Wi-Fi or mobile data to ride with others.")
        case .blocked:
            return tr("Nothing is getting through. Office, school, hotel and guest Wi-Fi often block this kind of traffic: try another network or mobile data.")
        case .searching:
            if noRelayFree {
                return tr("Your network needs a relay to reach other riders, and the relays it found are carrying as many as they can. You'll get a place as soon as one frees. Home Wi-Fi usually doesn't need a relay at all.",
                          comment: "Riding with others: a relay is a rider or server that passes traffic on for riders who can't connect directly.")
            }
            if nat == .strict {
                return tr("This network gives you a different address for everyone you talk to, so you can only link through a rider or node the internet can reach, and none has turned up yet. Home Wi-Fi usually works better.",
                          comment: "Riding with others: a node is a server running Bikar's network.")
            }
            return dht ? tr("The network answers, but nobody is linked yet. That's normal for the first half minute.")
                : tr("Still asking around. If this lasts more than a minute, try another network.")
        case .connected:
            if noRelayFree {
                return tr("You're linked to the riders you can reach directly. The rest need a relay, and the relays nearby are full for now.")
            }
            switch nat {
            case .strict:
                return tr("This network gives you a different address for every rider, so you reach most of them through relays. It works, with a little more delay. Home Wi-Fi is usually better.")
            case .open: return tr("Riders can reach you directly, and you can relay for riders who can't.")
            case .easy, .unknown: return relayedLinks > 0 ? tr("Some riders reach you through relays.") : tr("Linked directly to the riders near you.")
            }
        }
    }

    /// One line of the facts: "IPv4 + IPv6 · easy NAT · 12 direct, 2 relayed · 2 anchors".
    public var facts: String {
        var parts: [String] = []
        parts.append(gateway ? tr("IPv6 only (IPv4 through the carrier's gateway)", comment: "Network facts: keep IPv4 and IPv6 as they are.")
            : [ipv4 ? "IPv4" : nil, ipv6 ? "IPv6" : nil].compactMap { $0 }.joined(separator: " + "))
        switch nat {
        case .open: parts.append(tr("reachable from the internet", comment: "Network facts, in a line joined with ·. Lower case."))
        case .easy: parts.append(tr("ordinary router", comment: "Network facts, in a line joined with ·. Lower case."))
        case .strict: parts.append(tr("strict network", comment: "Network facts, in a line joined with ·. Lower case."))
        case .unknown: break
        }
        parts.append(tr("\(directLinks) direct, \(relayedLinks) relayed", comment: "Network facts: how many riders are linked directly, and through relays."))
        if anchors > 0 {
            parts.append(anchors == 1 ? tr("1 relay on hand", comment: "Network facts: one relay ready to pass traffic on.")
                : tr("\(anchors) relays on hand", comment: "Network facts: how many relays are ready to pass traffic on."))
        }
        if relaying { parts.append(tr("relaying for others", comment: "Network facts: you pass traffic on for riders who can't connect directly. Lower case.")) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Keeps what a node learned (DHT nodes, relay-capable peers) between launches, in the user defaults.
public enum NetCacheStore {
    public static func load(_ key: String, defaults: UserDefaults = .standard) -> NetCache {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(NetCache.self, from: $0) } ?? NetCache()
    }

    public static func save(_ cache: NetCache, _ key: String, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(cache) { defaults.set(data, forKey: key) }
    }
}
