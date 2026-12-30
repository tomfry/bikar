import AppKit
import SwiftUI

/// A window for looking at the authored models (Tools/models → Content/Base/models/<kind>/*.usdz). It reads each
/// file the way the app does (`ModelAsset`), so what you see is the flat-coloured, faceted mesh that goes into
/// the world, and it reloads whenever a file changes, so a rebuild in Blender shows up straight away.
///
/// Run the BikarModels scheme. Arguments: a folder to look in (default: this repo's Content/Base/models, and the
/// folders under it), `-model <name>` to open on a model, `-night` for the lit look, `-snapshot <png>` to write the
/// view to a file, `-obj` to show each model's OBJ file (the base's in Content/Base/models' folders by kind, a
/// map's in Content/Maps/<map>/
/// models, read as the app reads them: `ModelLibrary`) in place of its USDZ.
///
/// Your Models (`YourModels`: ~/Documents/Bikar Models, the folder Bikar Maps reads too) is at the top of the list:
/// **Copy to Your Models** puts the open model there, every version of it with its materials and textures, to change in
/// Blender (it reloads as it's saved) or in the material panel; Bikar Maps' Look puts it in a map from there.
@main
struct BikarModelsApp: App {
    @State private var library = Library()
    @NSApplicationDelegateAdaptor(Background.self) private var background

    var body: some Scene {
        // One window: the 3D view, the list and the material panel are one model's.
        Window("Bikar Models", id: "models") {
            ContentView(library: library)
                .frame(minWidth: 860, minHeight: 500)
        }
        .defaultSize(width: 1200, height: 760)
        .commands { ModelCommands(library: library) }
    }
}

/// A launch that only writes a snapshot (`-snapshot <png>`, the scripts' shots) never takes the foreground or the Dock
/// from whoever is working at the Mac: it runs with no Dock icon and is never activated, and quits once the picture is
/// written (so `open -g -j -n -W` returns).
final class Background: NSObject, NSApplicationDelegate {
    static let snapshotOnly = CommandLine.arguments.contains("-snapshot") || windowPicture != nil
    /// `-window-snapshot <png>`: the whole window, its list and toolbar with the model.
    static let windowPicture = CommandLine.arguments.firstIndex(of: "-window-snapshot").flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil }

    /// Opens the window again (`ContentView` sets it), for a quit that's cancelled once it has closed.
    @MainActor static var reopen: (() -> Void)?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Material changes not saved yet are asked about before they'd be lost.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let editor = MaterialEditor.shared
        guard !Self.snapshotOnly, !editor.changes.isEmpty else { return .terminateNow }
        let ask = NSAlert()
        ask.messageText = "Save your changes to the materials?"
        ask.informativeText = "\(MaterialsSave.names(editor.changes)) changed in the Materials panel. Your changes will be lost if you don't save them."
        for title in ["Save", "Cancel", "Don't Save"] { ask.addButton(withTitle: title) }
        ask.buttons.last?.hasDestructiveAction = true
        switch ask.runModal() {
        case .alertFirstButtonReturn:
            guard let why = editor.saveAll() else { return .terminateNow }
            let failed = NSAlert()
            failed.messageText = "Not everything was saved"
            failed.informativeText = why
            failed.runModal()
        case .alertThirdButtonReturn: return .terminateNow
        default: break
        }
        if !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) { Self.reopen?() }
        return .terminateCancel
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        if Self.snapshotOnly { NSApp.setActivationPolicy(.prohibited) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard Self.snapshotOnly else { return }
        NSApp.deactivate()
        if let path = Self.windowPicture {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                WindowPicture.write(to: URL(fileURLWithPath: path))
                NSApp.terminate(nil)
            }
        }
        // Nothing waits on a snapshot that never comes: give up after a minute.
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { NSApp.terminate(nil) }
    }
}
