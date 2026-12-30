import Foundation
import ServiceManagement

/// Opening Bikar Server when you log in to the Mac, through the system's own list of login items (System Settings ›
/// General › Login Items, where it can also be turned off).
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// Turns it on or off. Returns what went wrong, in words, or nil. If it was turned off in System Settings only the Mac's
    /// owner can turn it on again, there, so that's opened.
    static func set(_ on: Bool) -> String? {
        let app = SMAppService.mainApp
        var failure: String?
        do {
            if on {
                if app.status != .enabled { try app.register() }
            } else if app.status == .enabled {
                try app.unregister()
            }
        } catch {
            failure = error.localizedDescription
        }
        if on, app.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        return problem(on: on, status: app.status, failure: failure)
    }

    /// What to say after trying to turn it `on` (or off), by where that left it and what macOS said.
    static func problem(on: Bool, status: SMAppService.Status, failure: String?) -> String? {
        if on, status == .requiresApproval {
            return "Bikar Server is turned off in System Settings › General › Login Items. Turn it on there."
        }
        guard let failure else { return nil }
        return on ? "Couldn't add Bikar Server to your login items. It needs to be in the Applications folder. (\(failure))"
            : "Couldn't remove Bikar Server from your login items: \(failure)"
    }
}
