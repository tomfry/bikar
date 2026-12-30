import Foundation
import Testing
@testable import Bikar_Maps

/// A test run keeps to itself: nothing of the maker's own is opened, whatever a test forgets to give a folder of its own.
@MainActor
struct TestHostTests {
    @Test func aTestRunNeverOpensTheMakersOwnLibrary() {
        #expect(TestHost.running)
        let temporary = FileManager.default.temporaryDirectory.path
        #expect(Library.folder.path.hasPrefix(temporary))
        #expect(RecoveredMaps.standard.root.path.hasPrefix(temporary))
        #expect(Library.settings !== UserDefaults.standard)
        #expect(Library.displayPath(Library.home + "/Documents/Bikar Maps") == "~/Documents/Bikar Maps")
    }
}
