import Foundation

/// Runs `stop` on the main queue on Ctrl-C or `kill` (launchd's and a shutdown's way of asking), then exits: a node says
/// goodbye to its peers and closes its ledger. A second Ctrl-C ends the process there and then. Keep what it returns for as
/// long as the command runs.
func whenStopped(_ stop: @escaping @Sendable () -> Void) -> [DispatchSourceSignal] {
    [SIGINT, SIGTERM].map { number in
        signal(number, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
        source.setEventHandler {
            signal(SIGINT, SIG_DFL)
            signal(SIGTERM, SIG_DFL)
            stop()
            exit(0)
        }
        source.resume()
        return source
    }
}
