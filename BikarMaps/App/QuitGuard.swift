import UIKit

/// Lets the app say no to quitting, whichever way it's asked (⌘Q, the Dock, logging out). UIKit only tells a Mac Catalyst
/// app that it is about to go, so this puts the question first in AppKit's `applicationShouldTerminate`, reached by name
/// as `Finder` reaches the workspace.
@MainActor enum QuitGuard {
    /// Asked each time the app's about to quit: false stops it.
    static var allows: () -> Bool = { true }
    private static var installed = false

    private typealias ShouldQuit = @convention(c) (AnyObject, Selector, AnyObject?) -> UInt
    /// AppKit's NSTerminateCancel and NSTerminateNow.
    private static let cancel: UInt = 0, now: UInt = 1

    static func install() {
        guard !installed, let delegate = app?.value(forKey: "delegate") as? NSObject, let type = object_getClass(delegate) else { return }
        installed = true
        let ask = NSSelectorFromString("applicationShouldTerminate:")
        // What UIKit's own delegate does when asked, if it does anything.
        let theirs = class_getInstanceMethod(type, ask).map { unsafeBitCast(method_getImplementation($0), to: ShouldQuit.self) }
        let ours: @convention(block) (AnyObject, AnyObject?) -> UInt = { me, sender in
            guard MainActor.assumeIsolated({ allows() }) else { return cancel }
            return theirs?(me, ask, sender) ?? now
        }
        class_replaceMethod(type, ask, imp_implementationWithBlock(ours), "Q@:@")
    }

    /// Quits, as ⌘Q does.
    static func quit() {
        _ = app?.perform(NSSelectorFromString("terminate:"), with: nil)
    }

    private static var app: NSObject? {
        (NSClassFromString("NSApplication") as? NSObject.Type)?.value(forKey: "sharedApplication") as? NSObject
    }
}
