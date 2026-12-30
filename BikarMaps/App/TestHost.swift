import SwiftUI
import BikarApp
import BikarUI

/// The app's start: Bikar Maps, or, when it's only here to run its tests, an app with an empty window that opens no
/// library, so a test run never touches the maker's own maps, settings, opened files or kept maps.
@main
enum Start {
    @MainActor static func main() {
        if TestHost.running { TestHostApp.main() } else { BikarMapsApp.main() }
    }
}

enum TestHost {
    /// Whether this run is a test's.
    static let running: Bool = {
        let env = ProcessInfo.processInfo.environment
        return env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil || env["XCTestSessionIdentifier"] != nil
    }()

    /// What stands in for the maker's own folders and settings in a test run, for anything a test doesn't give its own.
    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-maps-test-host-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
}

struct TestHostApp: App {
    init() {
        AppConfiguration.addsBundledMaps = false
        AppShell.start()
    }

    var body: some Scene {
        WindowGroup { Text("Bikar Maps is running its tests.").foregroundStyle(.secondary).frame(minWidth: 1100, minHeight: 860) }
    }
}
