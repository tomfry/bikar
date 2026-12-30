import Foundation
import Network

/// Looks for one kind of service on the local network (Bonjour) for as long as it's wanted. A browser that fails (the
/// system can fail one while the app's suspended) never finds anything again, so another is started in its place: after
/// 2 s, then twice as long each time it fails again, up to a minute.
@MainActor
final class BonjourBrowser {
    var onResults: ((Set<NWBrowser.Result>) -> Void)?
    var onState: ((NWBrowser.State) -> Void)?

    static let firstWait = 2.0
    static let longestWait = 60.0

    private let type: String
    private var browser: NWBrowser?
    private var wait = BonjourBrowser.firstWait
    private var retry: Task<Void, Never>?
    private(set) var isOn = false

    init(type: String) { self.type = type }

    func start() {
        guard !isOn else { return }
        isOn = true
        wait = Self.firstWait
        launch()
    }

    func stop() {
        isOn = false
        retry?.cancel()
        browser?.cancel()
        browser = nil
    }

    private func launch() {
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: type, domain: nil), using: .tcp)
        b.stateUpdateHandler = { [weak self, weak b] state in
            MainActor.assumeIsolated {
                guard let self, let b, self.browser === b else { return }
                self.onState?(state)
                switch state {
                case .ready: self.wait = Self.firstWait
                case .failed: self.failed()
                default: break
                }
            }
        }
        b.browseResultsChangedHandler = { [weak self, weak b] results, _ in
            MainActor.assumeIsolated {
                guard let self, let b, self.browser === b else { return }
                self.onResults?(results)
            }
        }
        browser = b
        b.start(queue: .main)
    }

    private func failed() {
        browser?.cancel()
        browser = nil
        let after = wait
        wait = min(wait * 2, Self.longestWait)
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(after))
            guard !Task.isCancelled, let self, self.isOn, self.browser == nil else { return }
            self.launch()
        }
    }
}
