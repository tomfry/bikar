import dnssd
import Foundation

/// Asks the router to open the relay's UDP port, so riders anywhere can reach it without anyone forwarding the port
/// by hand. macOS does the asking (mDNSResponder, with whichever of PCP, NAT-PMP or UPnP the router speaks), keeps
/// the opening renewed while the app runs, asks again after a change of network, and closes it when the app quits
/// or stops asking.
@MainActor
final class PortMap {
    enum State: Equatable {
        case off
        case asking
        /// The router opened it: riders reach the relay at this address.
        case open(address: String, port: UInt16)
        /// The Mac has a public address of its own: nothing to open.
        case direct(address: String)
        /// The router opened it, but it sits behind another router (or the provider's) that hasn't.
        case doubleNAT(address: String, port: UInt16)
        /// The router can't or won't (why, in words).
        case refused(String)

        /// One line for the menu and the Network pane.
        var text: String {
            switch self {
            case .off: "Not asking the router"
            case .asking: "Asking the router to open the port…"
            case .open(let a, let p): "The router opened the port: riders reach this Mac at \(a):\(p)"
            case .direct(let a): "This Mac has a public address (\(a)): nothing to open"
            case .doubleNAT(let a, _) where PortMap.isProviderShared(a):
                "Your router opened the port, but your provider puts its own NAT in front of it (carrier-grade NAT: the router's outside address is \(a)), so the internet still can't reach it. A public IPv4 address from your provider fixes that"
            case .doubleNAT(let a, let p): "Your router opened \(a):\(p), but there's another router in front of it that hasn't: open UDP \(p) on that one too"
            case .refused(let why): why
            }
        }

        /// The internet should be able to reach the relay.
        var isOpen: Bool {
            switch self {
            case .open, .direct: true
            default: false
            }
        }
    }

    private(set) var state = State.off
    var onChange: ((State) -> Void)?
    private var ref: DNSServiceRef?
    private var port: UInt16 = 0

    /// Asks for `port` (UDP) on the router, the same number outside as in. Asking again for the same port does nothing.
    func open(_ port: UInt16) {
        guard port != 0, ref == nil || port != self.port else { return }
        close()
        self.port = port
        var r: DNSServiceRef?
        let context = Unmanaged.passUnretained(self).toOpaque()
        let err = DNSServiceNATPortMappingCreate(&r, 0, 0, DNSServiceProtocol(kDNSServiceProtocol_UDP), port.bigEndian, port.bigEndian, 0,
                                                 portMapReply, context)
        guard Int(err) == kDNSServiceErr_NoError, let r else {
            set(.refused("Couldn't ask the router (\(err))"))
            return
        }
        DNSServiceSetDispatchQueue(r, .main)
        ref = r
        set(.asking)
    }

    /// Stops asking: macOS closes the port on the router.
    func close() {
        if let ref { DNSServiceRefDeallocate(ref) }
        ref = nil
        port = 0
        set(.off)
    }

    fileprivate func reply(_ err: DNSServiceErrorType, _ address: UInt32, _ external: UInt16) {
        let a = withUnsafeBytes(of: address) { $0.map(String.init).joined(separator: ".") }
        let ext = UInt16(bigEndian: external)
        switch Int(err) {
        case kDNSServiceErr_NoError where address == 0 || ext == 0:
            set(.refused("The router didn't open the port. Turn on UPnP or NAT-PMP in its settings, or forward UDP \(port) to this Mac by hand"))
        case kDNSServiceErr_NoError:
            set(Self.isPrivate(address) ? .doubleNAT(address: a, port: ext) : (ext == port && a == Self.ownAddress(address) ? .direct(address: a) : .open(address: a, port: ext)))
        case kDNSServiceErr_DoubleNAT:
            set(.doubleNAT(address: a, port: ext))
        case kDNSServiceErr_NATPortMappingUnsupported:
            set(.refused("The router can't open ports for apps (no UPnP, NAT-PMP or PCP): forward UDP \(port) to this Mac by hand"))
        case kDNSServiceErr_NATPortMappingDisabled:
            set(.refused("The router can open ports for apps, but it's turned off: turn on UPnP or NAT-PMP in its settings"))
        case kDNSServiceErr_NoRouter:
            set(.refused("No router: the Mac isn't on a network"))
        default:
            set(.refused("The router didn't open the port (error \(err))"))
        }
    }

    private func set(_ s: State) {
        guard s != state else { return }
        state = s
        onChange?(s)
    }

    /// 100.64/10, the addresses providers share between customers (carrier-grade NAT, RFC 6598).
    nonisolated static func isProviderShared(_ dotted: String) -> Bool {
        let b = dotted.split(separator: ".").compactMap { UInt8($0) }
        return b.count == 4 && b[0] == 100 && b[1] & 0xC0 == 64
    }

    /// 10/8, 172.16/12, 192.168/16 and the providers' shared 100.64/10: an address the internet can't reach.
    private static func isPrivate(_ address: UInt32) -> Bool {
        let b = withUnsafeBytes(of: address) { Array($0) }
        return b[0] == 10 || (b[0] == 172 && b[1] & 0xF0 == 16) || (b[0] == 192 && b[1] == 168) || (b[0] == 100 && b[1] & 0xC0 == 64)
    }

    /// `address` written out, if it's one of this Mac's own (a public address, no router in between).
    private static func ownAddress(_ address: UInt32) -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let sa = p.pointee.ifa_addr, sa.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let mine = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            if mine == address { return withUnsafeBytes(of: address) { $0.map(String.init).joined(separator: ".") } }
        }
        return nil
    }
}

/// The C callback: hands the router's answer to the PortMap on the main queue (where the request was scheduled).
private func portMapReply(_ ref: DNSServiceRef?, _ flags: DNSServiceFlags, _ interface: UInt32, _ err: DNSServiceErrorType,
                          _ address: UInt32, _ proto: DNSServiceProtocol, _ internal: UInt16, _ external: UInt16, _ ttl: UInt32,
                          _ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let map = Unmanaged<PortMap>.fromOpaque(context).takeUnretainedValue()
    MainActor.assumeIsolated { map.reply(err, address, external) }
}
